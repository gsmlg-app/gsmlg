import 'dart:async';
import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart'
    show AgentException, AgentExceptionCode;
import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../agent/agent_invocation.dart';
import 'workspace_tools.dart' show scheduleToolNames;

/// Decisions are made on the host. A bound worker receives only this interface.
abstract interface class InvocationControl {
  Future<void> prepareInvocation(String id, String tool, String arguments);
  Future<Map<String, dynamic>> beginInvocation(
    String id,
    String tool,
    String arguments,
  );
  Future<void> finishInvocation(String id, ToolInvocationReceipt receipt);
}

enum RunApprovalPolicy { ask, autoScoped, fullAccess, headless }

class InvocationJournal {
  InvocationJournal(
    this.db, {
    this.approvalLifetime = const Duration(minutes: 10),
  });
  final AppDatabase db;
  final Duration approvalLifetime;

  static const _workspaceTools = {
    'list_files',
    'read_file',
    'edit_file',
    'write_file',
    'search_files',
  };
  static const _localTools = {
    'read_artifact',
    'memory_search',
    'memory_store',
    'memory_update',
    'memory_delete',
    'list_skills',
    'read_skill',
    'list_shell_hosts',
    'read_process_output',
  };
  static const _readOnlyNetwork = {
    'whois_lookup',
    'ip_geolocation',
    'web_fetch',
    'web_search',
    'domain_list_zones',
    'domain_list_records',
    'vultr_list_servers',
  };

  Future<AgentRunTableData> _owner(String runId, {int? expectedEpoch}) async {
    final run =
        await (db.select(db.agentRunTable)
              ..where((r) => r.runId.equals(runId) & r.status.equals('active')))
            .getSingleOrNull();
    if (run == null) throw StateError('Run no longer owns this session');
    if (expectedEpoch != null && run.ownerEpoch != expectedEpoch) {
      throw StateError('Stale run epoch');
    }
    if (run.stopRequested) {
      if (expectedEpoch != null) {
        throw const AgentException(
          AgentExceptionCode.cancelled,
          'Stopping run no longer owns this session',
        );
      }
      throw StateError('Run no longer owns this session');
    }
    return run;
  }

  Future<int> ownerEpoch(String runId) async =>
      (await _owner(runId)).ownerEpoch;

  Future<void> checkOwner(String runId, int? epoch) async {
    if (epoch == null) throw StateError('Stale run epoch');
    final run = await _owner(runId, expectedEpoch: epoch);
    var child = run;
    while (child.parentRunId != null) {
      final parentId = child.parentRunId!;
      final parent = await (db.select(
        db.agentRunTable,
      )..where((r) => r.runId.equals(parentId))).getSingle();
      if (parent.stopRequested || parent.status == 'cancelled') {
        throw StateError('Parent cancelled');
      }
      if (child.agentId != parent.agentId) {
        throw StateError('Child execution identity exceeds its parent grant');
      }
      final grants = db.agentWorkspaceBindingTable;
      final inherited =
          await (db.select(grants)..where(
                (g) =>
                    g.sessionId.equals(child.sessionId) &
                    g.agentId.equals(child.agentId),
              ))
              .getSingleOrNull();
      if (inherited != null) {
        final original =
            await (db.select(grants)..where(
                  (g) =>
                      g.sessionId.equals(parent.sessionId) &
                      g.agentId.equals(parent.agentId),
                ))
                .getSingleOrNull();
        if (original?.grantVersion != inherited.grantVersion ||
            original?.workspaceId != inherited.workspaceId) {
          throw StateError('Inherited workspace grant was revoked');
        }
      }
      child = parent;
    }
    final occurrence = await (db.select(
      db.agentOccurrenceTable,
    )..where((o) => o.runId.equals(child.runId))).getSingleOrNull();
    if (occurrence == null) return;
    if (occurrence.status != 'running') {
      throw StateError('Scheduled occurrence is no longer active');
    }
    final schedule = await (db.select(
      db.agentScheduleTable,
    )..where((s) => s.id.equals(occurrence.scheduleId))).getSingle();
    if (schedule.agentId != child.agentId) {
      throw StateError('Scheduling agent changed');
    }
    final config = jsonDecode(schedule.configJson) as Map;
    final sessionId = config['session'] as String?;
    if (sessionId == null) return;
    if (config['requiresConversation'] == true) {
      final source =
          await (db.select(db.chatConversationTable)..where(
                (c) =>
                    c.id.equals(sessionId) & c.agentId.equals(schedule.agentId),
              ))
              .getSingleOrNull();
      if (source == null) throw StateError('Scheduling session was removed');
    }
    final original =
        await (db.select(db.agentWorkspaceBindingTable)..where(
              (b) =>
                  b.sessionId.equals(sessionId) &
                  b.agentId.equals(schedule.agentId),
            ))
            .getSingleOrNull();
    if (original?.workspaceId != schedule.workspaceId ||
        original?.grantVersion != config['grant']) {
      throw StateError('Scheduled workspace grant was revoked');
    }
    if (sessionId != child.sessionId) {
      final delegated =
          await (db.select(db.agentWorkspaceBindingTable)..where(
                (b) =>
                    b.sessionId.equals(child.sessionId) &
                    b.agentId.equals(child.agentId),
              ))
              .getSingleOrNull();
      if (delegated?.workspaceId != schedule.workspaceId ||
          delegated?.grantVersion != config['grant']) {
        throw StateError(
          'Scheduled session no longer owns its workspace grant',
        );
      }
    }
  }

  Future<T> commitWorkerWrite<T>(
    String runId,
    int? epoch,
    Future<T> Function() write,
  ) => db.transaction(() async {
    await checkOwner(runId, epoch);
    return write();
  });

  /// Cancellation can persist the unfinished turn while normal dispatch and
  /// worker writes are fenced. Check identity and insert in one transaction.
  Future<void> commitCancelledPartial(
    String runId,
    int? epoch,
    String sessionId,
    String messageId,
    Future<void> Function() write,
  ) => db.transaction(() async {
    final run =
        await (db.select(db.agentRunTable)..where(
              (r) =>
                  r.runId.equals(runId) &
                  r.status.equals('active') &
                  r.sessionId.equals(sessionId),
            ))
            .getSingleOrNull();
    if (run == null || run.ownerEpoch != epoch) {
      throw StateError('Stale cancellation owner');
    }
    if (!run.stopRequested) await checkOwner(runId, epoch);
    final turn = await db
        .customSelect(
          r"SELECT json_extract(event_json,'$.messageId') AS message_id FROM agent_run_event_table "
          r"WHERE run_id=? AND owner_epoch=? AND json_extract(event_json,'$.type')='turnStarted' "
          "ORDER BY cursor DESC LIMIT 1",
          variables: [
            Variable.withString(runId),
            Variable.withInt(run.ownerEpoch),
          ],
        )
        .getSingleOrNull();
    final expected =
        turn?.readNullable<String>('message_id') ?? '$runId:turn:0';
    final existing = await (db.select(
      db.chatMessageTable,
    )..where((m) => m.id.equals(messageId))).getSingleOrNull();
    if (expected != messageId || existing != null) {
      throw StateError(
        'Cancellation can only insert the pending assistant turn',
      );
    }
    await write();
  });

  /// A cumulative control prefix survives compaction and covers subsequent
  /// turns. Child sessions never consume messages addressed to their parent.
  Future<List<String>> steerForTurn(String runId, int epoch) =>
      db.transaction(() async {
        await checkOwner(runId, epoch);
        final run = await _owner(runId);
        if (run.goalId == null || run.parentRunId != null) return [];
        final goal = await (db.select(
          db.agentGoalTable,
        )..where((g) => g.id.equals(run.goalId!))).getSingle();
        if (goal.activeRunId != runId) {
          throw StateError('Goal no longer owns this run');
        }
        final table = db.agentCommandTable;
        await (db.update(table)..where(
              (c) =>
                  c.goalId.equals(goal.id) &
                  c.kind.equals('steer') &
                  c.status.equals('accepted'),
            ))
            .write(
              AgentCommandTableCompanion(
                status: const Value('applied'),
                appliedRunId: Value(runId),
              ),
            );
        final rows =
            await (db.select(table)
                  ..where(
                    (c) =>
                        c.goalId.equals(goal.id) &
                        c.kind.equals('steer') &
                        c.appliedRunId.equals(runId),
                  )
                  ..orderBy([(c) => OrderingTerm.asc(c.sequence)]))
                .get();
        return [
          for (final c in rows)
            jsonEncode({
              'source': 'userSteer',
              'commandId': c.commandId,
              'caller': c.caller,
              'message': jsonDecode(c.payloadJson)['message'],
            }),
        ];
      });

  /// Reserves model capacity across all workers before dispatch. Compression
  /// has its own count and all actual provider attempts reserve token capacity.
  Future<void> reserveGeneration(
    String runId,
    int epoch,
    int requestId,
    String account,
    int tokenEstimate,
  ) async {
    final rejection = await db.transaction(() async {
      await checkOwner(runId, epoch);
      final run = await _owner(runId);
      if (run.goalId == null) return null;
      final goal = await (db.select(
        db.agentGoalTable,
      )..where((g) => g.id.equals(run.goalId!))).getSingle();
      if (goal.status != 'active') return 'Goal execution is ${goal.status}';
      final budget = jsonDecode(goal.budgetJson) as Map;
      final kind = account == 'context'
          ? 'contextGeneration'
          : 'taskGeneration';
      final table = db.agentCommandTable;
      final key = jsonEncode(['generation', runId, epoch, requestId]);
      final counts = await db
          .customSelect(
            "SELECT count(CASE WHEN kind=? THEN 1 END) AS n, "
            "coalesce(sum(json_extract(payload_json,'\$.tokens')),0) AS tokens FROM agent_command_table "
            "WHERE goal_id=? AND kind IN ('contextGeneration','taskGeneration')",
            variables: [
              Variable.withString(kind),
              Variable.withString(goal.id),
            ],
          )
          .getSingle();
      final maxCalls = kind == 'contextGeneration'
          ? budget['maxContextSteps'] ?? 32
          : budget['maxSteps'];
      if (counts.read<int>('n') >= maxCalls ||
          tokenEstimate < 0 ||
          (budget['maxTokens'] != null &&
              counts.read<int>('tokens') + tokenEstimate >
                  budget['maxTokens']) ||
          DateTime.now().difference(goal.createdAt).inMilliseconds >=
              budget['elapsedMs']) {
        const reason = 'Goal model budget exhausted';
        await (db.update(
          db.agentGoalTable,
        )..where((g) => g.id.equals(goal.id))).write(
          AgentGoalTableCompanion(
            status: const Value('paused'),
            revision: Value(goal.revision + 1),
            waitJson: Value(jsonEncode({'reason': reason})),
          ),
        );
        return reason;
      }
      await db
          .into(table)
          .insert(
            AgentCommandTableCompanion.insert(
              commandId: key,
              goalId: goal.id,
              appliedRunId: Value(runId),
              caller: 'host',
              kind: kind,
              payloadJson: jsonEncode({'tokens': tokenEstimate}),
              status: 'reserved',
            ),
          );
      return null;
    });
    if (rejection != null) throw StateError(rejection);
  }

  Future<AgentInvocationTableData?> _row(String runId, String id) =>
      (db.select(db.agentInvocationTable)
            ..where((r) => r.runId.equals(runId) & r.invocationId.equals(id)))
          .getSingleOrNull();

  static String _canonicalArguments(String raw) => jsonEncode(
    jsonDecode(
      raw.isEmpty ? '{}' : raw,
      reviver: (_, value) => value is Map<String, dynamic>
          ? {for (final key in value.keys.toList()..sort()) key: value[key]}
          : value,
    ),
  );

  Future<bool> _failedThreeTimes(AgentInvocationTableData current) async {
    final prior = await db
        .customSelect(
          'SELECT tool_name,arguments,status FROM agent_invocation_table '
          'WHERE run_id=? AND rowid < (SELECT rowid FROM agent_invocation_table WHERE run_id=? AND invocation_id=?) '
          'ORDER BY rowid DESC LIMIT 3',
          variables: [
            Variable.withString(current.runId),
            Variable.withString(current.runId),
            Variable.withString(current.invocationId),
          ],
        )
        .get();
    if (prior.length != 3) return false;
    final arguments = _canonicalArguments(current.arguments);
    return prior.every(
      (r) =>
          r.read<String>('status') == 'failed' &&
          r.read<String>('tool_name') == current.toolName &&
          _canonicalArguments(r.read<String>('arguments')) == arguments,
    );
  }

  Future<void> prepare(
    String runId,
    String id,
    String tool,
    String arguments, {
    int? expectedEpoch,
  }) => db.transaction(() async {
    final run = await _owner(runId);
    if (expectedEpoch != null) await checkOwner(runId, expectedEpoch);
    final binding =
        await (db.select(db.agentWorkspaceBindingTable)..where(
              (b) =>
                  b.sessionId.equals(run.sessionId) &
                  b.agentId.equals(run.agentId),
            ))
            .getSingleOrNull();
    final workspace = binding == null
        ? null
        : await (db.select(
            db.agentWorkspaceTable,
          )..where((w) => w.id.equals(binding.workspaceId))).getSingleOrNull();
    String targetHash(int epoch) => sha256
        .convert(
          utf8.encode(
            jsonEncode([
              run.agentId,
              run.sessionId,
              workspace?.hostId,
              workspace?.id,
              workspace?.revision,
              binding?.grantVersion,
              run.requestHash,
              epoch,
              tool,
              arguments,
            ]),
          ),
        )
        .toString();
    final existing = await _row(runId, id);
    if (existing != null) {
      if (existing.targetHash != targetHash(existing.ownerEpoch)) {
        throw StateError('Invocation target changed');
      }
      if (existing.ownerEpoch != run.ownerEpoch &&
          existing.status == 'prepared') {
        final renewed = targetHash(run.ownerEpoch);
        await (db.update(db.agentInvocationTable)
              ..where((r) => r.runId.equals(runId) & r.invocationId.equals(id)))
            .write(
              AgentInvocationTableCompanion(
                ownerEpoch: Value(run.ownerEpoch),
                targetHash: Value(renewed),
              ),
            );
        await (db.update(db.agentApprovalTable)..where(
              (r) =>
                  r.runId.equals(runId) &
                  r.invocationId.equals(id) &
                  r.targetHash.equals(existing.targetHash) &
                  r.consumedAt.isNull(),
            ))
            .write(AgentApprovalTableCompanion(targetHash: Value(renewed)));
      }
      return;
    }
    await db
        .into(db.agentInvocationTable)
        .insert(
          AgentInvocationTableCompanion.insert(
            runId: runId,
            invocationId: id,
            sessionId: run.sessionId,
            ownerEpoch: run.ownerEpoch,
            toolName: tool,
            arguments: arguments,
            targetHash: targetHash(run.ownerEpoch),
            status: 'prepared',
          ),
        );
  });

  Future<({String tool, Map<String, dynamic> arguments})>
  executingCredentialTarget(
    String runId,
    String invocationId,
    int epoch,
  ) async {
    await checkOwner(runId, epoch);
    final run = await _owner(runId);
    final row = await _row(runId, invocationId);
    if (row == null || row.status != 'executing' || row.ownerEpoch != epoch) {
      throw StateError('No executing tool authorization');
    }
    final agent = await (db.select(
      db.agentDefinitionTable,
    )..where((a) => a.id.equals(run.agentId))).getSingleOrNull();
    if (agent?.allowedTools case final String allowed) {
      if (!(jsonDecode(allowed) as List).contains(row.toolName)) {
        throw StateError('Tool permission was revoked');
      }
    }
    final args = Map<String, dynamic>.from(jsonDecode(row.arguments) as Map);
    await requireInvocationDispatch(runId, invocationId, row.toolName, args);
    return (tool: row.toolName, arguments: args);
  }

  Future<void> requireInvocationDispatch(
    String runId,
    String id,
    String tool,
    Map<String, dynamic> arguments,
  ) async {
    final run = await _owner(runId);
    final row = await _row(runId, id);
    if (row == null ||
        row.status != 'executing' ||
        row.ownerEpoch != run.ownerEpoch ||
        row.toolName != tool ||
        jsonEncode(jsonDecode(row.arguments)) != jsonEncode(arguments)) {
      throw StateError('Tool call does not match an executing invocation');
    }
    await prepare(runId, id, tool, row.arguments);
  }

  Future<Map<String, dynamic>> begin(
    String runId,
    String id,
    String tool,
    String arguments, {
    int? expectedEpoch,
  }) async {
    final approvalId = jsonEncode([runId, id]);
    while (true) {
      final decision = await db.transaction(() async {
        await prepare(runId, id, tool, arguments, expectedEpoch: expectedEpoch);
        final run = await _owner(runId);
        final row = (await _row(runId, id))!;
        if (row.receiptJson != null) {
          return <String, dynamic>{'receipt': jsonDecode(row.receiptJson!)};
        }
        if (row.status != 'prepared') {
          throw StateError('Invocation requires reconciliation: ${row.status}');
        }
        final config = jsonDecode(run.requestJson) as Map;
        final allowed = config['allowedTools'] as List?;
        if (allowed != null && !allowed.contains(tool)) {
          return <String, dynamic>{
            'denied': 'Tool is outside the run capability policy',
          };
        }
        final currentAgent = await (db.select(
          db.agentDefinitionTable,
        )..where((a) => a.id.equals(run.agentId))).getSingleOrNull();
        final liveCapabilities = currentAgent?.allowedTools;
        if (liveCapabilities != null &&
            !(jsonDecode(liveCapabilities) as List).contains(tool)) {
          return <String, dynamic>{'denied': 'Tool permission was revoked'};
        }
        if (await _failedThreeTimes(row)) {
          const reason =
              'Three consecutive calls with these arguments failed. Change the inputs or approach before retrying.';
          final receipt = ToolInvocationReceipt(
            runId: runId,
            invocationId: id,
            callId: id.substring(id.indexOf(':') + 1),
            toolName: tool,
            arguments: row.arguments,
            status: InvocationStatus.failed,
            isError: true,
            backend: 'policy',
            errorType: 'RepeatedToolFailure',
            result: reason,
            timestamp: DateTime.now(),
          );
          await finish(runId, id, receipt, dispatchEpoch: expectedEpoch);
          return <String, dynamic>{
            'denied': reason,
            'receipt': receipt.toJson(),
          };
        }
        if (run.goalId case final goalId?) {
          final goal = await (db.select(
            db.agentGoalTable,
          )..where((g) => g.id.equals(goalId))).getSingle();
          if (goal.status != 'active') {
            return <String, dynamic>{'denied': 'Goal is no longer active'};
          }
          final budget = jsonDecode(goal.budgetJson) as Map;
          final count = await db
              .customSelect(
                "SELECT count(*) AS n FROM agent_invocation_table i JOIN agent_run_table r USING(run_id) "
                "WHERE r.goal_id=? AND i.status<>'prepared'",
                variables: [Variable.withString(goalId)],
              )
              .getSingle();
          if (count.read<int>('n') >= (budget['maxTools'] as int)) {
            await (db.update(
              db.agentGoalTable,
            )..where((g) => g.id.equals(goalId))).write(
              AgentGoalTableCompanion(
                status: const Value('paused'),
                revision: Value(goal.revision + 1),
                waitJson: Value(
                  jsonEncode({'reason': 'Tool-call budget exhausted'}),
                ),
              ),
            );
            return <String, dynamic>{'denied': 'Tool-call budget exhausted'};
          }
        }
        final policy = RunApprovalPolicy.values.byName(
          config['approvalPolicy'] as String? ?? 'headless',
        );
        final needsApproval =
            scheduleToolNames.contains(tool) ||
            policy != RunApprovalPolicy.fullAccess &&
                !_workspaceTools.contains(tool) &&
                !_localTools.contains(tool) &&
                !(policy == RunApprovalPolicy.autoScoped &&
                    _readOnlyNetwork.contains(tool));
        if (needsApproval) {
          if (policy == RunApprovalPolicy.headless) {
            return <String, dynamic>{
              'denied': 'Headless task requires explicit authorization',
            };
          }
          final approvals = db.agentApprovalTable;
          final approval = await (db.select(
            approvals,
          )..where((a) => a.id.equals(approvalId))).getSingleOrNull();
          if (approval == null) {
            final expires = DateTime.now().add(approvalLifetime);
            await db
                .into(approvals)
                .insert(
                  AgentApprovalTableCompanion.insert(
                    id: approvalId,
                    runId: runId,
                    sessionId: run.sessionId,
                    invocationId: id,
                    targetHash: row.targetHash,
                    status: 'pending',
                    expiresAt: expires,
                  ),
                );
            return <String, dynamic>{'wait': expires.millisecondsSinceEpoch};
          }
          if (!approval.expiresAt.isAfter(DateTime.now())) {
            await resolve(approvalId, sessionId: run.sessionId, allow: false);
            return <String, dynamic>{'denied': 'Approval expired'};
          }
          if (approval.status == 'pending') {
            return <String, dynamic>{
              'wait': approval.expiresAt.millisecondsSinceEpoch,
            };
          }
          if (approval.status != 'allowed' ||
              approval.consumedAt != null ||
              approval.targetHash != row.targetHash) {
            return <String, dynamic>{'denied': 'Approval is no longer valid'};
          }
          await (db.update(
            approvals,
          )..where((a) => a.id.equals(approvalId))).write(
            AgentApprovalTableCompanion(consumedAt: Value(DateTime.now())),
          );
        }
        await (db.update(db.agentInvocationTable)
              ..where((i) => i.runId.equals(runId) & i.invocationId.equals(id)))
            .write(
              const AgentInvocationTableCompanion(status: Value('executing')),
            );
        return <String, dynamic>{'allowed': true};
      });
      if (decision['wait'] case final int deadline) {
        final remaining = DateTime.fromMillisecondsSinceEpoch(
          deadline,
        ).difference(DateTime.now());
        if (remaining > Duration.zero) {
          try {
            await (db.select(db.agentApprovalTable)
                  ..where((a) => a.id.equals(approvalId)))
                .watchSingle()
                .firstWhere((a) => a.status != 'pending')
                .timeout(remaining);
          } on TimeoutException {
            // Recheck the persisted deadline and decision in the transaction.
          }
        }
      } else {
        return decision;
      }
    }
  }

  Stream<List<({String id, String sessionId, String tool, String arguments})>>
  pending(String sessionId) => db
      .customSelect(
        'WITH RECURSIVE owned(run_id) AS ('
        'SELECT run_id FROM agent_run_table WHERE session_id=? '
        'UNION SELECT r.run_id FROM agent_run_table r JOIN owned ON r.parent_run_id=owned.run_id'
        ') SELECT a.id,a.session_id,i.tool_name,i.arguments FROM owned '
        'JOIN agent_approval_table a USING(run_id) '
        'JOIN agent_invocation_table i ON i.run_id=a.run_id AND i.invocation_id=a.invocation_id '
        "WHERE a.status='pending' ORDER BY a.rowid",
        variables: [Variable.withString(sessionId)],
        readsFrom: {
          db.agentRunTable,
          db.agentApprovalTable,
          db.agentInvocationTable,
        },
      )
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            (
              id: row.read<String>('id'),
              sessionId: row.read<String>('session_id'),
              tool: row.read<String>('tool_name'),
              arguments: row.read<String>('arguments'),
            ),
        ],
      );

  Future<bool> resolve(
    String id, {
    required String sessionId,
    required bool allow,
  }) => db.transaction(() async {
    final row =
        await (db.select(db.agentApprovalTable)
              ..where((a) => a.id.equals(id) & a.sessionId.equals(sessionId)))
            .getSingleOrNull();
    if (row == null || row.status != 'pending') return false;
    final active =
        await (db.select(db.agentRunTable)..where(
              (r) =>
                  r.runId.equals(row.runId) &
                  r.status.equals('active') &
                  r.stopRequested.equals(false),
            ))
            .getSingleOrNull();
    final status = active == null
        ? 'cancelled'
        : !row.expiresAt.isAfter(DateTime.now())
        ? 'expired'
        : allow
        ? 'allowed'
        : 'denied';
    await (db.update(db.agentApprovalTable)..where((a) => a.id.equals(id)))
        .write(AgentApprovalTableCompanion(status: Value(status)));
    return status == 'allowed' || status == 'denied';
  });

  Future<void> finish(
    String runId,
    String id,
    ToolInvocationReceipt receipt, {
    int? dispatchEpoch,
  }) => db.transaction(() async {
    final row = await _row(runId, id);
    if (row == null ||
        row.toolName != receipt.toolName ||
        row.runId != receipt.runId ||
        (dispatchEpoch != null && row.ownerEpoch != dispatchEpoch) ||
        (receipt.callId != id &&
            receipt.callId != id.substring(id.indexOf(':') + 1)) ||
        (receipt.invocationId != id &&
            receipt.invocationId != receipt.callId) ||
        jsonEncode(jsonDecode(row.arguments)) !=
            jsonEncode(
              jsonDecode(
                receipt.arguments.trim().isEmpty ? '{}' : receipt.arguments,
              ),
            ) ||
        row.status == 'prepared' &&
            receipt.status == InvocationStatus.succeeded) {
      throw StateError('Receipt has no matching invocation');
    }
    if (dispatchEpoch != null && row.status == 'prepared') {
      await checkOwner(runId, dispatchEpoch);
    }
    final json = jsonEncode(receipt.toJson());
    if (row.receiptJson == json) return;
    if (row.receiptJson != null) {
      final previous = ToolInvocationReceipt.fromJson(
        jsonDecode(row.receiptJson!),
      );
      if (previous.backend == 'policy' &&
          receipt.backend == 'policy' &&
          previous.status == InvocationStatus.failed &&
          receipt.status == previous.status &&
          previous.invocationId == receipt.invocationId &&
          previous.callId == receipt.callId &&
          previous.arguments == receipt.arguments &&
          previous.result == receipt.result) {
        return;
      }
      throw StateError('Conflicting invocation receipt');
    }
    await (db.update(
      db.agentInvocationTable,
    )..where((r) => r.runId.equals(runId) & r.invocationId.equals(id))).write(
      AgentInvocationTableCompanion(
        receiptJson: Value(json),
        status: Value(receipt.status.name),
      ),
    );
  });

  Future<void> endRun(String runId) => db.transaction(() async {
    await (db.update(db.agentApprovalTable)..where(
          (a) =>
              a.runId.equals(runId) &
              a.status.isIn(['pending', 'allowed']) &
              a.consumedAt.isNull(),
        ))
        .write(const AgentApprovalTableCompanion(status: Value('cancelled')));
    await (db.update(db.agentInvocationTable)
          ..where((i) => i.runId.equals(runId) & i.status.equals('executing')))
        .write(
          const AgentInvocationTableCompanion(status: Value('outcomeUnknown')),
        );
  });
}
