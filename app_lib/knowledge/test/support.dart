import 'dart:io';
import 'dart:typed_data';

import 'package:app_database/app_database.dart';
import 'package:app_knowledge/app_knowledge.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gao_knowledge_api/gao_knowledge_api.dart';

class TestVault implements VaultRepository {
  final _data = <String, String>{};
  bool failWrites = false;
  @override
  Future<String?> read({required String key}) async => _data[key];
  @override
  Future<void> write({required String key, required String value}) async {
    if (failWrites) throw StateError('Test vault write failed');
    _data[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    _data.remove(key);
  }

  @override
  Future<bool> containsKey({required String key}) async =>
      _data.containsKey(key);
  @override
  Future<void> deleteAll() async => _data.clear();
  @override
  Future<Map<String, String>> readAll() async => Map.of(_data);
}

class Device {
  final vault = TestVault();
  late final Directory root;
  late final String id;
  late AppDatabase db;
  late KnowledgeRepository repo;
  KnowledgeTransport? transport;
  Future<void> open({
    KnowledgeTransport? server,
    Map<String, String>? env,
  }) async {
    root = await Directory.systemTemp.createTemp('knowledge-device-');
    transport = server;
    _launch();
    addTearDown(() async {
      await _close();
      await root.delete(recursive: true);
    });
    id = await repo.connect(
      name: 'device',
      admin: env?['GAO_ADMIN'] ?? 'https://example.invalid',
      s3: env?['GAO_S3'] ?? 'https://ess.invalid',
      bundle: env?['GAO_BUNDLE'] ?? 'team',
      token: env?['GAO_TOKEN'] ?? 'test-token',
      accessKey: env?['GAO_ACCESS_KEY'] ?? 'test-access',
      secretKey: env?['GAO_SECRET_KEY'] ?? 'test-secret',
    );
    await sync();
  }

  void _launch() {
    db = AppDatabase(NativeDatabase(File('${root.path}/replica.sqlite')));
    repo = KnowledgeRepository(
      database: db,
      vault: vault,
      applicationSupport: () async => root,
      transport: transport == null ? null : (_) => transport!,
    );
  }

  Future<void> _close() async {
    await repo.dispose();
    await db.close();
  }

  Future<void> restart() async {
    await _close();
    _launch();
  }

  Future<KnowledgeReplica> get status async =>
      (await repo.watchReplicas().first).single;
  Future<List<KnowledgeEntry>> get entries => repo.watchEntries(id).first;
  Future<KnowledgeEntry> file(String path) async =>
      (await entries).singleWhere((e) => e.path == path);
  Future<Uint8List> read(String path, {bool remote = false}) =>
      repo.read(id, path, remote: remote);
  Future<void> save(String path, List<int> bytes) async {
    final seq =
        (await entries).where((e) => e.path == path).firstOrNull?.seq ?? 0;
    await repo.save(id, path, Uint8List.fromList(bytes), expectedSeq: seq);
  }

  Future<void> delete(String path) async =>
      repo.delete(id, path, expectedSeq: (await file(path)).seq);
  Future<void> sync({String? error}) async {
    await repo.sync(id);
    expect((await status).error, error);
  }
}
