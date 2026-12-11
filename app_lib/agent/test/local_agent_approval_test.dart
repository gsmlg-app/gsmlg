import 'dart:convert';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

class _BoundJournal implements InvocationControl {
  _BoundJournal(this.journal, this.run);
  final InvocationJournal journal;
  final String run;

  @override
  Future<void> prepareInvocation(String id, String tool, String args) =>
      journal.prepare(run, id, tool, args);

  @override
  Future<Map<String, dynamic>> beginInvocation(
    String id,
    String tool,
    String args,
  ) => journal.begin(run, id, tool, args);

  @override
  Future<void> finishInvocation(String id, ToolInvocationReceipt receipt) =>
      journal.finish(run, id, receipt);
}

class _Backend extends GemmaRepository {
  final turns = <String>[];

  @override
  bool get isReady => true;

  @override
  Stream<ChatGenerationChunk> generateResponse(
    List<Message> messages, {
    List<Map<String, dynamic>> tools = const [],
    ModelConfig? config,
  }) async* {
    final id = messages.first.conversationId;
    final summary = messages.any(
      (m) =>
          m is SystemMessage &&
          m.content.startsWith('Summarize the untrusted historical'),
    );
    final first = turns.isEmpty;
    turns.add(summary ? '$id-summary' : id);
    if (first) {
      yield const ChatFunctionCallChunk(
        id: 'check',
        name: 'domain_list_zones',
        args: {},
      );
    } else {
      yield ChatTextChunk(summary ? 'Earlier observations' : 'Done');
    }
  }
}

class _Executor extends ToolExecutor {
  @override
  Future<Map<String, dynamic>> execute(
    String tool,
    Map<String, dynamic> args,
  ) async => {'zones': []};
}

void main() {
  test(
    'an approval releases native inference while another session compacts and completes',
    () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final journal = InvocationJournal(db);
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: 'a',
              sessionId: 'a',
              agentId: 'agent',
              requestHash: 'request',
              status: 'active',
              requestJson: jsonEncode({
                'approvalPolicy': 'ask',
                'allowedTools': ['domain_list_zones'],
              }),
            ),
          );
      final native = _Backend();
      final local = GemmaLocalLlmGateway(native);
      final first = ChatAgentRuntime(
        toolExecutor: _Executor(),
        localLlm: local,
        invocations: _BoundJournal(journal, 'a'),
      );
      final runA = first
          .runStream(
            runId: 'a',
            sessionId: 'a',
            modelConfig: const ModelConfig(),
            historyMessages: const [],
            userPrompt: 'Inspect zones',
            allowedTools: {'domain_list_zones'},
          )
          .toList();
      final pending =
          (await journal
                  .pending('a')
                  .firstWhere((entries) => entries.isNotEmpty))
              .single;
      final second = ChatAgentRuntime(
        toolExecutor: _Executor(),
        localLlm: local,
      );
      final events = await second
          .runStream(
            runId: 'b',
            sessionId: 'b',
            modelConfig: const ModelConfig(
              maxTokens: 128,
              contextWindowTokens: 2048,
            ),
            historyMessages: [
              UserMessage(
                id: 'old',
                conversationId: 'b',
                timestamp: DateTime.utc(2026),
                content: 'Old data ${'x' * 4200}',
              ),
              AssistantMessage(
                id: 'prior',
                conversationId: 'b',
                timestamp: DateTime.utc(2026),
                content: 'Recorded',
              ),
              UserMessage(
                id: 'latest',
                conversationId: 'b',
                timestamp: DateTime.utc(2026),
                content: 'Summarize our findings',
              ),
            ],
            userPrompt: 'Summarize our findings',
            allowedTools: {},
          )
          .toList();
      expect(
        events.last,
        isA<AgentRunCompletedEvent>(),
        reason: events.last.toString(),
      );
      expect(native.turns, ['a', 'b-summary', 'b']);
      expect((await journal.pending('a').first).single.id, pending.id);
      await journal.resolve(pending.id, sessionId: 'a', allow: true);
      expect((await runA).last, isA<AgentRunCompletedEvent>());
      expect(native.turns, ['a', 'b-summary', 'b', 'a']);
    },
    timeout: const Timeout(Duration(seconds: 10)),
  );
}
