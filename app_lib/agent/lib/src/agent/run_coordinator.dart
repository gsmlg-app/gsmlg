import 'dart:async';
import 'dart:convert';

import 'package:app_database/app_database.dart';
import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/drift.dart';

import '../isolate/wire.dart';
import '../models/message.dart';
import '../models/inference.dart';
import '../models/conversation.dart';
import '../repositories/chat_storage_repository.dart';
import '../services/invocation_journal.dart';
import '../models/model_config.dart';
import '../models/wire_codecs.dart';
import 'agent_event.dart';
import 'agent_invocation.dart';
import 'run_history.dart';
import 'child_run_service.dart' show recordedChildSummary;
import 'agent_runner.dart';

/// The single desktop host owns one coordinator for the life of its database.
/// Worker subscriptions belong to this service. Consumers can replay or leave
/// without holding a worker ACK or cancelling the request.
class RunCoordinator implements AgentRunner {
  RunCoordinator(this.db, this.runner);

  final AppDatabase db;
  final AgentRunner runner;
  final _sessions = <String, Future<void>>{};
  final _claims = <String, int>{};
  final _live = StreamController<_Notification>.broadcast(sync: true);
  late final Future<void> _legacyCleanup = ChatStorageRepository(
    db,
  ).redactLegacyOrphans();
  Future<void>? _recovery;
  bool _closed = false;

  Future<AgentRunTableData?> _get(String id) => (db.select(
    db.agentRunTable,
  )..where((r) => r.runId.equals(id))).getSingleOrNull();

  Stream<({String sessionId, String runId})> get settledRuns => _live.stream
      .where((update) => _terminal(update.event) != null)
      .map(
        (update) =>
            (sessionId: update.event.sessionId, runId: update.event.runId),
      );

  Future<List<Message>> requestHistory(AgentRunTableData row) =>
      RunHistory(db).load(row.sessionId, jsonDecode(row.requestJson) as Map);

  Future<void> start() => _recovery ??= _recover();

  Future<void> _recover() async {
    await _legacyCleanup;
    final interrupted = await (db.select(
      db.agentRunTable,
    )..where((r) => r.status.equals('active'))).get();
    for (final row in interrupted) {
      final error = await _recoverRun(row);
      if (error == null) continue;
      await _commit(
        row,
        AgentRunFailedEvent(
          runId: row.runId,
          sessionId: row.sessionId,
          error: RemoteAgentError(type: 'HostInterrupted', message: error),
        ),
        status: 'interrupted',
      );
    }
    final pending =
        await (db.selectOnly(db.agentRunTable, distinct: true)
              ..addColumns([db.agentRunTable.sessionId])
              ..where(db.agentRunTable.status.equals('queued')))
            .get();
    for (final row in pending) {
      _wake(row.read(db.agentRunTable.sessionId)!);
    }
  }

  /// Only the coordinator may reassign a run. Its last saved pre-provider
  /// history and exact tool plan are independent of the widget transcript.
  Future<String?> _recoverRun(AgentRunTableData row) async {
    if (row.stopRequested) return 'The host stopped during cancellation.';
    final unknown =
        await (db.select(db.agentInvocationTable)..where(
              (i) =>
                  i.runId.equals(row.runId) &
                  i.status.isIn(['executing', 'outcomeUnknown']) &
                  i.receiptJson.isNull(),
            ))
            .get();
    final unresolved = <String>[];
    for (final invocation in unknown) {
      if (!await _reconcileChild(row, invocation)) {
        unresolved.add('${invocation.toolName} (${invocation.invocationId})');
      }
    }
    if (unresolved.isNotEmpty) {
      return 'Verify the external outcome of ${unresolved.join(", ")} before resuming.';
    }
    final storage = ChatStorageRepository(db);
    final String? raw;
    try {
      raw = await storage.loadAgentState(row.sessionId);
    } on StateError {
      return 'The saved session transcript is incomplete.';
    } on FormatException {
      return 'The saved session transcript is unreadable.';
    }
    if (raw == null) {
      return 'The host exited before a recoverable turn checkpoint was saved.';
    }
    final Object? state;
    try {
      state = jsonDecode(raw);
    } on FormatException {
      return 'The saved turn checkpoint is unreadable.';
    }
    final metadata = state is Map ? state['metadata'] : null;
    final marker = metadata is Map ? metadata['runCheckpoint'] : null;
    if (marker is! Map ||
        marker['schemaVersion'] != 1 ||
        marker['runId'] != row.runId ||
        marker['turn'] is! int ||
        marker['attempt'] is! int ||
        marker['turn'] < 0 ||
        marker['attempt'] < 0) {
      return 'The interrupted run has no matching turn checkpoint.';
    }
    final recoveredMessages = <ToolResponseMessage>[];
    if (metadata is Map && metadata.containsKey('pendingToolBatch')) {
      final batch = metadata['pendingToolBatch'];
      if (batch is! Map ||
          batch['turn'] != marker['turn'] ||
          batch['model'] is! Map<String, dynamic> ||
          !{'generating', 'planned'}.contains(marker['phase'])) {
        return 'Invalid pending read checkpoint.';
      }
      // The provisional model projection is never canonical. Rebuild only
      // from matching durable receipts, never repeat an uncertain operation.
      final history = (state as Map)['history'];
      if (history is! Map || history['messages'] is! List) {
        return 'Missing history for pending reads.';
      }
      try {
        final model = rt.ModelMessage.fromJson(batch['model']);
        final results = <rt.FunctionExecutionResult>[];
        for (final call in model.functionCalls) {
          final id = "${batch['turn']}:${call.id}";
          final invocation =
              await (db.select(db.agentInvocationTable)..where(
                    (t) =>
                        t.runId.equals(row.runId) &
                        t.sessionId.equals(row.sessionId) &
                        t.invocationId.equals(id) &
                        t.toolName.equals(call.name),
                  ))
                  .getSingleOrNull();
          if (invocation?.receiptJson == null) {
            return 'Missing receipt for pending read $id.';
          }
          final receipt = ToolInvocationReceipt.fromJson(
            jsonDecode(invocation!.receiptJson!),
          );
          if (receipt.runId != row.runId ||
              receipt.invocationId != id ||
              !{
                InvocationStatus.succeeded,
                InvocationStatus.failed,
              }.contains(receipt.status) ||
              receipt.status.name != invocation.status ||
              receipt.toolName != call.name ||
              receipt.callId != call.id ||
              receipt.arguments !=
                  jsonEncode(
                    jsonDecode(
                      call.arguments.trim().isEmpty ? '{}' : call.arguments,
                    ),
                  )) {
            return 'Mismatched receipt for pending read $id.';
          }
          final message = receipt.toMessage(row.sessionId);
          recoveredMessages.add(message);
          results.add(
            rt.FunctionExecutionResult(
              id: call.id,
              name: call.name,
              arguments: call.arguments,
              isError: receipt.isError,
              content: [rt.TextPart(message.content)],
            ),
          );
        }
        if (results.isEmpty) return 'Missing pending read calls.';
        (history['messages'] as List).addAll([
          model.toJson(),
          rt.FunctionExecutionResultMessage(results: results).toJson(),
        ]);
        metadata.remove('pendingToolBatch');
        if (marker['phase'] == 'generating' && marker['providerId'] != null) {
          marker['discardReadPlan'] = true;
        }
      } on TypeError {
        return 'Malformed pending read checkpoint.';
      } on FormatException {
        return 'Malformed pending read receipt.';
      }
    }
    final phase = marker['phase'];
    rt.ModelMessage? captured;
    if (phase == 'finished' || phase == 'planned') {
      final response = marker['response'];
      if (response is! Map<String, dynamic>) {
        return 'The saved turn is missing its model response.';
      }
      try {
        captured = rt.ModelMessage.fromJson(response);
      } on TypeError {
        return 'The saved model response is unreadable.';
      }
    }
    if (phase == 'finished') {
      await _commit(
        row,
        AgentRunCompletedEvent(
          runId: row.runId,
          sessionId: row.sessionId,
          finalResponse: captured,
        ),
        status: 'completed',
      );
      return null;
    }
    if (!['planned', 'generating', 'ready'].contains(phase) ||
        marker['attempt'] >= 3) {
      return 'The turn cannot restart within the recovery budget.';
    }
    if (phase == 'generating') {
      final request = jsonDecode(row.requestJson) as Map<String, dynamic>;
      final target = modelConfigFromWire(
        request['modelConfig'] as Map<String, dynamic>,
      );
      final selected = marker['targetIdentity'];
      final candidates = [target, ...target.fallbackTargets].where(
        (candidate) => selected == null || candidate.routeIdentity == selected,
      );
      if (candidates.isEmpty) return 'The selected inference target changed.';
      if (marker['providerId'] == null &&
          candidates.any(
            (t) =>
                t.inferenceMode == ChatInferenceMode.remote &&
                t.remoteApiType == RemoteLlmApiType.openAiResponses,
          )) {
        return 'The interrupted Responses request has no confirmed terminal outcome. Verify its provider status before retrying.';
      }
    }
    await db.transaction(() async {
      final changed =
          await (db.update(db.agentRunTable)..where(
                (r) =>
                    r.runId.equals(row.runId) &
                    r.ownerEpoch.equals(row.ownerEpoch) &
                    r.status.equals('active') &
                    r.revision.equals(row.revision),
              ))
              .write(const AgentRunTableCompanion(status: Value('queued')));
      if (changed != 1) {
        throw StateError('Run ownership changed during recovery');
      }
      marker['attempt'] = (marker['attempt'] as int) + 1;
      marker['resume'] = true;
      for (final message in recoveredMessages) {
        await storage.saveMessage(message);
      }
      await storage.saveAgentState(row.sessionId, jsonEncode(state));
    });
    return null;
  }

  Future<bool> _reconcileChild(
    AgentRunTableData run,
    AgentInvocationTableData invocation,
  ) async {
    final tool = invocation.toolName;
    if (!{'spawn_agent', 'follow_up_agent', 'wait_agent'}.contains(tool)) {
      return false;
    }
    final args = jsonDecode(invocation.arguments) as Map;
    final child =
        await (db.select(db.agentChildTable)..where(
              (c) =>
                  c.parentRunId.equals(run.runId) &
                  (tool == 'spawn_agent'
                      ? c.spawnId.equals(invocation.invocationId)
                      : c.id.equals(args['taskId'] as String)),
            ))
            .getSingleOrNull();
    if (child == null) return false;
    if (tool == 'spawn_agent' &&
        (args['name'] != child.role || args['goal'] != child.prompt)) {
      return false;
    }
    var current = child;
    if (tool == 'follow_up_agent') {
      final id =
          '${child.id}:follow:${sha256.convert(utf8.encode(invocation.invocationId))}';
      final follow = await _get(id);
      if (follow?.parentRunId != run.runId ||
          follow?.instanceId != child.id ||
          (jsonDecode(follow!.requestJson) as Map)['userPrompt'] !=
              args['message']) {
        return false;
      }
      current = child.copyWith(currentRunId: id);
    }
    final id = invocation.invocationId;
    final callId = id.substring(id.indexOf(':') + 1);
    await InvocationJournal(db).finish(
      run.runId,
      id,
      ToolInvocationReceipt(
        runId: run.runId,
        callId: callId,
        invocationId: id,
        toolName: tool,
        arguments: invocation.arguments,
        status: InvocationStatus.succeeded,
        backend: 'sub_agent',
        result: await recordedChildSummary(db, current),
        timestamp: DateTime.now(),
      ),
    );
    return true;
  }

  /// Accepts an idempotent start command. The transaction commits before the
  /// worker is eligible to claim it. Callers can submit without an observer.
  Future<void> submit({
    required String runId,
    required String sessionId,
    required String agentId,
    required ModelConfig modelConfig,
    required List<Message> historyMessages,
    required String userPrompt,
    String? generationId,
    String? instanceId,
    int maxTurns = 25,
    Set<String>? allowedTools,
    String? goalId,
    Set<String> allowedChildAgents = const {},
    String? parentRunId,
    String? internalOwner,
    bool continuation = false,
    bool deferDispatch = false,
    RunApprovalPolicy approvalPolicy = RunApprovalPolicy.headless,
  }) async {
    await start();
    if (_closed) throw StateError('Run coordinator closed');
    final metadata = <String, dynamic>{
      'schemaVersion': 1,
      'goalId': goalId,
      'instanceId': instanceId,
      'parentRunId': parentRunId,
      if (allowedChildAgents.isNotEmpty)
        'allowedChildAgents': allowedChildAgents.toList()..sort(),
      'continuation': continuation,
      'agentId': agentId,
      'sessionId': sessionId,
      'modelConfig': modelConfig.toWire(),
      'generationId': generationId ?? runId,
      'history': const [],
      'internalOwner': ?internalOwner,
      'userPrompt': userPrompt,
      'maxTurns': maxTurns,
      'approvalPolicy': approvalPolicy.name,
      'allowedTools': allowedTools == null
          ? null
          : (allowedTools.toList()..sort()),
    };
    await db.transaction(() async {
      final old = await _get(runId);
      if (old != null &&
          (jsonDecode(old.requestJson) as Map)['redacted'] == true) {
        throw StateError('Run belonged to a deleted conversation');
      }
      // v1 rows used the entire input as their idempotency hash.
      final legacy =
          old != null &&
          (jsonDecode(old.requestJson) as Map)['schemaVersion'] == 1;
      final snapshot = <String, dynamic>{...metadata};
      if (legacy) {
        snapshot.remove('internalOwner');
        snapshot['history'] = [for (final m in historyMessages) m.toWire()];
      } else {
        snapshot['schemaVersion'] = 2;
        final messages = historyMessages
            .where((m) => m is! SystemMessage)
            .toList();
        snapshot['history'] = [
          for (final m in historyMessages.whereType<SystemMessage>())
            m.toWire(),
        ];
        if (messages.isNotEmpty) {
          snapshot['historyHead'] = await RunHistory(
            db,
          ).save(sessionId, messages);
          snapshot['historyCount'] = messages.length;
          snapshot['systemPositions'] = [
            for (var i = 0; i < historyMessages.length; i++)
              if (historyMessages[i] is SystemMessage) i,
          ];
        }
      }
      final request = jsonEncode(snapshot);
      final hash = sha256.convert(utf8.encode(request)).toString();
      if (old != null) {
        if (old.requestHash != hash) {
          throw StateError('Conflicting content for start command $runId');
        }
        return;
      }
      final storage = ChatStorageRepository(db);
      final conversation = await (db.select(
        db.chatConversationTable,
      )..where((c) => c.id.equals(sessionId))).getSingleOrNull();
      if (conversation != null &&
          conversation.agentId != null &&
          conversation.agentId != agentId) {
        throw StateError('Conversation belongs to another agent');
      }
      if (conversation != null && conversation.internalOwner != internalOwner) {
        throw StateError('Conversation belongs to another execution scope');
      }
      if (conversation == null) {
        await storage.saveConversation(
          Conversation.create(
            id: sessionId,
            agentId: agentId == '_unowned' ? null : agentId,
          ),
        );
        if (internalOwner != null) {
          await (db.update(
            db.chatConversationTable,
          )..where((c) => c.id.equals(sessionId))).write(
            ChatConversationTableCompanion(internalOwner: Value(internalOwner)),
          );
        }
      }
      if (!continuation) {
        final trailing = historyMessages.lastOrNull;
        final input =
            trailing is UserMessage && trailing.conversationId == sessionId
            ? trailing
            : UserMessage(
                id: '$runId:input',
                content: userPrompt,
                conversationId: sessionId,
                timestamp: DateTime.now(),
              );
        final oldInput = await (db.select(
          db.chatMessageTable,
        )..where((m) => m.id.equals(input.id))).getSingleOrNull();
        if (oldInput == null) {
          await storage.saveMessage(input);
        } else if (oldInput.conversationId != sessionId ||
            oldInput.content != input.content) {
          throw StateError('Conflicting input message identity');
        }
      }
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              goalId: Value(goalId),
              parentRunId: Value(parentRunId),
              instanceId: Value(instanceId),
              runId: runId,
              sessionId: sessionId,
              agentId: agentId,
              requestHash: hash,
              requestJson: request,
              status: 'queued',
            ),
          );
    });
    if (!deferDispatch) _wake(sessionId);
  }

  void dispatch(String sessionId) => _wake(sessionId);

  void _wake(String sessionId) {
    if (_closed || _sessions.containsKey(sessionId)) return;
    final done = Completer<void>();
    _sessions[sessionId] = done.future;
    unawaited(() async {
      try {
        while (!_closed) {
          final row = await _claim(sessionId);
          if (row == null) break;
          await _execute(row);
        }
      } catch (error, stack) {
        _live.addError(error, stack);
        return;
      } finally {
        _sessions.remove(sessionId);
        done.complete();
      }
      // A submit may have committed between the final SELECT and removal
      // of the pump. Recheck the durable queue after dropping ownership.
      if (!_closed && await _next(sessionId) != null) _wake(sessionId);
    }());
  }

  Future<AgentRunTableData?> _next(String sessionId) async {
    final active =
        await (db.select(db.agentRunTable)
              ..where(
                (r) =>
                    r.sessionId.equals(sessionId) & r.status.equals('active'),
              )
              ..limit(1))
            .getSingleOrNull();
    if (active != null) return null;
    return (db.select(db.agentRunTable)
          ..where(
            (r) => r.sessionId.equals(sessionId) & r.status.equals('queued'),
          )
          ..orderBy([(r) => OrderingTerm.asc(r.sequence)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<AgentRunTableData?> _claim(String sessionId) =>
      db.transaction(() async {
        final row = await _next(sessionId);
        if (row == null || _closed) return null;
        await (db.update(
          db.agentRunTable,
        )..where((r) => r.sequence.equals(row.sequence))).write(
          AgentRunTableCompanion(
            status: const Value('active'),
            ownerEpoch: Value(row.ownerEpoch + 1),
          ),
        );
        return _get(row.runId);
      });

  Future<void> _execute(AgentRunTableData row) async {
    _claims[row.runId] = row.ownerEpoch;
    try {
      final req = jsonDecode(row.requestJson) as Map<String, dynamic>;
      if (![1, 2].contains(req['schemaVersion'])) {
        throw const FormatException('Unsupported start command');
      }
      final stream = runner.runStream(
        runId: row.runId,
        sessionId: row.sessionId,
        agentId: row.agentId,
        instanceId: row.instanceId,
        generationId: req['generationId'] as String,
        modelConfig: modelConfigFromWire(
          req['modelConfig'] as Map<String, dynamic>,
        ),
        historyMessages: await RunHistory(db).load(row.sessionId, req),
        userPrompt: req['userPrompt'] as String,
        maxTurns: req['maxTurns'] as int,
        allowedTools: (req['allowedTools'] as List?)?.cast<String>().toSet(),
      );
      await for (final event in stream) {
        if (event is ModelChunkReceivedEvent) {
          _live.add(_Notification(null, event));
          continue;
        }
        final ack = switch (event) {
          ModelTurnCompletedEvent(:final acknowledgement) ||
          ToolCallCompletedEvent(:final acknowledgement) => acknowledgement,
          _ => null,
        };
        try {
          row = await _commit(row, event, status: _terminal(event));
          if (ack != null && !ack.isCompleted) ack.complete();
        } catch (error, stack) {
          if (ack != null && !ack.isCompleted) ack.completeError(error, stack);
          rethrow;
        }
        if (_terminal(event) != null) return;
      }
      throw StateError('Worker stream closed without a terminal event');
    } catch (error, stack) {
      try {
        await _commit(
          row,
          AgentRunFailedEvent(
            runId: row.runId,
            sessionId: row.sessionId,
            error: error,
            stackTrace: stack,
          ),
          status: 'failed',
        );
      } on StateError {
        final owner = await _get(row.runId);
        if (owner?.ownerEpoch != row.ownerEpoch || owner?.status != 'active') {
          return;
        }
        rethrow;
      }
      await runner.stop(row.runId);
    } finally {
      if (_claims[row.runId] == row.ownerEpoch) _claims.remove(row.runId);
    }
  }

  static String? _terminal(ChatAgentEvent event) => switch (event) {
    AgentRunCompletedEvent() => 'completed',
    AgentRunCancelledEvent() => 'cancelled',
    AgentRunFailedEvent() => 'failed',
    _ => null,
  };

  Future<AgentRunTableData> _commit(
    AgentRunTableData row,
    ChatAgentEvent event, {
    String? status,
  }) async {
    final revision = row.revision + 1;
    final cursor = await db.transaction(() async {
      final updated =
          await (db.update(db.agentRunTable)..where(
                (r) =>
                    r.runId.equals(row.runId) &
                    r.ownerEpoch.equals(row.ownerEpoch) &
                    r.revision.equals(row.revision) &
                    r.status.equals(row.status),
              ))
              .write(
                AgentRunTableCompanion(
                  revision: Value(revision),
                  status: Value(status ?? row.status),
                ),
              );
      if (updated != 1) throw StateError('Stale run owner or revision');
      if (status != null) await InvocationJournal(db).endRun(row.runId);
      return db
          .into(db.agentRunEventTable)
          .insert(
            AgentRunEventTableCompanion.insert(
              runId: row.runId,
              ownerEpoch: row.ownerEpoch,
              revision: revision,
              eventJson: jsonEncode({
                'schemaVersion': 1,
                ...agentEventToWire(event),
              }),
            ),
          );
    });
    // The observer gets a projection. Its ACK cannot resolve the worker's
    // distinct completer while the durable commit is in flight.
    _live.add(
      _Notification(cursor, agentEventFromWire(agentEventToWire(event))),
    );
    return row.copyWith(revision: revision, status: status ?? row.status);
  }

  Future<List<AgentRunEventTableData>> eventsAfter(
    String runId,
    int cursor,
  ) async {
    await _legacyCleanup;
    return (db.select(db.agentRunEventTable)
          ..where(
            (e) => e.runId.equals(runId) & e.cursor.isBiggerThanValue(cursor),
          )
          ..orderBy([(e) => OrderingTerm.asc(e.cursor)]))
        .get();
  }

  /// Subscribe before reading persisted history to avoid losing an event at
  /// the replay/live boundary. Cursor values are global and can have gaps.
  Stream<ChatAgentEvent> observe(String runId, {int after = 0}) {
    late StreamController<ChatAgentEvent> out;
    StreamSubscription<_Notification>? subscription;
    var cursor = after;
    var cancelled = false;
    void deliver(_Notification update) {
      if (cancelled || out.isClosed) return;
      if (update.cursor case final id?) {
        if (id <= cursor) return;
        cursor = id;
      }
      out.add(update.event);
      if (_terminal(update.event) != null) {
        unawaited(subscription?.cancel());
        unawaited(out.close());
      }
    }

    out = StreamController<ChatAgentEvent>(
      onListen: () async {
        final pending = <_Notification>[];
        var replaying = true;
        subscription = _live.stream
            .where((u) => u.event.runId == runId)
            .listen(
              (update) => replaying ? pending.add(update) : deliver(update),
              onError: out.addError,
              onDone: () => out.close(),
            );
        try {
          for (final row in await eventsAfter(runId, after)) {
            deliver(
              _Notification(
                row.cursor,
                agentEventFromWire(jsonDecode(row.eventJson)),
              ),
            );
          }
          for (final update in pending) {
            deliver(update);
          }
          replaying = false;
          if (!out.isClosed) {
            final record = await _get(runId);
            if (record == null) throw StateError('Unknown run $runId');
            if (!['active', 'queued'].contains(record.status) &&
                !out.isClosed) {
              for (final row in await eventsAfter(runId, cursor)) {
                deliver(
                  _Notification(
                    row.cursor,
                    agentEventFromWire(jsonDecode(row.eventJson)),
                  ),
                );
              }
              if (!out.isClosed) await out.close();
            }
          }
        } catch (error, stack) {
          if (!out.isClosed) {
            out.addError(error, stack);
            await out.close();
          }
        }
      },
      onCancel: () async {
        cancelled = true;
        await subscription?.cancel();
      },
    );
    return out.stream;
  }

  @override
  Stream<ChatAgentEvent> runStream({
    required String agentId,
    required String runId,
    required String sessionId,
    String? generationId,
    String? instanceId,
    required ModelConfig modelConfig,
    required List<Message> historyMessages,
    required String userPrompt,
    CancelToken? cancelToken,
    int maxTurns = 25,
    Set<String>? allowedTools,
    RunApprovalPolicy approvalPolicy = RunApprovalPolicy.ask,
    void Function()? onFirstToken,
  }) {
    final accepted = submit(
      runId: runId,
      sessionId: sessionId,
      agentId: agentId,
      modelConfig: modelConfig,
      historyMessages: historyMessages,
      userPrompt: userPrompt,
      generationId: generationId,
      instanceId: instanceId,
      maxTurns: maxTurns,
      approvalPolicy: approvalPolicy,
      allowedTools: allowedTools,
    );
    if (cancelToken != null) {
      unawaited(
        accepted
            .then((_) => cancelToken.whenCancel.then((_) => stop(runId)))
            .catchError((Object _) {}),
      );
    }
    return accepted.asStream().asyncExpand((_) {
      var first = true;
      return observe(runId).map((event) {
        if (first &&
            event is ModelChunkReceivedEvent &&
            ((event.textChunk?.isNotEmpty ?? false) ||
                (event.thoughtChunk?.isNotEmpty ?? false))) {
          first = false;
          onFirstToken?.call();
        }
        return event;
      });
    });
  }

  @override
  Future<void> stop(String runId) async {
    await start();
    final row = await _get(runId);
    if (row == null) return;
    if (row.status == 'queued') {
      try {
        await _commit(
          row,
          AgentRunCancelledEvent(
            runId: runId,
            sessionId: row.sessionId,
            reason: 'Cancelled before dispatch',
          ),
          status: 'cancelled',
        );
        return;
      } on StateError {
        if ((await _get(runId))?.status != 'active') rethrow;
      }
    }
    await db.transaction(() async {
      await (db.update(db.agentRunTable)
            ..where((r) => r.runId.equals(runId) & r.status.equals('active')))
          .write(const AgentRunTableCompanion(stopRequested: Value(true)));
      await InvocationJournal(db).endRun(runId);
    });
    final children =
        await (db.select(db.agentRunTable)..where(
              (r) =>
                  r.parentRunId.equals(runId) &
                  r.status.isIn(['active', 'queued']),
            ))
            .get();
    await Future.wait([
      runner.stop(runId),
      for (final child in children) stop(child.runId),
    ]);
  }

  Future<void> close() async {
    _closed = true;
    await _recovery;
    for (final claim in _claims.entries.toList()) {
      final active = await _get(claim.key);
      if (active?.status == 'active' && active?.ownerEpoch == claim.value) {
        await runner.stop(claim.key);
      }
    }
    await Future.wait(_sessions.values.toList());
    await _live.close();
  }
}

class _Notification {
  const _Notification(this.cursor, this.event);
  final int? cursor;
  final ChatAgentEvent event;
}
