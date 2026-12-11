import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lib_llama_cpp_platform_interface/lib_llama_cpp_platform_interface.dart';

/// Locates the installed native library when flutter_tester runs outside the
/// packaged app. Loading the model, inference, and the loopback server use the
/// same repository and native implementation as the desktop app.
class _InstalledLibrary extends LibLlamaCppPlatform {
  _InstalledLibrary(this.path);
  final String path;

  @override
  Future<LlamaCppLibraryDescriptor> resolveLibrary({
    LlamaCppLibraryRequest request = const LlamaCppLibraryRequest(),
  }) async => LlamaCppLibraryDescriptor(
    resolution: LlamaCppLibraryResolution.path,
    path: path,
    capabilities: request.requiredCapabilities,
  );
}

void main() {
  final model = Platform.environment['AGENT_GGUF_PATH'];
  final library = Platform.environment['AGENT_LLAMA_LIBRARY'];
  test(
    'desktop AgentRuntime answers using the installed GGUF inference library',
    () async {
      final previous = LibLlamaCppPlatform.instance;
      LibLlamaCppPlatform.instance = _InstalledLibrary(library!);
      addTearDown(() => LibLlamaCppPlatform.instance = previous);
      final repository = GemmaRepository(initialModelPath: model);
      addTearDown(repository.dispose);
      const config = ModelConfig(
        backend: GemmaBackend.cpu,
        maxTokens: 192,
        temperature: 0,
      );
      await repository.loadModel(config);
      expect(repository.isReady, true, reason: repository.lastError);
      final runtime = ChatAgentRuntime(
        toolExecutor: ToolExecutor(),
        gemmaRepository: repository,
      );
      final events = await runtime
          .runStream(
            runId: 'native',
            sessionId: 'native',
            historyMessages: const [],
            modelConfig: config,
            userPrompt: 'What is two plus three? Answer with only the numeral.',
            allowedTools: {},
          )
          .toList();
      expect(
        events.last,
        isA<AgentRunCompletedEvent>(),
        reason: events.last.toString(),
      );
      final text = events
          .whereType<ModelTurnCompletedEvent>()
          .single
          .modelMessage
          .textOutput;
      final answer = text?.trim().split('\n').last;
      expect(answer, matches(r'^5[.!]?$'));
      // ignore: avoid_print
      print('Native AgentRuntime final line: $answer');
    },
    skip: model == null || library == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
