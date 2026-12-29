import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gsmlg_backend/gsmlg_backend.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late BackendClient client;
  late String origin;
  late List<String> calls;
  String? saved;
  late bool rejectFirst;
  late bool redirect;
  late bool rejectRefresh;

  BackendClient create(String url) => BackendClient(
    serviceUrl: url,
    readSession: () async => saved,
    writeSession: (value) async {
      saved = value;
    },
  );

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = 'http://127.0.0.1:${server.port}';
    client = create(origin);
    calls = [];
    saved = null;
    redirect = rejectFirst = rejectRefresh = false;
    server.listen((request) async {
      final path = request.uri.path;
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      final response = request.response;
      final body = await utf8.decoder.bind(request).join();
      calls.add(path);
      response.headers.contentType = ContentType.json;
      Object? result;
      if (redirect) {
        response.statusCode = 307;
        response.headers.set('location', '$origin/leaked');
      } else if (path.startsWith('/api/v1/auth/') && !path.endsWith('logout')) {
        expect(auth, isNull);
        final params = jsonDecode(body) as Map;
        final refresh = path.endsWith('/refresh');
        if (refresh) {
          expect(params, {'refresh_token': 'gsr_1'});
          if (rejectRefresh) response.statusCode = 401;
        } else {
          expect(params, {
            'email': 'person@example.org',
            'password': 'example-pass',
            'device_name': 'Phone',
          });
        }
        result = {
          'access_token': refresh ? 'gsa_2' : 'gsa_1',
          'refresh_token': refresh ? 'gsr_2' : 'gsr_1',
          'account_id': 'user',
          'device_id': 'phone',
          'expires_in': 900,
        };
      } else if (path == '/api/v1/config') {
        expect(auth, isNull);
        result = {'registration_enabled': true};
      } else if (auth == 'Bearer gsa_1' && rejectFirst) {
        response.statusCode = 401;
        result = {'error': 'private context must not leak'};
      } else {
        expect(auth, rejectFirst ? 'Bearer gsa_2' : 'Bearer gsa_1');
        switch (path) {
          case '/api/v1/auth/logout':
            response.statusCode = 204;
          case '/api/v1/lookup/whois':
            expect(request.uri.queryParameters['query'], 'example.org');
            result = {
              'data': [
                {'server': 'test', 'data': 'domain record'},
              ],
            };
          case '/api/v1/devices':
            if (request.method == 'GET') {
              result = {
                'data': [
                  {'name': 'Office', 'id': 'pc'},
                ],
              };
            } else {
              expect(request.method, 'POST');
              expect(jsonDecode(body), {'device_name': 'Mobile'});
              result = {'id': 'phone', 'name': 'Mobile'};
            }
          case '/api/v1/devices/pc':
            expect(request.method, 'DELETE');
            response.statusCode = 204;
          case '/api/v1/lookup/dns':
            expect(request.method, 'POST');
            expect(request.uri.hasQuery, isFalse);
            expect(jsonDecode(body), {'query': 'example.org', 'type': 'MX'});
            result = {
              'type': 'MX',
              'data': ['10 mx.example.org'],
            };
          case '/api/v1/lookup/ip':
            expect(request.method, 'POST');
            expect(jsonDecode(body), {'query': '1.1.1.1'});
            result = {
              'data': {
                'country': {'iso_code': 'AU'},
              },
            };
          case '/api/v1/ocr':
            expect(request.method, 'POST');
            expect(jsonDecode(body), {
              'image': 'data:image/jpeg;base64,/9j/2Q==',
            });
            result = {'content': 'example text'};
          case '/api/v1/models'
              when request.uri.queryParameters['api'] == 'chat_completions':
            result = {
              'data': [
                {'id': 'chat'},
              ],
            };
          case '/api/v1/models':
            result = {
              'data': [
                {'id': 'small'},
              ],
            };
          case '/api/v1/me':
            result = {'id': 'user'};
          case '/api/v1/usage':
            result = {'total_tokens': 42};
          case '/api/v1/capabilities':
            result = {
              'services': ['whois', 'models'],
            };
          default:
            fail(path);
        }
      }
      if (result != null) response.write(jsonEncode(result));
      await response.close();
    });
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  Future<void> login() => client.login(
    email: 'person@example.org',
    password: 'example-pass',
    deviceName: 'Phone',
  );
  final unauthorized = isA<BackendException>().having(
    (e) => e.statusCode,
    'status',
    401,
  );

  test('versioned JSON and OpenAI responses use scoped credentials', () async {
    expect((await client.config())['registration_enabled'], true);
    await client.register(
      email: 'person@example.org',
      password: 'example-pass',
      deviceName: 'Phone',
    );
    expect(saved, isNot(contains('example-pass')));
    expect(client.apiBaseUrl, '$origin/api/v1');
    expect((await client.me())['id'], 'user');
    expect((await client.capabilities())['services'], ['whois', 'models']);
    expect(await client.models(), ['small']);
    expect(await client.whois('example.org'), ['domain record']);
    expect((await client.usage())['total_tokens'], 42);
    await client.logout();
    expect(saved, isNull);
    expect(calls.last, '/api/v1/auth/logout');
    await expectLater(client.me(), throwsA(unauthorized));
  });

  test(
    'chat catalog and explicit cloud tools use the signed in account',
    () async {
      await login();
      expect(await client.models(chatOnly: true), ['chat']);
      expect(await client.dns('example.org', 'MX'), ['10 mx.example.org']);
      expect(
        (await client.ipLocation('1.1.1.1'))?['country']['iso_code'],
        'AU',
      );
      expect(await client.ocr([255, 216, 255, 217]), 'example text');
      expect(calls.where((path) => path.endsWith('/ocr')), hasLength(1));
    },
  );

  test('invalid cloud inputs never leave the device', () async {
    await login();
    for (final call in [
      () => client.dns('example.org', 'ANY'),
      () => client.ipLocation('name.invalid'),
      () => client.ocr([1, 2]),
      () => client.ocr(List.filled(BackendClient.maxImageBytes + 1, 0)),
    ]) {
      await expectLater(call(), throwsA(isA<BackendException>()));
    }
    expect(calls, hasLength(1));
  });

  test('an OCR rejection never replays the upload', () async {
    await login();
    rejectFirst = true;
    await expectLater(client.ocr([255, 216, 255, 217]), throwsA(unauthorized));
    expect(calls, ['/api/v1/auth/login', '/api/v1/ocr']);
  });

  test(
    'device changes cannot delete the local session or change routes',
    () async {
      await login();
      expect((await client.devices()).single['name'], 'Office');
      await client.renameDevice('Mobile');
      await client.revokeDevice('pc');
      await expectLater(
        client.revokeDevice('phone'),
        throwsA(isA<BackendException>()),
      );
      await expectLater(
        client.revokeDevice('../me'),
        throwsA(isA<BackendException>()),
      );
      expect(calls.last, '/api/v1/devices/pc');
      expect(saved, isNotNull);
    },
  );

  test('concurrent 401 responses redeem the refresh token only once', () async {
    await login();
    rejectFirst = true;
    await Future.wait([client.me(), client.usage(), client.capabilities()]);
    expect(calls.where((p) => p.endsWith('refresh')), hasLength(1));
    expect(await client.accessToken(accountId: 'user'), 'gsa_2');
    expect(saved, isNot(contains('gsr_1')));
  });

  test('rejected rotation clears the session', () async {
    await login();
    rejectFirst = rejectRefresh = true;
    await expectLater(client.me(), throwsA(unauthorized));
    expect(saved, isNull);
  });

  test(
    'proactive rotation and sign-out serialize without restoring a session',
    () async {
      await login();
      final data = jsonDecode(saved!) as Map;
      data['expires_at'] = 0;
      saved = jsonEncode(data);
      rejectFirst = true;
      await Future.wait([client.accessToken(), client.logout()]);
      expect(saved, isNull);
      expect(calls.last, '/api/v1/auth/logout');
    },
  );

  test(
    'a different account or server cannot reuse these credentials',
    () async {
      await login();
      await expectLater(
        client.accessToken(accountId: 'other'),
        throwsA(unauthorized),
      );
      final other = create('https://other.example.org');
      addTearDown(other.close);
      await expectLater(other.accessToken(), throwsA(unauthorized));
      expect(calls, hasLength(1));
    },
  );

  test('no cleartext remote origins, URL credentials or redirects', () async {
    for (final value in [
      'http://example.org',
      'https://user:pass@example.org',
      'https://example.org/path',
      'https://example.org?a=1',
      'https://example.org/#hash',
    ]) {
      expect(() => create(value), throwsA(isA<BackendException>()));
    }
    await login();
    redirect = true;
    await expectLater(client.me(), throwsA(isA<BackendException>()));
    expect(calls.last, '/api/v1/me');
    await expectLater(client.logout(), throwsA(isA<BackendException>()));
    expect(saved, isNull);
  });
}
