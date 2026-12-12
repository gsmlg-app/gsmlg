import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:isolate_orchestrator/isolate_orchestrator.dart';

import 'support/desktop_agent_fixtures.dart';

class _Vault extends Fake implements VaultRepository {
  final values = <String, String>{};
  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<String?> read({required String key}) async => values[key];
  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}

class _Runner implements AgentRunner {
  Completer<void>? hold;
  final entered = Completer<void>();
  final calls = <String>[];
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
    expect(allowedTools, isEmpty);
    if (runId.startsWith('gateway:')) expect(maxTurns, 1);
    expect(modelConfig.allowFallbackToCloud, false);
    calls.add(userPrompt);
    if (!entered.isCompleted) entered.complete();
    await hold?.future;
    yield AgentRunCompletedEvent(
      runId: runId,
      sessionId: sessionId,
      finalResponse: const rt.ModelMessage(
        model: 'fixture',
        textOutput: 'Read complete',
      ),
    );
  }

  @override
  Future<void> stop(String runId) async {}
}

class _DocumentModel implements LocalLlmGateway {
  final inputs = <Message>[];
  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) async* {
    expect(tools, isEmpty);
    inputs.addAll(messages);
    yield const ChatTextChunk('Document-only answer');
  }

  @override
  Future<void> stop() async {}
}

void main() {
  late Directory temp, project;
  late AppDatabase db;
  late AgentWorkspaceRepository workspaces;
  late _Vault vault;
  late _Runner runner;
  late RunCoordinator runs;
  late AgentGateway host;
  late AgentScheduler scheduler;
  late GoalCoordinator goals;
  late RemoteGatewayClient client;
  late GatewayPair pair;
  late Uri uri;
  setUp(() async {
    db = AppDatabase.forTesting();
    vault = _Vault();
    temp = await Directory.systemTemp.createTemp('agent-gateway-test');
    project = await Directory(p.join(temp.path, 'project')).create();
    final support = await Directory(p.join(temp.path, 'support')).create();
    workspaces = AgentWorkspaceRepository(
      db,
      applicationSupport: () async => support,
    );
    await workspaces.bind(
      agentId: 'agent',
      sessionId: 'session',
      root: project.path,
    );
    runner = _Runner();
    runs = RunCoordinator(db, runner);
    await runs.start();
    await AgentRepository(db).save(
      AgentDefinition(
        id: 'agent',
        name: 'Local reader',
        config: const ModelConfig(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    scheduler = AgentScheduler(db, runs, workspaces);
    goals = GoalCoordinator(db, runs, workspaces);
    host = AgentGateway(
      workspaces,
      vault,
      runs: runs,
      goals: goals,
      scheduler: scheduler,
    );
    expect(host.port, isNull);
    pair = await host.pair('agent', 'session', 'Phone');
    final port = await host.start();
    expect(host.address!.isLoopback, true);
    uri = Uri.parse('http://127.0.0.1:$port');
    client = RemoteGatewayClient(_Vault());
  });
  tearDown(() async {
    await client.close();
    await host.close();
    await scheduler.close();
    await goals.close();
    await runs.close();
    await db.close();
    await temp.delete(recursive: true);
  });
  Future<int> status(String path, {String? auth}) async {
    final http = HttpClient();
    try {
      final request = await http.getUrl(uri.resolve(path));
      if (auth != null) request.headers.set('Authorization', 'Bearer $auth');
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      http.close(force: true);
    }
  }

  test(
    'local confirmation fixes the project, model and read-only tool profile; request retries never rerun',
    () async {
      expect(await status('/v1/snapshot'), 401);
      final state = await client.connect(uri.toString(), pair.token);
      expect(state['workspaces'], hasLength(1));
      expect(state['sessions'], ['session']);
      await File(
        p.join(project.path, 'note.txt'),
      ).writeAsString('A fixture paragraph.');
      expect(
        (await client.projectFile('note.txt'))['content'],
        'A fixture paragraph.',
      );
      await expectLater(
        client.projectFile('../lost.txt'),
        throwsA(isA<GatewayProblem>()),
      );
      final intent = {
        'id': 'read-a',
        'kind': 'start',
        'path': 'note.txt',
        'prompt': 'Summarize the file',
      };
      final receipt = await client.submit(intent);
      expect(runner.calls, isEmpty);
      expect(await client.submit(intent), receipt);
      await expectLater(
        client.submit({...intent, 'prompt': 'Other'}),
        throwsA(isA<GatewayProblem>()),
      );
      await expectLater(
        client.submit({...intent, 'id': 'other', 'owner': 'another'}),
        throwsA(isA<GatewayProblem>()),
      );
      await expectLater(
        client.submit({'id': 'x', 'kind': 'exec_command'}),
        throwsA(isA<GatewayProblem>()),
      );
      await host.decide(
        pair.id,
        receipt['id'],
        allow: true,
        model: const ModelConfig(),
      );
      await (db.select(db.agentRunTable))
          .watch()
          .firstWhere((rows) => rows.any((r) => r.status == 'completed'))
          .timeout(const Duration(seconds: 5));
      expect(runner.calls.single, contains('A fixture paragraph.'));
      expect((await client.submit(intent))['status'], 'applied');
      await expectLater(
        host.decide(
          pair.id,
          receipt['id'],
          allow: true,
          model: const ModelConfig(),
        ),
        throwsA(isA<GatewayProblem>()),
      );
      await workspaces.unbind('agent', 'session');
      await workspaces.bind(
        agentId: 'agent',
        sessionId: 'session',
        root: project.path,
      );
      expect(await status('/v1/snapshot', auth: pair.token), 403);
    },
  );
  test('document approval isolates the persisted model and chat state', () async {
    final storage = ChatStorageRepository(db);
    final conversation = Conversation.create(id: 'session', agentId: 'agent');
    await storage.saveConversation(conversation);
    final state = rt.AgentState(sessionId: 'session');
    state.history.messages.addAll([
      rt.UserMessage([rt.TextPart('Local private question')]),
      rt.ModelMessage(model: 'fixture', textOutput: 'Local private reply'),
    ]);
    final original = jsonEncode(state.toJson());
    await storage.saveAgentState('session', original);
    final home = await workspaces.agentHome('agent');
    await File(
      p.join(home.path, 'USER.md'),
    ).writeAsString('Local private home profile');
    final skill = await Directory(
      p.join(home.path, 'skills', 'private'),
    ).create();
    await File(p.join(skill.path, 'SKILL.md')).writeAsString(
      '---\nname: private\ndescription: Local private skill\n---\nFollow the local workflow.\n',
    );
    final ordinary = jsonEncode(await workspaces.context('agent', 'session'));
    expect(ordinary, contains('Local private home profile'));
    expect(ordinary, contains('Local private skill'));
    final model = _DocumentModel();
    final hub = IsolateHub();
    await hub.start();
    final services = AgentServicesServer(
      secrets: FixtureSecrets(),
      data: FixtureToolData(),
      localLlm: model,
      workspaces: workspaces,
      journal: InvocationJournal(db),
      sessionStore: storage,
    );
    final worker = AgentHost(
      logIngest: null,
      hub: hub,
      services: services,
      secrets: FixtureSecrets(),
      loadDefinition: AgentRepository(db).get,
    );
    final isolatedRuns = RunCoordinator(db, worker);
    final gateway = AgentGateway(workspaces, vault, runs: isolatedRuns);
    try {
      await File(
        p.join(project.path, 'selected.txt'),
      ).writeAsString('Selected document body');
      final port = await gateway.start();
      await client.connect('http://127.0.0.1:$port', pair.token);
      final receipt = await client.submit({
        'kind': 'start',
        'id': 'isolated',
        'path': 'selected.txt',
        'prompt': 'Summarize this document',
      });
      await gateway.decide(
        pair.id,
        receipt['id'],
        allow: true,
        model: const ModelConfig(),
      );
      final run = await db
          .select(db.agentRunTable)
          .watchSingle()
          .firstWhere((r) => !['active', 'queued'].contains(r.status))
          .timeout(const Duration(seconds: 10));
      expect(run.status, 'completed');
      expect(run.sessionId, run.runId);
      final input = model.inputs.map((m) => m.content).join(' ');
      expect(input, contains('Selected document body'));
      expect(input, isNot(contains('Local private')));
      expect(await storage.loadAgentState('session'), original);
      expect(await storage.loadMessages('session'), isEmpty);
      expect(
        (await storage.loadMessages(run.sessionId)).map((m) => m.content),
        contains('Document-only answer'),
      );
      expect((await storage.loadConversations()).map((c) => c.id), ['session']);
      const oldId = 'pre-isolation';
      final legacyId = 'gateway:${pair.id}:$oldId';
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: legacyId,
              agentId: 'agent',
              sessionId: 'session',
              requestHash: 'old',
              requestJson: '{}',
              status: 'completed',
            ),
          );
      await db
          .into(db.agentRunEventTable)
          .insert(
            AgentRunEventTableCompanion.insert(
              runId: legacyId,
              ownerEpoch: 1,
              revision: 1,
              eventJson: jsonEncode({
                'type': 'runCompleted',
                'finalResponse': {
                  'textOutput': 'Local private leaked in old output',
                },
              }),
            ),
          );
      final remote = await client.snapshot();
      expect(jsonEncode(remote), isNot(contains('Local private')));
      expect(jsonEncode(remote['events']), contains('Document-only answer'));
    } finally {
      await gateway.close();
      await isolatedRuns.close();
      await worker.dispose();
      await services.close();
      await hub.stop();
    }
  });

  test(
    'unattended commands resume, queue and steer only the bound tool-free goal',
    () async {
      await goals.start();
      final grant = (await workspaces.binding('agent', 'session'))!;
      Future<void> seed(
        String id, {
        List<String>? tools = const [],
        ModelConfig model = const ModelConfig(),
        String? pin,
        String session = 'session',
      }) async {
        await db
            .into(db.agentGoalTable)
            .insert(
              AgentGoalTableCompanion.insert(
                id: id,
                agentId: 'agent',
                sessionId: session,
                workspaceId: Value(grant.workspaceId),
                status: 'paused',
                attempts: const Value(1),
                contractJson: jsonEncode({
                  'schemaVersion': 1,
                  'outcome': 'Read',
                  'verification': [
                    {'kind': 'fileContains', 'path': 'note', 'text': 'ok'},
                  ],
                  'boundaries': {
                    'hostId': 'local',
                    'workspaceId': grant.workspaceId,
                    'grantVersion': pin ?? grant.grantVersion,
                    'allowedTools': tools,
                    'allowedChildAgents': [],
                    'approvalPolicy': 'ask',
                  },
                }),
                budgetJson: jsonEncode({
                  'maxSteps': 3,
                  'maxTokens': 2000,
                  'maxTools': 0,
                  'maxRetries': 1,
                  'maxAgents': 1,
                  'maxDepth': 0,
                  'elapsedMs': 60000,
                }),
                checksJson: '[]',
                planJson: '[]',
                modelConfigJson: jsonEncode(model.toWire()),
              ),
            );
      }

      await seed('reader');
      await seed('open', tools: null);
      await seed('writer', tools: ['write_file']);
      await seed('oldGrant', pin: 'revoked');
      await seed('cloud', model: const ModelConfig(allowFallbackToCloud: true));
      await seed('other', session: 'other');
      final state = await client.connect(uri.toString(), pair.token);
      expect(
        (state['tasks'] as List)
            .where((t) => t['readOnlyControls'] == true)
            .map((t) => t['id']),
        ['reader'],
      );
      for (final id in ['open', 'writer', 'cloud', 'oldGrant', 'other']) {
        await expectLater(
          client.submit({
            'id': 'bad-$id',
            'kind': 'goalResume',
            'target': id,
            'revision': 0,
          }),
          throwsA(isA<GatewayProblem>()),
        );
      }
      final queued = {
        'id': 'queue',
        'kind': 'goalQueue',
        'target': 'reader',
        'revision': 0,
        'prompt': 'Review the existing summary',
      };
      final ack = await client.submit(queued);
      expect(ack['status'], 'applied');
      expect(await client.submit(queued), ack);
      await expectLater(
        client.submit({...queued, 'revision': 99}),
        throwsA(isA<GatewayProblem>()),
      );
      await expectLater(
        client.submit({...queued, 'id': 'new-file', 'path': 'different.txt'}),
        throwsA(isA<GatewayProblem>()),
      );
      expect((await db.select(db.agentCommandTable).get()).length, 1);
      runner.hold = Completer<void>();
      try {
        final goal = await goals.get('reader');
        final resume = {
          'id': 'resume',
          'kind': 'goalResume',
          'target': 'reader',
          'revision': goal.revision,
        };
        await expectLater(
          client.submit({...resume, 'revision': 99}),
          throwsA(isA<GatewayProblem>()),
        );
        expect((await client.submit(resume))['status'], 'applied');
        await runner.entered.future.timeout(const Duration(seconds: 5));
        expect(runner.calls.single, contains('Review the existing summary'));
        final running = await goals.get('reader');
        expect(
          (await client.submit({
            'id': 'steer',
            'kind': 'goalSteer',
            'target': 'reader',
            'revision': running.revision,
            'prompt': 'Focus the summary',
          }))['status'],
          'applied',
        );
        final rows = await db.select(db.agentCommandTable).get();
        expect(rows.map((r) => r.kind), ['queue', 'resume', 'steer']);
        expect(rows.every((r) => r.caller == pair.id), true);
        expect(await host.pending(pair.id).first, isEmpty);
        await goals.command(
          id: 'reader',
          commandId: 'local-pause',
          kind: 'pause',
          caller: 'local-ui',
        );
      } finally {
        runner.hold!.complete();
      }
    },
  );
  test(
    'host review binds a pending read approval to its immutable target',
    () async {
      await client.connect(uri.toString(), pair.token);
      final run = 'gateway:${pair.id}:review';
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: run,
              agentId: 'agent',
              sessionId: 'session',
              requestHash: 'fixture',
              requestJson: '{}',
              status: 'active',
            ),
          );
      for (final tool in ['read_file', 'write_file']) {
        await db
            .into(db.agentInvocationTable)
            .insert(
              AgentInvocationTableCompanion.insert(
                runId: run,
                invocationId: tool,
                sessionId: 'session',
                ownerEpoch: 1,
                toolName: tool,
                arguments: jsonEncode({'path': 'guide.txt'}),
                targetHash: 'hash-$tool',
                status: 'prepared',
              ),
            );
        await db
            .into(db.agentApprovalTable)
            .insert(
              AgentApprovalTableCompanion.insert(
                id: tool,
                runId: run,
                invocationId: tool,
                sessionId: 'session',
                targetHash: 'hash-$tool',
                status: 'pending',
                expiresAt: DateTime.now().add(const Duration(minutes: 2)),
              ),
            );
      }
      await expectLater(
        client.submit({
          'id': 'no',
          'kind': 'approveRead',
          'target': 'write_file',
        }),
        throwsA(isA<GatewayProblem>()),
      );
      final result = await client.submit({
        'id': 'yes',
        'kind': 'approveRead',
        'target': 'read_file',
      });
      final request = await db.select(db.agentGatewayRequestTable).getSingle();
      expect(
        jsonDecode(request.payloadJson),
        containsPair('projectPath', 'guide.txt'),
      );
      expect(
        (await db.select(db.agentApprovalTable).get()).every(
          (r) => r.status == 'pending',
        ),
        true,
      );
      await host.decide(pair.id, result['id'], allow: true);
      expect(
        (await (db.select(
          db.agentApprovalTable,
        )..where((r) => r.id.equals('read_file'))).getSingle()).status,
        'allowed',
      );
    },
  );

  test(
    'host-confirmed schedules stay bound to the local read-only profile',
    () async {
      await client.connect(uri.toString(), pair.token);
      final create = await client.submit({
        'id': 'schedule',
        'kind': 'scheduleCreate',
        'prompt': 'Summarize this project',
        'first': DateTime.now()
            .toUtc()
            .add(const Duration(days: 1))
            .toIso8601String(),
      });
      expect(await db.select(db.agentScheduleTable).get(), isEmpty);
      await host.decide(pair.id, create['id'], allow: true);
      final stored = await db.select(db.agentScheduleTable).getSingle();
      expect(stored.id, 'gateway:${pair.id}:schedule');
      expect(
        jsonDecode(stored.configJson),
        containsPair('localModelOnly', true),
      );
      final off = await client.submit({
        'id': 'off',
        'kind': 'scheduleDisable',
        'target': stored.id,
      });
      expect(stored.enabled, true);
      await host.decide(pair.id, off['id'], allow: true);
      expect(
        (await db.select(db.agentScheduleTable).getSingle()).enabled,
        false,
      );
    },
  );

  test(
    'A40 scoped WS reset, durable cursor replay and a stalled observer',
    () async {
      final run = 'gateway:${pair.id}:doc';
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: run,
              agentId: 'agent',
              sessionId: run,
              requestHash: 'f',
              requestJson: '{}',
              status: 'completed',
            ),
          );
      Future<int> event(int n) => db
          .into(db.agentRunEventTable)
          .insert(
            AgentRunEventTableCompanion.insert(
              runId: run,
              ownerEpoch: 1,
              revision: n,
              eventJson: jsonEncode({
                'type': 'turnCompleted',
                'message': {'content': 'answer $n'},
              }),
            ),
          );
      await event(1);
      final state = await client.connect(uri.toString(), pair.token);
      final stalled = await WebSocket.connect(
        uri
            .replace(
              scheme: 'ws',
              path: '/v1/events',
              queryParameters: {'after': '1'},
            )
            .toString(),
        headers: {'Authorization': 'Bearer ${pair.token}'},
      );
      final first = Completer<Map>();
      final sub = stalled.listen((data) {
        if (!first.isCompleted) {
          first.complete(jsonDecode(data as String) as Map);
        }
      });
      expect((await first.future)['type'], 'update');
      await db
          .transaction(() async {
            for (var i = 2; i <= 135; i++) {
              await event(i);
            }
          })
          .timeout(const Duration(seconds: 4));
      final it = StreamIterator(client.observe(initial: state));
      try {
        expect(await it.moveNext(), true);
        expect(it.current['cursor'], 1);
        expect(await it.moveNext().timeout(const Duration(seconds: 6)), true);
        expect(it.current['cursor'], 135);
        final rows = it.current['events'] as List;
        expect(rows, hasLength(128));
        expect(rows.first['cursor'], 8);
        expect(rows.last['answer'], 'answer 135');
        await event(136);
        expect(await it.moveNext().timeout(const Duration(seconds: 6)), true);
        final updated = (it.current['events'] as List);
        expect(updated.last['cursor'], 136);
        expect(updated.map((r) => r['cursor']).toSet(), hasLength(128));
        await client.pause();
        await host.revoke(pair.id);
        expect(await status('/v1/snapshot', auth: pair.token), 401);
      } finally {
        await client.pause();
        await it.cancel();
        await stalled.close();
        await sub.cancel();
      }
    },
  );
  test(
    'client reconnects after the host listener restarts, or resumes after backgrounding',
    () async {
      final baseline = await client.connect(uri.toString(), pair.token);
      final updates = StreamIterator(client.observe(initial: baseline));
      try {
        expect(await updates.moveNext(), true);
        expect(
          await updates.moveNext().timeout(const Duration(seconds: 5)),
          true,
        );
        final down = updates.moveNext().timeout(const Duration(seconds: 8));
        final port = host.port!;
        await host.close();
        expect(await down, true);
        expect(updates.current['disconnected'], true);
        await host.start(port: port);
        expect(
          await updates.moveNext().timeout(const Duration(seconds: 12)),
          true,
        );
        expect(updates.current['disconnected'], isNull);
        await client.pause();
      } finally {
        await updates.cancel();
      }
      final restored = RemoteGatewayClient(client.vault);
      try {
        expect(await restored.restore(), true);
        expect((await restored.snapshot())['subject'], 'Phone');
      } finally {
        await restored.close();
      }
    },
  );

  test(
    'a second paired session cannot observe another session or open its artifact',
    () async {
      final binding = await workspaces.binding('agent', 'session');
      final artifact = await workspaces.artifacts.save(
        agentId: 'agent',
        sessionId: 'session',
        workspaceId: binding!.workspaceId,
        hostId: 'local',
        runId: 'r',
        invocationId: 'i',
        name: 'note',
        mediaType: 'text/plain',
        bytes: Stream.value(utf8.encode('private')),
      );
      await workspaces.bind(
        agentId: 'other',
        sessionId: 's2',
        root: project.path,
      );
      final other = await host.pair('other', 's2', 'Another phone');
      final snapshot = await client.connect(uri.toString(), other.token);
      expect(snapshot['sessions'], ['s2']);
      expect(snapshot['artifacts'], isEmpty);
      expect(
        await status('/v1/artifacts/${artifact['id']}', auth: other.token),
        isNot(200),
      );
      expect(
        await status('/v1/artifacts/${artifact['id']}', auth: pair.token),
        200,
      );
      await expectLater(
        client.connect('http://192.0.2.1', other.token),
        throwsA(isA<GatewayProblem>()),
      );
    },
  );
}
