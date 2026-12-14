import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// One versioned document served over real HTTP on an ephemeral loopback port.
/// The only accepted write is a staged conditional replacement of revision 1.
final class KnowledgeLoopback {
  KnowledgeLoopback._(this._server) {
    _server.listen(_handle);
  }

  static Future<KnowledgeLoopback> start() async => KnowledgeLoopback._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );

  static const path = 'docs/start.md';
  static const initial = 'Downloaded from the bundle';
  static const _staging = '.gsmlg-sync/v1/team/actor/snapshot';
  static const _bucket = 'knowledge';
  static const _scope = 'scope';
  static const _api = '/api/gao_knowledge/sync/v1/team/';
  final HttpServer _server;
  String get url => 'http://127.0.0.1:${_server.port}';
  Future<void> close() => _server.close(force: true);

  bool offline = false;
  int requests = 0;
  int downloads = 0;
  int commits = 0;
  int uploads = 0;
  List<int> bytes = utf8.encode(initial);
  Map<String, dynamic>? _stage;
  List<int>? _staged;
  String get _revision => 'r${commits + 1}';
  String get _cursor => 'c${commits + 1}';
  String get _operation => 'op${commits + 1}';

  Future<void> _handle(HttpRequest request) async {
    requests++;
    final response = request.response;
    try {
      final payload = await request.fold<List<int>>(
        [],
        (data, chunk) => data..addAll(chunk),
      );
      if (offline) {
        response.statusCode = 503;
        return;
      }
      final auth = request.headers.value('authorization');
      if (request.method == 'POST' &&
          request.uri.path.startsWith(_api) &&
          auth == 'Bearer loopback-token') {
        final body = jsonDecode(utf8.decode(payload)) as Map<String, dynamic>;
        final result = _post(request.uri.path.substring(_api.length), body);
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode(result));
        return;
      }

      if (auth?.startsWith('AWS4-HMAC-SHA256 Credential=loopback-key/') !=
              true ||
          request.headers.value('x-amz-content-sha256') !=
              sha256.convert(payload).toString()) {
        response.statusCode = 403;
        return;
      }
      if (request.method == 'GET' &&
          request.uri.path == '/ess/$_bucket/$path' &&
          request.uri.queryParameters['versionId'] == _revision) {
        downloads++;
        response.add(bytes);
        return;
      }
      if (request.method == 'PUT' &&
          request.uri.path == '/ess/$_bucket/$_staging' &&
          _stage?['size'] == payload.length &&
          _stage?['sha256'] == sha256.convert(payload).toString()) {
        uploads++;
        _staged = payload;
        return;
      }
      response.statusCode = 400;
    } finally {
      await response.close();
    }
  }

  Map<String, dynamic> _post(String action, Map<String, dynamic> body) {
    if (action == 'baseline' || action == 'changes') {
      if (action == 'changes' && !{'c1', 'c2'}.contains(body['cursor'])) {
        throw StateError('Unexpected changes cursor');
      }
      return {
        'scope': _scope,
        'cursor': _cursor,
        'complete': true,
        'entries': [
          if (body['cursor'] != _cursor)
            {
              'kind': 'upsert',
              'operation_id': _operation,
              'revision': _revision,
              'path': path,
              'size': bytes.length,
              'sha256': sha256.convert(bytes).toString(),
            },
        ],
      };
    }
    if (body['scope'] != _scope) throw StateError('Wrong scope');
    if (action == 'download' &&
        body['path'] == path &&
        body['revision'] == _revision) {
      return {
        'bucket': _bucket,
        'key': path,
        'version_id': _revision,
        'sha256': sha256.convert(bytes).toString(),
      };
    }
    if (action == 'stage' && body['request_id'] is String) {
      _stage = body;
      return {'bucket': _bucket, 'key': _staging};
    }
    if (action == 'commit' &&
        body['action'] == 'replace' &&
        body['path'] == path &&
        body['expected_revision'] == _revision &&
        _staged != null &&
        _stage!.entries.every((entry) => body[entry.key] == entry.value)) {
      bytes = _staged!;
      _staged = null;
      commits++;
      return {
        'committed': true,
        'operation_id': _operation,
        'request_id': body['request_id'],
        'revision': _revision,
      };
    }
    throw StateError('Unexpected $action request');
  }
}
