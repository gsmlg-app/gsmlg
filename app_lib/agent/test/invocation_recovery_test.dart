import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Cut { prepared, effect, receipt }

class _Boundary {
  _Boundary(this.point);
  final _Cut point;
  final reached = Completer<void>();
  final release = Completer<void>();
  Future<void> at(_Cut cut) async {
    if (cut == point && !reached.isCompleted) {
      reached.complete();
      await release.future;
    }
  }
}

class _Control implements InvocationControl {
  _Control(this.db, this.fault);
  final AppDatabase db;
  final _Boundary? fault;
  late final journal = InvocationJournal(db);
  @override
  Future<void> prepareInvocation(String id, String tool, String args) async {
    await journal.prepare('r', id, tool, args);
    await fault?.at(_Cut.prepared);
  }

  @override
  Future<Map<String, dynamic>> beginInvocation(
    String id,
    String tool,
    String args,
  ) => journal.begin('r', id, tool, args);
  @override
  Future<void> finishInvocation(
    String id,
    ToolInvocationReceipt receipt,
  ) async {
    await journal.finish('r', id, receipt);
    await fault?.at(_Cut.receipt);
  }
}

class _Effects extends ToolExecutor {
  _Effects(this.fault);
  final _Boundary? fault;
  int count = 0;
  @override
  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> args,
  ) async {
    count++;
    await fault?.at(_Cut.effect);
    return {'evidence': 'original bytes'};
  }
}

class _Model implements LocalLlmGateway {
  _Model({this.delegate = false, this.alsoDenied = false, this.generation});
  final bool delegate;
  final bool alsoDenied;
  final _Boundary? generation;
  final requests = <List<Message>>[];
  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) async* {
    requests.add(messages);
    if (generation != null) {
      await generation!.at(_Cut.effect);
      yield const ChatTextChunk('finished');
      return;
    }
    if (delegate && messages.first.conversationId != 's') {
      yield const ChatTextChunk('child verified');
      return;
    }
    if (messages.whereType<ToolResponseMessage>().isEmpty) {
      if (alsoDenied) {
        yield const ChatFunctionCallChunk(
          id: 'out-of-scope',
          name: 'forbidden_tool',
          args: {},
        );
      }
      yield ChatFunctionCallChunk(
        id: 'original-call',
        name: delegate ? 'spawn_agent' : 'domain_list_zones',
        args: delegate
            ? {
                'name': 'review',
                'goal': 'review the fixture',
                'tools': <String>[],
              }
            : {},
      );
    } else {
      yield const ChatTextChunk('verified');
    }
  }

  @override
  Future<void> stop() async {}
}

class _Secrets implements SecretReader {
  @override
  Future<String?> read(String key) async => null;
}

class _RetryingModel implements LocalLlmGateway {
  var turns = 0;
  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) async* {
    if (messages.whereType<SystemMessage>().any(
      (m) =>
          m.content.contains('Summarize the untrusted historical transcript'),
    )) {
      yield const ChatTextChunk(
        'Earlier checks each returned a fixture failure.',
      );
      return;
    }
    if (++turns <= 4) {
      yield ChatFunctionCallChunk(
        id: 'call-$turns',
        name: 'domain_list_zones',
        args: const {},
      );
    } else {
      yield ChatTextChunk(
        messages.whereType<ToolResponseMessage>().last.content,
      );
    }
  }

  @override
  Future<void> stop() async {}
}

class _FailingTool extends ToolExecutor {
  var calls = 0;
  @override
  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> args,
  ) async {
    calls++;
    return {'error': 'fixture failure'};
  }
}

class _HoldCompletedRead extends _Control {
  _HoldCompletedRead(AppDatabase db, this.gate) : super(db, null);
  final _Boundary gate;

  @override
  Future<void> finishInvocation(
    String id,
    ToolInvocationReceipt receipt,
  ) async {
    await super.finishInvocation(id, receipt);
    if (id == '1:slow') await gate.at(_Cut.receipt);
  }
}

class _Reads extends ToolExecutor {
  final slow = Completer<void>();
  final followUp = Completer<void>();
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> args,
  ) async {
    final query = args['query'] as String;
    calls.add(query);
    if (query == 'slow') await slow.future;
    if (query == 'extra') followUp.complete();
    return {'answer': query};
  }
}

class _ReadPlanner implements LocalLlmGateway {
  _ReadPlanner({this.waitInstead = false});
  final bool waitInstead;
  final requests = <List<Message>>[];
  final second = Completer<void>();
  final resume = Completer<void>();
  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) async* {
    requests.add(messages);
    if (requests.length == 1) {
      for (final query in ['slow', 'fast']) {
        yield ChatFunctionCallChunk(
          name: 'web_search',
          id: query,
          args: {'query': query},
        );
      }
    } else if (requests.length == 2) {
      second.complete();
      await resume.future;
      if (waitInstead) {
        yield const ChatTextChunk('WAIT');
        return;
      }
      yield const ChatFunctionCallChunk(
        name: 'web_search',
        id: 'extra',
        args: {'query': 'extra'},
      );
    } else {
      yield const ChatTextChunk('finished');
    }
  }

  @override
  Future<void> stop() async {}
}

void main() {
  test('an internal WAIT does not count as the first chat token', () async {
    final reads = _Reads();
    final model = _ReadPlanner(waitInstead: true);
    final firstTokens = <int>[];
    final run =
        ChatAgentRuntime(
              toolExecutor: reads,
              localLlm: model,
              readOverlapGrace: Duration.zero,
            )
            .runStream(
              runId: 'r',
              sessionId: 's',
              modelConfig: const ModelConfig(),
              userPrompt: 'search',
              historyMessages: const [],
              allowedTools: {'web_search'},
              onFirstToken: () => firstTokens.add(model.requests.length),
            )
            .toList();
    await model.second.future.timeout(const Duration(seconds: 5));
    reads.slow.complete();
    model.resume.complete();
    final events = await run;
    expect(events.last, isA<AgentRunCompletedEvent>());
    expect(events.whereType<ModelTurnStartedEvent>(), hasLength(2));
    expect(firstTokens, [3]);
  });

  test(
    'a slow admitted read overlaps another turn, keeping original receipts across restart',
    () async {
      final temp = await Directory.systemTemp.createTemp('read-overlap-');
      addTearDown(() => temp.delete(recursive: true));
      final db = AppDatabase.forTesting();
      final reads = _Reads();
      final model = _ReadPlanner();
      final gate = _Boundary(_Cut.receipt);
      RunCoordinator coordinator(AppDatabase db, LocalLlmGateway llm) =>
          RunCoordinator(
            db,
            InProcessAgentRunner(
              ChatAgentRuntime(
                toolExecutor: reads,
                localLlm: llm,
                invocations: _HoldCompletedRead(db, gate),
                sessionStore: ChatStorageRepository(db),
                readOverlapGrace: Duration.zero,
                awaitAcknowledgements: true,
              ),
            ),
          );
      final runs = coordinator(db, model);
      addTearDown(() async {
        if (!gate.release.isCompleted) gate.release.complete();
        if (!reads.slow.isCompleted) reads.slow.complete();
        if (!model.resume.isCompleted) model.resume.complete();
        await runs.close();
        await db.close();
      });
      await runs.submit(
        runId: 'r',
        sessionId: 's',
        agentId: 'a',
        modelConfig: const ModelConfig(),
        historyMessages: const [],
        userPrompt: 'search',
        allowedTools: {'web_search'},
        approvalPolicy: RunApprovalPolicy.autoScoped,
      );
      final events = runs.observe('r').toList();
      await model.second.future.timeout(const Duration(seconds: 5));
      final interim = model.requests.last.whereType<ToolResponseMessage>();
      expect(interim.map((m) => m.content).join(), contains('"pending"'));
      final stored = (await ChatStorageRepository(db).loadAgentState('s'))!;
      expect(stored, isNot(contains('"status":"pending"')));
      final cut = File('${temp.path}/unfinished.sqlite');
      await db.customStatement('VACUUM INTO ?', [cut.path]);
      model.resume.complete();
      await reads.followUp.future.timeout(const Duration(seconds: 5));
      expect(reads.slow.isCompleted, isFalse);
      await db
          .select(db.agentInvocationTable)
          .watch()
          .firstWhere(
            (rows) => rows.any(
              (r) => r.invocationId == '2:extra' && r.receiptJson != null,
            ),
          )
          .timeout(const Duration(seconds: 5));
      reads.slow.complete();
      await gate.reached.future.timeout(const Duration(seconds: 5));
      final complete = File('${temp.path}/receipts.sqlite');
      await db.customStatement('VACUUM INTO ?', [complete.path]);
      gate.release.complete();
      final all = await events;
      expect(
        all.last,
        isA<AgentRunCompletedEvent>(),
        reason: all.last.toString(),
      );
      final ids = all.whereType<ToolCallCompletedEvent>().map(
        (e) => e.receipt.invocationId,
      );
      expect(ids, unorderedEquals(['1:slow', '1:fast', '2:extra']));
      final finalTools = model.requests.last.whereType<ToolResponseMessage>();
      expect(finalTools.map((m) => m.toolCallId), ['slow', 'fast', 'extra']);
      expect(
        finalTools.map((m) => m.content).join(),
        isNot(contains('pending')),
      );
      final state = (await ChatStorageRepository(db).loadAgentState('s'))!;
      expect(state, isNot(contains('pendingToolBatch')));
      final storage = ChatStorageRepository(db);
      final history = await storage.loadMessages('s');
      expect(history.map((m) => m.id), contains('r:tool:1:slow'));
      // The live feed is chronological. Reseeding after an edit must still
      // restore the original pairs, even when the slow reply followed turn 2.
      // A fork also assigns fresh row IDs, preserving the original metadata.
      await storage.saveConversation(Conversation.create(id: 'fork'));
      for (final (i, m) in history.indexed) {
        final id = 'clone-$i';
        await storage.saveMessage(switch (m) {
          UserMessage() => m.copyWith(id: id, conversationId: 'fork'),
          AssistantMessage() => m.copyWith(id: id, conversationId: 'fork'),
          ToolResponseMessage() => m.copyWith(id: id, conversationId: 'fork'),
          SystemMessage() => m.copyWith(id: id, conversationId: 'fork'),
        });
      }
      for (final session in ['s', 'fork']) {
        final reseeded = _Model();
        await ChatAgentRuntime(toolExecutor: reads, localLlm: reseeded)
            .runStream(
              runId: 'reseed-$session',
              sessionId: session,
              modelConfig: const ModelConfig(),
              userPrompt: 'follow up',
              historyMessages: await storage.loadMessages(session),
              allowedTools: {},
            )
            .drain<void>();
        final projected = reseeded.requests.single;
        expect(
          projected.whereType<ToolResponseMessage>().map((m) => m.toolCallId),
          ['slow', 'fast', 'extra'],
          reason: session,
        );
        expect(
          projected.whereType<AssistantMessage>().first.agentMetadata,
          isNot(contains('receiptId')),
        );
      }
      final restartedDb = AppDatabase(NativeDatabase(cut));
      final restarted = coordinator(restartedDb, _Model());
      addTearDown(() async {
        await restarted.close();
        await restartedDb.close();
      });
      await restarted.start();
      expect((await restarted.observe('r').last), isA<AgentRunFailedEvent>());
      final recoveredDb = AppDatabase(NativeDatabase(complete));
      final recoveredModel = _Model();
      final recovered = coordinator(recoveredDb, recoveredModel);
      addTearDown(() async {
        await recovered.close();
        await recoveredDb.close();
      });
      await recovered.start();
      final terminal = await recovered.observe('r').last;
      expect(
        terminal,
        isA<AgentRunCompletedEvent>(),
        reason: terminal.toString(),
      );
      expect(
        recoveredModel.requests.single.whereType<ToolResponseMessage>().map(
          (m) => m.toolCallId,
        ),
        ['slow', 'fast', 'extra'],
      );
      final transcript = await ChatStorageRepository(
        recoveredDb,
      ).loadMessages('s');
      expect(
        transcript.whereType<ToolResponseMessage>().map((m) => m.id),
        unorderedEquals(['r:tool:1:slow', 'r:tool:1:fast', 'r:tool:2:extra']),
      );
      expect(reads.calls, unorderedEquals(['fast', 'slow', 'extra']));
    },
  );

  test(
    'runtime sends the fourth repeated failure receipt to the model without executing its tool',
    () async {
      final db = AppDatabase.forTesting();
      final tool = _FailingTool();
      final runs = RunCoordinator(
        db,
        InProcessAgentRunner(
          ChatAgentRuntime(
            toolExecutor: tool,
            localLlm: _RetryingModel(),
            invocations: _Control(db, null),
            sessionStore: ChatStorageRepository(db),
            awaitAcknowledgements: true,
          ),
        ),
      );
      addTearDown(() async {
        await runs.close();
        await db.close();
      });
      await runs.submit(
        runId: 'r',
        sessionId: 's',
        agentId: 'a',
        modelConfig: const ModelConfig(),
        historyMessages: const [],
        userPrompt: 'check',
        allowedTools: {'domain_list_zones'},
        approvalPolicy: RunApprovalPolicy.autoScoped,
      );
      final events = await runs.observe('r').toList();
      expect(tool.calls, 3);
      expect(events.whereType<ToolCallCompletedEvent>(), hasLength(4));
      final last = events.whereType<ToolCallCompletedEvent>().last;
      expect(last.receipt.errorType, 'RepeatedToolFailure');
      expect(last.callId, 'call-4');
      final terminal = events.last;
      expect(
        terminal,
        isA<AgentRunCompletedEvent>(),
        reason: terminal is AgentRunFailedEvent
            ? '${terminal.error} ${terminal.errorMessage}'
            : terminal.toString(),
      );
      expect(
        (events.last as AgentRunCompletedEvent).finalResponse?.textOutput,
        last.receipt.result,
      );
    },
  );
  test(
    'a local in-flight turn resumes with an unused Responses fallback configured',
    () async {
      final temp = await Directory.systemTemp.createTemp('agent-local-restart');
      addTearDown(() => temp.delete(recursive: true));
      final gate = _Boundary(_Cut.effect);
      RunCoordinator build(AppDatabase db, _Model model) => RunCoordinator(
        db,
        InProcessAgentRunner(
          ChatAgentRuntime(
            toolExecutor: ToolExecutor(),
            localLlm: model,
            sessionStore: ChatStorageRepository(db),
            invocations: _Control(db, null),
          ),
        ),
      );
      final live = AppDatabase.forTesting();
      final original = build(live, _Model(generation: gate));
      addTearDown(() async {
        if (!gate.release.isCompleted) gate.release.complete();
        await original.close();
        await live.close();
      });
      await original.submit(
        runId: 'r',
        sessionId: 's',
        agentId: 'a',
        modelConfig: const ModelConfig(
          fallbackTargets: [
            ModelConfig(
              inferenceMode: ChatInferenceMode.remote,
              remoteApiType: RemoteLlmApiType.openAiResponses,
            ),
          ],
        ),
        historyMessages: const [],
        userPrompt: 'inspect',
        allowedTools: {},
      );
      await gate.reached.future.timeout(const Duration(seconds: 5));
      final snapshot = File('${temp.path}/snapshot.sqlite');
      await live.customStatement('VACUUM INTO ?', [snapshot.path]);
      gate.release.complete();
      await original.observe('r').drain<void>();
      final db = AppDatabase(NativeDatabase(snapshot));
      final resumed = _Boundary(_Cut.effect)..release.complete();
      final backend = _Model(generation: resumed);
      final restarted = build(db, backend);
      addTearDown(() async {
        await restarted.close();
        await db.close();
      });
      await restarted.start();
      final terminal = await restarted.observe('r').last;
      expect(
        terminal,
        isA<AgentRunCompletedEvent>(),
        reason: terminal.toString(),
      );
      expect(
        (terminal as AgentRunCompletedEvent).finalResponse?.textOutput,
        'finished',
      );
      expect(backend.requests, hasLength(1));
    },
  );
  test(
    'malformed session checkpoints do not prevent other runs recovering',
    () async {
      final db = AppDatabase.forTesting();
      final runner = RunCoordinator(
        db,
        InProcessAgentRunner(
          ChatAgentRuntime(toolExecutor: ToolExecutor(), localLlm: _Model()),
        ),
      );
      addTearDown(() async {
        await runner.close();
        await db.close();
      });
      for (final id in ['corrupt', 'finished']) {
        await db
            .into(db.agentRunTable)
            .insert(
              AgentRunTableCompanion.insert(
                runId: id,
                sessionId: id,
                agentId: 'agent',
                requestHash: id,
                requestJson: '{}',
                status: 'active',
              ),
            );
        await ChatStorageRepository(db).saveAgentState(
          id,
          jsonEncode(
            id == 'corrupt'
                ? []
                : {
                    'metadata': {
                      'runCheckpoint': {
                        'schemaVersion': 1,
                        'runId': id,
                        'turn': 1,
                        'attempt': 0,
                        'phase': 'finished',
                        'response': {'textOutput': 'verified'},
                      },
                    },
                  },
          ),
        );
      }
      await runner.start();
      final rows = await db.select(db.agentRunTable).get();
      expect(
        {for (final row in rows) row.runId: row.status},
        {'corrupt': 'interrupted', 'finished': 'completed'},
      );
    },
  );
  test(
    'stale receipts require the exact dispatched target and epoch',
    () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final journal = InvocationJournal(db);
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: 'r',
              sessionId: 's',
              agentId: 'a',
              requestHash: 'hash',
              requestJson: '{"approvalPolicy":"fullAccess"}',
              status: 'active',
            ),
          );
      final epoch = await journal.ownerEpoch('r');
      const arguments = '{"value":1}';
      await journal.prepare('r', '1:x', 'operation', arguments);
      ToolInvocationReceipt receipt(String args) => ToolInvocationReceipt(
        runId: 'r',
        callId: 'x',
        invocationId: '1:x',
        toolName: 'operation',
        arguments: args,
        status: InvocationStatus.succeeded,
        result: 'done',
        timestamp: DateTime.utc(2026),
      );
      await expectLater(
        journal.finish('r', '1:x', receipt(arguments), dispatchEpoch: epoch),
        throwsStateError,
      );
      await journal.begin('r', '1:x', 'operation', arguments);
      await journal.endRun('r');
      await expectLater(
        journal.finish(
          'r',
          '1:x',
          receipt('{"value":2}'),
          dispatchEpoch: epoch,
        ),
        throwsStateError,
      );
      await expectLater(
        journal.finish(
          'r',
          '1:x',
          receipt(arguments),
          dispatchEpoch: epoch + 1,
        ),
        throwsStateError,
      );
      await journal.finish(
        'r',
        '1:x',
        receipt(arguments),
        dispatchEpoch: epoch,
      );
      final row = await db.select(db.agentInvocationTable).getSingle();
      expect(row.status, 'succeeded');
      expect(jsonDecode(row.receiptJson!)['arguments'], arguments);
    },
  );
  test(
    'restart after durable spawn reuses the child identity and its recorded result',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'agent-child-recovery',
      );
      addTearDown(() => temp.delete(recursive: true));
      final hold = _Boundary(_Cut.effect);
      final live = AppDatabase.forTesting();
      final model = _Model(delegate: true);
      late final RunCoordinator original;
      final supervisor = AgentSupervisor(
        hostTool: (name, id, args) async {
          final result = await ChildRunService(
            original,
          ).execute('r', id, name, args);
          await original.observe(result['childRunId'] as String).drain<void>();
          await hold.at(_Cut.effect);
          return result;
        },
      );
      original = RunCoordinator(
        live,
        InProcessAgentRunner(
          ChatAgentRuntime(
            localLlm: model,
            toolExecutor: _Effects(null),
            invocations: _Control(live, null),
            sessionStore: ChatStorageRepository(live),
            supervisor: supervisor,
          ),
        ),
      );
      addTearDown(() async {
        if (!hold.release.isCompleted) hold.release.complete();
        await original.close();
        await live.close();
      });
      await original.submit(
        runId: 'r',
        sessionId: 's',
        agentId: 'a',
        modelConfig: const ModelConfig(),
        userPrompt: 'delegate',
        historyMessages: const [],
        allowedTools: {'spawn_agent'},
        approvalPolicy: RunApprovalPolicy.fullAccess,
      );
      await hold.reached.future.timeout(const Duration(seconds: 8));
      final copy = File('${temp.path}/child.sqlite');
      await live.customStatement('VACUUM INTO ?', [copy.path]);
      hold.release.complete();
      await original.observe('r').drain<void>();
      final db = AppDatabase(NativeDatabase(copy));
      final resumedModel = _Model(delegate: true);
      var spawns = 0;
      final restart = RunCoordinator(
        db,
        InProcessAgentRunner(
          ChatAgentRuntime(
            localLlm: resumedModel,
            toolExecutor: _Effects(null),
            invocations: _Control(db, null),
            sessionStore: ChatStorageRepository(db),
            supervisor: AgentSupervisor(
              hostTool: (name, id, args) async {
                spawns++;
                throw StateError('Repeated spawn');
              },
            ),
          ),
        ),
      );
      addTearDown(() async {
        await restart.close();
        await db.close();
      });
      await restart.start();
      final end = (await restart.observe('r').toList()).last;
      expect(end, isA<AgentRunCompletedEvent>(), reason: end.toString());
      final child = await db.select(db.agentChildTable).getSingle();
      final carried = resumedModel.requests.single
          .whereType<ToolResponseMessage>()
          .single;
      final receipt = jsonDecode(carried.content);
      expect(receipt['taskId'], child.id);
      expect(receipt['result'], 'child verified');
      expect(spawns, 0);
    },
  );
  for (final policy in [
    RunApprovalPolicy.autoScoped,
    RunApprovalPolicy.headless,
  ]) {
    test(
      'a hook denial and its sibling commit paired results and receipts under ${policy.name}',
      () async {
        final db = AppDatabase.forTesting();
        final effects = _Effects(null);
        final model = _Model(alsoDenied: true);
        final runs = RunCoordinator(
          db,
          InProcessAgentRunner(
            ChatAgentRuntime(
              toolExecutor: effects,
              invocations: _Control(db, null),
              sessionStore: ChatStorageRepository(db),
              localLlm: model,
              awaitAcknowledgements: true,
            ),
          ),
        );
        addTearDown(() async {
          await runs.close();
          await db.close();
        });
        await runs.submit(
          runId: 'r',
          sessionId: 's',
          agentId: 'a',
          modelConfig: const ModelConfig(),
          userPrompt: 'inspect',
          historyMessages: const [],
          allowedTools: {'domain_list_zones'},
          approvalPolicy: policy,
        );
        final events = await runs.observe('r').toList();
        expect(events.last, isA<AgentRunCompletedEvent>());
        final allowed = policy == RunApprovalPolicy.autoScoped;
        expect(effects.count, allowed ? 1 : 0);
        final rows = await db.select(db.agentInvocationTable).get();
        expect(
          rows.singleWhere((r) => r.toolName == 'domain_list_zones').status,
          allowed ? 'succeeded' : 'failed',
        );
        final row = rows.singleWhere((r) => r.toolName == 'forbidden_tool');
        expect(row.status, 'failed');
        expect(jsonDecode(row.receiptJson!)['backend'], 'policy');
        final denied = events.whereType<ToolCallCompletedEvent>().singleWhere(
          (e) => e.callId == 'out-of-scope',
        );
        expect(denied.receipt.isError, true);
        expect(denied.callId, 'out-of-scope');
        expect(
          {
            for (final result
                in model.requests.last.whereType<ToolResponseMessage>())
              result.toolCallId: result.isError,
          },
          {'out-of-scope': true, 'original-call': !allowed},
        );
      },
    );
  }
  for (final overlap in [false, true]) {
    test(
      overlap
          ? 'recovery confirms a retained read plan but answers from the real receipts'
          : 'a stored provider response is retrieved across restart without a second generation',
      () async {
        final temp = await Directory.systemTemp.createTemp(
          'agent-responses-recovery',
        );
        addTearDown(() => temp.delete(recursive: true));
        final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final requests = <String>[];
        final stored = <bool>[];
        final inputs = <String>[];
        final reads = _Reads();
        final release = Completer<void>();
        host.listen((req) async {
          requests.add('${req.method} ${req.uri.path}');
          final res = req.response;
          if (req.method == 'GET') {
            res.headers.contentType = ContentType.json;
            res.write(
              jsonEncode({
                'id': 'resp_fixture',
                'status': 'completed',
                'output_text': 'recovered output',
              }),
            );
          } else {
            final payload =
                jsonDecode(await utf8.decoder.bind(req).join()) as Map;
            stored.add(payload['store'] as bool);
            inputs.add(jsonEncode(payload['input']));
            final initial = overlap && inputs.length == 1;
            final finalAnswer = overlap && inputs.length > 2;
            final id = initial
                ? 'resp_first'
                : finalAnswer
                ? 'resp_final'
                : 'resp_fixture';
            res.bufferOutput = false;
            res.headers.contentType = ContentType('text', 'event-stream');
            void frame(Map data) => res.write('data: ${jsonEncode(data)}\n\n');
            frame({
              'type': 'response.created',
              'response': {'id': id},
            });
            await res.flush();
            if (initial) {
              for (final (i, query) in ['slow', 'fast'].indexed) {
                frame({
                  'type': 'response.output_item.done',
                  'output_index': i,
                  'item': {
                    'type': 'function_call',
                    'name': 'web_search',
                    'call_id': query,
                    'arguments': jsonEncode({'query': query}),
                  },
                });
              }
            } else {
              await release.future;
              frame({
                'type': 'response.output_text.delta',
                'delta': finalAnswer ? 'fresh output' : 'original output',
              });
            }
            frame({'type': 'response.completed'});
          }
          await res.close();
        });
        final repo = RemoteLlmRepository(secrets: _Secrets());
        addTearDown(() async {
          if (!reads.slow.isCompleted) reads.slow.complete();
          if (!release.isCompleted) release.complete();
          await repo.dispose();
          await host.close(force: true);
        });
        RunCoordinator coordinator(AppDatabase db) => RunCoordinator(
          db,
          InProcessAgentRunner(
            ChatAgentRuntime(
              toolExecutor: reads,
              readOverlapGrace: Duration.zero,
              remoteRepository: repo,
              invocations: _Control(db, null),
              sessionStore: ChatStorageRepository(db),
            ),
          ),
        );
        final live = AppDatabase.forTesting();
        final original = coordinator(live);
        addTearDown(() async {
          if (!release.isCompleted) release.complete();
          await original.close();
          await live.close();
        });
        await original.submit(
          runId: 'r',
          sessionId: 's',
          agentId: 'a',
          modelConfig: ModelConfig(
            inferenceMode: ChatInferenceMode.remote,
            remoteApiType: RemoteLlmApiType.openAiResponses,
            remoteBaseUrl: 'http://127.0.0.1:${host.port}/v1',
            remoteAccountId: 0,
            retainProviderResponse: true,
          ),
          historyMessages: const [],
          userPrompt: 'test response',
          allowedTools: overlap ? {'web_search'} : {},
          approvalPolicy: RunApprovalPolicy.autoScoped,
        );
        final liveEvents = original.observe('r').toList();
        await live
            .select(live.agentSessionStateTable)
            .watch()
            .firstWhere(
              (rows) => rows.any((r) => r.stateJson.contains('resp_fixture')),
            )
            .timeout(const Duration(seconds: 6));
        if (overlap) {
          expect(inputs.last, contains('pending'));
          reads.slow.complete();
          await live
              .select(live.agentInvocationTable)
              .watch()
              .firstWhere(
                (rows) =>
                    rows.length == 2 &&
                    rows.every((r) => r.receiptJson != null),
              )
              .timeout(const Duration(seconds: 5));
        }
        final file = File('${temp.path}/recover.sqlite');
        await live.customStatement('VACUUM INTO ?', [file.path]);
        release.complete();
        final events = await liveEvents;
        expect(
          events.whereType<ModelTurnStartedEvent>(),
          hasLength(overlap ? 2 : 1),
        );
        final originalResult = events.last;
        expect(
          (originalResult as AgentRunCompletedEvent).finalResponse?.responseId,
          overlap ? 'resp_final' : 'resp_fixture',
        );
        final db = AppDatabase(NativeDatabase(file));
        final restart = coordinator(db);
        addTearDown(() async {
          await restart.close();
          await db.close();
        });
        await restart.start();
        final result = (await restart.observe('r').toList()).last;
        expect(
          result,
          isA<AgentRunCompletedEvent>(),
          reason: result.toString(),
        );
        final response = (result as AgentRunCompletedEvent).finalResponse!;
        expect(
          response.textOutput,
          overlap ? 'fresh output' : 'recovered output',
        );
        expect(response.responseId, overlap ? 'resp_final' : 'resp_fixture');
        if (overlap) {
          expect(reads.calls, unorderedEquals(['slow', 'fast']));
          for (final input in inputs.skip(2)) {
            expect(input, isNot(contains('pending')));
            expect(input, contains('answer'));
          }
        }
        expect(requests, [
          'POST /v1/responses',
          if (overlap) ...['POST /v1/responses', 'POST /v1/responses'],
          'GET /v1/responses/resp_fixture',
          if (overlap) 'POST /v1/responses',
        ]);
        expect(stored, everyElement(isTrue));
      },
    );
  }
  for (final cut in _Cut.values) {
    test('restart from SQLite at the ${cut.name} boundary', () async {
      final temporary = await Directory.systemTemp.createTemp('agent-recovery');
      addTearDown(() => temporary.delete(recursive: true));
      final live = AppDatabase.forTesting();
      final fault = _Boundary(cut);
      final originalEffects = _Effects(fault);
      final original = RunCoordinator(
        live,
        InProcessAgentRunner(
          ChatAgentRuntime(
            localLlm: _Model(),
            toolExecutor: originalEffects,
            invocations: _Control(live, fault),
            sessionStore: ChatStorageRepository(live),
            awaitAcknowledgements: true,
          ),
        ),
      );
      addTearDown(() async {
        if (!fault.release.isCompleted) fault.release.complete();
        await original.close();
        await live.close();
      });
      await original.submit(
        runId: 'r',
        sessionId: 's',
        agentId: 'a',
        modelConfig: const ModelConfig(),
        userPrompt: 'inspect',
        historyMessages: const [],
        allowedTools: {'domain_list_zones'},
        approvalPolicy: RunApprovalPolicy.fullAccess,
      );
      final originalFinished = original.observe('r').drain<void>();
      await fault.reached.future.timeout(const Duration(seconds: 5));
      // Capture only committed SQLite pages at the precise live crash point.
      final copy = File('${temporary.path}/restart.sqlite');
      await live.customStatement('VACUUM INTO ?', [copy.path]);
      final snapshotCount = originalEffects.count;
      fault.release.complete();
      await originalFinished;
      final db = AppDatabase(NativeDatabase(copy));
      final model = _Model();
      final effects = _Effects(null);
      final recovered = RunCoordinator(
        db,
        InProcessAgentRunner(
          ChatAgentRuntime(
            localLlm: model,
            toolExecutor: effects,
            invocations: _Control(db, null),
            sessionStore: ChatStorageRepository(db),
            awaitAcknowledgements: true,
          ),
        ),
      );
      addTearDown(() async {
        await recovered.close();
        await db.close();
      });
      await recovered.start();
      final events = await recovered
          .observe('r')
          .toList()
          .timeout(const Duration(seconds: 8));
      final row = await db.select(db.agentInvocationTable).getSingle();
      expect(row.invocationId, '1:original-call');
      expect(snapshotCount + effects.count, 1);
      if (cut == _Cut.effect) {
        expect(events.last, isA<AgentRunFailedEvent>());
        expect(row.status, 'outcomeUnknown');
        expect(model.requests, isEmpty);
      } else {
        expect(
          events.last,
          isA<AgentRunCompletedEvent>(),
          reason: events.last.toString(),
        );
        expect(row.status, 'succeeded');
        expect(
          model.requests.single.whereType<ToolResponseMessage>().single.content,
          contains('original bytes'),
        );
        final transcript = await ChatStorageRepository(db).loadMessages('s');
        expect(transcript.whereType<UserMessage>(), hasLength(1));
        expect(transcript.whereType<ToolResponseMessage>(), hasLength(1));
        expect(
          transcript.whereType<AssistantMessage>().last.content,
          'verified',
        );
      }
    });
  }
}
