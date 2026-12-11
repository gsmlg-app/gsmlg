import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

class _Vault implements VaultRepository {
  final data = <String, String>{};
  @override
  Future<void> write({required String key, required String value}) async {
    data[key] = value;
  }

  @override
  Future<String?> read({required String key}) async => data[key];
  @override
  Future<void> delete({required String key}) async {
    data.remove(key);
  }

  @override
  Future<bool> containsKey({required String key}) async =>
      data.containsKey(key);
  @override
  Future<void> deleteAll() async => data.clear();
  @override
  Future<Map<String, String>> readAll() async => Map.of(data);
}

void main() {
  late AppDatabase db;
  late _Vault vault;
  late InvocationJournal journal;
  late HttpServer endpoint;
  late Uri url;
  late AgentChannels channels;
  late List<Map> updates, sent;
  var failDelivery = false;
  var time = DateTime.utc(2026, 12, 11);
  setUp(() async {
    db = AppDatabase.forTesting();
    vault = _Vault();
    journal = InvocationJournal(db);
    updates = [];
    sent = [];
    failDelivery = false;
    endpoint = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${endpoint.port}');
    channels = AgentChannels(
      db,
      vault,
      journal,
      telegram: url,
      now: () => time,
    );
    await db.customStatement(
      "INSERT INTO chat_conversation_table (id,agent_id,title) VALUES ('session','agent','fixture')",
    );
    await db
        .into(db.agentRunTable)
        .insert(
          AgentRunTableCompanion.insert(
            runId: 'local-run',
            agentId: 'agent',
            sessionId: 'session',
            status: 'active',
            requestHash: 'fixture',
            requestJson: '{}',
            ownerEpoch: const Value(1),
          ),
        );
    endpoint.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final body = jsonDecode(text) as Map;
      final method = req.uri.pathSegments.last;
      sent.add({
        'method': method,
        'payload': body,
        'key': req.headers.value('idempotency-key'),
        'signature': req.headers.value('x-gsmlg-signature'),
      });
      final reply = req.response;
      reply.headers.contentType = ContentType.json;
      if (failDelivery && method == 'receiver') {
        reply.statusCode = 503;
      } else if (method == 'getUpdates') {
        reply.write(
          jsonEncode({
            'ok': true,
            'result': updates
                .where((u) => u['update_id'] >= body['offset'])
                .toList(),
          }),
        );
      } else if (method == 'sendMessage') {
        reply.write(
          jsonEncode({
            'ok': true,
            'result': {'message_id': 42},
          }),
        );
      } else if (method == 'answerCallbackQuery') {
        reply.write(jsonEncode({'ok': true, 'result': true}));
      } else {
        reply.write(jsonEncode({'id': 'reply-12'}));
      }
      await reply.close();
    });
  });
  tearDown(() async {
    await channels.close();
    await endpoint.close(force: true);
    await db.close();
  });
  test(
    'signed webhook returns durable acceptance and retries only the delivery',
    () async {
      const secret = 'local-fixture-signature-key';
      final channel = await channels.configure(
        agentId: 'agent',
        sessionId: 'session',
        transport: 'webhook',
        secret: secret,
        endpoint: url.resolve('/receiver'),
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(channels.handleWebhook);
      addTearDown(() => server.close(force: true));
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<int> post(
        String key,
        String value, {
        bool fake = false,
        int seconds = 0,
      }) async {
        final req = await client.postUrl(
          Uri.parse(
            'http://127.0.0.1:${server.port}/v1/channels/webhook/$channel',
          ),
        );
        final stamp = (time.millisecondsSinceEpoch ~/ 1000 + seconds)
            .toString();
        req.headers.set('idempotency-key', key);
        req.headers.set('x-gsmlg-timestamp', stamp);
        req.headers.set(
          'x-gsmlg-signature',
          fake
              ? 'bad'
              : AgentChannels.signature(
                  secret,
                  channel,
                  stamp,
                  key,
                  utf8.encode(value),
                ),
        );
        req.write(value);
        final res = await req.close();
        await res.drain<void>();
        return res.statusCode;
      }

      expect(await post('1', '{"op":"status"}', fake: true), 401);
      expect(await post('1', '{"op":"status"}', seconds: -500), 401);
      expect(await post('1', '{"op":"status","session":"other"}'), 400);
      final simultaneous = await Future.wait([
        post('1', '{"op":"status"}'),
        post('1', '{"op":"status"}'),
      ]);
      expect(simultaneous..sort(), [200, 202]);
      expect(await post('1', '{"op": "status"}'), 409);
      expect(sent, isEmpty);
      failDelivery = true;
      final secondWorker = AgentChannels(
        db,
        vault,
        journal,
        telegram: url,
        now: () => time,
      );
      addTearDown(secondWorker.close);
      await Future.wait([channels.drain(), secondWorker.drain()]);
      expect(sent, hasLength(1));
      var row = await db.select(db.agentChannelInboxTable).getSingle();
      expect(row.attempts, 1);
      expect(row.resultJson, contains('local-run'));
      await (db.update(
        db.agentRunTable,
      )).write(const AgentRunTableCompanion(status: Value('completed')));
      time = time.add(const Duration(minutes: 1));
      failDelivery = false;
      await channels.close();
      channels = AgentChannels(
        db,
        vault,
        journal,
        telegram: url,
        now: () => time,
      );
      await channels.drain();
      row = await db.select(db.agentChannelInboxTable).getSingle();
      expect(row.status, 'delivered');
      expect(row.remoteId, 'reply-12');
      expect(sent.map((m) => m['key']).toSet(), hasLength(1));
      expect(sent.last['payload']['result']['text'], contains('active'));
      expect(sent.last['signature'], hasLength(64));
      expect(await db.select(db.agentRunTable).get(), hasLength(1));
      await channels.revoke('agent', channel);
      expect(await post('2', '{"op":"status"}'), 404);
    },
  );
  test(
    'Telegram polls offset, filters chat and sender, validates callback subject and exact pending approval',
    () async {
      final id = await channels.configure(
        agentId: 'agent',
        sessionId: 'session',
        transport: 'telegram',
        secret: '123:fixture-token',
        sender: '11',
        chat: '-22',
      );
      Map message(int n, int sender, int chat, String text) => {
        'update_id': n,
        'message': {
          'from': {'id': sender},
          'chat': {'id': chat},
          'text': text,
        },
      };
      Map callback(int n, int sender, String data) => {
        'update_id': n,
        'callback_query': {
          'id': 'c$n',
          'from': {'id': sender},
          'message': {
            'chat': {'id': -22},
          },
          'data': data,
        },
      };
      await db
          .into(db.agentInvocationTable)
          .insert(
            AgentInvocationTableCompanion.insert(
              runId: 'local-run',
              invocationId: 'i',
              sessionId: 'session',
              ownerEpoch: 1,
              toolName: 'read_file',
              arguments: '{"path":"notes"}',
              targetHash: 'hash',
              status: 'prepared',
            ),
          );
      await db
          .into(db.agentApprovalTable)
          .insert(
            AgentApprovalTableCompanion.insert(
              id: 'approval',
              runId: 'local-run',
              sessionId: 'session',
              invocationId: 'i',
              targetHash: 'hash',
              status: 'pending',
              expiresAt: DateTime.now().add(const Duration(hours: 1)),
            ),
          );
      updates.addAll([
        message(1, 11, -99, '/status'),
        message(2, 10, -22, '/status'),
        message(3, 11, -22, 'do arbitrary text'),
        message(4, 11, -22, '/approvals'),
      ]);
      await channels.poll();
      await channels.drain();
      expect(channels.issues, isEmpty);
      expect(
        (await db.select(db.agentChannelBindingTable).getSingle()).cursor,
        5,
      );
      expect(await db.select(db.agentChannelInboxTable).get(), hasLength(1));
      final markup = sent.singleWhere(
        (m) => m['method'] == 'sendMessage',
      )['payload']['reply_markup'];
      final button = markup['inline_keyboard'][0][0]['callback_data'] as String;
      updates.addAll([
        callback(5, 10, button),
        callback(6, 11, 'a:${sha256.convert([1]).toString().substring(0, 40)}'),
      ]);
      await channels.poll();
      await channels.drain();
      expect(
        (await db.select(db.agentApprovalTable).getSingle()).status,
        'pending',
      );
      updates.add(callback(7, 11, button));
      await channels.poll();
      await channels.drain();
      expect(
        (await db.select(db.agentApprovalTable).getSingle()).status,
        'allowed',
      );
      await channels.close();
      channels = AgentChannels(db, vault, journal, telegram: url);
      await channels.poll();
      await channels.drain();
      expect(sent.last['method'], 'getUpdates');
      expect(sent.last['payload']['offset'], 8);
      expect(await db.select(db.agentChannelInboxTable).get(), hasLength(3));
      expect(
        jsonEncode(
          (await db.select(db.agentChannelBindingTable).getSingle()).toJson(),
        ),
        isNot(contains('fixture-token')),
      );
      await channels.revoke('agent', id);
      expect(vault.data, isEmpty);
    },
  );
  test(
    'signed webhook and Telegram request a bounded directory listing for local review',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'agent-channel-review',
      );
      final support = await Directory('${root.path}/support').create();
      final project = await Directory('${root.path}/project').create();
      await File(
        '${project.path}/readme.txt',
      ).writeAsString('private file contents');
      addTearDown(() => root.delete(recursive: true));
      final spaces = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => support,
      );
      await spaces.bind(
        agentId: 'agent',
        sessionId: 'session',
        root: project.path,
      );
      await channels.close();
      channels = AgentChannels(
        db,
        vault,
        journal,
        workspaces: spaces,
        telegram: url,
        now: () => time,
      );
      const secret = 'local-review-signing-key';
      final webhook = await channels.configure(
        agentId: 'agent',
        sessionId: 'session',
        transport: 'webhook',
        secret: secret,
        endpoint: url.resolve('/receiver'),
      );
      final telegram = await channels.configure(
        agentId: 'agent',
        sessionId: 'session',
        transport: 'telegram',
        secret: '123:local',
        chat: '22',
        sender: '11',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(channels.handleWebhook);
      addTearDown(() => server.close(force: true));
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<int> post(String key, String body) async {
        final req = await client.postUrl(
          Uri.parse(
            'http://127.0.0.1:${server.port}/v1/channels/webhook/$webhook',
          ),
        );
        final stamp = (time.millisecondsSinceEpoch ~/ 1000).toString();
        req.headers.set('idempotency-key', key);
        req.headers.set('x-gsmlg-timestamp', stamp);
        req.headers.set(
          'x-gsmlg-signature',
          AgentChannels.signature(
            secret,
            webhook,
            stamp,
            key,
            utf8.encode(body),
          ),
        );
        req.write(body);
        final response = await req.close();
        await response.drain<void>();
        return response.statusCode;
      }

      const body = '{"op":"list_workspace"}';
      expect(await post('one', '{"op":"list_workspace","path":"other"}'), 400);
      expect(await post('one', body), 202);
      expect(await post('one', body), 200);
      updates.add({
        'update_id': 1,
        'message': {
          'from': {'id': 11},
          'chat': {'id': 22},
          'text': '/list_workspace',
        },
      });
      await channels.poll();
      await channels.drain();
      expect(sent.where((m) => m['method'] != 'getUpdates'), isEmpty);
      final hookTask = (await channels.pendingReads(webhook).first).single;
      final botTask = (await channels.pendingReads(telegram).first).single;
      await expectLater(
        channels.reviewRead(
          id: hookTask.id,
          agentId: 'agent',
          sessionId: 'wrong',
          allow: true,
        ),
        throwsStateError,
      );
      await channels.reviewRead(
        id: botTask.id,
        agentId: 'agent',
        sessionId: 'session',
        allow: false,
      );
      await channels.reviewRead(
        id: hookTask.id,
        agentId: 'agent',
        sessionId: 'session',
        allow: true,
      );
      await File(
        '${project.path}/readme.txt',
      ).rename('${project.path}/changed.txt');
      await channels.drain();
      final output = sent.singleWhere((m) => m['method'] == 'receiver');
      expect(output['payload']['result']['requestId'], hookTask.id);
      expect(output['payload']['result']['text'], contains('readme.txt'));
      expect(output.toString(), isNot(contains('private file contents')));
      expect(output.toString(), isNot(contains('changed.txt')));
      expect(sent.where((m) => m['method'] == 'sendMessage'), isEmpty);
      expect(await post('two', body), 202);
      time = time.add(const Duration(minutes: 16));
      await channels.drain();
      expect(await channels.pendingReads(webhook).first, isEmpty);
      expect(sent.where((m) => m['method'] == 'receiver'), hasLength(1));
    },
  );
}
