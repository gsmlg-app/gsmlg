import 'dart:convert';
import 'dart:io';

import 'package:app_secure_storage/vault_repository.dart';
import 'package:auth_bloc/auth_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Vault implements VaultRepository {
  final values = <String, String>{};

  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }

  @override
  Future<bool> containsKey({required String key}) async =>
      values.containsKey(key);

  @override
  Future<void> deleteAll() async => values.clear();

  @override
  Future<Map<String, String>> readAll() async => values;
}

void main() {
  late HttpServer server;
  late String url;
  late AuthBloc bloc;
  late BackendSession session;
  late _Vault vault;
  late SharedPreferences prefs;
  final requests = <String>[];
  var registration = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    vault = _Vault();
    session = BackendSession(prefs, vault);
    bloc = AuthBloc(session);
    requests.clear();
    registration = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final path = request.uri.path;
      requests.add(path);
      final response = request.response;
      response.headers.contentType = ContentType.json;
      final body = await utf8.decoder.bind(request).join();
      switch (path) {
        case '/api/v1/config':
          response.write(jsonEncode({'registration_enabled': registration}));
        case '/api/v1/auth/register':
        case '/api/v1/auth/login':
          expect(jsonDecode(body)['device_name'], 'test-phone');
          response.write(jsonEncode({
            'account_id': 'alice',
            'device_id': 'device',
            'access_token': 'gsa_ephemeral',
            'refresh_token': 'vault-only',
            'expires_in': 3600,
          }));
        default:
          expect(request.headers.value(HttpHeaders.authorizationHeader),
              'Bearer gsa_ephemeral');
          response.write(jsonEncode(switch (path) {
            '/api/v1/me' => {
                'email': 'alice@example.com',
                'id': 'alice',
                'device_id': 'device'
              },
            '/api/v1/capabilities' => {
                'services': ['models', 'chat_completions', 'usage', 'whois'],
              },
            '/api/v1/usage' => {'total_tokens': 123},
            '/api/v1/models' => {
                'data': [
                  {'id': 'test-model'},
                ],
              },
            '/api/v1/lookup/whois' => {
                'data': [
                  {'data': request.uri.queryParameters['query']},
                ],
              },
            '/api/v1/devices' => {
                'data': [
                  {'id': 'device', 'name': 'here'},
                  {
                    'id': '123e4567-e89b-12d3-a456-426614174000',
                    'name': 'other'
                  },
                ],
              },
            '/api/v1/devices/123e4567-e89b-12d3-a456-426614174000' => {},
            '/api/v1/auth/logout' => {},
            _ => throw StateError('Unexpected path $path'),
          }));
      }
      await response.close();
    });
  });

  tearDown(() async {
    await bloc.close();
    session.close();
    await server.close(force: true);
  });

  AuthSignIn signIn({bool register = false}) => AuthSignIn(
        url: url,
        email: 'alice@example.com',
        password: 'password-in-memory',
        deviceName: 'test-phone',
        register: register,
      );

  Future<AuthState> send(AuthEvent event) {
    final next = bloc.stream.firstWhere((s) => s is! AuthLoading);
    bloc.add(event);
    return next;
  }

  test('sign-in, discovery, scoped model token, opt-in WHOIS and logout',
      () async {
    expect(await send(const AuthSyncState()), isA<AuthSignedOut>());
    expect(requests, isEmpty);
    final state = await send(signIn()) as AuthSuccess;
    expect(state.overview.usage?['total_tokens'], 123);
    expect(state.overview.profile.models, ['test-model']);
    expect(vault.values.values.single, contains('vault-only'));
    final stored = prefs.getKeys().map(prefs.get).join();
    for (final secret in [
      'gsa_ephemeral',
      'vault-only',
      'password-in-memory'
    ]) {
      expect(stored, isNot(contains(secret)));
      expect(state.toString(), isNot(contains(secret)));
      expect(signIn().toString(), isNot(contains(secret)));
    }
    final base = '$url/api/v1';
    expect(await session.tokenFor(base, 'alice'), 'gsa_ephemeral');
    await expectLater(session.tokenFor(base, 'bob'), throwsStateError);
    await expectLater(
        session.tokenFor('$base/elsewhere', 'alice'), throwsStateError);
    expect(await session.cloudLookup('example.com'), isNull);
    expect(requests, isNot(contains('/api/v1/lookup/whois')));
    await send(const AuthCloudWhois(true));
    expect(await session.cloudLookup('example.com'), ['example.com']);
    expect(await send(const AuthSignOut()), isA<AuthSignedOut>());
    expect(vault.values, isEmpty);
    expect(session.profile, isNull);
    await expectLater(session.tokenFor(base, 'alice'), throwsStateError);
    expect(requests.last, '/api/v1/auth/logout');
  });

  test('device list is optional, only other devices are revocable', () async {
    final state = await send(signIn()) as AuthSuccess;
    expect(requests, isNot(contains('/api/v1/devices')));
    final devices = await session.devices(state.overview);
    expect(devices, hasLength(2));
    await expectLater(
        session.revokeDevice(state.overview, 'device'), throwsStateError);
    final id = devices.last['id'] as String;
    await session.revokeDevice(state.overview, id);
    expect(requests.last, '/api/v1/devices/$id');
    await session.logout();
    await expectLater(session.devices(state.overview), throwsStateError);
  });

  test('registration checks server policy before sending credentials',
      () async {
    registration = false;
    final state = await send(signIn(register: true)) as AuthFailure;
    expect(state.reason, AuthError.registrationDisabled);
    expect(requests, ['/api/v1/config']);
    expect(vault.values, isEmpty);
    registration = true;
    expect(await send(signIn(register: true)), isA<AuthSuccess>());
    expect(requests, contains('/api/v1/auth/register'));
  });

  test('session survives restart but refuses a different vault identity',
      () async {
    await send(signIn());
    final restored = BackendSession(prefs, vault);
    addTearDown(restored.close);
    expect((await restored.refresh())?.email, 'alice@example.com');
    final entry = vault.values.entries.single;
    final data = jsonDecode(entry.value) as Map;
    data['account_id'] = 'other';
    vault.values[entry.key] = jsonEncode(data);
    await expectLater(
        restored.tokenFor('$url/api/v1', 'alice'), throwsA(anything));
  });
}
