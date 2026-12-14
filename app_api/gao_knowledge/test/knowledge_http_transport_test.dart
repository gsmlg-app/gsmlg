import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:gao_knowledge_api/gao_knowledge_api.dart';
import 'package:test/test.dart';

const _bundle = 'team';
const _stage = '.gsmlg-sync/v1/team/actor/snapshot';
const _token = 'test-token';
const _key = 'test-key';
const _secret = 'test-secret';

KnowledgeHttpTransport _transport(Uri admin, Uri s3) => KnowledgeHttpTransport(
  admin: admin,
  bundle: _bundle,
  token: _token,
  s3: s3,
  accessKey: _key,
  secretKey: _secret,
);

Matcher _failure(int status, String code) => isA<KnowledgeApiException>()
    .having((e) => e.status, 'status', status)
    .having((e) => e.code, 'code', code);

/// Verify the exact bytes received over the network independently of the signer.
void _verifySignature(HttpRequest request, List<int> payload) {
  String header(String key) => request.headers.value(key)!;
  final timestamp = header('x-amz-date');
  final date = timestamp.substring(0, 8);
  final scope = '$date/us-east-1/s3/aws4_request';
  final hash = sha256.convert(payload).toString();
  expect(header('x-amz-content-sha256'), hash);
  expect(header('host'), '127.0.0.1:${request.connectionInfo!.localPort}');
  const signedHeaders = 'host;x-amz-content-sha256;x-amz-date';
  final canonical = [
    request.method,
    request.uri.path,
    request.uri.query,
    for (final key in signedHeaders.split(';')) '$key:${header(key)}',
    '',
    signedHeaders,
    hash,
  ].join('\n');
  final toSign = [
    'AWS4-HMAC-SHA256',
    timestamp,
    scope,
    sha256.convert(utf8.encode(canonical)).toString(),
  ].join('\n');
  var signingKey = utf8.encode('AWS4$_secret').toList();
  for (final part in scope.split('/')) {
    signingKey = Hmac(sha256, signingKey).convert(utf8.encode(part)).bytes;
  }
  final signature = Hmac(sha256, signingKey).convert(utf8.encode(toSign));
  expect(
    header('authorization'),
    'AWS4-HMAC-SHA256 Credential=$_key/$scope, '
    'SignedHeaders=$signedHeaders, Signature=$signature',
  );
}

void main() {
  late HttpServer admin;
  late HttpServer ess;
  late KnowledgeHttpTransport api;
  late Directory directory;
  late File file;
  late Uri adminUrl;
  late Uri s3Url;

  setUp(() async {
    admin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    ess = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    adminUrl = Uri.parse('http://127.0.0.1:${admin.port}/control/');
    s3Url = Uri.parse('http://127.0.0.1:${ess.port}/store');
    api = _transport(adminUrl, s3Url);
    directory = await Directory.systemTemp.createTemp('knowledge-transfer-');
    file = File('${directory.path}/snapshot');
  });

  tearDown(() async {
    api.close();
    await admin.close(force: true);
    await ess.close(force: true);
    await directory.delete(recursive: true);
  });

  test(
    'all six v1 actions preserve JSON fields on the Admin endpoint',
    () async {
      const scope = {'scope': 's'};
      const requestId = {...scope, 'request_id': 'u'};
      const bytes = {'size': 3, 'sha256': 'hash'};
      const replace = {...requestId, 'path': '文.md', 'expected_revision': 'r'};
      final cases = <(String, Map<String, dynamic>)>[
        ('baseline', {'limit': 100}),
        ('changes', {'cursor': 'private cursor'}),
        ('download', {...scope, 'path': '文.md', 'revision': 'r'}),
        ('stage', {...requestId, ...bytes}),
        (
          'commit',
          {...requestId, ...bytes, 'path': '文.md', 'action': 'create'},
        ),
        ('commit', {...replace, ...bytes, 'action': 'replace'}),
        ('commit', {...replace, 'action': 'delete'}),
        ('receipt', requestId),
      ];
      var i = 0;
      admin.listen((request) async {
        final (action, body) = cases[i++];
        final payload = await utf8.decoder.bind(request).join();
        request.response.write('{"ok":true}');
        await request.response.close();
        expect(request.method, 'POST');
        expect(
          request.uri.toString(),
          '/control/api/gao_knowledge/sync/v1/team/$action',
        );
        expect(request.headers.value('authorization'), 'Bearer $_token');
        expect(request.headers.value('x-amz-date'), isNull);
        expect(request.headers.value('accept'), 'application/json');
        expect(request.headers.value('content-type'), 'application/json');
        expect(jsonDecode(payload), body);
      });
      for (final (action, body) in cases) {
        expect(await api.post(action, body), {'ok': true});
      }
      expect(i, cases.length);
    },
  );

  test(
    'pending, proxy responses and revision conflicts retain meaning',
    () async {
      final cases = [
        (202, '{"error":"operation_pending"}', 'operation_pending'),
        (401, '{"message":"private token"}', 'unauthorized'),
        (403, '<html>secret</html>', 'forbidden'),
        (404, '{"error":"not_found"}', 'not_found'),
        (
          409,
          '{"error":"revision_conflict","current":{"revision":"r"}}',
          'revision_conflict',
        ),
        (
          409,
          '{"error":"revision_conflict","current":null}',
          'revision_conflict',
        ),
        (409, '{"error":"revision_conflict"}', 'revision_conflict'),
        (410, '{"error":"cursor_expired"}', 'cursor_expired'),
        (503, '{"error":"sync_not_ready"}', 'sync_not_ready'),
        (200, '[]', 'invalid_response'),
        (409, '{"error":"private token"}', 'invalid_response'),
      ];
      var i = 0;
      admin.listen((request) async {
        final (status, text, _) = cases[i++];
        await request.drain<void>();
        request.response
          ..statusCode = status
          ..write(text);
        await request.response.close();
      });
      for (final (status, text, code) in cases) {
        try {
          await api.post('receipt', {});
          fail('Expected $code');
        } on KnowledgeApiException catch (e) {
          expect(e, _failure(status, code));
          expect(e.toString(), isNot(contains('private token')));
          if (code == 'revision_conflict') expect(e.body, jsonDecode(text));
        }
      }
    },
  );

  test(
    'GET signs the literal path and VersionId and preserves raw bytes',
    () async {
      final raw = gzip.encode([0, 1, 2, 255]);
      const key = 'docs/文+ x%2F#?.md';
      const versions = ['null', 'v+ %2F=/#?'];
      var i = 0;
      ess.listen((request) async {
        final version = versions[i++];
        await request.drain<void>();
        request.response.headers.set('content-encoding', 'gzip');
        request.response.add(raw);
        await request.response.close();
        expect(request.method, 'GET');
        expect(
          request.uri.path,
          '/store/bucket/docs/%E6%96%87%2B%20x%252F%23%3F.md',
        );
        expect(request.uri.queryParameters, {'versionId': version});
        _verifySignature(request, const []);
      });
      for (final version in versions) {
        await api.download(
          bucket: 'bucket',
          key: key,
          versionId: version,
          target: file,
        );
        expect(await file.readAsBytes(), raw);
      }
      expect(i, versions.length);
    },
  );

  test(
    'PUT signs binary and zero-byte staging snapshots with fixed length',
    () async {
      final snapshots = [List<int>.generate(300000, (i) => i % 256), <int>[]];
      var i = 0;
      ess.listen((request) async {
        final snapshot = snapshots[i++];
        final payload = await request.fold<List<int>>(
          [],
          (data, bytes) => data..addAll(bytes),
        );
        await request.response.close();
        expect(request.method, 'PUT');
        expect(request.uri.toString(), '/store/bucket/$_stage');
        expect(request.contentLength, snapshot.length);
        expect(payload, snapshot);
        _verifySignature(request, payload);
      });
      for (final bytes in snapshots) {
        await file.writeAsBytes(bytes);
        await api.upload(
          bucket: 'bucket',
          key: _stage,
          source: file,
          sha256: sha256.convert(bytes).toString(),
        );
      }
      expect(i, snapshots.length);
    },
  );

  test(
    're-signs and retries throttled ESS transfers without publishing partial bytes',
    () async {
      var requests = 0;
      ess.listen((request) async {
        _verifySignature(request, []);
        if (++requests == 1) {
          request.response.statusCode = 503;
          request.response.headers.set('Retry-After', '1');
          request.response.write('<Error><Code>SlowDown</Code></Error>');
        } else {
          request.response.add([1, 2, 3]);
        }
        await request.response.close();
      });
      await api.download(
        bucket: 'bucket',
        key: 'data',
        versionId: 'null',
        target: file,
      );
      expect(requests, 2);
      expect(await file.readAsBytes(), [1, 2, 3]);
    },
  );

  test('HTTP redirects never forward Admin or S3 credentials', () async {
    var calls = 0;
    Future<void> redirect(HttpRequest req) async {
      calls++;
      await req.drain<void>();
      await req.response.redirect(Uri.parse('$adminUrl/stolen'), status: 303);
    }

    admin.listen(redirect);
    ess.listen(redirect);
    await expectLater(
      api.post('baseline', {}),
      throwsA(_failure(303, 'redirect_refused')),
    );
    await expectLater(
      api.download(
        bucket: 'bucket',
        key: 'data',
        versionId: 'null',
        target: file,
      ),
      throwsA(_failure(303, 'redirect_refused')),
    );
    expect(calls, 2);
    expect(await file.exists(), isFalse);
  });

  test('denied and missing S3 objects never replace existing data', () async {
    await file.writeAsString('local');
    var i = 0;
    ess.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = i++ == 0 ? 403 : 404;
      await request.response.close();
    });
    for (final (status, code) in [
      (403, 's3_forbidden'),
      (404, 'version_unavailable'),
    ]) {
      await expectLater(
        api.download(
          bucket: 'bucket',
          key: 'data',
          versionId: 'null',
          target: file,
        ),
        throwsA(_failure(status, code)),
      );
    }
    expect(await file.readAsString(), 'local');
  });

  test(
    'lost and cancelled requests expose no URL or credential details',
    () async {
      admin.listen((request) async {
        await request.drain<void>();
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
      });
      final failure = throwsA(_failure(0, 'network_error'));
      await expectLater(api.post('commit', {'request_id': 'pending'}), failure);
      api.close();
      await expectLater(
        api.post('receipt', {'request_id': 'pending'}),
        failure,
      );
    },
  );

  test(
    'configuration, unknown actions and unsafe S3 locators fail before I/O',
    () async {
      for (final url in [
        'http://example.com',
        'https://user:pass@test',
        'https://example.com/?token=secret',
        'file:///path',
      ]) {
        expect(
          () => _transport(Uri.parse(url), s3Url),
          throwsA(_failure(0, 'invalid_configuration')),
        );
        expect(
          () => _transport(adminUrl, Uri.parse(url)),
          throwsA(_failure(0, 'invalid_configuration')),
        );
      }
      await expectLater(
        api.post('../login', {}),
        throwsA(_failure(0, 'invalid_input')),
      );
      for (final key in [
        'visible.txt',
        '.gsmlg-sync/v1/elsewhere/actor/id',
        '.gsmlg-sync/v1/team/../id',
      ]) {
        await expectLater(
          api.upload(
            bucket: 'bucket',
            key: key,
            source: file,
            sha256: sha256.convert([]).toString(),
          ),
          throwsA(
            isA<KnowledgeApiException>().having(
              (e) => e.code,
              'code',
              anyOf('invalid_path', 'invalid_input'),
            ),
          ),
        );
      }
      await expectLater(
        api.download(
          bucket: 'bucket',
          key: _stage,
          versionId: 'null',
          target: file,
        ),
        throwsA(_failure(0, 'invalid_input')),
      );
    },
  );
}
