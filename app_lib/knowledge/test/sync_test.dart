import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_knowledge/app_knowledge.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gao_knowledge_api/gao_knowledge_api.dart';

import 'support.dart';

typedef Json = Map<String, dynamic>;

class Server implements KnowledgeTransport {
  final events = <Json>[];
  final files = <String, Json>{};
  final bytes = <String, List<int>>{};
  final staged = <String, List<int>>{};
  final receipts = <String, Json>{};
  final commits = <Json>[];
  int downloads = 0, uploads = 0;
  String scope = 'team';
  bool expire = false,
      corrupt = false,
      loseReply = false,
      rejectCommit = false,
      pending = false;
  String? invalidPath;
  bool failSecondPage = false, split = false, loseRequest = false;
  Future<void> Function()? duringUpload;
  void put(String path, List<int>? content) {
    final n = events.length + 1;
    if (content != null) bytes['v$n'] = content;
    final entry = {
      'operation_id': 'op$n',
      'kind': content == null ? 'delete' : 'upsert',
      'path': path,
      if (content != null) ...{
        'size': content.length,
        'sha256': sha256.convert(content).toString(),
        'revision': 'v$n',
      },
    };
    if (content == null) {
      files.remove(path);
    } else {
      files[path] = entry;
    }
    events.add(entry);
  }

  @override
  Future<Json> post(String action, Json body) async {
    if (body.containsKey('scope') && body['scope'] != scope) {
      throw const KnowledgeApiException(409, 'scope_changed');
    }
    final rid = body['request_id'] as String?;
    final path = body['path'] as String?;
    switch (action) {
      case 'baseline':
        final items = files.values.toList();
        if (split && items.length > 1) {
          if (body['cursor'] == null) {
            return {
              'scope': scope,
              'entries': items.take(1).toList(),
              'complete': false,
              'cursor': 'page2',
            };
          }
          if (failSecondPage) {
            throw const KnowledgeApiException(0, 'network_error');
          }
          items.removeAt(0);
        }
        return {
          'scope': scope,
          'entries': items,
          'complete': true,
          'cursor': events.length.toString(),
        };
      case 'changes':
        if (expire) {
          expire = false;
          throw const KnowledgeApiException(410, 'cursor_expired');
        }
        return {
          'scope': scope,
          'entries': events.skip(int.parse(body['cursor'] as String)).toList(),
          'complete': true,
          'cursor': events.length.toString(),
        };
      case 'download':
        return {
          'bucket': 'b',
          'key': path,
          'version_id': body['revision'],
          'sha256': sha256.convert(bytes[body['revision']]!).toString(),
        };
      case 'stage':
        return {'bucket': 'b', 'key': rid};
      case 'receipt':
        if (pending) {
          throw const KnowledgeApiException(202, 'operation_pending');
        }
        if (!receipts.containsKey(rid)) {
          throw const KnowledgeApiException(404, 'not_found');
        }
        return receipts[rid]!;
      case 'commit':
        commits.add(body);
        if (path == invalidPath) {
          throw const KnowledgeApiException(400, 'invalid_path');
        }
        if (loseRequest) {
          loseRequest = false;
          throw const KnowledgeApiException(0, 'timeout');
        }
        if (receipts.containsKey(rid)) return receipts[rid]!;
        if (rejectCommit ||
            body['expected_revision'] != files[path]?['revision']) {
          throw KnowledgeApiException(409, 'revision_conflict', {
            'current': files[path],
          });
        }
        final deleted = body['action'] == 'delete';
        if (!deleted && !staged.containsKey(rid)) {
          throw const KnowledgeApiException(409, 'staging_mismatch');
        }
        put(path!, deleted ? null : staged[rid]!);
        final response = receipts[rid!] = {
          'committed': true,
          'request_id': rid,
          'operation_id': events.last['operation_id'],
          if (deleted)
            'deleted': true
          else
            'revision': files[path]!['revision'],
        };
        if (loseReply) {
          loseReply = false;
          throw const KnowledgeApiException(0, 'timeout');
        }
        return response;
    }
    throw StateError(action);
  }

  @override
  Future<void> download({
    required String bucket,
    required String key,
    required String versionId,
    required File target,
  }) async {
    downloads++;
    await target.writeAsBytes(corrupt ? [9] : bytes[versionId]!);
  }

  @override
  Future<void> upload({
    required String bucket,
    required String key,
    required File source,
    required String sha256,
  }) async {
    uploads++;
    staged[key] = await source.readAsBytes();
    await duringUpload?.call();
  }

  @override
  void close() {}
}

void main() {
  const path = 'topic.md';
  late Server server;
  late Device a;
  setUp(() async {
    server = Server()
      ..put(path, [1])
      ..put('图像/unused.bin', [0, 255])
      ..put('empty', []);
    a = Device();
    await a.open(server: server);
  });

  test('full inventory, offline edit, delete, create and own echoes', () async {
    expect((await a.status).complete, isTrue);
    expect((await a.status).total, 3);
    expect(await a.read('empty'), isEmpty);
    await a.save(path, [2]);
    await a.delete('empty');
    await a.save('new', [3]);
    await a.restart();
    expect((await a.status).pending, 3);
    await a.sync();
    expect(
      server.commits.map((m) => m['action']),
      unorderedEquals(['replace', 'delete', 'create']),
    );
    expect((await a.status).pending, 0);
    expect(server.uploads, 2);
    expect(await a.read('图像/unused.bin'), [0, 255]);
    await a.sync();
    expect(server.downloads, 3);
    expect(server.commits, hasLength(3));
  });

  test(
    'incomplete rebaseline survives restart without deleting or uploading',
    () async {
      await a.save(path, [2]);
      server
        ..expire = true
        ..split = true
        ..failSecondPage = true;
      await a.sync(error: 'network_error');
      expect(await a.read('empty'), isEmpty);
      expect((await a.status).complete, isFalse);
      expect(server.commits, isEmpty);
      await a.restart();
      server.failSecondPage = false;
      await a.sync();
      expect(server.commits.single['expected_revision'], 'v1');
      expect((await a.status).complete, isTrue);
      expect((await a.status).pages, 2);
    },
  );

  test(
    'two offline replicas preserve conflicts and keep both, independent paths advance',
    () async {
      final b = Device();
      await b.open(server: server);
      await a.save(path, [7]);
      await a.save('other', [3]);
      await b.save(path, [8]);
      await b.sync();
      await a.sync();
      expect(server.files.containsKey('other'), isTrue);
      expect((await a.file(path)).conflict, isTrue);
      expect(await a.read(path, remote: true), [8]);
      expect(await a.read(path), [7]);
      final stale = await a.file(path);
      server.put(path, [9]);
      await a.sync();
      await expectLater(
        a.repo.resolve(a.id, stale, KnowledgeResolution.local),
        throwsA(isA<KnowledgeException>()),
      );
      await a.repo.resolve(
        a.id,
        await a.file(path),
        KnowledgeResolution.both,
        newPath: 'copy.md',
      );
      await a.sync();
      await b.sync();
      expect(await b.read('copy.md'), [7]);
      expect(await a.read(path), [9]);
      expect((await a.status).conflicts, 0);
    },
  );

  test('receipt recovery never drops an edit made during upload', () async {
    await a.save(path, [7]);
    server
      ..loseReply = true
      ..duringUpload = () async {
        await a.save(path, [8]);
      };
    await a.sync(error: 'timeout');
    expect((await a.status).uncertain, 1);
    server
      ..duringUpload = null
      ..pending = true;
    await a.restart();
    await a.sync(error: 'operation_pending');
    expect((await a.status).uncertain, 1);
    server
      ..pending = false
      ..put(path, [9]);
    await a.sync();
    expect(server.commits, hasLength(1));
    expect(await a.read(path), [8]);
    expect(await a.read(path, remote: true), [9]);
    expect((await a.status).conflicts, 1);
  });

  test('receipt 404 replays exact request, restaging missing bytes', () async {
    server.loseRequest = true;
    await a.save(path, [3]);
    await a.sync(error: 'timeout');
    server.staged.clear();
    await a.restart();
    await a.sync();
    expect(server.commits.map(jsonEncode).toSet(), hasLength(1));
    expect(server.uploads, 2);
    expect((await a.status).uncertain, 0);
    expect(server.receipts, hasLength(1));
  });

  test(
    'same bytes recreated remotely cannot be deleted by stale revision',
    () async {
      await a.delete(path);
      server
        ..put(path, null)
        ..put(path, [1]);
      await a.sync();
      expect((await a.status).conflicts, 1);
      expect(server.commits, isEmpty);
      await a.repo.resolve(
        a.id,
        await a.file(path),
        KnowledgeResolution.remote,
      );
      expect(await a.read(path), [1]);
    },
  );

  test('concurrent commit and remote delete exposes current null', () async {
    await a.save(path, [4]);
    server.duringUpload = () async {
      server.put(path, null);
    };
    await a.sync();
    final f = await a.file(path);
    expect(f.conflict, isTrue);
    expect(f.remoteDeleted, isTrue);
    expect(await a.read(path), [4]);
    server.duringUpload = null;
    await a.repo.resolve(a.id, f, KnowledgeResolution.local);
    await a.sync();
    expect(server.commits.last['action'], 'create');
  });

  test(
    'invalid bytes cannot replace checked bytes or complete download',
    () async {
      server
        ..put(path, [7])
        ..corrupt = true;
      await a.sync(error: 'checksum_mismatch');
      expect(await a.read(path), [1]);
      expect((await a.status).complete, isFalse);
      server.corrupt = false;
      await a.sync();
      expect(await a.read(path), [7]);
    },
  );

  test(
    'scope rotation quarantines pending edits and exact path aliases remain separate',
    () async {
      await a.save('TOPIC.md', [4]);
      await a.save(path, [5]);
      expect(await a.read('TOPIC.md'), [4]);
      expect(await a.read(path), [5]);
      server.scope = 'other';
      await a.sync(error: 'scope_changed');
      expect(server.commits, isEmpty);
      expect((await a.status).paused, isTrue);
      expect((await a.status).pending, 2);
    },
  );

  test(
    'create then delete cancels locally, stale editors and invalid paths fail',
    () async {
      await a.save('temp', [1]);
      await a.delete('temp');
      await a.sync();
      expect(server.commits, isEmpty);
      for (final p in ['../x', 'a/.hidden', 'a//b', 'C:win', '/root', r'a\b']) {
        await expectLater(a.save(p, [1]), throwsA(isA<KnowledgeException>()));
      }
      final seq = (await a.file(path)).seq;
      await a.save(path, [2]);
      await expectLater(
        a.repo.save(a.id, path, Uint8List(0), expectedSeq: seq),
        throwsA(isA<KnowledgeException>()),
      );
      expect(await a.read(path), [2]);
    },
  );
  test('the first echo wins over earlier changes in the same page', () async {
    await a.save('race', [4]);
    server.duringUpload = () async {
      server
        ..put('race', [3])
        ..put('race', null);
    };
    await a.sync();
    expect(await a.read('race'), [4]);
    expect(server.commits, hasLength(1));
  });

  test('late receipt cannot roll back a newer baseline after expiry', () async {
    server.loseReply = true;
    await a.save(path, [3]);
    await a.sync(error: 'timeout');
    server
      ..pending = true
      ..expire = true
      ..put(path, [5]);
    await a.sync(error: 'operation_pending');
    server.pending = false;
    await a.restart();
    await a.sync();
    expect(await a.read(path), [5]);
    expect((await a.status).pending, 0);
  });

  test('rebaseline re-verifies same-size physical contents', () async {
    final hash = sha256.convert([1]).toString();
    await File('${a.root.path}/gao_knowledge/${a.id}/$hash').writeAsBytes([2]);
    server.expire = true;
    await a.sync();
    expect(await a.read(path), [1]);
    expect(server.downloads, 4);
  });

  test(
    'path rejection leaves an editable local file and does not block another upload',
    () async {
      server.invalidPath = 'too-long';
      await a.save('too-long', [5]);
      await a.save('valid', [4]);
      await a.sync();
      expect((await a.file('too-long')).error, 'invalid_path');
      expect((await a.status).uncertain, 0);
      expect(server.files.containsKey('valid'), isTrue);
      await a.repo.rename(
        a.id,
        'too-long',
        'short',
        expectedSeq: (await a.file('too-long')).seq,
      );
      await a.sync();
      expect(await a.read('short'), [5]);
      expect((await a.status).pending, 0);
    },
  );

  test(
    'rename publishes the destination before conditional source deletion',
    () async {
      await a.repo.rename(
        a.id,
        path,
        'name.md',
        expectedSeq: (await a.file(path)).seq,
      );
      await a.sync();
      expect(server.files.containsKey('name.md'), isTrue);
      await a.sync();
      expect(server.files.containsKey(path), isFalse);
      expect(server.commits.map((c) => c['action']), ['create', 'delete']);
      expect(server.commits.last['expected_revision'], 'v1');
    },
  );

  test(
    'reclaims only orphaned blobs while retaining a pending snapshot',
    () async {
      await a.save(path, [3]);
      server
        ..loseReply = true
        ..duringUpload = () async {
          await a.save(path, [4]);
        };
      await a.sync(error: 'timeout');
      final folder = Directory('${a.root.path}/gao_knowledge/${a.id}');
      final old = DateTime.now().subtract(const Duration(days: 2));
      final orphan = File('${folder.path}/${sha256.convert([99])}');
      await orphan.writeAsBytes([99]);
      final snapshot = File('${folder.path}/${sha256.convert([3])}');
      await snapshot.setLastModified(old);
      await orphan.setLastModified(old);
      await a.restart();
      server.pending = true;
      await a.sync(error: 'operation_pending');
      expect(await snapshot.exists(), isTrue);
      server
        ..pending = false
        ..duringUpload = null;
      await a.sync();
      expect(await orphan.exists(), isFalse);
      expect(await a.read(path), [4]);
    },
  );
}
