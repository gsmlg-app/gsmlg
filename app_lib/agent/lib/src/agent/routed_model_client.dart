import 'dart:async';
import 'dart:io';

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:dio/dio.dart' show CancelToken;
import 'package:http/http.dart' as http;

import '../models/inference.dart';
import '../models/model_config.dart';
import '../repositories/remote_llm_repository.dart';
import 'context_engine.dart';

/// Runs a single provider turn across explicitly configured inference targets.
/// Each attempt projects the original canonical request for its own context
/// window. Tool execution remains outside the retry boundary.
class RoutedModelClient extends rt.AgentHook implements rt.LLMClient {
  RoutedModelClient({
    required this.primary,
    required this.clientFor,
    required this.contextFor,
    required this.onReplacement,
  });

  final ModelConfig primary;
  final rt.LLMClient Function(ModelConfig target, String attemptId) clientFor;
  final AgentContextEngine Function(ModelConfig target) contextFor;
  final void Function(int index, ModelConfig target, String reason)
  onReplacement;
  final _portable = Expando<rt.ModelMessage>();
  late rt.ModelCallHookContext _turn;
  late rt.ModelCallRequest _request;
  late ModelConfig _target;
  int _index = 0;
  late final _targets = [primary, ...primary.fallbackTargets];

  @override
  Future<rt.ModelCallHookResult> beforeModelCall(
    rt.ModelCallHookContext context,
  ) async {
    _turn = context;
    _index = 0;
    await _select();
    return rt.ModelCallHookResult.proceed(request: _request);
  }

  Future<void> _select({String? reason}) async {
    String? ineligibleReason;
    for (; _index < _targets.length; _index++) {
      final candidate = _targets[_index];
      final invalid = _reject(candidate);
      if (invalid != null) {
        ineligibleReason = invalid;
        continue;
      }
      final original = _turn.request;
      final switching =
          _index > 0 && primary.routeIdentity != candidate.routeIdentity;
      final messages = switching
          ? [
              for (final message in original.messages)
                if (message is rt.ModelMessage)
                  _portable[message] ??= rt.ModelMessage(
                    model: message.model,
                    textOutput: message.textOutput,
                    functionCalls: message.functionCalls,
                    timestamp: message.timestamp,
                    stopReason: message.stopReason,
                  )
                else
                  message,
            ]
          : original.messages;
      final rt.ModelCallHookResult projection;
      try {
        projection = await contextFor(candidate).beforeModelCall(
          rt.ModelCallHookContext(
            agent: _turn.agent,
            turnIndex: _turn.turnIndex,
            request: original.copyWith(
              messages: messages,
              modelConfig: rt.ModelConfig(
                model: candidate.routeModel,
                temperature: candidate.temperature,
                maxTokens: candidate.maxTokens,
              ),
            ),
          ),
        );
      } on ContextWindowExceeded catch (error) {
        ineligibleReason = error.toString();
        continue;
      }
      _request = projection.request!;
      _target = candidate;
      if (_index > 0) {
        onReplacement(
          _index,
          candidate,
          reason ?? ineligibleReason ?? 'Configured fallback',
        );
      }
      return;
    }
    throw StateError(
      ineligibleReason ?? reason ?? 'No eligible inference target',
    );
  }

  String? _reject(ModelConfig config) {
    if (primary.inferenceMode != config.inferenceMode) {
      if (config.inferenceMode == ChatInferenceMode.remote &&
              !primary.allowFallbackToCloud ||
          config.inferenceMode == ChatInferenceMode.local &&
              !primary.allowFallbackToLocal) {
        return 'Data-location policy excludes this inference target';
      }
    }
    final local = config.inferenceMode == ChatInferenceMode.local;
    final info = local && config.localModelId != null
        ? GemmaModelInfo.findById(config.localModelId!)
        : null;
    if (_turn.request.tools.isNotEmpty &&
        (!config.acceptsTools || info?.supportsFunctionCalls == false)) {
      return 'Inference target does not support the requested tools';
    }
    final media = _turn.request.messages.whereType<rt.UserMessage>().any(
      (m) => m.contents.any((part) => part is rt.ImagePart),
    );
    if (media &&
        (!config.acceptsImages ||
            local && info?.effectiveSupportsMultimodal != true)) {
      return 'Inference target does not support the requested image input';
    }
    return null;
  }

  static String? _retryReason(Object error) {
    if (error is RemoteLlmException) {
      final status = error.statusCode;
      if (status == 429 ||
          status == 500 ||
          status == 502 ||
          status == 503 ||
          status == 504) {
        return 'HTTP $status';
      }
      return null;
    }
    if (error is SocketException ||
        error is http.ClientException &&
            error is! http.RequestAbortedException) {
      return 'Provider connection interrupted';
    }
    return null;
  }

  @override
  Future<Stream<rt.StreamingMessage>> stream(
    List<rt.LLMMessage> messages, {
    List<rt.Tool>? tools,
    rt.ToolChoice? toolChoice,
    required rt.ModelConfig modelConfig,
    bool? jsonOutput,
    CancelToken? cancelToken,
  }) async => _attempts(cancelToken, jsonOutput);

  Stream<rt.StreamingMessage> _attempts(
    CancelToken? cancel,
    bool? jsonOutput,
  ) async* {
    while (true) {
      if (cancel?.isCancelled == true) throw cancel!.cancelError!;
      if (jsonOutput == true && !_target.acceptsJson) {
        _index++;
        await _select(reason: 'Target does not support structured output');
        continue;
      }
      final request = _request;
      final client = clientFor(
        _target,
        'turn:${_turn.turnIndex}:attempt:$_index',
      );
      // Stateless provider requests with app-executed tools may retry before a
      // tool dispatch. Responses API requests may include external provider
      // effects. Unknown stream outcomes there require explicit reconciliation.
      var observed = false;
      try {
        final frames = await client.stream(
          request.messages,
          tools: request.tools,
          toolChoice: request.toolChoice,
          modelConfig: request.modelConfig,
          jsonOutput: jsonOutput,
          cancelToken: cancel,
        );
        await for (final frame in frames) {
          observed = true;
          yield frame;
        }
        return;
      } catch (error) {
        final reason = _retryReason(error);
        if (cancel?.isCancelled == true ||
            reason == null ||
            _index + 1 >= _targets.length ||
            (_target.remoteApiType == RemoteLlmApiType.openAiResponses &&
                (observed || error is! RemoteLlmException))) {
          rethrow;
        }
        _index++;
        await _select(reason: reason);
        yield rt.StreamingMessage(
          modelMessage: rt.ModelMessage(model: _target.routeModel),
          replaceAttempt: true,
        );
      }
    }
  }

  @override
  Future<rt.ModelMessage> generate(
    List<rt.LLMMessage> messages, {
    List<rt.Tool>? tools,
    rt.ToolChoice? toolChoice,
    required rt.ModelConfig modelConfig,
    bool? jsonOutput,
    CancelToken? cancelToken,
  }) async {
    // AgentRuntime uses streaming for product runs. Preserve a complete turn
    // for non-streaming callers, including replacement after partial output.
    final text = StringBuffer(), thought = StringBuffer();
    final calls = <rt.FunctionCall>[];
    await for (final frame in _attempts(cancelToken, jsonOutput)) {
      if (frame.replaceAttempt) {
        text.clear();
        thought.clear();
        calls.clear();
      }
      final m = frame.modelMessage;
      if (m == null) continue;
      text.write(m.textOutput ?? '');
      thought.write(m.thought ?? '');
      calls.addAll(m.functionCalls);
    }
    return rt.ModelMessage(
      model: _target.routeModel,
      textOutput: text.toString(),
      thought: thought.isEmpty ? null : thought.toString(),
      functionCalls: calls,
    );
  }
}
