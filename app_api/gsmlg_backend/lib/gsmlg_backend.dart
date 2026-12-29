/// The native client for the versioned GSMLG mobile API.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A safe diagnostic that omits response bodies, tokens and query strings.
final class BackendException implements Exception {
  const BackendException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => 'BackendException ($statusCode): $message';
}

typedef _Json = Map<String, dynamic>;

/// Own one instance per configured server and vault entry. Never log the
/// serialized session or pass it to model providers or background isolates.
final class BackendClient {
  BackendClient({
    required String serviceUrl,
    required Future<String?> Function() readSession,
    required Future<void> Function(String?) writeSession,
  }) : _read = readSession,
       _write = writeSession,
       _origin = _validateOrigin(serviceUrl) {
    _http.connectionTimeout = const Duration(seconds: 10);
    if (_origin.scheme == 'http') _http.findProxy = (_) => 'DIRECT';
  }

  final HttpClient _http = HttpClient();
  final Uri _origin;
  final Future<String?> Function() _read;
  final Future<void> Function(String?) _write;
  Future<void> _pending = Future<void>.value();
  bool _closed = false;
  static const _unauthorized = BackendException(401, 'Sign in again.');

  String get apiBaseUrl => '${_origin.origin}/api/v1';

  static Uri _validateOrigin(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                (uri.host == 'localhost' ||
                    InternetAddress.tryParse(uri.host)?.isLoopback == true))) ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const BackendException(0, 'Enter a valid HTTPS server origin.');
    }
    return uri;
  }

  // Serialize all credential mutations. Two callers must never redeem the same
  // refresh token, and logout must win over an in-flight token refresh.
  Future<T> _exclusive<T>(Future<T> Function() fn) {
    final run = _pending.then((_) {
      if (_closed) throw const BackendException(0, 'Client closed.');
      return fn();
    });
    _pending = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> login({
    required String email,
    required String password,
    required String deviceName,
  }) => _signIn('login', email, password, deviceName);

  Future<void> register({
    required String email,
    required String password,
    required String deviceName,
  }) => _signIn('register', email, password, deviceName);

  Future<void> _signIn(
    String action,
    String email,
    String password,
    String deviceName,
  ) => _exclusive(() async {
    final result = await _send(
      'auth/$action',
      body: {
        'email': email.trim(),
        'password': password,
        'device_name': deviceName.trim(),
      },
    );
    await _save(result);
  });

  Future<String> _save(_Json data, {_Json? previous}) async {
    final ttl = data['expires_in'];
    final access = data['access_token'];
    final refresh = data['refresh_token'];
    final account = data['account_id'];
    final device = data['device_id'];
    if (ttl is! int ||
        ttl <= 0 ||
        access is! String ||
        !access.startsWith('gsa_') ||
        refresh is! String ||
        refresh.isEmpty ||
        account is! String ||
        account.isEmpty ||
        device is! String ||
        device.isEmpty ||
        (previous != null &&
            (previous['account_id'] != account ||
                previous['device_id'] != device))) {
      throw const BackendException(502, 'Invalid device session.');
    }
    if (_closed) throw const BackendException(0, 'Client closed.');
    await _write(
      jsonEncode({
        'origin': _origin.origin,
        'account_id': account,
        'device_id': device,
        'access_token': access,
        'refresh_token': refresh,
        'expires_at': DateTime.now().millisecondsSinceEpoch + ttl * 1000,
      }),
    );
    return access;
  }

  Future<_Json> _session() async {
    final raw = await _read();
    if (raw != null) {
      try {
        final value = jsonDecode(raw);
        if (value is _Json &&
            value['origin'] == _origin.origin &&
            value['account_id'] is String &&
            value['device_id'] is String &&
            value['access_token'] is String &&
            value['refresh_token'] is String &&
            value['expires_at'] is int) {
          return value;
        }
      } on FormatException {
        throw _unauthorized;
      }
    }
    throw _unauthorized;
  }

  /// Resolve a short-lived bearer for this origin only, optionally bound to a
  /// saved model's owner. Refresh slightly early to cover request transit time.
  Future<String> accessToken({String? accountId}) =>
      _exclusive(() => _accessToken(accountId: accountId));

  Future<String> _accessToken({String? accountId, String? rejected}) async {
    final session = await _session();
    if (accountId != null && session['account_id'] != accountId) {
      throw _unauthorized;
    }
    final current = session['access_token'] as String;
    if (current != rejected &&
        (session['expires_at'] as int) >
            DateTime.now().millisecondsSinceEpoch + 30000) {
      return current;
    }
    try {
      final result = await _send(
        'auth/refresh',
        body: {'refresh_token': session['refresh_token']},
      );
      return await _save(result, previous: session);
    } on BackendException catch (error) {
      if (error.statusCode == 401) await _write(null);
      rethrow;
    }
  }

  /// Always erase local credentials, including when a server is offline.
  Future<void> logout() => _exclusive(() async {
    try {
      final token = await _accessToken();
      try {
        await _send('auth/logout', token: token, body: {});
      } on BackendException catch (error) {
        if (error.statusCode != 401) rethrow;
        final fresh = await _accessToken(rejected: token);
        await _send('auth/logout', token: fresh, body: {});
      }
    } on BackendException catch (error) {
      if (error.statusCode != 401) rethrow;
    } finally {
      await _write(null);
    }
  });

  Future<Map<String, dynamic>> config() => _send('config');
  Future<Map<String, dynamic>> capabilities() => _get('capabilities');
  Future<Map<String, dynamic>> me() => _get('me');
  Future<Map<String, dynamic>> usage() => _get('usage');
  Future<List<Map<String, dynamic>>> devices() async {
    final data = (await _get('devices'))['data'];
    if (data is! List ||
        data.any(
          (item) =>
              item is! _Json ||
              item['id'] is! String ||
              item['name'] is! String,
        )) {
      throw const BackendException(502, 'Invalid device list.');
    }
    return data.cast<_Json>();
  }

  Future<void> renameDevice(String name) => _exclusive(() async {
    await _send(
      'devices',
      token: await _accessToken(),
      body: {'device_name': name.trim()},
    );
  });

  /// Current-device revocation goes through logout so the vault is cleared.
  Future<void> revokeDevice(String id) => _exclusive(() async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(id) ||
        id == (await _session())['device_id']) {
      throw const BackendException(400, 'Select a different device.');
    }
    await _send('devices/$id', token: await _accessToken(), method: 'DELETE');
  });

  Future<List<String>> models({bool chatOnly = false}) => _items(
    'models',
    'id',
    query: chatOnly ? {'api': 'chat_completions'} : null,
  );

  /// Explicit submissions only. Do not replay a paid lookup or upload.
  Future<_Json> _submit(String route, _Json body) async =>
      _send(route, body: body, token: await accessToken());

  static const dnsTypes = ['A', 'AAAA', 'CNAME', 'MX', 'NS', 'TXT'];
  static const maxImageBytes = 3 * 1024 * 1024;

  Future<List<String>> dns(String query, String type) async {
    if (query.trim().isEmpty || !dnsTypes.contains(type)) {
      throw const BackendException(422, 'Invalid DNS query.');
    }
    final data = (await _submit('lookup/dns', {
      'query': query.trim(),
      'type': type,
    }))['data'];
    if (data is! List || data.any((entry) => entry is! String)) {
      throw const BackendException(502, 'Invalid DNS response.');
    }
    return data.cast<String>();
  }

  Future<Map<String, dynamic>?> ipLocation(String query) async {
    final address = InternetAddress.tryParse(query.trim());
    if (address == null || query.contains('%')) {
      throw const BackendException(422, 'Invalid IP address.');
    }
    final response = await _submit('lookup/ip', {'query': address.address});
    if (!response.containsKey('data') || response['data'] is! _Json?) {
      throw const BackendException(502, 'Invalid location response.');
    }
    return response['data'] as _Json?;
  }

  Future<String> ocr(List<int> bytes) async {
    if (bytes.length > maxImageBytes) {
      throw const BackendException(422, 'Image is too large.');
    }
    final type = switch (bytes) {
      [137, 80, 78, 71, 13, 10, 26, 10, _, ...] => 'png',
      [255, 216, 255, _, ...] => 'jpeg',
      _ => throw const BackendException(422, 'Select a PNG or JPEG.'),
    };
    final response = await _submit('ocr', {
      'image': 'data:image/$type;base64,${base64Encode(bytes)}',
    });
    final content = response['content'];
    if (content is! String) {
      throw const BackendException(502, 'Invalid OCR response.');
    }
    return content;
  }

  Future<List<String>> whois(String query) =>
      _items('lookup/whois', 'data', query: {'query': query});

  Future<List<String>> _items(
    String route,
    String field, {
    Map<String, String>? query,
  }) async {
    final data = (await _get(route, query: query))['data'];
    if (data is! List) {
      throw const BackendException(502, 'Invalid list response.');
    }
    return data
        .whereType<_Json>()
        .map((e) => e[field])
        .whereType<String>()
        .toList();
  }

  Future<_Json> _get(String route, {Map<String, String>? query}) async {
    final credentials = await _exclusive(() async {
      final token = await _accessToken();
      return (token, (await _session())['account_id'] as String);
    });
    try {
      return await _send(route, token: credentials.$1, query: query);
    } on BackendException catch (error) {
      if (error.statusCode != 401) rethrow;
      final fresh = await _exclusive(
        () => _accessToken(accountId: credentials.$2, rejected: credentials.$1),
      );
      return _send(route, token: fresh, query: query);
    }
  }

  Future<_Json> _send(
    String route, {
    String? token,
    String? method,
    _Json? body,
    Map<String, String>? query,
  }) async {
    if (_closed) throw const BackendException(0, 'Client closed.');
    final uri = Uri.parse('$apiBaseUrl/$route').replace(queryParameters: query);
    HttpClientRequest? pending;
    try {
      return await (() async {
        final request = await _http.openUrl(
          method ?? (body == null ? 'GET' : 'POST'),
          uri,
        );
        pending = request;
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) {
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        if (body != null) {
          request.headers.contentType = ContentType.json;
          request.add(utf8.encode(jsonEncode(body)));
        }
        final response = await request.close();
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) {
            throw const BackendException(502, 'Response too large.');
          }
          bytes.addAll(chunk);
        }
        final status = response.statusCode;
        if (status < 200 || status >= 300) {
          throw BackendException(status, switch (status) {
            400 || 422 => 'Check the information you entered.',
            401 => 'Authentication failed.',
            403 => 'Access denied.',
            409 => 'Account unavailable.',
            429 => 'Too many requests. Try again later.',
            _ => 'Server request failed.',
          });
        }
        if (status == 204) return <String, dynamic>{};
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! _Json) throw const FormatException();
        return decoded;
      })().timeout(Duration(seconds: route == 'ocr' ? 125 : 30));
    } on TimeoutException {
      pending?.abort();
      throw const BackendException(0, 'Server request timed out.');
    } on IOException {
      throw const BackendException(0, 'Could not reach the server.');
    } on FormatException {
      throw const BackendException(502, 'Invalid server response.');
    }
  }

  void close() {
    _closed = true;
    _http.close(force: true);
  }
}
