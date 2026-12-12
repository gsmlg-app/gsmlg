import 'dart:async';
import 'dart:convert';

import 'package:app_agent/app_agent.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_agent_repository.dart';

void main() {
  test('managed agent resolves current Backplane URL and account at runtime',
      () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final storedConfig = const BackplaneSettings(accountId: 1).modelConfig(
        'chosen-model',
        base: const ModelConfig(
            temperature: 0.35, remoteThinkingEffort: RemoteThinkingEffort.max));
    await preferences.setString('backplane_settings',
        jsonEncode(const BackplaneSettings(accountId: 1).toJson()));
    await preferences.setString('chat_active_agent_id', 'agent-1');
    final agents = FakeAgentRepository([
      AgentDefinition(
        id: 'agent-1',
        name: 'Managed',
        config: const ModelConfig(
            managedRemoteId: 'backplane', remoteModel: 'chosen-model'),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    ]);
    final storage = _FakeChatStorageRepository();
    await storage.saveSettings(storedConfig);
    final service = _FakeBackplaneService();

    Future<ModelConfig> send() async {
      final remote = _FakeRemoteLlmRepository();
      final gemma = _FakeGemmaRepository();
      final bloc = ChatBloc(
        gemmaRepository: gemma,
        remoteRepository: remote,
        storageRepository: storage,
        agentRepository: agents,
        toolExecutor: ToolExecutor(),
        preferences: preferences,
        backplaneService: service,
        agentRunner: InProcessAgentRunner(
          ChatAgentRuntime(
            toolExecutor: ToolExecutor(),
            remoteRepository: remote,
            gemmaRepository: gemma,
            storageRepository: storage,
          ),
        ),
      );
      final streaming =
          _waitForState(bloc, (state) => state.status == ChatStatus.streaming);
      bloc.add(const ChatSendMessage(content: 'hello'));
      await streaming;
      final config = remote.lastConfig!;
      await bloc.close();
      await gemma.dispose();
      return config;
    }

    final first = await send();
    expect(first.remoteAccountId, 1);
    expect(first.remoteBaseUrl, 'https://backplane.gsmlg.net/v1');
    expect(first.temperature, 0.35);
    expect(first.remoteThinkingEffort, RemoteThinkingEffort.max);
    expect(first.managedRemoteId, 'backplane');

    await preferences.setString(
        'backplane_settings',
        jsonEncode(const BackplaneSettings(
                serviceUrl: 'http://localhost:8080/team',
                accountId: 2,
                apiType: RemoteLlmApiType.openAiChatCompletions)
            .toJson()));
    final second = await send();
    expect(second.remoteAccountId, 2);
    expect(second.remoteBaseUrl, 'http://localhost:8080/team/v1');
    expect(second.remoteApiType, RemoteLlmApiType.openAiChatCompletions);
    expect(second.remoteModel, 'chosen-model');
    expect(second.temperature, 0.35);
    expect(second.remoteThinkingEffort, RemoteThinkingEffort.max);
    expect(second.remoteUsesDummyToken, isFalse);

    service.accountMissing = true;
    final remote = _FakeRemoteLlmRepository();
    final gemma = _FakeGemmaRepository();
    final bloc = ChatBloc(
      gemmaRepository: gemma,
      remoteRepository: remote,
      storageRepository: storage,
      agentRepository: agents,
      toolExecutor: ToolExecutor(),
      preferences: preferences,
      backplaneService: service,
      agentRunner: InProcessAgentRunner(
        ChatAgentRuntime(
          toolExecutor: ToolExecutor(),
          remoteRepository: remote,
          gemmaRepository: gemma,
          storageRepository: storage,
        ),
      ),
    );
    final failed =
        _waitForState(bloc, (state) => state.status == ChatStatus.error);
    bloc.add(const ChatSendMessage(content: 'blocked'));
    await failed;
    expect(bloc.state.errorMessage, contains('Manage Service Accounts'));
    expect(remote.lastConfig, isNull);
    await bloc.close();
    await gemma.dispose();
  });
  test(
    'keeps streaming tokens attached to their original conversation',
    () async {
      final gemmaRepository = _FakeGemmaRepository();
      final storageRepository = _FakeChatStorageRepository();
      final bloc = ChatBloc(
        gemmaRepository: gemmaRepository,
        remoteRepository: _FakeRemoteLlmRepository(),
        storageRepository: storageRepository,
        agentRepository: FakeAgentRepository(),
        toolExecutor: ToolExecutor(),
        agentRunner: InProcessAgentRunner(
          ChatAgentRuntime(
            toolExecutor: ToolExecutor(),
            remoteRepository: _FakeRemoteLlmRepository(),
            gemmaRepository: gemmaRepository,
            storageRepository: storageRepository,
          ),
        ),
      );
      addTearDown(bloc.close);
      addTearDown(gemmaRepository.dispose);

      await storageRepository.saveConversation(_conversation('conversation-a'));
      await storageRepository.saveConversation(_conversation('conversation-b'));

      final loadedConversationA = _waitForState(
        bloc,
        (state) => state.conversation?.id == 'conversation-a',
      );
      bloc.add(const ChatLoadConversation(id: 'conversation-a'));
      await loadedConversationA;

      final streamingConversationA = _waitForState(
        bloc,
        (state) =>
            state.status == ChatStatus.streaming &&
            state.conversation?.id == 'conversation-a',
      );
      bloc.add(const ChatSendMessage(content: 'write something'));
      await streamingConversationA;

      final loadedConversationB = _waitForState(
        bloc,
        (state) => state.conversation?.id == 'conversation-b',
      );
      bloc.add(const ChatLoadConversation(id: 'conversation-b'));
      await loadedConversationB;
      expect(bloc.state.conversation?.id, 'conversation-b');

      gemmaRepository.emitText('generated for a');
      await _flushBloc();

      expect(bloc.state.conversation?.id, 'conversation-b');
      expect(bloc.state.conversation?.messages, isEmpty);

      final completedStream = _waitForState(
        bloc,
        (state) =>
            state.status == ChatStatus.ready &&
            state.streamingMessageId == null,
      );
      await gemmaRepository.complete();
      await completedStream;

      final conversationA = await storageRepository.loadConversation(
        'conversation-a',
      );
      final conversationB = await storageRepository.loadConversation(
        'conversation-b',
      );
      final assistant =
          conversationA!.messages.whereType<AssistantMessage>().single;

      expect(assistant.content, 'generated for a');
      expect(assistant.isStreaming, isFalse);
      expect(conversationB?.messages, isEmpty);
      expect(bloc.state.conversation?.id, 'conversation-b');
    },
  );

  test('passes current local model config to Gemma generation', () async {
    final gemmaRepository = _FakeGemmaRepository();
    final storageRepository = _FakeChatStorageRepository();
    await storageRepository.saveSettings(
      const ModelConfig(backend: GemmaBackend.cpu),
    );
    final bloc = ChatBloc(
      gemmaRepository: gemmaRepository,
      remoteRepository: _FakeRemoteLlmRepository(),
      storageRepository: storageRepository,
      agentRepository: FakeAgentRepository(),
      toolExecutor: ToolExecutor(),
      agentRunner: InProcessAgentRunner(
        ChatAgentRuntime(
          toolExecutor: ToolExecutor(),
          remoteRepository: _FakeRemoteLlmRepository(),
          gemmaRepository: gemmaRepository,
          storageRepository: storageRepository,
        ),
      ),
    );
    addTearDown(bloc.close);
    addTearDown(gemmaRepository.dispose);

    final streaming = _waitForState(
      bloc,
      (state) => state.status == ChatStatus.streaming,
    );
    bloc.add(const ChatSendMessage(content: 'use cpu'));
    await streaming;

    expect(gemmaRepository.lastConfig?.backend, GemmaBackend.cpu);

    await gemmaRepository.complete();
    await _flushBloc();
  });

  test('passes local tools for Gemma prompt-side tool parsing', () async {
    final gemmaRepository = _FakeGemmaRepository();
    final storageRepository = _FakeChatStorageRepository();
    final bloc = ChatBloc(
      gemmaRepository: gemmaRepository,
      remoteRepository: _FakeRemoteLlmRepository(),
      storageRepository: storageRepository,
      agentRepository: FakeAgentRepository(),
      toolExecutor: ToolExecutor(),
      agentRunner: InProcessAgentRunner(
        ChatAgentRuntime(
          toolExecutor: ToolExecutor(),
          remoteRepository: _FakeRemoteLlmRepository(),
          gemmaRepository: gemmaRepository,
          storageRepository: storageRepository,
        ),
      ),
    );
    addTearDown(bloc.close);
    addTearDown(gemmaRepository.dispose);

    final streaming = _waitForState(
      bloc,
      (state) => state.status == ChatStatus.streaming,
    );
    bloc.add(const ChatSendMessage(content: 'stream locally'));
    await streaming;

    expect(gemmaRepository.lastTools, isNotEmpty);
    expect(
      gemmaRepository.lastTools.map((tool) {
        final function = tool['function'];
        return function is Map<String, dynamic> ? function['name'] : null;
      }),
      contains('domain_list_zones'),
    );

    await gemmaRepository.complete();
    await _flushBloc();
  });

  test('shows remote API stream errors as assistant messages', () async {
    final gemmaRepository = _FakeGemmaRepository();
    final remoteRepository = _FakeRemoteLlmRepository();
    final storageRepository = _FakeChatStorageRepository();
    await storageRepository.saveSettings(
      const ModelConfig(
        inferenceMode: ChatInferenceMode.remote,
        remoteAccountId: ModelConfig.dummyRemoteAccountId,
        remoteBaseUrl: 'https://api.example.test/v1',
        remoteModel: 'remote-model',
      ),
    );
    final bloc = ChatBloc(
      gemmaRepository: gemmaRepository,
      remoteRepository: remoteRepository,
      storageRepository: storageRepository,
      agentRepository: FakeAgentRepository(),
      toolExecutor: ToolExecutor(),
      agentRunner: InProcessAgentRunner(
        ChatAgentRuntime(
          toolExecutor: ToolExecutor(),
          remoteRepository: remoteRepository,
          gemmaRepository: gemmaRepository,
          storageRepository: storageRepository,
        ),
      ),
    );
    addTearDown(bloc.close);
    addTearDown(gemmaRepository.dispose);
    addTearDown(remoteRepository.dispose);

    final streaming = _waitForState(
      bloc,
      (state) => state.status == ChatStatus.streaming,
    );
    bloc.add(const ChatSendMessage(content: 'hello'));
    await streaming;

    final failed = _waitForState(
      bloc,
      (state) => state.status == ChatStatus.error,
    );
    remoteRepository.emitError(const RemoteLlmException('bad api key'));
    await failed;

    expect(bloc.state.status, ChatStatus.error);
    expect(bloc.state.errorMessage, 'bad api key');

    final messages = bloc.state.messages;
    expect(messages.whereType<UserMessage>().single.content, 'hello');
    final assistant = messages.whereType<AssistantMessage>().single;
    expect(assistant.content, contains('bad api key'));
    expect(assistant.isStreaming, isFalse);

    final storedConversation = await storageRepository.loadConversation(
      assistant.conversationId,
    );
    final storedAssistant =
        storedConversation!.messages.whereType<AssistantMessage>().single;
    expect(storedAssistant.content, contains('bad api key'));
    expect(storedAssistant.isStreaming, isFalse);
  });
}

Conversation _conversation(String id) {
  return Conversation(
    id: id,
    title: id,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

Future<void> _flushBloc() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Future<ChatState> _waitForState(
  ChatBloc bloc,
  bool Function(ChatState state) matches,
) {
  return bloc.stream.firstWhere(matches).timeout(const Duration(seconds: 5));
}

class _FakeGemmaRepository extends GemmaRepository {
  final _controller = StreamController<ChatGenerationChunk>.broadcast();
  ModelConfig? lastConfig;
  List<Map<String, dynamic>> lastTools = const [];

  @override
  bool get isReady => true;

  @override
  Stream<ChatGenerationChunk> generateResponse(
    List<Message> messages, {
    List<Map<String, dynamic>> tools = const [],
    ModelConfig? config,
  }) {
    lastConfig = config;
    lastTools = tools;
    return _controller.stream;
  }

  void emitText(String text) {
    _controller.add(ChatTextChunk(text));
  }

  Future<void> complete() async {
    await _controller.close();
  }

  @override
  Future<void> dispose() async {
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}

class _FakeRemoteLlmRepository implements RemoteLlmRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  final _controller = StreamController<ChatGenerationChunk>.broadcast();
  ModelConfig? lastConfig;

  @override
  Future<bool> isReady(ModelConfig config) async => true;

  @override
  Future<List<String>> listModels(ModelConfig config) async => const [];

  @override
  Stream<ChatGenerationChunk> generateResponse(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
    String? generationId,
    LogContext? logContext,
  }) {
    lastConfig = config;
    return _controller.stream;
  }

  void emitError(Object error) {
    _controller.addError(error);
  }

  @override
  Future<void> stopGeneration({String? generationId}) async {}

  @override
  Future<void> dispose() async {
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}

class _FakeBackplaneService implements BackplaneServiceRepository {
  bool accountMissing = false;

  @override
  Future<String> tokenFor(BackplaneSettings settings) async {
    if (accountMissing || settings.accountId == null) {
      throw StateError(
          'Selected service account is missing. Manage Service Accounts.');
    }
    return 'token';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChatStorageRepository implements ChatStorageRepository {
  // This in-memory store has no legacy execution records.
  @override
  Future<void> redactLegacyOrphans() async {}

  @override
  Future<bool> updateAutomaticTitle(
          Conversation snapshot, String title) async =>
      false;

  final _conversations = <String, Conversation>{};
  final _messages = <String, List<Message>>{};
  final _agentStates = <String, String>{};
  ModelConfig _settings = ModelConfig.defaultConfig;
  String? _defaultSystemPrompt;

  @override
  Future<String?> loadAgentState(String sessionId) async =>
      _agentStates[sessionId];

  @override
  Future<void> saveAgentState(String sessionId, String stateJson) async {
    _agentStates[sessionId] = stateJson;
  }

  @override
  Future<void> deleteAgentState(String sessionId) async {
    _agentStates.remove(sessionId);
  }

  @override
  Future<List<Conversation>> loadConversations({String? agentId}) async {
    return _conversations.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  Future<Conversation?> loadConversation(String id) async {
    final conversation = _conversations[id];
    if (conversation == null) return null;
    return conversation.copyWith(messages: await loadMessages(id));
  }

  @override
  Future<void> saveConversation(Conversation conversation) async {
    _conversations[conversation.id] = conversation.copyWith(messages: const []);
  }

  @override
  Future<void> updateConversationTitle(String id, String title) async {
    final conversation = _conversations[id];
    if (conversation == null) return;
    _conversations[id] = conversation.copyWith(
      title: title,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteConversation(String id) async {
    _conversations.remove(id);
    _messages.remove(id);
  }

  @override
  Future<void> deleteAllConversations() async {
    _conversations.clear();
    _messages.clear();
  }

  @override
  Future<List<Message>> loadMessages(String conversationId) async {
    return [...?_messages[conversationId]]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  @override
  Future<void> saveMessage(Message message) async {
    final messages = _messages.putIfAbsent(message.conversationId, () => []);
    final index = messages.indexWhere((item) => item.id == message.id);
    if (index == -1) {
      messages.add(message);
    } else {
      messages[index] = message;
    }
  }

  @override
  Future<void> updateMessageContent(String id, String content) async {
    for (final messages in _messages.values) {
      final index = messages.indexWhere((message) => message.id == id);
      if (index == -1) continue;
      final message = messages[index];
      messages[index] = switch (message) {
        final UserMessage user => user.copyWith(content: content),
        final AssistantMessage assistant => assistant.copyWith(
            content: content,
          ),
        final SystemMessage system => system.copyWith(content: content),
        final ToolResponseMessage tool => tool.copyWith(content: content),
      };
      return;
    }
  }

  @override
  Future<void> deleteMessage(String id) async {
    for (final messages in _messages.values) {
      messages.removeWhere((message) => message.id == id);
    }
  }

  @override
  Future<void> clearConversationMessages(String conversationId) async {
    _messages.remove(conversationId);
  }

  @override
  Future<ModelConfig> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(ModelConfig config) async {
    _settings = config;
  }

  @override
  Future<String?> loadDefaultSystemPrompt() async => _defaultSystemPrompt;

  @override
  Future<void> saveDefaultSystemPrompt(String? prompt) async {
    _defaultSystemPrompt = prompt;
  }
}
