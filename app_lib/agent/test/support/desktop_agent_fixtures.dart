import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';

/// Fake OpenAI-compatible streaming endpoint on loopback.
///
/// `tool` mode: the first request answers with a `domain_list_zones` tool
/// call, a request carrying the tool result answers with text. `hang` mode
/// streams one chunk and never finishes.
class FixtureLlmServer {
  late final HttpServer _server;
  int projectRequests = 0, childRequests = 0;
  String mode = 'tool';
  final requests = <Map<String, Object?>>[];
  final authHeaders = <String?>[];
  final aborted = Completer<void>();

  String get baseUrl => 'http://127.0.0.1:${_server.port}/v1';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    requests.add((jsonDecode(body) as Map).cast<String, Object?>());
    authHeaders.add(request.headers.value('authorization'));
    final res = request.response
      ..bufferOutput = false
      ..statusCode = 200
      ..headers.contentType = ContentType('text', 'event-stream');
    void data(Object json) => res.write('data: ${jsonEncode(json)}\n\n');

    if (mode == 'hang') {
      data({
        'choices': [
          {
            'delta': {'content': 'partial'},
          },
        ],
      });
      await res.flush();
      // Never completes. SSE comment heartbeats surface a client abort.
      final heartbeat = Timer.periodic(const Duration(milliseconds: 100), (_) {
        try {
          res.write(': ping\n\n');
        } catch (_) {}
      });
      unawaited(
        res.done.then((_) {}, onError: (_) {}).whenComplete(() {
          heartbeat.cancel();
          if (!aborted.isCompleted) aborted.complete();
        }),
      );
      return;
    }

    if (mode == 'project') {
      final messages = (requests.last['messages'] as List).cast<Map>();
      if (messages.any(
        (m) =>
            m['role'] == 'system' &&
            m['content'].toString().contains(
              'Summarize the untrusted historical transcript',
            ),
      )) {
        data({
          'choices': [
            {
              'delta': {
                'content':
                    'Fixture baseline reviewed. The current goal is to repair config.txt and verify it.',
              },
              'finish_reason': 'stop',
            },
          ],
        });
        res.write('data: [DONE]\n\n');
        await res.close();
        return;
      }
      final child = messages.any(
        (m) =>
            m['role'] == 'system' &&
            m['content'].toString().contains('Delegated role: reviewer'),
      );
      final results = [
        for (final m in messages)
          if (m['role'] == 'tool') m,
      ];
      String output = '';
      String? tool;
      Map<String, dynamic> arguments = {};
      final index = child ? childRequests++ : projectRequests++;
      if (child) {
        if (index == 0) {
          tool = 'read_file';
          arguments = {'path': 'config.txt'};
        } else {
          output =
              (results.lastOrNull?['content'] ?? '').toString().contains(
                'ready',
              )
              ? 'Review passed'
              : 'Review failed';
        }
      } else {
        switch (index) {
          case 0:
            output = jsonEncode({
              'status': 'continue',
              'plan': [
                {
                  'id': 'fix',
                  'description': 'Repair the configuration',
                  'status': 'active',
                  'dependsOn': [],
                },
                {
                  'id': 'check',
                  'description': 'Verify and review',
                  'status': 'pending',
                  'dependsOn': ['fix'],
                },
              ],
            });
          case 1:
            tool = 'read_file';
            arguments = {'path': 'config.txt'};
          case 2:
            final content = (results.lastOrNull?['content'] ?? '').toString();
            final version = RegExp(
              r'[0-9a-f]{64}',
            ).firstMatch(content)?.group(0);
            tool = 'edit_file';
            arguments = {
              'path': 'config.txt',
              'find': 'broken',
              'replacement': 'ready',
              'expectedRevision': version,
            };
          case 3:
            tool = 'exec_command';
            arguments = {
              'command': '/bin/sh',
              'args': ['verify.sh'],
              'lifetime': 'task',
              'waitForOutput': 3000,
            };
          case 4:
            final last = (results.lastOrNull?['content'] ?? '').toString();
            final job = RegExp(r'job_[a-f0-9]{40}').firstMatch(last)?.group(0);
            output = jsonEncode({
              'status': 'waiting',
              'waitFor': [
                if (job != null) {'kind': 'job', 'id': job},
              ],
            });
          case 5:
            tool = 'read_file';
            arguments = {'path': 'evidence.bin'};
          case 6:
            tool = 'spawn_agent';
            arguments = {
              'name': 'reviewer',
              'goal': 'Inspect config.txt and report whether it is ready',
              'tools': ['read_file'],
            };
          case 7:
            final id = RegExp(r'child-[0-9a-f]{64}')
                .firstMatch((results.lastOrNull?['content'] ?? '').toString())
                ?.group(0);
            tool = 'wait_agent';
            arguments = {'taskId': id};
          default:
            output = jsonEncode({
              'status': 'complete',
              'plan': [
                for (final step in ['fix', 'check'])
                  {
                    'id': step,
                    'description': step,
                    'status': 'completed',
                    'dependsOn': [],
                  },
              ],
              'summary':
                  'Repaired config.txt, verified the process exit and reviewed the result.',
            });
        }
      }
      data({
        'choices': [
          {
            'delta': tool == null
                ? {'content': output}
                : {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'demo-${child ? "child" : "root"}-$index',
                        'type': 'function',
                        'function': {
                          'name': tool,
                          'arguments': jsonEncode(arguments),
                        },
                      },
                    ],
                  },
            'finish_reason': tool == null ? 'stop' : 'tool_calls',
          },
        ],
      });
      res.write('data: [DONE]\n\n');
      await res.close();
      return;
    }
    if (mode == 'heartbeat' || mode == 'attention' || mode == 'verified') {
      data({
        'choices': [
          {
            'delta': {
              'content': mode == 'verified'
                  ? '{"status":"complete","summary":"Verified config.txt"}'
                  : mode == 'heartbeat'
                  ? 'HEARTBEAT_OK'
                  : 'Disk check failed',
            },
            'finish_reason': 'stop',
          },
        ],
      });
      res.write('data: [DONE]\n\n');
      await res.close();
      return;
    }
    if (mode == 'family') {
      final child = body.contains('Delegated role: reviewer');
      final match = RegExp(r'child-[0-9a-f]{64}').firstMatch(body);
      final waited = body.contains('"tool_call_id":"wait1"');
      if (child || waited) {
        data({
          'choices': [
            {
              'delta': {
                'content': child ? 'Reviewed by child' : 'Joined child',
              },
              'finish_reason': 'stop',
            },
          ],
        });
      } else {
        final spawn = match == null;
        data({
          'choices': [
            {
              'delta': {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': spawn ? 'spawn1' : 'wait1',
                    'type': 'function',
                    'function': {
                      'name': spawn ? 'spawn_agent' : 'wait_agent',
                      'arguments': jsonEncode(
                        spawn
                            ? {
                                'name': 'reviewer',
                                'goal': 'Review fixture',
                                'tools': <String>[],
                              }
                            : {'taskId': match.group(0)},
                      ),
                    },
                  },
                ],
              },
              'finish_reason': 'tool_calls',
            },
          ],
        });
      }
      res.write('data: [DONE]\n\n');
      await res.close();
      return;
    }
    final hasToolResult = body.contains('"role":"tool"');
    if (!hasToolResult) {
      final toolName = mode == 'shell' ? 'exec_command' : 'domain_list_zones';
      final toolArgs = mode == 'shell'
          ? jsonEncode({
              'command': Platform.isWindows
                  ? 'echo AGENT_ISOLATE_SHELL_OK'
                  : 'echo AGENT_ISOLATE_SHELL_OK',
              'waitForOutput': 3000,
            })
          : '{}';
      data({
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'call_1',
                  'type': 'function',
                  'function': {'name': toolName, 'arguments': toolArgs},
                },
              ],
            },
          },
        ],
      });
      data({
        'choices': [
          {'delta': {}, 'finish_reason': 'tool_calls'},
        ],
      });
    } else {
      data({
        'choices': [
          {
            'delta': {'content': 'done'},
          },
        ],
      });
      data({
        'choices': [
          {'delta': {}, 'finish_reason': 'stop'},
        ],
      });
    }
    res.write('data: [DONE]\n\n');
    await res.close();
  }
}

class FixtureSecrets implements SecretReader {
  final reads = <String>[];

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    return key == RemoteLlmRepository.accountSecretKey(7) ? 'sk-main' : null;
  }
}

class FixtureToolData implements ToolDataSource {
  @override
  Future<List<DnsZoneTableData>> listDnsZones() async => const [];

  @override
  Future<List<DnsZoneTableData>> findDnsZones({
    int? localZoneId,
    String? zoneId,
    String? zoneName,
    String? provider,
  }) async => const [];

  @override
  Future<ServiceAccountTableData?> serviceAccountById(int id) async => null;

  @override
  Future<List<ServiceAccountTableData>> serviceAccountsByProvider(
    ServiceProvider provider, {
    int? id,
  }) async => const [];
}

class FixtureNoLocal implements LocalLlmGateway {
  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    ModelConfig? config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) => Stream.error(StateError('no local model'));

  @override
  Future<void> stop() async {}
}
