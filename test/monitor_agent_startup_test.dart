import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:monitor_agent/src/agent.dart';
import 'package:monitor_agent/src/collectors/raw_collector.dart';
import 'package:monitor_agent/src/config.dart';
import 'package:monitor_models/monitor_models.dart';

class _Collector implements RawCollector {
  int samples = 0;

  @override
  Future<Map<String, dynamic>> collectRaw() async => {
    'timestamp_ms': ++samples * 1000,
    'architecture': 'fixture',
    'cores': <Map<String, dynamic>>[],
  };
}

class _SampleTimer implements Timer {
  _SampleTimer(this.callback);

  final void Function(Timer) callback;
  bool _active = true;
  int _tick = 0;

  void fire() {
    if (!_active) throw StateError('Sample timer has stopped');
    _tick++;
    callback(this);
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() => _active = false;
}

Future<MonitorMessage> _next(StreamIterator<dynamic> messages) async {
  expect(await messages.moveNext().timeout(const Duration(seconds: 5)), isTrue);
  return MonitorMessage.fromJson(
    jsonDecode(messages.current as String) as Map<String, dynamic>,
  );
}

void main() {
  test(
    'an early client receives a full baseline before incremental metrics',
    () async {
      final reservation = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = reservation.port;
      await reservation.close();
      final collector = _Collector();
      final agent = MonitorAgent(
        AgentConfig(
          bind: '127.0.0.1',
          port: port,
          interval: 3600,
          useTls: false,
          enableMdns: false,
        ),
        collector: collector,
      );
      late _SampleTimer sampleTimer;
      await runZoned(
        agent.start,
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, duration, callback) {
            if (duration == const Duration(hours: 1)) {
              return sampleTimer = _SampleTimer(callback);
            }
            return parent.createPeriodicTimer(zone, duration, callback);
          },
        ),
      );
      WebSocket? early;
      WebSocket? late;
      StreamIterator<dynamic>? earlyMessages;
      StreamIterator<dynamic>? lateMessages;
      var stopped = false;
      try {
        early = await WebSocket.connect('ws://127.0.0.1:$port');
        earlyMessages = StreamIterator(early);
        expect((await _next(earlyMessages)).type, MonitorMessageType.hostInfo);
        expect(collector.samples, 1); // Warm-up only.

        sampleTimer.fire();
        final baseline = await _next(earlyMessages);
        expect(baseline.type, MonitorMessageType.metrics);
        final snapshot = baseline.activitySnapshot;
        expect(snapshot.architecture, 'fixture');
        expect(snapshot.timestamp.millisecondsSinceEpoch, 2000);

        sampleTimer.fire();
        final delta = await _next(earlyMessages);
        expect(delta.type, MonitorMessageType.metricsDelta);
        final projected = snapshot.applyDelta(delta.payload);
        expect(projected.timestamp.millisecondsSinceEpoch, 3000);
        expect(projected.architecture, 'fixture');

        // A later connection continues to receive the existing complete history.
        late = await WebSocket.connect('ws://127.0.0.1:$port');
        lateMessages = StreamIterator(late);
        expect((await _next(lateMessages)).type, MonitorMessageType.hostInfo);
        final history = await _next(lateMessages);
        expect(history.type, MonitorMessageType.history);
        expect(history.historySnapshots, hasLength(2));
        expect(history.historySnapshots.last.toJson(), projected.toJson());
        expect(collector.samples, 3);

        // Both clients are still connected when the server shuts down.
        final ends = Future.wait([
          earlyMessages.moveNext(),
          lateMessages.moveNext(),
        ]);
        await agent.stop().timeout(const Duration(seconds: 5));
        stopped = true;
        expect(await ends.timeout(const Duration(seconds: 5)), [false, false]);
      } finally {
        await early?.close();
        await late?.close();
        await earlyMessages?.cancel();
        await lateMessages?.cancel();
        if (!stopped) await agent.stop();
      }
      expect(sampleTimer.isActive, isFalse);
    },
  );
}
