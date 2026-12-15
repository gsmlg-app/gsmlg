import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show CancelToken, DioException, DioExceptionType;

import 'event.dart';
import 'exception.dart';
import 'hook.dart';
import 'message.dart';
import 'metrics.dart';
import 'message_transformer.dart';
import 'provider.dart';
import 'state.dart';
import 'tool.dart';
import 'turn_state.dart';

part 'tool_batch.dart';

/// Core agent execution loop inspired by `Sigma.Agent`.
///
/// Responsibilities:
/// - Owns and mutates [state] (`AgentState`) across model and tool turns.
/// - Drives an explicit [TurnState] lifecycle (`streamingProvider` ->
///   `runningTools` -> `completed` / `failed` / `cancelled`).
/// - Applies [MessageTransformer.sanitize] before every provider call and
///   before persisting state so orphaned tool outputs or unanswered calls can
///   never reach providers.
/// - Persists [state] via [autoSaveState] at safe turn boundaries.
class AgentRuntime {
  AgentRuntime({
    required this.name,
    required this.client,
    required this.modelConfig,
    required this.state,
    this.systemPrompts = const [],
    this.tools = const [],
    this.toolChoice,
    this.hooks = const [],
    this.autoSaveState,
    this.rejectToolCall,
    this.maxTurns = 20,
    AgentMetrics? metrics,
    this.readOverlapGrace = const Duration(seconds: 1),
  }) : metrics = metrics ?? AgentMetrics();

  final AgentMetrics metrics;
  final Duration? readOverlapGrace;
  bool get hasPendingTools => state.metadata.containsKey('pendingToolBatch');

  final String name;
  final LLMClient client;
  final ModelConfig modelConfig;
  final AgentState state;
  final List<String> systemPrompts;
  final List<Tool> tools;
  final ToolChoice? toolChoice;
  final List<AgentHook> hooks;
  final FutureOr<void> Function(AgentState state)? autoSaveState;
  final Future<FunctionExecutionResult> Function(
    FunctionCall call,
    String reason,
  )?
  rejectToolCall;
  final int maxTurns;

  TurnState _turnState = TurnState.idle;
  TurnState get turnState => _turnState;

  /// Runs the model-tool iteration loop for [inputMessages], streaming
  /// [StreamingEvent]s and persisting [state] at turn boundaries.
  Stream<StreamingEvent> runStream(
    List<LLMMessage> inputMessages, {
    CancelToken? cancelToken,
    bool useStream = true,
    int? maxTurns,
    int initialTurn = 0,
    int? initialLoopCount,
    ModelMessage? committedResponse,
    bool responseAlreadyCommitted = true,
  }) {
    late final StreamController<StreamingEvent> controller;
    StreamSubscription<StreamingMessage>? providerSub;
    var subscriberCancelled = false;
    final cancelled = Completer<void>();
    void signalCancel() {
      if (!cancelled.isCompleted) cancelled.complete();
    }

    cancelToken?.whenCancel.then((_) => signalCancel());

    void emit(StreamingEvent event) {
      if (!subscriberCancelled && !controller.isClosed) {
        controller.add(event);
      }
    }

    controller = StreamController<StreamingEvent>(
      sync: true,
      onCancel: () async {
        subscriberCancelled = true;
        signalCancel();
        final sub = providerSub;
        providerSub = null;
        if (sub != null) {
          try {
            await sub.cancel();
          } catch (_) {}
        }
      },
    );

    Future<void> execute() async {
      final limit = maxTurns ?? this.maxTurns;
      _ToolBatch? pending;
      _ToolBatch? active;
      final byName = {for (final t in tools) t.name: t};
      final reads = tools.where((t) => t.independentRead).toList();

      void append(_ToolBatch batch) {
        if (!batch.complete) {
          throw StateError('Cannot commit unfinished tool results');
        }
        final results = batch.projection;
        emit(
          StreamingEvent(
            eventType: StreamingEventType.functionCallResult,
            data: results,
            turnState: _turnState,
          ),
        );
        state.history.messages.addAll([batch.model, results]);
      }

      Future<void> joinPending() async {
        final previous = pending!;
        await metrics.measure(
          'tool_join',
          () => previous.wait(cancelled.future, join: true),
        );
        _checkCancelled(cancelToken);
        if (subscriberCancelled) return;
        append(previous);
        state.metadata.remove('pendingToolBatch');
        pending = null;
      }

      AgentException? runError;
      state.isRunning = true;
      state.lastError = null;
      // A read-only plan that returned WAIT consumed a generation but did
      // not produce a canonical turn or a new invocation index.
      state.currentLoopCount =
          initialLoopCount != null && initialLoopCount > initialTurn
          ? initialLoopCount
          : initialTurn;

      if (inputMessages.isNotEmpty) {
        state.history.messages.addAll(inputMessages);
      }

      try {
        var turnIndex = initialTurn;
        while (true) {
          if (subscriberCancelled) return;
          _checkCancelled(cancelToken);
          if (state.currentLoopCount >= limit) {
            throw AgentException(
              AgentExceptionCode.loopDetection,
              'Maximum turns reached ($limit). Possible infinite loop.',
            );
          }

          _turnState = _turnState.start(
            '${state.sessionId}:turn:$turnIndex',
            turnIndex: turnIndex,
          );
          emit(
            StreamingEvent(
              eventType: StreamingEventType.turnStateChanged,
              turnState: _turnState,
            ),
          );

          // Project canonical history into sanitized provider context.
          final projection = Stopwatch()..start();
          final outstanding = pending;
          final providerMessages = _buildProviderMessages();
          if (outstanding != null) {
            providerMessages.insert(
              0,
              const SystemMessage(
                'Some reads are pending. Request only independent additional reads, '
                'never repeat a pending call. If none are needed, reply WAIT. '
                'The host will resume with the actual results before a final answer.',
              ),
            );
            providerMessages.addAll([
              outstanding.model,
              outstanding.projection,
            ]);
          }
          metrics.record('history', projection);
          var request = ModelCallRequest(
            messages: providerMessages,
            tools: outstanding == null ? tools : reads,
            modelConfig: modelConfig,
            toolChoice: toolChoice,
          );

          // A durable model response is resumed at the tool boundary. Its
          // provider and response hooks have already committed successfully.
          final replay = turnIndex == initialTurn ? committedResponse : null;
          for (final hook in replay == null ? hooks : const <AgentHook>[]) {
            final res = hook.beforeModelCall(
              ModelCallHookContext(
                agent: this,
                turnIndex: turnIndex,
                request: request,
              ),
            );
            final decision = res is Future<ModelCallHookResult>
                ? await res
                : res;
            if (decision.action == HookAction.abort) {
              throw AgentException(
                AgentExceptionCode.hookAborted,
                decision.reason ?? 'Model call aborted by hook',
                error: decision.error,
              );
            }
            if (decision.request != null) {
              request = decision.request!;
            }
          }

          if (subscriberCancelled) return;
          _checkCancelled(cancelToken);

          if (outstanding != null && outstanding.complete) {
            // A slow checkpoint or projection may have outlived the read.
            // Never pay for a plan if the real results are already available.
            await joinPending();
            if (subscriberCancelled) return;
            await _persistState('afterToolCall');
            continue;
          }

          final provider = Stopwatch()..start();
          var firstFrame = true;
          ModelMessage fullMessage;
          try {
            if (replay != null) {
              fullMessage = replay;
            } else if (useStream) {
              var acc = _ModelTurnAccumulator(model: request.modelConfig.model);
              final stream = await client.stream(
                request.messages,
                tools: request.tools.isEmpty ? null : request.tools,
                toolChoice: request.toolChoice,
                modelConfig: request.modelConfig,
                cancelToken: cancelToken,
              );
              final done = Completer<void>();
              providerSub = stream.listen(
                (frame) {
                  if (subscriberCancelled) return;
                  if (cancelToken?.isCancelled ?? false) {
                    if (!done.isCompleted) {
                      done.completeError(
                        AgentException(
                          AgentExceptionCode.cancelled,
                          'Agent cancelled by user',
                          error: cancelToken?.cancelError,
                        ),
                      );
                    }
                    return;
                  }
                  if (frame.replaceAttempt) {
                    acc = _ModelTurnAccumulator(
                      model:
                          frame.modelMessage?.model ??
                          request.modelConfig.model,
                    );
                  }
                  final chunk = frame.modelMessage;
                  if (chunk == null) return;
                  if (firstFrame) {
                    firstFrame = false;
                    metrics.record('provider_first_frame', provider);
                  }
                  acc.add(chunk);
                  // A provisional answer cannot be displayed as a final reply.
                  if (outstanding != null) return;
                  if ((chunk.textOutput?.isNotEmpty ?? false) ||
                      (chunk.thought?.isNotEmpty ?? false)) {
                    emit(
                      StreamingEvent(
                        eventType: StreamingEventType.modelChunkMessage,
                        data: chunk,
                        turnState: _turnState,
                      ),
                    );
                  }
                },
                onError: (Object err, StackTrace st) {
                  if (!done.isCompleted) done.completeError(err, st);
                },
                onDone: () {
                  if (!done.isCompleted) done.complete();
                },
                cancelOnError: true,
              );
              try {
                await Future.any([done.future, cancelled.future]);
              } finally {
                final sub = providerSub;
                providerSub = null;
                if (sub != null) {
                  try {
                    await sub.cancel();
                  } catch (_) {}
                }
              }
              if (subscriberCancelled) return;
              _checkCancelled(cancelToken);
              fullMessage = acc.build();
            } else {
              fullMessage = await client.generate(
                request.messages,
                tools: request.tools.isEmpty ? null : request.tools,
                toolChoice: request.toolChoice,
                modelConfig: request.modelConfig,
                cancelToken: cancelToken,
              );
            }
          } finally {
            if (replay == null) metrics.record('provider', provider);
          }
          state.currentLoopCount++;
          final previouslyCounted = replay != null && responseAlreadyCommitted;
          if (!previouslyCounted) state.totalLoopCount++;
          if (!previouslyCounted && fullMessage.usage != null) {
            state.usages.add(fullMessage.usage!);
          }

          // Allow at most one overlapping turn. Plain answers and any
          // mutation proposed from incomplete evidence are discarded.
          if (outstanding != null &&
              !outstanding.accepts(fullMessage.functionCalls, request.tools)) {
            metrics.add('read_waits');
            await joinPending();
            if (subscriberCancelled) return;
            await _persistState('afterToolCall');
            continue;
          }

          if (outstanding != null) metrics.add('read_overlaps');
          for (final hook in previouslyCounted ? const <AgentHook>[] : hooks) {
            final decision = await hook.afterModelCall(
              ModelResponseHookContext(
                agent: this,
                turnIndex: turnIndex,
                response: fullMessage,
              ),
            );
            if (decision.action == HookAction.abort) {
              throw AgentException(
                AgentExceptionCode.hookAborted,
                decision.reason ?? 'Model response aborted by hook',
                error: decision.error,
              );
            }
            if (decision.response != null) {
              fullMessage = decision.response!;
            }
          }

          emit(
            StreamingEvent(
              eventType: StreamingEventType.fullModelMessage,
              data: fullMessage,
              turnState: _turnState,
            ),
          );

          final calls = fullMessage.functionCalls;
          if (calls.isEmpty) {
            state.history.messages.add(fullMessage);
            _turnState = _turnState.transition(TurnPhase.completed);
            emit(
              StreamingEvent(
                eventType: StreamingEventType.turnStateChanged,
                turnState: _turnState,
              ),
            );
            break;
          }

          // Tool execution phase.
          _turnState = _turnState.transition(TurnPhase.runningTools);
          emit(
            StreamingEvent(
              eventType: StreamingEventType.turnStateChanged,
              turnState: _turnState,
            ),
          );
          emit(
            StreamingEvent(
              eventType: StreamingEventType.functionCallRequest,
              data: calls,
              turnState: _turnState,
            ),
          );

          final prep = Stopwatch()..start();
          final preparedCalls = <FunctionCall>[];
          final refusals = <int, String>{};
          for (final call in calls) {
            var effectiveCall = call;
            for (final hook in hooks) {
              final decision = await hook.beforeToolCall(
                ToolCallHookContext(
                  agent: this,
                  turnIndex: turnIndex,
                  call: effectiveCall,
                ),
              );
              if (decision.action == HookAction.abort) {
                if (rejectToolCall != null) {
                  refusals[preparedCalls.length] =
                      decision.reason ?? 'Tool call denied by hook';
                  break;
                }
                throw AgentException(
                  AgentExceptionCode.hookAborted,
                  decision.reason ?? 'Tool call aborted by hook',
                  error: decision.error,
                );
              }
              if (decision.call != null) {
                effectiveCall = decision.call!;
              }
            }
            if (outstanding != null &&
                (effectiveCall != call ||
                    byName[effectiveCall.name]?.independentRead != true)) {
              throw AgentException(
                AgentExceptionCode.hookAborted,
                'Cannot redirect a read while another batch is pending',
              );
            }
            preparedCalls.add(effectiveCall);
          }

          metrics.record('tool_prepare', prep);
          final batchId = '${state.sessionId}:batch:$turnIndex';
          final independent =
              refusals.isEmpty &&
              preparedCalls.every(
                (call) => byName[call.name]?.independentRead == true,
              );
          final canYield =
              independent &&
              outstanding == null &&
              preparedCalls.length > 1 &&
              state.currentLoopCount + 1 < limit;
          final batch = active = _ToolBatch(
            fullMessage,
            preparedCalls,
            canYield ? readOverlapGrace : null,
          );
          _dispatchTools(batch, byName, refusals, batchId, cancelToken);
          await metrics.measure(
            'tool_batch',
            // Cancellation can detach a read. Drain mutations before
            // releasing their resources, even when one of them fails.
            () => batch.wait(independent ? cancelled.future : null),
          );
          _checkCancelled(cancelToken);
          if (subscriberCancelled) return;
          if (!batch.complete) {
            pending = batch;
            state.metadata['pendingToolBatch'] = {
              'turn': turnIndex + 1,
              'model': fullMessage.toJson(),
            };
            metrics.add('read_yields');
          } else {
            if (outstanding != null) await joinPending();
            if (subscriberCancelled) return;
            append(batch);
            await _persistState('afterToolCall');
          }
          active = null;
          if (subscriberCancelled) return;
          _checkCancelled(cancelToken);
          turnIndex++;
        }
      } on AgentException catch (e, st) {
        runError = e;
        state.lastError = e.error?.toString() ?? e.message;
        _turnState = _turnState.transition(
          e.code == AgentExceptionCode.cancelled
              ? TurnPhase.cancelled
              : TurnPhase.failed,
        );
        if (!subscriberCancelled && !controller.isClosed) {
          controller.addError(e, st);
        }
      } on DioException catch (e, st) {
        final cancelled =
            (cancelToken?.isCancelled ?? false) ||
            e.type == DioExceptionType.cancel;
        runError = AgentException(
          cancelled ? AgentExceptionCode.cancelled : AgentExceptionCode.unknown,
          cancelled ? 'Agent cancelled by user' : 'Agent run failed: $e',
          error: e,
          stackTrace: st,
        );
        state.lastError = e.message ?? e.toString();
        _turnState = _turnState.transition(
          cancelled ? TurnPhase.cancelled : TurnPhase.failed,
        );
        if (!subscriberCancelled && !controller.isClosed) {
          controller.addError(runError, st);
        }
      } catch (e, st) {
        final cancelled = cancelToken?.isCancelled ?? false;
        runError = AgentException(
          cancelled ? AgentExceptionCode.cancelled : AgentExceptionCode.unknown,
          cancelled ? 'Agent cancelled by user' : 'Agent run failed',
          error: e,
          stackTrace: st,
        );
        state.lastError = e.toString();
        _turnState = _turnState.transition(
          cancelled ? TurnPhase.cancelled : TurnPhase.failed,
        );
        if (!subscriberCancelled && !controller.isClosed) {
          controller.addError(runError, st);
        }
      } finally {
        active?.close();
        pending?.close();
        state.isRunning = false;
        try {
          await _persistState('finally', runError: runError);
        } catch (e, st) {
          if (runError == null &&
              !subscriberCancelled &&
              !controller.isClosed) {
            controller.addError(e, st);
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }

    unawaited(execute());
    return controller.stream;
  }

  final _canonical = <LLMMessage>[];

  // Reuse only a complete, previously sanitized prefix. The caller may have
  // replaced history during recovery or a hook, so never infer reuse by length.
  List<LLMMessage> _sanitize() {
    final raw = state.history.messages;
    for (var i = 0; i < _canonical.length; i++) {
      if (i >= raw.length || !identical(_canonical[i], raw[i])) {
        _canonical.clear();
        break;
      }
    }
    if (raw.length > _canonical.length) {
      final suffix = raw.sublist(_canonical.length);
      final clean = MessageTransformer.sanitize(suffix);
      _canonical.addAll(clean);
      if (clean.length != suffix.length ||
          clean.indexed.any((e) => !identical(e.$2, suffix[e.$1]))) {
        return _canonical;
      }
    }
    return raw;
  }

  late final _instructions = [
    for (final prompt in systemPrompts)
      if (prompt.trim().isNotEmpty) SystemMessage(prompt),
  ];

  List<LLMMessage> _buildProviderMessages() => [
    ..._instructions,
    ..._sanitize(),
  ];

  void _dispatchTools(
    _ToolBatch batch,
    Map<String, Tool> toolsByName,
    Map<int, String> refusals,
    String batchId,
    CancelToken? cancelToken,
  ) {
    for (final (index, call) in batch.calls.indexed) {
      final toolContext = AgentCallToolContext(
        state: state,
        agent: this,
        batchCallId: batchId,
        callId: call.id,
        cancelToken: cancelToken,
        backendStarted: () => batch.started(index),
      );
      final reason = refusals[index];
      final task = runZoned(
        () => reason != null
            ? rejectToolCall!(call, reason)
            : _executeSingleTool(call, toolsByName[call.name], cancelToken),
        zoneValues: {AgentCallToolContext.zoneKey: toolContext},
      );
      batch.submit(index, task);
    }
  }

  Future<FunctionExecutionResult> _executeSingleTool(
    FunctionCall call,
    Tool? tool,
    CancelToken? cancelToken,
  ) async {
    _checkCancelled(cancelToken);
    if (tool == null) {
      if (rejectToolCall case final reject?) {
        return reject(call, 'Unknown tool: ${call.name}');
      }
      return FunctionExecutionResult(
        id: call.id,
        name: call.name,
        arguments: call.arguments,
        isError: true,
        content: [TextPart('Unknown tool: ${call.name}')],
      );
    }

    Map<String, dynamic> args;
    try {
      final decoded = call.arguments.trim().isEmpty
          ? const <String, dynamic>{}
          : jsonDecode(call.arguments);
      if (decoded is Map<String, dynamic>) {
        args = decoded;
      } else if (decoded is Map) {
        args = decoded.cast<String, dynamic>();
      } else {
        args = {'value': decoded};
      }
    } catch (_) {
      args = {'raw': call.arguments};
    }

    final raw = await tool.executable(args);
    if (raw is AgentToolResult) {
      return FunctionExecutionResult(
        id: call.id,
        name: call.name,
        arguments: call.arguments,
        isError: raw.isError,
        content: raw.toContentParts(),
      );
    }
    final text = raw is String ? raw : jsonEncode(raw);
    return FunctionExecutionResult(
      id: call.id,
      name: call.name,
      arguments: call.arguments,
      isError: false,
      content: [TextPart(text)],
    );
  }

  Future<void> _persistState(String reason, {AgentException? runError}) async {
    final context = StatePersistenceHookContext(
      this,
      reason: reason,
      runError: runError,
    );
    for (final hook in hooks) {
      final decision = await hook.beforePersistState(context);
      switch (decision.action) {
        case StatePersistenceHookAction.skip:
          return;
        case StatePersistenceHookAction.abort:
          throw AgentException(
            AgentExceptionCode.persistenceError,
            decision.reason ?? 'State persistence aborted by hook',
            error: decision.error,
          );
        case StatePersistenceHookAction.proceed:
          break;
      }
    }

    // Always sanitize before persisting canonical state.
    final sanitized = _sanitize();
    if (!identical(sanitized, state.history.messages)) {
      state.history.messages
        ..clear()
        ..addAll(sanitized);
    }

    if (autoSaveState != null) {
      await autoSaveState!(state);
    }

    for (final hook in hooks) {
      await hook.afterPersistState(context);
    }
  }

  void _checkCancelled(CancelToken? cancelToken) {
    if (cancelToken?.isCancelled ?? false) {
      throw AgentException(
        AgentExceptionCode.cancelled,
        'Agent cancelled by user',
        error: cancelToken?.cancelError,
      );
    }
  }
}

class _ModelTurnAccumulator {
  _ModelTurnAccumulator({required this.model});

  String model;
  final _text = StringBuffer();
  final _thought = StringBuffer();
  final _calls = <FunctionCall>[];
  String? _thoughtSignature;
  String? _responseId;
  String? _stopReason;
  ModelUsage? _usage;

  void add(ModelMessage chunk) {
    model = chunk.model;
    if (chunk.textOutput != null) _text.write(chunk.textOutput);
    if (chunk.thought != null) _thought.write(chunk.thought);
    if (chunk.functionCalls.isNotEmpty) _calls.addAll(chunk.functionCalls);
    if (chunk.thoughtSignature != null) {
      _thoughtSignature = chunk.thoughtSignature;
    }
    if (chunk.responseId != null) _responseId = chunk.responseId;
    if (chunk.stopReason != null) _stopReason = chunk.stopReason;
    if (chunk.usage != null) _usage = chunk.usage;
  }

  ModelMessage build() {
    final text = _text.toString();
    final thought = _thought.toString();
    return ModelMessage(
      model: model,
      textOutput: text.isNotEmpty ? text : null,
      thought: thought.isNotEmpty ? thought : null,
      thoughtSignature: _thoughtSignature,
      functionCalls: List<FunctionCall>.unmodifiable(_calls),
      responseId: _responseId,
      stopReason: _stopReason ?? (_calls.isNotEmpty ? 'tool_calls' : 'stop'),
      usage: _usage,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }
}
