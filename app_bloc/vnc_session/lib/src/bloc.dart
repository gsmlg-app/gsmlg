import 'dart:async';

import 'package:app_vnc/app_vnc.dart';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

part 'event.dart';
part 'state.dart';

/// BLoC managing a single VNC remote desktop session lifecycle.
///
/// High-frequency framebuffer updates are exposed on [frames] (and cached in
/// [latestFrame]) instead of emitting a new [VncSessionState] on every frame.
class VncSessionBloc extends Bloc<VncSessionEvent, VncSessionState> {
  VncSessionBloc({
    VncSessionClient Function()? clientFactory,
    this.verifySshHostKey,
    this.autoSelectPrimaryDisplay = false,
    this.onDiagnostic,
  }) : _clientFactory = clientFactory,
       super(const VncSessionState()) {
    on<VncSessionConnect>(_onConnect);
    on<VncSessionSubmitCredentials>(_onSubmitCredentials);
    on<VncSessionCancelAuth>(_onCancelAuth);
    on<VncSessionReconnect>(_onReconnect);
    on<VncSessionDisconnect>(_onDisconnect);
    on<VncSessionSendPointer>(_onSendPointer);
    on<VncSessionSendKey>(_onSendKey);
    on<VncSessionSendClipboard>(_onSendClipboard);
    on<VncSessionToggleViewOnly>(_onToggleViewOnly);
    on<VncSessionRequestRefresh>(_onRequestRefresh);
    on<VncSessionSelectDisplay>(_onSelectDisplay);
    on<_VncClientEventReceived>(_onClientEventReceived);
  }

  final VncSessionClient Function()? _clientFactory;
  final VncSshHostKeyVerifier? verifySshHostKey;

  /// When `true` and a macOS `RFB 003.889` server opens on a combined
  /// multi-display view (`currentDisplayId == null` with multiple displays),
  /// automatically switches once to the primary display to avoid rendering a
  /// giant combined multi-Retina framebuffer by default.
  final bool autoSelectPrimaryDisplay;

  /// Optional sink for non-sensitive protocol/session diagnostics.
  final void Function(String message)? onDiagnostic;

  final StreamController<VncFrameData> _framesController =
      StreamController<VncFrameData>.broadcast();

  final _clipboardSendResults = StreamController<bool>.broadcast();

  /// Whether the clipboard was queued for transfer. RFB has no delivery ACK.
  Stream<bool> get clipboardSendResults => _clipboardSendResults.stream;

  VncSessionClient? _client;
  StreamSubscription<VncClientEvent>? _subscription;
  int _sessionGeneration = 0;
  int _currentSurfaceEpoch = 0;
  VncFrameData? _latestFrame;
  bool _didAutoSelectPrimary = false;
  bool _isClosing = false;

  // Primary rendering consumer tracking.
  bool _hasExplicitPrimaryConsumer = false;
  int? _primaryConsumerId;
  bool _primaryConsumerActive = false;
  VncFrameToken? _inTransitToCanvasToken;

  // Periodic UI-side diagnostics accumulator (combined with worker metrics).
  final Stopwatch _uiWindowWatch = Stopwatch()..start();
  int _uiWindowStartUs = 0;
  int _uiFramesReceived = 0;
  int _uiFramesAccepted = 0;
  int _uiFramesDiscarded = 0;
  int _uiFramesFailed = 0;
  int _uiPaintCommits = 0;
  int _uiUniqueRemoteImagesPainted = 0;
  int _uiActiveConversions = 0;
  int _uiMaxActiveConversions = 0;
  int _uiPendingFrameSlots = 0;
  final List<int> _uiDecodeSamplesUs = <int>[];
  final List<int> _uiBuildSamplesUs = <int>[];
  final List<int> _uiRasterSamplesUs = <int>[];
  VncPipelineDiagnostics? _latestDiagnostics;

  /// Broadcast stream of decoded RGBA desktop frames for canvas rendering.
  Stream<VncFrameData> get frames => _framesController.stream;

  /// Most recent frame received for the active session, if any (at most one
  /// retained RGBA slot; cleared on disconnect, reconnect, surface reset, or
  /// consumer hide/detach).
  VncFrameData? get latestFrame => _latestFrame;

  /// Most recent combined worker + UI diagnostics snapshot, if any.
  VncPipelineDiagnostics? get latestDiagnostics => _latestDiagnostics;

  /// Updates the primary canvas consumer's attach/visibility state and forwards
  /// it to the active VNC worker.
  ///
  /// Secondary/diagnostic listeners on [frames] must never call this method.
  void updateFrameConsumer({
    required int? consumerId,
    required bool active,
    bool requestInitialFrame = false,
  }) {
    if (_isClosing || isClosed) {
      return;
    }
    _hasExplicitPrimaryConsumer = true;

    if (!active) {
      if (consumerId != null &&
          _primaryConsumerId != null &&
          consumerId != _primaryConsumerId) {
        return;
      }
      _primaryConsumerActive = false;
      _latestFrame = null;
      final orphaned = _inTransitToCanvasToken;
      _inTransitToCanvasToken = null;
      if (orphaned != null) {
        _client?.acknowledgeFrame(orphaned);
      }
      _client?.setFrameConsumer(
        consumerId: consumerId,
        active: false,
        requestInitialFrame: false,
      );
      return;
    }

    if (consumerId == null) {
      return;
    }
    if (_primaryConsumerId != null && consumerId < _primaryConsumerId!) {
      return;
    }
    _primaryConsumerId = consumerId;
    _primaryConsumerActive = true;
    _client?.setFrameConsumer(
      consumerId: consumerId,
      active: true,
      requestInitialFrame: requestInitialFrame,
    );
  }

  /// Marks that the primary canvas renderer synchronously received a live
  /// stream frame (clearing any in-transit stream-queue orphan tracking).
  void markFrameReceived(VncFrameToken token) {
    if (_inTransitToCanvasToken == token) {
      _inTransitToCanvasToken = null;
    }
  }

  /// Forwards a primary renderer's frame consumption acknowledgement to the
  /// active client when [token] belongs to the current session.
  void acknowledgeFrame(
    VncFrameToken token, {
    VncFrameConsumptionOutcome outcome = VncFrameConsumptionOutcome.accepted,
  }) {
    if (_inTransitToCanvasToken == token) {
      _inTransitToCanvasToken = null;
    }
    if (_isClosing || isClosed) {
      return;
    }
    if (token.sessionGeneration != 0 &&
        token.sessionGeneration != _sessionGeneration) {
      return;
    }
    _client?.acknowledgeFrame(token);
  }

  /// Records a single UI-isolate image conversion completion metric.
  void recordUiFrameMetric(VncUiFrameMetric metric) {
    if (_isClosing || isClosed) {
      return;
    }
    switch (metric.outcome) {
      case VncFrameConsumptionOutcome.accepted:
        _uiFramesAccepted++;
      case VncFrameConsumptionOutcome.discarded:
        _uiFramesDiscarded++;
      case VncFrameConsumptionOutcome.failed:
        _uiFramesFailed++;
    }
    if (_uiDecodeSamplesUs.length < 256) {
      _uiDecodeSamplesUs.add(metric.decodeDurationUs);
    }
    _uiActiveConversions = metric.activeConversions;
    if (metric.activeConversions > _uiMaxActiveConversions) {
      _uiMaxActiveConversions = metric.activeConversions;
    }
    _uiPendingFrameSlots = metric.hasPendingFrame ? 1 : 0;
  }

  /// Records a Flutter canvas paint commit.
  ///
  /// [isNewRemoteImage] must be `true` only the first time a newly accepted
  /// remote `ui.Image` is painted (not on cursor/pan repaints of the same
  /// image).
  void recordPaintCommit({required bool isNewRemoteImage}) {
    if (_isClosing || isClosed) {
      return;
    }
    _uiPaintCommits++;
    if (isNewRemoteImage) {
      _uiUniqueRemoteImagesPainted++;
    }
  }

  /// Records one Flutter frame's UI build and raster durations in microseconds.
  void recordFlutterFrameTiming({required int buildUs, required int rasterUs}) {
    if (_isClosing || isClosed) {
      return;
    }
    if (_uiBuildSamplesUs.length < 256) {
      _uiBuildSamplesUs.add(buildUs);
    }
    if (_uiRasterSamplesUs.length < 256) {
      _uiRasterSamplesUs.add(rasterUs);
    }
  }

  /// Low-latency helper for sending pointer events directly to the active
  /// client when connected and not in view-only mode.
  void sendPointer(int x, int y, int buttonMask) {
    if (_isClosing ||
        isClosed ||
        state.status != VncSessionStatus.connected ||
        state.viewOnly) {
      return;
    }
    _client?.sendPointerEvent(x, y, buttonMask);
  }

  /// Low-latency helper for sending smooth scroll / trackpad pan-scroll events
  /// directly to the active client when connected and not in view-only mode.
  void sendScroll({
    required int x,
    required int y,
    required double deltaX,
    required double deltaY,
    bool isContinuous = true,
    int scrollPhase = AppleRfbScrollPhase.none,
    int baseButtons = 0,
  }) {
    if (_isClosing ||
        isClosed ||
        state.status != VncSessionStatus.connected ||
        state.viewOnly) {
      return;
    }
    _client?.sendScrollEvent(
      x: x,
      y: y,
      deltaX: deltaX,
      deltaY: deltaY,
      isContinuous: isContinuous,
      scrollPhase: scrollPhase,
      baseButtons: baseButtons,
    );
  }

  /// Low-latency helper for sending keyboard events directly to the active
  /// client when connected and not in view-only mode.
  void sendKey(int keysym, {required bool down}) {
    if (_isClosing ||
        isClosed ||
        state.status != VncSessionStatus.connected ||
        state.viewOnly) {
      return;
    }
    _client?.sendKeyEvent(keysym, down: down);
  }

  Future<void> _onConnect(
    VncSessionConnect event,
    Emitter<VncSessionState> emit,
  ) async {
    await _startConnection(event.config, emit);
  }

  Future<void> _onReconnect(
    VncSessionReconnect event,
    Emitter<VncSessionState> emit,
  ) async {
    final existingConfig = state.config;
    if (existingConfig == null) {
      return;
    }
    final nextConfig = _copyConfig(
      existingConfig,
      credentials: event.overrideCredentials ?? existingConfig.credentials,
      viewOnly: state.viewOnly,
    );
    await _startConnection(nextConfig, emit, useCurrentViewOnly: true);
  }

  Future<void> _startConnection(
    VncConnectionConfig config,
    Emitter<VncSessionState> emit, {
    bool useCurrentViewOnly = false,
  }) async {
    if (_isClosing || isClosed) {
      return;
    }
    final generation = ++_sessionGeneration;
    _currentSurfaceEpoch = 0;
    _latestFrame = null;
    _inTransitToCanvasToken = null;
    _didAutoSelectPrimary = false;
    _resetUiDiagnosticsWindow();
    await _teardownClient();

    if (_isClosing || isClosed || generation != _sessionGeneration) {
      return;
    }

    final effectiveConfig = useCurrentViewOnly
        ? _copyConfig(config, viewOnly: state.viewOnly)
        : config;

    emit(
      state.copyWith(
        status: VncSessionStatus.connecting,
        sessionGeneration: generation,
        surfaceEpoch: 0,
        config: effectiveConfig,
        clearDesktopInfo: true,
        width: 0,
        height: 0,
        screens: const [],
        clearActiveRegion: true,
        serverSideDisplaySwitch: false,
        clearActiveDisplayId: true,
        isSwitchingDisplay: false,
        viewOnly: effectiveConfig.viewOnly,
        clearAuth: true,
        clearCursor: true,
        clearError: true,
        clearDisconnectReason: true,
      ),
    );

    try {
      final client =
          _clientFactory?.call() ??
          VncIsolateClient(
            sessionGeneration: generation,
            verifySshHostKey: verifySshHostKey,
          );
      _client = client;
      if (_hasExplicitPrimaryConsumer &&
          _primaryConsumerActive &&
          _primaryConsumerId != null) {
        client.setFrameConsumer(
          consumerId: _primaryConsumerId,
          active: true,
          requestInitialFrame: true,
        );
      }
      _subscription = client.events.listen(
        (clientEvent) {
          if (_isClosing || isClosed || generation != _sessionGeneration) {
            return;
          }
          if (clientEvent is VncConnectedEvent) {
            if (clientEvent.surfaceEpoch > 0) {
              _currentSurfaceEpoch = clientEvent.surfaceEpoch;
            }
          } else if (clientEvent is VncResizedEvent) {
            if (clientEvent.surfaceEpoch > 0 &&
                clientEvent.surfaceEpoch != _currentSurfaceEpoch) {
              _currentSurfaceEpoch = clientEvent.surfaceEpoch;
              _latestFrame = null;
            } else if (_latestFrame != null &&
                (_latestFrame!.width != clientEvent.width ||
                    _latestFrame!.height != clientEvent.height)) {
              _latestFrame = null;
            }
          } else if (clientEvent is VncFrameEvent) {
            _handleIncomingFrame(client, clientEvent.frame);
            return;
          } else if (clientEvent is VncMetricsEvent) {
            _handleWorkerMetrics(clientEvent.metrics);
            return;
          }
          add(_VncClientEventReceived(generation, clientEvent));
        },
        onError: (Object error, StackTrace _) {
          if (_isClosing || isClosed || generation != _sessionGeneration) {
            return;
          }
          final vncError = error is VncException
              ? error
              : VncConnectionException(error.toString(), error);
          add(_VncClientEventReceived(generation, VncErrorEvent(vncError)));
        },
      );

      await client.connect(effectiveConfig);
    } catch (error) {
      if (_isClosing || isClosed || generation != _sessionGeneration) {
        return;
      }
      final vncError = error is VncException
          ? error
          : VncConnectionException(error.toString(), error);
      await _teardownClient();
      if (_isClosing || isClosed || generation != _sessionGeneration) {
        return;
      }
      emit(
        state.copyWith(
          status: VncSessionStatus.error,
          clearAuth: true,
          error: vncError,
        ),
      );
    }
  }

  void _handleIncomingFrame(VncSessionClient client, VncFrameData frame) {
    if (frame.surfaceEpoch != 0 &&
        _currentSurfaceEpoch != 0 &&
        frame.surfaceEpoch < _currentSurfaceEpoch) {
      client.acknowledgeFrame(frame.token);
      return;
    }

    if (_hasExplicitPrimaryConsumer) {
      if (!_primaryConsumerActive ||
          (frame.consumerId != 0 && frame.consumerId != _primaryConsumerId)) {
        client.acknowledgeFrame(frame.token);
        return;
      }
      _uiFramesReceived++;
      _latestFrame = frame;
      _inTransitToCanvasToken = frame.token;
      if (!_framesController.isClosed) {
        _framesController.add(frame);
      }
      return;
    }

    _latestFrame = frame;
    if (!_framesController.isClosed) {
      _framesController.add(frame);
    }
  }

  void _handleWorkerMetrics(VncWorkerMetrics workerMetrics) {
    final nowUs = _uiWindowWatch.elapsedMicroseconds;
    final windowUs = nowUs - _uiWindowStartUs;
    _uiWindowStartUs = nowUs;

    final uiMetrics = VncUiMetrics(
      windowDurationUs: windowUs > 0
          ? windowUs
          : workerMetrics.windowDurationUs,
      framesReceived: _uiFramesReceived,
      framesAccepted: _uiFramesAccepted,
      framesDiscarded: _uiFramesDiscarded,
      framesFailed: _uiFramesFailed,
      imageDecodeP50Us: _percentileUs(_uiDecodeSamplesUs, 0.50),
      imageDecodeP95Us: _percentileUs(_uiDecodeSamplesUs, 0.95),
      flutterPaintCommits: _uiPaintCommits,
      uniqueRemoteImagesPainted: _uiUniqueRemoteImagesPainted,
      uiBuildP50Us: _percentileUs(_uiBuildSamplesUs, 0.50),
      uiBuildP95Us: _percentileUs(_uiBuildSamplesUs, 0.95),
      rasterP50Us: _percentileUs(_uiRasterSamplesUs, 0.50),
      rasterP95Us: _percentileUs(_uiRasterSamplesUs, 0.95),
      retainedRgbaSlots: _latestFrame != null ? 1 : 0,
      activeConversions: _uiActiveConversions,
      maxActiveConversions: _uiMaxActiveConversions,
      pendingFrameSlots: _uiPendingFrameSlots,
    );

    _uiFramesReceived = 0;
    _uiFramesAccepted = 0;
    _uiFramesDiscarded = 0;
    _uiFramesFailed = 0;
    _uiPaintCommits = 0;
    _uiUniqueRemoteImagesPainted = 0;
    _uiMaxActiveConversions = _uiActiveConversions;
    _uiDecodeSamplesUs.clear();
    _uiBuildSamplesUs.clear();
    _uiRasterSamplesUs.clear();

    final diagnostics = VncPipelineDiagnostics(
      worker: workerMetrics,
      ui: uiMetrics,
    );
    _latestDiagnostics = diagnostics;

    if (workerMetrics.updateMessages > 0 ||
        workerMetrics.snapshotsPublished > 0 ||
        uiMetrics.framesReceived > 0 ||
        uiMetrics.framesAccepted > 0) {
      onDiagnostic?.call(diagnostics.toSummaryString());
    }
  }

  void _resetUiDiagnosticsWindow() {
    _uiWindowStartUs = _uiWindowWatch.elapsedMicroseconds;
    _uiFramesReceived = 0;
    _uiFramesAccepted = 0;
    _uiFramesDiscarded = 0;
    _uiFramesFailed = 0;
    _uiPaintCommits = 0;
    _uiUniqueRemoteImagesPainted = 0;
    _uiActiveConversions = 0;
    _uiMaxActiveConversions = 0;
    _uiPendingFrameSlots = 0;
    _uiDecodeSamplesUs.clear();
    _uiBuildSamplesUs.clear();
    _uiRasterSamplesUs.clear();
    _latestDiagnostics = null;
  }

  static int _percentileUs(List<int> samples, double quantile) {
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

  void _onSubmitCredentials(
    VncSessionSubmitCredentials event,
    Emitter<VncSessionState> emit,
  ) {
    if (state.status != VncSessionStatus.authRequired) {
      return;
    }
    final client = _client;
    if (client == null) {
      return;
    }
    final updatedConfig = state.config == null
        ? null
        : _copyConfig(state.config!, credentials: event.credentials);
    emit(
      state.copyWith(
        status: VncSessionStatus.connecting,
        config: updatedConfig,
        clearAuth: true,
        clearError: true,
      ),
    );
    client.submitCredentials(event.credentials);
  }

  void _onCancelAuth(
    VncSessionCancelAuth event,
    Emitter<VncSessionState> emit,
  ) {
    if (state.status != VncSessionStatus.authRequired) {
      return;
    }
    _client?.cancelCredentials();
  }

  Future<void> _onDisconnect(
    VncSessionDisconnect event,
    Emitter<VncSessionState> emit,
  ) async {
    if (_isClosing || isClosed) {
      return;
    }
    final generation = ++_sessionGeneration;
    _currentSurfaceEpoch = 0;
    _latestFrame = null;
    _inTransitToCanvasToken = null;
    _didAutoSelectPrimary = false;
    await _teardownClient();
    if (_isClosing || isClosed || generation != _sessionGeneration) {
      return;
    }
    emit(
      state.copyWith(
        status: VncSessionStatus.disconnected,
        sessionGeneration: generation,
        surfaceEpoch: 0,
        screens: const [],
        clearActiveRegion: true,
        serverSideDisplaySwitch: false,
        clearActiveDisplayId: true,
        isSwitchingDisplay: false,
        clearAuth: true,
        clearError: true,
        clearDisconnectReason: true,
      ),
    );
  }

  void _onSendPointer(
    VncSessionSendPointer event,
    Emitter<VncSessionState> emit,
  ) {
    sendPointer(event.x, event.y, event.buttonMask);
  }

  void _onSendKey(VncSessionSendKey event, Emitter<VncSessionState> emit) {
    sendKey(event.keysym, down: event.down);
  }

  void _onSendClipboard(
    VncSessionSendClipboard event,
    Emitter<VncSessionState> emit,
  ) {
    if (state.status != VncSessionStatus.connected) {
      return;
    }
    _client?.sendClipboardText(event.text);
  }

  void _onToggleViewOnly(
    VncSessionToggleViewOnly event,
    Emitter<VncSessionState> emit,
  ) {
    final nextViewOnly = !state.viewOnly;
    final updatedConfig = state.config == null
        ? null
        : _copyConfig(state.config!, viewOnly: nextViewOnly);
    _client?.setViewOnly(nextViewOnly);
    emit(state.copyWith(viewOnly: nextViewOnly, config: updatedConfig));
  }

  void _onRequestRefresh(
    VncSessionRequestRefresh event,
    Emitter<VncSessionState> emit,
  ) {
    if (state.status != VncSessionStatus.connected) {
      return;
    }
    _client?.requestFullRefresh();
  }

  void _onSelectDisplay(
    VncSessionSelectDisplay event,
    Emitter<VncSessionState> emit,
  ) {
    final region = event.region;
    if (state.serverSideDisplaySwitch) {
      _didAutoSelectPrimary = true;
      _client?.selectDisplay(region?.id);
      emit(state.copyWith(clearActiveRegion: true, isSwitchingDisplay: true));
      return;
    }
    if (region == null) {
      emit(state.copyWith(clearActiveRegion: true));
      _client?.setActiveRegion(null);
      return;
    }
    if (region.width <= 0 || region.height <= 0) {
      return;
    }
    final VncScreenInfo clamped;
    if (state.width > 0 && state.height > 0) {
      final x0 = region.x.clamp(0, state.width);
      final y0 = region.y.clamp(0, state.height);
      final x1 = (region.x + region.width).clamp(0, state.width);
      final y1 = (region.y + region.height).clamp(0, state.height);
      final clampedW = x1 - x0;
      final clampedH = y1 - y0;
      if (clampedW <= 0 || clampedH <= 0) {
        return;
      }
      clamped = VncScreenInfo(
        id: region.id,
        x: x0,
        y: y0,
        width: clampedW,
        height: clampedH,
        flags: region.flags,
      );
    } else {
      clamped = region;
    }
    emit(state.copyWith(activeRegion: clamped));
    _client?.setActiveRegion(clamped);
  }

  void _onClientEventReceived(
    _VncClientEventReceived event,
    Emitter<VncSessionState> emit,
  ) {
    if (event.generation != _sessionGeneration) {
      return;
    }
    switch (event.clientEvent) {
      case VncConnectingEvent():
        if (state.status != VncSessionStatus.connected &&
            state.status != VncSessionStatus.authRequired) {
          emit(
            state.copyWith(
              status: VncSessionStatus.connecting,
              clearError: true,
              clearDisconnectReason: true,
            ),
          );
        }
      case VncAuthRequiredEvent(:final securityType, :final requiresUsername):
        emit(
          state.copyWith(
            status: VncSessionStatus.authRequired,
            authSecurityType: securityType,
            authRequiresUsername: requiresUsername,
            clearError: true,
          ),
        );
      case VncConnectedEvent(:final desktopInfo, :final surfaceEpoch):
        final effectiveEpoch = surfaceEpoch > 0
            ? surfaceEpoch
            : (state.surfaceEpoch > 0 ? state.surfaceEpoch : 1);
        emit(
          state.copyWith(
            status: VncSessionStatus.connected,
            sessionGeneration: event.generation,
            surfaceEpoch: effectiveEpoch,
            desktopInfo: desktopInfo,
            width: desktopInfo.width,
            height: desktopInfo.height,
            serverSideDisplaySwitch: desktopInfo.isApple889,
            clearAuth: true,
            clearError: true,
            clearDisconnectReason: true,
          ),
        );
      case VncFrameEvent(:final frame):
        _latestFrame = frame;
        if (!_framesController.isClosed) {
          _framesController.add(frame);
        }
      case VncResizedEvent(
        :final width,
        :final height,
        :final screens,
        :final hasScreens,
        :final hasCurrentDisplayId,
        :final currentDisplayId,
        :final surfaceEpoch,
      ):
        final nextEpoch = surfaceEpoch > 0
            ? surfaceEpoch
            : (state.surfaceEpoch + 1);
        if (_latestFrame != null &&
            ((_latestFrame!.surfaceEpoch > 0 &&
                    _latestFrame!.surfaceEpoch != nextEpoch) ||
                _latestFrame!.width != width ||
                _latestFrame!.height != height)) {
          _latestFrame = null;
        }
        final effectiveScreens = hasScreens ? screens : state.screens;
        if (state.serverSideDisplaySwitch) {
          final shouldAutoSelectPrimary =
              autoSelectPrimaryDisplay &&
              !_didAutoSelectPrimary &&
              hasScreens &&
              effectiveScreens.length > 1 &&
              hasCurrentDisplayId &&
              currentDisplayId == null;
          if (shouldAutoSelectPrimary) {
            _didAutoSelectPrimary = true;
            final primary = effectiveScreens.firstWhere(
              (s) => (s.flags & 0x01) != 0,
              orElse: () => effectiveScreens.first,
            );
            onDiagnostic?.call(
              'Auto-selecting primary macOS display #${primary.id} '
              '(${primary.width}x${primary.height})',
            );
            _client?.selectDisplay(primary.id);
          }
          emit(
            state.copyWith(
              surfaceEpoch: nextEpoch,
              width: width,
              height: height,
              screens: effectiveScreens,
              clearActiveRegion: true,
              activeDisplayId: hasCurrentDisplayId
                  ? currentDisplayId
                  : state.activeDisplayId,
              clearActiveDisplayId:
                  hasCurrentDisplayId && currentDisplayId == null,
              isSwitchingDisplay: shouldAutoSelectPrimary
                  ? true
                  : (hasCurrentDisplayId ? false : state.isSwitchingDisplay),
            ),
          );
        } else {
          VncScreenInfo? nextActiveRegion = state.activeRegion;
          var clearActiveRegion = false;
          if (nextActiveRegion != null) {
            VncScreenInfo? matched;
            if (hasScreens && effectiveScreens.isNotEmpty) {
              for (final screen in effectiveScreens) {
                if (screen.id == nextActiveRegion.id) {
                  matched = screen;
                  break;
                }
              }
            }
            if (matched != null) {
              nextActiveRegion = matched;
            } else if (nextActiveRegion.x < 0 ||
                nextActiveRegion.y < 0 ||
                nextActiveRegion.x + nextActiveRegion.width > width ||
                nextActiveRegion.y + nextActiveRegion.height > height) {
              clearActiveRegion = true;
              nextActiveRegion = null;
            }
          }
          emit(
            state.copyWith(
              surfaceEpoch: nextEpoch,
              width: width,
              height: height,
              screens: effectiveScreens,
              activeRegion: nextActiveRegion,
              clearActiveRegion: clearActiveRegion,
              activeDisplayId: hasCurrentDisplayId
                  ? currentDisplayId
                  : state.activeDisplayId,
              clearActiveDisplayId:
                  hasCurrentDisplayId && currentDisplayId == null,
            ),
          );
        }
      case VncDiagnosticEvent(:final message):
        onDiagnostic?.call(message);
      case VncMetricsEvent(:final metrics):
        _handleWorkerMetrics(metrics);
      case VncCursorEvent(:final cursor):
        emit(state.copyWith(cursor: cursor));
      case VncClipboardEvent(:final text):
        emit(
          state.copyWith(
            lastRemoteClipboard: text,
            clipboardSeq: state.clipboardSeq + 1,
          ),
        );
      case VncClipboardSendResultEvent(:final accepted):
        _clipboardSendResults.add(accepted);
      case VncDisconnectedEvent(:final reason):
        _latestFrame = null;
        _inTransitToCanvasToken = null;
        onDiagnostic?.call('Disconnected${reason != null ? ": $reason" : ""}');
        emit(
          state.copyWith(
            status: VncSessionStatus.disconnected,
            isSwitchingDisplay: false,
            clearAuth: true,
            disconnectReason: reason,
            clearDisconnectReason: reason == null,
          ),
        );
      case VncErrorEvent(:final error):
        _latestFrame = null;
        _inTransitToCanvasToken = null;
        onDiagnostic?.call('Error: ${error.message}');
        emit(
          state.copyWith(
            status: VncSessionStatus.error,
            isSwitchingDisplay: false,
            clearAuth: true,
            error: error,
          ),
        );
    }
  }

  VncConnectionConfig _copyConfig(
    VncConnectionConfig base, {
    VncCredentials? credentials,
    bool? viewOnly,
  }) {
    return VncConnectionConfig(
      host: base.host,
      port: base.port,
      authPreference: base.authPreference,
      credentials: credentials ?? base.credentials,
      sshTunnel: base.sshTunnel,
      viewOnly: viewOnly ?? base.viewOnly,
      sharedDesktop: base.sharedDesktop,
      connectTimeout: base.connectTimeout,
      enableAppleExtensions: base.enableAppleExtensions,
      targetFrameRate: base.targetFrameRate,
    );
  }

  Future<void> _teardownClient() async {
    final sub = _subscription;
    final client = _client;
    _subscription = null;
    _client = null;
    try {
      if (sub != null) {
        try {
          await sub.cancel();
        } catch (_) {
          // Ignore cancellation errors from the underlying event stream.
        }
      }
    } finally {
      if (client != null) {
        try {
          await client.disconnect();
        } catch (_) {
          // Ignore disconnect errors during teardown.
        }
      }
    }
  }

  @override
  Future<void> close() async {
    _isClosing = true;
    _sessionGeneration++;
    _latestFrame = null;
    _inTransitToCanvasToken = null;
    try {
      await _teardownClient();
    } finally {
      if (!_framesController.isClosed) {
        await _framesController.close();
      }
      await _clipboardSendResults.close();
      await super.close();
    }
  }
}
