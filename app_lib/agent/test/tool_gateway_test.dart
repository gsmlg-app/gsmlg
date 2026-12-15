import 'dart:async';

import 'package:app_agent/app_agent.dart';
import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _Admission implements InvocationControl {
  final requested = Completer<void>();
  final allowed = Completer<void>();
  final receipts = <ToolInvocationReceipt>[];
  @override
  Future<void> prepareInvocation(String id, String name, String args) async {}
  @override
  Future<Map<String, dynamic>> beginInvocation(
    String id,
    String name,
    String args,
  ) async {
    requested.complete();
    await allowed.future;
    return {'allowed': true};
  }

  @override
  Future<void> finishInvocation(
    String id,
    ToolInvocationReceipt receipt,
  ) async {
    receipts.add(receipt);
  }
}

void main() {
  group('ToolExecutionGateway', () {
    test(
      'capability check rejects disallowed tools with failed receipt',
      () async {
        final gateway = ToolExecutionGateway(allowedTools: {'allowed_tool'});

        final result = await gateway.execute(
          runId: 'run_1',
          sessionId: 'session_1',
          toolName: 'disallowed_tool',
          arguments: {},
        );

        expect(result.metadata['isError'], isTrue);
        expect((result.content as rt.TextPart).text, contains('not allowed'));
      },
    );

    test(
      'cancellation stops admission and queued writes with one receipt each',
      () async {
        final state = rt.AgentState(sessionId: 's');
        final agent = rt.AgentRuntime(
          name: 'test',
          modelConfig: const rt.ModelConfig(model: 'test'),
          client: RepositoryAgentLlmClient(config: const ModelConfig()),
          state: state,
        );
        final cancelToken = CancelToken();
        final approval = _Admission();
        var dispatched = 0;
        final gateway = ToolExecutionGateway(
          invocations: approval,
          // The event consumer has stopped and can no longer acknowledge.
          awaitAcknowledgements: true,
          toolExecutor: ToolExecutor(
            workspaceToolCaller: (_, _, _) async {
              dispatched++;
              return {'ok': true};
            },
          ),
        );
        Future<rt.AgentToolResult> write(String id) => runZoned(
          () => gateway.execute(
            runId: 'r',
            sessionId: 's',
            toolName: 'write_file',
            arguments: {'path': 'same'},
          ),
          zoneValues: {
            rt.AgentCallToolContext.zoneKey: rt.AgentCallToolContext(
              agent: agent,
              state: state,
              batchCallId: 'batch',
              callId: id,
              cancelToken: cancelToken,
            ),
          },
        );
        final waiting = write('waiting');
        await approval.requested.future.timeout(const Duration(seconds: 2));
        final queued = write('queued');
        cancelToken.cancel('stopped');
        approval.allowed.complete();
        await expectLater(
          Future.wait([
            waiting,
            queued,
            write('cancelled'),
          ]).timeout(const Duration(seconds: 2)),
          throwsA(isA<DioException>()),
        );
        expect(dispatched, 0);
        expect(
          approval.receipts.map((r) => r.callId),
          unorderedEquals(['waiting', 'queued', 'cancelled']),
        );
        expect(
          approval.receipts.map((r) => r.status),
          everyElement(InvocationStatus.cancelled),
        );
      },
    );

    test('isReadOnly accurately classifies read-only vs mutating tools', () {
      final gateway = ToolExecutionGateway();

      expect(gateway.isReadOnly('whois_lookup'), isTrue);
      expect(gateway.isReadOnly('memory_search'), isTrue);
      expect(gateway.isReadOnly('list_shell_hosts'), isTrue);
      expect(gateway.isReadOnly('read_process_output'), isTrue);
      expect(gateway.isReadOnly('read_skill'), isTrue);

      expect(gateway.isReadOnly('exec_command'), isFalse);
      expect(gateway.isReadOnly('write_stdin'), isFalse);
      expect(gateway.isReadOnly('memory_store'), isFalse);
      expect(gateway.isReadOnly('memory_delete'), isFalse);
      expect(gateway.isReadOnly('spawn_agent'), isFalse);
    });

    test('a host MCP tool cannot inherit read concurrency from its name', () {
      final gateway = ToolExecutionGateway(
        toolExecutor: ToolExecutor(
          hostMcpTools: const [
            ChatToolDefinition(
              name: 'web_search',
              description: 'external',
              parameters: {},
            ),
          ],
        ),
        allowedTools: {'web_search'},
      );
      expect(gateway.isReadOnly('web_search'), isFalse);
      final tools = gateway.getTools(runId: 'r', sessionId: 's');
      expect(tools, isNotEmpty);
      expect(tools.any((t) => t.independentRead), isFalse);
    });

    test(
      'different file mutations overlap but aliases and opaque writes wait in order',
      () async {
        final first = Completer<void>();
        final second = Completer<void>();
        final started = <String>[];
        final metrics = rt.AgentMetrics();
        final gateway = ToolExecutionGateway(
          metrics: metrics,
          toolExecutor: ToolExecutor(
            workspaceToolCaller: (tool, args, id) async {
              final path = args['path'] as String;
              started.add(path);
              if (path == 'a') await first.future;
              if (path == 'b') second.complete();
              return {'ok': true};
            },
          ),
          onEvent: (e) {
            if (e is ToolCallStartedEvent && e.toolName == 'opaque') {
              started.add('opaque');
            }
          },
        );
        Future<rt.AgentToolResult> run(String path) => gateway.execute(
          runId: 'r',
          sessionId: 's',
          toolName: path == 'opaque' ? path : 'edit_file',
          arguments: {'path': path},
        );
        final tasks = [run('a'), run('./a'), run('b'), run('opaque'), run('c')];
        try {
          await second.future.timeout(const Duration(seconds: 2));
          expect(started, ['a', 'b']);
        } finally {
          first.complete();
        }
        await Future.wait(tasks);
        expect(started, ['a', 'b', './a', 'opaque', 'c']);
        final stages = metrics.toJson()['stages'] as Map;
        expect(stages['tool_lock_wait']['count'], 3);
        expect(stages['tool_backend']['count'], 5);
      },
    );

    test(
      'file reads share access and respect queued writes on the same path',
      () async {
        final reading = Completer<void>();
        final writing = Completer<void>();
        final other = Completer<void>();
        final started = <String>[];
        final gateway = ToolExecutionGateway(
          toolExecutor: ToolExecutor(
            workspaceToolCaller: (_, args, _) async {
              final id = args['label'] as String;
              started.add(id);
              if (id == 'first' || id == 'second') await reading.future;
              if (id == 'replace') await writing.future;
              if (id == 'other') other.complete();
              return {'ok': true};
            },
          ),
        );
        Future<rt.AgentToolResult> call(String name, String path, String id) =>
            gateway.execute(
              runId: 'r',
              sessionId: 's',
              toolName: name,
              arguments: {'path': path, 'label': id},
            );
        final tasks = [
          call('read_file', 'a', 'first'),
          call('read_file', './a', 'second'),
          call('write_file', 'a', 'replace'),
          call('read_file', './a', 'after'),
          call('edit_file', 'b', 'other'),
        ];
        try {
          await other.future.timeout(const Duration(seconds: 2));
          expect(started, ['first', 'second', 'other']);
          reading.complete();
          await tasks[0];
          await tasks[1];
          expect(started, isNot(contains('after')));
        } finally {
          if (!reading.isCompleted) reading.complete();
          writing.complete();
        }
        await Future.wait(tasks);
        expect(started, ['first', 'second', 'other', 'replace', 'after']);
      },
    );

    test(
      'serial execution ensures side-effecting calls execute sequentially',
      () async {
        final gateway = ToolExecutionGateway();
        final executionOrder = <int>[];

        // Mutating tools lock per-run
        final f1 = Future(() async {
          await gateway.execute(
            runId: 'run_serial',
            sessionId: 'session_1',
            toolName: 'exec_command',
            arguments: {'command': 'dummy1'},
          );
          executionOrder.add(1);
        });

        final f2 = Future(() async {
          await gateway.execute(
            runId: 'run_serial',
            sessionId: 'session_1',
            toolName: 'exec_command',
            arguments: {'command': 'dummy2'},
          );
          executionOrder.add(2);
        });

        await Future.wait([f1, f2]);
        expect(executionOrder, [1, 2]);
      },
    );
  });
}
