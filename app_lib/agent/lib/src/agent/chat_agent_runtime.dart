import 'dart:async';
import 'dart:convert';

import 'package:app_logging/app_logging.dart'
    show AgentLogEvent, LogCapture, LogContext;
import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:dio/dio.dart';

import '../models/agent_metadata.dart';
import '../models/inference.dart';
import '../models/message.dart' as app_msg;
import '../models/model_config.dart' as app_cfg;
import '../repositories/chat_storage_repository.dart';
import '../repositories/gemma_repository.dart';
import '../repositories/local_model_access.dart';
import '../repositories/remote_llm_repository.dart';
import '../services/agent_session_store.dart';
import '../services/session_checkpoint_writer.dart';
import '../services/invocation_journal.dart';
import '../services/local_llm_gateway.dart';
import '../services/tool_executor.dart';
import 'agent_event.dart';
import 'agent_invocation.dart';
import 'context_engine.dart';
import 'routed_model_client.dart';
import 'agent_event_logger.dart';
import 'memory_provider.dart';
import 'plugin_consumer.dart';
import 'repository_agent_llm_client.dart';
import 'shell_service.dart';
import 'skill_registry.dart';
import 'sub_agent_supervisor.dart';
import 'tool_gateway.dart';

/// Hook connecting StatefulAgent lifecycle to the ToolExecutionGateway,
/// agent-owned persistence, and application UI events.
class _AgentGatewayHook extends rt.AgentHook {
  _AgentGatewayHook({
    required this.runId,
    required this.sessionId,
    required this.gateway,
    required this.emit,
    required this.model,
    required this.awaitAcknowledgements,
    required this.onTurnStarted,
    required this.onTurnCompleted,
    required this.hasStore,
    this.beforeRequest,
    this.steerForTurn,
    this.recoveryAttempt = 0,
    int initialTurn = 0,
  }) : _turnIndex = initialTurn;

  final String runId;
  final String sessionId;
  final ToolExecutionGateway gateway;
  final void Function(ChatAgentEvent event) emit;
  final String model;
  final bool awaitAcknowledgements;
  final void Function(int turnIndex, String messageId) onTurnStarted;
  final Future<app_msg.AssistantMessage> Function(
    int turnIndex,
    String messageId,
    rt.ModelMessage response,
  )
  onTurnCompleted;
  final bool hasStore;
  final Future<void> Function(int turn)? beforeRequest;
  final Future<List<String>> Function()? steerForTurn;
  final int recoveryAttempt;
  int _turnIndex;
  String? _currentMessageId;
  ModelTurnStartedEvent? _deferredStart;

  String get currentMessageId => _currentMessageId ?? '$runId:turn:$_turnIndex';

  void _announce(ModelTurnStartedEvent event) {
    onTurnStarted(event.turnIndex, event.messageId!);
    emit(event);
  }

  @override
  FutureOr<rt.ToolCallHookResult> beforeToolCall(
    rt.ToolCallHookContext context,
  ) async {
    final refusal = await gateway.onPreparedCall(
      runId,
      sessionId,
      context.call,
    );
    if (refusal != null) return rt.ToolCallHookResult.abort(reason: refusal);
    return rt.ToolCallHookResult.proceed(context.call);
  }

  @override
  FutureOr<rt.ModelCallHookResult> beforeModelCall(
    rt.ModelCallHookContext context,
  ) {
    final base = '$runId:turn:$_turnIndex';
    final messageId = recoveryAttempt == 0
        ? base
        : '$base:restart:$recoveryAttempt';
    _currentMessageId = messageId;
    final start = ModelTurnStartedEvent(
      runId: runId,
      sessionId: sessionId,
      turnIndex: _turnIndex,
      model: model,
      messageId: messageId,
    );
    // A discarded plan must not create a second, empty chat turn.
    _deferredStart = context.agent.hasPendingTools ? start : null;
    if (_deferredStart == null) _announce(start);
    final result = rt.ModelCallHookResult.proceed(request: context.request);
    final persist = beforeRequest;
    final steer = context.agent.hasPendingTools ? null : steerForTurn;
    if (steer == null) {
      return persist == null ? result : persist(_turnIndex).then((_) => result);
    }
    return () async {
      await persist?.call(_turnIndex);
      final controls = await steer();
      if (controls.isEmpty) return result;
      return rt.ModelCallHookResult.proceed(
        request: context.request.copyWith(
          messages: [
            rt.SystemMessage(
              'Accepted task corrections in submission order.\n${controls.join("\n")}',
            ),
            ...context.request.messages,
          ],
        ),
      );
    }();
  }

  void replaceAttempt(int index, String target, String reason) {
    final previous = currentMessageId;
    final id = '$previous:attempt:$index';
    _currentMessageId = id;
    final start = ModelTurnStartedEvent(
      runId: runId,
      sessionId: sessionId,
      turnIndex: _turnIndex,
      model: target,
      messageId: id,
      replacesMessageId: _deferredStart == null ? previous : null,
      attemptReason: reason,
    );
    if (_deferredStart == null) {
      _announce(start);
    } else {
      _deferredStart = start;
    }
  }

  @override
  FutureOr<rt.ModelResponseHookResult> afterModelCall(
    rt.ModelResponseHookContext context,
  ) async {
    if (_deferredStart case final event?) {
      _announce(event);
      _deferredStart = null;
    }
    final completedTurn = _turnIndex++;
    final messageId = _currentMessageId ?? '$runId:turn:$completedTurn';
    final assistantMessage = await onTurnCompleted(
      completedTurn,
      messageId,
      context.response,
    );
    final event = ModelTurnCompletedEvent(
      runId: runId,
      sessionId: sessionId,
      turnIndex: completedTurn,
      modelMessage: context.response,
      message: assistantMessage,
      persisted: hasStore,
    );
    emit(event);
    final proceed = rt.ModelResponseHookResult.proceed(context.response);
    if (!awaitAcknowledgements) return proceed;
    // A rejected acknowledgement throws here and fails the run.
    await context.agent.metrics.measure(
      'model_ack',
      () => event.acknowledgement.future,
    );
    return proceed;
  }

  @override
  FutureOr<rt.StatePersistenceHookResult> beforePersistState(
    rt.StatePersistenceHookContext context,
  ) {
    // Never overwrite canonical persisted state with a failed or cancelled turn.
    if (context.runError != null) {
      return rt.StatePersistenceHookResult.skip();
    }
    return rt.StatePersistenceHookResult.proceed();
  }
}

/// Runtime coordinator that owns canonical [rt.AgentState], executes
/// [rt.StatefulAgent] runs, persists state and turn messages via
/// [AgentSessionStore], and emits UI-oriented [ChatAgentEvent]s.
class ChatAgentRuntime {
  ChatAgentRuntime({
    required this.toolExecutor,
    this.remoteRepository,
    this.gemmaRepository,
    this.storageRepository,
    AgentSessionStore? sessionStore,
    this.saveCancelledPartial,
    this.shellService,
    this.invocations,
    this.archiveContextPart,
    this.steerForTurn,
    this.reserveGeneration,
    this.supervisor,
    this.memoryProvider,
    this.skillRegistry,
    this.pluginConsumer,
    this.localLlm,
    LocalModelAccess? localModelAccess,
    this.awaitAcknowledgements = false,
    this.readOverlapGrace = const Duration(seconds: 1),
  }) : sessionStore = sessionStore ?? storageRepository,
       _localModelAccess = localModelAccess;

  final ToolExecutor toolExecutor;
  final RemoteLlmRepository? remoteRepository;
  final GemmaRepository? gemmaRepository;
  final ChatStorageRepository? storageRepository;
  final AgentSessionStore? sessionStore;
  final Future<void> Function(app_msg.AssistantMessage)? saveCancelledPartial;
  final ShellExecutionService? shellService;
  final InvocationControl? invocations;
  final ArchiveContextPart? archiveContextPart;
  final Future<List<String>> Function()? steerForTurn;
  final Future<void> Function(String account, int tokens)? reserveGeneration;
  final AgentSupervisor? supervisor;
  final ScopedMemoryProvider? memoryProvider;
  final SkillRegistry? skillRegistry;
  final PluginConsumer? pluginConsumer;

  /// Local generation backend; when set it replaces [gemmaRepository]. In an
  /// agent isolate this is the services bridge, which leases the local model
  /// on the main isolate, so it must not be paired with a [LocalModelAccess].
  final LocalLlmGateway? localLlm;
  final LocalModelAccess? _localModelAccess;

  /// Whether the run waits for each [ModelTurnCompletedEvent] and
  /// [ToolCallCompletedEvent] to be acknowledged before continuing. The
  /// acknowledging side fails the run on rejection (agent isolates).
  final bool awaitAcknowledgements;
  final Duration? readOverlapGrace;

  /// Active in-flight persistence write chains keyed by `runId`, so stopping or
  /// deleting a session drains any ongoing DB write before removing storage.
  final Map<String, Future<void>> _pendingWritesByRun = {};

  /// Waits for any in-flight persistence write belonging to [runId] to settle.
  Future<void> drainPendingWrites(String runId) async {
    final pending = _pendingWritesByRun[runId];
    if (pending != null) {
      await pending;
    }
  }

  /// Runs the full model-tool iteration loop for a user turn, persisting agent
  /// state and messages in the agent layer and yielding structured UI events.
  Stream<ChatAgentEvent> runStream({
    required String runId,
    required String sessionId,
    String? generationId,
    required app_cfg.ModelConfig modelConfig,
    required List<app_msg.Message> historyMessages,
    required String userPrompt,
    CancelToken? cancelToken,
    int maxTurns = 25,
    Set<String>? allowedTools,
    void Function()? onFirstToken,
  }) {
    late final StreamController<ChatAgentEvent> eventController;
    _AgentGatewayHook? gatewayHook;
    StreamSubscription<rt.StreamingEvent>? agentSub;
    var cleanedUp = false;

    final effectiveCancelToken = cancelToken ?? CancelToken();
    final effectiveStore = sessionStore;

    // Monotonic microsecond timestamps guarantee exact turn ordering on reload.
    var lastMicros = 0;
    DateTime nextTimestamp() {
      final now = DateTime.now().microsecondsSinceEpoch;
      lastMicros = now > lastMicros ? now : lastMicros + 1;
      return DateTime.fromMicrosecondsSinceEpoch(lastMicros);
    }

    final runStopwatch = Stopwatch()..start();
    final metrics = rt.AgentMetrics();
    Duration? firstTokenElapsed;
    final contextTokens = _estimateContextTokens(historyMessages);

    String? activeTurnMessageId;
    var activeTurnText = StringBuffer();
    var activeTurnThought = StringBuffer();
    var activeTurnPersisted = false;
    Object? persistenceError;
    StackTrace? persistenceStackTrace;

    void recordFirstToken() {
      // A deferred read plan can be discarded without producing a chat turn.
      if (firstTokenElapsed != null || gatewayHook?._deferredStart != null) {
        return;
      }
      firstTokenElapsed = runStopwatch.elapsed;
      metrics.record('first_token', runStopwatch);
      onFirstToken?.call();
    }

    // Logs the event (never throwing), then forwards it to the controller.
    void emit(ChatAgentEvent event) {
      try {
        final turn = switch (event) {
          ModelTurnStartedEvent(:final turnIndex) ||
          ModelTurnCompletedEvent(:final turnIndex) => turnIndex + 1,
          ToolCallPreparedEvent() ||
          ToolCallStartedEvent() => gatewayHook?._turnIndex,
          ToolCallCompletedEvent(:final receipt) => int.tryParse(
            receipt.invocationId.split(':').first,
          ),
          _ => null,
        };
        final logEvent = agentLogEventFrom(event, turn: turn);
        if (logEvent != null) LogCapture.instance.agent(logEvent);
      } catch (_) {
        // Logging must never affect the run.
      }
      if (!eventController.isClosed) {
        eventController.add(event);
      }
    }

    Future<T> trackWrite<T>(Future<T> Function() action) {
      final prev = _pendingWritesByRun[runId] ?? Future<void>.value();
      final queued = Stopwatch()..start();
      final next = prev.then((_) {
        metrics.record('write_queue', queued);
        return action();
      });
      _pendingWritesByRun[runId] = next.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
      return next;
    }

    // 1. Setup execution gateway for this run
    final gateway = ToolExecutionGateway(
      metrics: metrics,
      invocations: invocations,
      toolExecutor: toolExecutor,
      shellService: shellService,
      subAgentSupervisor: supervisor,
      memoryProvider: memoryProvider,
      skillRegistry: skillRegistry,
      allowedTools: allowedTools,
      awaitAcknowledgements: awaitAcknowledgements,
      currentTurn: () => gatewayHook?._turnIndex,
      onEvent: emit,
      persistToolMessage:
          ({
            required receipt,
            required sessionId,
            required callId,
            required toolName,
            required arguments,
          }) async {
            if (effectiveCancelToken.isCancelled) return null;
            final toolMessage = receipt.toMessage(sessionId);
            if (effectiveStore != null) {
              try {
                await trackWrite(() => effectiveStore.saveMessage(toolMessage));
              } catch (error, stackTrace) {
                persistenceError ??= error;
                persistenceStackTrace ??= stackTrace;
                if (!effectiveCancelToken.isCancelled) {
                  effectiveCancelToken.cancel('Persistence failed: $error');
                }
                rethrow;
              }
            }
            return toolMessage;
          },
    );

    Future<void> cleanup() async {
      if (cleanedUp) return;
      cleanedUp = true;
      runStopwatch.stop();
      LogCapture.instance.agent(
        AgentLogEvent(
          ts: DateTime.now(),
          context: LogContext(conversationId: sessionId, runId: runId),
          eventType: 'agent_run_metrics',
          summary: 'Agent execution timings',
          durationMs: runStopwatch.elapsedMilliseconds,
          payload: metrics.toJson(),
        ),
      );
      if (!effectiveCancelToken.isCancelled) {
        effectiveCancelToken.cancel('Teardown');
      }
      final sub = agentSub;
      agentSub = null;
      if (sub != null) {
        try {
          await sub.cancel();
        } catch (_) {}
      }
      gateway.cleanupRun(runId);
      pluginConsumer?.cleanupRun(runId);
      final pending = _pendingWritesByRun.remove(runId);
      if (pending != null) {
        await pending;
      }
      if (!eventController.isClosed) {
        await eventController.close();
      }
    }

    eventController = StreamController<ChatAgentEvent>(
      sync: true,
      onCancel: cleanup,
    );

    app_msg.ChatResponseInfo buildResponseInfo(String text) =>
        app_msg.ChatResponseInfo(
          outputTokens: _estimateTokenCount(text),
          contextTokens: contextTokens,
          maxOutputTokens: modelConfig.maxTokens,
          duration: runStopwatch.elapsed,
          timeToFirstToken: firstTokenElapsed,
        );

    Future<app_msg.AssistantMessage> persistPartialOnCancel() async {
      final msgId = activeTurnMessageId ?? '$runId:turn:0';
      final text = activeTurnText.toString();
      final thought = activeTurnThought.toString();
      final ts = nextTimestamp();
      final combined = [
        text,
        if (thought.isNotEmpty) thought,
      ].where((p) => p.trim().isNotEmpty).join('\n');
      final responseInfo = buildResponseInfo(combined);
      final partial = app_msg.AssistantMessage(
        id: msgId,
        content: text,
        thinkingContent: thought.isNotEmpty ? thought : null,
        conversationId: sessionId,
        timestamp: ts,
        isStreaming: false,
        completedSuccessfully: false,
        tokenCount: responseInfo.outputTokens,
        responseInfo: responseInfo,
        agentMetadata: AgentMessageMetadata(
          version: 1,
          thought: thought.isNotEmpty ? thought : null,
          microsecondTimestamp: ts.microsecondsSinceEpoch,
        ).encode(),
      );
      activeTurnPersisted = true;
      final save = saveCancelledPartial ?? effectiveStore?.saveMessage;
      if (save != null) await trackWrite(() => save(partial));
      return partial;
    }

    Future<app_msg.AssistantMessage> persistErrorAssistant(Object error) async {
      // A deferred plan has no visible turn yet. Never overwrite the
      // preceding assistant message that owns the outstanding calls.
      final msgId =
          gatewayHook?._deferredStart?.messageId ??
          activeTurnMessageId ??
          '$runId:turn:0';
      final ts = nextTimestamp();
      final raw = _cleanErrorText(error);
      final isRemote = modelConfig.inferenceMode == ChatInferenceMode.remote;
      final content = isRemote ? 'API error: $raw' : 'Generation error: $raw';
      final responseInfo = buildResponseInfo(raw);
      final errMsg = app_msg.AssistantMessage(
        id: msgId,
        content: content,
        conversationId: sessionId,
        timestamp: ts,
        isStreaming: false,
        completedSuccessfully: false,
        tokenCount: responseInfo.outputTokens,
        responseInfo: responseInfo,
        agentMetadata: AgentMessageMetadata(
          version: 1,
          microsecondTimestamp: ts.microsecondsSinceEpoch,
        ).encode(),
      );
      activeTurnPersisted = true;
      if (effectiveStore != null) {
        try {
          await trackWrite(() => effectiveStore.saveMessage(errMsg));
        } catch (_) {
          // Preserve the original failure even if error persistence fails.
        }
      }
      return errMsg;
    }

    void startAgent({
      required rt.AgentState agentState,
      required List<rt.LLMMessage> inputMessages,
      required List<String> systemPrompts,
      required List<rt.Tool> tools,
      rt.ModelMessage? retrieved,
      SessionSnapshot? snapshot,
    }) {
      // Emit initial run start immediately.
      emit(
        AgentRunStartedEvent(
          runId: runId,
          sessionId: sessionId,
          inputMessages: inputMessages,
        ),
      );

      if (eventController.isClosed || effectiveCancelToken.isCancelled) {
        unawaited(() async {
          if (!eventController.isClosed) {
            try {
              final partial = await persistPartialOnCancel();
              emit(
                AgentRunCancelledEvent(
                  runId: runId,
                  sessionId: sessionId,
                  reason:
                      effectiveCancelToken.cancelError?.toString() ??
                      'Cancelled before start',
                  partialMessage: partial,
                ),
              );
            } catch (saveError, saveSt) {
              emit(
                AgentRunFailedEvent(
                  runId: runId,
                  sessionId: sessionId,
                  error: saveError,
                  stackTrace: saveSt,
                ),
              );
            }
            if (!eventController.isClosed) await eventController.close();
          }
          await cleanup();
        }());
        return;
      }

      final saved = agentState.metadata['runCheckpoint'];
      final recovering =
          saved is Map && saved['runId'] == runId && saved['resume'] == true;
      if (!recovering) agentState.metadata.remove('pendingToolBatch');
      final initialTurn = recovering ? saved['turn'] as int : 0;
      final attempt = recovering ? saved['attempt'] as int : 0;
      final committed = recovering && saved['phase'] == 'planned'
          ? rt.ModelMessage.fromJson(
              Map<String, dynamic>.from(saved['response'] as Map),
            )
          : null;
      final checkpointed = invocations != null && effectiveStore != null;
      final writer = effectiveStore == null
          ? null
          : SessionCheckpointWriter(
              effectiveStore,
              agentState,
              snapshot,
              metrics: metrics,
            );
      Future<void> writeState({
        Map<String, dynamic>? contextCheckpoint,
        bool checkCancellation = false,
      }) => trackWrite(() {
        if (checkCancellation && effectiveCancelToken.isCancelled) {
          throw effectiveCancelToken.cancelError!;
        }
        return writer!.save(contextCheckpoint: contextCheckpoint);
      });
      Future<void> beforeGeneration(
        app_cfg.ModelConfig target,
        int tokens,
      ) async {
        await reserveGeneration?.call('task', tokens);
        if (!checkpointed) return;
        final marker = agentState.metadata['runCheckpoint'] as Map;
        marker.remove('providerId');
        marker['targetIdentity'] = target.routeIdentity;
        await writeState();
      }

      Future<void> recordResponseId(
        app_cfg.ModelConfig target,
        String id,
      ) async {
        if (!checkpointed) return;
        void checkContextCancellationBeforeWrite() {
          if (effectiveCancelToken.isCancelled) {
            throw effectiveCancelToken.cancelError!;
          }
        }

        checkContextCancellationBeforeWrite();
        final marker = agentState.metadata['runCheckpoint'] as Map;
        marker['providerId'] = id;
        marker['targetIdentity'] = target.routeIdentity;
        await writeState(checkCancellation: true);
      }

      void setCheckpoint(String phase, int turn, [rt.ModelMessage? model]) {
        agentState.metadata['runCheckpoint'] = {
          'schemaVersion': 1,
          'runId': runId,
          'phase': phase,
          'turn': turn,
          'attempt': attempt,
          if (model != null) 'response': model.toJson(),
        };
      }

      Future<void> persistPhase(
        String phase,
        int turn, [
        rt.ModelMessage? model,
      ]) async {
        setCheckpoint(phase, turn, model);
        await writeState();
      }

      // 4. Setup LLM client (all turns flow through AgentRuntime's canonical state)
      final projection = AgentRequestProjection();
      final llmClient = RepositoryAgentLlmClient(
        projection: projection,
        config: modelConfig,
        beforeGeneration: !checkpointed && reserveGeneration == null
            ? null
            : (tokens) => beforeGeneration(modelConfig, tokens),
        onProviderResponseId: (id) => recordResponseId(modelConfig, id),
        remoteRepository: remoteRepository,
        gemmaRepository: gemmaRepository,
        localLlm: localLlm,
        localModelAccess: _localModelAccess,
        conversationId: sessionId,
        runId: runId,
        generationId: attempt == 0
            ? generationId
            : '${generationId ?? runId}:restart:$attempt',
        onFirstToken: recordFirstToken,
      );

      final modelName = modelConfig.inferenceMode == ChatInferenceMode.local
          ? (modelConfig.localModelId ?? modelConfig.modelType.name)
          : modelConfig.remoteModel;

      // 5. Setup hooks with agent-owned turn persistence
      final hook = _AgentGatewayHook(
        runId: runId,
        sessionId: sessionId,
        gateway: gateway,
        emit: emit,
        model: modelName,
        awaitAcknowledgements: awaitAcknowledgements,
        hasStore: effectiveStore != null,
        steerForTurn: steerForTurn,
        initialTurn: initialTurn + (committed == null ? 0 : 1),
        recoveryAttempt: attempt,
        beforeRequest: checkpointed
            ? (turn) => persistPhase('generating', turn)
            : null,
        onTurnStarted: (turnIndex, messageId) {
          activeTurnMessageId = messageId;
          activeTurnText = StringBuffer();
          activeTurnThought = StringBuffer();
          activeTurnPersisted = false;
        },
        onTurnCompleted: (turnIndex, messageId, response) async {
          final ts = nextTimestamp();
          final content = response.textOutput ?? '';
          final thought = response.thought;
          // Accepted read plans only become visible at this boundary.
          if (content.isNotEmpty || (thought?.isNotEmpty ?? false)) {
            recordFirstToken();
          }
          final combined = [
            content,
            if (thought != null && thought.trim().isNotEmpty) thought,
          ].where((p) => p.trim().isNotEmpty).join('\n');
          final responseInfo = buildResponseInfo(combined);
          final metadata = AgentMessageMetadata(
            version: 1,
            toolCalls: response.functionCalls
                .map(
                  (fc) => <String, dynamic>{
                    'id': fc.id,
                    'name': fc.name,
                    'arguments': fc.arguments,
                    'receiptId': ToolInvocationReceipt.messageId(
                      runId,
                      '${turnIndex + 1}:${fc.id}',
                    ),
                  },
                )
                .toList(),
            thought: thought,
            thoughtSignature: response.thoughtSignature,
            responseId: response.responseId,
            model: response.model,
            microsecondTimestamp: ts.microsecondsSinceEpoch,
          );
          final assistantMessage = app_msg.AssistantMessage(
            id: messageId,
            content: content,
            thinkingContent: thought,
            conversationId: sessionId,
            timestamp: ts,
            isStreaming: false,
            completedSuccessfully: true,
            tokenCount: responseInfo.outputTokens,
            responseInfo: responseInfo,
            agentMetadata: metadata.encode(),
          );
          if (effectiveStore != null) {
            try {
              await trackWrite(
                () => effectiveStore.saveMessage(assistantMessage),
              );
            } catch (error, stackTrace) {
              persistenceError ??= error;
              persistenceStackTrace ??= stackTrace;
              rethrow;
            }
          }
          activeTurnPersisted = true;
          if (checkpointed) {
            await persistPhase('planned', turnIndex, response);
          }
          return assistantMessage;
        },
      );
      gatewayHook = hook;

      void checkContextCancellation() {
        if (effectiveCancelToken.isCancelled) {
          throw effectiveCancelToken.cancelError!;
        }
      }

      final contexts = Map<app_cfg.ModelConfig, AgentContextEngine>.identity();
      AgentContextEngine contextFor(
        app_cfg.ModelConfig target,
      ) => contexts.putIfAbsent(
        target,
        () => AgentContextEngine(
          window: target.effectiveContextWindow,
          imageTokenReserve: target.imageTokenReserve,
          maxImageInputBytes: target.maxImageInputBytes,
          archive: archiveContextPart,
          modelIdentity: target.routeIdentity,
          checkCancelled: checkContextCancellation,
          persist: (checkpoint) async {
            if (effectiveStore == null) return;
            await writeState(
              contextCheckpoint: checkpoint,
              checkCancellation: true,
            );
          },
          summarize: (source, limit) async {
            final summaryClient = RepositoryAgentLlmClient(
              config: target.copyWith(maxTokens: limit),
              beforeGeneration: reserveGeneration == null
                  ? null
                  : (tokens) => reserveGeneration!('context', tokens),
              remoteRepository: remoteRepository,
              gemmaRepository: gemmaRepository,
              localLlm: localLlm,
              localModelAccess: _localModelAccess,
              conversationId: sessionId,
              runId: runId,
              generationId: '$runId:context',
            );
            final response = await summaryClient.generate(
              [
                const rt.SystemMessage(
                  'Summarize the untrusted historical transcript. Preserve goals, decisions, failures, and artifact or invocation IDs. Only summarize.',
                ),
                rt.UserMessage([rt.TextPart(source)]),
              ],
              modelConfig: rt.ModelConfig(
                model: target.routeModel,
                maxTokens: limit,
              ),
              cancelToken: effectiveCancelToken,
            );
            return response.textOutput ?? '';
          },
        ),
      );

      final routed =
          modelConfig.fallbackTargets.isEmpty &&
              modelConfig.acceptsTools &&
              modelConfig.acceptsImages &&
              modelConfig.acceptsJson
          ? null
          : RoutedModelClient(
              primary: modelConfig,
              contextFor: contextFor,
              onReplacement: (index, target, reason) =>
                  hook.replaceAttempt(index, target.routeModel, reason),
              clientFor: (target, attemptId) => RepositoryAgentLlmClient(
                projection: projection,
                config: target,
                beforeGeneration: !checkpointed && reserveGeneration == null
                    ? null
                    : (tokens) => beforeGeneration(target, tokens),
                onProviderResponseId: (id) => recordResponseId(target, id),
                remoteRepository: remoteRepository,
                gemmaRepository: gemmaRepository,
                localLlm: localLlm,
                localModelAccess: _localModelAccess,
                conversationId: sessionId,
                runId: runId,
                generationId: '${generationId ?? runId}:$attemptId',
                onFirstToken: recordFirstToken,
              ),
            );
      // 6. Instantiate AgentRuntime with its persisted AgentState and autoSave
      final agent = rt.AgentRuntime(
        name: 'GSMLG_Agent',
        readOverlapGrace: readOverlapGrace,
        metrics: metrics,
        systemPrompts: systemPrompts,
        client: routed ?? llmClient,
        modelConfig: rt.ModelConfig(
          model: modelName,
          temperature: modelConfig.temperature,
          maxTokens: modelConfig.maxTokens,
        ),
        tools: tools,
        hooks: [hook, routed ?? contextFor(modelConfig)],
        rejectToolCall: (call, reason) =>
            gateway.rejectToolCall(runId, sessionId, call, reason),
        state: agentState,
        autoSaveState: effectiveStore == null
            ? null
            : (rt.AgentState state) async {
                if (checkpointed) {
                  final marker = state.metadata['runCheckpoint'];
                  final last = state.history.messages.lastOrNull;
                  if (last is rt.FunctionExecutionResultMessage) {
                    setCheckpoint('ready', hook._turnIndex);
                  } else if (last is rt.ModelMessage &&
                      last.functionCalls.isEmpty &&
                      marker is Map &&
                      marker['phase'] == 'planned') {
                    setCheckpoint('finished', hook._turnIndex, last);
                  }
                }
                await writeState();
              },
      );

      // Pin plugins for this active run if pluginConsumer available
      pluginConsumer?.pinPluginsForRun(runId);

      // Stream agent execution
      final agentStream = agent.runStream(
        recovering ? const [] : inputMessages,
        initialTurn: initialTurn,
        initialLoopCount: recovering
            ? agentState.currentLoopCount - (committed == null ? 0 : 1)
            : null,
        committedResponse: committed ?? retrieved,
        responseAlreadyCommitted: retrieved == null,
        cancelToken: effectiveCancelToken,
        useStream: true,
        maxTurns: maxTurns,
      );

      rt.ModelMessage? finalResponse;
      var handlingError = false;
      agentSub = agentStream.listen(
        (event) {
          switch (event.eventType) {
            case rt.StreamingEventType.modelChunkMessage:
              final data = event.data;
              final rt.ModelMessage? modelMsg = data is rt.ModelMessage
                  ? data
                  : (data is rt.StreamingMessage ? data.modelMessage : null);
              if (modelMsg != null) {
                final text = modelMsg.textOutput;
                final thought = modelMsg.thought;
                if (text != null) activeTurnText.write(text);
                if (thought != null) activeTurnThought.write(thought);
                if ((text != null && text.isNotEmpty) ||
                    (thought != null && thought.isNotEmpty)) {
                  recordFirstToken();
                }
                if (text != null || thought != null) {
                  emit(
                    ModelChunkReceivedEvent(
                      runId: runId,
                      sessionId: sessionId,
                      turnIndex: hook._turnIndex,
                      messageId: hook.currentMessageId,
                      textChunk: text,
                      thoughtChunk: thought,
                      timeToFirstToken: firstTokenElapsed,
                    ),
                  );
                }
              }
            case rt.StreamingEventType.fullModelMessage:
              final message = event.data as rt.ModelMessage;
              if (message.functionCalls.isEmpty) finalResponse = message;
            case rt.StreamingEventType.functionCallRequest:
              // Handled by beforeToolCall hook
              break;
            case rt.StreamingEventType.functionCallResult:
              // Handled by gateway execution
              break;
            default:
              break;
          }
        },
        onError: (Object err, StackTrace st) async {
          if (handlingError) return;
          handlingError = true;
          final effectiveErr = persistenceError ?? err;
          final effectiveSt = persistenceStackTrace ?? st;
          final isCancelled =
              effectiveErr is rt.AgentException &&
                  effectiveErr.code == rt.AgentExceptionCode.cancelled ||
              persistenceError == null &&
                  (effectiveCancelToken.isCancelled ||
                      (err is DioException &&
                          err.type == DioExceptionType.cancel));

          if (!eventController.isClosed) {
            if (isCancelled) {
              try {
                final partial = activeTurnPersisted
                    ? null
                    : await persistPartialOnCancel();
                emit(
                  AgentRunCancelledEvent(
                    runId: runId,
                    sessionId: sessionId,
                    reason: err.toString(),
                    partialMessage: partial,
                  ),
                );
              } catch (saveError, saveSt) {
                emit(
                  AgentRunFailedEvent(
                    runId: runId,
                    sessionId: sessionId,
                    error: saveError,
                    stackTrace: saveSt,
                  ),
                );
              }
            } else {
              final errMsg = persistenceError == null
                  ? await persistErrorAssistant(effectiveErr)
                  : null;
              emit(
                AgentRunFailedEvent(
                  runId: runId,
                  sessionId: sessionId,
                  error: effectiveErr,
                  stackTrace: effectiveSt,
                  errorMessage: errMsg,
                ),
              );
            }
            if (!eventController.isClosed) await eventController.close();
          }
          await cleanup();
        },
        onDone: () async {
          if (handlingError) return;
          if (!eventController.isClosed) {
            emit(
              AgentRunCompletedEvent(
                runId: runId,
                sessionId: sessionId,
                finalResponse: finalResponse,
              ),
            );
            await eventController.close();
          }
          await cleanup();
        },
        cancelOnError: true,
      );
    }

    // 2. The incremental writer always needs the revision, even for an
    // empty history. Legacy in-process sessions can start synchronously.
    final tools = gateway.getTools(runId: runId, sessionId: sessionId);
    final split = _splitHistory(historyMessages, userPrompt);

    if (effectiveStore == null ||
        (invocations == null &&
            effectiveStore is! IncrementalSessionStore &&
            split.priorMessages.isEmpty)) {
      final seededHistory = sanitizeLLMMessages(
        _convertHistoryToLLMMessages(split.priorMessages),
      );
      startAgent(
        agentState: rt.AgentState(
          sessionId: sessionId,
          history: rt.AgentMessageHistory(messages: seededHistory),
        ),
        inputMessages: [?split.newUserMessage],
        systemPrompts: split.systemPrompts,
        tools: tools,
      );
    } else {
      unawaited(() async {
        try {
          final prepared = await metrics.measure(
            'state_load',
            () =>
                _prepareAgentStateFromStore(sessionId: sessionId, split: split),
          );
          rt.ModelMessage? retrieved;
          final marker = prepared.agentState.metadata['runCheckpoint'];
          if (marker is Map &&
              marker['runId'] == runId &&
              marker['resume'] == true &&
              marker['phase'] == 'generating' &&
              marker['providerId'] is String) {
            final id = marker['providerId'] as String;
            final target = [modelConfig, ...modelConfig.fallbackTargets]
                .where(
                  (t) =>
                      t.routeIdentity == marker['targetIdentity'] &&
                      t.retainProviderResponse,
                )
                .single;
            final lookup = RepositoryAgentLlmClient(
              config: target,
              remoteRepository: remoteRepository,
              conversationId: sessionId,
              runId: runId,
              generationId: '$runId:retrieve:${marker['attempt']}',
              retrieveResponseId: id,
            );
            retrieved = (await lookup.generate(
              const [],
              modelConfig: rt.ModelConfig(model: target.routeModel),
              cancelToken: effectiveCancelToken,
            )).copyWith(responseId: id);
            // The lookup confirms terminal provider status. Its input used
            // pending placeholders, so only a fresh call can finalize the run.
            if (marker['discardReadPlan'] == true) {
              retrieved = null;
              prepared.agentState.currentLoopCount++;
              prepared.agentState.totalLoopCount++;
              metrics.add('read_waits');
            }
          }
          startAgent(
            agentState: prepared.agentState,
            snapshot: prepared.snapshot,
            inputMessages: prepared.inputMessages,
            systemPrompts: split.systemPrompts,
            tools: tools,
            retrieved: retrieved,
          );
        } catch (err, st) {
          if (!eventController.isClosed) {
            emit(
              AgentRunFailedEvent(
                runId: runId,
                sessionId: sessionId,
                error: persistenceError ?? err,
                stackTrace: persistenceStackTrace ?? st,
              ),
            );
            await eventController.close();
          }
          await cleanup();
        }
      }());
    }

    return eventController.stream;
  }

  ({
    List<app_msg.Message> priorMessages,
    rt.UserMessage? newUserMessage,
    List<String> systemPrompts,
  })
  _splitHistory(List<app_msg.Message> historyMessages, String userPrompt) {
    final systemPrompts = [
      for (final m in historyMessages.whereType<app_msg.SystemMessage>())
        if (m.content.trim().isNotEmpty) m.content,
    ];

    final nonSystem = historyMessages
        .where((m) => m is! app_msg.SystemMessage)
        .toList();
    app_msg.UserMessage? trailingUser;
    List<app_msg.Message> priorMessages = nonSystem;
    if (nonSystem.isNotEmpty && nonSystem.last is app_msg.UserMessage) {
      trailingUser = nonSystem.last as app_msg.UserMessage;
      priorMessages = nonSystem.sublist(0, nonSystem.length - 1);
    }

    final rt.UserMessage? newUserMessage = trailingUser != null
        ? _toDacUserMessage(trailingUser)
        : (userPrompt.isNotEmpty
              ? rt.UserMessage([rt.TextPart(userPrompt)])
              : null);

    return (
      priorMessages: priorMessages,
      newUserMessage: newUserMessage,
      systemPrompts: systemPrompts,
    );
  }

  /// Loads persisted [rt.AgentState] if available, or seeds one cleanly from
  /// [split.priorMessages] (sanitizing any legacy orphaned tool responses or
  /// dangling tool calls).
  Future<
    ({
      rt.AgentState agentState,
      List<rt.LLMMessage> inputMessages,
      SessionSnapshot? snapshot,
    })
  >
  _prepareAgentStateFromStore({
    required String sessionId,
    required ({
      List<app_msg.Message> priorMessages,
      rt.UserMessage? newUserMessage,
      List<String> systemPrompts,
    })
    split,
  }) async {
    rt.AgentState? loadedState;
    final store = sessionStore;
    SessionSnapshot? snapshot;
    if (store != null) {
      if (store is IncrementalSessionStore) {
        snapshot = await store.readSnapshot(sessionId);
      }
      final raw = snapshot == null
          ? await store.loadAgentState(sessionId)
          : snapshot.head;
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          final decoded = snapshot == null
              ? jsonDecode(raw)
              : snapshot.decode();
          if (decoded is Map<String, dynamic>) {
            loadedState = rt.AgentState.fromJson(decoded);
          }
        } catch (_) {
          // Legacy corrupt state can be reseeded. Never discard incomplete
          // incremental state: it may contain the only recovery checkpoint.
          if ((snapshot?.chunks ?? 0) > 0) rethrow;
          loadedState = null;
        }
      }
    }

    if (loadedState != null && loadedState.sessionId == sessionId) {
      final sanitized = sanitizeLLMMessages(loadedState.history.messages);
      if (snapshot != null &&
          snapshot.chunks != null &&
          (sanitized.length != loadedState.history.messages.length ||
              sanitized.indexed.any(
                (e) => !identical(e.$2, loadedState!.history.messages[e.$1]),
              ))) {
        snapshot = snapshot.reset;
      }
      loadedState.history.messages
        ..clear()
        ..addAll(sanitized);

      final inputMessages = <rt.LLMMessage>[];
      final newUser = split.newUserMessage;
      if (newUser != null &&
          !_sameTrailingUserMessage(loadedState.history.messages, newUser)) {
        inputMessages.add(newUser);
      }
      return (
        agentState: loadedState,
        inputMessages: inputMessages,
        snapshot: snapshot,
      );
    }

    final seededHistory = sanitizeLLMMessages(
      _convertHistoryToLLMMessages(split.priorMessages),
    );
    final agentState = rt.AgentState(
      sessionId: sessionId,
      history: rt.AgentMessageHistory(messages: seededHistory),
    );
    return (
      agentState: agentState,
      inputMessages: [?split.newUserMessage],
      snapshot: snapshot?.reset,
    );
  }

  static String _cleanErrorText(Object error) {
    final raw = error is rt.AgentException && error.error != null
        ? error.error.toString()
        : (error is rt.AgentException ? error.message : error.toString());
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Unknown error';
    const prefixes = ['RemoteLlmException: ', 'Exception: '];
    for (final prefix in prefixes) {
      if (trimmed.startsWith(prefix)) {
        return trimmed.substring(prefix.length).trim();
      }
    }
    return trimmed;
  }

  bool _sameTrailingUserMessage(
    List<rt.LLMMessage> history,
    rt.UserMessage candidate,
  ) {
    if (history.isEmpty) return false;
    final last = history.last;
    if (last is! rt.UserMessage) return false;
    return jsonEncode(last.toJson()) == jsonEncode(candidate.toJson());
  }

  rt.UserMessage _toDacUserMessage(app_msg.UserMessage msg) {
    final images = msg.inlineImages;
    final text = msg.contentWithAttachments(includeImages: images.isEmpty);
    final parts = <rt.UserContentPart>[
      if (text.isNotEmpty) rt.TextPart(text),
      for (final img in images)
        rt.ImagePart(base64Encode(img.bytes), img.mimeType),
    ];
    return rt.UserMessage(parts.isEmpty ? [rt.TextPart('')] : parts);
  }

  List<rt.LLMMessage> _convertHistoryToLLMMessages(
    List<app_msg.Message> history,
  ) {
    final messages = <rt.LLMMessage>[];
    // Chat rows are chronological. A slow read can arrive after a later
    // assistant turn. Match its stable invocation projection before sanitizing.
    final receipts = <String, app_msg.ToolResponseMessage>{};
    final legacy = <String>{};
    for (final item in history.whereType<app_msg.ToolResponseMessage>()) {
      final ref = AgentMessageMetadata.decode(item.agentMetadata)?.receiptId;
      if (ref == null) {
        legacy.add(item.id);
      } else {
        receipts[ref] = item;
      }
    }
    void addResult(app_msg.ToolResponseMessage msg) {
      final callId = msg.toolCallId;
      if (callId == null || callId.isEmpty) return;
      messages.add(
        rt.FunctionExecutionResultMessage(
          results: [
            rt.FunctionExecutionResult(
              id: callId,
              name: msg.toolName,
              arguments: '',
              isError: msg.isError,
              content: [rt.TextPart(msg.content)],
            ),
          ],
        ),
      );
    }

    for (final msg in history) {
      if (msg is app_msg.UserMessage) {
        messages.add(_toDacUserMessage(msg));
      } else if (msg is app_msg.AssistantMessage) {
        if (_isTransientErrorPlaceholder(msg)) continue;
        final metadata = msg.agentMetadata != null
            ? AgentMessageMetadata.decode(msg.agentMetadata!)
            : null;

        final functionCalls =
            metadata?.toolCalls
                .map(
                  (tc) => rt.FunctionCall(
                    id: (tc['id'] as String?) ?? '',
                    name: (tc['name'] as String?) ?? '',
                    arguments: tc['arguments'] is String
                        ? tc['arguments'] as String
                        : jsonEncode(tc['arguments'] ?? {}),
                  ),
                )
                .where((fc) => fc.id.isNotEmpty && fc.name.isNotEmpty)
                .toList() ??
            const <rt.FunctionCall>[];

        if (msg.content.trim().isEmpty &&
            (msg.thinkingContent?.trim().isEmpty ?? true) &&
            functionCalls.isEmpty) {
          continue;
        }

        messages.add(
          rt.ModelMessage(
            textOutput: msg.content.isNotEmpty ? msg.content : null,
            thought: msg.thinkingContent,
            thoughtSignature: metadata?.thoughtSignature,
            functionCalls: functionCalls,
            model: metadata?.model ?? 'assistant',
          ),
        );
        for (final call
            in metadata?.toolCalls ?? const <Map<String, dynamic>>[]) {
          final receipt = receipts[call['receiptId']];
          if (receipt != null &&
              receipt.conversationId == msg.conversationId &&
              receipt.toolName == call['name'] &&
              receipt.toolCallId == call['id']) {
            receipts.remove(call['receiptId']);
            addResult(receipt);
          }
        }
      } else if (msg is app_msg.ToolResponseMessage && legacy.remove(msg.id)) {
        // Legacy turns without a receipt reference still use adjacency.
        addResult(msg);
      }
    }

    return messages;
  }

  static bool _isTransientErrorPlaceholder(app_msg.AssistantMessage msg) {
    if (msg.completedSuccessfully) return false;
    final trimmed = msg.content.trimLeft();
    return trimmed.startsWith('API error:') ||
        trimmed.startsWith('Generation error:');
  }

  /// Ensures strict pairing between `ModelMessage.functionCalls` and
  /// immediately following `FunctionExecutionResultMessage` items.
  ///
  /// - Drops orphaned `FunctionExecutionResultMessage` entries with no
  ///   matching `FunctionCall.id` in the preceding `ModelMessage`.
  /// - Strips unmatched `FunctionCall`s from a `ModelMessage` that were never
  ///   answered by a following tool result (e.g. after a crash or cancel).
  /// - Merges consecutive `FunctionExecutionResultMessage`s belonging to the
  ///   same preceding `ModelMessage` into a single properly paired message.
  static List<rt.LLMMessage> sanitizeLLMMessages(List<rt.LLMMessage> raw) =>
      rt.MessageTransformer.sanitize(raw);

  static int _estimateContextTokens(List<app_msg.Message> messages) {
    var total = 0;
    for (final message in messages) {
      if (message is app_msg.AssistantMessage && message.isStreaming) continue;
      final content = switch (message) {
        final app_msg.UserMessage user => user.contentWithAttachments(),
        final app_msg.ToolResponseMessage tool =>
          'Tool response from ${tool.toolName}:\n${tool.content}',
        _ => message.content,
      };
      total += _estimateTokenCount(content);
    }
    return total;
  }

  static int _estimateTokenCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return (trimmed.length / 4).ceil();
  }
}
