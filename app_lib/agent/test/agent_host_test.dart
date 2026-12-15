import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:app_agent/app_agent.dart';
import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isolate_orchestrator/isolate_orchestrator.dart';

import 'support/desktop_agent_fixtures.dart';

/// Local model that streams one chunk and never finishes.
class _HangingLocal implements LocalLlmGateway {
  final started = Completer<void>();
  final cancelled = Completer<void>();
  late StreamController<ChatGenerationChunk> controller;

  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    ModelConfig? config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) {
    controller = StreamController(
      onListen: () {
        controller.add(const ChatTextChunk('partial'));
        if (!started.isCompleted) started.complete();
      },
      onCancel: () {
        if (!cancelled.isCompleted) cancelled.complete();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> stop() async {}
}

void main() {
  late IsolateHub hub;
  late AgentServicesServer services;
  late ShellExecutionService shell;
  late FixtureLlmServer llm;
  late FixtureSecrets secrets;
  late AgentHost host;
  var runCounter = 0;

  AgentHost newHost({
    Duration idleTimeout = const Duration(minutes: 10),
    Duration ackTimeout = const Duration(seconds: 90),
    SendPort? logIngest,
    Stream<SendPort?>? logIngestChanges,
  }) => AgentHost(
    hub: hub,
    services: services,
    logIngest: logIngest,
    logIngestChanges: logIngestChanges,
    ackTimeout: ackTimeout,
    secrets: secrets,
    loadDefinition: (id) async => AgentDefinition(
      id: id,
      name: 'Agent $id',
      config: const ModelConfig(),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
    idleTimeout: idleTimeout,
    startTimeout: const Duration(seconds: 5),
  );

  setUp(() async {
    hub = IsolateHub();
    await hub.start();
    shell = ShellExecutionService();
    services = AgentServicesServer(
      secrets: FixtureSecrets(),
      data: FixtureToolData(),
      localLlm: FixtureNoLocal(),
      shell: shell,
    );
    llm = FixtureLlmServer();
    await llm.start();
    secrets = FixtureSecrets();
    host = newHost();
  });

  tearDown(() async {
    await host.dispose();
    await hub.stop(timeout: const Duration(seconds: 2));
    await services.close();
    await shell.dispose();
    await llm.close();
  });

  Stream<ChatAgentEvent> run({String agentId = 'a', String? runId}) {
    final id = runId ?? 'run-${++runCounter}';
    return host.runStream(
      agentId: agentId,
      runId: id,
      sessionId: 'session-1',
      generationId: id,
      modelConfig: ModelConfig(
        inferenceMode: ChatInferenceMode.remote,
        remoteBaseUrl: llm.baseUrl,
        remoteModel: 'fake-model',
        remoteAccountId: 7,
      ),
      historyMessages: [
        UserMessage(
          id: 'u1',
          content: 'list my zones',
          conversationId: 'session-1',
          timestamp: DateTime.utc(2026),
        ),
      ],
      userPrompt: 'list my zones',
      maxTurns: 5,
    );
  }

  test(
    'desktop project goal repairs, approves, rejoins, reviews and archives evidence',
    () async {
      final db = AppDatabase.forTesting();
      final temp = await Directory.systemTemp.createTemp('gsmlg-goal-demo');
      final root = await Directory('${temp.path}/project').create();
      final config = await File(
        '${root.path}/config.txt',
      ).writeAsString('broken\n');
      await File('${root.path}/verify.sh').writeAsString(
        'sleep 2\ngrep -qx ready config.txt || exit 1\nprintf "\\000pass" > evidence.bin\n',
      );
      final workspace = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      await workspace.bind(agentId: 'a', sessionId: 'desktop', root: root.path);
      await AgentRepository(db).save(
        AgentDefinition(
          id: 'a',
          name: 'Project assistant',
          instructions: 'Keep the fixture project report concise.',
          config: const ModelConfig(),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      final history = rt.AgentState(sessionId: 'desktop');
      for (var turn = 0; turn < 12; turn++) {
        history.history.messages.addAll([
          rt.UserMessage([rt.TextPart('Earlier fixture review $turn')]),
          rt.ModelMessage(
            model: 'fixture',
            textOutput: 'Archived baseline detail ' * 180,
          ),
        ]);
      }
      final storage = ChatStorageRepository(db);
      await storage.saveConversation(
        Conversation.create(id: 'desktop', agentId: 'a'),
      );
      await storage.saveAgentState('desktop', jsonEncode(history.toJson()));
      final journal = InvocationJournal(db);
      await host.dispose();
      await services.close();
      services = AgentServicesServer(
        secrets: secrets,
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        shell: shell,
        workspaces: workspace,
        journal: journal,
        sessionStore: ChatStorageRepository(db),
      );
      host = newHost();
      final runs = RunCoordinator(db, host);
      services.children = ChildRunService(runs);
      final goals = GoalCoordinator(
        db,
        runs,
        workspace,
        cleanupJobs: workspace.jobs.cleanupGoal,
      );
      addTearDown(() async {
        await runs.close();
        await goals.close();
        await workspace.jobs.close();
        await db.close();
        await temp.delete(recursive: true);
      });
      llm.mode = 'project';
      const task = 'desktop-demo';
      await goals.create(
        id: task,
        agentId: 'a',
        sessionId: 'desktop',
        outcome: 'Repair config.txt, verify, and delegate review.',
        modelConfig: ModelConfig(
          inferenceMode: ChatInferenceMode.remote,
          remoteBaseUrl: llm.baseUrl,
          remoteModel: 'fixture',
          remoteAccountId: 7,
          maxTokens: 256,
          contextWindowTokens: 8192,
        ),
        verification: [
          {'kind': 'fileContains', 'path': 'config.txt', 'text': 'ready'},
          {
            'kind': 'shellExit',
            'command': '/bin/sh',
            'args': ['verify.sh'],
          },
          {'kind': 'artifact', 'name': 'evidence.bin'},
        ],
        allowedTools: {
          'read_file',
          'edit_file',
          'exec_command',
          'spawn_agent',
          'wait_agent',
        },
      );
      await goals
          .forSession('desktop')
          .firstWhere((rows) => rows.single.activeRunId != null);
      final first = await runs.observe('$task:run:1').first;
      expect(first.runId, '$task:run:1'); // The observer detaches here.
      final approval = await journal
          .pending('desktop')
          .firstWhere((v) => v.any((p) => p.tool == 'exec_command'))
          .timeout(const Duration(seconds: 20));
      expect(approval.single.arguments, contains('verify.sh'));
      expect(
        (await config.readAsString()).trim(),
        'ready',
        reason: (await db.select(db.agentInvocationTable).get())
            .map((i) => [i.toolName, i.arguments, i.status, i.receiptJson])
            .toString(),
      );
      await goals.command(
        id: task,
        commandId: 'demo-steer',
        kind: 'steer',
        caller: 'user',
        message: 'Preserve binary evidence.',
      );
      await Future<void>.delayed(const Duration(seconds: 31));
      expect(
        await journal.resolve(
          approval.single.id,
          sessionId: 'desktop',
          allow: true,
        ),
        isTrue,
      );
      // Independently observe later supervisor approvals. The child receives
      // only read_file and never receives the granted shell invocation.
      final decisions = journal.pending('desktop').listen((list) async {
        for (final p in list.where(
          (p) => ['spawn_agent', 'wait_agent'].contains(p.tool),
        )) {
          await journal.resolve(p.id, sessionId: 'desktop', allow: true);
        }
      });
      addTearDown(decisions.cancel);
      final done = await goals
          .forSession('desktop')
          .firstWhere(
            (g) => ['completed', 'blocked', 'paused'].contains(g.single.status),
          )
          .timeout(const Duration(seconds: 45));
      expect(
        done.single.status,
        'completed',
        reason: '${done.single.waitJson} ${done.single.checksJson}',
      );
      expect(
        jsonDecode(done.single.checksJson).map((c) => c['passed']),
        everyElement(isTrue),
      );
      expect((await config.readAsString()).trim(), 'ready');
      expect((await db.select(db.agentShellJobTable).getSingle()).exitCode, 0);
      expect(
        (await db.select(db.agentArtifactTable).get()).any(
          (a) => a.name == 'evidence.bin',
        ),
        isTrue,
      );
      final child = await db.select(db.agentChildTable).getSingle();
      final childEvents = await runs.observe(child.currentRunId).toList();
      expect(
        (childEvents.last as AgentRunCompletedEvent).finalResponse?.textOutput,
        'Review passed',
      );
      expect(
        (await (db.select(
          db.agentCommandTable,
        )..where((c) => c.kind.equals('steer'))).getSingle()).status,
        'applied',
      );
      final state = jsonDecode((await storage.loadAgentState('desktop'))!);
      expect(
        state['metadata']['contextCheckpoint']['coveredMessages'],
        greaterThan(0),
      );
      final replay = await runs.eventsAfter('$task:run:1', 0);
      expect(
        llm.requests
            .expand((r) => r['messages'] as List)
            .where((m) => m['role'] == 'system')
            .any(
              (m) => m['content'].toString().contains(
                'Keep the fixture project report concise.',
              ),
            ),
        isTrue,
      );
      expect(replay.last.cursor, greaterThan(replay.first.cursor));
    },
    skip: Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'state CAS and a replaced owner reject late state and generation requests',
    () async {
      final db = AppDatabase.forTesting();
      await host.dispose();
      await services.close();
      final storage = ChatStorageRepository(db);
      await storage.saveConversation(
        Conversation.create(id: 's', agentId: 'a'),
      );
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: 'owner',
              sessionId: 's',
              agentId: 'a',
              requestHash: 'fixture',
              requestJson: '{}',
              status: 'active',
            ),
          );
      services = AgentServicesServer(
        secrets: secrets,
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        journal: InvocationJournal(db),
        sessionStore: storage,
      );
      final port = services.bindRun('owner', 'a', 's', ownerEpoch: 0);
      final first = AgentServicesClient(port),
          lateWriter = AgentServicesClient(port);
      addTearDown(() async {
        first.close();
        lateWriter.close();
        await db.close();
      });
      await first.loadAgentState('s');
      await lateWriter.loadAgentState('s');
      await first.saveAgentState('s', '{"revision":1}');
      await expectLater(
        lateWriter.saveAgentState('s', '{"revision":2}'),
        throwsA(
          predicate((e) => e.toString().contains('Session state changed')),
        ),
      );
      await db.customStatement(
        'UPDATE agent_run_table SET stop_requested=1 WHERE run_id=?',
        ['owner'],
      );
      final partial = AssistantMessage(
        id: 'owner:turn:0',
        content: 'unfinished',
        conversationId: 's',
        timestamp: DateTime.utc(2026),
      );
      final stopped = throwsA(
        predicate((e) => e.toString().contains('no longer owns')),
      );
      await expectLater(first.saveMessage(partial), stopped);
      await expectLater(
        first.beginInvocation('late', 'memory_search', '{}'),
        stopped,
      );
      await expectLater(
        first.generate([], config: const ModelConfig()).drain<void>(),
        stopped,
      );
      await expectLater(
        first.saveCancelledPartial(partial.copyWith(id: 'unrelated')),
        throwsA(
          predicate((e) => e.toString().contains('pending assistant turn')),
        ),
      );
      await first.saveCancelledPartial(partial);
      await expectLater(
        first.saveCancelledPartial(partial.copyWith(content: 'overwrite')),
        throwsA(
          predicate((e) => e.toString().contains('pending assistant turn')),
        ),
      );
      final saved =
          (await storage.loadMessages('s')).single as AssistantMessage;
      expect(saved.content, 'unfinished');
      expect(saved.completedSuccessfully, false);
      await db.customStatement(
        'UPDATE agent_run_table SET owner_epoch=1,stop_requested=0 WHERE run_id=?',
        ['owner'],
      );
      await expectLater(
        first.saveCancelledPartial(partial),
        throwsA(
          predicate((e) => e.toString().contains('Stale cancellation owner')),
        ),
      );
      await expectLater(
        first.generate([], config: const ModelConfig()).drain<void>(),
        throwsA(predicate((e) => e.toString().contains('Stale run epoch'))),
      );
      await expectLater(
        first.beginInvocation('late', 'memory_search', '{}'),
        throwsA(predicate((e) => e.toString().contains('Stale run epoch'))),
      );
      expect(await storage.loadAgentState('s'), '{"revision":1}');
      expect(await db.select(db.agentInvocationTable).get(), isEmpty);
    },
  );
  test(
    'parent spawns and joins an independent worker using the durable child identity',
    () async {
      final db = AppDatabase.forTesting();
      final journal = InvocationJournal(db);
      await host.dispose();
      await services.close();
      final storage = ChatStorageRepository(db);
      services = AgentServicesServer(
        secrets: secrets,
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        shell: shell,
        journal: journal,
        sessionStore: storage,
      );
      host = newHost();
      final runs = RunCoordinator(db, host);
      services.children = ChildRunService(runs);
      addTearDown(() async {
        await runs.close();
        await db.close();
      });
      llm.mode = 'family';
      await runs.submit(
        runId: 'parent',
        sessionId: 'root-session',
        agentId: 'a',
        modelConfig: ModelConfig(
          inferenceMode: ChatInferenceMode.remote,
          remoteBaseUrl: llm.baseUrl,
          remoteModel: 'fake-model',
          remoteAccountId: 7,
        ),
        historyMessages: const [],
        userPrompt: 'Delegate the review',
        maxTurns: 5,
        approvalPolicy: RunApprovalPolicy.fullAccess,
        allowedTools: {'spawn_agent', 'wait_agent'},
      );
      final events = await runs
          .observe('parent')
          .toList()
          .timeout(const Duration(seconds: 20));
      expect(
        events.last,
        isA<AgentRunCompletedEvent>(),
        reason: events.last.toString(),
      );
      final child = await db.select(db.agentChildTable).getSingle();
      final rootWorker = hub.getByName(AgentHost.workerName('a'));
      final childWorker = hub.getByName(
        AgentHost.workerName('instance:${child.id}'),
      );
      expect(childWorker, isNotNull);
      expect(childWorker!.id, isNot(rootWorker!.id));
      final run = await (db.select(
        db.agentRunTable,
      )..where((r) => r.runId.equals(child.currentRunId))).getSingle();
      expect(run.status, 'completed');
      expect(run.sessionId, isNot('root-session'));
      expect(jsonDecode(run.requestJson)['allowedTools'], isEmpty);
      expect(
        events.whereType<SubAgentUpdatedEvent>().last.summary,
        'Reviewed by child',
      );
      expect((await storage.loadConversations()).map((c) => c.id), [
        'root-session',
      ]);
    },
  );

  test(
    'scheduled heartbeat survives duplicate wakes and retries only notification after restart',
    () async {
      final db = AppDatabase.forTesting();
      final temp = await Directory.systemTemp.createTemp('gsmlg-schedule');
      final workspaces = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      final root = await Directory('${temp.path}/project').create();
      await File(
        '${root.path}/HEARTBEAT.md',
      ).writeAsString('Check fixture disk status');
      final runs = RunCoordinator(db, host);
      var now = DateTime.utc(2026, 12, 10, 8);
      var deliveryCount = 0;
      AgentScheduler newScheduler() => AgentScheduler(
        db,
        runs,
        workspaces,
        now: () => now,
        deliver: (delivery) async {
          deliveryCount++;
          if (deliveryCount == 1) throw StateError('Fixture endpoint offline');
          return 'fixture-ack';
        },
      );
      var scheduler = newScheduler();
      addTearDown(() async {
        await scheduler.close();
        await runs.close();
        await db.close();
        await temp.delete(recursive: true);
      });
      await AgentRepository(db).save(
        AgentDefinition(
          id: 'monitor',
          name: 'Monitor',
          instructions: 'Use the maintenance checklist for this monitor.',
          createdAt: now,
          updatedAt: now,
          config: ModelConfig(
            inferenceMode: ChatInferenceMode.remote,
            remoteBaseUrl: llm.baseUrl,
            remoteModel: 'fake-model',
            remoteAccountId: 7,
          ),
        ),
      );
      await workspaces.bind(
        agentId: 'monitor',
        sessionId: 'original',
        root: root.path,
      );
      await scheduler.configure(
        id: 'watch',
        agentId: 'monitor',
        prompt: 'Inspect checklist',
        zone: 'UTC',
        first: now,
        interval: const Duration(minutes: 5),
        boundSession: 'original',
        heartbeat: true,
        deliveryChannel: 'fixture',
      );
      llm.mode = 'heartbeat';
      await Future.wait([scheduler.tick(), scheduler.tick()]);
      final first = await db.select(db.agentOccurrenceTable).getSingle();
      await runs.observe(first.runId).last;
      await scheduler.tick();
      expect(
        (await db.select(db.agentOccurrenceTable).getSingle()).status,
        'completed',
      );
      expect(await db.select(db.agentDeliveryTable).get(), isEmpty);
      expect(
        llm.requests.single.toString(),
        contains('Check fixture disk status'),
      );
      now = now.add(const Duration(hours: 8));
      llm.mode = 'attention';
      await scheduler.tick();
      final second = (await db.select(db.agentOccurrenceTable).get())
          .singleWhere((o) => o.id != first.id);
      await runs.observe(second.runId).last;
      await scheduler.tick();
      expect((await db.select(db.agentDeliveryTable).getSingle()).attempts, 1);
      await scheduler.close();
      now = now.add(const Duration(seconds: 15));
      scheduler = newScheduler();
      await scheduler.tick();
      final receipt = await db.select(db.agentDeliveryTable).getSingle();
      expect(receipt.remoteId, 'fixture-ack');
      expect(receipt.attempts, 2);
      expect(llm.requests, hasLength(2));
      for (final request in llm.requests) {
        expect(
          (request['messages'] as List)
              .where((m) => m['role'] == 'system')
              .map((m) => m['content'])
              .join(' '),
          contains('Use the maintenance checklist for this monitor.'),
        );
      }
      expect(
        (await db.select(db.agentRunTable).get())
            .map((r) => r.sessionId)
            .toSet(),
        hasLength(2),
      );
    },
  );

  test(
    'calendar uses real instants through DST gaps and repeated local time',
    () {
      const ny = 'America/New_York';
      expect(
        AgentScheduleClock.nextCron(
          '30 2 * * *',
          ny,
          DateTime.utc(2026, 3, 8, 6),
        ),
        DateTime.utc(2026, 3, 9, 6, 30),
      );
      final first = AgentScheduleClock.nextCron(
        '30 1 * * *',
        ny,
        DateTime.utc(2026, 11, 1, 4),
      );
      final second = AgentScheduleClock.nextCron('30 1 * * *', ny, first);
      expect(first, DateTime.utc(2026, 11, 1, 5, 30));
      expect(second, DateTime.utc(2026, 11, 1, 6, 30));
    },
  );

  test(
    'headless queued runs survive detached observers and replay once',
    () async {
      final db = AppDatabase.forTesting();
      final coordinator = RunCoordinator(db, host);
      addTearDown(() async {
        await coordinator.close();
        await db.close();
      });
      Future<void> submit(String runId, String prompt) => coordinator.submit(
        agentId: 'a',
        sessionId: 'session-1',
        runId: runId,
        modelConfig: ModelConfig(
          inferenceMode: ChatInferenceMode.remote,
          remoteBaseUrl: llm.baseUrl,
          remoteModel: 'fake-model',
          remoteAccountId: 7,
        ),
        historyMessages: const [],
        userPrompt: prompt,
        maxTurns: 5,
      );
      await submit('first', 'list my zones');
      await submit('first', 'list my zones');
      await expectLater(submit('first', 'different input'), throwsStateError);
      await submit('second', 'list my zones again');
      await coordinator.observe('first').first;
      // No live UI subscriber acknowledges either the model or the tool.
      final second = await coordinator
          .observe('second')
          .toList()
          .timeout(const Duration(seconds: 20));
      final first = await coordinator.observe('first').toList();
      expect(first.last, isA<AgentRunCompletedEvent>());
      expect(second.last, isA<AgentRunCompletedEvent>());
      expect(first.whereType<ToolCallCompletedEvent>(), hasLength(1));
      final journal1 = await coordinator.eventsAfter('first', 0);
      final journal2 = await coordinator.eventsAfter('second', 0);
      expect(journal1.last.cursor, lessThan(journal2.first.cursor));
      expect(
        await coordinator
            .observe('first', after: journal1.last.cursor)
            .toList(),
        isEmpty,
      );
      expect(llm.requests, hasLength(4));
    },
  );

  test(
    'streams events in order and waits for each ack before continuing',
    () async {
      final types = <Type>[];
      final done = Completer<void>();
      var toolStartedBeforeTurnAck = false;
      var requestsBeforeToolAck = -1;
      var turnAcked = false;

      run().listen((event) {
        types.add(event.runtimeType);
        switch (event) {
          case ModelTurnCompletedEvent(:final turnIndex):
            if (turnIndex == 0) {
              // Hold the ack; the worker must not reach the tool meanwhile.
              Timer(const Duration(milliseconds: 400), () {
                turnAcked = true;
                event.acknowledge();
              });
            } else {
              event.acknowledge();
            }
          case ToolCallStartedEvent():
            if (!turnAcked) toolStartedBeforeTurnAck = true;
          case ToolCallCompletedEvent():
            Timer(const Duration(milliseconds: 400), () {
              requestsBeforeToolAck = llm.requests.length;
              event.acknowledge();
            });
          default:
        }
      }, onDone: done.complete);

      await done.future.timeout(const Duration(seconds: 20));

      expect(toolStartedBeforeTurnAck, isFalse);
      expect(
        requestsBeforeToolAck,
        1,
        reason: 'the second model turn waits for the tool receipt ack',
      );
      expect(llm.requests, hasLength(2));
      expect(types.first, AgentRunStartedEvent);
      expect(types.last, AgentRunCompletedEvent);
      final order = [
        ModelTurnStartedEvent,
        ModelTurnCompletedEvent,
        ToolCallStartedEvent,
        ToolCallCompletedEvent,
        ModelTurnStartedEvent,
        ModelTurnCompletedEvent,
        AgentRunCompletedEvent,
      ];
      var i = 0;
      for (final t in types) {
        if (i < order.length && t == order[i]) i++;
      }
      expect(i, order.length, reason: 'got $types');
      // The API key is resolved on the main isolate and used by the worker.
      expect(secrets.reads, [RemoteLlmRepository.accountSecretKey(7)]);
      expect(llm.authHeaders.first, 'Bearer sk-main');
      expect(hub.getByName('agent:a'), isNotNull);
    },
  );

  for (final rejected in [ModelTurnCompletedEvent, ToolCallCompletedEvent]) {
    test('a rejected $rejected ack fails the run', () async {
      final events = <ChatAgentEvent>[];
      await for (final event in run().timeout(const Duration(seconds: 20))) {
        events.add(event);
        switch (event) {
          case ModelTurnCompletedEvent():
            rejected == ModelTurnCompletedEvent
                ? event.reject(StateError('disk full'))
                : event.acknowledge();
          case ToolCallCompletedEvent():
            rejected == ToolCallCompletedEvent
                ? event.reject(StateError('disk full'))
                : event.acknowledge();
          default:
        }
      }
      final last = events.last;
      expect(last, isA<AgentRunFailedEvent>());
      expect(
        (last as AgentRunFailedEvent).error.toString(),
        contains('disk full'),
      );
      expect(llm.requests, hasLength(1));
      if (rejected == ModelTurnCompletedEvent) {
        expect(events.whereType<ToolCallStartedEvent>(), isEmpty);
      }
    });
  }

  test(
    'killing the worker mid-run fails the run and the next run respawns',
    () async {
      llm.mode = 'hang';
      final events = <ChatAgentEvent>[];
      final firstChunk = Completer<void>();
      final done = Completer<void>();
      run().listen((event) {
        events.add(event);
        if (event is ModelChunkReceivedEvent && !firstChunk.isCompleted) {
          firstChunk.complete();
        }
      }, onDone: done.complete);

      await firstChunk.future.timeout(const Duration(seconds: 10));
      final worker = hub.getByName('agent:a')!;
      final sw = Stopwatch()..start();
      await worker.kill(graceful: false);
      await done.future.timeout(const Duration(seconds: 5));
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      final failed = events.last as AgentRunFailedEvent;
      expect(failed.error, isA<RemoteAgentError>());
      expect((failed.error as RemoteAgentError).type, 'AgentIsolateLost');

      llm.mode = 'tool';
      final next = await run()
          .map((e) {
            if (e is ModelTurnCompletedEvent) e.acknowledge();
            if (e is ToolCallCompletedEvent) e.acknowledge();
            return e;
          })
          .last
          .timeout(const Duration(seconds: 20));
      expect(next, isA<AgentRunCompletedEvent>());
      expect(hub.getByName('agent:a')!.id, isNot(worker.id));
    },
  );

  test(
    'a local run lost with its worker cancels the bridged generation',
    () async {
      await host.dispose();
      await services.close();
      final local = _HangingLocal();
      services = AgentServicesServer(
        secrets: FixtureSecrets(),
        data: FixtureToolData(),
        localLlm: local,
      );
      host = newHost();
      final events = <ChatAgentEvent>[];
      final done = Completer<void>();
      host
          .runStream(
            agentId: 'a',
            runId: 'local-1',
            sessionId: 'session-1',
            modelConfig: const ModelConfig(),
            historyMessages: [
              UserMessage(
                id: 'u1',
                content: 'hi',
                conversationId: 'session-1',
                timestamp: DateTime.utc(2026),
              ),
            ],
            userPrompt: 'hi',
          )
          .listen(events.add, onDone: done.complete);

      await local.started.future.timeout(const Duration(seconds: 10));
      await hub.getByName('agent:a')!.kill(graceful: false);
      await done.future.timeout(const Duration(seconds: 5));
      expect(
        ((events.last as AgentRunFailedEvent).error as RemoteAgentError).type,
        agentIsolateLostErrorType,
      );
      await local.cancelled.future.timeout(const Duration(seconds: 2));
    },
  );

  test(
    'losing a remote-primary worker releases its running local fallback',
    () async {
      await host.dispose();
      await services.close();
      final local = _HangingLocal();
      services = AgentServicesServer(
        secrets: secrets,
        data: FixtureToolData(),
        localLlm: local,
      );
      host = newHost();
      final unavailable = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => unavailable.close(force: true));
      unavailable.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
      });
      final terminal = host
          .runStream(
            agentId: 'fallback',
            runId: 'fallback-run',
            sessionId: 's',
            userPrompt: 'hi',
            historyMessages: const [],
            allowedTools: {},
            modelConfig: ModelConfig(
              inferenceMode: ChatInferenceMode.remote,
              remoteBaseUrl: 'http://127.0.0.1:${unavailable.port}/v1',
              remoteModel: 'fixture',
              remoteAccountId: 7,
              allowFallbackToLocal: true,
              fallbackTargets: const [ModelConfig()],
            ),
          )
          .last;
      await local.started.future.timeout(const Duration(seconds: 10));
      await hub.getByName('agent:fallback')!.kill(graceful: false);
      expect(await terminal, isA<AgentRunFailedEvent>());
      await local.cancelled.future.timeout(const Duration(seconds: 2));
    },
  );

  for (final finishBeforeNotification in [false, true]) {
    test(
      finishBeforeNotification
          ? 'a model finishing between the durable stop and worker notification preserves the reply'
          : 'coordinator stop preserves the streamed response in storage and terminal replay',
      () async {
        await host.dispose();
        await services.close();
        final db = AppDatabase.forTesting();
        final store = ChatStorageRepository(db);
        final local = _HangingLocal();
        services = AgentServicesServer(
          secrets: secrets,
          data: FixtureToolData(),
          localLlm: local,
          journal: InvocationJournal(db),
          sessionStore: store,
        );
        host = newHost();
        final runs = RunCoordinator(db, host);
        addTearDown(() async {
          await runs.close();
          await db.close();
        });
        llm.mode = 'hang';
        final firstChunk = Completer<void>();
        final result = runs
            .runStream(
              agentId: 'a',
              runId: 'stop-me',
              sessionId: 's',
              historyMessages: const [],
              userPrompt: 'keep the unfinished reply',
              allowedTools: {},
              modelConfig: finishBeforeNotification
                  ? const ModelConfig()
                  : ModelConfig(
                      inferenceMode: ChatInferenceMode.remote,
                      remoteModel: 'fixture',
                      remoteAccountId: 7,
                      remoteBaseUrl: llm.baseUrl,
                    ),
            )
            .map((event) {
              if (event is ModelChunkReceivedEvent &&
                  event.textChunk == 'partial' &&
                  !firstChunk.isCompleted) {
                firstChunk.complete();
              }
              return event;
            })
            .last;
        await firstChunk.future.timeout(const Duration(seconds: 10));
        if (finishBeforeNotification) {
          await db.customStatement(
            'UPDATE agent_run_table SET stop_requested=1 WHERE run_id=?',
            ['stop-me'],
          );
          await local.controller.close();
        } else {
          await runs.stop('stop-me');
        }
        final ended = await result.timeout(const Duration(seconds: 5));
        expect(ended, isA<AgentRunCancelledEvent>(), reason: ended.toString());
        expect(
          (ended as AgentRunCancelledEvent).partialMessage?.content,
          'partial',
        );
        final stored = (await store.loadMessages(
          's',
        )).whereType<AssistantMessage>().single;
        expect(stored.content, 'partial');
        expect(stored.completedSuccessfully, false);
        final replay =
            await runs.observe('stop-me').last as AgentRunCancelledEvent;
        expect(replay.partialMessage?.id, stored.id);
      },
    );
  }
  test('idle timeout stops the worker; the next run respawns it', () async {
    await host.dispose();
    host = newHost(idleTimeout: const Duration(milliseconds: 300));

    Future<ChatAgentEvent> complete() => run()
        .map((e) {
          if (e is ModelTurnCompletedEvent) e.acknowledge();
          if (e is ToolCallCompletedEvent) e.acknowledge();
          return e;
        })
        .last
        .timeout(const Duration(seconds: 20));

    expect(await complete(), isA<AgentRunCompletedEvent>());
    expect(hub.getByName('agent:a'), isNotNull);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (hub.getByName('agent:a') != null &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(hub.getByName('agent:a'), isNull);
    expect(hub.lookupNode('/agents/agent:a'), isNull);

    expect(await complete(), isA<AgentRunCompletedEvent>());
  });

  test('stop(runId) ends the run as cancelled', () async {
    llm.mode = 'hang';
    final events = <ChatAgentEvent>[];
    final firstChunk = Completer<void>();
    final done = Completer<void>();
    run(runId: 'stop-me').listen((event) {
      events.add(event);
      if (event is ModelChunkReceivedEvent && !firstChunk.isCompleted) {
        firstChunk.complete();
      }
    }, onDone: done.complete);

    await firstChunk.future.timeout(const Duration(seconds: 10));
    await host.stop('stop-me');
    await done.future.timeout(const Duration(seconds: 5));
    expect(events.last, isA<AgentRunCancelledEvent>());
    await llm.aborted.future.timeout(const Duration(seconds: 5));
    // The worker stays up for later runs.
    expect(hub.getByName('agent:a'), isNotNull);
  });

  test(
    'an ack that never arrives fails the run (AcknowledgementTimeout)',
    () async {
      await host.dispose();
      host = newHost(ackTimeout: const Duration(milliseconds: 300));
      final events = await run().toList().timeout(const Duration(seconds: 20));
      final failed = events.last as AgentRunFailedEvent;
      expect((failed.error as RemoteAgentError).type, 'AcknowledgementTimeout');
      expect(llm.requests, hasLength(1));
      expect(events.whereType<ToolCallStartedEvent>(), isEmpty);
    },
  );

  test('a supervisor-restarted worker gets the current log port', () async {
    final first = ReceivePort();
    final second = ReceivePort();
    addTearDown(first.close);
    addTearDown(second.close);
    final firstMessages = <Map>[];
    final secondMessages = <Map>[];
    first.listen((m) => firstMessages.add(m as Map));
    second.listen((m) => secondMessages.add(m as Map));
    final changes = StreamController<SendPort?>();
    addTearDown(changes.close);
    await host.dispose();
    host = newHost(logIngest: first.sendPort, logIngestChanges: changes.stream);

    Future<ChatAgentEvent> complete() => run()
        .map((e) {
          if (e is ModelTurnCompletedEvent) e.acknowledge();
          if (e is ToolCallCompletedEvent) e.acknowledge();
          return e;
        })
        .last
        .timeout(const Duration(seconds: 20));

    Future<void> until(String what, bool Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!condition() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue, reason: what);
    }

    expect(await complete(), isA<AgentRunCompletedEvent>());
    final worker = hub.getByName('agent:a')!;
    changes.add(second.sendPort);
    await until(
      'live worker switched ports',
      () => secondMessages.any(
        (m) => '${m['message']}'.contains('Log ingest port changed'),
      ),
    );

    // A supervisor restart reuses the original spawn config (first port).
    await hub.restartNode('/agents/agent:a');
    await until('worker restarted', () {
      final next = hub.getByName('agent:a');
      return next != null &&
          next.id != worker.id &&
          next.state == IsolateState.running;
    });
    final apiBefore = secondMessages.where((m) => m['k'] == 'api').length;
    final firstBefore = firstMessages.length;
    expect(await complete(), isA<AgentRunCompletedEvent>());
    await until(
      'restarted worker logs to the current port',
      () => secondMessages.where((m) => m['k'] == 'api').length > apiBefore,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(firstMessages.length, firstBefore);
  });

  test('live and new workers follow log ingest port changes', () async {
    final first = ReceivePort();
    final second = ReceivePort();
    addTearDown(first.close);
    addTearDown(second.close);
    final firstMessages = <Map>[];
    final secondMessages = <Map>[];
    first.listen((m) => firstMessages.add(m as Map));
    second.listen((m) => secondMessages.add(m as Map));
    final changes = StreamController<SendPort?>();
    addTearDown(changes.close);
    await host.dispose();
    host = newHost(logIngest: first.sendPort, logIngestChanges: changes.stream);

    Future<ChatAgentEvent> complete({String agentId = 'a'}) =>
        run(agentId: agentId)
            .map((e) {
              if (e is ModelTurnCompletedEvent) e.acknowledge();
              if (e is ToolCallCompletedEvent) e.acknowledge();
              return e;
            })
            .last
            .timeout(const Duration(seconds: 20));

    Future<void> until(bool Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!condition() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    expect(await complete(), isA<AgentRunCompletedEvent>());
    await until(() => firstMessages.any((m) => m['k'] == 'api'));
    final metrics = firstMessages.where(
      (m) => m['k'] == 'agent' && m['r']['event_type'] == 'agent_run_metrics',
    );
    await until(() => metrics.isNotEmpty);
    final stages = metrics.single['r']['payload']['stages'] as Map;
    expect(stages['provider']['count'], 2);
    expect(stages['model_ack']['count'], 2);
    expect(stages['tool_ack']['count'], 1);

    changes.add(second.sendPort);
    // Logger.root (IsolateLogBridge) follows the new port.
    await until(
      () => secondMessages.any(
        (m) => '${m['message']}'.contains('Log ingest port changed'),
      ),
    );
    final before = firstMessages.length;

    expect(await complete(), isA<AgentRunCompletedEvent>());
    await until(() => secondMessages.any((m) => m['k'] == 'api'));
    // A worker spawned after the change uses the current port.
    final apiBefore = secondMessages.where((m) => m['k'] == 'api').length;
    expect(await complete(agentId: 'b'), isA<AgentRunCompletedEvent>());
    await until(
      () => secondMessages.where((m) => m['k'] == 'api').length > apiBefore,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(firstMessages.length, before);
  });

  test(
    'agent isolate executes shell tools through the main-isolate services bridge',
    () async {
      llm.mode = 'shell';
      final events = <ChatAgentEvent>[];
      await for (final event in run().timeout(const Duration(seconds: 20))) {
        events.add(event);
        if (event is ModelTurnCompletedEvent) event.acknowledge();
        if (event is ToolCallCompletedEvent) event.acknowledge();
      }

      expect(events.last, isA<AgentRunCompletedEvent>());
      final toolDone = events.whereType<ToolCallCompletedEvent>().single;
      expect(toolDone.toolName, 'exec_command');
      expect(toolDone.receipt.isError, isFalse);
      expect(
        toolDone.receipt.result.toString(),
        contains('AGENT_ISOLATE_SHELL_OK'),
      );
      // Verify tool definitions sent to the LLM include the shell tools.
      final firstRequest = llm.requests.first;
      final tools = (firstRequest['tools'] as List)
          .cast<Map<String, dynamic>>()
          .map((t) => (t['function'] as Map)['name'])
          .toList();
      expect(
        tools,
        containsAll([
          'list_shell_hosts',
          'exec_command',
          'write_stdin',
          'read_process_output',
          'terminate_session',
        ]),
      );
    },
  );
}
