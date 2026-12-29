// Explicitly launched by tools/backend_android/run.py on a disposable device.
// Keep this out of automatic *_test.dart discovery. Installing the test APK
// over a regular installation can remove user data before main() runs.
import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:auth_bloc/auth_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg_backend/gsmlg_backend.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android GSMLG Backend live acceptance', (_) async {
    if (!Platform.isAndroid) fail('An Android target is required.');
    const port = int.fromEnvironment('GSMLG_FIXTURE_PORT');
    const nonce = String.fromEnvironment('GSMLG_FIXTURE_NONCE');
    final config = await receiveConfig(port, nonce);
    await runAcceptance(config);
  }, timeout: const Timeout(Duration(minutes: 5)));
}

// Only the short-lived rendezvous parameters are compiled into the test APK.
// Never surface a server response, password, or session token in test output.
Future<Map<String, dynamic>> receiveConfig(int port, String nonce) async {
  if (port <= 0 || nonce.isEmpty) {
    fail('Run through tools/backend_android/run.py.');
  }
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    port,
    timeout: const Duration(seconds: 10),
  );
  try {
    socket.writeln(nonce);
    await socket.flush();
    final input = await utf8.decoder
        .bind(socket)
        .join()
        .timeout(const Duration(seconds: 10));
    return jsonDecode(input) as Map<String, dynamic>;
  } catch (_) {
    fail('Could not receive the Android acceptance configuration.');
  } finally {
    socket.destroy();
  }
}

class _Vault extends Fake implements VaultRepository {
  String? session;

  @override
  Future<String?> read({required String key}) async => session;

  @override
  Future<void> write({required String key, required String value}) async {
    session = value;
  }

  @override
  Future<void> delete({required String key}) async {
    session = null;
  }
}

Future<void> runAcceptance(Map<String, dynamic> config) async {
  SharedPreferences.setMockInitialValues({});
  final vault = _Vault();
  final session = BackendSession(await SharedPreferences.getInstance(), vault);
  final remote = RemoteLlmRepository(
    vault: vault,
    backendToken: session.tokenFor,
  );
  var phase = 'login';
  try {
    await session.authenticate(
      url: config['origin'] as String,
      email: config['email'] as String,
      password: config['password'] as String,
      deviceName: 'Android acceptance',
      register: false,
    );

    phase = 'refresh and discovery';
    // Make the SDK refresh early, without a fifteen-minute sleep.
    final prior = jsonDecode(vault.session!) as Map<String, dynamic>;
    vault.session = jsonEncode({...prior, 'expires_at': 0});
    final overview = (await session.refresh())!;
    final rotated = jsonDecode(vault.session!) as Map<String, dynamic>;
    expect(rotated['access_token'] != prior['access_token'], isTrue);
    expect(rotated['refresh_token'] != prior['refresh_token'], isTrue);
    expect(overview.incomplete, isFalse);
    expect(overview.deviceId == prior['device_id'], isTrue);
    final devices = await session.devices(overview);
    expect(devices.any((item) => item['id'] == overview.deviceId), isTrue);
    final model = config['model'] as String;
    expect(overview.profile.models.contains(model), isTrue);

    phase = 'WHOIS opt-in';
    expect(await session.cloudLookup('example.org') == null, isTrue);
    if (config['whois'] == true) {
      expect(overview.services.contains('whois'), isTrue);
      await session.setCloudWhois(true);
      final results = await session.cloudLookup('example.org');
      expect(results?.any((record) => record.trim().isNotEmpty), isTrue);
      await session.setCloudWhois(false);
    }

    phase = 'streaming Chat Completions';
    final selected = ModelConfig.gsmlgBackend(
      apiBaseUrl: overview.profile.apiBaseUrl,
      accountId: overview.profile.accountId,
      model: model,
    ).copyWith(maxTokens: 128, remoteStreamingEnabled: true);
    // Drain the whole stream. The managed transport requires [DONE] and
    // forwards stream_options.include_usage to the upstream.
    var receivedText = false;
    await remote
        .generateResponse([
          UserMessage(
            id: 'android-acceptance',
            content: 'Reply with the single word OK.',
            conversationId: 'android-acceptance',
            timestamp: DateTime.now(),
          ),
        ], selected)
        .forEach((chunk) {
          if (chunk is ChatTextChunk && chunk.text.trim().isNotEmpty) {
            receivedText = true;
          }
        })
        .timeout(
          const Duration(seconds: 120),
          onTimeout: () async {
            await remote.stopGeneration();
            throw StateError('Chat timed out.');
          },
        );
    expect(receivedText, isTrue);

    phase = 'usage counters';
    final before = overview.usage!;
    var counted = false;
    for (final seconds in [0, 1, 2, 4, 8]) {
      await Future<void>.delayed(Duration(seconds: seconds));
      final usage = (await session.refresh())?.usage;
      if (usage != null &&
          (usage['total_requests'] as int) >
              (before['total_requests'] as int) &&
          (usage['total_tokens'] as int) > (before['total_tokens'] as int)) {
        counted = true;
        break;
      }
    }
    expect(counted, isTrue);

    phase = 'logout and server revocation';
    String? old = vault.session;
    await session.logout();
    expect(vault.session == null && session.profile == null, isTrue);
    expect(await remote.isReady(selected), isFalse);
    final revoked = BackendClient(
      serviceUrl: overview.profile.origin,
      readSession: () async => old,
      writeSession: (next) async => old = next,
    );
    try {
      // A GET retries a 401 through refresh. Both credentials must be dead.
      try {
        await revoked.me();
        fail('A signed-out device was accepted.');
      } on BackendException catch (error) {
        expect(error.statusCode, 401);
        expect(old == null, isTrue);
      }
    } finally {
      revoked.close();
    }
  } catch (error) {
    final status = error is BackendException
        ? ' (HTTP ${error.statusCode})'
        : '';
    fail('GSMLG Backend acceptance failed during $phase$status.');
  } finally {
    await remote.dispose();
    if (session.profile != null) await session.logout();
    session.close();
  }
}
