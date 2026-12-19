import 'package:app_knowledge/app_knowledge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gao_knowledge_api/gao_knowledge_api.dart';

import 'support.dart';
import 'sync_test.dart' show Json, Server;

class _RejectFirst extends Server {
  bool rejected = false;

  @override
  Future<Json> post(String action, Json body) async {
    if (action == 'commit' && !rejected) {
      rejected = true;
      throw KnowledgeApiException(400, 'invalid_input', {
        'request_id': body['request_id'],
      });
    }
    return super.post(action, body);
  }
}

class _MoveServer extends Server {
  bool interruptDelete = false;
  bool deleteReplyLost = false;
  bool replaceAfterCreate = false;
  bool failChanges = false;

  @override
  Future<Json> post(String action, Json body) async {
    if (failChanges && action == 'changes') {
      throw const KnowledgeApiException(0, 'network_error');
    }
    if (action == 'commit' && body['action'] == 'delete') {
      if (interruptDelete) {
        interruptDelete = false;
        throw const KnowledgeApiException(0, 'timeout');
      }
      if (deleteReplyLost) {
        deleteReplyLost = false;
        loseReply = true;
      }
    }
    final result = await super.post(action, body);
    if (replaceAfterCreate &&
        action == 'commit' &&
        body['action'] == 'create') {
      put('B.md', [1]);
    }
    return result;
  }
}

void main() {
  Future<Device> move(_MoveServer server) async {
    final a = Device();
    server.put('A.md', [1]);
    await a.open(server: server);
    await a.repo.rename(
      a.id,
      'A.md',
      'B.md',
      expectedSeq: (await a.file('A.md')).seq,
    );
    return a;
  }

  test('an acknowledged move checks the latest destination revision', () async {
    final server = _MoveServer()..replaceAfterCreate = true;
    final a = await move(server);
    await a.sync(error: 'revision_conflict');
    expect((await a.file('B.md')).conflict, isTrue);
    expect(await a.read('A.md'), [1]);
    expect(server.commits.map((c) => c['action']), ['create']);
  });

  test('an interrupted source delete cannot outlive its destination', () async {
    final server = _MoveServer()..interruptDelete = true;
    final a = await move(server);
    await a.sync(error: 'timeout');
    expect(server.files.keys, unorderedEquals(['A.md', 'B.md']));
    expect((await a.file('B.md')).pending, isTrue);
    expect((await a.status).pending, 1);
    server.put('B.md', null);
    await a.restart();
    await a.sync(error: 'revision_conflict');
    await a.sync();
    expect(await a.read('A.md'), [1]);
    expect(await a.read('B.md'), [1]);
    expect((await a.file('B.md')).conflict, isTrue);
    expect((await a.status).uncertain, 0);
    expect(server.files.keys, ['A.md']);
    expect(server.commits.map((c) => c['action']), ['create']);
  });

  test(
    'canceling after a missing receipt and failed pull releases the source',
    () async {
      final server = _MoveServer()..interruptDelete = true;
      final a = await move(server);
      await a.sync(error: 'timeout');
      server.failChanges = true;
      await a.sync(error: 'network_error');
      server.failChanges = false;
      await a.delete('B.md');
      await a.restart();
      await a.sync();
      expect(server.files.keys, ['A.md']);
      await a.repo.rename(
        a.id,
        'A.md',
        'C.md',
        expectedSeq: (await a.file('A.md')).seq,
      );
      await a.sync();
      expect(server.files.keys, ['C.md']);
      expect(await a.read('C.md'), [1]);
    },
  );

  for (final lostReply in [false, true]) {
    for (final editSource in [false, true]) {
      test('canceling a move keeps the source, lost reply=$lostReply, '
          'edited=$editSource', () async {
        final server = _MoveServer()
          ..interruptDelete = !lostReply
          ..deleteReplyLost = lostReply;
        final a = await move(server);
        await a.sync(error: 'timeout');
        expect(await a.read('A.md'), [1]);
        await a.delete('B.md');
        if (editSource) await a.save('A.md', [2]);
        await a.restart();
        await a.sync();
        final expected = [editSource ? 2 : 1];
        expect(await a.read('A.md'), expected);
        expect(server.files.keys, ['A.md']);
        expect(server.bytes[server.files['A.md']!['revision']], expected);
        expect((await a.status).uncertain, 0);
        expect((await a.status).pending, 0);
        expect(
          server.commits.where(
            (c) => c['path'] == 'A.md' && c['action'] == 'delete',
          ),
          hasLength(lostReply ? 1 : 0),
        );
      });
    }

    test('source delete recovers once, lost reply=$lostReply', () async {
      final server = _MoveServer()
        ..interruptDelete = !lostReply
        ..deleteReplyLost = lostReply;
      final a = await move(server);
      await a.sync(error: 'timeout');
      await a.restart();
      await a.sync();
      expect(server.files.keys, ['B.md']);
      expect((await a.status).uncertain, 0);
      expect((await a.status).pending, 0);
      expect((await a.status).conflicts, 0);
      expect(server.commits.map((c) => c['action']), ['create', 'delete']);
    });
  }

  test(
    'a change to the original during upload keeps the newer version',
    () async {
      final server = _MoveServer();
      final a = await move(server);
      server.duringUpload = () => a.save('A.md', [2]);
      await a.sync(error: 'revision_conflict');
      server.duringUpload = null;
      await a.sync();
      expect(await a.read('A.md'), [2]);
      expect(server.bytes[server.files['A.md']!['revision']], [2]);
      expect((await a.file('B.md')).conflict, isTrue);
      expect(server.commits.where((c) => c['action'] == 'delete'), isEmpty);
    },
  );

  for (final observedBeforeReceipt in [false, true]) {
    for (final replacement in <List<int>?>[
      null,
      [9],
      [1],
    ]) {
      test('rename retains source after destination $replacement changes '
          '(observed=$observedBeforeReceipt)', () async {
        final a = Device();
        final server = Server()..put('A.md', [1]);
        await a.open(server: server);
        await a.repo.rename(
          a.id,
          'A.md',
          'B.md',
          expectedSeq: (await a.file('A.md')).seq,
        );
        server.loseReply = true;
        await a.sync(error: 'timeout');
        expect(server.files.keys, unorderedEquals(['A.md', 'B.md']));
        server.put('B.md', replacement);
        if (observedBeforeReceipt) {
          server.pending = true;
          await a.sync(error: 'operation_pending');
          server.pending = false;
        }
        await a.restart();
        await a.sync(error: 'revision_conflict');
        await a.sync();
        expect(await a.read('A.md'), [1]);
        expect(await a.read('B.md'), [1]);
        expect(server.files.containsKey('A.md'), isTrue);
        expect((await a.file('B.md')).conflict, isTrue);
        expect((await a.status).conflicts, 1);
        expect(server.commits.map((c) => c['action']), ['create']);
        if (replacement != null) {
          expect(await a.read('B.md', remote: true), replacement);
        }
      });
    }
  }

  test(
    'recovered successful rename eventually removes only its source',
    () async {
      final a = Device();
      final server = Server()..put('A.md', [1]);
      await a.open(server: server);
      await a.repo.rename(
        a.id,
        'A.md',
        'B.md',
        expectedSeq: (await a.file('A.md')).seq,
      );
      server.loseReply = true;
      await a.sync(error: 'timeout');
      await a.restart();
      await a.sync();
      await a.sync();
      expect(server.files.keys, ['B.md']);
      expect(await a.read('B.md'), [1]);
      expect((await a.status).pending, 0);
      expect(server.commits.map((c) => c['action']), ['create', 'delete']);
    },
  );

  test(
    'newer edit syncs after rejection of an earlier immutable upload',
    () async {
      final a = Device();
      final server = _RejectFirst()..put('one.md', [1]);
      await a.open(server: server);
      await a.save('one.md', [2]);
      server.duringUpload = () => a.save('one.md', [3]);
      await a.sync();
      server.duringUpload = null;
      await a.restart();
      await a.sync();
      expect(server.bytes[server.files['one.md']!['revision']], [3]);
      expect((await a.file('one.md')).error, isNull);
      expect((await a.status).pending, 0);
      expect(server.uploads, 2);
    },
  );

  for (final paused in [false, true]) {
    for (final vaultFailure in [false, true]) {
      test('credential failure preserves paused=$paused '
          '(vaultFailure=$vaultFailure)', () async {
        final a = Device();
        final server = Server()..put('one.md', [1]);
        await a.open(server: server);
        await a.repo.setPaused(a.id, paused);
        final credentials = await a.vault.readAll();
        a.vault.failWrites = vaultFailure;
        await expectLater(
          a.repo.updateCredentials(
            a.id,
            token: vaultFailure ? 'replacement' : 'test invalid',
            accessKey: 'access',
            secretKey: 'secret',
          ),
          throwsA(vaultFailure ? isA<StateError>() : isA<KnowledgeException>()),
        );
        a.vault.failWrites = false;
        expect(await a.vault.readAll(), credentials);
        expect((await a.status).paused, paused);
        await a.restart();
        expect((await a.status).paused, paused);
        await a.save('one.md', [2]);
        await a.sync();
        expect(server.commits.length, paused ? 0 : 1);
      });
    }
  }
}
