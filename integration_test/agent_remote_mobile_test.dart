import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/agent_gateway_screen.dart';
import 'package:integration_test/integration_test.dart';

class _Vault extends Fake implements VaultRepository {
  final data = <String, String>{};
  @override
  Future<String?> read({required String key}) async => data[key];
  @override
  Future<void> write({required String key, required String value}) async {
    data[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    data.remove(key);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('mobile opens the remote reader without desktop host controls', (
    tester,
  ) async {
    final fixture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final token = 'device.${'a' * 43}';
    final state = {
      'subject': 'Simulator fixture',
      'cursor': 0,
      'agents': ['reader'],
      'sessions': ['session'],
      'workspaces': ['project'],
      'runs': [],
      'tasks': [],
      'requests': [],
      'schedules': [],
      'artifacts': [],
      'approvals': [],
      'events': [],
    };
    var authenticated = false;
    final sockets = <WebSocket>[];
    fixture.listen((r) async {
      if (r.headers.value('Authorization') != 'Bearer $token') {
        r.response.statusCode = 401;
        await r.response.close();
        return;
      }
      authenticated = true;
      if (WebSocketTransformer.isUpgradeRequest(r)) {
        final socket = await WebSocketTransformer.upgrade(r);
        sockets.add(socket);
        socket.add(jsonEncode({'type': 'update', 'state': state}));
        return;
      }
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(state));
      await r.response.close();
    });
    final client = RemoteGatewayClient(_Vault());
    try {
      await client.connect('http://127.0.0.1:${fixture.port}', token);
      await tester.pumpWidget(
        RepositoryProvider<RemoteGatewayClient>.value(
          value: client,
          child: MaterialApp(
            localizationsDelegates: AppLocale.localizationsDelegates,
            home: const AgentGatewayScreen(
              agentId: 'reader',
              sessionId: 'session',
            ),
          ),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (find.textContaining('Simulator fixture').evaluate().isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(authenticated, true);
      expect(find.textContaining('Simulator fixture'), findsOneWidget);
      expect(find.text('Host on this computer'), findsNothing);
      expect(find.text('Pair device'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    } finally {
      await client.close();
      for (final socket in sockets) {
        await socket.close();
      }
      await fixture.close(force: true);
    }
  }, skip: !Platform.isAndroid && !Platform.isIOS);
}
