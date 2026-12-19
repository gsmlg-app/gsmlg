import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:monitor_bloc/monitor_bloc.dart';

class _LoopbackRepository extends MonitorRepository {
  @override
  Stream<MonitorConnectionEvent> connect(
    String hostId,
    String ip,
    int port, {
    bool useTls = true,
    String? pinnedFingerprint,
  }) => super.connect(hostId, ip, port, useTls: false);
}

void main() {
  for (final all in [false, true]) {
    test('disconnect does not wait for the next sample, all=$all', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      WebSocket? peer;
      final serving = server.listen((request) async {
        peer = await WebSocketTransformer.upgrade(request);
        peer!.listen((_) {});
      });
      final bloc = MonitorBloc(
        repository: _LoopbackRepository(),
        trustStore: InMemoryTrustStore(),
      );
      final id = '127.0.0.1:${server.port}';
      Future<MonitorState> waitFor(ConnectionStatus status) => bloc.stream
          .firstWhere(
            (s) => s is MonitorLoaded && s.hosts[id]?.status == status,
          )
          .timeout(const Duration(seconds: 3));
      try {
        bloc.add(MonitorAddManualHost(ip: '127.0.0.1', port: server.port));
        await waitFor(ConnectionStatus.connected);
        final disconnected = waitFor(ConnectionStatus.disconnected);
        bloc.add(
          all
              ? const MonitorDisconnectAllHosts()
              : MonitorDisconnectHost(hostId: id),
        );
        await disconnected;
      } finally {
        await peer?.close();
        await bloc.close();
        await server.close(force: true);
        await serving.cancel();
      }
    });
  }

  test('a new outage gets its full retry budget after a long session', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    final secondConnection = Completer<void>();
    final serving = server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((_) {});
    });
    var now = DateTime.utc(2026);
    final repository = MonitorRepository.withClock(() => now);
    final events = <ConnectionStatus>[];
    final firstConnection = Completer<void>();
    final subscription = repository
        .connect('host', '127.0.0.1', server.port, useTls: false)
        .listen((event) {
          if (event is MonitorConnectionStatusChanged) {
            events.add(event.status);
            if (event.status == ConnectionStatus.connected) {
              if (!firstConnection.isCompleted) {
                firstConnection.complete();
              } else if (!secondConnection.isCompleted) {
                secondConnection.complete();
              }
            }
          }
        });
    try {
      await firstConnection.future.timeout(const Duration(seconds: 5));
      // No real clock delay. The first connection has been healthy for an hour.
      now = now.add(const Duration(hours: 1));
      await sockets.first.close();
      await secondConnection.future.timeout(const Duration(seconds: 5));
      expect(events, [
        ConnectionStatus.connecting,
        ConnectionStatus.connected,
        ConnectionStatus.disconnected,
        ConnectionStatus.connecting,
        ConnectionStatus.connected,
      ]);
      expect(sockets, hasLength(2));
    } finally {
      // Unblock the websocket stream before cancelling its async generator.
      final cancelled = subscription.cancel();
      await repository.disconnectAll();
      await cancelled;
      for (final socket in sockets) {
        await socket.close();
      }
      await server.close(force: true);
      await serving.cancel();
    }
  });

  test('failed connection attempts still exhaust the outage budget', () async {
    final reservation = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final port = reservation.port;
    await reservation.close();
    var now = DateTime.utc(2026);
    final repository = MonitorRepository.withClock(() => now);
    final timeout = Completer<void>();
    var attempts = 0;
    final subscription = repository
        .connect('absent', '127.0.0.1', port, useTls: false)
        .listen((event) {
          if (event is! MonitorConnectionStatusChanged) return;
          if (event.status == ConnectionStatus.connecting) {
            attempts++;
            now = now.add(const Duration(minutes: 6));
          }
          if (event.error == 'Reconnection timeout') timeout.complete();
        });
    try {
      await timeout.future.timeout(const Duration(seconds: 5));
      expect(attempts, 1);
    } finally {
      await subscription.cancel();
      await repository.disconnectAll();
    }
  });
}
