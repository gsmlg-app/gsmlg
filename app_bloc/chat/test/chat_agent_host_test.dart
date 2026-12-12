import 'dart:async';

import 'package:app_agent/app_agent.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:app_database/app_database.dart';
import 'package:agent_runtime/agent_runtime.dart' as core;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_agent_repository.dart';

const _remoteConfig = ModelConfig(
    inferenceMode: ChatInferenceMode.remote,
    remoteBaseUrl: 'http://localhost:8000/v1',
    remoteModel: 'model');

void main() {
  test(
      'an external settled turn refreshes the cached transcript without changing selection',
      () async {
    final database = AppDatabase.forTesting();
    final storage = ChatStorageRepository(database);
    final runner = _Runner([]);
    final coordinator = RunCoordinator(database, runner);
    final bloc = ChatBloc(
        gemmaRepository: _Local([]),
        remoteRepository: _Remote(),
        storageRepository: storage,
        agentRepository: AgentRepository(database),
        toolExecutor: ToolExecutor(),
        agentRunner: coordinator);
    addTearDown(() async {
      await bloc.close();
      await coordinator.close();
      await runner.close();
      await database.close();
    });
    for (final id in ['a', 'b']) {
      await storage
          .saveConversation(Conversation.create(id: id, agentId: 'agent'));
      final selected = _wait(bloc, (s) => s.conversation?.id == id);
      bloc.add(ChatLoadConversation(id: id));
      await selected;
    }
    final started = runner.starts.stream.first;
    await coordinator.submit(
        runId: 'external',
        sessionId: 'a',
        agentId: 'agent',
        modelConfig: _remoteConfig,
        historyMessages: const [],
        userPrompt: 'Host question');
    await started;
    await storage.saveMessage(AssistantMessage(
        id: 'answer',
        conversationId: 'a',
        content: 'Host answer',
        timestamp: DateTime.now()));
    final synced = _wait(
        bloc,
        (s) => s
            .sessionFor('a')!
            .conversation
            .messages
            .any((m) => m.id == 'answer'));
    runner.runs['a']!.add(AgentRunCompletedEvent(
        runId: 'external', sessionId: 'a', finalResponse: null));
    await synced;
    expect(bloc.state.conversation?.id, 'b');
    final selected = _wait(bloc, (s) => s.conversation?.id == 'a');
    bloc.add(const ChatLoadConversation(id: 'a'));
    expect((await selected).conversation!.messages.map((m) => m.content),
        ['Host question', 'Host answer']);
  });

  test('runs go through the AgentRunner with the owning agent id', () async {
    final f = _Fixture(agents: [
      AgentDefinition(
          id: 'x',
          name: 'X',
          config: _remoteConfig,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026)),
    ]);
    addTearDown(f.close);
    await f.storage
        .saveConversation(Conversation.create(id: 'a', agentId: 'x'));
    await f.start('a');
    expect(f.runner.runs['a']!.agentId, 'x');

    await f.start('b', config: _remoteConfig);
    expect(f.runner.runs['b']!.agentId, ChatBloc.unownedAgentId);
  });

  test('remote effort stays with the session across sends and regeneration',
      () async {
    final defaults = _remoteConfig.copyWith(
        remoteProvider: RemoteLlmProvider.deepSeek,
        remoteThinkingEffort: RemoteThinkingEffort.high);
    final f = _Fixture(agents: [
      AgentDefinition(
          id: 'x',
          name: 'X',
          config: defaults,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026)),
    ]);
    addTearDown(f.close);
    for (final id in ['a', 'b']) {
      await f.storage
          .saveConversation(Conversation.create(id: id, agentId: 'x'));
    }
    await f.sendAndWait(
        const ChatLoadConversation(id: 'a'), (s) => s.conversation?.id == 'a');

    Future<void> select(RemoteThinkingEffort effort) => f.sendAndWait(
        ChatConfigureSession(
            conversationId: 'a',
            agentId: 'x',
            config: defaults.copyWith(remoteThinkingEffort: effort),
            thinkingEnabled: effort != RemoteThinkingEffort.off),
        (s) => s.sessionFor('a')?.config?.remoteThinkingEffort == effort);

    Future<void> run(ChatEvent event, RemoteThinkingEffort effort) async {
      await f.sendAndWait(
          event,
          (s) =>
              s.status == ChatStatus.streaming || s.status == ChatStatus.error);
      expect(f.bloc.state.status, ChatStatus.streaming,
          reason: f.bloc.state.errorMessage);
      final run = f.runner.runs['a']!;
      expect(run.config.remoteThinkingEffort, effort);
      expect(
          f.bloc.state.sessionFor('a')!.config!.remoteThinkingEffort, effort);
      final done =
          _wait(f.bloc, (s) => s.sessionFor('a')?.status == ChatStatus.ready);
      run.add(ModelChunkReceivedEvent(
          runId: run.runId, sessionId: 'a', turnIndex: 0, textChunk: 'ok'));
      run.add(AgentRunCompletedEvent(
          runId: run.runId, sessionId: 'a', finalResponse: null));
      await done;
      expect(
          f.bloc.state.sessionFor('a')!.config!.remoteThinkingEffort, effort);
    }

    await select(RemoteThinkingEffort.max);
    await run(
        const ChatSendMessage(content: 'first'), RemoteThinkingEffort.max);
    await run(const ChatSendMessage(content: 'next'), RemoteThinkingEffort.max);
    await run(
        const ChatSendMessage(
            content: 'other active agent', agentId: 'y', config: _remoteConfig),
        RemoteThinkingEffort.max);
    await run(const ChatRegenerateResponse(), RemoteThinkingEffort.max);
    await select(RemoteThinkingEffort.off);
    await run(
        const ChatSendMessage(content: 'disable'), RemoteThinkingEffort.off);
    await f.start('b');
    expect(f.runner.runs['b']!.config.remoteThinkingEffort,
        RemoteThinkingEffort.high);
  });

  test('a local owner without a model keeps the screen-resolved model id',
      () async {
    final f = _Fixture(agents: [
      AgentDefinition(
          id: 'x',
          name: 'X',
          config: const ModelConfig(),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026)),
    ]);
    addTearDown(f.close);
    f.local.ready = false;
    await f.storage
        .saveConversation(Conversation.create(id: 'a', agentId: 'x'));
    await f.start('a',
        config: const ModelConfig(localModelId: 'gemma-4-E2B-it'));
    expect(f.runner.runs['a']!.config.localModelId, 'gemma-4-E2B-it');
  });

  test('unowned runs never share an isolate key with a stored agent', () async {
    final f = _Fixture(agents: [
      AgentDefinition(
          id: 'default',
          name: 'Default',
          config: _remoteConfig,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026)),
    ]);
    addTearDown(f.close);
    await f.storage
        .saveConversation(Conversation.create(id: 'a', agentId: 'default'));
    await f.start('a');
    await f.start('b', config: _remoteConfig);
    expect(f.runner.runs['a']!.agentId, 'default');
    expect(f.runner.runs['b']!.agentId, isNot('default'));
  });

  test(
      'ChatBloc updates UI on agent events and acknowledges without writing to storage',
      () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a', config: _remoteConfig);
    final run = f.runner.runs['a']!;
    run.add(ModelChunkReceivedEvent(
        runId: run.runId, sessionId: 'a', turnIndex: 0, textChunk: 'hi'));

    final turnMessage = AssistantMessage(
      id: '${run.runId}:turn:0',
      content: 'hi there',
      conversationId: 'a',
      timestamp: DateTime.utc(2026),
      isStreaming: false,
      completedSuccessfully: true,
    );
    final turn = ModelTurnCompletedEvent(
        runId: run.runId,
        sessionId: 'a',
        turnIndex: 0,
        message: turnMessage,
        persisted: true,
        modelMessage: const core.ModelMessage(
            model: 'm', textOutput: 'hi there', timestamp: 1));
    run.add(turn);
    await turn.acknowledgement.future.timeout(const Duration(seconds: 5));
    expect(
        f.bloc.state
            .sessionFor('a')!
            .conversation
            .messages
            .whereType<AssistantMessage>()
            .single
            .content,
        'hi there');
    // Persistence is owned by the agent runtime, not ChatBloc.
    expect(f.storage.messages.values.whereType<AssistantMessage>(), isEmpty);

    final toolMessage = ToolResponseMessage(
      id: '${run.runId}:tool:c1_0',
      toolName: 'domain_list_zones',
      toolCallId: 'c1',
      content: '{"zones":[]}',
      conversationId: 'a',
      timestamp: DateTime.utc(2026),
    );
    final tool = ToolCallCompletedEvent(
      runId: run.runId,
      sessionId: 'a',
      callId: 'c1',
      toolName: 'domain_list_zones',
      arguments: '{}',
      message: toolMessage,
      persisted: true,
      receipt: ToolInvocationReceipt(
          runId: run.runId,
          callId: 'c1',
          invocationId: 'i1',
          toolName: 'domain_list_zones',
          arguments: '{}',
          status: InvocationStatus.succeeded,
          result: const {'zones': []},
          timestamp: DateTime.utc(2026)),
    );
    run.add(tool);
    await tool.acknowledgement.future.timeout(const Duration(seconds: 5));
    expect(
        f.bloc.state
            .sessionFor('a')!
            .conversation
            .messages
            .whereType<ToolResponseMessage>()
            .single
            .toolCallId,
        'c1');
    expect(f.storage.messages.values.whereType<ToolResponseMessage>(), isEmpty);
  });

  test('an agent-side persistence failure surfaces as a session error',
      () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a', config: _remoteConfig);
    final run = f.runner.runs['a']!;
    final failed =
        _wait(f.bloc, (s) => s.sessionFor('a')?.status == ChatStatus.error);
    run.add(AgentRunFailedEvent(
      runId: run.runId,
      sessionId: 'a',
      error: StateError('disk full'),
    ));
    await failed;
    expect(f.bloc.state.sessionFor('a')!.errorMessage, contains('disk full'));
  });

  test('stop calls runner.stop(runId) and displays the partial as stopped',
      () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a', config: _remoteConfig);
    final run = f.runner.runs['a']!;
    run.add(ModelChunkReceivedEvent(
        runId: run.runId, sessionId: 'a', turnIndex: 0, textChunk: 'part'));
    await _flush();
    await f.sendAndWait(const ChatStopGeneration(conversationId: 'a'),
        (s) => s.sessionFor('a')?.status == ChatStatus.stopped);
    expect(f.runner.stopped, [run.runId]);
    final shown = f.bloc.state
        .sessionFor('a')!
        .conversation
        .messages
        .whereType<AssistantMessage>()
        .single;
    expect(shown.content, 'part');
    expect(shown.isStreaming, isFalse);
    expect(shown.completedSuccessfully, isFalse);
  });

  test('an agent isolate failure surfaces as a session error', () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a', config: _remoteConfig);
    final run = f.runner.runs['a']!;
    final failed =
        _wait(f.bloc, (s) => s.sessionFor('a')?.status == ChatStatus.error);
    run.add(AgentRunFailedEvent(
        runId: run.runId,
        sessionId: 'a',
        error: const RemoteAgentError(
            type: agentIsolateLostErrorType,
            message: 'Agent isolate agent:_unowned lost: crashed')));
    await failed;
    expect(f.bloc.state.sessionFor('a')!.errorMessage, contains('lost'));
  });

  test('an unavailable host fails the run with a visible error', () async {
    final f = _Fixture();
    addTearDown(f.close);
    f.runner.throwOnStart = StateError('isolate hub unavailable');
    await f.start('a', config: _remoteConfig, expected: ChatStatus.error);
    expect(f.bloc.state.sessionFor('a')!.errorMessage,
        contains('isolate hub unavailable'));
  });

  test('two local runs can wait for tools independently', () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a');
    await f.start('b');
    expect(f.runner.order, ['a', 'b']);
    expect(f.log, ['run:a', 'run:b']);
  });

  test('a late local run failure cannot stop another generation', () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a');
    await f.start('b');
    final run = f.runner.runs['a']!;
    final failed =
        _wait(f.bloc, (s) => s.sessionFor('a')?.status == ChatStatus.error);
    run.add(AgentRunFailedEvent(
        runId: run.runId,
        sessionId: 'a',
        error: const RemoteAgentError(
            type: agentIsolateLostErrorType,
            message: 'Agent isolate agent:_unowned lost: crashed')));
    await failed;
    expect(f.log, ['run:a', 'run:b']);
  });

  test('a normally completed local run does not stop generation', () async {
    final f = _Fixture();
    addTearDown(f.close);
    await f.start('a');
    final run = f.runner.runs['a']!;
    run.add(ModelChunkReceivedEvent(
        runId: run.runId, sessionId: 'a', turnIndex: 0, textChunk: 'ok'));
    final done =
        _wait(f.bloc, (s) => s.sessionFor('a')?.status == ChatStatus.ready);
    run.add(AgentRunCompletedEvent(
        runId: run.runId, sessionId: 'a', finalResponse: null));
    await done;
    expect(f.log, ['run:a']);
  });
}

class _Run {
  _Run(this.agentId, this.runId, this.config);
  final String agentId;
  final String runId;
  final ModelConfig config;
  final controller = StreamController<ChatAgentEvent>();
  void add(ChatAgentEvent event) => controller.add(event);
}

class _Runner implements AgentRunner {
  _Runner(this.log);
  final List<String> log;
  final runs = <String, _Run>{};
  final order = <String>[];
  final stopped = <String>[];
  final starts = StreamController<String>.broadcast();
  Object? throwOnStart;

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
    void Function()? onFirstToken,
  }) {
    final error = throwOnStart;
    if (error != null) throw error;
    final run = runs[sessionId] = _Run(agentId, runId, modelConfig);
    order.add(sessionId);
    starts.add(sessionId);
    log.add('run:$sessionId');
    return run.controller.stream;
  }

  @override
  Future<void> stop(String runId) async => stopped.add(runId);

  Future<void> close() async {
    await starts.close();
    for (final run in runs.values) {
      await run.controller.close();
    }
  }
}

class _Fixture {
  _Fixture({List<AgentDefinition> agents = const []}) {
    bloc = ChatBloc(
      gemmaRepository: local,
      remoteRepository: remote,
      storageRepository: storage,
      agentRepository: FakeAgentRepository(agents),
      toolExecutor: ToolExecutor(),
      agentRunner: runner,
    );
  }
  final log = <String>[];
  final storage = _Storage();
  late final local = _Local(log);
  final remote = _Remote();
  late final runner = _Runner(log);
  late final ChatBloc bloc;

  Future<void> start(String id,
      {ModelConfig? config, ChatStatus expected = ChatStatus.streaming}) async {
    if (!storage.conversations.containsKey(id)) {
      await storage.saveConversation(Conversation.create(id: id));
    }
    await sendAndWait(
        ChatLoadConversation(id: id), (s) => s.conversation?.id == id);
    final send = ChatSendMessage(
        conversationId: id, content: 'hello $id', config: config);
    if (expected == ChatStatus.streaming) {
      // This runner records requests without performing local inference.
      final started =
          runner.starts.stream.firstWhere((session) => session == id);
      bloc.add(send);
      await started.timeout(const Duration(seconds: 5));
    } else {
      await sendAndWait(send, (s) => s.sessionFor(id)?.status == expected);
    }
  }

  Future<void> sendAndWait(
      ChatEvent event, bool Function(ChatState) predicate) async {
    final result = _wait(bloc, predicate);
    bloc.add(event);
    await result;
  }

  Future<void> close() async {
    await bloc.close();
    await runner.close();
  }
}

class _Remote implements RemoteLlmRepository {
  @override
  Future<bool> isReady(ModelConfig config) async => true;
  @override
  Future<void> stopGeneration({String? generationId}) async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Local extends GemmaRepository {
  _Local(this.log);
  final List<String> log;
  bool ready = true;
  @override
  bool get isReady => ready;
  @override
  Future<void> activateModel(GemmaModelInfo info) async {}
  @override
  Future<void> loadModel(ModelConfig config,
      {bool supportImage = false,
      bool supportAudio = false,
      bool isThinking = false,
      bool supportsFunctionCalls = false,
      String? downloadProxyUrl}) async {
    ready = true;
  }

  @override
  Future<void> stopGeneration() async => log.add('stop');
  @override
  Future<void> dispose() async {}
}

class _Storage implements ChatStorageRepository {
  final conversations = <String, Conversation>{};
  final messages = <String, Message>{};
  final agentStates = <String, String>{};
  @override
  Future<String?> loadAgentState(String sessionId) async =>
      agentStates[sessionId];
  @override
  Future<void> saveAgentState(String sessionId, String stateJson) async {
    agentStates[sessionId] = stateJson;
  }

  @override
  Future<void> deleteAgentState(String sessionId) async {
    agentStates.remove(sessionId);
  }

  @override
  Future<void> deleteMessage(String id) async {
    messages.remove(id);
  }

  Completer<void>? blockAssistant;
  Completer<void>? blockTool;
  bool failTool = false;

  @override
  Future<ModelConfig> loadSettings() async => ModelConfig.defaultConfig;
  @override
  Future<void> saveConversation(Conversation conversation) async {
    conversations[conversation.id] = conversation.copyWith(messages: const []);
  }

  @override
  Future<void> saveMessage(Message message) async {
    if (message is AssistantMessage && message.agentMetadata != null) {
      await blockAssistant?.future;
    }
    if (message is ToolResponseMessage) {
      if (failTool) throw StateError('disk full');
      await blockTool?.future;
    }
    messages[message.id] = message;
  }

  @override
  Future<List<Message>> loadMessages(String id) async =>
      messages.values.where((message) => message.conversationId == id).toList();
  @override
  Future<Conversation?> loadConversation(String id) async =>
      conversations[id]?.copyWith(messages: await loadMessages(id));
  @override
  Future<List<Conversation>> loadConversations({String? agentId}) async =>
      conversations.values.toList();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ChatState> _wait(ChatBloc bloc, bool Function(ChatState) predicate) =>
    bloc.stream.firstWhere(predicate).timeout(const Duration(seconds: 5));
Future<void> _flush() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
