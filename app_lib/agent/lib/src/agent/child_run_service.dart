import 'dart:convert';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../models/message.dart';
import '../models/inference.dart';
import '../models/wire_codecs.dart';
import '../repositories/agent_repository.dart';
import '../services/invocation_journal.dart';
import 'run_coordinator.dart';

/// Stable child identities live on the host. A parent worker can disappear
/// after spawn and reattach to the same internal session and worker slot.
class ChildRunService {
  ChildRunService(this.runs);
  final RunCoordinator runs;
  AppDatabase get db => runs.db;

  Future<void> _requireCapacity(
    AgentRunTableData parent,
    String root,
    int depth,
  ) async {
    final goalId = parent.goalId;
    final goal = goalId == null
        ? null
        : await (db.select(
            db.agentGoalTable,
          )..where((g) => g.id.equals(goalId))).getSingle();
    final budget = goal == null ? const {} : jsonDecode(goal.budgetJson) as Map;
    final maxAgents = budget['maxAgents'] as int? ?? 4;
    final maxDepth = budget['maxDepth'] as int? ?? 2;
    final active = await db
        .customSelect(
          "SELECT COUNT(*) AS n FROM agent_child_table c JOIN agent_run_table r ON r.run_id=c.current_run_id "
          "WHERE ${goalId == null ? 'c.root_run_id' : 'r.goal_id'}=? AND r.status IN ('queued','active')",
          variables: [Variable.withString(goalId ?? root)],
        )
        .getSingle();
    if (depth > maxDepth || 1 + active.read<int>('n') >= maxAgents) {
      throw StateError('Child task budget exhausted');
    }
  }

  Future<Map<String, dynamic>> execute(
    String parentId,
    String invocation,
    String tool,
    Map<String, dynamic> args, {
    Set<String>? effectiveParentTools,
  }) async {
    Future<AgentRunTableData> activeParent() =>
        (db.select(db.agentRunTable)..where(
              (r) =>
                  r.runId.equals(parentId) &
                  r.status.equals('active') &
                  r.stopRequested.equals(false),
            ))
            .getSingle();
    final childTable = db.agentChildTable;
    if (tool == 'spawn_agent') {
      final name = (args['name'] as String).trim(),
          goal = (args['goal'] as String).trim();
      if (name.isEmpty || goal.isEmpty) {
        throw ArgumentError('Missing child role or goal');
      }
      final id =
          'child-${sha256.convert(utf8.encode(jsonEncode([parentId, invocation])))}';
      final child = await db.transaction(() async {
        final parent = await activeParent();
        final old = await (db.select(
          childTable,
        )..where((c) => c.id.equals(id))).getSingleOrNull();
        if (old != null) {
          if (old.role != name || old.prompt != goal) {
            throw StateError('Conflicting spawn identity');
          }
          return old;
        }
        final ancestor = parent.instanceId == null
            ? null
            : await (db.select(
                childTable,
              )..where((c) => c.id.equals(parent.instanceId!))).getSingle();
        final depth = (ancestor?.depth ?? 0) + 1,
            root = ancestor?.rootRunId ?? parentId;
        await _requireCapacity(parent, root, depth);
        final session = '$id:session', runId = '$id:run:1';
        final req = jsonDecode(parent.requestJson) as Map;
        final agentId = args['agent_id'] as String? ?? parent.agentId;
        if (agentId != parent.agentId &&
            !(req['allowedChildAgents'] as List? ?? []).contains(agentId)) {
          throw StateError('Child role is outside the parent grant');
        }
        final definition = await AgentRepository(db).get(agentId);
        if (agentId != parent.agentId && definition == null) {
          throw StateError('Child role was removed');
        }
        final base = modelConfigFromWire((req['modelConfig'] as Map).cast());
        final profiles = [base, ...base.fallbackTargets];
        final profile = args['model_profile'] as int? ?? 0;
        if (profile < 0 || profile >= profiles.length) {
          throw StateError('Model profile was not granted');
        }
        final chosen = profiles[profile];
        if (chosen.inferenceMode != base.inferenceMode &&
            (chosen.inferenceMode == ChatInferenceMode.remote
                ? !base.allowFallbackToCloud
                : !base.allowFallbackToLocal)) {
          throw StateError(
            'Child model profile violates the parent data-location policy',
          );
        }
        final requested = (args['tools'] as List?)?.cast<String>().toSet();
        final inherited = (req['allowedTools'] as List?)
            ?.cast<String>()
            .toSet();
        final scopes = [
          ?inherited,
          ?effectiveParentTools,
          if (agentId != parent.agentId)
            ?(await AgentRepository(
              db,
            ).get(parent.agentId))?.allowedTools?.toSet(),
          ?definition?.allowedTools?.toSet(),
          ?requested,
        ];
        final allowed = scopes.isEmpty
            ? null
            : scopes.reduce((a, b) => a.intersection(b));
        final grant =
            await (db.select(db.agentWorkspaceBindingTable)..where(
                  (b) =>
                      b.sessionId.equals(parent.sessionId) &
                      b.agentId.equals(parent.agentId),
                ))
                .getSingleOrNull();
        if (grant != null) {
          await db
              .into(db.agentWorkspaceBindingTable)
              .insert(
                AgentWorkspaceBindingTableCompanion.insert(
                  sessionId: session,
                  agentId: parent.agentId,
                  workspaceId: grant.workspaceId,
                  grantVersion: grant.grantVersion,
                ),
              );
        }
        await db
            .into(childTable)
            .insert(
              AgentChildTableCompanion.insert(
                id: id,
                parentRunId: parentId,
                rootRunId: root,
                spawnId: invocation,
                sessionId: session,
                agentId: agentId,
                role: name,
                prompt: goal,
                currentRunId: runId,
                depth: depth,
              ),
            );
        await runs.submit(
          runId: runId,
          instanceId: id,
          sessionId: session,
          // The role supplies instructions and a capability ceiling. Its own
          // private home, memories, skills and plugins belong to that agent.
          agentId: parent.agentId,
          parentRunId: parentId,
          goalId: parent.goalId,
          deferDispatch: true,
          modelConfig: chosen,
          historyMessages: [
            SystemMessage(
              id: '$id:role',
              conversationId: session,
              timestamp: DateTime.now().toUtc(),
              content: [
                if (definition?.instructions != null) definition!.instructions!,
                'Delegated role: $name',
                if (args['context'] != null) args['context'] as String,
              ].join('\n'),
            ),
          ],
          userPrompt: goal,
          maxTurns: 12,
          allowedTools: allowed,
          approvalPolicy: RunApprovalPolicy.values.byName(
            req['approvalPolicy'] as String,
          ),
        );
        return (db.select(
          childTable,
        )..where((c) => c.id.equals(id))).getSingle();
      });
      runs.dispatch(child.sessionId);
      return _summary(child);
    }
    final parent = await activeParent();
    final id = args['taskId'] as String;
    final child =
        await (db.select(childTable)
              ..where((c) => c.id.equals(id) & c.parentRunId.equals(parentId)))
            .getSingleOrNull();
    if (child == null) throw StateError('Child is outside this parent run');
    switch (tool) {
      case 'follow_up_agent':
        final message = (args['message'] as String).trim();
        if (message.isEmpty) {
          throw ArgumentError('Follow-up requires a message');
        }
        final runId =
            '${child.id}:follow:${sha256.convert(utf8.encode(invocation))}';
        final updated = await db.transaction(() async {
          await activeParent();
          final current = await (db.select(
            childTable,
          )..where((c) => c.id.equals(id))).getSingle();
          final previous = await (db.select(
            db.agentRunTable,
          )..where((r) => r.runId.equals(current.currentRunId))).getSingle();
          final request = jsonDecode(previous.requestJson) as Map;
          final original = await (db.select(
            db.agentRunTable,
          )..where((r) => r.runId.equals(runId))).getSingleOrNull();
          if (original != null) {
            if (original.parentRunId != parentId ||
                original.instanceId != child.id ||
                (jsonDecode(original.requestJson) as Map)['userPrompt'] !=
                    message) {
              throw StateError('Conflicting follow-up identity');
            }
            // A retry of an older command returns its own run without
            // changing which follow-up the child is executing now.
            return current.copyWith(currentRunId: runId);
          }
          if (['active', 'queued'].contains(previous.status)) {
            throw StateError('Child still running');
          }
          await _requireCapacity(parent, current.rootRunId, current.depth);
          final previousTools = (request['allowedTools'] as List?)
              ?.cast<String>()
              .toSet();
          final allowedTools = effectiveParentTools == null
              ? previousTools
              : previousTools?.intersection(effectiveParentTools) ??
                    effectiveParentTools;
          await runs.submit(
            deferDispatch: true,
            runId: runId,
            instanceId: child.id,
            sessionId: child.sessionId,
            agentId: parent.agentId,
            parentRunId: parentId,
            goalId: parent.goalId,
            modelConfig: modelConfigFromWire(
              (request['modelConfig'] as Map).cast(),
            ),
            historyMessages: await runs.requestHistory(previous),
            userPrompt: message,
            maxTurns: 12,
            allowedTools: allowedTools,
            approvalPolicy: RunApprovalPolicy.values.byName(
              request['approvalPolicy'],
            ),
          );
          await (db.update(childTable)..where((c) => c.id.equals(id))).write(
            AgentChildTableCompanion(currentRunId: Value(runId)),
          );
          return (db.select(
            childTable,
          )..where((c) => c.id.equals(id))).getSingle();
        });
        runs.dispatch(updated.sessionId);
        return _summary(updated);
      case 'wait_agent':
        final limit = (args['timeout'] as int? ?? 30000).clamp(0, 300000);
        if (limit > 0) {
          // Drift sends the current value on subscription, including when the
          // child finished just before the parent registered its wait.
          await (db.select(db.agentRunTable)
                ..where((r) => r.runId.equals(child.currentRunId)))
              .watchSingle()
              .firstWhere((r) => !['queued', 'active'].contains(r.status))
              .timeout(
                Duration(milliseconds: limit),
                onTimeout: () =>
                    (db.select(db.agentRunTable)
                          ..where((r) => r.runId.equals(child.currentRunId)))
                        .getSingle(),
              );
        }
      case 'cancel_agent':
        await runs.stop(child.currentRunId);
      default:
        throw ArgumentError.value(tool);
    }
    return _summary(child);
  }

  Future<Map<String, dynamic>> _summary(AgentChildTableData child) =>
      recordedChildSummary(db, child);
}

Future<Map<String, dynamic>> recordedChildSummary(
  AppDatabase db,
  AgentChildTableData child,
) async {
  final run = await (db.select(
    db.agentRunTable,
  )..where((r) => r.runId.equals(child.currentRunId))).getSingle();
  String? summary;
  if (!['active', 'queued'].contains(run.status)) {
    final event =
        await (db.select(db.agentRunEventTable)
              ..where((e) => e.runId.equals(run.runId))
              ..orderBy([(e) => OrderingTerm.desc(e.cursor)])
              ..limit(1))
            .getSingleOrNull();
    if (event != null) {
      final data = jsonDecode(event.eventJson) as Map;
      summary =
          (data['finalResponse']?['textOutput'] ??
                  data['error']?['message'] ??
                  data['reason'])
              ?.toString();
    }
  }
  return {
    'taskId': child.id,
    'childRunId': run.runId,
    'parentRunId': child.parentRunId,
    'workerName': child.role,
    'goal': child.prompt,
    'status': run.status,
    'depth': child.depth,
    'isCompleted': !['active', 'queued'].contains(run.status),
    'result': ?summary,
  };
}
