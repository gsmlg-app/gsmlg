import 'dart:convert';
import 'dart:io';

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _UnusedClient implements rt.LLMClient {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Secrets implements SecretReader {
  @override
  Future<String?> read(String key) async => null;
}

class _UnusedServices implements LocalLlmGateway, ToolDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountedTool extends ToolExecutor {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> args,
  ) async {
    calls++;
    return {'value': 'observed once'};
  }
}

class _InterruptedRepository extends RemoteLlmRepository {
  _InterruptedRepository() : super(secrets: _Secrets());
  final models = <String>[];

  @override
  Stream<ChatGenerationChunk> generateResponse(
    List<Message> messages,
    ModelConfig config, {
    List<Map<String, dynamic>> tools = const [],
    String? generationId,
    LogContext? logContext,
  }) async* {
    models.add(config.routeModel);
    if (models.length == 1) {
      yield const ChatThinkingChunk('abandoned thought');
      yield const ChatTextChunk('partial');
      throw const SocketException('interrupted');
    }
    yield const ChatTextChunk('complete');
  }
}

void main() {
  rt.ModelCallHookContext context(
    List<rt.LLMMessage> history, [
    Map<String, dynamic>? saved,
  ]) {
    final state = saved == null
        ? rt.AgentState(
            sessionId: 's',
            history: rt.AgentMessageHistory(messages: history),
          )
        : rt.AgentState.fromJson(saved);
    return rt.ModelCallHookContext(
      agent: rt.AgentRuntime(
        name: 'fixture',
        client: _UnusedClient(),
        state: state,
        modelConfig: const rt.ModelConfig(model: 'primary'),
      ),
      turnIndex: 0,
      request: rt.ModelCallRequest(
        tools: const [],
        modelConfig: const rt.ModelConfig(model: 'primary', maxTokens: 512),
        messages: [
          const rt.SystemMessage('Protect this goal'),
          ...state.history.messages,
        ],
      ),
    );
  }

  List<rt.LLMMessage> batch() {
    final calls = [
      for (final id in ['a', 'b'])
        rt.FunctionCall(id: id, name: 'check', arguments: '{}'),
    ];
    return [
      rt.ModelMessage(
        model: 'primary',
        functionCalls: calls,
        thoughtSignature: 'original signature',
        thought: 'trace',
      ),
      rt.FunctionExecutionResultMessage(
        results: [
          for (final call in calls)
            rt.FunctionExecutionResult(
              id: call.id,
              name: 'check',
              content: [rt.TextPart('result ${call.id}')],
            ),
        ],
      ),
    ];
  }

  test('adapter reuses immutable inputs per position and session', () {
    final projection = AgentRequestProjection();
    const question = rt.UserMessage([
      rt.TextPart('question'),
      rt.ImagePart('YWJj', 'image/png'),
    ]);
    final input = [question, ...batch(), question];
    final first = projection.convert(input, 's');
    expect(first, hasLength(5));
    expect(first.map((m) => m.id).toSet(), hasLength(5));
    expect((first.first as UserMessage).attachments.single.bytes, [97, 98, 99]);
    expect(first.whereType<ToolResponseMessage>().map((m) => m.toolCallId), [
      'a',
      'b',
    ]);
    final appended = projection.convert([
      ...input,
      rt.UserMessage.text('next'),
    ], 's');
    for (final (i, old) in first.indexed) {
      expect(appended[i], same(old));
    }
    final edit = projection.convert([rt.UserMessage.text('changed')], 's');
    expect(edit.single.content, 'changed');
    final other = projection.convert(input, 'other');
    expect(other.every((m) => m.conversationId == 'other'), isTrue);
    expect(other.first, isNot(same(first.first)));
    final tools = [
      rt.Tool(
        name: 'read',
        description: '',
        parameters: const {'q': '查'},
        executable: (_) => '',
      ),
      rt.Tool(
        name: 'list',
        description: '',
        parameters: const {},
        executable: (_) => '',
      ),
    ];
    for (final input in [<rt.Tool>[], tools, tools.reversed.toList()]) {
      expect(
        projection.schemaBytes(input),
        utf8.encode(jsonEncode([for (final t in input) t.parameters])).length,
      );
    }
  });

  test(
    'appends only project the suffix, edits invalidate cached costs and archive refs',
    () async {
      var archives = 0;
      final engine = AgentContextEngine(
        window: 8192,
        modelIdentity: 'primary',
        checkCancelled: () {},
        summarize: (_, _) => throw StateError('unexpected compaction'),
        persist: (_) async {},
        archive: (_, _, _, _) async => {'id': ++archives},
      );
      final initial = [
        rt.UserMessage.text('question'),
        const rt.ModelMessage(
          model: 'm',
          functionCalls: [
            rt.FunctionCall(id: 'a', name: 'check', arguments: '{}'),
          ],
        ),
        rt.FunctionExecutionResultMessage(
          results: [
            rt.FunctionExecutionResult(
              id: 'a',
              name: 'check',
              content: [rt.TextPart('y' * 3000)],
            ),
          ],
        ),
      ];
      await engine.beforeModelCall(context(initial));
      final next = context([
        ...initial,
        const rt.ModelMessage(model: 'm', textOutput: 'step'),
      ]);
      final projected = (await engine.beforeModelCall(next)).request!.messages;
      expect(archives, 1);
      expect(next.agent.metrics.toJson()['counters'], {
        'context_reused': 3,
        'context_projected': 1,
      });
      expect(projected.last, next.request.messages.last);
      final edited = context([
        ...initial.take(2),
        const rt.FunctionExecutionResultMessage(
          results: [
            rt.FunctionExecutionResult(
              id: 'a',
              name: 'check',
              content: [rt.TextPart('replacement')],
            ),
          ],
        ),
      ]);
      expect(
        (await engine.beforeModelCall(edited)).request!.messages.last,
        edited.request.messages.last,
      );
      expect(
        (edited.agent.metrics.toJson()['counters'] as Map)['context_reused'],
        2,
      );
    },
  );

  test(
    'compaction preserves a complete multi-call batch and restores its original session checkpoint',
    () async {
      final history = [
        rt.UserMessage.text('early ${'x' * 3500}'),
        rt.ModelMessage(model: 'primary', textOutput: 'old reply'),
        rt.UserMessage.text('check active goal'),
        ...batch(),
      ];
      final input = context(history);
      var summaries = 0;
      Map<String, dynamic>? saved;
      final engine = AgentContextEngine(
        window: 2300,
        modelIdentity: 'primary',
        checkCancelled: () {},
        summarize: (source, _) async {
          summaries++;
          expect(source, contains('early'));
          return 'Old finding';
        },
        persist: (checkpoint) async {
          saved = {
            ...input.agent.state.toJson(),
            'metadata': {'contextCheckpoint': checkpoint},
          };
        },
      );
      final projected = (await engine.beforeModelCall(input)).request!.messages;
      expect(
        projected.whereType<rt.ModelMessage>().last.functionCalls.map(
          (c) => c.id,
        ),
        ['a', 'b'],
      );
      expect(
        projected
            .whereType<rt.FunctionExecutionResultMessage>()
            .last
            .results
            .map((r) => r.id),
        ['a', 'b'],
      );
      expect(
        projected.whereType<rt.ModelMessage>().last.thoughtSignature,
        'original signature',
      );
      expect(input.agent.state.history.messages, history);
      expect(
        (await engine.beforeModelCall(context([], saved))).request!.messages,
        projected,
      );
      expect(summaries, 1);
    },
  );

  test(
    'compaction covers every old message and reuses only complete summaries',
    () async {
      final input = context([
        for (var i = 1; i <= 120; i++)
          if (i.isOdd)
            rt.UserMessage.text('item-$i! ${'界' * 60}')
          else
            rt.ModelMessage(
              model: 'primary',
              textOutput: 'item-$i! ${'x' * 180}',
            ),
        rt.UserMessage.text('follow earlier conditions'),
      ]);
      final sources = <String>[];
      Map<String, dynamic>? saved;
      final engine = AgentContextEngine(
        window: 8192,
        modelIdentity: 'primary',
        checkCancelled: () {},
        summarize: (source, _) async {
          if (sources.isNotEmpty) {
            expect(
              source,
              startsWith('Previous summary: pass ${sources.length}\n'),
            );
          }
          expect(utf8.encode(source).length, lessThan(8192));
          sources.add(source);
          return 'pass ${sources.length}';
        },
        persist: (checkpoint) async {
          saved = {
            ...input.agent.state.toJson(),
            'metadata': {'contextCheckpoint': checkpoint},
          };
        },
      );
      final projected = (await engine.beforeModelCall(input)).request!.messages;
      final checkpoint = saved!['metadata']['contextCheckpoint'] as Map;
      final covered = checkpoint['coveredMessages'] as int;
      expect(covered, greaterThan(60));
      final markers = RegExp(r'item-(\d+)!').allMatches(sources.join('\n'));
      expect(
        markers.map((m) => int.parse(m[1]!)),
        List.generate(covered, (i) => i + 1),
      );
      expect(sources.length, greaterThan(1));
      expect(
        projected.skip(2),
        input.agent.state.history.messages.skip(covered),
      );
      final count = sources.length;
      expect(
        (await engine.beforeModelCall(context([], saved))).request!.messages,
        projected,
      );
      expect(sources, hasLength(count));

      // Older checkpoints may claim messages removed by the old whole-input clip.
      checkpoint['promptVersion'] = 1;
      sources.clear();
      await engine.beforeModelCall(context([], saved));
      expect(sources, hasLength(count));
    },
  );

  test(
    'rolling summaries keep multi-call messages with all their results',
    () async {
      final input = context([
        for (var i = 0; i < 22; i++) ...[
          rt.UserMessage.text('question $i ${'界' * (50 + i)}'),
          ...batch(),
        ],
        rt.UserMessage.text('continue'),
      ]);
      final sources = <String>[];
      late int covered;
      final engine = AgentContextEngine(
        window: 2300,
        modelIdentity: 'primary',
        checkCancelled: () {},
        summarize: (source, _) async {
          sources.add(source);
          return 'saved';
        },
        persist: (checkpoint) async {
          covered = checkpoint['coveredMessages'] as int;
        },
      );
      await engine.beforeModelCall(input);
      expect(sources.length, greaterThan(1));
      for (var result = 3; result <= covered; result += 3) {
        final source = sources.singleWhere((s) => s.contains('#$result '));
        expect(source, contains('#${result - 1} '));
        expect(source, contains('result a'));
        expect(source, contains('result b'));
      }
      expect(covered % 3, isNot(2));
    },
  );

  test(
    'a failed follow-up summary does not persist a partial prefix',
    () async {
      final input = context([
        for (var i = 0; i < 45; i++) rt.UserMessage.text('$i ${'x' * 220}'),
        rt.UserMessage.text('continue'),
      ]);
      var calls = 0;
      final engine = AgentContextEngine(
        window: 4096,
        modelIdentity: 'primary',
        checkCancelled: () {},
        summarize: (source, _) async {
          if (++calls == 2) throw StateError('second pass failed');
          return 'first pass';
        },
        persist: (_) => fail('a partial summary must not be committed'),
      );
      await expectLater(
        Future.sync(() => engine.beforeModelCall(input)),
        throwsStateError,
      );
      expect(calls, 2);
      expect(input.agent.state.metadata, isNot(contains('contextCheckpoint')));
    },
  );

  test(
    'failed summary or cancellation keeps existing checkpoint intact',
    () async {
      for (final cancel in [false, true]) {
        final input = context([
          rt.UserMessage.text('x' * 3000),
          rt.ModelMessage(model: 'p', textOutput: 'old'),
          rt.UserMessage.text('continue'),
        ]);
        input.agent.state.metadata['contextCheckpoint'] = {
          'schemaVersion': 0,
          'old': true,
        };
        var cancelled = false, calls = 0, writes = 0;
        final engine = AgentContextEngine(
          window: 1536,
          modelIdentity: 'p',
          checkCancelled: () {
            if (cancelled) throw StateError('cancelled');
          },
          summarize: (_, _) async {
            calls++;
            if (!cancel) throw StateError('summary failed');
            cancelled = true;
            return 'summary';
          },
          persist: (_) async {
            writes++;
          },
        );
        await expectLater(
          Future.sync(() => engine.beforeModelCall(input)),
          throwsStateError,
        );
        expect(calls, 1);
        expect(writes, 0);
        expect(input.agent.state.metadata['contextCheckpoint']['old'], true);
      }
    },
  );

  test(
    'large tool output and media retain original bytes as scoped readable artifacts',
    () async {
      final temp = await Directory.systemTemp.createTemp('context-archive');
      addTearDown(() => temp.delete(recursive: true));
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final repo = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      final blobs = List<int>.generate(12000, (i) => i % 256);
      final result = rt.TextPart('y' * 10000);
      final input = context([
        rt.UserMessage([
          rt.TextPart('Inspect'),
          rt.ImagePart(base64Encode(blobs), 'image/png'),
        ]),
        rt.ModelMessage(
          model: 'p',
          functionCalls: [
            rt.FunctionCall(id: 'c', name: 'read', arguments: '{}'),
          ],
        ),
        rt.FunctionExecutionResultMessage(
          results: [
            rt.FunctionExecutionResult(
              id: 'c',
              name: 'read',
              content: [result],
            ),
          ],
        ),
        rt.UserMessage.text('Review earlier attachments'),
      ]);
      final engine = AgentContextEngine(
        window: 8192,
        modelIdentity: 'primary',
        checkCancelled: () {},
        summarize: (_, _) => throw StateError('Unexpected summary'),
        persist: (_) async {},
        archive: (source, name, type, bytes) => repo.archiveContextPart(
          agentId: 'a',
          sessionId: 's',
          workspaceId: 'w',
          runId: 'r',
          sourceId: source,
          name: name,
          mediaType: type,
          bytes: bytes,
        ),
      );
      for (var i = 0; i < 2; i++) {
        final projection = (await engine.beforeModelCall(input)).request!;
        expect(
          jsonEncode(
            projection.messages.map((m) => m.toJson()).toList(),
          ).length,
          lessThan(8192 - 512),
        );
      }
      final files = await repo.artifacts.list(
        agentId: 'a',
        sessionId: 's',
        workspaceId: 'w',
      );
      expect(files, hasLength(2));
      final bridge = AgentServicesServer(
        secrets: _Secrets(),
        data: _UnusedServices(),
        localLlm: _UnusedServices(),
        workspaces: repo,
      );
      addTearDown(bridge.close);
      final scoped = AgentServicesClient(
        bridge.bindRun(
          'home-run',
          'a',
          'home',
          allowedTools: {'read_artifact'},
        ),
      );
      addTearDown(scoped.close);
      await scoped.workspaceContext();
      final home = await scoped.archiveContext(
        'tool:big:0',
        'payload.bin',
        'application/octet-stream',
        blobs,
      );
      final page = await scoped.readArtifact('read_artifact', {
        'id': home['id'],
        'offset': 100,
        'limit': 10,
        'base64': true,
      }, '1:read');
      expect(base64Decode(page['content']), blobs.sublist(100, 110));
      expect(page['nextOffset'], 110);
      await expectLater(
        scoped.readArtifact('read_artifact', {'id': files.first.id}, '1:other'),
        throwsA(isA<RemoteAgentError>()),
      );
      final restricted = AgentServicesClient(
        bridge.bindRun('restricted', 'a', 'home', allowedTools: {}),
      );
      addTearDown(restricted.close);
      await restricted.workspaceContext();
      await expectLater(
        restricted.readArtifact('read_artifact', {'id': home['id']}, '1:no'),
        throwsA(isA<RemoteAgentError>()),
      );
      for (final f in files) {
        final bytes = await (await repo.artifacts.open(
          id: f.id,
          agentId: 'a',
          sessionId: 's',
          workspaceId: 'w',
        )).expand((b) => b).toList();
        expect(
          bytes,
          f.mediaType == 'image/png'
              ? blobs
              : utf8.encode(jsonEncode([result.toJson()])),
        );
        await expectLater(
          repo.artifacts.open(
            id: f.id,
            agentId: 'b',
            sessionId: 's',
            workspaceId: 'w',
          ),
          throwsStateError,
        );
      }
    },
  );

  test(
    'vision routes keep the entire current PNG in the provider request',
    () async {
      // This checked-in terminal screenshot is larger than the old 6 KiB cutoff.
      final image = await File(
        '../ssh/media/showcase-1-serverbox.2.png',
      ).readAsBytes();
      expect(image.length, greaterThan(6144));
      final endpoints = <String>[];
      final reserves = <int>[];
      final repo = RemoteLlmRepository(
        secrets: _Secrets(),
        client: MockClient((request) async {
          final data = jsonDecode(request.body) as Map;
          endpoints.add(request.url.host);
          final user = (data['messages'] as List).last as Map;
          final content = user['content'] as List;
          final imagePart = content.singleWhere(
            (p) => p['type'] == 'image_url',
          );
          expect(
            imagePart['image_url']['url'],
            'data:image/png;base64,${base64Encode(image)}',
          );
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'role': 'assistant', 'content': 'Terminal'},
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(repo.dispose);
      const vision = ModelConfig(
        inferenceMode: ChatInferenceMode.remote,
        remoteModel: 'vision',
        remoteAccountId: 0,
        remoteBaseUrl: 'http://vision.test/v1',
        remoteStreamingEnabled: false,
        maxTokens: 256,
      );
      final runtime = ChatAgentRuntime(
        remoteRepository: repo,
        toolExecutor: _CountedTool(),
        reserveGeneration: (_, tokens) async => reserves.add(tokens),
        archiveContextPart: (_, _, _, _) async =>
            throw StateError('Current image archived'),
      );
      final input = UserMessage(
        id: 'input',
        conversationId: 's',
        timestamp: DateTime.utc(2026),
        content: 'Inspect the screenshot',
        imageBytes: image,
      );
      for (final target in [
        vision,
        vision.copyWith(
          remoteBaseUrl: 'http://limited.test/v1',
          remoteModel: 'limited',
          maxImageInputBytes: image.length - 1,
          fallbackTargets: [vision],
        ),
      ]) {
        final events = await runtime
            .runStream(
              runId: 'r',
              sessionId: 's',
              modelConfig: target,
              historyMessages: [input],
              userPrompt: input.content,
              allowedTools: {},
            )
            .toList();
        expect(
          events.last,
          isA<AgentRunCompletedEvent>(),
          reason: events.last.toString(),
        );
      }
      expect(endpoints, ['vision.test', 'vision.test']);
      expect(reserves, hasLength(2));
      expect(
        reserves,
        everyElement(inInclusiveRange(vision.imageTokenReserve, 4096)),
      );
    },
  );

  test(
    'provider fallback switches the actual endpoint and output budget without repeating the tool',
    () async {
      final calls = <Map<String, dynamic>>[];
      final urls = <String>[];
      final client = MockClient((request) async {
        final data = jsonDecode(request.body) as Map<String, dynamic>;
        calls.add(data);
        urls.add(request.url.host);
        if (calls.length == 2) return http.Response('busy', 503);
        final answer = calls.length == 1
            ? {
                'role': 'assistant',
                'content': '',
                'tool_calls': [
                  {
                    'id': 'one',
                    'type': 'function',
                    'function': {
                      'name': 'domain_list_zones',
                      'arguments': '{}',
                    },
                  },
                ],
              }
            : {'role': 'assistant', 'content': 'verified'};
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': answer,
                'finish_reason': calls.length == 1 ? 'tool_calls' : 'stop',
              },
            ],
          }),
          200,
        );
      });
      final repo = RemoteLlmRepository(client: client, secrets: _Secrets());
      addTearDown(repo.dispose);
      const config = ModelConfig(
        inferenceMode: ChatInferenceMode.remote,
        remoteBaseUrl: 'http://primary.test/v1',
        remoteModel: 'primary',
        remoteAccountId: 0,
        maxTokens: 6000,
        remoteStreamingEnabled: false,
        fallbackTargets: [
          ModelConfig(
            inferenceMode: ChatInferenceMode.remote,
            remoteModel: 'text-only',
            acceptsTools: false,
          ),
          ModelConfig(
            inferenceMode: ChatInferenceMode.remote,
            remoteModel: 'secondary',
            remoteAccountId: 0,
            remoteBaseUrl: 'http://secondary.test/v1',
            remoteStreamingEnabled: false,
            contextWindowTokens: 8192,
            maxTokens: 5000,
          ),
        ],
      );
      final exec = _CountedTool();
      final events =
          await ChatAgentRuntime(toolExecutor: exec, remoteRepository: repo)
              .runStream(
                runId: 'r',
                sessionId: 's',
                modelConfig: config,
                historyMessages: const [],
                userPrompt: 'list zones',
                allowedTools: {'domain_list_zones'},
              )
              .toList();
      expect(
        events.last,
        isA<AgentRunCompletedEvent>(),
        reason: events.last.toString(),
      );
      expect(urls, ['primary.test', 'primary.test', 'secondary.test']);
      expect(calls.last['model'], 'secondary');
      expect(
        calls.last['max_tokens'] ?? calls.last['max_completion_tokens'],
        4096,
      );
      expect(
        (calls.last['messages'] as List).last['content'],
        contains('observed once'),
      );
      expect(
        events.whereType<ModelTurnStartedEvent>().last.attemptReason,
        'HTTP 503',
      );
      expect(
        events.whereType<ModelTurnCompletedEvent>().last.modelMessage.model,
        'secondary',
      );
      expect(exec.calls, 1);
    },
  );

  test(
    'partial output is replaced under a fresh provider attempt identity',
    () async {
      final repo = _InterruptedRepository();
      addTearDown(repo.dispose);
      final events =
          await ChatAgentRuntime(
                remoteRepository: repo,
                toolExecutor: _CountedTool(),
              )
              .runStream(
                runId: 'r',
                sessionId: 's',
                historyMessages: const [],
                userPrompt: 'hello',
                allowedTools: {},
                modelConfig: const ModelConfig(
                  inferenceMode: ChatInferenceMode.remote,
                  remoteModel: 'first',
                  fallbackTargets: [
                    ModelConfig(
                      inferenceMode: ChatInferenceMode.remote,
                      remoteModel: 'second',
                    ),
                  ],
                ),
              )
              .toList();
      expect(events.last, isA<AgentRunCompletedEvent>());
      final starts = events.whereType<ModelTurnStartedEvent>().toList();
      expect(starts, hasLength(2));
      expect(starts.last.replacesMessageId, starts.first.messageId);
      expect(starts.last.messageId, isNot(starts.first.messageId));
      expect(starts.last.attemptReason, 'Provider connection interrupted');
      final message = events.whereType<ModelTurnCompletedEvent>().single;
      expect(message.modelMessage.textOutput, 'complete');
      expect(message.modelMessage.thought ?? '', isEmpty);
      expect(message.message?.id, starts.last.messageId);
      expect(repo.models, ['first', 'second']);
    },
  );

  test(
    'fallback cannot transmit a local prompt to cloud without consent',
    () async {
      final repo = _InterruptedRepository();
      addTearDown(repo.dispose);
      final events =
          await ChatAgentRuntime(
                remoteRepository: repo,
                toolExecutor: _CountedTool(),
              )
              .runStream(
                runId: 'r',
                sessionId: 's',
                historyMessages: const [],
                userPrompt: 'list zones',
                allowedTools: {'domain_list_zones'},
                modelConfig: const ModelConfig(
                  inferenceMode: ChatInferenceMode.local,
                  acceptsTools: false,
                  fallbackTargets: [
                    ModelConfig(
                      inferenceMode: ChatInferenceMode.remote,
                      remoteModel: 'cloud',
                    ),
                  ],
                ),
              )
              .toList();
      expect(events.last, isA<AgentRunFailedEvent>());
      expect(repo.models, isEmpty);
    },
  );
}
