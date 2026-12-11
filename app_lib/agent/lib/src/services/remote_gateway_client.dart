import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:crypto/crypto.dart';

import 'agent_gateway.dart' show GatewayProblem;

/// Native Flutter transport. Disconnection affects observation only. The host
/// continues all work and supplies a fresh projection for an expired cursor.
class RemoteGatewayClient {
  RemoteGatewayClient(this.vault);
  final VaultRepository vault;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  static const _key = 'agent.gateway.client';
  WebSocket? _socket;
  int _generation = 0;
  Uri? _base;
  String? _credential;
  Uri? get endpoint => _base;

  static Uri _validateEndpoint(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.hasQuery ||
        !(uri.scheme == 'https' ||
            uri.scheme == 'http' && ['127.0.0.1', '::1'].contains(uri.host)) ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const GatewayProblem(400, 'Use an HTTPS host or a loopback tunnel');
    }
    return uri;
  }

  Future<bool> restore() async {
    final value = await vault.read(key: _key);
    if (value == null) return false;
    final data = jsonDecode(value) as Map;
    _base = _validateEndpoint(data['endpoint'] as String);
    _credential = data['token'] as String;
    return true;
  }

  Future<Map<String, dynamic>> connect(String endpoint, String token) async {
    final uri = _validateEndpoint(endpoint);
    if (!RegExp(
      r'^[A-Za-z0-9_-]{1,100}\.[A-Za-z0-9_-]{43}$',
    ).hasMatch(token.trim())) {
      throw const GatewayProblem(400, 'Invalid device credential');
    }
    await pause();
    _base = uri;
    _credential = token.trim();
    try {
      final state = await snapshot();
      await vault.write(
        key: _key,
        value: jsonEncode({'endpoint': uri.toString(), 'token': _credential}),
      );
      return state;
    } catch (_) {
      _base = null;
      _credential = null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Map? body,
  }) async {
    final uri = _base;
    if (uri == null || _credential == null) {
      throw const GatewayProblem(401, 'Connect a host first');
    }
    final req = await _http.openUrl(method, uri.resolve(path));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_credential');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final response = await req.close().timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // A redirect is never followed with this credential.
      final socket = await response.detachSocket();
      socket.destroy();
      throw GatewayProblem(
        response.statusCode,
        'Gateway rejected the request (${response.statusCode})',
      );
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 8))) {
      if (bytes.length + chunk.length > 2 * 1024 * 1024) {
        throw const GatewayProblem(413, 'Snapshot exceeds client limit');
      }
      bytes.addAll(chunk);
    }
    return (jsonDecode(utf8.decode(bytes)) as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> snapshot() => _json('GET', '/v1/snapshot');
  Future<Map<String, dynamic>> submit(Map<String, dynamic> request) =>
      _json('POST', '/v1/requests', body: request);

  final _submissions = <String, Future<Map<String, dynamic>>>{};

  /// Keep the key across a failed response or mobile process restart. The
  /// Vault contains only a digest and random request id, never another copy of
  /// the task text. A confirmed repeat button press starts a fresh intent.
  Future<Map<String, dynamic>> submitIntent(Map<String, dynamic> fields) {
    if (fields.containsKey('id')) {
      throw ArgumentError('Request id is assigned by the client');
    }
    final fingerprint = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              _base?.toString(),
              _credential?.split('.').first,
              fields,
            ]),
          ),
        )
        .toString();
    final key = 'agent.gateway.pending.$fingerprint';
    return _submissions.putIfAbsent(key, () async {
      try {
        var id = await vault.read(key: key);
        if (id == null) {
          final random = Random.secure();
          id = base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
          await vault.write(key: key, value: id);
        }
        final result = await submit({'id': id, ...fields});
        await vault.delete(key: key);
        return result;
      } finally {
        _submissions.remove(key);
      }
    });
  }

  Stream<List<int>> artifact(String id) async* {
    if (_base == null ||
        _credential == null ||
        !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id)) {
      throw const GatewayProblem(400, 'Invalid artifact');
    }
    final req = await _http.getUrl(_base!.resolve('/v1/artifacts/$id'));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_credential');
    final response = await req.close().timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      (await response.detachSocket()).destroy();
      throw GatewayProblem(response.statusCode, 'Artifact unavailable');
    }
    yield* response.timeout(const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> projectFile(String path, {bool list = false}) =>
      _json(
        'GET',
        Uri(
          path: '/v1/files',
          queryParameters: {'kind': list ? 'list' : 'read', 'path': path},
        ).toString(),
      );

  Stream<Map<String, dynamic>> observe({Map<String, dynamic>? initial}) async* {
    final generation = ++_generation;
    var state = initial ?? await snapshot();
    var cursor = state['cursor'] as int;
    var history = (state['events'] as List).cast<Map>();
    yield state;
    var attempts = 0;
    while (generation == _generation && _base != null) {
      WebSocket? socket;
      try {
        final endpoint = _base!;
        final uri = endpoint.replace(
          scheme: endpoint.scheme == 'https' ? 'wss' : 'ws',
          path: '/v1/events',
          queryParameters: {'after': '$cursor'},
        );
        socket = await WebSocket.connect(
          uri.toString(),
          headers: {HttpHeaders.authorizationHeader: 'Bearer $_credential'},
          compression: CompressionOptions.compressionOff,
          maxPayloadLength: 2 * 1024 * 1024,
          customClient: _NoRedirectClient(_http),
        ).timeout(const Duration(seconds: 8));
        if (generation != _generation) break;
        _socket = socket;
        await for (final data in socket.timeout(const Duration(seconds: 20))) {
          if (generation != _generation) break;
          final packet = jsonDecode(data as String) as Map;
          final snapshot = (packet['state'] as Map).cast<String, dynamic>();
          final updates = (snapshot['events'] as List).cast<Map>();
          history = packet['type'] == 'reset'
              ? updates
              : [
                  ...history,
                  ...updates.where((e) => (e['cursor'] as int) > cursor),
                ];
          if (history.length > 128) {
            history = history.sublist(history.length - 128);
          }
          cursor = snapshot['cursor'] as int;
          state = {...snapshot, 'events': history};
          socket.add('ack:$cursor');
          attempts = 0;
          yield state;
        }
      } on Exception {
        if (generation != _generation) break;
      } finally {
        if (identical(_socket, socket)) _socket = null;
        await socket?.close();
      }
      if (generation == _generation) {
        yield {...state, 'disconnected': true};
        await Future<void>.delayed(Duration(seconds: 1 << min(attempts++, 3)));
        if (generation != _generation) break;
        // An explicit revoke stops the automatic reconnect loop.
        try {
          await snapshot();
        } on GatewayProblem catch (e) {
          if (e.status == 401 || e.status == 403) rethrow;
        } on IOException {
          /* wait for the host */
        } on TimeoutException {
          /* wait for the host */
        }
      }
    }
  }

  Future<void> pause() async {
    _generation++;
    await _socket?.close();
    _socket = null;
  }

  Future<void> forget() async {
    await pause();
    _base = null;
    _credential = null;
    await vault.delete(key: _key);
  }

  Future<void> close() async {
    await pause();
    _http.close(force: true);
  }
}

class _NoRedirectClient implements HttpClient {
  const _NoRedirectClient(this.delegate);
  final HttpClient delegate;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await delegate.openUrl(method, url);
    request.followRedirects = false;
    return request;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
