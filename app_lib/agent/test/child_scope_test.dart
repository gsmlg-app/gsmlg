import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'support/desktop_agent_fixtures.dart';

class _Runner implements AgentRunner {
  StreamController<ChatAgentEvent>? hold;
  final stopped = <String>[];
  final started = <String>[];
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
    started.add(runId);
    if (hold case final controlled?) {
      yield* controlled.stream;
      return;
    }
    yield AgentRunCompletedEvent(
      runId: runId,
      sessionId: sessionId,
      finalResponse: null,
    );
  }

  @override
  Future<void> stop(String runId) async {
    stopped.add(runId);
  }
}

void main() {
  test(
    'bound skill delegation persists the effective tool intersection',
    () async {
      final db = AppDatabase.forTesting();
      final temp = await Directory.systemTemp.createTemp('skill-child');
      final spaces = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      final runs = RunCoordinator(db, _Runner());
      final bridge = AgentServicesServer(
        secrets: FixtureSecrets(),
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        workspaces: spaces,
        journal: InvocationJournal(db),
      )..children = ChildRunService(runs);
      addTearDown(() async {
        await bridge.close();
        await runs.close();
        await db.close();
        await temp.delete(recursive: true);
      });
      final project = await Directory('${temp.path}/project').create();
      final skill = await Directory(
        '${project.path}/.agents/skills/delegate',
      ).create(recursive: true);
      await File('${skill.path}/SKILL.md').writeAsString(
        '---\nname: delegate\ndescription: Delegate inspection\nallowed-tools: [spawn_agent, read_file]\n---\nRead the selected file.',
      );
      await spaces.bind(agentId: 'a', sessionId: 's', root: project.path);
      final grant = {'read_file', 'read_skill', 'spawn_agent', 'write_file'};
      await runs.submit(
        runId: 'parent',
        sessionId: 's',
        agentId: 'a',
        modelConfig: const ModelConfig(),
        historyMessages: const [],
        userPrompt: r'$delegate',
        allowedTools: grant,
        approvalPolicy: RunApprovalPolicy.fullAccess,
        deferDispatch: true,
      );
      await (db.update(db.agentRunTable)
            ..where((r) => r.runId.equals('parent')))
          .write(const AgentRunTableCompanion(status: Value('active')));
      final client = AgentServicesClient(
        bridge.bindRun(
          'parent',
          'a',
          's',
          ownerEpoch: 0,
          allowedTools: grant,
          userPrompt: r'$delegate',
        ),
      );
      addTearDown(client.close);
      final effective = (await client.workspaceContext())['skillTools'] as List;
      expect(effective, contains('spawn_agent'));
      expect(effective, isNot(contains('write_file')));
      for (final explicit in [false, true]) {
        final args = {
          'name': 'child',
          'goal': 'inspect',
          if (explicit) 'tools': ['write_file', 'read_file'],
        };
        final key = '1:spawn-$explicit';
        expect(
          (await client.beginInvocation(
            key,
            'spawn_agent',
            jsonEncode(args),
          ))['allowed'],
          true,
        );
        final child = await client.childOperation('spawn_agent', key, args);
        await runs.observe(child['childRunId']).last;
        final row = await (db.select(
          db.agentRunTable,
        )..where((r) => r.runId.equals(child['childRunId']))).getSingle();
        expect(
          jsonDecode(row.requestJson)['allowedTools'],
          unorderedEquals(explicit ? ['read_file'] : effective),
        );
      }
    },
  );
  test(
    'alternate role instructions use the parent private stores and goal tree budget',
    () async {
      final db = AppDatabase.forTesting();
      final temp = await Directory.systemTemp.createTemp('agent-child-scope');
      final spaces = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      final runs = RunCoordinator(db, _Runner());
      final memory = ScopedMemoryProvider();
      final bridge = AgentServicesServer(
        secrets: FixtureSecrets(),
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        workspaces: spaces,
        memory: memory,
      );
      addTearDown(() async {
        await bridge.close();
        await runs.close();
        await db.close();
        await temp.delete(recursive: true);
      });
      for (final owner in ['parent', 'reviewer']) {
        await AgentRepository(db).save(
          AgentDefinition(
            id: owner,
            name: owner,
            config: const ModelConfig(),
            instructions: 'instructions for $owner',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        final home = await spaces.agentHome(owner);
        await File(
          '${home.path}/AGENTS.md',
        ).writeAsString('private home for $owner');
        final pkg = await Directory('${temp.path}/$owner-plugin').create();
        await File(
          '${pkg.path}/plugin.json',
        ).writeAsString(jsonEncode({'name': '$owner-plugin', 'version': '1'}));
        final skill = await Directory(
          '${pkg.path}/skills/$owner-skill',
        ).create(recursive: true);
        await File('${skill.path}/SKILL.md').writeAsString(
          '---\nname: $owner-skill\ndescription: check\n---\nCheck the task',
        );
        await spaces.plugins.install(owner, pkg.path);
        final result = await memory.executeMemoryTool(
          toolName: 'memory_store',
          arguments: {'scope': 'agent:$owner', 'content': 'canary $owner'},
          sessionId: 's',
          agentId: owner,
        );
        expect(result['status'], 'stored');
      }
      await db
          .into(db.agentGoalTable)
          .insert(
            AgentGoalTableCompanion.insert(
              id: 'g',
              agentId: 'parent',
              sessionId: 's',
              contractJson: '{}',
              planJson: '[]',
              budgetJson: '{"maxAgents":2,"maxDepth":1}',
              checksJson: '[]',
              status: 'active',
              modelConfigJson: '{}',
            ),
          );
      await runs.submit(
        runId: 'root',
        sessionId: 's',
        agentId: 'parent',
        goalId: 'g',
        modelConfig: const ModelConfig(),
        historyMessages: const [],
        userPrompt: 'execute',
        allowedChildAgents: {'reviewer'},
        deferDispatch: true,
      );
      final table = db.agentRunTable;
      Future<void> active(String id) =>
          (db.update(table)..where((r) => r.runId.equals(id))).write(
            const AgentRunTableCompanion(status: Value('active')),
          );
      await active('root');
      final children = ChildRunService(runs);
      Future<Map<String, dynamic>> spawn(String parent, String call) =>
          children.execute(parent, call, 'spawn_agent', {
            'name': 'review',
            'goal': 'inspect',
            'agent_id': 'reviewer',
          });
      final first = await spawn('root', 'one');
      await runs.observe(first['childRunId']).drain<void>();
      final worker = await (db.select(
        table,
      )..where((r) => r.runId.equals(first['childRunId']))).getSingle();
      expect(worker.agentId, 'parent');
      expect(worker.requestJson, contains('instructions for reviewer'));
      final scope = AgentServicesClient(
        bridge.bindRun(worker.runId, worker.agentId, worker.sessionId),
      );
      addTearDown(scope.close);
      final context = jsonEncode(await scope.workspaceContext());
      expect(context, contains('private home for parent'));
      expect(context, isNot(contains('private home for reviewer')));
      expect(context, contains('parent-skill'));
      expect(context, isNot(contains('reviewer-skill')));
      final recall = await scope.executeMemoryTool(
        toolName: 'memory_search',
        arguments: {'query': 'canary'},
        sessionId: worker.sessionId,
      );
      expect(jsonEncode(recall), contains('canary parent'));
      expect(jsonEncode(recall), isNot(contains('canary reviewer')));
      await expectLater(
        scope.executeMemoryTool(
          toolName: 'memory_store',
          arguments: {'scope': 'agent', 'content': 'new'},
          sessionId: worker.sessionId,
          agentId: 'reviewer',
        ),
        throwsA(isA<RemoteAgentError>()),
      );
      final second = await spawn('root', 'two');
      await runs.observe(second['childRunId']).drain<void>();
      await active(second['childRunId']);
      await expectLater(spawn('root', 'three'), throwsStateError);
      await expectLater(
        children.execute('root', 'follow', 'follow_up_agent', {
          'taskId': first['taskId'],
          'message': 'again',
        }),
        throwsStateError,
      );
      await (db.update(
        db.agentGoalTable,
      )..where((g) => g.id.equals('g'))).write(
        const AgentGoalTableCompanion(
          budgetJson: Value('{"maxAgents":4,"maxDepth":1}'),
        ),
      );
      await expectLater(
        children.execute(second['childRunId'], 'nested', 'spawn_agent', {
          'name': 'nested',
          'goal': 'inspect',
        }),
        throwsStateError,
      );
      expect(await db.select(db.agentChildTable).get(), hasLength(2));
    },
  );
  test(
    'an obsolete worker cannot stop a newer epoch or claim a sibling in its session',
    () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final attached = Completer<void>();
      final control = StreamController<ChatAgentEvent>(
        onListen: attached.complete,
      );
      final runner = _Runner()..hold = control;
      final coordinator = RunCoordinator(db, runner);
      Future<void> submit(String id) => coordinator.submit(
        agentId: 'agent',
        runId: id,
        sessionId: 's',
        modelConfig: const ModelConfig(),
        historyMessages: const [],
        userPrompt: id,
      );
      await submit('one');
      await attached.future;
      await submit('two');
      await (db.update(db.agentRunTable)..where((r) => r.runId.equals('one')))
          .write(const AgentRunTableCompanion(ownerEpoch: Value(2)));
      control.add(
        const AgentRunCompletedEvent(
          runId: 'one',
          sessionId: 's',
          finalResponse: null,
        ),
      );
      await control.close();
      await coordinator.close();
      expect(runner.stopped, isEmpty);
      expect(runner.started, ['one']);
      final rows = await db.select(db.agentRunTable).get();
      expect(rows.map((r) => r.status), ['active', 'queued']);
    },
  );
  test(
    'a child profile obeys its parent data-location grants and follow-up retries preserve the latest child',
    () async {
      final db = AppDatabase.forTesting();
      final runner = _Runner();
      final runs = RunCoordinator(db, runner);
      addTearDown(() async {
        await runs.close();
        await db.close();
      });
      final service = ChildRunService(runs);
      await runs.submit(
        agentId: 'a',
        sessionId: 'parent',
        runId: 'parent',
        modelConfig: const ModelConfig(
          fallbackTargets: [
            ModelConfig(inferenceMode: ChatInferenceMode.remote),
          ],
        ),
        userPrompt: 'work',
        historyMessages: const [],
        deferDispatch: true,
      );
      await (db.update(db.agentRunTable)
            ..where((r) => r.runId.equals('parent')))
          .write(const AgentRunTableCompanion(status: Value('active')));
      await expectLater(
        service.execute('parent', 'denied', 'spawn_agent', {
          'name': 'review',
          'goal': 'review',
          'model_profile': 1,
        }),
        throwsStateError,
      );
      expect(await db.select(db.agentChildTable).get(), isEmpty);
      final spawn = await service.execute('parent', 'spawn', 'spawn_agent', {
        'name': 'review',
        'goal': 'review',
        'tools': [],
      });
      final id = spawn['taskId'] as String;
      await runs.observe(spawn['childRunId']).drain<void>();
      Future<Map<String, dynamic>> follow(String token, String prompt) =>
          service.execute('parent', token, 'follow_up_agent', {
            'taskId': id,
            'message': prompt,
          });
      final first = await follow('first', 'First check');
      await runs.observe(first['childRunId']).drain<void>();
      final last = await follow('second', 'Second check');
      await runs.observe(last['childRunId']).drain<void>();
      final repeated = await follow('first', 'First check');
      expect(repeated['childRunId'], first['childRunId']);
      expect(
        (await db.select(db.agentChildTable).getSingle()).currentRunId,
        last['childRunId'],
      );
      expect(runner.started, hasLength(3));
      await expectLater(follow('first', 'Different check'), throwsStateError);
      await (db.update(db.agentRunTable)
            ..where((r) => r.runId.equals('parent')))
          .write(const AgentRunTableCompanion(stopRequested: Value(true)));
      await expectLater(follow('third', 'Too late'), throwsStateError);
    },
  );
}
