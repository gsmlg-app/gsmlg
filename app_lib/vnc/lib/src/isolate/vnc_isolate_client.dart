import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../models/vnc_exceptions.dart';
import '../models/vnc_models.dart';
import '../protocol/apple_rfb.dart';
import '../protocol/byte_reader.dart';
import '../protocol/framebuffer.dart';
import '../protocol/rfb_handshake.dart';
import '../protocol/rfb_session.dart';
import '../transport/apple_record_transport.dart';
import '../transport/vnc_transport.dart';
import 'vnc_frame_scheduler.dart';

/// Events emitted by a [VncSessionClient] during a VNC session lifecycle.
@immutable
sealed class VncClientEvent {
  const VncClientEvent();
}

final class VncConnectingEvent extends VncClientEvent {
  const VncConnectingEvent();
}

final class VncAuthRequiredEvent extends VncClientEvent {
  const VncAuthRequiredEvent({
    required this.securityType,
    required this.requiresUsername,
  });

  final int securityType;
  final bool requiresUsername;
}

final class VncConnectedEvent extends VncClientEvent {
  const VncConnectedEvent(
    this.desktopInfo, {
    this.sessionGeneration = 0,
    this.surfaceEpoch = 1,
  });

  final VncDesktopInfo desktopInfo;
  final int sessionGeneration;
  final int surfaceEpoch;
}

final class VncFrameEvent extends VncClientEvent {
  const VncFrameEvent(this.frame);

  final VncFrameData frame;
}

final class VncResizedEvent extends VncClientEvent {
  const VncResizedEvent({
    required this.width,
    required this.height,
    this.screens = const [],
    bool? hasScreens,
    this.hasCurrentDisplayId = false,
    this.currentDisplayId,
    this.sessionGeneration = 0,
    this.surfaceEpoch = 0,
  }) : _hasScreens = hasScreens;

  final int width;
  final int height;
  final List<VncScreenInfo> screens;
  final bool? _hasScreens;
  final bool hasCurrentDisplayId;
  final int? currentDisplayId;
  final int sessionGeneration;
  final int surfaceEpoch;

  /// Whether this resize event carries an authoritative screen list (e.g.
  /// `ExtendedDesktopSize` or `AppleDisplayLayout`), as opposed to a bare
  /// `DesktopSize` resize that must preserve any previously known screens.
  bool get hasScreens => _hasScreens ?? screens.isNotEmpty;
}

final class VncDiagnosticEvent extends VncClientEvent {
  const VncDiagnosticEvent(this.message);

  final String message;
}

final class VncMetricsEvent extends VncClientEvent {
  const VncMetricsEvent(this.metrics);

  final VncWorkerMetrics metrics;
}

final class VncCursorEvent extends VncClientEvent {
  const VncCursorEvent(this.cursor);

  final VncCursorData cursor;
}

final class VncClipboardEvent extends VncClientEvent {
  const VncClipboardEvent(this.text);

  final String text;
}

final class VncClipboardSendResultEvent extends VncClientEvent {
  const VncClipboardSendResultEvent({required this.accepted});

  final bool accepted;
}

final class VncDisconnectedEvent extends VncClientEvent {
  const VncDisconnectedEvent({this.reason});

  final String? reason;
}

final class VncErrorEvent extends VncClientEvent {
  const VncErrorEvent(this.error);

  final VncException error;
}

/// Client interface for controlling an active RFB/VNC session.
abstract interface class VncSessionClient {
  Stream<VncClientEvent> get events;

  Future<void> connect(VncConnectionConfig config);

  void submitCredentials(VncCredentials credentials);

  void cancelCredentials();

  void sendPointerEvent(int x, int y, int buttonMask);

  void sendScrollEvent({
    required int x,
    required int y,
    required double deltaX,
    required double deltaY,
    bool isContinuous = true,
    int scrollPhase = AppleRfbScrollPhase.none,
    int baseButtons = 0,
  });

  void sendKeyEvent(int keysym, {required bool down});

  void sendClipboardText(String text);

  void setViewOnly(bool viewOnly);

  void setActiveRegion(VncScreenInfo? region);

  void selectDisplay(int? displayId);

  void requestFullRefresh();

  /// Updates the primary frame consumer's attachment and visibility state.
  ///
  /// Only an active primary consumer receives worker-to-UI RGBA snapshots.
  void setFrameConsumer({
    required int? consumerId,
    required bool active,
    bool requestInitialFrame = false,
  });

  /// Acknowledges completion (accepted, discarded, or failed) of the frame
  /// identified by [token], releasing the worker's single in-flight slot when
  /// [token] matches the current outstanding token.
  void acknowledgeFrame(VncFrameToken token);

  Future<void> disconnect();
}

/// Runs VNC transport (direct TCP or `app_ssh` tunnel), RFB handshake, and the
/// post-handshake [RfbSession] message loop in a dedicated background
/// [Isolate], transferring consumer-paced RGBA frames via
/// [TransferableTypedData].
class VncIsolateClient implements VncSessionClient {
  VncIsolateClient({
    Duration? minFrameInterval,
    this.sessionGeneration = 1,
    this.verifySshHostKey,
    Duration metricsInterval = const Duration(seconds: 1),
  }) : _minFrameInterval = minFrameInterval,
       _metricsInterval = metricsInterval;

  /// Explicit override for the minimum interval between snapshots.
  ///
  /// When `null`, uses `config.targetFrameRate.frameInterval` (default 60 FPS /
  /// 16,667 μs). When [Duration.zero], disables pacing timers while remaining
  /// strictly gated by consumer acknowledgement credit.
  final Duration? _minFrameInterval;

  /// Monotonic session generation stamped onto frames and resize events to
  /// isolate reconnects from stale ACKs.
  final int sessionGeneration;

  /// Verifies the SSH fingerprint on the caller's isolate before authenticating.
  final VncSshHostKeyVerifier? verifySshHostKey;

  final Duration _metricsInterval;
  final StreamController<VncClientEvent> _eventsController =
      StreamController<VncClientEvent>.broadcast();

  Isolate? _isolate;
  ReceivePort? _receivePort;
  ReceivePort? _exitPort;
  ReceivePort? _errorPort;
  SendPort? _workerCommandPort;
  Completer<void>? _exitCompleter;
  Completer<void>? _readyCompleter;

  bool _hasPendingConsumer = false;
  int? _pendingConsumerId;
  bool _pendingConsumerActive = false;
  bool _pendingConsumerRequestInitial = false;

  bool _connectStarted = false;
  bool _terminalEventEmitted = false;
  Future<void>? _disconnectFuture;

  @override
  Stream<VncClientEvent> get events => _eventsController.stream;

  @override
  Future<void> connect(VncConnectionConfig config) async {
    if (_disconnectFuture != null) {
      throw StateError('VncIsolateClient has been disconnected');
    }
    if (_connectStarted) {
      throw StateError('VncIsolateClient is already connected or connecting');
    }
    _connectStarted = true;
    _emit(const VncConnectingEvent());
    if (config.sshTunnel != null && verifySshHostKey == null) {
      _terminalEventEmitted = true;
      _emit(
        const VncErrorEvent(
          VncSshTunnelException('SSH tunnel requires host key verification'),
        ),
      );
      return;
    }

    final receivePort = ReceivePort();
    final exitPort = ReceivePort();
    final errorPort = ReceivePort();
    final exitCompleter = Completer<void>();
    final readyCompleter = Completer<void>();

    _receivePort = receivePort;
    _exitPort = exitPort;
    _errorPort = errorPort;
    _exitCompleter = exitCompleter;
    _readyCompleter = readyCompleter;

    receivePort.listen(_handleWorkerMessage);
    exitPort.listen((_) {
      if (!exitCompleter.isCompleted) {
        exitCompleter.complete();
      }
      if (!readyCompleter.isCompleted) {
        readyCompleter.complete();
      }
      exitPort.close();
      errorPort.close();
      // Defer closing receivePort by one event-loop turn so any final message
      // (such as `error` or `disconnected`) sent just before isolate exit is
      // processed before the port closes.
      Timer.run(() {
        receivePort.close();
        if (!_terminalEventEmitted && _disconnectFuture == null) {
          _terminalEventEmitted = true;
          _emit(const VncDisconnectedEvent());
        }
      });
    });
    errorPort.listen((Object? rawError) {
      final String message;
      if (rawError is List && rawError.isNotEmpty) {
        message = rawError.first.toString();
      } else {
        message = rawError?.toString() ?? 'Unknown VNC isolate error';
      }
      if (!_terminalEventEmitted && _disconnectFuture == null) {
        _terminalEventEmitted = true;
        _emit(VncErrorEvent(VncConnectionException(message)));
      }
      if (!readyCompleter.isCompleted) {
        readyCompleter.complete();
      }
    });

    final effectiveIntervalUs =
        (_minFrameInterval ?? config.targetFrameRate.frameInterval)
            .inMicroseconds
            .clamp(0, 10 * Duration.microsecondsPerSecond);
    final metricsIntervalUs = _metricsInterval.inMicroseconds.clamp(
      0,
      60 * Duration.microsecondsPerSecond,
    );

    final startMessage = _encodeStartMessage(
      replyPort: receivePort.sendPort,
      config: config,
      minFrameIntervalUs: effectiveIntervalUs,
      sessionGeneration: sessionGeneration,
      metricsIntervalUs: metricsIntervalUs,
    );

    try {
      final isolate = await Isolate.spawn<Map<String, Object?>>(
        _vncWorkerEntryPoint,
        startMessage,
        onExit: exitPort.sendPort,
        onError: errorPort.sendPort,
        debugName: 'vnc_session_worker',
      );

      // If disconnect() was called while Isolate.spawn was awaiting, kill the
      // newly spawned isolate directly without storing it.
      if (_disconnectFuture != null) {
        isolate.kill(priority: Isolate.immediate);
        if (!exitCompleter.isCompleted) {
          exitCompleter.complete();
        }
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete();
        }
        return;
      }

      _isolate = isolate;
      await readyCompleter.future;
    } catch (e) {
      receivePort.close();
      exitPort.close();
      errorPort.close();
      if (!exitCompleter.isCompleted) {
        exitCompleter.complete();
      }
      if (!readyCompleter.isCompleted) {
        readyCompleter.complete();
      }
      if (!_terminalEventEmitted && _disconnectFuture == null) {
        _terminalEventEmitted = true;
        _emit(
          VncErrorEvent(
            VncConnectionException('Failed to start VNC worker isolate', e),
          ),
        );
      }
    }
  }

  void _handleWorkerMessage(Object? message) {
    if (message is! Map<Object?, Object?>) {
      return;
    }
    final type = message['type'] as String?;
    final disconnecting = _disconnectFuture != null;

    if (type == 'ready') {
      final port = message['commandPort'];
      final ready = _readyCompleter;
      if (ready != null && !ready.isCompleted) {
        ready.complete();
      }
      if (disconnecting) {
        if (port is SendPort) {
          port.send(const <String, Object?>{'type': 'disconnect'});
        }
        return;
      }
      if (port is SendPort) {
        _workerCommandPort = port;
        if (_hasPendingConsumer) {
          _hasPendingConsumer = false;
          port.send(<String, Object?>{
            'type': 'setFrameConsumer',
            'consumerId': _pendingConsumerId,
            'active': _pendingConsumerActive,
            'requestInitialFrame': _pendingConsumerRequestInitial,
          });
        }
      }
      return;
    }

    if (type == 'disconnected') {
      if (!_terminalEventEmitted) {
        _terminalEventEmitted = true;
        _emit(VncDisconnectedEvent(reason: message['reason'] as String?));
      }
      return;
    }

    // Ignore any late session/frame/error events once disconnect() has started.
    if (disconnecting) {
      return;
    }

    switch (type) {
      case 'verifySshHostKey':
        unawaited(
          _handleSshHostKey(
            message['keyType'] as String,
            message['fingerprint'] as Uint8List,
          ),
        );
      case 'authRequired':
        _emit(
          VncAuthRequiredEvent(
            securityType: message['securityType'] as int,
            requiresUsername: message['requiresUsername'] as bool,
          ),
        );
      case 'connected':
        _emit(
          VncConnectedEvent(
            VncDesktopInfo(
              name: message['name'] as String,
              width: message['width'] as int,
              height: message['height'] as int,
              protocolVersion: message['protocolVersion'] as String,
              securityType: message['securityType'] as int,
              isApple889: message['isApple889'] as bool? ?? false,
            ),
            sessionGeneration:
                message['sessionGeneration'] as int? ?? sessionGeneration,
            surfaceEpoch: message['surfaceEpoch'] as int? ?? 1,
          ),
        );
      case 'frame':
        final transferable = message['pixels'] as TransferableTypedData;
        final rgbaPixels = transferable.materialize().asUint8List();
        _emit(
          VncFrameEvent(
            VncFrameData(
              frameId: message['frameId'] as int,
              width: message['width'] as int,
              height: message['height'] as int,
              rgbaPixels: rgbaPixels,
              sessionGeneration:
                  message['sessionGeneration'] as int? ?? sessionGeneration,
              surfaceEpoch: message['surfaceEpoch'] as int? ?? 0,
              consumerId: message['consumerId'] as int? ?? 0,
              committedVersion: message['committedVersion'] as int? ?? 0,
            ),
          ),
        );
      case 'resized':
        final rawScreens = message['screens'] as List<Object?>?;
        final screens = rawScreens == null
            ? const <VncScreenInfo>[]
            : List<VncScreenInfo>.unmodifiable([
                for (final item in rawScreens)
                  if (item is Map<Object?, Object?>)
                    VncScreenInfo(
                      id: item['id'] as int,
                      x: item['x'] as int,
                      y: item['y'] as int,
                      width: item['width'] as int,
                      height: item['height'] as int,
                      flags: item['flags'] as int? ?? 0,
                    ),
              ]);
        _emit(
          VncResizedEvent(
            width: message['width'] as int,
            height: message['height'] as int,
            screens: screens,
            hasScreens: message['hasScreens'] as bool? ?? screens.isNotEmpty,
            hasCurrentDisplayId:
                message['hasCurrentDisplayId'] as bool? ?? false,
            currentDisplayId: message['currentDisplayId'] as int?,
            sessionGeneration:
                message['sessionGeneration'] as int? ?? sessionGeneration,
            surfaceEpoch: message['surfaceEpoch'] as int? ?? 0,
          ),
        );
      case 'diagnostic':
        final text = message['message'] as String?;
        if (text != null && text.isNotEmpty) {
          _emit(VncDiagnosticEvent(text));
        }
      case 'metrics':
        _emit(VncMetricsEvent(_deserializeWorkerMetrics(message)));
      case 'cursor':
        final transferable = message['pixels'] as TransferableTypedData;
        final rgbaPixels = transferable.materialize().asUint8List();
        _emit(
          VncCursorEvent(
            VncCursorData(
              width: message['width'] as int,
              height: message['height'] as int,
              hotspotX: message['hotspotX'] as int,
              hotspotY: message['hotspotY'] as int,
              rgbaPixels: rgbaPixels,
            ),
          ),
        );
      case 'clipboard':
        _emit(VncClipboardEvent(message['text'] as String));
      case 'clipboardSendResult':
        _emit(
          VncClipboardSendResultEvent(accepted: message['accepted'] as bool),
        );
      case 'error':
        if (!_terminalEventEmitted) {
          _terminalEventEmitted = true;
          _emit(VncErrorEvent(_deserializeVncException(message)));
        }
    }
  }

  Future<void> _handleSshHostKey(String type, Uint8List fingerprint) async {
    var trusted = false;
    String? failure;
    try {
      trusted = await verifySshHostKey?.call(type, fingerprint) ?? false;
    } catch (error) {
      failure = error.toString();
    }
    _workerCommandPort?.send(<String, Object?>{
      'type': 'sshHostKeyDecision',
      'trusted': trusted,
      'failure': failure,
    });
  }

  void _emit(VncClientEvent event) {
    if (!_eventsController.isClosed) {
      _eventsController.add(event);
    }
  }

  @override
  void submitCredentials(VncCredentials credentials) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'credentials',
      'username': credentials.username,
      'password': credentials.password,
    });
  }

  @override
  void cancelCredentials() {
    _workerCommandPort?.send(const <String, Object?>{
      'type': 'cancelCredentials',
    });
  }

  @override
  void sendPointerEvent(int x, int y, int buttonMask) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'pointer',
      'x': x,
      'y': y,
      'buttonMask': buttonMask,
    });
  }

  @override
  void sendScrollEvent({
    required int x,
    required int y,
    required double deltaX,
    required double deltaY,
    bool isContinuous = true,
    int scrollPhase = AppleRfbScrollPhase.none,
    int baseButtons = 0,
  }) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'scroll',
      'x': x,
      'y': y,
      'deltaX': deltaX,
      'deltaY': deltaY,
      'isContinuous': isContinuous,
      'scrollPhase': scrollPhase,
      'baseButtons': baseButtons,
    });
  }

  @override
  void sendKeyEvent(int keysym, {required bool down}) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'key',
      'keysym': keysym,
      'down': down,
    });
  }

  @override
  void sendClipboardText(String text) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'clipboard',
      'text': text,
    });
  }

  @override
  void setViewOnly(bool viewOnly) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'setViewOnly',
      'viewOnly': viewOnly,
    });
  }

  @override
  void setActiveRegion(VncScreenInfo? region) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'setActiveRegion',
      'region': region == null
          ? null
          : <String, int>{
              'id': region.id,
              'x': region.x,
              'y': region.y,
              'width': region.width,
              'height': region.height,
              'flags': region.flags,
            },
    });
  }

  @override
  void selectDisplay(int? displayId) {
    _workerCommandPort?.send(<String, Object?>{
      'type': 'selectDisplay',
      'displayId': displayId,
    });
  }

  @override
  void requestFullRefresh() {
    _workerCommandPort?.send(const <String, Object?>{'type': 'refresh'});
  }

  @override
  void setFrameConsumer({
    required int? consumerId,
    required bool active,
    bool requestInitialFrame = false,
  }) {
    if (_disconnectFuture != null) {
      return;
    }
    final port = _workerCommandPort;
    if (port == null) {
      _hasPendingConsumer = true;
      _pendingConsumerId = consumerId;
      _pendingConsumerActive = active;
      _pendingConsumerRequestInitial = requestInitialFrame;
      return;
    }
    port.send(<String, Object?>{
      'type': 'setFrameConsumer',
      'consumerId': consumerId,
      'active': active,
      'requestInitialFrame': requestInitialFrame,
    });
  }

  @override
  void acknowledgeFrame(VncFrameToken token) {
    if (_disconnectFuture != null ||
        token.sessionGeneration != sessionGeneration) {
      return;
    }
    _workerCommandPort?.send(<String, Object?>{
      'type': 'ackFrame',
      'sessionGeneration': token.sessionGeneration,
      'surfaceEpoch': token.surfaceEpoch,
      'frameId': token.frameId,
      'consumerId': token.consumerId,
    });
  }

  @override
  Future<void> disconnect() => _disconnectFuture ??= _disconnectInternal();

  Future<void> _disconnectInternal() async {
    try {
      _workerCommandPort?.send(const <String, Object?>{'type': 'disconnect'});
      _workerCommandPort = null;

      final exitCompleter = _exitCompleter;
      final isolate = _isolate;
      if (exitCompleter != null && !exitCompleter.isCompleted) {
        try {
          await exitCompleter.future.timeout(const Duration(seconds: 1));
        } on TimeoutException {
          isolate?.kill(priority: Isolate.immediate);
        }
      }
    } finally {
      _receivePort?.close();
      _exitPort?.close();
      _errorPort?.close();
      _receivePort = null;
      _exitPort = null;
      _errorPort = null;
      _isolate = null;

      if (_connectStarted && !_terminalEventEmitted) {
        _terminalEventEmitted = true;
        _emit(const VncDisconnectedEvent());
      }
      if (!_eventsController.isClosed) {
        await _eventsController.close();
      }
    }
  }
}

Map<String, Object?> _encodeStartMessage({
  required SendPort replyPort,
  required VncConnectionConfig config,
  required int minFrameIntervalUs,
  required int sessionGeneration,
  required int metricsIntervalUs,
}) {
  final ssh = config.sshTunnel;
  return <String, Object?>{
    'replyPort': replyPort,
    'host': config.host,
    'port': config.port,
    'authPreference': config.authPreference.code,
    'username': config.credentials.username,
    'password': config.credentials.password,
    'viewOnly': config.viewOnly,
    'sharedDesktop': config.sharedDesktop,
    'connectTimeoutMs': config.connectTimeout.inMilliseconds,
    'enableAppleExtensions': config.enableAppleExtensions,
    'targetFrameRateFps': config.targetFrameRate.fps,
    'minFrameIntervalUs': minFrameIntervalUs,
    'sessionGeneration': sessionGeneration,
    'metricsIntervalUs': metricsIntervalUs,
    if (ssh != null)
      'sshTunnel': <String, Object?>{
        'host': ssh.host,
        'port': ssh.port,
        'username': ssh.username,
        'password': ssh.password,
        'privateKeyPem': ssh.privateKeyPem,
        'privateKeyPassphrase': ssh.privateKeyPassphrase,
      },
  };
}

VncConnectionConfig _decodeConfig(Map<String, Object?> message) {
  final sshMap = message['sshTunnel'] as Map<Object?, Object?>?;
  final sshTunnel = sshMap == null
      ? null
      : VncSshTunnelConfig(
          host: sshMap['host'] as String,
          port: sshMap['port'] as int,
          username: sshMap['username'] as String,
          password: sshMap['password'] as String?,
          privateKeyPem: sshMap['privateKeyPem'] as String?,
          privateKeyPassphrase: sshMap['privateKeyPassphrase'] as String?,
        );
  return VncConnectionConfig(
    host: message['host'] as String,
    port: message['port'] as int,
    authPreference: VncAuthPreference.fromCode(
      message['authPreference'] as int,
    ),
    credentials: VncCredentials(
      username: message['username'] as String?,
      password: message['password'] as String?,
    ),
    sshTunnel: sshTunnel,
    viewOnly: message['viewOnly'] as bool,
    sharedDesktop: message['sharedDesktop'] as bool,
    connectTimeout: Duration(milliseconds: message['connectTimeoutMs'] as int),
    enableAppleExtensions: message['enableAppleExtensions'] as bool? ?? true,
    targetFrameRate: VncFrameRateTarget.fromFps(
      message['targetFrameRateFps'] as int? ?? 60,
    ),
  );
}

Map<String, Object?> _serializeVncException(Object error) {
  if (error is VncException) {
    return switch (error) {
      VncConnectionException(:final message, :final cause) => <String, Object?>{
        'type': 'error',
        'kind': 'connection',
        'message': message,
        'cause': cause?.toString(),
      },
      VncSshTunnelException(:final message, :final cause) => <String, Object?>{
        'type': 'error',
        'kind': 'sshTunnel',
        'message': message,
        'cause': cause?.toString(),
      },
      VncAuthenticationException(:final message, :final cause) =>
        <String, Object?>{
          'type': 'error',
          'kind': 'authentication',
          'message': message,
          'cause': cause?.toString(),
        },
      VncUnsupportedSecurityTypeException(
        :final message,
        :final offeredTypes,
      ) =>
        <String, Object?>{
          'type': 'error',
          'kind': 'unsupportedSecurityType',
          'message': message,
          'offeredTypes': List<int>.from(offeredTypes),
        },
      VncProtocolException(:final message, :final cause) => <String, Object?>{
        'type': 'error',
        'kind': 'protocol',
        'message': message,
        'cause': cause?.toString(),
      },
    };
  }
  return <String, Object?>{
    'type': 'error',
    'kind': 'connection',
    'message': error.toString(),
    'cause': null,
  };
}

VncException _deserializeVncException(Map<Object?, Object?> message) {
  final kind = message['kind'] as String? ?? 'connection';
  final text = message['message'] as String? ?? 'Unknown VNC error';
  final cause = message['cause'] as String?;
  return switch (kind) {
    'connection' => VncConnectionException(text, cause),
    'sshTunnel' => VncSshTunnelException(text, cause),
    'authentication' => VncAuthenticationException(text, cause),
    'unsupportedSecurityType' => VncUnsupportedSecurityTypeException(
      (message['offeredTypes'] as List<Object?>? ?? const <Object?>[])
          .cast<int>()
          .toList(growable: false),
      message: text,
    ),
    'protocol' => VncProtocolException(text, cause),
    _ => VncConnectionException(text, cause),
  };
}

VncWorkerMetrics _deserializeWorkerMetrics(Map<Object?, Object?> message) {
  final rawEnc = message['encodingRectCounts'] as Map<Object?, Object?>?;
  final encCounts = <int, int>{};
  if (rawEnc != null) {
    for (final entry in rawEnc.entries) {
      if (entry.key is int && entry.value is int) {
        encCounts[entry.key! as int] = entry.value! as int;
      }
    }
  }
  return VncWorkerMetrics(
    windowDurationUs: message['windowDurationUs'] as int? ?? 0,
    protocolVersion: message['protocolVersion'] as String? ?? '',
    isApple889: message['isApple889'] as bool? ?? false,
    viaSshTunnel: message['viaSshTunnel'] as bool? ?? false,
    framebufferWidth: message['framebufferWidth'] as int? ?? 0,
    framebufferHeight: message['framebufferHeight'] as int? ?? 0,
    targetFrameIntervalUs: message['targetFrameIntervalUs'] as int? ?? 0,
    transportBytesReceived: message['transportBytesReceived'] as int? ?? 0,
    protocolPayloadBytes: message['protocolPayloadBytes'] as int? ?? 0,
    decryptDurationUs: message['decryptDurationUs'] as int? ?? 0,
    updateMessages: message['updateMessages'] as int? ?? 0,
    rectanglesDecoded: message['rectanglesDecoded'] as int? ?? 0,
    pixelsProcessed: message['pixelsProcessed'] as int? ?? 0,
    encodingRectCounts: Map<int, int>.unmodifiable(encCounts),
    zrleCompressedBytes: message['zrleCompressedBytes'] as int? ?? 0,
    zrleInflatedBytes: message['zrleInflatedBytes'] as int? ?? 0,
    zrleInflateDurationUs: message['zrleInflateDurationUs'] as int? ?? 0,
    pixelCompositeDurationUs: message['pixelCompositeDurationUs'] as int? ?? 0,
    committedVersions: message['committedVersions'] as int? ?? 0,
    snapshotsPublished: message['snapshotsPublished'] as int? ?? 0,
    coalescedDemands: message['coalescedDemands'] as int? ?? 0,
    ttdConstructP50Us: message['ttdConstructP50Us'] as int? ?? 0,
    ttdConstructP95Us: message['ttdConstructP95Us'] as int? ?? 0,
    maxOutstanding: message['maxOutstanding'] as int? ?? 0,
    currentOutstanding: message['currentOutstanding'] as int? ?? 0,
    ignoredAcks: message['ignoredAcks'] as int? ?? 0,
  );
}

int _percentileUs(List<int> samples, double quantile) {
  if (samples.isEmpty) {
    return 0;
  }
  final sorted = List<int>.of(samples)..sort();
  final index = ((sorted.length - 1) * quantile).round().clamp(
    0,
    sorted.length - 1,
  );
  return sorted[index];
}

Future<void> _vncWorkerEntryPoint(Map<String, Object?> startMessage) async {
  final replyPort = startMessage['replyPort'] as SendPort;
  final config = _decodeConfig(startMessage);
  final minFrameIntervalUs =
      (startMessage['minFrameIntervalUs'] as int? ??
              VncFrameRateTarget.fps60.frameIntervalUs)
          .clamp(0, 10 * Duration.microsecondsPerSecond);
  final sessionGeneration = startMessage['sessionGeneration'] as int? ?? 1;
  final metricsIntervalUs =
      (startMessage['metricsIntervalUs'] as int? ??
              Duration.microsecondsPerSecond)
          .clamp(0, 60 * Duration.microsecondsPerSecond);

  final commandPort = ReceivePort();
  replyPort.send(<String, Object?>{
    'type': 'ready',
    'commandPort': commandPort.sendPort,
  });

  var stopping = false;
  var viewOnly = config.viewOnly;
  var errorSent = false;
  var hasPendingRegion = false;
  VncScreenInfo? pendingRegion;
  var hasPendingDisplaySelection = false;
  int? pendingDisplayId;
  var hasPendingConsumer = false;
  int? pendingConsumerId;
  var pendingConsumerActive = false;
  var pendingConsumerRequestInitial = false;

  Completer<VncCredentials?>? pendingCredentials;
  Completer<bool>? pendingSshHostKey;

  void cancelHostKeyVerification() {
    pendingSshHostKey?.complete(false);
    pendingSshHostKey = null;
  }

  VncTransport? transport;
  BufferedByteReader? reader;
  RfbSession? session;
  VncFramebuffer? activeFramebuffer;
  VncFrameScheduler? scheduler;
  Timer? flushTimer;
  Timer? metricsTimer;

  final clock = Stopwatch()..start();
  final ttdSamplesUs = <int>[];
  var windowMaxOutstanding = 0;

  void applyScheduleDecision(VncScheduleDecision decision) {
    if (decision.cancelExistingTimer) {
      flushTimer?.cancel();
      flushTimer = null;
    }
    if (stopping) {
      return;
    }
    switch (decision.action) {
      case VncScheduleAction.none:
      case VncScheduleAction.cancelTimer:
        return;
      case VncScheduleAction.scheduleTimer:
        flushTimer?.cancel();
        final delayUs = decision.timerDelayUs ?? 0;
        flushTimer = Timer(
          Duration(microseconds: delayUs < 0 ? 0 : delayUs),
          () {
            flushTimer = null;
            final activeScheduler = scheduler;
            if (stopping || activeScheduler == null) {
              return;
            }
            applyScheduleDecision(
              activeScheduler.onTimerFired(clock.elapsedMicroseconds),
            );
          },
        );
      case VncScheduleAction.publishNow:
        final fb = activeFramebuffer;
        final token = decision.token;
        final committedVersion = decision.committedVersion;
        if (fb == null || token == null || committedVersion == null) {
          return;
        }
        // Synchronously capture dimensions and construct TransferableTypedData
        // directly from the worker-owned framebuffer pixels inside the stable
        // commit boundary (no awaits between capture and TTD copy).
        final width = fb.width;
        final height = fb.height;
        final pixels = fb.pixels;
        final ttdStartUs = clock.elapsedMicroseconds;
        final transferable = TransferableTypedData.fromList(<Uint8List>[
          pixels,
        ]);
        final ttdDurationUs = clock.elapsedMicroseconds - ttdStartUs;
        if (ttdSamplesUs.length < 256) {
          ttdSamplesUs.add(ttdDurationUs);
        }
        if (windowMaxOutstanding < 1) {
          windowMaxOutstanding = 1;
        }
        replyPort.send(<String, Object?>{
          'type': 'frame',
          'frameId': token.frameId,
          'sessionGeneration': token.sessionGeneration,
          'surfaceEpoch': token.surfaceEpoch,
          'consumerId': token.consumerId,
          'committedVersion': committedVersion,
          'width': width,
          'height': height,
          'pixels': transferable,
        });
    }
  }

  void safeSessionCall(void Function(RfbSession active) action) {
    if (stopping) {
      return;
    }
    final active = session;
    if (active == null) {
      return;
    }
    try {
      action(active);
    } on StateError {
      // Transport closed concurrently during teardown.
    }
  }

  commandPort.listen((Object? rawCommand) {
    if (rawCommand is! Map<Object?, Object?>) {
      return;
    }
    switch (rawCommand['type'] as String?) {
      case 'sshHostKeyDecision':
        final completer = pendingSshHostKey;
        if (completer != null) {
          pendingSshHostKey = null;
          final failure = rawCommand['failure'] as String?;
          if (failure == null) {
            completer.complete(rawCommand['trusted'] as bool);
          } else {
            completer.completeError(VncSshTunnelException(failure));
          }
        }
      case 'credentials':
        final completer = pendingCredentials;
        if (completer != null && !completer.isCompleted) {
          pendingCredentials = null;
          completer.complete(
            VncCredentials(
              username: rawCommand['username'] as String?,
              password: rawCommand['password'] as String?,
            ),
          );
        }
      case 'cancelCredentials':
        final completer = pendingCredentials;
        if (completer != null && !completer.isCompleted) {
          pendingCredentials = null;
          completer.complete(null);
        }
      case 'pointer':
        if (!viewOnly) {
          safeSessionCall(
            (s) => s.sendPointerEvent(
              rawCommand['x'] as int,
              rawCommand['y'] as int,
              rawCommand['buttonMask'] as int,
            ),
          );
        }
      case 'scroll':
        if (!viewOnly) {
          safeSessionCall(
            (s) => s.sendScrollEvent(
              x: rawCommand['x'] as int,
              y: rawCommand['y'] as int,
              deltaX: (rawCommand['deltaX'] as num).toDouble(),
              deltaY: (rawCommand['deltaY'] as num).toDouble(),
              isContinuous: rawCommand['isContinuous'] as bool? ?? true,
              scrollPhase:
                  rawCommand['scrollPhase'] as int? ?? AppleRfbScrollPhase.none,
              baseButtons: rawCommand['baseButtons'] as int? ?? 0,
            ),
          );
        }
      case 'key':
        if (!viewOnly) {
          safeSessionCall(
            (s) => s.sendKeyEvent(
              rawCommand['keysym'] as int,
              down: rawCommand['down'] as bool,
            ),
          );
        }
      case 'clipboard':
        safeSessionCall((s) {
          final accepted = s.sendClientCutText(rawCommand['text'] as String);
          replyPort.send(<String, Object?>{
            'type': 'clipboardSendResult',
            'accepted': accepted,
          });
        });
      case 'setViewOnly':
        final nextViewOnly = rawCommand['viewOnly'] as bool;
        if (nextViewOnly && !viewOnly) {
          safeSessionCall((s) => s.releaseInput());
        }
        viewOnly = nextViewOnly;
      case 'setActiveRegion':
        final rawRegion = rawCommand['region'];
        final VncScreenInfo? region;
        if (rawRegion is Map<Object?, Object?>) {
          region = VncScreenInfo(
            id: rawRegion['id'] as int,
            x: rawRegion['x'] as int,
            y: rawRegion['y'] as int,
            width: rawRegion['width'] as int,
            height: rawRegion['height'] as int,
            flags: rawRegion['flags'] as int? ?? 0,
          );
        } else {
          region = null;
        }
        if (session != null) {
          safeSessionCall((s) => s.setActiveRegion(region));
        } else {
          hasPendingRegion = true;
          pendingRegion = region;
        }
      case 'selectDisplay':
        final displayId = rawCommand['displayId'] as int?;
        replyPort.send(<String, Object?>{
          'type': 'diagnostic',
          'message':
              'Sending Apple SetDisplay(displayId=${displayId ?? "all"})',
        });
        if (session != null) {
          safeSessionCall((s) => s.selectAppleDisplay(displayId));
        } else {
          hasPendingDisplaySelection = true;
          pendingDisplayId = displayId;
        }
      case 'refresh':
        safeSessionCall((s) => s.requestFramebufferUpdate(incremental: false));
      case 'setFrameConsumer':
        final consumerId = rawCommand['consumerId'] as int?;
        final active = rawCommand['active'] as bool? ?? false;
        final requestInitial =
            rawCommand['requestInitialFrame'] as bool? ?? false;
        final activeScheduler = scheduler;
        if (activeScheduler != null) {
          applyScheduleDecision(
            activeScheduler.setConsumerState(
              consumerId: consumerId,
              active: active,
              requestInitialFrame: requestInitial,
              nowUs: clock.elapsedMicroseconds,
            ),
          );
        } else {
          hasPendingConsumer = true;
          pendingConsumerId = consumerId;
          pendingConsumerActive = active;
          pendingConsumerRequestInitial = requestInitial;
        }
      case 'ackFrame':
        final activeScheduler = scheduler;
        if (activeScheduler != null) {
          final token = VncFrameToken(
            sessionGeneration: rawCommand['sessionGeneration'] as int,
            surfaceEpoch: rawCommand['surfaceEpoch'] as int,
            frameId: rawCommand['frameId'] as int,
            consumerId: rawCommand['consumerId'] as int,
          );
          applyScheduleDecision(
            activeScheduler.onFrameAcknowledged(
              token,
              nowUs: clock.elapsedMicroseconds,
            ),
          );
        }
      case 'disconnect':
        stopping = true;
        cancelHostKeyVerification();
        flushTimer?.cancel();
        flushTimer = null;
        metricsTimer?.cancel();
        metricsTimer = null;
        scheduler?.stop();
        final completer = pendingCredentials;
        if (completer != null && !completer.isCompleted) {
          pendingCredentials = null;
          completer.complete(null);
        }
        final activeReader = reader;
        if (activeReader != null) {
          unawaited(activeReader.dispose().catchError((Object _) {}));
        }
        final activeTransport = transport;
        if (activeTransport != null) {
          unawaited(activeTransport.close().catchError((Object _) {}));
        }
    }
  });

  try {
    final sshTunnel = config.sshTunnel;
    if (sshTunnel != null) {
      transport = await SshTunnelVncTransport.connect(
        tunnel: sshTunnel,
        remoteHost: config.host,
        remotePort: config.port,
        verifyHostKey: (type, fingerprint) {
          if (stopping) return false;
          final completer = Completer<bool>();
          pendingSshHostKey = completer;
          replyPort.send(<String, Object?>{
            'type': 'verifySshHostKey',
            'keyType': type,
            'fingerprint': fingerprint,
          });
          return completer.future;
        },
        timeout: config.connectTimeout,
      );
    } else {
      transport = await TcpVncTransport.connect(
        host: config.host,
        port: config.port,
        timeout: config.connectTimeout,
      );
    }

    if (stopping) {
      return;
    }

    reader = BufferedByteReader(transport.stream);

    final handshake = await RfbHandshake.performSession(
      transport: transport,
      reader: reader,
      config: config,
      onCredentialsRequired:
          ({required int securityType, required bool requiresUsername}) async {
            if (stopping) {
              return null;
            }
            final completer = Completer<VncCredentials?>();
            pendingCredentials = completer;
            replyPort.send(<String, Object?>{
              'type': 'authRequired',
              'securityType': securityType,
              'requiresUsername': requiresUsername,
            });
            return completer.future;
          },
    );

    transport = handshake.transport;
    reader = handshake.reader;
    final desktopInfo = handshake.desktopInfo;

    if (stopping) {
      return;
    }

    final framebuffer = VncFramebuffer(desktopInfo.width, desktopInfo.height);
    activeFramebuffer = framebuffer;
    final frameScheduler = VncFrameScheduler(
      sessionGeneration: sessionGeneration,
      minFrameIntervalUs: minFrameIntervalUs,
      initialSurfaceEpoch: 1,
    );
    scheduler = frameScheduler;

    final targetSummary = minFrameIntervalUs == 0
        ? 'uncapped'
        : '${(1000000 / minFrameIntervalUs).round()}fps(${minFrameIntervalUs}us)';
    replyPort.send(<String, Object?>{
      'type': 'diagnostic',
      'message':
          'Connected (${desktopInfo.protocolVersion}, '
          'securityType=${desktopInfo.securityType}, '
          'apple889=${desktopInfo.isApple889}, '
          '${desktopInfo.width}x${desktopInfo.height}, '
          'target=$targetSummary)',
    });
    replyPort.send(<String, Object?>{
      'type': 'connected',
      'name': desktopInfo.name,
      'width': desktopInfo.width,
      'height': desktopInfo.height,
      'protocolVersion': desktopInfo.protocolVersion,
      'securityType': desktopInfo.securityType,
      'isApple889': desktopInfo.isApple889,
      'sessionGeneration': sessionGeneration,
      'surfaceEpoch': frameScheduler.surfaceEpoch,
    });

    final rfbSession = RfbSession(
      transport: transport,
      reader: reader,
      framebuffer: framebuffer,
      isApple889: desktopInfo.isApple889,
    );
    session = rfbSession;

    if (hasPendingConsumer) {
      hasPendingConsumer = false;
      applyScheduleDecision(
        frameScheduler.setConsumerState(
          consumerId: pendingConsumerId,
          active: pendingConsumerActive,
          requestInitialFrame: pendingConsumerRequestInitial,
          nowUs: clock.elapsedMicroseconds,
        ),
      );
    }
    if (hasPendingRegion) {
      hasPendingRegion = false;
      safeSessionCall((s) => s.setActiveRegion(pendingRegion));
    }
    if (hasPendingDisplaySelection) {
      hasPendingDisplaySelection = false;
      safeSessionCall((s) => s.selectAppleDisplay(pendingDisplayId));
    }

    // Periodic worker metrics aggregation (default 1s).
    final activeTransport = transport;
    final activeReader = reader;
    final decoder = rfbSession.decoder;
    final appleTransport = activeTransport is AppleRecordVncTransport
        ? activeTransport
        : null;
    var lastMetricsUs = clock.elapsedMicroseconds;
    var prevTransportBytes =
        appleTransport?.ciphertextBytesReceived ??
        activeReader.totalBytesReceived;
    var prevProtocolBytes = activeReader.totalBytesReceived;
    var prevDecryptUs = appleTransport?.decryptDurationUs ?? 0;
    var prevUpdateMsgs = rfbSession.framebufferUpdateCount;
    var prevRects = decoder.totalRectangles;
    var prevPixels = decoder.totalPixelsProcessed;
    var prevZrleComp = decoder.zrleCompressedBytes;
    var prevZrleInfl = decoder.zrleInflatedBytes;
    var prevZrleUs = decoder.zrleInflateDurationUs;
    var prevBlitUs = decoder.pixelCompositeDurationUs;
    var prevCommitted = frameScheduler.totalCommittedVersions;
    var prevPublished = frameScheduler.snapshotsPublished;
    var prevCoalesced = frameScheduler.coalescedDemands;
    var prevIgnoredAcks = frameScheduler.ignoredAcks;
    var prevEncCounts = Map<int, int>.of(decoder.encodingRectCounts);

    if (metricsIntervalUs > 0) {
      metricsTimer = Timer.periodic(Duration(microseconds: metricsIntervalUs), (
        _,
      ) {
        if (stopping) {
          return;
        }
        final nowUs = clock.elapsedMicroseconds;
        final windowUs = nowUs - lastMetricsUs;
        lastMetricsUs = nowUs;

        final curTransportBytes =
            appleTransport?.ciphertextBytesReceived ??
            activeReader.totalBytesReceived;
        final curProtocolBytes = activeReader.totalBytesReceived;
        final curDecryptUs = appleTransport?.decryptDurationUs ?? 0;
        final curUpdateMsgs = rfbSession.framebufferUpdateCount;
        final curRects = decoder.totalRectangles;
        final curPixels = decoder.totalPixelsProcessed;
        final curZrleComp = decoder.zrleCompressedBytes;
        final curZrleInfl = decoder.zrleInflatedBytes;
        final curZrleUs = decoder.zrleInflateDurationUs;
        final curBlitUs = decoder.pixelCompositeDurationUs;
        final curCommitted = frameScheduler.totalCommittedVersions;
        final curPublished = frameScheduler.snapshotsPublished;
        final curCoalesced = frameScheduler.coalescedDemands;
        final curIgnoredAcks = frameScheduler.ignoredAcks;
        final curEncCounts = decoder.encodingRectCounts;

        final deltaEncCounts = <int, int>{};
        for (final entry in curEncCounts.entries) {
          final delta = entry.value - (prevEncCounts[entry.key] ?? 0);
          if (delta > 0) {
            deltaEncCounts[entry.key] = delta;
          }
        }
        prevEncCounts = Map<int, int>.of(curEncCounts);

        final ttdP50 = _percentileUs(ttdSamplesUs, 0.50);
        final ttdP95 = _percentileUs(ttdSamplesUs, 0.95);
        ttdSamplesUs.clear();

        final currentOut = frameScheduler.currentOutstanding;
        final maxOut = windowMaxOutstanding > currentOut
            ? windowMaxOutstanding
            : currentOut;
        windowMaxOutstanding = currentOut;

        replyPort.send(<String, Object?>{
          'type': 'metrics',
          'windowDurationUs': windowUs,
          'protocolVersion': desktopInfo.protocolVersion,
          'isApple889': desktopInfo.isApple889,
          'viaSshTunnel': config.sshTunnel != null,
          'framebufferWidth': framebuffer.width,
          'framebufferHeight': framebuffer.height,
          'targetFrameIntervalUs': minFrameIntervalUs,
          'transportBytesReceived': curTransportBytes - prevTransportBytes,
          'protocolPayloadBytes': curProtocolBytes - prevProtocolBytes,
          'decryptDurationUs': curDecryptUs - prevDecryptUs,
          'updateMessages': curUpdateMsgs - prevUpdateMsgs,
          'rectanglesDecoded': curRects - prevRects,
          'pixelsProcessed': curPixels - prevPixels,
          'encodingRectCounts': deltaEncCounts,
          'zrleCompressedBytes': curZrleComp - prevZrleComp,
          'zrleInflatedBytes': curZrleInfl - prevZrleInfl,
          'zrleInflateDurationUs': curZrleUs - prevZrleUs,
          'pixelCompositeDurationUs': curBlitUs - prevBlitUs,
          'committedVersions': curCommitted - prevCommitted,
          'snapshotsPublished': curPublished - prevPublished,
          'coalescedDemands': curCoalesced - prevCoalesced,
          'ttdConstructP50Us': ttdP50,
          'ttdConstructP95Us': ttdP95,
          'maxOutstanding': maxOut,
          'currentOutstanding': currentOut,
          'ignoredAcks': curIgnoredAcks - prevIgnoredAcks,
        });

        prevTransportBytes = curTransportBytes;
        prevProtocolBytes = curProtocolBytes;
        prevDecryptUs = curDecryptUs;
        prevUpdateMsgs = curUpdateMsgs;
        prevRects = curRects;
        prevPixels = curPixels;
        prevZrleComp = curZrleComp;
        prevZrleInfl = curZrleInfl;
        prevZrleUs = curZrleUs;
        prevBlitUs = curBlitUs;
        prevCommitted = curCommitted;
        prevPublished = curPublished;
        prevCoalesced = curCoalesced;
        prevIgnoredAcks = curIgnoredAcks;
      });
    }

    await rfbSession.runMessageLoop(
      onFramebufferUpdateBegin: frameScheduler.onUpdateBegin,
      onFramebufferUpdateEnd: ({required bool pixelsUpdated}) {
        if (stopping) {
          return;
        }
        applyScheduleDecision(
          frameScheduler.onUpdateCommitted(
            pixelsUpdated: pixelsUpdated,
            nowUs: clock.elapsedMicroseconds,
          ),
        );
      },
      onFramebufferUpdateAborted: () {
        applyScheduleDecision(frameScheduler.onUpdateAborted());
      },
      onSurfaceReset: () {
        if (!stopping) {
          frameScheduler.onSurfaceReset();
        }
      },
      onDesktopResized:
          (
            width,
            height,
            screens, {
            hasScreens = false,
            hasCurrentDisplayId = false,
            currentDisplayId,
          }) {
            if (stopping) {
              return;
            }
            final epoch = frameScheduler.surfaceEpoch;
            final screensSummary = hasScreens
                ? screens
                      .map(
                        (s) =>
                            '#${s.id}(${s.width}x${s.height}'
                            '${(s.flags & 0x01) != 0 ? ",main" : ""})',
                      )
                      .join(', ')
                : 'unchanged';
            replyPort.send(<String, Object?>{
              'type': 'diagnostic',
              'message':
                  'Desktop resized to ${width}x$height '
                  '(epoch=$epoch, hasScreens=$hasScreens, '
                  'screens=[$screensSummary]'
                  '${hasCurrentDisplayId ? ', currentDisplayId=${currentDisplayId ?? "all"}' : ''})',
            });
            replyPort.send(<String, Object?>{
              'type': 'resized',
              'width': width,
              'height': height,
              'hasScreens': hasScreens,
              'screens': [
                for (final screen in screens)
                  <String, int>{
                    'id': screen.id,
                    'x': screen.x,
                    'y': screen.y,
                    'width': screen.width,
                    'height': screen.height,
                    'flags': screen.flags,
                  },
              ],
              'hasCurrentDisplayId': hasCurrentDisplayId,
              'currentDisplayId': currentDisplayId,
              'sessionGeneration': sessionGeneration,
              'surfaceEpoch': epoch,
            });
          },
      onCursorUpdated: (cursor) {
        if (stopping) {
          return;
        }
        replyPort.send(<String, Object?>{
          'type': 'cursor',
          'width': cursor.width,
          'height': cursor.height,
          'hotspotX': cursor.hotspotX,
          'hotspotY': cursor.hotspotY,
          'pixels': TransferableTypedData.fromList(<Uint8List>[
            cursor.rgbaPixels,
          ]),
        });
      },
      onServerCutText: (text) {
        if (stopping) {
          return;
        }
        replyPort.send(<String, Object?>{'type': 'clipboard', 'text': text});
      },
      shouldStop: () => stopping,
    );
  } catch (e) {
    if (!stopping) {
      errorSent = true;
      replyPort.send(_serializeVncException(e));
    }
  } finally {
    stopping = true;
    cancelHostKeyVerification();
    flushTimer?.cancel();
    flushTimer = null;
    metricsTimer?.cancel();
    metricsTimer = null;
    scheduler?.stop();

    final completer = pendingCredentials;
    if (completer != null && !completer.isCompleted) {
      pendingCredentials = null;
      completer.complete(null);
    }

    if (reader != null) {
      try {
        await reader.dispose();
      } catch (_) {}
    }
    if (transport != null) {
      try {
        await transport.close();
      } catch (_) {}
    }

    if (!errorSent) {
      replyPort.send(const <String, Object?>{
        'type': 'disconnected',
        'reason': null,
      });
    }

    commandPort.close();
  }
}
