import 'dart:async';
import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:test/test.dart';

class _ScriptedClient implements LLMClient {
  _ScriptedClient(this.turns);

  final List<List<ModelMessage>> turns;
  final recordedRequests = <List<LLMMessage>>[];
  void Function(int)? onRequest;
  var _callIndex = 0;

  @override
  Future<ModelMessage> generate(
    List<LLMMessage> messages, {
    List<Tool>? tools,
    ToolChoice? toolChoice,
    required ModelConfig modelConfig,
    bool? jsonOutput,
    CancelToken? cancelToken,
  }) async {
    final frames = await stream(
      messages,
      tools: tools,
      toolChoice: toolChoice,
      modelConfig: modelConfig,
      jsonOutput: jsonOutput,
      cancelToken: cancelToken,
    );
    final list = await frames.toList();
    return list.last.modelMessage!;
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
    recordedRequests.add(List<LLMMessage>.from(messages));
    onRequest?.call(recordedRequests.length);
    final chunks = turns[_callIndex++];
    return Stream<StreamingMessage>.fromIterable([
      for (final c in chunks) StreamingMessage(modelMessage: c),
    ]);
  }
}

void main() {
  group('deferred reads', () {
    const batch = ModelMessage(
      model: 'm',
      functionCalls: [
        FunctionCall(id: 'a', name: 'read', arguments: '{"key":"a"}'),
        FunctionCall(id: 'b', name: 'read', arguments: '{"key":"b"}'),
      ],
    );
    const done = ModelMessage(model: 'm', textOutput: 'done');
    late Completer<void> slow;
    late Completer<void> started;
    late Completer<void> planning;
    late Completer<void> extraRead;
    late _ScriptedClient client;
    late AgentRuntime runtime;
    var mutations = 0;
    final reads = <String>[];
    void setup(ModelMessage provisional, {bool admitted = true}) {
      slow = Completer<void>();
      started = Completer<void>();
      planning = Completer<void>();
      extraRead = Completer<void>();
      reads.clear();
      mutations = 0;
      client =
          _ScriptedClient([
              [batch],
              [provisional],
              [done],
            ])
            ..onRequest = (n) {
              if (n == 2) planning.complete();
            };
      runtime = AgentRuntime(
        name: 'fixture',
        client: client,
        state: AgentState(sessionId: 's'),
        modelConfig: const ModelConfig(model: 'm'),
        readOverlapGrace: Duration.zero,
        tools: [
          Tool(
            name: 'read',
            description: '',
            parameters: const {},
            independentRead: true,
            executable: (args) async {
              reads.add(args['key'] as String);
              if (admitted) AgentCallToolContext.current!.backendStarted!();
              if (args['key'] == 'a') {
                started.complete();
                await slow.future;
              }
              if (args['key'] == 'c') {
                extraRead.complete();
                await slow.future;
              }
              return args['key'];
            },
          ),
          Tool(
            name: 'write',
            description: '',
            parameters: const {},
            executable: (_) => ++mutations,
          ),
        ],
      );
    }

    tearDown(() {
      if (!slow.isCompleted) slow.complete();
    });

    for (final interim in [
      const ModelMessage(model: 'm', textOutput: 'premature answer'),
      const ModelMessage(
        model: 'm',
        functionCalls: [FunctionCall(id: 'c', name: 'write', arguments: '{}')],
      ),
      const ModelMessage(
        model: 'm',
        functionCalls: [
          FunctionCall(id: 'c', name: 'read', arguments: '{ "key": "b" }'),
        ],
      ),
      const ModelMessage(
        model: 'm',
        functionCalls: [
          FunctionCall(id: 'a', name: 'read', arguments: '{"key":"new"}'),
        ],
      ),
    ]) {
      test(
        'never publishes or acts on a provisional ${interim.functionCalls.firstOrNull?.toJson() ?? 'answer'}',
        () async {
          setup(interim);
          final result = runtime.runStream([]).toList();
          await planning.future.timeout(const Duration(seconds: 2));
          expect(runtime.hasPendingTools, isTrue);
          expect(runtime.state.history.messages, isEmpty);
          expect(
            client.recordedRequests[1].last,
            isA<FunctionExecutionResultMessage>(),
          );
          slow.complete();
          final events = await result;
          expect(mutations, 0);
          expect(reads, ['a', 'b']);
          expect(
            events
                .where(
                  (e) => e.eventType == StreamingEventType.modelChunkMessage,
                )
                .map((e) => (e.data as ModelMessage).textOutput),
            ['done'],
          );
          expect(runtime.hasPendingTools, isFalse);
          expect(client.recordedRequests.last, hasLength(2));
          expect(
            jsonEncode(runtime.state.toJson()),
            isNot(contains('pending')),
          );
          expect(runtime.state.totalLoopCount, 3);
        },
      );
    }

    test(
      'cancellation wakes an unfinished join without a late final message',
      () async {
        setup(done);
        final token = CancelToken();
        final run = expectLater(
          runtime.runStream([], cancelToken: token).drain<void>(),
          throwsA(
            isA<AgentException>().having(
              (e) => e.code,
              'code',
              AgentExceptionCode.cancelled,
            ),
          ),
        );
        await planning.future.timeout(const Duration(seconds: 2));
        token.cancel();
        await run.timeout(const Duration(seconds: 2));
        expect(client.recordedRequests, hasLength(2));
        expect(runtime.state.history.messages, isEmpty);
      },
    );

    test('cancellation also wakes an overlapping follow-up read', () async {
      setup(
        const ModelMessage(
          model: 'm',
          functionCalls: [
            FunctionCall(id: 'c', name: 'read', arguments: '{"key":"c"}'),
          ],
        ),
      );
      final token = CancelToken();
      final finished = expectLater(
        runtime.runStream([], cancelToken: token).drain<void>(),
        throwsA(
          isA<AgentException>().having(
            (e) => e.code,
            'code',
            AgentExceptionCode.cancelled,
          ),
        ),
      );
      await extraRead.future.timeout(const Duration(seconds: 2));
      token.cancel();
      await finished.timeout(const Duration(seconds: 2));
      expect(slow.isCompleted, isFalse);
      expect(runtime.state.history.messages, isEmpty);
    });

    for (final admitted in [true, false]) {
      test(
        admitted ? 'reserves the final turn' : 'never yields during approval',
        () async {
          setup(done, admitted: admitted);
          final result = runtime
              .runStream([], maxTurns: admitted ? 2 : 3)
              .toList();
          await started.future;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          expect(planning.isCompleted, isFalse);
          slow.complete();
          await result;
          expect(client.recordedRequests, hasLength(2));
          expect(runtime.state.history.messages, hasLength(3));
        },
      );
    }
  });

  group('MessageTransformer', () {
    test('drops orphaned tool results and strips unanswered tool calls', () {
      final raw = <LLMMessage>[
        const UserMessage([TextPart('q1')]),
        const ModelMessage(model: 'm', textOutput: 'a1'),
        const FunctionExecutionResultMessage(
          results: [
            FunctionExecutionResult(
              id: 'orphan_1',
              name: 'web_search',
              content: [TextPart('orphan result')],
            ),
          ],
        ),
        const ModelMessage(
          model: 'm',
          textOutput: 'calling two tools',
          functionCalls: [
            FunctionCall(id: 'c1', name: 't1', arguments: '{}'),
            FunctionCall(id: 'c2', name: 't2', arguments: '{}'),
          ],
        ),
        const FunctionExecutionResultMessage(
          results: [
            FunctionExecutionResult(
              id: 'c1',
              name: 't1',
              content: [TextPart('ok')],
            ),
          ],
        ),
        const ModelMessage(
          model: 'm',
          functionCalls: [
            FunctionCall(id: 'unanswered', name: 't3', arguments: '{}'),
          ],
        ),
        const UserMessage([TextPart('q2')]),
      ];

      final sanitized = MessageTransformer.sanitize(raw);
      expect(sanitized, hasLength(5));
      expect(sanitized[0], isA<UserMessage>());
      expect(sanitized[1], isA<ModelMessage>());
      final pairedModel = sanitized[2] as ModelMessage;
      expect(pairedModel.functionCalls.map((c) => c.id), ['c1']);
      final pairedResult = sanitized[3] as FunctionExecutionResultMessage;
      expect(pairedResult.results.map((r) => r.id), ['c1']);
      expect(sanitized[4], isA<UserMessage>());
    });

    test('completeToolResults fills unknown outcome for unanswered calls', () {
      final raw = <LLMMessage>[
        const UserMessage([TextPart('q')]),
        const ModelMessage(
          model: 'm',
          functionCalls: [
            FunctionCall(id: 'c1', name: 'shell', arguments: '{}'),
          ],
        ),
        const UserMessage([TextPart('continue')]),
      ];

      final projected = MessageTransformer.completeToolResults(raw);
      expect(projected, hasLength(4));
      final synthetic = projected[2] as FunctionExecutionResultMessage;
      expect(synthetic.results.single.id, 'c1');
      expect(synthetic.results.single.isError, isTrue);
    });
  });

  group('AgentRuntime', () {
    test(
      'executes multi-turn tool loop, preserves paired state, and persists JSON',
      () async {
        final client = _ScriptedClient([
          const [
            ModelMessage(
              model: 'gpt-6.1-terra',
              thought: 'Need search',
              functionCalls: [
                FunctionCall(
                  id: 'call_real_1',
                  name: 'web_search',
                  arguments: '{"q":"realtime"}',
                ),
              ],
            ),
          ],
          const [
            ModelMessage(
              model: 'gpt-6.1-terra',
              textOutput: 'Answer from search',
            ),
          ],
        ]);

        final savedSnapshots = <String>[];
        final state = AgentState(sessionId: 'sess-1');
        final runtime = AgentRuntime(
          name: 'test-agent',
          client: client,
          modelConfig: const ModelConfig(model: 'gpt-6.1-terra'),
          state: state,
          tools: [
            Tool(
              name: 'web_search',
              description: 'search web',
              parameters: const {'type': 'object'},
              executable: (args) async =>
                  AgentToolResult(content: TextPart('found:${args['q']}')),
            ),
          ],
          autoSaveState: (s) {
            savedSnapshots.add(jsonEncode(s.toJson()));
          },
        );

        final events = await runtime.runStream([
          const UserMessage([TextPart('hello')]),
        ]).toList();

        expect(runtime.turnState.phase, TurnPhase.completed);
        expect(savedSnapshots, hasLength(2));
        expect(
          events.any(
            (e) => e.eventType == StreamingEventType.functionCallResult,
          ),
          isTrue,
        );

        // Reload state from JSON and run a second prompt: provider must see
        // paired function_call + function_call_output from turn 1.
        final restored = AgentState.fromJson(
          jsonDecode(savedSnapshots.last) as Map<String, dynamic>,
        );
        expect(restored.history.messages, hasLength(4));

        final followUpClient = _ScriptedClient([
          const [
            ModelMessage(model: 'gpt-6.1-terra', textOutput: 'Follow up ok'),
          ],
        ]);
        final runtime2 = AgentRuntime(
          name: 'test-agent',
          client: followUpClient,
          modelConfig: const ModelConfig(model: 'gpt-6.1-terra'),
          state: restored,
        );
        await runtime2.runStream([
          const UserMessage([TextPart('开源模型')]),
        ]).toList();

        final sent = followUpClient.recordedRequests.single;
        expect(sent, hasLength(5));
        expect(
          (sent[1] as ModelMessage).functionCalls.single.id,
          'call_real_1',
        );
        expect(
          (sent[2] as FunctionExecutionResultMessage).results.single.id,
          'call_real_1',
        );
        expect((sent[3] as ModelMessage).textOutput, 'Answer from search');
      },
    );
  });
}
