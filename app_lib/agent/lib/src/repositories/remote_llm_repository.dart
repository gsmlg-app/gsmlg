import 'dart:async';
import 'dart:convert';

import 'package:anthropic_compatible/anthropic_compatible.dart' as anthropic;
import 'package:app_logging/app_logging.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:http/http.dart' as http;
import 'package:openai_compatible/openai_compatible.dart' as openai;

import '../models/agent_metadata.dart';
import '../models/inference.dart';
import '../models/message.dart';
import '../models/model_config.dart';
import '../services/secret_reader.dart';

/// Repository for remote LLM APIs.
class RemoteLlmRepository {
  /// Pass [secrets]; [vault] is a main-isolate convenience wrapped in
  /// [VaultSecretReader].
  RemoteLlmRepository({
    SecretReader? secrets,
    VaultRepository? vault,
    http.Client? client,
    this.backendToken,
  }) : _secrets =
           secrets ??
           VaultSecretReader(
             vault ?? (throw ArgumentError('secrets or vault is required')),
           ),
       _client = LoggingHttpClient(client ?? http.Client()),
       _ownsClient = client == null;

  /// Only for a managed model, scoped to its exact endpoint and identity.
  final Future<String> Function(String apiBaseUrl, String accountId)?
  backendToken;
  final SecretReader _secrets;
  final http.Client _client;
  final bool _ownsClient;
  final Map<Object, Completer<void>> _generationAborts = {};
  final _responseObservers = <String, Future<void> Function(String)>{};
  bool _disposed = false;

  static const _accountKeyPrefix = 'service_account_';

  /// Vault key holding the API key of remote LLM account [accountId].
  static String accountSecretKey(int accountId) =>
      '$_accountKeyPrefix$accountId';

  /// Log category for traffic to [config]'s endpoint: `llm:<host>`, or
  /// `llm:<provider>` when the base url has no host.
  static String llmCategory(ModelConfig config) {
    final host = Uri.tryParse(config.remoteBaseUrl.trim())?.host ?? '';
    return host.isEmpty
        ? 'llm:${config.remoteProvider.name}'
        : 'llm:${host.toLowerCase()}';
  }

  /// Attaches capture metadata for [config] to [request].
  void _tag(
    http.BaseRequest request,
    ModelConfig config, {
    LogContext? context,
  }) {
    if (config.backendAccountId != null) request.followRedirects = false;
    final customHeader = config.remoteAuthType == RemoteAuthType.customHeader
        ? config.remoteAuthHeaderName?.trim()
        : null;
    HttpCaptureTag.tag(
      request,
      category: llmCategory(config),
      apiType: config.remoteApiType.name,
      context: context,
      secretHeaders: {
        if (customHeader != null && customHeader.isNotEmpty) customHeader,
      },
    );
  }

  /// Whether the configured account has an API key in secure storage.
  Future<bool> isReady(ModelConfig config) async {
    if (config.backendAccountId != null) {
      try {
        return (await _apiKeyFor(config)).isNotEmpty;
      } catch (_) {
        return false;
      }
    }
    if (config.remoteUsesDummyToken && config.remoteBaseUrl.trim().isNotEmpty) {
      return true;
    }
    final accountId = config.remoteAccountId;
    if (accountId == null) return false;
    final apiKey = await _secrets.read(_vaultKey(accountId));
    return apiKey != null && apiKey.trim().isNotEmpty;
  }

  Future<List<String>> listModels(ModelConfig config) async {
    final apiKey = await _apiKeyFor(config);
    final headers = _listModelsHeaders(config, apiKey);
    final request = http.Request('GET', _modelsUri(config.remoteBaseUrl))
      ..headers.addAll(headers);
    _tag(request, config);
    final response = await http.Response.fromStream(
      await _client.send(request),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RemoteLlmException(
        'Failed to load models (${response.statusCode}): '
        '${_shortenErrorBody(response.body)}',
      );
    }

    final decoded = jsonDecode(response.body);
    final rawModels = decoded is Map<String, dynamic>
        ? decoded['data']
        : decoded;
    if (rawModels is! List) {
      throw const RemoteLlmException('Models response did not contain a list.');
    }

    final models = <String>[];
    for (final item in rawModels) {
      final id = switch (item) {
        {'id': final String id} => id,
        final String id => id,
        _ => null,
      };
      if (id != null && id.trim().isNotEmpty) {
        models.add(id.trim());
      }
    }
    models.sort();
    return models;
  }

  Stream<ChatGenerationChunk> generateTrackedResponse(
    List<Message> messages,
    ModelConfig config, {
    required List<Map<String, dynamic>> tools,
    required String generationId,
    required LogContext logContext,
    required Future<void> Function(String) onResponseId,
  }) async* {
    if (_responseObservers.containsKey(generationId)) {
      throw StateError('Duplicate generation id');
    }
    _responseObservers[generationId] = onResponseId;
    try {
      yield* generateResponse(
        messages,
        config,
        tools: tools,
        generationId: generationId,
        logContext: logContext,
      );
    } finally {
      _responseObservers.remove(generationId);
    }
  }

  /// A saved Responses operation is retrieved using only its original endpoint
  /// and account. No request with a generation side effect is issued here.
  Stream<ChatGenerationChunk> retrieveResponse(
    ModelConfig config,
    String id, {
    required String generationId,
  }) async* {
    if (!config.retainProviderResponse ||
        config.remoteApiType != RemoteLlmApiType.openAiResponses ||
        !RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(id)) {
      throw StateError('Provider response is unavailable for retrieval');
    }
    final endpoint = _generationUri(config);
    final uri = endpoint.replace(
      pathSegments: [...endpoint.pathSegments.where((s) => s.isNotEmpty), id],
    );
    final headers = _generationHeaders(
      config.copyWith(remoteStreamingEnabled: false),
      await _apiKeyFor(config),
    );
    final abort = Completer<void>();
    if (_generationAborts.containsKey(generationId)) {
      throw StateError('Duplicate generation id');
    }
    _generationAborts[generationId] = abort;
    try {
      for (var attempt = 0; attempt < 6; attempt++) {
        final request = http.AbortableRequest(
          'GET',
          uri,
          abortTrigger: abort.future,
        )..headers.addAll(headers);
        _tag(request, config);
        final response = await _client.send(request);
        final body = await response.stream.bytesToString();
        if (response.statusCode != 200) {
          throw RemoteLlmException(
            'Provider response lookup failed (HTTP ${response.statusCode})',
            statusCode: response.statusCode,
          );
        }
        final result = jsonDecode(body) as Map;
        if (result['id'] != id) {
          throw StateError('Provider returned a different response');
        }
        if (result['status'] == 'completed') {
          yield* Stream.fromIterable(_chunksFromResponsesResponse(body));
          return;
        }
        if (!['queued', 'in_progress'].contains(result['status'])) {
          throw StateError(
            'Provider response $id has status ${result['status']}',
          );
        }
        await Future.any([
          Future<void>.delayed(const Duration(seconds: 1)),
          abort.future,
        ]);
        if (abort.isCompleted) return;
      }
      throw StateError(
        'Provider response $id remains pending; inspect its status before retrying.',
      );
    } finally {
      _generationAborts.remove(generationId);
    }
  }

  Stream<ChatGenerationChunk> generateResponse(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
    String? generationId,
    LogContext? logContext,
  }) async* {
    if (_disposed) throw StateError('RemoteLlmRepository is disposed.');
    final key = generationId ?? Object();
    if (_generationAborts.containsKey(key)) {
      throw StateError('Generation $generationId is already running.');
    }
    final abort = Completer<void>();
    _generationAborts[key] = abort;
    try {
      final apiType = config.remoteApiType;
      final apiKey = await _apiKeyFor(config);
      final request =
          http.AbortableRequest(
              'POST',
              _generationUri(config),
              abortTrigger: abort.future,
            )
            ..headers.addAll(_generationHeaders(config, apiKey))
            ..body = jsonEncode(_requestBody(messages, config, tools: tools));
      _tag(request, config, context: logContext);

      final response = await _client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response.stream.bytesToString();
        throw RemoteLlmException(
          'Remote LLM request failed (${response.statusCode}): '
          '${_shortenErrorBody(body)}',
          statusCode: response.statusCode,
        );
      }

      if (!config.remoteStreamingEnabled) {
        final body = await response.stream.bytesToString();
        if (apiType == RemoteLlmApiType.openAiResponses &&
            generationId != null &&
            _responseObservers.containsKey(generationId)) {
          final id = (jsonDecode(body) as Map)['id'];
          if (id is String) await _responseObservers[generationId]!(id);
        }
        final chunks = switch (apiType) {
          RemoteLlmApiType.openAiChatCompletions =>
            _chunksFromNonStreamingResponse(body),
          RemoteLlmApiType.openAiResponses => _chunksFromResponsesResponse(
            body,
          ),
          RemoteLlmApiType.anthropicMessages => _chunksFromAnthropicResponse(
            body,
          ),
        };
        for (final chunk in chunks) {
          yield chunk;
        }
        return;
      }

      // Filter a requested abort before delegating to nested async* parsers:
      // their cancellation futures otherwise propagate the transport error.
      final responseStream = http.ByteStream(
        response.stream.handleError(
          (Object _) {},
          test: (error) =>
              error is http.RequestAbortedException && abort.isCompleted,
        ),
      );

      switch (apiType) {
        case RemoteLlmApiType.openAiResponses:
          yield* _chunksFromStreamingResponses(
            responseStream,
            _responseObservers[generationId],
          );
          return;
        case RemoteLlmApiType.anthropicMessages:
          yield* _chunksFromStreamingAnthropic(responseStream);
          return;
        case RemoteLlmApiType.openAiChatCompletions:
          break;
      }

      final toolCallBuffers = <int, _RemoteToolCallBuffer>{};
      final thinkTagParser = _ThinkTagParser();
      await for (final line
          in responseStream
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;

        final data = trimmed.substring(5).trim();
        if (data == '[DONE]') {
          for (final chunk in thinkTagParser.close()) {
            yield chunk;
          }
          for (final toolCall in _toolCallChunksFromBuffers(toolCallBuffers)) {
            yield toolCall;
          }
          return;
        }

        final decoded = jsonDecode(data);
        if (decoded is! Map<String, dynamic>) continue;

        if (config.backendAccountId != null && decoded['error'] != null) {
          throw const RemoteLlmException('GSMLG Backend stream failed.');
        }
        final choices = decoded['choices'];
        if (choices is! List || choices.isEmpty) continue;
        final first = choices.first;
        if (first is! Map<String, dynamic>) continue;

        final finishReason = _stringValue(first['finish_reason']);
        final delta = first['delta'];
        if (delta is Map<String, dynamic>) {
          _collectToolCallDeltas(toolCallBuffers, delta['tool_calls']);
          _collectLegacyFunctionCallDelta(
            toolCallBuffers,
            delta['function_call'],
          );

          final text = _contentString(delta['content']);
          if (text != null && text.isNotEmpty) {
            for (final chunk in thinkTagParser.add(text)) {
              yield chunk;
            }
          }

          final thinking =
              _stringValue(delta['reasoning_content']) ??
              _stringValue(delta['reasoning']);
          if (thinking != null && thinking.isNotEmpty) {
            yield ChatThinkingChunk(thinking);
          }
        }

        // The managed gateway commits a turn at [DONE]. Never dispatch a tool
        // from a turn that may still terminate with an error or early EOF.
        if (config.backendAccountId == null &&
            (finishReason == 'tool_calls' || finishReason == 'function_call')) {
          for (final chunk in thinkTagParser.close()) {
            yield chunk;
          }
          for (final toolCall in _toolCallChunksFromBuffers(toolCallBuffers)) {
            yield toolCall;
          }
          return;
        }
      }
      if (config.backendAccountId != null && !abort.isCompleted) {
        throw const RemoteLlmException('GSMLG Backend stream ended early.');
      }
    } on http.RequestAbortedException {
      // A requested stop is normal completion, including when subscription
      // cancellation races with the HTTP abort. Preserve unsolicited aborts.
      if (!abort.isCompleted) rethrow;
    } finally {
      if (identical(_generationAborts[key], abort)) {
        _generationAborts.remove(key);
      }
    }
  }

  /// Aborts one request, or all requests when [generationId] is omitted.
  ///
  /// The shared client stays open so other generations and model discovery can
  /// continue. Call this before awaiting cancellation of the generation stream.
  Future<void> stopGeneration({String? generationId}) async {
    final aborts = generationId == null
        ? _generationAborts.values.toList()
        : [?_generationAborts[generationId]];
    for (final abort in aborts) {
      if (!abort.isCompleted) abort.complete();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await stopGeneration();
    if (_ownsClient) _client.close();
  }

  Future<String> _apiKeyFor(ModelConfig config) async {
    final account = config.backendAccountId;
    if (account != null) {
      final token = backendToken;
      if (account.isEmpty ||
          token == null ||
          config.remoteAccountId != null ||
          config.remoteAuthType != RemoteAuthType.bearerToken ||
          config.remoteApiType != RemoteLlmApiType.openAiChatCompletions) {
        throw const RemoteLlmException('Invalid GSMLG Backend model.');
      }
      return token(config.remoteBaseUrl, account);
    }
    if (config.remoteUsesDummyToken) {
      return 'dummy';
    }

    final accountId = config.remoteAccountId;
    if (accountId == null) {
      throw const RemoteLlmException('Select a remote LLM account first.');
    }

    final apiKey = await _secrets.read(_vaultKey(accountId));
    if (apiKey == null || apiKey.trim().isEmpty) {
      throw const RemoteLlmException(
        'The selected remote LLM account is missing an API key.',
      );
    }
    return apiKey.trim();
  }

  Uri _generationUri(ModelConfig config) {
    final baseUrl = Uri.parse(config.remoteBaseUrl.trim());
    return switch (config.remoteApiType) {
      RemoteLlmApiType.openAiChatCompletions =>
        openai.OpenAiCompatibleApiType.chatCompletions.endpoint(baseUrl),
      RemoteLlmApiType.openAiResponses =>
        openai.OpenAiCompatibleApiType.responses.endpoint(baseUrl),
      RemoteLlmApiType.anthropicMessages =>
        anthropic.AnthropicMessagesApi.endpoint(baseUrl),
    };
  }

  Map<String, String> _generationHeaders(ModelConfig config, String apiKey) {
    final headers = config.remoteApiType == RemoteLlmApiType.anthropicMessages
        ? anthropic.AnthropicMessagesApi.headers(
            apiKey: apiKey,
            stream: config.remoteStreamingEnabled,
          )
        : {
            'Content-Type': 'application/json; charset=utf-8',
            'Accept': config.remoteStreamingEnabled
                ? 'text/event-stream'
                : 'application/json',
          };
    _replaceAuthHeaders(headers, _authHeaders(config, apiKey));
    return headers;
  }

  Map<String, String> _listModelsHeaders(ModelConfig config, String apiKey) {
    final headers = config.remoteApiType == RemoteLlmApiType.anthropicMessages
        ? anthropic.AnthropicMessagesApi.headers(apiKey: apiKey, stream: false)
        : {'Accept': 'application/json'};
    _replaceAuthHeaders(headers, _authHeaders(config, apiKey));
    return headers;
  }

  void _replaceAuthHeaders(
    Map<String, String> headers,
    Map<String, String> authHeaders,
  ) {
    headers.remove('Authorization');
    headers.remove('x-api-key');
    headers.addAll(authHeaders);
  }

  Map<String, String> _authHeaders(ModelConfig config, String apiKey) {
    return switch (_effectiveAuthType(config)) {
      RemoteAuthType.providerDefault => throw StateError(
        'Provider default auth must be resolved before building headers.',
      ),
      RemoteAuthType.bearerToken => {'Authorization': 'Bearer $apiKey'},
      RemoteAuthType.xApiKey => {'x-api-key': apiKey},
      RemoteAuthType.customHeader => {_customAuthHeaderName(config): apiKey},
    };
  }

  RemoteAuthType _effectiveAuthType(ModelConfig config) {
    if (config.remoteAuthType != RemoteAuthType.providerDefault) {
      return config.remoteAuthType;
    }
    return config.remoteApiType == RemoteLlmApiType.anthropicMessages
        ? RemoteAuthType.xApiKey
        : RemoteAuthType.bearerToken;
  }

  String _customAuthHeaderName(ModelConfig config) {
    final headerName = config.remoteAuthHeaderName?.trim();
    if (headerName == null || headerName.isEmpty) {
      throw const RemoteLlmException(
        'Remote custom auth header name is required.',
      );
    }
    return headerName;
  }

  Map<String, dynamic> _requestBody(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
  }) {
    return switch (config.remoteApiType) {
      RemoteLlmApiType.openAiChatCompletions => _chatCompletionsRequestBody(
        messages,
        config,
        tools: tools,
      ),
      RemoteLlmApiType.openAiResponses => _responsesRequestBody(
        messages,
        config,
        tools: tools,
      ),
      RemoteLlmApiType.anthropicMessages => _anthropicMessagesRequestBody(
        messages,
        config,
        tools: tools,
      ),
    };
  }

  Map<String, dynamic> _chatCompletionsRequestBody(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
  }) {
    final extra = <String, dynamic>{
      if (config.backendAccountId != null && config.remoteStreamingEnabled)
        'stream_options': {'include_usage': true},
      (config.remoteProvider == RemoteLlmProvider.openAi
              ? 'max_completion_tokens'
              : 'max_tokens'):
          config.maxTokens,
    };
    if (config.remoteProvider == RemoteLlmProvider.deepSeek) {
      final effort = config.remoteThinkingEffort.deepSeekReasoningEffort;
      extra['thinking'] = {'type': effort == null ? 'disabled' : 'enabled'};
      if (effort != null) {
        extra['reasoning_effort'] = effort;
      }
    }
    final request = openai.OpenAiChatCompletionsRequest(
      model: config.remoteModel.trim(),
      messages: _toOpenAiMessages(messages),
      stream: config.remoteStreamingEnabled,
      temperature: config.temperature,
      tools: tools,
      extra: extra,
    ).toJson();
    if (!_supportsRemoteSamplingParameters(config) ||
        extra.containsKey('reasoning_effort')) {
      request.remove('temperature');
    }
    return request;
  }

  Map<String, dynamic> _responsesRequestBody(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
  }) {
    final request = openai.OpenAiResponsesRequest(
      model: config.remoteModel.trim(),
      input: _toOpenAiMessages(messages, responsesFormat: true),
      stream: config.remoteStreamingEnabled,
      temperature: config.temperature,
      store: config.retainProviderResponse,
      extra: {'max_output_tokens': config.maxTokens},
      tools: openai.OpenAiResponsesTool.fromChatCompletionsTools(tools),
    ).toJson();
    if (!_supportsRemoteSamplingParameters(config)) {
      request.remove('temperature');
    }
    return request;
  }

  Map<String, dynamic> _anthropicMessagesRequestBody(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
  }) {
    final payload = _toAnthropicMessages(messages);
    return anthropic.AnthropicMessagesRequest(
      model: config.remoteModel.trim(),
      maxTokens: config.maxTokens,
      messages: payload.messages,
      stream: config.remoteStreamingEnabled,
      temperature: _supportsRemoteSamplingParameters(config)
          ? config.temperature
          : null,
      system: payload.system,
      tools: anthropic.AnthropicTool.fromOpenAiTools(tools),
    ).toJson();
  }

  bool _supportsRemoteSamplingParameters(ModelConfig config) {
    return config.remoteProvider == RemoteLlmProvider.openAiCompatible;
  }

  List<openai.OpenAiMessage> _toOpenAiMessages(
    List<Message> messages, {
    bool responsesFormat = false,
  }) {
    final result = <openai.OpenAiMessage>[];
    for (final message in messages) {
      if (message is AssistantMessage && message.isStreaming) continue;

      if (message is SystemMessage) {
        result.add(
          openai.OpenAiMessage(role: 'system', content: message.content),
        );
      } else if (message is UserMessage) {
        final images = message.inlineImages;
        if (images.isEmpty) {
          result.add(
            openai.OpenAiMessage(
              role: 'user',
              content: message.contentWithAttachments(),
            ),
          );
        } else {
          final text = message.contentWithAttachments(includeImages: false);
          final parts = <Map<String, dynamic>>[
            if (text.isNotEmpty)
              {'type': responsesFormat ? 'input_text' : 'text', 'text': text},
            for (final img in images)
              if (responsesFormat)
                {
                  'type': 'input_image',
                  'image_url':
                      'data:${img.mimeType};base64,${base64Encode(img.bytes)}',
                }
              else
                {
                  'type': 'image_url',
                  'image_url': {
                    'url':
                        'data:${img.mimeType};base64,${base64Encode(img.bytes)}',
                  },
                },
          ];
          result.add(openai.OpenAiMessage(role: 'user', content: parts));
        }
      } else if (message is AssistantMessage) {
        final meta = message.agentMetadata != null
            ? AgentMessageMetadata.decode(message.agentMetadata)
            : null;

        List<Map<String, dynamic>>? toolCalls;
        if (meta != null && meta.toolCalls.isNotEmpty) {
          toolCalls = meta.toolCalls.map((tc) {
            final id = tc['id'] as String? ?? '';
            final name = tc['name'] as String? ?? '';
            final rawArgs = tc['arguments'];
            final args = rawArgs is String
                ? rawArgs
                : jsonEncode(rawArgs ?? const <String, dynamic>{});
            return {
              'id': id,
              'type': 'function',
              'function': {'name': name, 'arguments': args},
            };
          }).toList();
        }

        final content = message.content.trim().isNotEmpty
            ? message.content
            : null;

        if (content != null || (toolCalls != null && toolCalls.isNotEmpty)) {
          result.add(
            openai.OpenAiMessage(
              role: 'assistant',
              content: content,
              toolCalls: toolCalls,
            ),
          );
        }
      } else if (message is ToolResponseMessage) {
        final callId = message.toolCallId;
        if (callId == null || callId.isEmpty) continue;
        result.add(
          openai.OpenAiMessage(
            role: 'tool',
            toolCallId: callId,
            name: message.toolName,
            content: message.content,
          ),
        );
      }
    }
    return _sanitizeOpenAiMessages(result);
  }

  /// Ensures every `tool` message matches a `tool_call` ID in the immediately
  /// preceding `assistant` message, and strips unmatched `tool_calls` so
  /// OpenAI Chat Completions and Responses APIs never reject orphaned items.
  List<openai.OpenAiMessage> _sanitizeOpenAiMessages(
    List<openai.OpenAiMessage> messages,
  ) {
    final sanitized = <openai.OpenAiMessage>[];
    var i = 0;
    while (i < messages.length) {
      final msg = messages[i];
      if (msg.role == 'tool') {
        // Orphaned tool result with no preceding assistant tool call.
        i++;
        continue;
      }
      if (msg.role == 'assistant' &&
          msg.toolCalls != null &&
          msg.toolCalls!.isNotEmpty) {
        final declaredIds = <String>{
          for (final tc in msg.toolCalls!)
            if ((tc['id'] as String? ?? '').isNotEmpty) tc['id'] as String,
        };
        final matchedTools = <openai.OpenAiMessage>[];
        final matchedIds = <String>{};
        var j = i + 1;
        while (j < messages.length && messages[j].role == 'tool') {
          final callId = messages[j].toolCallId;
          if (callId != null &&
              declaredIds.contains(callId) &&
              matchedIds.add(callId)) {
            matchedTools.add(messages[j]);
          }
          j++;
        }
        final pairedCalls = msg.toolCalls!
            .where((tc) => matchedIds.contains(tc['id'] as String?))
            .toList();
        if (pairedCalls.isNotEmpty) {
          sanitized.add(
            openai.OpenAiMessage(
              role: 'assistant',
              content: msg.content,
              toolCalls: pairedCalls,
            ),
          );
          sanitized.addAll(matchedTools);
        } else if (msg.content != null) {
          sanitized.add(
            openai.OpenAiMessage(role: 'assistant', content: msg.content),
          );
        }
        i = j;
        continue;
      }
      sanitized.add(msg);
      i++;
    }
    return sanitized;
  }

  _AnthropicMessagePayload _toAnthropicMessages(List<Message> messages) {
    final system = StringBuffer();
    final result = <anthropic.AnthropicMessage>[];

    void appendUserContent(Object content) {
      if (result.isNotEmpty && result.last.role == 'user') {
        final last = result.removeLast();
        final blocks = <dynamic>[];
        if (last.content is List) {
          blocks.addAll(last.content as List);
        } else {
          blocks.add(
            anthropic.AnthropicContentBlock.text(last.content.toString()),
          );
        }
        if (content is List) {
          blocks.addAll(content);
        } else if (content is anthropic.AnthropicContentBlock) {
          blocks.add(content);
        } else {
          blocks.add(anthropic.AnthropicContentBlock.text(content.toString()));
        }
        result.add(anthropic.AnthropicMessage(role: 'user', content: blocks));
      } else {
        result.add(
          anthropic.AnthropicMessage(
            role: 'user',
            content: content is anthropic.AnthropicContentBlock
                ? [content]
                : content,
          ),
        );
      }
    }

    for (final message in messages) {
      if (message is AssistantMessage && message.isStreaming) continue;
      switch (message) {
        case SystemMessage():
          if (system.isNotEmpty) system.write('\n\n');
          system.write(message.content);
        case UserMessage():
          final images = message.inlineImages;
          if (images.isEmpty) {
            appendUserContent(message.contentWithAttachments());
          } else {
            final text = message.contentWithAttachments(includeImages: false);
            appendUserContent([
              for (final img in images)
                <String, dynamic>{
                  'type': 'image',
                  'source': {
                    'type': 'base64',
                    'media_type': img.mimeType,
                    'data': base64Encode(img.bytes),
                  },
                },
              if (text.isNotEmpty) anthropic.AnthropicContentBlock.text(text),
            ]);
          }
        case AssistantMessage():
          final meta = message.agentMetadata != null
              ? AgentMessageMetadata.decode(message.agentMetadata)
              : null;
          final toolCalls = meta?.toolCalls ?? const [];

          if (toolCalls.isNotEmpty) {
            final blocks = <anthropic.AnthropicContentBlock>[];
            final text = message.content.trim();
            if (text.isNotEmpty) {
              blocks.add(anthropic.AnthropicContentBlock.text(text));
            }
            for (final tc in toolCalls) {
              final id = tc['id'] as String? ?? '';
              final name = tc['name'] as String? ?? '';
              final rawArgs = tc['arguments'];
              Map<String, dynamic> input;
              if (rawArgs is Map<String, dynamic>) {
                input = rawArgs;
              } else if (rawArgs is String && rawArgs.trim().isNotEmpty) {
                try {
                  final decoded = jsonDecode(rawArgs);
                  input = decoded is Map<String, dynamic>
                      ? decoded
                      : {'value': decoded};
                } catch (_) {
                  input = {'raw': rawArgs};
                }
              } else {
                input = const {};
              }
              blocks.add(
                anthropic.AnthropicContentBlock.toolUse(
                  id: id,
                  name: name,
                  input: input,
                ),
              );
            }
            result.add(
              anthropic.AnthropicMessage(role: 'assistant', content: blocks),
            );
          } else {
            final text = message.content.trim();
            if (text.isNotEmpty) {
              result.add(
                anthropic.AnthropicMessage(
                  role: 'assistant',
                  content: message.content,
                ),
              );
            }
          }
        case ToolResponseMessage():
          final callId = message.toolCallId;
          if (callId == null || callId.isEmpty) continue;
          if (!_previousAnthropicAssistantHasToolUse(result, callId)) continue;
          final block = anthropic.AnthropicContentBlock.toolResult(
            toolUseId: callId,
            content: message.content,
            isError: message.isError ? true : null,
          );
          appendUserContent(block);
      }
    }
    return _AnthropicMessagePayload(
      system: system.isEmpty ? null : system.toString(),
      messages: result,
    );
  }

  bool _previousAnthropicAssistantHasToolUse(
    List<anthropic.AnthropicMessage> result,
    String callId,
  ) {
    for (var i = result.length - 1; i >= 0; i--) {
      final msg = result[i];
      if (msg.role == 'assistant') {
        final content = msg.content;
        if (content is List) {
          for (final block in content) {
            if (block is anthropic.AnthropicToolUseBlock &&
                block.id == callId) {
              return true;
            }
          }
        }
        return false;
      }
      if (msg.role == 'user') {
        // Still within the same merged tool_result user turn; keep looking back
        // at the preceding assistant message.
        continue;
      }
      return false;
    }
    return false;
  }

  Uri _modelsUri(String baseUrl) {
    final uri = Uri.parse(baseUrl.trim());
    final normalizedPath = uri.path.endsWith('/models')
        ? uri.path
        : '${_trimTrailingSlash(uri.path)}/models';
    return uri.replace(path: normalizedPath);
  }

  List<ChatGenerationChunk> _chunksFromNonStreamingResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return const [];
    final first = choices.first;
    if (first is! Map<String, dynamic>) return const [];
    final message = first['message'];
    if (message is! Map<String, dynamic>) return const [];

    final chunks = <ChatGenerationChunk>[];
    final thinking =
        _stringValue(message['reasoning_content']) ??
        _stringValue(message['reasoning']);
    if (thinking != null && thinking.isNotEmpty) {
      chunks.add(ChatThinkingChunk(thinking));
    }

    final content = _contentString(message['content']);
    if (content != null && content.isNotEmpty) {
      chunks.addAll(_ThinkTagParser.parse(content));
    }

    final buffers = <int, _RemoteToolCallBuffer>{};
    _collectToolCallDeltas(buffers, message['tool_calls']);
    _collectLegacyFunctionCallDelta(buffers, message['function_call']);
    chunks.addAll(_toolCallChunksFromBuffers(buffers));

    return chunks;
  }

  List<ChatGenerationChunk> _chunksFromResponsesResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];

    final error = decoded['error'];
    if (error is Map<String, dynamic>) {
      final message = _stringValue(error['message']);
      if (message != null && message.isNotEmpty) {
        throw RemoteLlmException(message);
      }
    }

    final chunks = <ChatGenerationChunk>[];
    final output = decoded['output'];
    if (output is List) {
      for (final item in output) {
        if (item is! Map<String, dynamic>) continue;
        switch (_stringValue(item['type'])) {
          case 'message':
            final content = _contentString(item['content']);
            if (content != null && content.isNotEmpty) {
              chunks.addAll(_ThinkTagParser.parse(content));
            }
          case 'function_call':
            final toolCall = _toolCallChunkFromResponsesItem(item);
            if (toolCall != null) chunks.add(toolCall);
          case 'reasoning':
            final summary = _contentString(item['summary']);
            if (summary != null && summary.isNotEmpty) {
              chunks.add(ChatThinkingChunk(summary));
            }
        }
      }
    }

    if (chunks.isEmpty) {
      final outputText = _stringValue(decoded['output_text']);
      if (outputText != null && outputText.isNotEmpty) {
        chunks.addAll(_ThinkTagParser.parse(outputText));
      }
    }

    return chunks;
  }

  List<ChatGenerationChunk> _chunksFromAnthropicResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];

    final error = decoded['error'];
    if (error is Map<String, dynamic>) {
      final message = _stringValue(error['message']);
      if (message != null && message.isNotEmpty) {
        throw RemoteLlmException(message);
      }
    }

    final chunks = <ChatGenerationChunk>[];
    final content = decoded['content'];
    if (content is! List) return chunks;

    for (final item in content) {
      if (item is! Map<String, dynamic>) continue;
      switch (_stringValue(item['type'])) {
        case 'text':
          final text = _stringValue(item['text']);
          if (text != null && text.isNotEmpty) {
            chunks.addAll(_ThinkTagParser.parse(text));
          }
        case 'thinking':
          final thinking =
              _stringValue(item['thinking']) ?? _stringValue(item['text']);
          if (thinking != null && thinking.isNotEmpty) {
            chunks.add(ChatThinkingChunk(thinking));
          }
        case 'tool_use':
          final name = _stringValue(item['name'])?.trim();
          if (name == null || name.isEmpty) continue;
          final input = item['input'];
          final id = _stringValue(item['id']);
          chunks.add(
            ChatFunctionCallChunk(
              name: name,
              args: input is Map<String, dynamic> ? input : const {},
              id: id,
            ),
          );
      }
    }

    return chunks;
  }

  Stream<ChatGenerationChunk> _chunksFromStreamingResponses(
    Stream<List<int>> stream,
    Future<void> Function(String)? onId,
  ) async* {
    final toolCallBuffers = <int, _RemoteToolCallBuffer>{};
    final thinkTagParser = _ThinkTagParser();

    await for (final line
        in stream.transform(utf8.decoder).transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;

      final data = trimmed.substring(5).trim();
      if (data == '[DONE]') {
        for (final chunk in thinkTagParser.close()) {
          yield chunk;
        }
        for (final toolCall in _toolCallChunksFromBuffers(toolCallBuffers)) {
          yield toolCall;
        }
        return;
      }

      final decoded = jsonDecode(data);
      if (decoded is! Map<String, dynamic>) continue;

      switch (_stringValue(decoded['type'])) {
        case 'response.created':
          final id = decoded['response']?['id'];
          if (id is String) await onId?.call(id);
        case 'response.output_text.delta':
          final text = _stringValue(decoded['delta']);
          if (text != null && text.isNotEmpty) {
            for (final chunk in thinkTagParser.add(text)) {
              yield chunk;
            }
          }
        case 'response.reasoning_summary_text.delta':
          final thinking = _stringValue(decoded['delta']);
          if (thinking != null && thinking.isNotEmpty) {
            yield ChatThinkingChunk(thinking);
          }
        case 'response.output_item.added':
        case 'response.output_item.done':
          final item = decoded['item'];
          if (item is Map<String, dynamic>) {
            _collectResponsesToolCallItem(
              toolCallBuffers,
              item,
              outputIndex: _intValue(decoded['output_index']),
            );
          }
        case 'response.function_call_arguments.delta':
          final index = _intValue(decoded['output_index']) ?? 0;
          final buffer = toolCallBuffers.putIfAbsent(
            index,
            _RemoteToolCallBuffer.new,
          );
          final delta = _stringValue(decoded['delta']);
          if (delta != null) buffer.arguments.write(delta);
        case 'response.function_call_arguments.done':
          final index = _intValue(decoded['output_index']) ?? 0;
          final buffer = toolCallBuffers.putIfAbsent(
            index,
            _RemoteToolCallBuffer.new,
          );
          final name = _stringValue(decoded['name']);
          if (name != null && name.isNotEmpty) buffer.name = name;
          final arguments = _stringValue(decoded['arguments']);
          if (arguments != null) {
            buffer.arguments
              ..clear()
              ..write(arguments);
          }
        case 'response.completed':
          for (final chunk in thinkTagParser.close()) {
            yield chunk;
          }
          for (final toolCall in _toolCallChunksFromBuffers(toolCallBuffers)) {
            yield toolCall;
          }
          return;
        case 'response.failed':
          final response = decoded['response'];
          final error = response is Map<String, dynamic>
              ? response['error']
              : decoded['error'];
          if (error is Map<String, dynamic>) {
            final message = _stringValue(error['message']);
            if (message != null && message.isNotEmpty) {
              throw RemoteLlmException(message);
            }
          }
          throw const RemoteLlmException('OpenAI Responses request failed.');
        case 'error':
          final errorObj = decoded['error'];
          final message =
              _stringValue(decoded['message']) ??
              (errorObj is Map<String, dynamic>
                  ? _stringValue(errorObj['message'])
                  : _stringValue(errorObj));
          throw RemoteLlmException(
            message == null || message.isEmpty
                ? 'OpenAI Responses stream failed.'
                : message,
          );
      }
    }

    for (final chunk in thinkTagParser.close()) {
      yield chunk;
    }
    for (final toolCall in _toolCallChunksFromBuffers(toolCallBuffers)) {
      yield toolCall;
    }
  }

  Stream<ChatGenerationChunk> _chunksFromStreamingAnthropic(
    Stream<List<int>> stream,
  ) async* {
    final toolCallBuffers = <int, _AnthropicToolCallBuffer>{};
    final thinkTagParser = _ThinkTagParser();

    await for (final line
        in stream.transform(utf8.decoder).transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;

      final data = trimmed.substring(5).trim();
      if (data == '[DONE]') {
        for (final chunk in thinkTagParser.close()) {
          yield chunk;
        }
        for (final toolCall in _toolCallChunksFromAnthropicBuffers(
          toolCallBuffers,
        )) {
          yield toolCall;
        }
        return;
      }

      final decoded = jsonDecode(data);
      if (decoded is! Map<String, dynamic>) continue;

      switch (_stringValue(decoded['type'])) {
        case 'content_block_start':
          final contentBlock = decoded['content_block'];
          if (contentBlock is Map<String, dynamic> &&
              _stringValue(contentBlock['type']) == 'tool_use') {
            final index = _intValue(decoded['index']) ?? 0;
            final buffer = toolCallBuffers.putIfAbsent(
              index,
              _AnthropicToolCallBuffer.new,
            );
            final id = _stringValue(contentBlock['id']);
            if (id != null && id.isNotEmpty) buffer.id = id;
            final name = _stringValue(contentBlock['name']);
            if (name != null && name.isNotEmpty) buffer.name = name;
            final input = contentBlock['input'];
            if (input is Map<String, dynamic> && input.isNotEmpty) {
              buffer.arguments
                ..clear()
                ..write(jsonEncode(input));
            }
          }
        case 'content_block_delta':
          final delta = decoded['delta'];
          if (delta is! Map<String, dynamic>) continue;
          switch (_stringValue(delta['type'])) {
            case 'text_delta':
              final text = _stringValue(delta['text']);
              if (text != null && text.isNotEmpty) {
                for (final chunk in thinkTagParser.add(text)) {
                  yield chunk;
                }
              }
            case 'thinking_delta':
              final thinking = _stringValue(delta['thinking']);
              if (thinking != null && thinking.isNotEmpty) {
                yield ChatThinkingChunk(thinking);
              }
            case 'input_json_delta':
              final index = _intValue(decoded['index']) ?? 0;
              final buffer = toolCallBuffers.putIfAbsent(
                index,
                _AnthropicToolCallBuffer.new,
              );
              final partialJson = _stringValue(delta['partial_json']);
              if (partialJson != null) buffer.arguments.write(partialJson);
          }
        case 'message_stop':
          for (final chunk in thinkTagParser.close()) {
            yield chunk;
          }
          for (final toolCall in _toolCallChunksFromAnthropicBuffers(
            toolCallBuffers,
          )) {
            yield toolCall;
          }
          return;
        case 'error':
          final error = decoded['error'];
          final message = error is Map<String, dynamic>
              ? _stringValue(error['message'])
              : _stringValue(decoded['message']);
          throw RemoteLlmException(
            message == null || message.isEmpty
                ? 'Anthropic Messages stream failed.'
                : message,
          );
      }
    }

    for (final chunk in thinkTagParser.close()) {
      yield chunk;
    }
    for (final toolCall in _toolCallChunksFromAnthropicBuffers(
      toolCallBuffers,
    )) {
      yield toolCall;
    }
  }

  String _vaultKey(int id) => accountSecretKey(id);

  String _trimTrailingSlash(String value) {
    if (value.isEmpty || value == '/') return '';
    return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }

  String? _stringValue(Object? value) => value is String ? value : null;

  String? _contentString(Object? value) {
    if (value is String) return value;
    if (value is! List) return null;

    final buffer = StringBuffer();
    for (final item in value) {
      if (item is String) {
        buffer.write(item);
      } else if (item is Map<String, dynamic>) {
        final text = _stringValue(item['text']);
        if (text != null) buffer.write(text);
      }
    }
    return buffer.toString();
  }

  void _collectToolCallDeltas(
    Map<int, _RemoteToolCallBuffer> buffers,
    Object? rawToolCalls,
  ) {
    if (rawToolCalls is! List) return;

    for (
      var fallbackIndex = 0;
      fallbackIndex < rawToolCalls.length;
      fallbackIndex++
    ) {
      final rawToolCall = rawToolCalls[fallbackIndex];
      if (rawToolCall is! Map<String, dynamic>) continue;

      final index = _intValue(rawToolCall['index']) ?? fallbackIndex;
      final buffer = buffers.putIfAbsent(index, _RemoteToolCallBuffer.new);

      final id = _stringValue(rawToolCall['id']);
      if (id != null && id.isNotEmpty) buffer.id = id;

      final function = rawToolCall['function'];
      if (function is! Map<String, dynamic>) continue;

      final name = _stringValue(function['name']);
      if (name != null && name.isNotEmpty) buffer.name = name;

      final arguments = _stringValue(function['arguments']);
      if (arguments != null) buffer.arguments.write(arguments);
    }
  }

  void _collectLegacyFunctionCallDelta(
    Map<int, _RemoteToolCallBuffer> buffers,
    Object? rawFunctionCall,
  ) {
    if (rawFunctionCall is! Map<String, dynamic>) return;

    final buffer = buffers.putIfAbsent(0, _RemoteToolCallBuffer.new);
    final id = _stringValue(rawFunctionCall['id']);
    if (id != null && id.isNotEmpty) buffer.id = id;
    final name = _stringValue(rawFunctionCall['name']);
    if (name != null && name.isNotEmpty) buffer.name = name;

    final arguments = _stringValue(rawFunctionCall['arguments']);
    if (arguments != null) buffer.arguments.write(arguments);
  }

  List<ChatFunctionCallChunk> _toolCallChunksFromBuffers(
    Map<int, _RemoteToolCallBuffer> buffers,
  ) {
    final result = <ChatFunctionCallChunk>[];
    final indexes = buffers.keys.toList()..sort();
    for (final index in indexes) {
      final buffer = buffers[index]!;
      final name = buffer.name?.trim();
      if (name == null || name.isEmpty) continue;
      result.add(
        ChatFunctionCallChunk(
          name: name,
          args: _decodeToolArgs(buffer.arguments.toString()),
          id: buffer.id,
          index: index,
        ),
      );
    }
    return result;
  }

  ChatFunctionCallChunk? _toolCallChunkFromResponsesItem(
    Map<String, dynamic> item,
  ) {
    final name = _stringValue(item['name'])?.trim();
    if (name == null || name.isEmpty) return null;
    final id = _stringValue(item['call_id']) ?? _stringValue(item['id']);

    return ChatFunctionCallChunk(
      name: name,
      args: _decodeToolArgs(_stringValue(item['arguments']) ?? ''),
      id: id,
    );
  }

  List<ChatFunctionCallChunk> _toolCallChunksFromAnthropicBuffers(
    Map<int, _AnthropicToolCallBuffer> buffers,
  ) {
    final result = <ChatFunctionCallChunk>[];
    final indexes = buffers.keys.toList()..sort();
    for (final index in indexes) {
      final buffer = buffers[index]!;
      final name = buffer.name?.trim();
      if (name == null || name.isEmpty) continue;
      result.add(
        ChatFunctionCallChunk(
          name: name,
          args: _decodeToolArgs(buffer.arguments.toString()),
          id: buffer.id,
          index: index,
        ),
      );
    }
    return result;
  }

  void _collectResponsesToolCallItem(
    Map<int, _RemoteToolCallBuffer> buffers,
    Map<String, dynamic> item, {
    int? outputIndex,
  }) {
    if (_stringValue(item['type']) != 'function_call') return;

    final index = outputIndex ?? 0;
    final buffer = buffers.putIfAbsent(index, _RemoteToolCallBuffer.new);

    final id = _stringValue(item['call_id']) ?? _stringValue(item['id']);
    if (id != null && id.isNotEmpty) buffer.id = id;

    final name = _stringValue(item['name']);
    if (name != null && name.isNotEmpty) buffer.name = name;

    final arguments = _stringValue(item['arguments']);
    if (arguments != null && arguments.isNotEmpty) {
      buffer.arguments
        ..clear()
        ..write(arguments);
    }
  }

  Map<String, dynamic> _decodeToolArgs(String arguments) {
    final trimmed = arguments.trim();
    if (trimmed.isEmpty) return const {};

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      return {'value': decoded};
    } catch (_) {
      return {'raw': trimmed};
    }
  }

  int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  String _shortenErrorBody(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return 'empty response body';
    if (trimmed.length <= 500) return trimmed;
    return '${trimmed.substring(0, 500)}...';
  }
}

class _ThinkTagParser {
  static const _startTag = '<think>';
  static const _endTag = '</think>';

  var _buffer = '';
  var _inThinkBlock = false;

  static List<ChatGenerationChunk> parse(String text) {
    final parser = _ThinkTagParser();
    return [...parser.add(text), ...parser.close()];
  }

  List<ChatGenerationChunk> add(String text) {
    if (text.isEmpty) return const [];
    _buffer += text;
    return _drain(complete: false);
  }

  List<ChatGenerationChunk> close() {
    return _drain(complete: true);
  }

  List<ChatGenerationChunk> _drain({required bool complete}) {
    final chunks = <ChatGenerationChunk>[];

    while (_buffer.isNotEmpty) {
      final marker = _inThinkBlock ? _endTag : _startTag;
      final markerIndex = _buffer.indexOf(marker);
      if (markerIndex != -1) {
        _emit(chunks, _buffer.substring(0, markerIndex));
        _buffer = _buffer.substring(markerIndex + marker.length);
        _inThinkBlock = !_inThinkBlock;
        continue;
      }

      final keep = complete ? 0 : _trailingMarkerPrefixLength(_buffer, marker);
      final emitLength = _buffer.length - keep;
      if (emitLength > 0) {
        _emit(chunks, _buffer.substring(0, emitLength));
        _buffer = _buffer.substring(emitLength);
      }
      break;
    }

    return chunks;
  }

  int _trailingMarkerPrefixLength(String text, String marker) {
    final max = text.length < marker.length - 1
        ? text.length
        : marker.length - 1;
    for (var length = max; length > 0; length -= 1) {
      if (marker.startsWith(text.substring(text.length - length))) {
        return length;
      }
    }
    return 0;
  }

  void _emit(List<ChatGenerationChunk> chunks, String text) {
    if (text.isEmpty) return;
    chunks.add(_inThinkBlock ? ChatThinkingChunk(text) : ChatTextChunk(text));
  }
}

class _RemoteToolCallBuffer {
  String? id;
  String? name;
  final arguments = StringBuffer();
}

class _AnthropicToolCallBuffer {
  String? id;
  String? name;
  final arguments = StringBuffer();
}

class _AnthropicMessagePayload {
  const _AnthropicMessagePayload({
    required this.system,
    required this.messages,
  });

  final String? system;
  final List<anthropic.AnthropicMessage> messages;
}

class RemoteLlmException implements Exception {
  const RemoteLlmException(this.message, {this.statusCode});

  final int? statusCode;

  final String message;

  @override
  String toString() => message;
}
