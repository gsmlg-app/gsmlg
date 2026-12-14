import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aws_common/aws_common.dart';
import 'package:aws_signature_v4/aws_signature_v4.dart';

import 'knowledge_transport.dart';

/// Dedicated clients keep Admin authorization, client certificates and ESS
/// signatures separate. Neither client captures traffic or follows redirects.
final class KnowledgeHttpTransport implements KnowledgeTransport {
  KnowledgeHttpTransport({
    required Uri admin,
    required String bundle,
    required String token,
    required Uri s3,
    required String accessKey,
    required String secretKey,
    SecurityContext? securityContext,
  }) : _admin = _endpoint(admin),
       _bundle = bundle,
       _token = token,
       _s3 = _endpoint(s3),
       _credentials = AWSCredentials(accessKey, secretKey) {
    if (!_segment(bundle) ||
        !RegExp(r'^[!-~]+$').hasMatch(token) ||
        !RegExp(r'^[!-~]+$').hasMatch(accessKey) ||
        !RegExp(r'^[!-~]+$').hasMatch(secretKey)) {
      throw const KnowledgeApiException(0, 'invalid_configuration');
    }
    _adminClient = _client(_admin, securityContext);
    _s3Client = _client(_s3)..autoUncompress = false;
  }

  final Uri _admin;
  final String _bundle;
  final String _token;
  final Uri _s3;
  final AWSCredentials _credentials;
  late final HttpClient _adminClient;
  late final HttpClient _s3Client;
  final _shutdown = Completer<void>();
  bool _closed = false;
  static const _timeout = Duration(seconds: 30);
  static const _actions = {
    'baseline',
    'changes',
    'download',
    'stage',
    'commit',
    'receipt',
  };
  static const _errors = {
    'invalid_path',
    'invalid_input',
    'invalid_cursor',
    'unauthorized',
    'forbidden',
    'not_found',
    'scope_changed',
    'revision_conflict',
    'idempotency_conflict',
    'namespace_conflict',
    'staging_mismatch',
    'cursor_expired',
    'version_unavailable',
    'operation_pending',
    'sync_not_ready',
    'unavailable',
  };

  static bool _segment(String value) =>
      value.isNotEmpty &&
      value != '.' &&
      value != '..' &&
      !value.contains(RegExp(r'[/\\\x00]'));

  static Uri _endpoint(Uri uri) {
    // Plain HTTP is restricted to a local ESS listener or loopback test server.
    final local =
        uri.host == 'localhost' ||
        InternetAddress.tryParse(uri.host)?.isLoopback == true;
    if (uri.host.isEmpty ||
        !(uri.scheme == 'https' || (uri.scheme == 'http' && local)) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const KnowledgeApiException(0, 'invalid_configuration');
    }
    return uri;
  }

  static HttpClient _client(Uri endpoint, [SecurityContext? context]) {
    final client = HttpClient(context: context)..connectionTimeout = _timeout;
    // Never expose a loopback Bearer token to an HTTP proxy from the environment.
    if (endpoint.scheme == 'http') client.findProxy = (_) => 'DIRECT';
    return client;
  }

  static String _encode(String segment) =>
      Uri.encodeQueryComponent(segment).replaceAll('+', '%20');

  static String _path(Uri endpoint, Iterable<String> parts) {
    final segments = [...endpoint.pathSegments, ...parts];
    return '/${segments.where((s) => s.isNotEmpty).map(_encode).join('/')}';
  }

  /// Socket and parsing exceptions can include full URLs and raw input.
  Future<T> _guard<T>(Future<T> Function() fn) async {
    if (_closed) throw const KnowledgeApiException(0, 'network_error');
    try {
      return await fn();
    } on TlsException {
      throw const KnowledgeApiException(0, 'tls_error');
    } on TimeoutException {
      throw const KnowledgeApiException(0, 'timeout');
    } on FileSystemException {
      throw const KnowledgeApiException(0, 'file_error');
    } on IOException {
      throw const KnowledgeApiException(0, 'network_error');
    } on StateError {
      if (!_closed) rethrow;
      throw const KnowledgeApiException(0, 'network_error');
    }
  }

  @override
  Future<Map<String, dynamic>> post(String action, Map<String, dynamic> body) =>
      _guard(() async {
        if (!_actions.contains(action)) {
          throw const KnowledgeApiException(0, 'invalid_input');
        }
        final uri = _admin.replace(
          path: _path(_admin, [
            'api',
            'gao_knowledge',
            'sync',
            'v1',
            _bundle,
            action,
          ]),
        );
        final bytes = utf8.encode(jsonEncode(body));
        final request = await _adminClient.postUrl(uri);
        request
          ..followRedirects = false
          ..contentLength = bytes.length
          ..headers.set(HttpHeaders.acceptHeader, 'application/json')
          ..headers.set(HttpHeaders.contentTypeHeader, 'application/json')
          ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token')
          ..add(bytes);
        final response = await _finish(request);
        final status = response.statusCode;
        Map<String, dynamic>? result;
        try {
          final text = await utf8.decoder
              .bind(response.timeout(_timeout))
              .join();
          final parsed = jsonDecode(text);
          if (parsed is Map<String, dynamic>) result = parsed;
        } on FormatException {
          // Proxies may return HTML or empty auth failures. Retain the status.
          result = null;
        }
        if (status == 200 && result != null && !result.containsKey('error')) {
          return result;
        }
        final error = result?['error'];
        final code = switch (status) {
          202 => 'operation_pending',
          401 => 'unauthorized',
          403 => 'forbidden',
          >= 300 && < 400 => 'redirect_refused',
          _ when error is String && _errors.contains(error) => error,
          503 => 'unavailable',
          _ => 'invalid_response',
        };
        throw KnowledgeApiException(status, code, result ?? const {});
      });

  Future<HttpClientResponse> _finish(HttpClientRequest request) async {
    try {
      return await request.close().timeout(_timeout);
    } on TimeoutException {
      request.abort();
      rethrow;
    }
  }

  @override
  Future<void> download({
    required String bucket,
    required String key,
    required String versionId,
    required File target,
  }) => _guard(() async {
    if (versionId.isEmpty || key.startsWith('.gsmlg-sync/')) {
      throw const KnowledgeApiException(0, 'invalid_input');
    }
    final response = await _object(bucket, key, versionId: versionId);
    final file = await target.open(mode: FileMode.write);
    try {
      await for (final bytes in response.timeout(_timeout)) {
        await file.writeFrom(bytes);
      }
      await file.flush();
    } finally {
      await file.close();
    }
  });

  @override
  Future<void> upload({
    required String bucket,
    required String key,
    required File source,
    required String sha256,
  }) => _guard(() async {
    final segments = key.split('/');
    if (segments.length != 5 ||
        segments[0] != '.gsmlg-sync' ||
        segments[1] != 'v1' ||
        segments[2] != _bundle ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)) {
      throw const KnowledgeApiException(0, 'invalid_input');
    }
    final response = await _object(bucket, key, source: source, digest: sha256);
    await response.timeout(_timeout).drain<void>();
  });

  Future<HttpClientResponse> _object(
    String bucket,
    String key, {
    String? versionId,
    File? source,
    String? digest,
    int attempt = 0,
  }) async {
    final parts = [bucket, ...key.split('/')];
    if (!parts.every(_segment)) {
      throw const KnowledgeApiException(0, 'invalid_path');
    }
    final length = await source?.length() ?? 0;
    final method = source == null ? AWSHttpMethod.get : AWSHttpMethod.put;
    final path = _path(_s3, parts);
    // CanonicalRequest accepts the digest of the immutable snapshot directly.
    // The high-level sign() call would buffer the whole upload to hash it again.
    final scope = AWSCredentialScope(
      region: 'us-east-1',
      service: AWSService.s3,
    );
    final signed = CanonicalRequest(
      request: AWSStreamedHttpRequest.raw(
        method: method,
        scheme: _s3.scheme,
        host: _s3.host,
        port: _s3.hasPort ? _s3.port : null,
        path: path,
        headers: {AWSHeaders.host: _s3.authority},
        queryParameters: versionId == null
            ? null
            : {'versionId': _encode(versionId)},
        contentLength: length,
      ),
      credentials: _credentials,
      credentialScope: scope,
      serviceConfiguration: S3ServiceConfiguration(),
      contentLength: length,
      payloadHash: digest ?? emptyPayloadHash,
    );
    const algorithm = AWSAlgorithm.hmacSha256;
    final signature = algorithm.sign(
      '$algorithm\n${scope.dateTime}\n$scope\n${signed.hash}',
      algorithm.deriveSigningKey(_credentials, scope),
    );
    // Use exactly the bytes canonicalized by the signer, including %20, not +.
    final uri = _s3.replace(
      path: path,
      query: versionId == null
          ? null
          : signed.canonicalQueryParameters.toString(),
    );
    final request = await _s3Client.openUrl(method.value, uri);
    request.followRedirects = false;
    signed.headers.forEach(request.headers.set);
    request.headers.set(
      HttpHeaders.authorizationHeader,
      '$algorithm Credential=${_credentials.accessKeyId}/$scope, '
      'SignedHeaders=${signed.signedHeaders}, Signature=$signature',
    );
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (source != null) {
      request.contentLength = length;
      try {
        await request
            .addStream(source.openRead())
            .timeout(const Duration(minutes: 30));
      } catch (_) {
        request.abort();
        rethrow;
      }
    }
    final response = await _finish(request);
    final status = response.statusCode;
    if (status == 200) return response;
    await response.timeout(_timeout).drain<void>();
    // ESS shares one token bucket across a client's transfers. Retry only
    // these idempotent GETs and immutable staged PUTs, signing each attempt.
    if ((status == 429 || status == 503) && attempt < 4 && !_closed) {
      final retry = int.tryParse(response.headers.value('retry-after') ?? '');
      final delay = Duration(seconds: (retry ?? (1 << attempt)).clamp(1, 30));
      await Future.any([Future<void>.delayed(delay), _shutdown.future]);
      if (_closed) throw const KnowledgeApiException(0, 'network_error');
      return _object(
        bucket,
        key,
        versionId: versionId,
        source: source,
        digest: digest,
        attempt: attempt + 1,
      );
    }
    throw KnowledgeApiException(status, switch (status) {
      401 || 403 => 's3_forbidden',
      404 when source == null => 'version_unavailable',
      >= 300 && < 400 => 'redirect_refused',
      _ => 's3_error',
    });
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _shutdown.complete();
    _adminClient.close(force: true);
    _s3Client.close(force: true);
  }
}
