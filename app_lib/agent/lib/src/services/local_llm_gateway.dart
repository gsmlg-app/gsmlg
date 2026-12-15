import 'dart:async';

import 'package:app_logging/app_logging.dart';

import '../models/inference.dart';
import '../models/message.dart';
import '../models/model_config.dart';
import '../repositories/gemma_repository.dart';
import '../repositories/local_model_access.dart';

/// On-device model generation.
///
/// The native model lives on the main isolate; agent isolates receive a
/// bridged implementation instead.
abstract interface class LocalLlmGateway {
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools,
    String? runId,
  });

  Future<void> stop();
}

/// Prepares the selected model under the same FIFO lease as one generation.
class GemmaLocalLlmGateway implements LocalLlmGateway {
  GemmaLocalLlmGateway(this._gemma, {LocalModelAccess? access})
    : _access = access ?? LocalModelAccess.forResource(_gemma);

  final GemmaRepository _gemma;
  final LocalModelAccess _access;
  final _active = <Future<void> Function()>{};

  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) {
    LocalModelRequest? request;
    LocalModelLease? lease;
    StreamSubscription<ChatGenerationChunk>? native;
    var cancelled = false;
    final prepared = Completer<void>();
    late final StreamController<ChatGenerationChunk> controller;

    Future<void> cancelGeneration() async {
      cancelled = true;
      request?.cancelWaiting();
      await prepared.future;
      final subscription = native;
      try {
        if (subscription != null) {
          // The native server must acknowledge shutdown before the next
          // owner can use it. A Dart stream unsubscribe alone cannot do so.
          await Future.wait([subscription.cancel(), _gemma.stopGeneration()]);
        }
      } catch (_) {
        lease?.requireRecovery(_gemma.stopGeneration);
        rethrow;
      } finally {
        lease?.release();
      }
    }

    Future<void>? cancellation;
    Future<void> cancel() => cancellation ??= cancelGeneration();
    Future<void> stopAndClose() async {
      await cancel();
      if (!controller.isClosed) await controller.close();
    }

    controller = StreamController<ChatGenerationChunk>(
      sync: true,
      onListen: () async {
        _active.add(stopAndClose);
        final admission = Stopwatch()..start();
        int? queueUs;
        try {
          request = _access.request(runId: runId);
          lease = await request!.lease;
          queueUs = admission.elapsedMicroseconds;
          if (cancelled) return;
          final effective = await _prepare(config);
          if (cancelled) return;
          native = _gemma
              .generateResponse(messages, config: effective, tools: tools)
              .listen(
                controller.add,
                onError: controller.addError,
                onDone: () {
                  if (cancelled) return;
                  native = null;
                  lease?.release();
                  controller.close();
                },
              );
          lease!.generationStarted();
        } catch (error, stack) {
          if (!cancelled) {
            controller.addError(error, stack);
            controller.close();
            lease?.release();
          }
        } finally {
          prepared.complete();
          if (runId != null) {
            LogCapture.instance.agent(
              AgentLogEvent(
                ts: DateTime.now(),
                context: LogContext(runId: runId),
                eventType: 'agent_local_admission',
                summary: 'Local model queue and preparation',
                durationMs: admission.elapsedMilliseconds,
                payload: {
                  'queue_us': queueUs ?? admission.elapsedMicroseconds,
                  if (queueUs != null)
                    'prepare_us': admission.elapsedMicroseconds - queueUs,
                  'started': native != null,
                  'cancelled': cancelled,
                },
              ),
            );
          }
        }
      },
      onCancel: () {
        _active.remove(stopAndClose);
        return cancel();
      },
    );
    return controller.stream;
  }

  Future<ModelConfig> _prepare(ModelConfig requested) async {
    var config = requested.withSupportedBackendForCurrentPlatform();
    final id = config.localModelId;
    if (id != null) {
      final info = GemmaModelInfo.findById(id);
      if (info == null) throw StateError('Unknown local model: $id');
      final reason = info.localInferenceBlockReason;
      if (reason != null) throw StateError(reason);
      final limit = info.maxKvCacheSize;
      if (limit != null && config.maxTokens > limit) {
        config = config.copyWith(maxTokens: limit);
      }
      if (info.requiresCpuBackendOnDesktop) {
        config = config.copyWith(backend: GemmaBackend.cpu);
      }
      if (!_gemma.isLoadedFor(config)) {
        await _gemma.activateModel(info);
        await _gemma.loadModel(
          config,
          supportImage: info.effectiveSupportsMultimodal,
          supportAudio: info.effectiveSupportsAudio,
          isThinking:
              config.localThinkingEnabled && info.effectiveSupportsThinking,
          supportsFunctionCalls: info.effectiveSupportsFunctionCalls,
        );
      }
    }
    if (!_gemma.isReady) throw StateError('Model is not loaded');
    return config;
  }

  @override
  Future<void> stop() async {
    await Future.wait([for (final cancel in _active.toList()) cancel()]);
  }
}
