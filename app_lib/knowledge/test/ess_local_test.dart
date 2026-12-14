import 'dart:io';

import 'package:app_knowledge/app_knowledge.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gao_knowledge_api/gao_knowledge_api.dart';

import 'support.dart';

/// Only for the disposable local Admin + ESS harness. Never write to a
/// configured user account or to a deployment reachable over the network.
void main() {
  final env = Platform.environment;
  final enabled = [
    'GAO_ADMIN',
    'GAO_S3',
  ].every((key) => Uri.tryParse(env[key] ?? '')?.host == '127.0.0.1');
  test(
    'two macOS replicas converge against local Admin and ESS v1',
    () async {
      final a = Device(), b = Device();
      await a.open(env: env);
      await b.open(env: env);
      final path = 'test-${DateTime.now().microsecondsSinceEpoch}/知识 #+%.bin';
      await a.save(path, [0, 1, 255]);
      await a.sync();
      expect((await a.status).pending, 0);
      await b.sync();
      expect(await b.read(path), [0, 1, 255]);
      await a.save(path, [7]);
      await b.save(path, [8]);
      await b.sync();
      await a.restart();
      await a.sync();
      expect((await a.status).conflicts, 1);
      expect(await a.read(path), [7]);
      expect(await a.read(path, remote: true), [8]);
      await a.repo.resolve(a.id, await a.file(path), KnowledgeResolution.local);
      await a.sync();
      await b.sync();
      expect(await b.read(path), [7]);
      await b.delete(path);
      await b.sync();
      await a.sync();
      expect((await a.entries).where((e) => e.path == path), isEmpty);
      expect((await a.status).complete, isTrue);
      expect((await b.status).pending, 0);
    },
    skip: enabled
        ? false
        : 'Requires an isolated loopback Admin + ESS v1 harness',
  );
  test(
    'real staged PUT, lost reply, durable receipt, and multi-page baseline',
    () async {
      final client = KnowledgeHttpTransport(
        admin: Uri.parse(env['GAO_ADMIN']!),
        s3: Uri.parse(env['GAO_S3']!),
        bundle: env['GAO_BUNDLE']!,
        token: env['GAO_TOKEN']!,
        accessKey: env['GAO_ACCESS_KEY']!,
        secretKey: env['GAO_SECRET_KEY']!,
      );
      addTearDown(client.close);
      final dropping = _DropOneReply(client);
      final writer = Device(), reader = Device();
      await writer.open(server: dropping, env: env);
      final prefix = 'batch-${DateTime.now().microsecondsSinceEpoch}';
      await writer.save('$prefix/0.bin', []);
      await writer.sync(error: 'timeout');
      expect((await writer.status).uncertain, 1);
      await writer.restart();
      await writer.sync();
      expect(dropping.commits, 1);
      expect(dropping.lookups, 1);
      for (var i = 1; i <= 100; i++) {
        await writer.save('$prefix/$i.bin', [i]);
      }
      await writer.sync();
      expect((await writer.status).pending, 0);
      await reader.open(env: env);
      expect((await reader.status).pages, greaterThanOrEqualTo(2));
      expect((await reader.status).complete, isTrue);
      for (var i = 0; i <= 100; i++) {
        final path = '$prefix/$i.bin';
        expect(await reader.read(path), i == 0 ? <int>[] : [i]);
        await reader.delete(path);
      }
      await reader.sync();
      await writer.sync();
      expect(
        (await writer.entries).where((f) => f.path.startsWith('$prefix/')),
        isEmpty,
      );
    },
    skip: enabled ? false : 'Requires isolated local Admin and ESS',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// Only the response is lost. The Admin, S3 traffic, journal and receipt are real.
class _DropOneReply implements KnowledgeTransport {
  _DropOneReply(this.client);
  final KnowledgeTransport client;
  int commits = 0, lookups = 0;
  @override
  Future<Map<String, dynamic>> post(
    String action,
    Map<String, dynamic> body,
  ) async {
    final result = await client.post(action, body);
    if (action == 'commit' && ++commits == 1) {
      throw const KnowledgeApiException(0, 'timeout');
    }
    if (action == 'receipt') lookups++;
    return result;
  }

  @override
  Future<void> download({
    required String bucket,
    required String key,
    required String versionId,
    required File target,
  }) => client.download(
    bucket: bucket,
    key: key,
    versionId: versionId,
    target: target,
  );
  @override
  Future<void> upload({
    required String bucket,
    required String key,
    required File source,
    required String sha256,
  }) => client.upload(bucket: bucket, key: key, source: source, sha256: sha256);
  @override
  void close() {} // The test owns the shared HTTP client across restarts.
}
