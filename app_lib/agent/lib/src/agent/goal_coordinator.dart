import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart';
import 'package:crypto/crypto.dart';

import '../models/message.dart';
import '../models/model_config.dart';
import '../models/wire_codecs.dart';
import '../services/agent_workspace_repository.dart';
import '../services/invocation_journal.dart';
import 'agent_event.dart';
import 'agent_learning_service.dart';
import 'run_coordinator.dart';

/// A goal may outlive several runs. Only this service changes its completion
/// contract or settles its required checks. The model reports its plan and
/// semantic assessment; the host independently checks the requested evidence.
class GoalCoordinator {
  GoalCoordinator(
    this.db,
    this.runs,
    this.workspaces, {
    this.learning,
    this.cleanupJobs,
  });
  final AppDatabase db;
  final RunCoordinator runs;
  final AgentWorkspaceRepository workspaces;
  final AgentLearningService? learning;
  final Future<void> Function(String goalId)? cleanupJobs;
  final _pumps = <String, Future<void>>{};
  final _waiters = <String, StreamIterator<List<QueryRow>>>{};
  bool _closed = false;
  Future<void>? _startup;

  Future<void> start() => _startup ??= _restore();
  Future<void> _restore() async {
    await runs.start();
    final records = await (db.select(
      db.agentGoalTable,
    )..where((g) => g.status.isIn(['queued', 'active', 'waiting']))).get();
    for (final goal in records) {
      _wake(goal.id);
    }
  }

  Future<AgentGoalTableData> get(String id) =>
      (db.select(db.agentGoalTable)..where((g) => g.id.equals(id))).getSingle();

  Stream<List<AgentGoalTableData>> forSession(String sessionId) =>
      (db.select(db.agentGoalTable)
            ..where((g) => g.sessionId.equals(sessionId))
            ..orderBy([(g) => OrderingTerm.desc(g.createdAt)]))
          .watch();

  Stream<List<AgentCommandTableData>> inputs(String goalId) =>
      (db.select(db.agentCommandTable)
            ..where(
              (c) => c.goalId.equals(goalId) & c.kind.isIn(['queue', 'steer']),
            )
            ..orderBy([(c) => OrderingTerm.asc(c.sequence)]))
          .watch();

  Stream<List<QueryRow>> children(String goalId) => db
      .customSelect(
        'SELECT c.role,c.prompt,r.run_id,r.status,c.session_id,r.request_json FROM agent_child_table c '
        'JOIN agent_run_table r ON r.run_id=c.current_run_id WHERE r.goal_id=? ORDER BY r.sequence',
        variables: [Variable.withString(goalId)],
        readsFrom: {db.agentChildTable, db.agentRunTable},
      )
      .watch();

  Future<void> extendBudget(
    String id, {
    required String commandId,
    required int steps,
    required int tools,
    int tokens = 0,
    Duration elapsed = Duration.zero,
  }) async {
    if (steps < 0 ||
        tools < 0 ||
        tokens < 0 ||
        elapsed.isNegative ||
        (steps == 0 && tools == 0 && tokens == 0 && elapsed == Duration.zero)) {
      throw ArgumentError('Budget extension must be positive');
    }
    final payload = jsonEncode({
      'steps': steps,
      'tools': tools,
      'tokens': tokens,
      'elapsed': elapsed.inMilliseconds,
    });
    await db.transaction(() async {
      final goal = await get(id);
      final old = await (db.select(
        db.agentCommandTable,
      )..where((c) => c.commandId.equals(commandId))).getSingleOrNull();
      if (old != null) {
        if (old.goalId != id ||
            old.kind != 'extendBudget' ||
            old.payloadJson != payload) {
          throw StateError('Conflicting budget command');
        }
        return;
      }
      if (goal.status != 'paused') {
        throw StateError('Pause the goal before changing its budget');
      }
      final budget = jsonDecode(goal.budgetJson) as Map;
      budget['maxSteps'] += steps;
      budget['maxTools'] += tools;
      budget['elapsedMs'] += elapsed.inMilliseconds;
      if (budget['runTimeMs'] != null) {
        budget['runTimeMs'] += elapsed.inMilliseconds;
      }
      if (budget['maxTokens'] != null) budget['maxTokens'] += tokens;
      await db
          .into(db.agentCommandTable)
          .insert(
            AgentCommandTableCompanion.insert(
              commandId: commandId,
              goalId: id,
              kind: 'extendBudget',
              caller: 'local-ui',
              payloadJson: payload,
              status: 'applied',
            ),
          );
      await (db.update(db.agentGoalTable)..where((g) => g.id.equals(id))).write(
        AgentGoalTableCompanion(
          revision: Value(goal.revision + 1),
          budgetJson: Value(jsonEncode(budget)),
        ),
      );
    });
  }

  void _validateChecks(List<Map<String, dynamic>> verification) {
    if (verification.isEmpty) {
      throw ArgumentError('At least one verification is required');
    }
    for (final gate in verification) {
      switch (gate['kind']) {
        case 'fileContains':
          if ((gate['path'] as String).isEmpty ||
              (gate['text'] as String).isEmpty) {
            throw ArgumentError('File check requires a path and expected text');
          }
        case 'shellExit':
          if ((gate['command'] as String).trim().isEmpty) {
            throw ArgumentError('Missing verification command');
          }
        case 'artifact':
          if ((gate['name'] as String).trim().isEmpty) {
            throw ArgumentError('Missing artifact name');
          }
        default:
          throw ArgumentError('Unknown required check');
      }
    }
  }

  Future<void> revise(
    String id, {
    required String commandId,
    required int expectedRevision,
    required String outcome,
    required List<Map<String, dynamic>> verification,
  }) async {
    const caller = 'local-ui';
    _validateChecks(verification);
    if (outcome.trim().isEmpty) throw ArgumentError('Outcome is empty');
    final change = {'outcome': outcome, 'verification': verification};
    await db.transaction(() async {
      final c = db.agentCommandTable;
      final old = await (db.select(
        c,
      )..where((r) => r.commandId.equals(commandId))).getSingleOrNull();
      if (old != null) {
        if (old.kind != 'revise' ||
            old.goalId != id ||
            old.caller != caller ||
            jsonEncode(jsonDecode(old.payloadJson)['change']) !=
                jsonEncode(change)) {
          throw StateError('Conflicting goal revision command');
        }
        return;
      }
      final goal = await get(id);
      if (goal.revision != expectedRevision ||
          goal.activeRunId != null ||
          !['paused', 'blocked'].contains(goal.status)) {
        throw StateError(
          'Pause the goal and reload its current revision before editing',
        );
      }
      final previous = jsonDecode(goal.contractJson) as Map;
      final revision = (previous['revision'] as int? ?? 1) + 1;
      await db
          .into(c)
          .insert(
            AgentCommandTableCompanion.insert(
              commandId: commandId,
              goalId: id,
              caller: caller,
              kind: 'revise',
              status: 'applied',
              payloadJson: jsonEncode({
                'revision': revision,
                'previous': previous,
                'change': change,
              }),
            ),
          );
      await (db.update(db.agentGoalTable)..where((g) => g.id.equals(id))).write(
        AgentGoalTableCompanion(
          contractJson: Value(
            jsonEncode({...previous, ...change, 'revision': revision}),
          ),
          checksJson: const Value('[]'),
          status: const Value('paused'),
          revision: Value(goal.revision + 1),
        ),
      );
    });
  }

  Future<void> create({
    required String id,
    required String agentId,
    required String sessionId,
    required String outcome,
    required List<Map<String, dynamic>> verification,
    required ModelConfig modelConfig,
    String constraints = '',
    int maxSteps = 256,
    int? maxTokens,
    int maxContextSteps = 32,
    int maxTools = 2000,
    int maxRetries = 3,
    int maxAgents = 4,
    int maxDepth = 2,
    Duration? runTime,
    Set<String> allowedChildAgents = const {},
    Duration elapsed = const Duration(days: 1),
    RunApprovalPolicy approvalPolicy = RunApprovalPolicy.ask,
    Set<String>? allowedTools,
  }) async {
    await start();
    if (outcome.trim().isEmpty ||
        verification.isEmpty ||
        maxSteps < 1 ||
        (maxTokens != null && maxTokens < 1) ||
        maxContextSteps < 0 ||
        maxTools < 0 ||
        maxRetries < 0 ||
        maxAgents < 1 ||
        maxAgents > 32 ||
        maxDepth < 0 ||
        maxDepth > 8 ||
        (runTime != null && runTime <= Duration.zero) ||
        elapsed <= Duration.zero) {
      throw ArgumentError(
        'Goal requires an outcome, verification and a positive execution budget',
      );
    }
    _validateChecks(verification);
    final bound = await workspaces.current(agentId, sessionId);
    final grant = await workspaces.binding(agentId, sessionId);
    final contract = jsonEncode({
      'schemaVersion': 1,
      'outcome': outcome,
      'verification': verification,
      'constraints': constraints,
      'boundaries': {
        'workspaceId': bound?.id,
        'grantVersion': grant?.grantVersion,
        'hostId': bound?.hostId,
        'allowedChildAgents': allowedChildAgents.toList()..sort(),
        'allowedTools': allowedTools == null
            ? null
            : (allowedTools.toList()..sort()),
        'approvalPolicy': approvalPolicy.name,
      },
      'stopWhen': ['completed', 'cancelled', 'budget', 'blocked'],
    });
    final budget = jsonEncode({
      'maxSteps': maxSteps,
      'maxContextSteps': maxContextSteps,
      'maxTokens': ?maxTokens,
      'maxTools': maxTools,
      'maxRetries': maxRetries,
      'maxAgents': maxAgents,
      'maxDepth': maxDepth,
      if (runTime != null) 'runTimeMs': runTime.inMilliseconds,
      'elapsedMs': elapsed.inMilliseconds,
    });
    final identity = jsonEncode([
      agentId,
      sessionId,
      contract,
      budget,
      modelConfig.toWire(),
    ]);
    await db.transaction(() async {
      final old = await (db.select(
        db.agentGoalTable,
      )..where((g) => g.id.equals(id))).getSingleOrNull();
      if (old != null) {
        final original = await (db.select(
          db.agentCommandTable,
        )..where((c) => c.commandId.equals('create:$id'))).getSingleOrNull();
        if (original != null) {
          if (original.kind != 'create' || original.payloadJson != identity) {
            throw StateError('Conflicting goal identity');
          }
          return;
        }
        if (old.contractJson != contract ||
            old.sessionId != sessionId ||
            old.agentId != agentId ||
            !_sameBudget(old.budgetJson, budget) ||
            old.modelConfigJson != jsonEncode(modelConfig.toWire())) {
          throw StateError('Conflicting goal identity');
        }
        return;
      }
      await db
          .into(db.agentCommandTable)
          .insert(
            AgentCommandTableCompanion.insert(
              commandId: 'create:$id',
              goalId: id,
              caller: 'goal-owner',
              kind: 'create',
              payloadJson: identity,
              status: 'applied',
            ),
          );
      await db
          .into(db.agentGoalTable)
          .insert(
            AgentGoalTableCompanion.insert(
              id: id,
              agentId: agentId,
              sessionId: sessionId,
              workspaceId: Value(bound?.id),
              contractJson: contract,
              planJson: jsonEncode([
                {
                  'id': 'work',
                  'description': outcome,
                  'status': 'pending',
                  'dependsOn': [],
                },
                {
                  'id': 'verify',
                  'description': 'Verify required checks',
                  'status': 'pending',
                  'dependsOn': ['work'],
                },
              ]),
              budgetJson: budget,
              checksJson: '[]',
              status: 'queued',
              modelConfigJson: jsonEncode(modelConfig.toWire()),
            ),
          );
    });
    _wake(id);
  }

  bool _sameBudget(String stored, String requested) {
    final value = jsonDecode(stored) as Map;
    value.remove('activeSince');
    value.remove('spentMs');
    return jsonEncode(value) == requested;
  }

  Future<String> command({
    required String id,
    required String commandId,
    required String kind,
    required String caller,
    int? expectedRevision,
    Future<void> Function(AgentGoalTableData goal)? authorize,
    String message = '',
  }) async {
    final payload = jsonEncode({'message': message});
    String? stop;
    final result = await db.transaction(() async {
      final c = db.agentCommandTable;
      final old = await (db.select(
        c,
      )..where((r) => r.commandId.equals(commandId))).getSingleOrNull();
      if (old != null) {
        if (old.goalId != id ||
            old.kind != kind ||
            old.caller != caller ||
            old.payloadJson != payload) {
          throw StateError('Conflicting command identity');
        }
        return old.status;
      }
      final goal = await get(id);
      if (expectedRevision != null && goal.revision != expectedRevision) {
        throw StateError(
          'Goal revision changed before the command was applied',
        );
      }

      await authorize?.call(goal);
      var state = goal.status;
      var decision = 'applied';
      if (['completed', 'cancelled'].contains(state)) {
        decision = 'finished';
      } else {
        switch (kind) {
          case 'queue':
          case 'steer':
            if (message.trim().isEmpty) throw ArgumentError('Message is empty');
            decision = kind == 'steer' && goal.activeRunId == null
                ? 'finished'
                : 'accepted';
          case 'pause':
            state = 'paused';
          case 'interrupt':
            stop = goal.activeRunId;
            state = 'paused';
          case 'cancel':
            stop = goal.activeRunId;
            state = 'cancelled';
          case 'resume':
            if (!['paused', 'blocked', 'waiting'].contains(state)) {
              throw StateError('Goal cannot resume from $state');
            }
            state = 'queued';
          default:
            throw ArgumentError.value(kind);
        }
      }
      await db
          .into(c)
          .insert(
            AgentCommandTableCompanion.insert(
              commandId: commandId,
              goalId: id,
              caller: caller,
              kind: kind,
              payloadJson: payload,
              status: decision,
            ),
          );
      if (state == 'waiting' && decision == 'accepted') state = 'queued';
      if (state != goal.status || decision == 'accepted') {
        await (db.update(
          db.agentGoalTable,
        )..where((g) => g.id.equals(id))).write(
          AgentGoalTableCompanion(
            status: Value(state),
            revision: Value(goal.revision + 1),
            waitJson: const Value(null),
          ),
        );
      }
      return decision;
    });
    if (stop case final run?) await runs.stop(run);
    if (kind == 'cancel' && result == 'applied') {
      final outstanding =
          await (db.select(db.agentRunTable)..where(
                (r) =>
                    r.goalId.equals(id) & r.status.isIn(['active', 'queued']),
              ))
              .get();
      for (final row in outstanding) {
        await runs.stop(row.runId);
      }
      await cleanupJobs?.call(id);
    }
    if (kind == 'resume' || kind == 'queue' || kind == 'steer') _wake(id);
    return result;
  }

  void _wake(String id) {
    if (_closed || _pumps.containsKey(id)) return;
    final finished = Completer<void>();
    _pumps[id] = finished.future;
    unawaited(() async {
      try {
        while (!_closed && await _advance(id)) {}
      } catch (error) {
        await (db.update(db.agentGoalTable)..where(
              (g) =>
                  g.id.equals(id) &
                  g.status.isIn(['active', 'queued', 'waiting']),
            ))
            .write(
              AgentGoalTableCompanion(
                status: const Value('blocked'),
                waitJson: Value(jsonEncode({'reason': error.toString()})),
              ),
            );
      } finally {
        _pumps.remove(id);
        finished.complete();
      }
      if (!_closed && (await get(id)).status == 'queued') _wake(id);
    }());
  }

  Future<bool> _advance(String id) async {
    var goal = await get(id);
    if (!['queued', 'active', 'waiting'].contains(goal.status)) return false;
    final contract = jsonDecode(goal.contractJson) as Map<String, dynamic>;
    final bounds = contract['boundaries'] as Map;
    final budget = jsonDecode(goal.budgetJson) as Map;
    if (goal.status == 'waiting') return _awaitActivity(goal, budget);
    final active = goal.activeRunId;
    if (active == null) {
      final retryAfter = budget['retryAfter'] as int?;
      if (retryAfter != null) {
        final delay = DateTime.fromMillisecondsSinceEpoch(
          retryAfter,
        ).difference(DateTime.now());
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
          return !_closed;
        }
      }
      final count = await db
          .customSelect(
            "SELECT count(*) AS n FROM agent_run_event_table e JOIN agent_run_table r USING (run_id) "
            r"WHERE r.goal_id=? AND json_extract(e.event_json,'$.type')='turnStarted'",
            variables: [Variable.withString(id)],
          )
          .getSingle();
      final remaining = (budget['maxSteps'] as int) - count.read<int>('n');
      if (remaining <= 0 ||
          DateTime.now().difference(goal.createdAt).inMilliseconds >=
              (budget['elapsedMs'] as int)) {
        await _settle(goal, 'paused', reason: 'Goal budget exhausted');
        return false;
      }
      final workspace = await workspaces.current(goal.agentId, goal.sessionId);
      final grant = await workspaces.binding(goal.agentId, goal.sessionId);
      if (workspace?.id != goal.workspaceId ||
          grant?.grantVersion != bounds['grantVersion']) {
        throw StateError('Workspace binding changed');
      }
      final runId = '$id:run:${goal.attempts + 1}';
      final accepted =
          await (db.select(db.agentCommandTable)
                ..where(
                  (c) => c.goalId.equals(id) & c.status.equals('accepted'),
                )
                ..orderBy([(c) => OrderingTerm.asc(c.sequence)]))
              .get();
      final queued = goal.attempts == 0
          ? null
          : accepted.where((c) => c.kind == 'queue').firstOrNull;
      final commands = [
        for (final c in accepted)
          if (c.kind == 'steer' || c == queued) c,
      ];
      final previousSteers =
          await (db.select(db.agentCommandTable)
                ..where(
                  (c) =>
                      c.goalId.equals(id) &
                      c.kind.equals('steer') &
                      c.status.equals('applied'),
                )
                ..orderBy([(c) => OrderingTerm.asc(c.sequence)]))
              .get();
      final context = jsonEncode({
        'source': 'goalCoordinator',
        'contract': contract,
        'plan': jsonDecode(goal.planJson),
        'checks': jsonDecode(goal.checksJson),
        if (goal.waitJson != null) 'activity': jsonDecode(goal.waitJson!),
        'inputs': [
          for (final c in [
            ...previousSteers,
            ...commands.where((c) => c.kind == 'steer'),
          ])
            {
              'command': c.kind,
              'caller': c.caller,
              'payload': jsonDecode(c.payloadJson),
            },
        ],
      });
      // The run ID, its control input and the consumed command identities
      // commit together, making crash/restart between scheduling and execution safe.
      await db.transaction(() async {
        final now = await get(id);
        if (now.activeRunId != null ||
            now.revision != goal.revision ||
            now.status != goal.status) {
          return;
        }
        final definition = await (db.select(
          db.agentDefinitionTable,
        )..where((a) => a.id.equals(goal.agentId))).getSingleOrNull();
        final instructions = definition?.instructions;
        await runs.submit(
          deferDispatch: true,
          allowedChildAgents: (bounds['allowedChildAgents'] as List? ?? [])
              .cast<String>()
              .toSet(),
          runId: runId,
          goalId: id,
          sessionId: goal.sessionId,
          agentId: goal.agentId,
          modelConfig: modelConfigFromWire(jsonDecode(goal.modelConfigJson)),
          continuation: goal.attempts > 0 && queued == null,
          historyMessages: [
            if (instructions != null && instructions.trim().isNotEmpty)
              SystemMessage(
                id: '$runId:instructions',
                conversationId: goal.sessionId,
                timestamp: goal.createdAt,
                content: instructions,
              ),
            SystemMessage(
              id: '$runId:control',
              content:
                  'Persistent goal control input. Work toward the outcome and preserve required checks. '
                  'When done return a JSON object with status (complete, continue or blocked), summary and plan. '
                  'Use waiting only when every independent step needs an outstanding job, child or approval. '
                  'Supply waitFor as objects with kind and id, and list such references on blocked plan steps. '
                  'Each plan item has id, description, status and dependsOn.\n$context',
              conversationId: goal.sessionId,
              timestamp: goal.createdAt,
            ),
          ],
          userPrompt: goal.attempts == 0
              ? contract['outcome'] as String
              : queued == null
              ? ''
              : jsonDecode(queued.payloadJson)['message'] as String,
          maxTurns: math.min(25, remaining),
          allowedTools: (bounds['allowedTools'] as List?)
              ?.cast<String>()
              .toSet(),
          approvalPolicy: RunApprovalPolicy.values.byName(
            bounds['approvalPolicy'] as String,
          ),
        );
        for (final c in commands) {
          await (db.update(
            db.agentCommandTable,
          )..where((r) => r.sequence.equals(c.sequence))).write(
            AgentCommandTableCompanion(
              status: const Value('applied'),
              appliedRunId: Value(runId),
            ),
          );
        }
        await (db.update(
          db.agentGoalTable,
        )..where((g) => g.id.equals(id))).write(
          AgentGoalTableCompanion(
            activeRunId: Value(runId),
            attempts: Value(goal.attempts + 1),
            budgetJson: Value(
              jsonEncode({
                ...budget,
                'activeSince': DateTime.now().millisecondsSinceEpoch,
              }),
            ),
            status: const Value('active'),
            revision: Value(goal.revision + 1),
          ),
        );
      });
      runs.dispatch(goal.sessionId);
      return true;
    }
    final now = DateTime.now();
    final lifetime = goal.createdAt
        .add(Duration(milliseconds: budget['elapsedMs'] as int))
        .difference(now);
    final activeSince =
        budget['activeSince'] as int? ?? now.millisecondsSinceEpoch;
    final remainingRunTime =
        (budget['runTimeMs'] as int? ?? budget['elapsedMs'] as int) -
        (budget['spentMs'] as int? ?? 0) -
        (now.millisecondsSinceEpoch - activeSince);
    final limit = Duration(
      milliseconds: math.min(lifetime.inMilliseconds, remainingRunTime),
    );
    final terminal = await runs.observe(active).last.timeout(limit).catchError((
      Object error,
      StackTrace stack,
    ) async {
      if (error is! TimeoutException) Error.throwWithStackTrace(error, stack);
      await db.transaction(() async {
        final current = await get(id);
        if (current.activeRunId == active && current.status == 'active') {
          await (db.update(
            db.agentGoalTable,
          )..where((g) => g.id.equals(id))).write(
            AgentGoalTableCompanion(
              status: const Value('paused'),
              revision: Value(current.revision + 1),
              waitJson: Value(
                jsonEncode({'reason': 'Goal execution deadline reached'}),
              ),
            ),
          );
        }
      });
      await runs.stop(active);
      return AgentRunCancelledEvent(
        runId: active,
        sessionId: goal.sessionId,
        reason: 'Goal execution deadline reached',
      );
    });
    if (_closed) return false;
    goal = await get(id);
    if (goal.activeRunId != active) return true;
    final checks = await _verify(goal, contract);
    final pending = await (db.select(
      db.agentCommandTable,
    )..where((c) => c.goalId.equals(id) & c.status.equals('accepted'))).get();
    final finalText = terminal is AgentRunCompletedEvent
        ? terminal.finalResponse?.textOutput
        : null;
    Map response = {};
    if (finalText != null) {
      try {
        final data = jsonDecode(finalText);
        if (data is Map) response = data;
      } on FormatException {
        /* A plain answer cannot declare verified completion. */
      }
    }
    var status = 'queued';
    String? reason;
    final allPassed = checks.every((c) => c['passed'] == true);
    var plan = _plan(response['plan']) ?? goal.planJson;
    final steps = (jsonDecode(plan) as List).cast<Map>();
    if (allPassed &&
        response['status'] == 'complete' &&
        response['plan'] == null &&
        steps.length == 2 &&
        steps[0]['id'] == 'work' &&
        steps[1]['id'] == 'verify') {
      plan = jsonEncode([
        for (final step in steps)
          {
            ...step,
            'status': 'completed',
            'evidence': [for (var i = 0; i < checks.length; i++) 'check:$i'],
          },
      ]);
    }
    final planFinished = (jsonDecode(plan) as List).every(
      (step) => step['status'] == 'completed',
    );

    final waits = <Map<String, String>>[];
    if (response['status'] == 'waiting' && response['waitFor'] is List) {
      for (final ref in (response['waitFor'] as List).take(32)) {
        if (ref is Map &&
            ['job', 'child', 'approval'].contains(ref['kind']) &&
            ref['id'] is String &&
            (ref['id'] as String).isNotEmpty) {
          waits.add({'kind': ref['kind'], 'id': ref['id']});
        }
      }
    }
    if (response['status'] == 'complete') {
      final children = await db
          .customSelect(
            "SELECT c.id FROM agent_child_table c JOIN agent_run_table r ON r.run_id=c.current_run_id "
            "WHERE r.goal_id=? AND r.status IN ('active','queued')",
            variables: [Variable.withString(id)],
          )
          .get();
      waits.addAll(
        children.map((c) => {'kind': 'child', 'id': c.read<String>('id')}),
      );
      for (final check in checks) {
        if (['starting', 'running', 'stopping'].contains(check['status'])) {
          waits.add({'kind': 'job', 'id': check['jobId'] as String});
        }
      }
    }
    final unchanged =
        goal.checksJson == jsonEncode(checks) &&
        goal.planJson == plan &&
        pending.isEmpty;
    final repeats = unchanged
        ? (budget['unchangedAttempts'] as int? ?? 0) + 1
        : 0;
    if (goal.status == 'paused' || goal.status == 'cancelled') {
      status = goal.status;
      if (goal.waitJson != null) {
        reason = jsonDecode(goal.waitJson!)['reason'] as String?;
      }
    } else if (terminal is AgentRunCancelledEvent) {
      status = 'paused';
      reason = terminal.reason;
    } else if (terminal is AgentRunFailedEvent &&
        !terminal.error.toString().contains('Maximum turns reached')) {
      status = 'blocked';
      reason = terminal.error.toString();
    } else if (pending.isEmpty &&
        allPassed &&
        waits.isEmpty &&
        planFinished &&
        response['status'] == 'complete' &&
        (response['summary']?.toString().trim().isNotEmpty ?? false)) {
      status = 'completed';
    } else if (pending.isEmpty &&
        waits.isNotEmpty &&
        !_hasIndependentWork(response['plan'])) {
      status = 'waiting';
    } else if (pending.isEmpty && response['status'] == 'blocked') {
      status = 'blocked';
      reason = response['summary']?.toString() ?? 'No executable step';
    } else if (unchanged &&
        repeats >= math.max(1, budget['maxRetries'] as int)) {
      status = 'blocked';
      reason = 'Repeated runs produced the same verification evidence';
    }
    final settled = await _settle(
      goal,
      status,
      checks: checks,
      unchangedAttempts: status == 'queued' ? repeats : 0,
      plan: plan,
      reason: reason,
      activity: status == 'waiting' ? {'references': waits} : null,
      expectNoInputs: status == 'completed' || status == 'waiting',
    );
    if (!settled) return true;
    if (status == 'completed') {
      await cleanupJobs?.call(id);
      await learning?.collect(agentId: goal.agentId, sessionId: goal.sessionId);
    }
    return status == 'queued' || status == 'waiting';
  }

  bool _hasIndependentWork(Object? raw) {
    if (raw is! List || _plan(raw) == null) return false;
    final complete = raw
        .cast<Map>()
        .where((s) => s['status'] == 'completed')
        .map((s) => s['id'])
        .toSet();
    return raw.cast<Map>().any(
      (s) =>
          ['pending', 'active'].contains(s['status']) &&
          (s['waitFor'] == null ||
              (s['waitFor'] is List && (s['waitFor'] as List).isEmpty)) &&
          ((s['dependsOn'] as List?) ?? []).every(complete.contains),
    );
  }

  Future<bool> _awaitActivity(AgentGoalTableData goal, Map budget) async {
    final refs = (jsonDecode(goal.waitJson!)['references'] as List).cast<Map>();
    final query = db.customSelect(
      "SELECT 'goal' AS kind, id, status FROM agent_goal_table WHERE id=? "
      "UNION ALL SELECT 'job', id, status FROM agent_shell_job_table WHERE task_id=? "
      "UNION ALL SELECT 'child', c.id, r.status FROM agent_child_table c "
      "JOIN agent_run_table r ON r.run_id=c.current_run_id WHERE r.goal_id=? "
      "UNION ALL SELECT 'approval', a.id, a.status FROM agent_approval_table a "
      "JOIN agent_run_table r USING(run_id) WHERE r.goal_id=?",
      variables: List.generate(4, (_) => Variable.withString(goal.id)),
      readsFrom: {
        db.agentGoalTable,
        db.agentShellJobTable,
        db.agentRunTable,
        db.agentChildTable,
        db.agentApprovalTable,
      },
    );
    final changes = StreamIterator(query.watch());
    _waiters[goal.id] = changes;
    final deadline = goal.createdAt.add(
      Duration(milliseconds: budget['elapsedMs'] as int),
    );
    try {
      while (!_closed &&
          await changes.moveNext().timeout(
            deadline.difference(DateTime.now()),
            onTimeout: () => false,
          )) {
        final rows = changes.current;
        if (rows.first.read<String>('status') != 'waiting') return true;
        final resolved = <Map>[];
        for (final ref in refs) {
          final row = rows
              .where(
                (r) =>
                    r.data['kind'] == ref['kind'] && r.data['id'] == ref['id'],
              )
              .firstOrNull;
          if (row == null) {
            throw StateError(
              'Unknown goal activity ${ref['kind']} ${ref['id']}',
            );
          }
          if (![
            'starting',
            'running',
            'stopping',
            'active',
            'queued',
            'pending',
          ].contains(row.data['status'])) {
            resolved.add(row.data);
          }
        }
        if (resolved.isNotEmpty) {
          await _settle(goal, 'queued', activity: {'resolved': resolved});
          return true;
        }
      }
      if (!_closed) {
        await _settle(goal, 'paused', reason: 'Goal elapsed time exhausted');
      }
      return false;
    } finally {
      _waiters.remove(goal.id);
      await changes.cancel();
    }
  }

  String? _plan(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length > 128) return null;
    final ids = <String>{};
    for (final step in raw) {
      if (step is! Map ||
          step['id'] is! String ||
          !ids.add(step['id']) ||
          step['description'] is! String ||
          ![
            'pending',
            'active',
            'completed',
            'blocked',
          ].contains(step['status'])) {
        return null;
      }
    }
    for (final step in raw.cast<Map>()) {
      final dependencies = step['dependsOn'];
      if (dependencies != null &&
          (dependencies is! List ||
              dependencies.any((v) => v == step['id'] || !ids.contains(v)))) {
        return null;
      }
    }
    return jsonEncode(raw);
  }

  Future<bool> _settle(
    AgentGoalTableData goal,
    String status, {
    List<Map<String, dynamic>>? checks,
    String? reason,
    Map<String, dynamic>? activity,
    String? plan,
    bool expectNoInputs = false,
    int unchangedAttempts = 0,
  }) => db.transaction(() async {
    if (expectNoInputs) {
      final inputs =
          await (db.select(db.agentCommandTable)
                ..where(
                  (c) => c.goalId.equals(goal.id) & c.status.equals('accepted'),
                )
                ..limit(1))
              .getSingleOrNull();
      if (inputs != null) return false;
    }
    final current = await get(goal.id);
    final budget = jsonDecode(current.budgetJson) as Map;
    budget['unchangedAttempts'] = unchangedAttempts;
    budget.remove('retryAfter');
    if (unchangedAttempts > 0) {
      final milliseconds = 125 * (1 << math.min(unchangedAttempts - 1, 3));
      budget['retryAfter'] =
          DateTime.now().millisecondsSinceEpoch + milliseconds;
    }
    final since = budget.remove('activeSince') as int?;
    if (since != null) {
      budget['spentMs'] =
          (budget['spentMs'] as int? ?? 0) +
          math.max(0, DateTime.now().millisecondsSinceEpoch - since);
    }
    final changed =
        await (db.update(db.agentGoalTable)..where(
              (g) =>
                  g.id.equals(goal.id) &
                  g.revision.equals(goal.revision) &
                  g.status.equals(goal.status),
            ))
            .write(
              AgentGoalTableCompanion(
                status: Value(status),
                budgetJson: Value(jsonEncode(budget)),
                revision: Value(goal.revision + 1),
                activeRunId: const Value(null),
                waitJson: Value(
                  activity != null
                      ? jsonEncode(activity)
                      : reason == null
                      ? null
                      : jsonEncode({'reason': reason}),
                ),
                planJson: Value(plan ?? goal.planJson),
                checksJson: Value(
                  checks == null ? goal.checksJson : jsonEncode(checks),
                ),
              ),
            );
    return changed == 1;
  });

  Future<List<Map<String, dynamic>>> _verify(
    AgentGoalTableData goal,
    Map contract,
  ) async {
    final checks = <Map<String, dynamic>>[];
    for (final gate in (contract['verification'] as List).cast<Map>()) {
      final result = <String, dynamic>{'gate': gate, 'passed': false};
      try {
        final grant = await workspaces.binding(goal.agentId, goal.sessionId);
        if (grant?.grantVersion != contract['boundaries']['grantVersion']) {
          throw StateError('Workspace grant changed');
        }
        if (gate['kind'] == 'fileContains') {
          final ws = await workspaces.current(goal.agentId, goal.sessionId);
          if (ws == null || ws.id != goal.workspaceId) {
            throw StateError('Workspace unavailable');
          }
          final file = await (await workspaces.openWorkspace(
            ws,
          )).verifyText(gate['path'] as String, gate['text'] as String);
          result.addAll(file);
        } else if (gate['kind'] == 'artifact') {
          final artifact = await db
              .customSelect(
                'SELECT a.id,a.content_hash,a.session_id FROM agent_artifact_table a '
                'JOIN agent_run_table r ON a.run_id=r.run_id AND a.session_id=r.session_id '
                'WHERE r.goal_id=? AND a.name=? AND a.agent_id=? AND a.workspace_id=? '
                'ORDER BY a.created_at DESC,a.rowid DESC LIMIT 1',
                variables: [
                  Variable.withString(goal.id),
                  Variable.withString(gate['name']),
                  Variable.withString(goal.agentId),
                  Variable.withString(goal.workspaceId ?? ''),
                ],
              )
              .getSingleOrNull();
          if (artifact != null) {
            final bytes = await workspaces.artifacts.open(
              id: artifact.read<String>('id'),
              sessionId: artifact.read<String>('session_id'),
              workspaceId: goal.workspaceId ?? '',
              agentId: goal.agentId,
            );
            final digest = (await sha256.bind(bytes).single).toString();
            result['artifact'] = artifact.data;
            result['observedHash'] = digest;
            result['passed'] = digest == artifact.read<String>('content_hash');
          }
        } else {
          final jobs =
              await (db.select(db.agentShellJobTable)
                    ..where(
                      (j) =>
                          j.taskId.equals(goal.id) &
                          j.agentId.equals(goal.agentId) &
                          j.sessionId.equals(goal.sessionId) &
                          j.workspaceId.equals(goal.workspaceId ?? ''),
                    )
                    ..orderBy([
                      (j) => OrderingTerm.desc(j.startedAt),
                      (j) => OrderingTerm.desc(j.rowId),
                    ]))
                  .get();
          final job = jobs.where((j) {
            final signature = jsonDecode(j.command) as List;
            return signature.first == gate['command'] &&
                jsonEncode(signature[1] ?? []) ==
                    jsonEncode(gate['args'] ?? []);
          }).firstOrNull;
          result['passed'] = job?.exitCode == 0 && job?.status == 'completed';
          result['status'] = job?.status;
          result['jobId'] = job?.id;
          result['exitCode'] = job?.exitCode;
        }
      } catch (error) {
        result['error'] = error.toString();
      }
      checks.add(result);
    }
    return checks;
  }

  Future<void> close() async {
    _closed = true;
    await Future.wait(_waiters.values.toList().map((w) => w.cancel()));
    await Future.wait(_pumps.values.toList());
  }
}
