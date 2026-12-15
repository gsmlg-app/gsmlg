import 'dart:async';
import 'dart:convert';

import 'package:app_logging/app_logging.dart' show LogContext;
import 'package:agent_runtime/agent_runtime.dart';
import 'package:dio/dio.dart';

import '../models/agent_metadata.dart';
import '../models/inference.dart';
import '../models/message.dart' as app_msg;
import 'context_engine.dart';
import '../models/model_config.dart' as app_cfg;
import '../repositories/gemma_repository.dart';
import '../repositories/local_model_access.dart';
import '../repositories/remote_llm_repository.dart';
import '../services/local_llm_gateway.dart';

/// Adapts GSMLG model repositories (RemoteLlmRepository, LocalLlmGateway)
/// into an `agent_runtime` LLMClient with request-scoped local model lease protection.
///
/// Local generation goes through [localLlm]; [gemmaRepository] is a
/// main-isolate convenience wrapped in [GemmaLocalLlmGateway]. The
/// native gateway owns model access for exactly one generation.
class RepositoryAgentLlmClient implements LLMClient {
  RepositoryAgentLlmClient({
    required this.config,
    this.remoteRepository,
    this.gemmaRepository,
    this.localLlm,
    this.localModelAccess,
    this.conversationId,
    this.runId,
    this.generationId,
    this.onFirstToken,
    this.beforeGeneration,
    this.onProviderResponseId,
    this.retrieveResponseId,
    AgentRequestProjection? projection,
    List<app_msg.Message>? initialMessages,
    List<Map<String, dynamic>> initialTools = const [],
  }) : _projection = projection ?? AgentRequestProjection() {
    if (initialMessages != null && initialMessages.isNotEmpty) {
      _primeFirstTurn(initialMessages, initialTools);
    }
  }

  final AgentRequestProjection _projection;
  final app_cfg.ModelConfig config;
  final Future<void> Function(int tokens)? beforeGeneration;
  final RemoteLlmRepository? remoteRepository;
  final GemmaRepository? gemmaRepository;
  final LocalLlmGateway? localLlm;
  final LocalModelAccess? localModelAccess;

  late final LocalLlmGateway? _local =
      localLlm ??
      switch (gemmaRepository) {
        final gemma? => GemmaLocalLlmGateway(gemma, access: localModelAccess),
        null => null,
      };
  final String? conversationId;
  final String? runId;
  final String? generationId;
  final void Function()? onFirstToken;
  final Future<void> Function(String)? onProviderResponseId;
  final String? retrieveResponseId;

  StreamController<ChatGenerationChunk>? _primedBuffer;
  StreamSubscription<ChatGenerationChunk>? _primedSub;
  String? _primedRemoteGeneration;
  var _firstTokenReceived = false;

  /// Number of model calls issued so far; the current call's 1-based turn.
  var _turn = 0;

  LogContext _nextLogContext(String generationId) => LogContext(
    conversationId: conversationId,
    runId: runId,
    generationId: generationId,
    turn: ++_turn,
  );

  void _primeFirstTurn(
    List<app_msg.Message> messages,
    List<Map<String, dynamic>> tools,
  ) {
    final effectiveGenId =
        generationId ?? 'gen_${DateTime.now().microsecondsSinceEpoch}';
    final Stream<ChatGenerationChunk> raw;
    final logContext = _nextLogContext(effectiveGenId);
    final local = _local;
    if (_isLocal && local != null) {
      raw = local.generate(
        messages,
        config: config,
        tools: tools,
        runId: runId,
      );
    } else if (!_isLocal && remoteRepository != null) {
      _primedRemoteGeneration = effectiveGenId;
      raw = remoteRepository!.generateResponse(
        messages,
        config,
        tools: tools,
        generationId: effectiveGenId,
        logContext: logContext,
      );
    } else {
      return;
    }

    final buffer = StreamController<ChatGenerationChunk>();
    _primedBuffer = buffer;
    _primedSub = raw.listen(
      (chunk) {
        // Capture arrival before the asynchronous first-turn buffer adds delay.
        _recordFirstToken(chunk);
        if (!buffer.isClosed) buffer.add(chunk);
      },
      onError: (err, st) {
        if (!buffer.isClosed) buffer.addError(err, st);
      },
      onDone: () {
        if (!buffer.isClosed) buffer.close();
      },
      cancelOnError: true,
    );
  }

  bool get _isLocal => config.inferenceMode == ChatInferenceMode.local;

  void _recordFirstToken(ChatGenerationChunk chunk) {
    if (_firstTokenReceived) return;
    final hasToken = switch (chunk) {
      ChatTextChunk(:final text) => text.isNotEmpty,
      ChatThinkingChunk(:final content) => content.isNotEmpty,
      ChatFunctionCallChunk() => false,
    };
    if (!hasToken) return;
    _firstTokenReceived = true;
    onFirstToken?.call();
  }

  @override
  Future<ModelMessage> generate(
    List<LLMMessage> messages, {
    List<Tool>? tools,
    ToolChoice? toolChoice,
    required ModelConfig modelConfig,
    bool? jsonOutput,
    CancelToken? cancelToken,
  }) async {
    final streamResponse = await stream(
      messages,
      tools: tools,
      toolChoice: toolChoice,
      modelConfig: modelConfig,
      jsonOutput: jsonOutput,
      cancelToken: cancelToken,
    );

    final textBuffer = StringBuffer();
    final thoughtBuffer = StringBuffer();
    final functionCalls = <FunctionCall>[];

    await for (final msg in streamResponse) {
      final modelMsg = msg.modelMessage;
      if (modelMsg == null) continue;
      if (modelMsg.textOutput != null) {
        textBuffer.write(modelMsg.textOutput);
      }
      if (modelMsg.thought != null) {
        thoughtBuffer.write(modelMsg.thought);
      }
      if (modelMsg.functionCalls.isNotEmpty) {
        functionCalls.addAll(modelMsg.functionCalls);
      }
    }

    final text = textBuffer.toString();
    final thought = thoughtBuffer.toString();

    return ModelMessage(
      model: modelConfig.model,
      textOutput: text.isNotEmpty ? text : null,
      thought: thought.isNotEmpty ? thought : null,
      functionCalls: functionCalls,
      stopReason: functionCalls.isNotEmpty ? 'tool_calls' : 'stop',
    );
  }

  @override
  Future<Stream<StreamingMessage>> stream(
    List<LLMMessage> messages, {
    List<Tool>? tools,
    ToolChoice? toolChoice,
    required ModelConfig modelConfig,
    bool? jsonOutput,
    CancelToken? cancelToken,
  }) async {
    if (beforeGeneration case final reserve?) {
      var bytes = 2;
      var imageTokens = 0;
      for (final message in messages) {
        final size = AgentContextEngine.messageSize(message);
        bytes += size.textBytes + 1;
        imageTokens += size.images * config.imageTokenReserve;
      }
      final schemaBytes = _projection.schemaBytes(tools ?? const []);
      await reserve(
        imageTokens +
            (bytes + schemaBytes + 2) ~/ 3 +
            (modelConfig.maxTokens ?? config.maxTokens),
      );
    }
    final effectiveConfig = config.copyWith(
      maxTokens: modelConfig.maxTokens,
      contextWindowTokens: _isLocal ? config.effectiveContextWindow : null,
    );
    final appMessages = _projection.convert(
      messages,
      conversationId ?? 'agent_loop',
    );
    final openAiTools = tools != null
        ? tools
              .map(
                (t) => {
                  'type': 'function',
                  'function': {
                    'name': t.name,
                    'description': t.description,
                    'parameters': t.parameters,
                  },
                },
              )
              .toList(growable: false)
        : const <Map<String, dynamic>>[];

    final Stream<ChatGenerationChunk> rawStream;
    String? remoteGeneration;
    String? providerResponseId = retrieveResponseId;
    if (_primedBuffer != null) {
      rawStream = _primedBuffer!.stream;
      _primedBuffer = null;
      remoteGeneration = _primedRemoteGeneration;
      _primedRemoteGeneration = null;
      // Retain the raw subscription until the buffered generation ends.
    } else {
      final effectiveGenId =
          generationId ?? 'gen_${DateTime.now().microsecondsSinceEpoch}';
      final logContext = _nextLogContext(effectiveGenId);
      final local = _local;
      if (_isLocal && local != null) {
        rawStream = local.generate(
          appMessages,
          config: effectiveConfig,
          tools: openAiTools,
          runId: runId,
        );
      } else if (!_isLocal && remoteRepository != null) {
        remoteGeneration = effectiveGenId;
        final repo = remoteRepository!;
        final observer = onProviderResponseId;
        if (retrieveResponseId case final id?) {
          rawStream = repo.retrieveResponse(
            effectiveConfig,
            id,
            generationId: effectiveGenId,
          );
        } else if (observer != null &&
            config.retainProviderResponse &&
            config.remoteApiType == RemoteLlmApiType.openAiResponses) {
          rawStream = repo.generateTrackedResponse(
            appMessages,
            effectiveConfig,
            tools: openAiTools,
            generationId: effectiveGenId,
            logContext: logContext,
            onResponseId: (id) async {
              await observer(id);
              providerResponseId = id;
            },
          );
        } else {
          rawStream = repo.generateResponse(
            appMessages,
            effectiveConfig,
            tools: openAiTools,
            generationId: effectiveGenId,
            logContext: logContext,
          );
        }
      } else {
        throw StateError('No LLM repository available to handle request');
      }
    }

    StreamSubscription<ChatGenerationChunk>? rawSub;
    late final StreamController<StreamingMessage> controller;

    Future<void> cleanup() async {
      await rawSub?.cancel();
      await _primedSub?.cancel();
    }

    controller = StreamController<StreamingMessage>(
      sync: true,
      onCancel: cleanup,
    );

    // Link cancel token
    if (cancelToken != null) {
      cancelToken.whenCancel.then((_) async {
        if (controller.isClosed) return;
        if (remoteGeneration != null) {
          await remoteRepository!.stopGeneration(
            generationId: remoteGeneration,
          );
        }
        await cleanup();
        if (!controller.isClosed) {
          controller.addError(
            cancelToken.cancelError ?? Exception('Cancelled'),
          );
          controller.close();
        }
      });
    }

    var callIndex = 0;
    var hasFunctionCalls = false;

    rawSub = rawStream.listen(
      (chunk) {
        if (controller.isClosed) return;
        _recordFirstToken(chunk);
        switch (chunk) {
          case ChatTextChunk(:final text):
            controller.add(
              StreamingMessage(
                modelMessage: ModelMessage(
                  model: modelConfig.model,
                  textOutput: text,
                ),
              ),
            );
          case ChatThinkingChunk(:final content):
            controller.add(
              StreamingMessage(
                modelMessage: ModelMessage(
                  model: modelConfig.model,
                  thought: content,
                ),
              ),
            );
          case ChatFunctionCallChunk(
            :final name,
            :final args,
            :final id,
            :final index,
          ):
            hasFunctionCalls = true;
            final callId = id ?? 'call_${index ?? callIndex++}';
            controller.add(
              StreamingMessage(
                modelMessage: ModelMessage(
                  model: modelConfig.model,
                  functionCalls: [
                    FunctionCall(
                      id: callId,
                      name: name,
                      arguments: jsonEncode(args),
                    ),
                  ],
                  stopReason: 'tool_calls',
                ),
              ),
            );
        }
      },
      onError: (err, st) {
        cleanup();
        if (!controller.isClosed) {
          controller.addError(err, st);
          controller.close();
        }
      },
      onDone: () {
        if (!controller.isClosed) {
          controller.add(
            StreamingMessage(
              modelMessage: ModelMessage(
                model: modelConfig.model,
                responseId: providerResponseId,
                stopReason: hasFunctionCalls ? 'tool_calls' : 'stop',
              ),
            ),
          );
          controller.close();
        }
        cleanup();
      },
      cancelOnError: true,
    );

    return controller.stream;
  }
}

/// Per-run conversion cache, shared with fallback adapters. Cache entries are
/// keyed by position and immutable source identity, never by role or call ID.
class AgentRequestProjection {
  final _previous = <(LLMMessage, List<app_msg.Message>)>[];
  final _parameterBytes = Expando<int>();
  String? _conversationId;

  int schemaBytes(List<Tool> tools) {
    // Brackets, inter-element commas and the encoded parameter objects.
    var bytes = tools.isEmpty ? 2 : 1 + tools.length;
    for (final tool in tools) {
      bytes += _parameterBytes[tool] ??= utf8
          .encode(jsonEncode(tool.parameters))
          .length;
    }
    return bytes;
  }

  List<app_msg.Message> convert(
    List<LLMMessage> messages,
    String targetConvId,
  ) {
    if (targetConvId != _conversationId) _previous.clear();
    _conversationId = targetConvId;
    if (_previous.length > messages.length) _previous.length = messages.length;
    final result = <app_msg.Message>[];
    final now = DateTime.now();
    for (final (index, msg) in messages.indexed) {
      if (index < _previous.length && identical(_previous[index].$1, msg)) {
        result.addAll(_previous[index].$2);
        continue;
      }
      final start = result.length;
      final msgId = 'msg_${now.millisecondsSinceEpoch}_$index';
      if (msg is SystemMessage) {
        result.add(
          app_msg.SystemMessage(
            id: msgId,
            conversationId: targetConvId,
            timestamp: now,
            content: msg.content,
          ),
        );
      } else if (msg is UserMessage) {
        final textParts = <String>[];
        final attachments = <app_msg.ChatAttachment>[];
        for (final part in msg.contents) {
          if (part is TextPart) {
            textParts.add(part.text);
          } else if (part is ImagePart && part.base64Data.isNotEmpty) {
            try {
              final rawB64 = part.base64Data.contains(',')
                  ? part.base64Data.split(',').last
                  : part.base64Data;
              final bytes = base64Decode(rawB64);
              final ext = part.mimeType.contains('/')
                  ? part.mimeType.split('/').last
                  : 'png';
              attachments.add(
                app_msg.ChatAttachment(
                  id: 'img_${index + 1}_${attachments.length}',
                  name: 'image_${attachments.length + 1}.$ext',
                  mimeType: part.mimeType,
                  sizeBytes: bytes.length,
                  bytes: bytes,
                ),
              );
            } catch (_) {}
          }
        }
        result.add(
          app_msg.UserMessage(
            id: msgId,
            conversationId: targetConvId,
            timestamp: now,
            content: textParts.join('\n'),
            attachments: attachments,
          ),
        );
      } else if (msg is ModelMessage) {
        final toolCalls = msg.functionCalls
            .map(
              (fc) => {'id': fc.id, 'name': fc.name, 'arguments': fc.arguments},
            )
            .toList(growable: false);

        final metadata = toolCalls.isNotEmpty
            ? AgentMessageMetadata(
                version: 1,
                toolCalls: toolCalls,
                thoughtSignature: msg.thoughtSignature,
              ).encode()
            : null;

        result.add(
          app_msg.AssistantMessage(
            id: msgId,
            conversationId: targetConvId,
            timestamp: now,
            content: msg.textOutput ?? '',
            thinkingContent: msg.thought,
            agentMetadata: metadata,
          ),
        );
      } else if (msg is FunctionExecutionResultMessage) {
        for (final res in msg.results) {
          final textParts = <String>[];
          for (final part in res.content) {
            if (part is TextPart) {
              textParts.add(part.text);
            }
          }
          result.add(
            app_msg.ToolResponseMessage(
              id: 'tool_${now.millisecondsSinceEpoch}_${index}_${result.length - start}',
              conversationId: targetConvId,
              timestamp: now,
              toolName: res.name,
              toolCallId: res.id,
              content: textParts.isNotEmpty
                  ? textParts.join('\n')
                  : jsonEncode(res.toJson()),
              isError: res.isError,
            ),
          );
        }
      }
      final entry = (msg, result.sublist(start));
      if (index == _previous.length) {
        _previous.add(entry);
      } else {
        _previous[index] = entry;
      }
    }
    return result;
  }
}
