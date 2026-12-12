import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;

class _Runner implements AgentRunner {
  _Runner(this.reply);
  final Future<String> Function(String, List<Message>) reply;
  final seen = <List<Message>>[];
  @override
  Stream<ChatAgentEvent> runStream({
    required String agentId,
    required String runId,
    required String sessionId,
    required ModelConfig modelConfig,
    required List<Message> historyMessages,
    required String userPrompt,
    String? generationId,
    String? instanceId,
    CancelToken? cancelToken,
    int maxTurns = 25,
    Set<String>? allowedTools,
    void Function()? onFirstToken,
  }) async* {
    seen.add(historyMessages);
    yield ModelTurnStartedEvent(
      runId: runId,
      sessionId: sessionId,
      turnIndex: 1,
      model: 'fixture',
    );
    final answer = await reply(runId, historyMessages);
    yield AgentRunCompletedEvent(
      runId: runId,
      sessionId: sessionId,
      finalResponse: rt.ModelMessage(
        model: 'fixture',
        textOutput: answer,
        timestamp: 1,
      ),
    );
  }

  @override
  Future<void> stop(String runId) async {}
}

void main() {
  late AppDatabase db;
  late AgentWorkspaceRepository workspaces;
  late Directory temp;
  late File result;
  late GoalCoordinator goals;
  late RunCoordinator runs;
  late _Runner runner;
  const complete = '{"status":"complete","summary":"verified"}';
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('gsmlg-goal-check');
    db = AppDatabase.forTesting();
    workspaces = AgentWorkspaceRepository(
      db,
      applicationSupport: () async => temp,
    );
    final directory = await Directory('${temp.path}/project').create();
    result = File('${directory.path}/result.txt');
    await result.writeAsString('pending');
    await workspaces.bind(
      agentId: 'agent',
      sessionId: 'session',
      root: directory.path,
    );
  });
  tearDown(() async {
    await goals.close();
    await runs.close();
    await db.close();
    await temp.delete(recursive: true);
  });
  Future<void> create(
    Future<String> Function(String, List<Message>) reply, {
    int steps = 4,
    Duration? runTime,
    List<Map<String, dynamic>>? verification,
  }) async {
    runner = _Runner(reply);
    runs = RunCoordinator(db, runner);
    goals = GoalCoordinator(db, runs, workspaces);
    await goals.create(
      id: 'goal',
      agentId: 'agent',
      sessionId: 'session',
      outcome: 'repair result',
      verification:
          verification ??
          [
            {'kind': 'fileContains', 'path': 'result.txt', 'text': 'pass'},
          ],
      modelConfig: const ModelConfig(),
      maxSteps: steps,
      runTime: runTime,
    );
  }

  Future<AgentGoalTableData> settled() => goals
      .forSession('session')
      .map((rows) => rows.single)
      .firstWhere((g) => ['blocked', 'completed', 'paused'].contains(g.status))
      .timeout(const Duration(seconds: 15));

  test(
    'foreground chat and scheduler share one writer for the same conversation',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      runner = _Runner((id, _) async {
        if (id == 'chat') {
          started.complete();
          await release.future;
        }
        return 'HEARTBEAT_OK';
      });
      runs = RunCoordinator(db, runner);
      goals = GoalCoordinator(db, runs, workspaces);
      final now = DateTime.utc(2026, 12, 1);
      final scheduler = AgentScheduler(db, runs, workspaces, now: () => now);
      addTearDown(scheduler.close);
      await AgentRepository(db).save(
        AgentDefinition(
          id: 'agent',
          name: 'Shared session',
          config: const ModelConfig(),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db
          .into(db.chatConversationTable)
          .insert(
            ChatConversationTableCompanion.insert(
              id: 'session',
              title: 'Shared',
              agentId: const Value('agent'),
            ),
          );
      await scheduler.configure(
        id: 'scheduled',
        agentId: 'agent',
        prompt: 'Inspect project',
        zone: 'UTC',
        first: now,
        boundSession: 'session',
        reuseSession: true,
      );
      final foreground = runs
          .runStream(
            runId: 'chat',
            agentId: 'agent',
            sessionId: 'session',
            modelConfig: const ModelConfig(),
            userPrompt: 'Foreground message',
            historyMessages: const [],
          )
          .last;
      try {
        await started.future;
        await scheduler.tick();
        final rows = await db.select(db.agentRunTable).get();
        expect(rows.map((r) => r.sessionId).toSet(), {'session'});
        expect(rows.map((r) => r.status), ['active', 'queued']);
        expect(runner.seen, hasLength(1));
      } finally {
        release.complete();
      }
      await foreground;
      final occurrence = await db.select(db.agentOccurrenceTable).getSingle();
      await runs.observe(occurrence.runId).last;
      final messages = await db.select(db.chatMessageTable).get();
      expect(messages.map((m) => m.content), [
        'Foreground message',
        'Inspect project',
      ]);
      expect(runner.seen, hasLength(2));
    },
  );

  test(
    'a later failed verification wins when two jobs share a timestamp',
    () async {
      final ws = (await workspaces.current('agent', 'session'))!;
      await create(
        (runId, _) async {
          for (final code in [0, 1]) {
            await db
                .into(db.agentShellJobTable)
                .insert(
                  AgentShellJobTableCompanion.insert(
                    id: 'job-$code',
                    agentId: 'agent',
                    sessionId: 'session',
                    workspaceId: ws.id,
                    grantVersion: 'fixture',
                    hostId: 'local',
                    runId: runId,
                    invocationId: 'verify-$code',
                    taskId: const Value('goal'),
                    lifetime: 'task',
                    command: '["test",[]]',
                    cwd: '.',
                    status: code == 0 ? 'completed' : 'failed',
                    exitCode: Value(code),
                    startedAt: Value(DateTime.utc(2026)),
                  ),
                );
          }
          return complete;
        },
        steps: 1,
        verification: [
          {'kind': 'shellExit', 'command': 'test', 'args': <String>[]},
        ],
      );
      final goal = await settled();
      expect(goal.status, 'paused');
      final gate = jsonDecode(goal.checksJson).single;
      expect(gate['jobId'], 'job-1');
      expect(gate['passed'], false);
    },
  );
  test(
    'artifact gate rechecks stored bytes and accepts the repaired delivery',
    () async {
      final workspace = (await workspaces.current('agent', 'session'))!;
      await create(
        (id, history) async {
          final saved = await workspaces.archiveContextPart(
            agentId: 'agent',
            sessionId: 'session',
            workspaceId: workspace.id,
            runId: id,
            sourceId: 'result',
            name: 'proof.txt',
            mediaType: 'text/plain',
            bytes: utf8.encode('verified'),
          );
          if (id.endsWith(':1')) {
            final dir = await workspaces.storeDirectory();
            await File(
              '${dir.path}/artifacts/${saved["id"]}',
            ).writeAsString('modified');
          } else {
            expect(history.single.content, contains('"passed":false'));
          }
          return complete;
        },
        verification: [
          {'kind': 'artifact', 'name': 'proof.txt'},
        ],
      );
      final done = await settled();
      expect(done.status, 'completed', reason: done.waitJson);
      expect(done.attempts, 2);
      final check = jsonDecode(done.checksJson).single;
      expect(check['observedHash'], check['artifact']['content_hash']);
      expect((await db.select(db.agentArtifactTable).get()).length, 2);
    },
  );
  test(
    'failed gate returns evidence to next run despite a completion claim',
    () async {
      await create((id, history) async {
        if (id.endsWith(':2')) {
          expect(history.single.content, contains('"passed":false'));
          await result.writeAsString('pass');
        }
        return complete;
      });
      final done = await settled();
      expect(done.status, 'completed', reason: done.waitJson);
      expect(done.attempts, 2);
      expect(jsonDecode(done.checksJson).single['passed'], true);
      final transcript = await db.select(db.chatMessageTable).get();
      expect(transcript.map((m) => m.content), ['repair result']);
    },
  );
  for (final alreadyExited in [true, false]) {
    test(
      'goal wakes once when job exits ${alreadyExited ? "before" : "after"} wait registration',
      () async {
        await create((id, history) async {
          if (id.endsWith(':2')) {
            expect(history.single.content, contains('"resolved"'));
            await result.writeAsString('pass');
            return complete;
          }
          await db
              .into(db.agentShellJobTable)
              .insert(
                AgentShellJobTableCompanion.insert(
                  id: 'verify',
                  agentId: 'agent',
                  sessionId: 'session',
                  workspaceId: 'ws',
                  grantVersion: 'v1',
                  hostId: 'local',
                  runId: id,
                  taskId: const Value('goal'),
                  invocationId: 'call',
                  lifetime: 'task',
                  command: '["verify",[]]',
                  cwd: '.',
                  status: alreadyExited ? 'completed' : 'running',
                ),
              );
          return '{"status":"waiting","waitFor":[{"kind":"job","id":"verify"}]}';
        });
        if (!alreadyExited) {
          await goals
              .forSession('session')
              .firstWhere((rows) => rows.single.status == 'waiting');
          expect(runner.seen, hasLength(1));
          await (db.update(
            db.agentShellJobTable,
          )..where((j) => j.id.equals('verify'))).write(
            const AgentShellJobTableCompanion(
              status: Value('completed'),
              exitCode: Value(0),
            ),
          );
        }
        final done = await settled();
        expect(done.status, 'completed', reason: done.waitJson);
        expect(done.attempts, 2);
      },
    );
  }
  test('goal runs independent steps while a plan step waits', () async {
    await create((id, history) async {
      if (id.endsWith(':1')) {
        return jsonEncode({
          'status': 'waiting',
          'waitFor': [
            {'kind': 'job', 'id': 'verify'},
          ],
          'plan': [
            {
              'id': 'check',
              'description': 'Waiting for verification',
              'status': 'blocked',
            },
            {
              'id': 'repair',
              'description': 'Repair file',
              'status': 'pending',
              'dependsOn': [],
            },
          ],
        });
      }
      await result.writeAsString('pass');
      return jsonEncode({
        'status': 'complete',
        'summary': 'Verified',
        'plan': [
          for (final step in ['check', 'repair'])
            {
              'id': step,
              'description': step,
              'status': 'completed',
              'dependsOn': [],
            },
        ],
      });
    });
    final done = await settled();
    expect(done.status, 'completed', reason: done.waitJson);
    expect(done.attempts, 2);
  });
  test(
    'verification covers the full granted file and a declared unfinished step blocks completion',
    () async {
      await result.writeAsString('${'earlier line\n' * 2400}pass');
      await create(
        (id, _) async => jsonEncode({
          'status': 'complete',
          'summary': 'Verified',
          'plan': [
            {
              'id': 'review',
              'description': 'Review file',
              'status': id.endsWith(':1') ? 'pending' : 'completed',
              'dependsOn': [],
            },
          ],
        }),
      );
      final done = await settled();
      expect(done.status, 'completed', reason: done.waitJson);
      expect(done.attempts, 2);
      expect(jsonDecode(done.checksJson).single['passed'], true);
    },
  );
  test(
    'revoking then granting the same workspace cannot satisfy the old goal',
    () async {
      await create((id, _) async {
        await workspaces.unbind('agent', 'session');
        await workspaces.bind(
          agentId: 'agent',
          sessionId: 'session',
          root: result.parent.path,
        );
        await result.writeAsString('pass');
        return complete;
      });
      final done = await settled();
      expect(done.status, 'blocked');
      expect(done.attempts, 1);
      expect(jsonDecode(done.checksJson).single['passed'], false);
    },
  );
  test(
    'queue commits distinct later user input after current work, preserving FIFO order',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      await result.writeAsString('pass');
      await create((id, _) async {
        if (id.endsWith(':1')) {
          entered.complete();
          await release.future;
        }
        return complete;
      });
      await entered.future;
      for (final text in ['second', 'third']) {
        expect(
          await goals.command(
            id: 'goal',
            commandId: text,
            kind: 'queue',
            caller: 'user',
            message: text,
          ),
          'accepted',
        );
      }
      release.complete();
      final done = await settled();
      expect(done.attempts, 3, reason: done.waitJson);
      final transcript = await db.select(db.chatMessageTable).get();
      expect(transcript.map((m) => m.content), [
        'repair result',
        'second',
        'third',
      ]);
    },
  );
  test('user extends the paused budget once before resuming', () async {
    await create(
      (id, _) async {
        if (id.endsWith(':2')) await result.writeAsString('pass');
        return complete;
      },
      steps: 1,
      runTime: const Duration(minutes: 2),
    );
    expect((await settled()).status, 'paused');
    for (var i = 0; i < 2; i++) {
      await goals.extendBudget(
        'goal',
        commandId: 'extend-once',
        steps: 1,
        tools: 1,
        elapsed: const Duration(minutes: 3),
      );
    }
    final budget = jsonDecode((await goals.get('goal')).budgetJson);
    expect(budget['maxSteps'], 2);
    expect(budget['runTimeMs'], const Duration(minutes: 5).inMilliseconds);
    await goals.command(
      id: 'goal',
      commandId: 'resume-1',
      kind: 'resume',
      caller: 'user',
    );
    final done = await settled();
    expect(done.status, 'completed', reason: done.waitJson);
  });
  test(
    'local contract revision preserves history and rejects a stale edit',
    () async {
      await create((_, _) async => complete, steps: 1);
      final old = await settled();
      final checks = [
        {'kind': 'fileContains', 'path': 'result.txt', 'text': 'pending'},
      ];
      Future<void> edit(String id, int revision) => goals.revise(
        'goal',
        commandId: id,
        expectedRevision: revision,
        outcome: 'inspect result',
        verification: checks,
      );
      await edit('change', old.revision);
      await edit('change', old.revision);
      await expectLater(edit('stale', old.revision), throwsStateError);
      final changed = await goals.get('goal');
      expect(jsonDecode(changed.contractJson)['outcome'], 'inspect result');
      expect(jsonDecode(changed.checksJson), isEmpty);
      final command = await (db.select(
        db.agentCommandTable,
      )..where((c) => c.kind.equals('revise'))).getSingle();
      expect(command.caller, 'local-ui');
      expect(
        jsonDecode(command.payloadJson)['previous'],
        jsonDecode(old.contractJson),
      );
      await goals.extendBudget('goal', commandId: 'extend', steps: 1, tools: 0);
      await goals.command(
        id: 'goal',
        commandId: 'resume',
        kind: 'resume',
        caller: 'local-ui',
      );
      expect((await settled()).status, 'completed');
    },
  );

  test(
    'unchanged plan and evidence back off then block within the retry budget',
    () async {
      final starts = <DateTime>[];
      await create((_, _) async {
        starts.add(DateTime.now());
        return complete;
      }, steps: 10);
      final done = await settled();
      expect(done.status, 'blocked');
      expect(done.attempts, 4);
      expect(
        starts[3].difference(starts[1]).inMilliseconds,
        greaterThanOrEqualTo(355),
      );
    },
  );

  test('budget exhaustion preserves failing verification and pauses', () async {
    await create((_, _) async => complete, steps: 1);
    final done = await settled();
    expect(done.status, 'paused', reason: done.waitJson);
    expect(done.attempts, 1);
    expect(jsonDecode(done.checksJson).single['passed'], false);
  });
  test(
    'steer accepted during a final reply is applied once before goal completion',
    () async {
      final started = Completer<void>(), release = Completer<void>();
      await result.writeAsString('pass');
      await create((id, history) async {
        if (id.endsWith(':1')) {
          started.complete();
          await release.future;
        } else {
          expect(history.single.content, contains('include audit'));
        }
        return complete;
      });
      await started.future;
      Future<String> submit() => goals.command(
        id: 'goal',
        commandId: 'user-1',
        kind: 'steer',
        caller: 'user',
        message: 'include audit',
      );
      expect(await submit(), 'accepted');
      expect(await submit(), 'accepted');
      release.complete();
      expect((await settled()).status, 'completed');
      expect(await submit(), 'applied');
      expect(runner.seen, hasLength(2));
      expect(
        (await (db.select(
          db.agentCommandTable,
        )..where((c) => c.kind.equals('steer'))).getSingle()).appliedRunId,
        'goal:run:2',
      );
    },
  );
}
