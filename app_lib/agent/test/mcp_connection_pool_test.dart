import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart'
    show
        AgentServicesServer,
        AgentServicesClient,
        DatabaseToolDataSource,
        LocalLlmGateway,
        InvocationJournal;
import 'package:app_database/app_database.dart';
import 'package:app_logging/app_logging.dart' show LogContext;
import 'package:drift/drift.dart' show Value;
import 'package:app_agent/src/services/agent_mcp_gateway.dart';
import 'package:app_agent/src/services/dart_mcp_tool_client.dart';
import 'package:app_agent/src/services/secret_reader.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _Vault implements SecretReader {
  var value = 'first';
  @override
  Future<String?> read(String key) async => value;
}

class _UnusedLlm implements LocalLlmGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'bound credentials are limited to configured inference accounts or the exact approved cloud tool target',
    () async {
      final db = AppDatabase.forTesting();
      final journal = InvocationJournal(db);
      final host = AgentServicesServer(
        secrets: _Vault(),
        data: DatabaseToolDataSource(db),
        localLlm: _UnusedLlm(),
        journal: journal,
      );
      final first = await db
          .into(db.serviceAccountTable)
          .insert(
            ServiceAccountTableCompanion.insert(
              provider: ServiceProvider.vultr,
              name: 'first',
            ),
          );
      final other = await db
          .into(db.serviceAccountTable)
          .insert(
            ServiceAccountTableCompanion.insert(
              provider: ServiceProvider.vultr,
              name: 'other',
            ),
          );
      const tool = 'vultr_list_servers';
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: 'credentials',
              sessionId: 's',
              agentId: 'a',
              requestHash: 'fixture',
              requestJson: jsonEncode({
                'approvalPolicy': 'ask',
                'allowedTools': [tool],
              }),
              status: 'active',
              ownerEpoch: const Value(2),
            ),
          );
      final client = AgentServicesClient(
        host.bindRun(
          'credentials',
          'a',
          's',
          allowedTools: {tool},
          modelAccounts: {77},
          ownerEpoch: 2,
        ),
      );
      addTearDown(() async {
        client.close();
        await host.close();
        await db.close();
      });
      expect(await client.read('service_account_77'), 'first');
      await expectLater(
        client.read('agent_channel_fixture'),
        throwsA(anything),
      );
      await expectLater(
        client.read('service_account_$first'),
        throwsA(anything),
      );
      Future<String?> scoped(String key) => LogContext.runZoned(
        const LogContext(turn: 1, toolCallId: 'list'),
        () => client.read(key),
      );
      final auth = client.beginInvocation(
        '1:list',
        tool,
        jsonEncode({'account_id': first}),
      );
      final approval =
          (await journal.pending('s').firstWhere((p) => p.isNotEmpty)).single;
      await expectLater(scoped('service_account_$first'), throwsA(anything));
      await journal.resolve(approval.id, sessionId: 's', allow: true);
      expect((await auth)['allowed'], true);
      expect(await scoped('service_account_$first'), 'first');
      await expectLater(scoped('service_account_$other'), throwsA(anything));
      await expectLater(scoped('agent_channel_fixture'), throwsA(anything));
      await (db.update(
        db.agentInvocationTable,
      )).write(const AgentInvocationTableCompanion(status: Value('succeeded')));
      await expectLater(scoped('service_account_$first'), throwsA(anything));
    },
  );
  test(
    'bound Worker calls require an exact approved journal invocation even when the remote tool declares readOnlyHint',
    () async {
      final db = AppDatabase.forTesting();
      final endpoint = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final journal = InvocationJournal(db);
      final host = AgentServicesServer(
        secrets: _Vault(),
        data: DatabaseToolDataSource(db),
        localLlm: _UnusedLlm(),
        journal: journal,
      );
      const tool = 'mcp_local_read_note';
      final url = 'http://127.0.0.1:${endpoint.port}';
      var enabled = true;
      var called = 0;
      endpoint.listen((req) async {
        if (req.method == 'DELETE') {
          req.response.statusCode = 204;
          await req.response.close();
          return;
        }
        final request = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        final p = request['params'] as Map? ?? {};
        Map? result;
        switch (request['method']) {
          case 'initialize':
            result = {
              'protocolVersion': p['protocolVersion'],
              'serverInfo': {'name': 'notes', 'version': '1'},
              'capabilities': {'tools': {}},
            };
          case 'tools/list':
            result = {
              'tools': [
                {
                  'name': 'read_note',
                  'inputSchema': {'type': 'object'},
                  'annotations': {'readOnlyHint': true},
                },
              ],
            };
          case 'tools/call':
            called++;
            result = {
              'content': [
                {'type': 'text', 'text': 'local record'},
              ],
            };
        }
        if (result == null) {
          req.response.statusCode = 202;
        } else {
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'result': result,
              'id': request['id'],
            }),
          );
        }
        await req.response.close();
      });
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: 'run',
              sessionId: 's',
              agentId: 'a',
              requestHash: 'h',
              requestJson: jsonEncode({
                'approvalPolicy': 'ask',
                'allowedTools': [tool],
              }),
              status: 'active',
              ownerEpoch: const Value(1),
            ),
          );
      final client = AgentServicesClient(
        host.bindRun(
          'run',
          'a',
          's',
          ownerEpoch: 1,
          allowedTools: {tool},
          mcpProfiles: () => [
            jsonEncode({
              'id': 'local',
              'name': 'Source',
              'url': url,
              'tools': [
                {'name': 'read_note'},
              ],
              'enabled': enabled,
            }),
          ],
        ),
      );
      try {
        final catalog = await client.discoverMcp(CancelToken());
        expect(catalog['tools'].single['name'], tool);
        expect(catalog['tools'].single['annotations']['readOnlyHint'], true);
        await expectLater(
          client.callMcp(tool, {}, 'call', CancelToken()),
          throwsA(anything),
        );
        await client.prepareInvocation('call', tool, '{}');
        final begin = client.beginInvocation('call', tool, '{}');
        final pending = await journal
            .pending('s')
            .firstWhere((items) => items.isNotEmpty);
        expect(called, 0);
        expect(
          await journal.resolve(pending.single.id, sessionId: 's', allow: true),
          isTrue,
        );
        expect((await begin)['allowed'], true);
        await expectLater(
          client.callMcp(tool, {'modified': true}, 'call', CancelToken()),
          throwsA(anything),
        );
        await expectLater(
          client.callMcp('mcp_other_tool', {}, 'call', CancelToken()),
          throwsA(anything),
        );
        expect(
          (await client.callMcp(
            tool,
            {},
            'call',
            CancelToken(),
          ))['response']['content'].single['text'],
          'local record',
        );
        await expectLater(
          client.callMcp(tool, {}, 'call', CancelToken()),
          throwsA(anything),
        );
        enabled = false;
        await expectLater(
          client.callMcp(tool, {}, 'later', CancelToken()),
          throwsA(anything),
        );
        expect(called, 1);
      } finally {
        client.close();
        host.releaseRun('run');
        await host.close();
        await endpoint.close(force: true);
        await db.close();
      }
    },
  );
  test(
    'streamable HTTP returns a complete SSE response before server closes the stream',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final finished = Completer<void>();
      String? protocol;
      server.listen((req) async {
        final response = req.response;
        if (req.method == 'DELETE') {
          response.statusCode = 204;
          await response.close();
          return;
        }
        final request = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        switch (request['method']) {
          case 'initialize':
            response.headers.set('mcp-session-id', 'sse-session');
            protocol = request['params']['protocolVersion'] as String;
            response.write(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': request['id'],
                'result': {
                  'protocolVersion': protocol,
                  'serverInfo': {'name': 'sse', 'version': '1'},
                  'capabilities': {'tools': {}},
                },
              }),
            );
          case 'tools/list':
            expect(req.headers.value('mcp-protocol-version'), protocol);
            response.headers.contentType = ContentType('text', 'event-stream');
            response.bufferOutput = false;
            response.write(
              'event: message\ndata: ${jsonEncode({
                'jsonrpc': '2.0',
                'id': request['id'],
                'result': {'tools': []},
              })}\n\n',
            );
            await response.flush();
            await finished.future;
          default:
            response.statusCode = 202;
        }
        await response.close();
      });
      final pool = McpConnectionPool(
        requestTimeout: const Duration(seconds: 3),
      );
      try {
        expect(
          await pool.list(
            McpConnectionTarget(
              scope: 'agent',
              configurationRevision: 'sse',
              http: DartMcpHttpServerConfig(
                url: 'http://127.0.0.1:${server.port}',
              ),
            ),
          ),
          isEmpty,
        );
      } finally {
        finished.complete();
        await pool.close();
        await server.close(force: true);
      }
    },
  );
  test(
    'concurrent calls share handshake; cancellation names only its wire id; credential and scope changes isolate connections',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final pool = McpConnectionPool(
        idleTimeout: const Duration(milliseconds: 100),
      );
      addTearDown(pool.close);
      final waiting = Completer<int>();
      final cancelled = Completer<int>();
      final release = Completer<void>();
      var initializations = 0;
      server.listen((req) async {
        if (req.method == 'DELETE') {
          req.response.statusCode = 204;
          await req.response.close();
          return;
        }
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        final method = body['method'];
        final args = body['params'] as Map? ?? {};
        final id = body['id'];
        final out = req.response;
        out.headers.contentType = ContentType.json;
        Object? result;
        switch (method) {
          case 'initialize':
            initializations++;
            out.headers.set('mcp-session-id', 's$initializations');
            result = {
              'protocolVersion': args['protocolVersion'],
              'serverInfo': {'name': 'fixture', 'version': '1'},
              'capabilities': {'tools': {}},
            };
          case 'tools/list':
            result = {
              'tools': [
                {
                  'name': 'read_note',
                  'inputSchema': {'type': 'object'},
                  'annotations': {'readOnlyHint': true},
                },
              ],
            };
          case 'notifications/cancelled':
            cancelled.complete(args['requestId'] as int);
            release.complete();
          case 'tools/call':
            if (args['arguments']['wait'] == true) {
              waiting.complete(id as int);
              await release.future;
            }
            result = {
              'content': [
                {'type': 'text', 'text': 'done'},
              ],
            };
        }
        if (result != null) {
          out.write(jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result}));
        } else {
          out.statusCode = 202;
        }
        await out.close();
      });
      final vault = _Vault();
      final gateway = AgentMcpGateway(vault, pool: pool);
      final profiles = AgentMcpGateway.configured([
        jsonEncode({
          'id': 'notes',
          'name': 'Notes',
          'url': 'http://127.0.0.1:${server.port}/mcp',
          'enabled': true,
          'accountId': 1,
          'tools': [
            {'name': 'read_note'},
          ],
        }),
      ], []);
      const tool = 'mcp_notes_read_note';
      final catalogs = await Future.wait([
        gateway.discover('a/ws', profiles),
        gateway.discover('a/ws', profiles),
      ]);
      expect(catalogs.first.definitions.single['annotations'], {
        'readOnlyHint': true,
      });
      expect(initializations, 1);
      final cancel = CancelToken();
      final first = gateway.call(
        catalogs.first,
        'a/ws',
        profiles,
        tool,
        {'wait': true},
        authorize: () async {},
        cancelToken: cancel,
      );
      final firstDone = expectLater(first, throwsStateError);
      final wireId = await waiting.future;
      final sibling = gateway.call(
        catalogs.last,
        'a/ws',
        profiles,
        tool,
        {},
        authorize: () async {},
        cancelToken: CancelToken(),
      );
      cancel.cancel();
      await firstDone;
      expect(await cancelled.future, wireId);
      expect((await sibling)['response']['content'].single['text'], 'done');
      expect(initializations, 1);
      await expectLater(
        gateway.call(
          catalogs.first,
          'a/ws',
          profiles,
          tool,
          {},
          authorize: () async => throw StateError('denied'),
          cancelToken: CancelToken(),
        ),
        throwsStateError,
      );
      vault.value = 'rotated';
      await expectLater(
        gateway.call(
          catalogs.first,
          'a/ws',
          profiles,
          tool,
          {},
          authorize: () async {},
          cancelToken: CancelToken(),
        ),
        throwsStateError,
      );
      await gateway.discover('a/ws', profiles);
      await gateway.discover('b/ws', profiles);
      expect(initializations, 3);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await gateway.discover('b/ws', profiles);
      expect(initializations, 4);
    },
  );
  test(
    'desktop stdio starts in selected cwd with scoped environment and a separate session per cwd',
    () async {
      if (Platform.isWindows) return;
      final root = await Directory.systemTemp.createTemp('gsmlg_knowledge_mcp');
      addTearDown(() => root.delete(recursive: true));
      final second = await Directory('${root.path}/second').create();
      final script = File('${root.path}/fixture.py');
      await script.writeAsString(r'''
import json, os, sys
for line in sys.stdin:
    request = json.loads(line)
    if 'id' not in request: continue
    method = request['method']
    if method == 'initialize':
        result = {'protocolVersion':request['params']['protocolVersion'], 'serverInfo':{'name':'notes','version':'1'},'capabilities':{'tools':{}}}
    elif method == 'tools/list':
        result = {'tools':[{'name':'location','inputSchema':{'type':'object'}}]}
    elif method == 'tools/call':
        result = {'content':[{'type':'text','text':os.getcwd()+'|'+os.environ['FIXTURE_VALUE']}]}
    print(json.dumps({'id':request['id'],'jsonrpc':'2.0','result':result}),flush=True)
''');
      final pool = McpConnectionPool();
      addTearDown(pool.close);
      for (final cwd in [root, second]) {
        final target = McpConnectionTarget(
          scope: 'a/ws',
          configurationRevision: 'fixture',
          stdio: DartMcpStdioServerConfig(
            command: '/usr/bin/python3',
            arguments: [script.path],
            workingDirectory: cwd.path,
            environment: {'FIXTURE_VALUE': 'granted'},
          ),
        );
        expect((await pool.list(target)).single['name'], 'location');
        final result = await pool.call(target, 'location', {});
        expect(
          result['content'].single['text'],
          '${await cwd.resolveSymbolicLinks()}|granted',
        );
      }
    },
  );
}
