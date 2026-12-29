import 'dart:async';
import 'dart:convert';

import 'package:app_secure_storage/vault_repository.dart';
import 'package:gsmlg_backend/gsmlg_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Public metadata for the model picker. Tokens never enter preferences,
/// model snapshots or the BLoC state.
class BackendProfile {
  const BackendProfile({
    required this.origin,
    required this.accountId,
    this.models = const [],
    this.cloudWhois = false,
  });

  final String origin;
  final String accountId;
  final List<String> models;
  final bool cloudWhois;
  String get apiBaseUrl => '$origin/api/v1';
  static const _key = 'gsmlg_backend_profile_v1';

  static BackendProfile? read(SharedPreferences prefs) {
    final value = prefs.getString(_key);
    if (value == null) return null;
    try {
      final data = jsonDecode(value) as Map;
      return BackendProfile(
        origin: data['origin'] as String,
        accountId: data['accountId'] as String,
        models: List<String>.from(data['models'] as List),
        cloudWhois: data['cloudWhois'] == true,
      );
    } on Object {
      return null;
    }
  }

  Future<void> _save(SharedPreferences prefs) async {
    final saved = await prefs.setString(
        _key,
        jsonEncode({
          'origin': origin,
          'accountId': accountId,
          'models': models,
          'cloudWhois': cloudWhois,
        }));
    if (!saved) throw StateError('Unable to save service settings.');
  }
}

typedef BackendOverview = ({
  BackendProfile profile,
  String email,
  String deviceId,
  List<String> services,
  Map<String, dynamic>? usage,
  bool incomplete,
});

/// The main isolate owns a single session. Serializing mutations with access
/// token resolution prevents an in-flight refresh from undoing sign-out.
class BackendSession {
  BackendSession(this._prefs, this._vault);

  static const defaultOrigin = 'https://api.gsmlg.app';
  final SharedPreferences _prefs;
  final VaultRepository _vault;
  BackendClient? _client;
  BackendProfile? get profile => BackendProfile.read(_prefs);
  Future<void> _pending = Future.value();

  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _pending.then((_) => work());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  String _key(String origin) =>
      'gsmlg_backend_${base64Url.encode(utf8.encode(origin))}';

  BackendClient _connect(String url) {
    final origin = Uri.parse(url).origin;
    final current = _client;
    if (current != null && current.apiBaseUrl == '$origin/api/v1') {
      return current;
    }
    final key = _key(origin);
    final client = BackendClient(
      serviceUrl: url,
      readSession: () => _vault.read(key: key),
      writeSession: (value) => value == null
          ? _vault.delete(key: key)
          : _vault.write(key: key, value: value),
    );
    current?.close();
    return _client = client;
  }

  Future<void> authenticate({
    required String url,
    required String email,
    required String password,
    required String deviceName,
    required bool register,
  }) =>
      _serial(() async {
        if (profile != null) throw StateError('Sign out first.');
        final client = _connect(url);
        final origin = Uri.parse(client.apiBaseUrl).origin;
        if (register &&
            (await client.config())['registration_enabled'] != true) {
          throw const RegistrationDisabled();
        }
        final signIn = register ? client.register : client.login;
        await signIn(email: email, password: password, deviceName: deviceName);
        try {
          final session = await _vault.read(key: _key(origin));
          final id = (jsonDecode(session!) as Map)['account_id'] as String;
          if (id.isEmpty) throw const FormatException();
          await BackendProfile(origin: origin, accountId: id)._save(_prefs);
        } catch (_) {
          await _vault.delete(key: _key(origin));
          rethrow;
        }
      });

  Future<BackendOverview?> refresh() => _serial(() async {
        final current = profile;
        if (current == null) return null;
        final client = _connect(current.origin);
        await client.accessToken(accountId: current.accountId);
        final user = await client.me();
        if (user['id'] != current.accountId) {
          throw StateError('Account mismatch.');
        }
        final capabilities = await client.capabilities();
        final services = List<String>.from(capabilities['services'] as List);
        var incomplete = false;
        List<String> models = const [];
        Map<String, dynamic>? usage;
        if (services.contains('models') &&
            services.contains('chat_completions')) {
          try {
            models = await client.models(chatOnly: true);
          } catch (_) {
            incomplete = true;
            models = current.models;
          }
        }
        if (services.contains('usage')) {
          try {
            usage = await client.usage();
          } catch (_) {
            incomplete = true;
          }
        }
        final updated = BackendProfile(
          origin: current.origin,
          accountId: current.accountId,
          models: models,
          cloudWhois: current.cloudWhois && services.contains('whois'),
        );
        await updated._save(_prefs);
        return (
          profile: updated,
          email: user['email'] as String,
          deviceId: user['device_id'] as String,
          services: services,
          usage: usage,
          incomplete: incomplete,
        );
      });

  Future<String> tokenFor(String apiBaseUrl, String accountId) =>
      _serial(() async {
        final current = profile;
        if (current == null ||
            current.apiBaseUrl != apiBaseUrl ||
            current.accountId != accountId) {
          throw StateError('Sign in to the selected GSMLG Backend account.');
        }
        final client = _connect(current.origin);
        if (client.apiBaseUrl != apiBaseUrl) {
          throw StateError('GSMLG Backend URL mismatch.');
        }
        return client.accessToken(accountId: accountId);
      });

  Future<BackendProfile> setCloudWhois(bool enabled) => _serial(() async {
        final current = profile!;
        final updated = BackendProfile(
          origin: current.origin,
          accountId: current.accountId,
          models: current.models,
          cloudWhois: enabled,
        );
        await updated._save(_prefs);
        return updated;
      });

  /// Null keeps the existing direct TCP lookup. Only the toolbox uses this
  /// preference, never background agents or third-party integrations.
  Future<List<String>?> cloudLookup(String query) async {
    final selected = profile;
    if (selected == null || !selected.cloudWhois) return null;
    return _serial(() async {
      final current = profile;
      if (current == null ||
          current.accountId != selected.accountId ||
          current.origin != selected.origin ||
          !current.cloudWhois) {
        throw StateError('Cloud WHOIS settings changed.');
      }
      final client = _connect(current.origin);
      await client.accessToken(accountId: current.accountId);
      return client.whois(query);
    });
  }

  /// Keep device actions tied to the account and installation shown when the
  /// user opened settings, even across a confirmation dialog.
  Future<T> _forDevice<T>(
    BackendOverview overview,
    Future<T> Function(BackendClient) action,
  ) =>
      _serial(() async {
        final current = profile;
        if (current == null ||
            current.origin != overview.profile.origin ||
            current.accountId != overview.profile.accountId) {
          throw StateError('Account changed.');
        }
        final client = _connect(current.origin);
        await client.accessToken(accountId: current.accountId);
        final raw = await _vault.read(key: _key(current.origin));
        if (raw == null ||
            (jsonDecode(raw) as Map)['device_id'] != overview.deviceId) {
          throw StateError('Device changed.');
        }
        return action(client);
      });

  Future<List<Map<String, dynamic>>> devices(BackendOverview overview) =>
      _forDevice(overview, (client) => client.devices());

  Future<List<String>> dns(
          BackendOverview overview, String query, String type) =>
      _forDevice(overview, (client) => client.dns(query, type));

  Future<Map<String, dynamic>?> ipLocation(
          BackendOverview overview, String query) =>
      _forDevice(overview, (client) => client.ipLocation(query));

  Future<String> ocr(BackendOverview overview, List<int> bytes) =>
      _forDevice(overview, (client) => client.ocr(bytes));

  Future<void> revokeDevice(BackendOverview overview, String id) =>
      _forDevice(overview, (client) {
        if (id == overview.deviceId) {
          throw StateError('Use sign out on this device.');
        }
        return client.revokeDevice(id);
      });

  Future<void> logout() => _serial(() async {
        final current = profile;
        if (current == null) return;
        try {
          await _connect(current.origin).logout();
        } finally {
          close();
          await _vault.delete(key: _key(current.origin));
          await _prefs.remove(BackendProfile._key);
        }
      });

  void close() {
    _client?.close();
    _client = null;
  }
}

class RegistrationDisabled implements Exception {
  const RegistrationDisabled();
}
