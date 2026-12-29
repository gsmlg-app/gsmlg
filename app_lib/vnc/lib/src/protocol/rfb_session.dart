import 'dart:typed_data';

import '../models/vnc_exceptions.dart';
import '../models/vnc_models.dart';
import '../transport/vnc_transport.dart';
import 'apple_rfb.dart';
import 'byte_reader.dart';
import 'framebuffer.dart';
import 'keysyms.dart';
import 'rfb_clipboard.dart';

/// Post-handshake RFB/VNC message loop and client-to-server wire writers
/// (RFC 6143 §7.5 & §7.6, plus Apple RFB `003.889` extensions).
class RfbSession {
  RfbSession({
    required VncTransport transport,
    required BufferedByteReader reader,
    required VncFramebuffer framebuffer,
    RfbRectDecoder? decoder,
    this.isApple889 = false,
    this.yieldBudgetUs = defaultYieldBudgetUs,
  }) : _transport = transport,
       _reader = reader,
       _clipboard = RfbClipboard(transport.add),
       _framebuffer = framebuffer,
       _decoder = decoder ?? RfbRectDecoder(isApple889: isApple889);

  /// Maximum accepted client or server cut-text payload length (1 MiB).
  static const int maxCutTextLength = RfbClipboard.maxTextLength;

  /// Cumulative decode/blit CPU budget (microseconds) before yielding once to
  /// the isolate event loop so queued input (`key`/`pointer`) and frame ACKs
  /// are serviced promptly during heavy framebuffer bursts.
  static const int defaultYieldBudgetUs = 4000;

  static const int _msgFramebufferUpdate = 0;
  static const int _msgSetColourMapEntries = 1;
  static const int _msgBell = 2;
  static const int _msgServerCutText = 3;
  static const int _msgAppleMiscStatus = 0x14;

  static const int _clientMsgFramebufferUpdateRequest = 3;
  static const int _clientMsgKeyEvent = 4;
  static const int _clientMsgPointerEvent = 5;

  final VncTransport _transport;
  final BufferedByteReader _reader;
  final RfbClipboard _clipboard;
  final VncFramebuffer _framebuffer;
  final RfbRectDecoder _decoder;

  /// Whether this session uses native macOS `RFB 003.889` extensions.
  final bool isApple889;

  /// Cumulative decode/blit CPU microseconds before yielding to the event loop.
  final int yieldBudgetUs;

  VncScreenInfo? _activeRegion;
  bool _appleArmed = false;
  final _pressedKeysyms = <int>{};
  ({int x, int y})? _pressedPointer;
  ({int x, int y})? _appleScrollPosition;

  /// Releases input that reached the server before the worker blocks input.
  void releaseInput() {
    for (final keysym in _pressedKeysyms.toList().reversed) {
      sendKeyEvent(keysym, down: false);
    }
    if (_pressedPointer case final pointer?) {
      sendPointerEvent(pointer.x, pointer.y, 0);
    }
    if (_appleScrollPosition case final position?) {
      sendScrollEvent(
        x: position.x,
        y: position.y,
        deltaX: 0,
        deltaY: 0,
        scrollPhase: AppleRfbScrollPhase.cancelled,
      );
    }
    _genericScrollRemainderX = 0;
    _genericScrollRemainderY = 0;
  }

  int _framebufferUpdateCount = 0;
  int _lastYieldDecoderWorkUs = 0;

  /// Currently selected sub-region for scoped framebuffer updates, or `null`
  /// when requesting the full framebuffer.
  VncScreenInfo? get activeRegion => _activeRegion;

  /// Cumulative RFB `FramebufferUpdate` messages decoded in this session.
  int get framebufferUpdateCount => _framebufferUpdateCount;

  /// Rectangle decoder used by this session (exposes cumulative decode metrics).
  RfbRectDecoder get decoder => _decoder;

  VncScreenInfo? _clampRegion(VncScreenInfo region) {
    final fbW = _framebuffer.width;
    final fbH = _framebuffer.height;
    if (fbW <= 0 || fbH <= 0 || region.width <= 0 || region.height <= 0) {
      return null;
    }
    final x0 = region.x.clamp(0, fbW);
    final y0 = region.y.clamp(0, fbH);
    final x1 = (region.x + region.width).clamp(0, fbW);
    final y1 = (region.y + region.height).clamp(0, fbH);
    final clampedW = x1 - x0;
    final clampedH = y1 - y0;
    if (clampedW <= 0 || clampedH <= 0) {
      return null;
    }
    return VncScreenInfo(
      id: region.id,
      x: x0,
      y: y0,
      width: clampedW,
      height: clampedH,
      flags: region.flags,
    );
  }

  /// Sets the active framebuffer update region (`null` for full framebuffer)
  /// and immediately requests a non-incremental refresh for the new region.
  void setActiveRegion(VncScreenInfo? region) {
    if (region == null) {
      _activeRegion = null;
      requestFramebufferUpdate(incremental: false);
      return;
    }
    _activeRegion = _clampRegion(region);
    requestFramebufferUpdate(incremental: false);
  }

  /// Sends macOS `SetDisplay` (`0x0d`) to select a physical display by
  /// [displayId], or `null` for All Displays, immediately followed by a
  /// non-incremental `FramebufferUpdateRequest`.
  ///
  /// On macOS 26 Screen Sharing, queuing the non-incremental refresh directly
  /// behind `SetDisplay` (using the current framebuffer bounds) ensures a quiet
  /// target display still sends a full repaint after the answering
  /// `AppleDisplayLayout` clears the framebuffer. No-op outside Apple `003.889`
  /// sessions.
  void selectAppleDisplay(int? displayId) {
    if (!isApple889) {
      return;
    }
    _transport.add(AppleRfbMessages.setDisplay(displayId));
    requestFramebufferUpdate(incremental: false);
  }

  /// Sends macOS `AutoFrameBufferUpdate` (`0x09`) for the current framebuffer
  /// dimensions.
  ///
  /// Standard Screen Sharing arms `intervalUs = 0` (matching Apple's viewer) so
  /// strips of a single capture arrive back-to-back without tearing. No-op
  /// outside Apple `003.889` sessions.
  void armAppleAutoUpdate({int intervalUs = 0}) {
    if (!isApple889) {
      return;
    }
    _appleArmed = true;
    _transport.add(
      AppleRfbMessages.autoFramebufferUpdate(
        intervalUs: intervalUs,
        width: _framebuffer.width,
        height: _framebuffer.height,
      ),
    );
  }

  /// Sends a `FramebufferUpdateRequest` (RFC 6143 §7.5.3).
  void requestFramebufferUpdate({
    required bool incremental,
    int? x,
    int? y,
    int? width,
    int? height,
  }) {
    final region = _activeRegion == null ? null : _clampRegion(_activeRegion!);
    final defaultX = region?.x ?? 0;
    final defaultY = region?.y ?? 0;
    final defaultWidth = region?.width ?? _framebuffer.width;
    final defaultHeight = region?.height ?? _framebuffer.height;

    final reqX = (x ?? defaultX).clamp(0, 0xFFFF);
    final reqY = (y ?? defaultY).clamp(0, 0xFFFF);
    final reqWidth = (width ?? defaultWidth).clamp(0, 0xFFFF);
    final reqHeight = (height ?? defaultHeight).clamp(0, 0xFFFF);

    final bytes = Uint8List(10);
    ByteData.sublistView(bytes)
      ..setUint8(0, _clientMsgFramebufferUpdateRequest)
      ..setUint8(1, incremental ? 1 : 0)
      ..setUint16(2, reqX, Endian.big)
      ..setUint16(4, reqY, Endian.big)
      ..setUint16(6, reqWidth, Endian.big)
      ..setUint16(8, reqHeight, Endian.big);
    _transport.add(bytes);
  }

  /// Sends a `KeyEvent` (RFC 6143 §7.5.4).
  ///
  /// On macOS `RFB 003.889`:
  /// - `ScreensharingAgent` maps `Alt_L`/`Alt_R` (`0xFFE9`/`0xFFEA`) to Command
  ///   and `Meta_L`/`Meta_R` (`0xFFE7`/`0xFFE8`) to Option, so standard X11 Alt
  ///   keysyms are translated to Meta.
  /// - Vendor keysyms (`0x1008FD00`–`0x1008FD03`, Launchpad / Show Desktop /
  ///   Mission Control / App Exposé) are dispatched by `PostKeyEvent` without
  ///   checking `downFlag`, so key-up (`down: false`) is suppressed to prevent
  ///   double-toggling.
  void sendKeyEvent(int keysym, {required bool down}) {
    if (isApple889 && !down && AppleRfbKeysym.isVendorKeysym(keysym)) {
      return;
    }
    final effectiveKeysym = isApple889
        ? switch (keysym) {
            X11Keysym.altL => X11Keysym.metaL,
            X11Keysym.altR => X11Keysym.metaR,
            _ => keysym,
          }
        : keysym;
    final bytes = Uint8List(8);
    ByteData.sublistView(bytes)
      ..setUint8(0, _clientMsgKeyEvent)
      ..setUint8(1, down ? 1 : 0)
      ..setUint16(2, 0, Endian.big)
      ..setUint32(4, effectiveKeysym & 0xFFFFFFFF, Endian.big);
    _transport.add(bytes);
    if (down) {
      if (!isApple889 || !AppleRfbKeysym.isVendorKeysym(keysym)) {
        _pressedKeysyms.add(keysym);
      }
    } else {
      _pressedKeysyms.remove(keysym);
    }
  }

  /// Sends a `PointerEvent` (RFC 6143 §7.5.5), clamping coordinates to the
  /// current framebuffer dimensions.
  ///
  /// On macOS `RFB 003.889`, bits 1 (`0x02`) and 2 (`0x04`) of [buttonMask] are
  /// swapped because macOS interprets the mask as `CGMouseButton` numbers
  /// (left, right, center).
  void sendPointerEvent(int x, int y, int buttonMask) {
    final maxX = _framebuffer.width > 0 ? _framebuffer.width - 1 : 0;
    final maxY = _framebuffer.height > 0 ? _framebuffer.height - 1 : 0;
    final clampedX = x.clamp(0, maxX);
    final clampedY = y.clamp(0, maxY);

    final int effectiveMask;
    if (isApple889) {
      final m = buttonMask & 0xFF;
      final b1 = (m >> 1) & 1;
      final b2 = (m >> 2) & 1;
      effectiveMask = (m & ~0x06) | (b1 << 2) | (b2 << 1);
    } else {
      effectiveMask = buttonMask & 0xFF;
    }

    final bytes = Uint8List(6);
    ByteData.sublistView(bytes)
      ..setUint8(0, _clientMsgPointerEvent)
      ..setUint8(1, effectiveMask)
      ..setUint16(2, clampedX, Endian.big)
      ..setUint16(4, clampedY, Endian.big);
    _transport.add(bytes);
    _pressedPointer = effectiveMask == 0 ? null : (x: clampedX, y: clampedY);
  }

  static const double _genericScrollStepPx = 24.0;
  static const int _maxGenericScrollClicksPerEvent = 8;
  double _genericScrollRemainderX = 0.0;
  double _genericScrollRemainderY = 0.0;

  /// Sends a high-resolution scroll event at remote coordinates ([x], [y]).
  ///
  /// Positive [deltaY] scrolls up (content moves down); negative [deltaY]
  /// scrolls down (content moves up). Positive [deltaX] scrolls left (content
  /// moves right); negative [deltaX] scrolls right (content moves left).
  ///
  /// On macOS `RFB 003.889`, emits Apple's native `EventMessage2` (`0x17`,
  /// subtype `11`) carrying pixel-smooth vertical/horizontal deltas and scroll
  /// phases. On generic RFB servers, converts deltas proportionally into RFB
  /// button 4/5/6/7 `PointerEvent` pulses (accumulating fractional deltas for
  /// continuous gestures).
  void sendScrollEvent({
    required int x,
    required int y,
    required double deltaX,
    required double deltaY,
    bool isContinuous = true,
    int scrollPhase = AppleRfbScrollPhase.none,
    int baseButtons = 0,
  }) {
    final maxX = _framebuffer.width > 0 ? _framebuffer.width - 1 : 0;
    final maxY = _framebuffer.height > 0 ? _framebuffer.height - 1 : 0;
    final clampedX = x.clamp(0, maxX);
    final clampedY = y.clamp(0, maxY);

    if (isApple889) {
      if (deltaX == 0 &&
          deltaY == 0 &&
          scrollPhase == AppleRfbScrollPhase.none) {
        return;
      }
      _transport.add(
        AppleRfbMessages.scrollWheel(
          x: clampedX,
          y: clampedY,
          deltaX: deltaX,
          deltaY: deltaY,
          // Keep pixel-smooth delivery active on macOS for both trackpad and
          // mouse wheel while ensuring discrete wheel ticks carry a non-zero
          // line delta for legacy line-based apps.
          isContinuous: true,
          ensureNonZeroLineDelta: !isContinuous,
          scrollPhase: scrollPhase,
        ),
      );
      switch (scrollPhase) {
        case AppleRfbScrollPhase.began:
        case AppleRfbScrollPhase.changed:
          _appleScrollPosition = (x: clampedX, y: clampedY);
        case AppleRfbScrollPhase.ended:
        case AppleRfbScrollPhase.cancelled:
          _appleScrollPosition = null;
      }
      return;
    }

    if (scrollPhase == AppleRfbScrollPhase.began ||
        scrollPhase == AppleRfbScrollPhase.ended ||
        scrollPhase == AppleRfbScrollPhase.cancelled) {
      _genericScrollRemainderX = 0.0;
      _genericScrollRemainderY = 0.0;
    }

    void emitAxis(
      double delta,
      bool isVertical,
      int positiveBit,
      int negativeBit,
    ) {
      if (delta == 0) return;
      final int steps;
      if (isContinuous) {
        final next =
            (isVertical ? _genericScrollRemainderY : _genericScrollRemainderX) +
            delta;
        final rawSteps = (next / _genericScrollStepPx).truncate();
        steps = rawSteps.clamp(
          -_maxGenericScrollClicksPerEvent,
          _maxGenericScrollClicksPerEvent,
        );
        final remainder = next - rawSteps * _genericScrollStepPx;
        if (isVertical) {
          _genericScrollRemainderY = remainder;
        } else {
          _genericScrollRemainderX = remainder;
        }
      } else {
        final rounded = (delta / _genericScrollStepPx).round();
        final nonZero = rounded == 0 ? (delta > 0 ? 1 : -1) : rounded;
        steps = nonZero.clamp(
          -_maxGenericScrollClicksPerEvent,
          _maxGenericScrollClicksPerEvent,
        );
      }
      if (steps == 0) return;
      final bit = steps > 0 ? positiveBit : negativeBit;
      final count = steps.abs();
      for (var i = 0; i < count; i++) {
        sendPointerEvent(clampedX, clampedY, baseButtons | bit);
        sendPointerEvent(clampedX, clampedY, baseButtons);
      }
    }

    emitAxis(deltaY, true, 1 << 3, 1 << 4);
    emitAxis(deltaX, false, 1 << 5, 1 << 6);
  }

  /// Sends clipboard text using the negotiated wire format.
  bool sendClientCutText(String text) => _clipboard.sendText(text);

  /// Runs the RFB server-to-client message loop until [shouldStop] returns
  /// `true` or the connection closes/errors.
  Future<void> runMessageLoop({
    void Function()? onFramebufferUpdateBegin,
    void Function({required bool pixelsUpdated})? onFramebufferUpdateEnd,
    void Function()? onFramebufferUpdateAborted,
    void Function()? onSurfaceReset,
    void Function()? onFrameUpdated,
    void Function(
      int width,
      int height,
      List<VncScreenInfo> screens, {
      bool hasScreens,
      bool hasCurrentDisplayId,
      int? currentDisplayId,
    })?
    onDesktopResized,
    void Function(VncCursorData cursor)? onCursorUpdated,
    void Function(String text)? onServerCutText,
    void Function()? onBell,
    bool Function()? shouldStop,
  }) async {
    requestFramebufferUpdate(incremental: false);

    while (!(shouldStop?.call() ?? false)) {
      final messageType = await _reader.readUint8();
      if (shouldStop?.call() ?? false) {
        break;
      }

      switch (messageType) {
        case _msgFramebufferUpdate:
          await _handleFramebufferUpdate(
            onFramebufferUpdateBegin: onFramebufferUpdateBegin,
            onFramebufferUpdateEnd: onFramebufferUpdateEnd,
            onFramebufferUpdateAborted: onFramebufferUpdateAborted,
            onSurfaceReset: onSurfaceReset,
            onFrameUpdated: onFrameUpdated,
            onDesktopResized: onDesktopResized,
            onCursorUpdated: onCursorUpdated,
            shouldStop: shouldStop,
          );
        case _msgSetColourMapEntries:
          await _reader.skip(1);
          await _reader.readUint16(); // firstColour
          final numColours = await _reader.readUint16();
          await _reader.skip(numColours * 6);
        case _msgBell:
          onBell?.call();
        case _msgServerCutText:
          final text = await _clipboard.readServerText(_reader);
          if (text != null) onServerCutText?.call(text);
        case _msgAppleMiscStatus when isApple889:
          await _reader.skip(1); // padding
          final length = await _reader.readUint16();
          await _reader.skip(length);
        default:
          throw VncProtocolException(
            'Unknown RFB server message type: $messageType',
          );
      }
    }
  }

  Future<void> _handleFramebufferUpdate({
    void Function()? onFramebufferUpdateBegin,
    void Function({required bool pixelsUpdated})? onFramebufferUpdateEnd,
    void Function()? onFramebufferUpdateAborted,
    void Function()? onSurfaceReset,
    void Function()? onFrameUpdated,
    void Function(
      int width,
      int height,
      List<VncScreenInfo> screens, {
      bool hasScreens,
      bool hasCurrentDisplayId,
      int? currentDisplayId,
    })?
    onDesktopResized,
    void Function(VncCursorData cursor)? onCursorUpdated,
    bool Function()? shouldStop,
  }) async {
    // Enter applying gate synchronously before the first await so timers or
    // ACKs arriving between rectangle awaits never export a half-updated
    // framebuffer.
    onFramebufferUpdateBegin?.call();
    var committed = false;
    try {
      await _reader.skip(1); // padding
      final numRects = await _reader.readUint16();

      var anyPixels = false;
      var anyResize = false;
      var anyAppleLayout = false;
      var hasCurrentDisplayId = false;
      int? currentDisplayId;
      VncCursorData? latestCursor;
      List<VncScreenInfo>? latestScreens;

      for (var i = 0; i < numRects; i++) {
        final rx = await _reader.readUint16();
        final ry = await _reader.readUint16();
        final rw = await _reader.readUint16();
        final rh = await _reader.readUint16();
        final encoding = await _reader.readInt32();

        final result = await _decoder.decodeRectangle(
          reader: _reader,
          framebuffer: _framebuffer,
          x: rx,
          y: ry,
          width: rw,
          height: rh,
          encoding: encoding,
        );
        if (result.isLastRect) {
          break;
        }
        if (result.resized) {
          anyResize = true;
        }
        if (result.screens != null) {
          latestScreens = result.screens;
        }
        if (result.hasCurrentDisplayId) {
          anyAppleLayout = true;
          hasCurrentDisplayId = true;
          currentDisplayId = result.currentDisplayId;
        }
        if (result.cursor != null) {
          latestCursor = result.cursor;
        }
        if (result.pixelsUpdated) {
          anyPixels = true;
        }
        if (yieldBudgetUs > 0 &&
            i + 1 < numRects &&
            (_decoder.zrleInflateDurationUs +
                    _decoder.pixelCompositeDurationUs -
                    _lastYieldDecoderWorkUs) >=
                yieldBudgetUs) {
          _lastYieldDecoderWorkUs =
              _decoder.zrleInflateDurationUs +
              _decoder.pixelCompositeDurationUs;
          await Future<void>.delayed(Duration.zero);
          if (shouldStop?.call() ?? false) {
            return;
          }
        }
      }

      if (shouldStop?.call() ?? false) {
        return;
      }

      _framebufferUpdateCount++;

      if (anyResize || latestScreens != null) {
        if (anyAppleLayout) {
          _activeRegion = null;
        } else {
          final active = _activeRegion;
          if (active != null) {
            VncScreenInfo? matched;
            if (latestScreens != null) {
              for (final screen in latestScreens) {
                if (screen.id == active.id) {
                  matched = screen;
                  break;
                }
              }
            }
            if (matched != null) {
              _activeRegion = _clampRegion(matched);
            } else if (active.x < 0 ||
                active.y < 0 ||
                active.x + active.width > _framebuffer.width ||
                active.y + active.height > _framebuffer.height) {
              _activeRegion = null;
            }
          }
        }
        if (anyResize) {
          onSurfaceReset?.call();
        }
        onDesktopResized?.call(
          _framebuffer.width,
          _framebuffer.height,
          latestScreens ?? const <VncScreenInfo>[],
          hasScreens: latestScreens != null,
          hasCurrentDisplayId: hasCurrentDisplayId,
          currentDisplayId: currentDisplayId,
        );
      }
      if (latestCursor != null) {
        onCursorUpdated?.call(latestCursor);
      }
      if (anyPixels) {
        onFrameUpdated?.call();
      }
      committed = true;
      onFramebufferUpdateEnd?.call(pixelsUpdated: anyPixels);

      if (!(shouldStop?.call() ?? false)) {
        if (isApple889) {
          if (anyAppleLayout) {
            armAppleAutoUpdate();
            requestFramebufferUpdate(incremental: false);
          } else if (anyResize) {
            requestFramebufferUpdate(incremental: false);
          } else if (!_appleArmed) {
            requestFramebufferUpdate(incremental: true);
          }
        } else {
          requestFramebufferUpdate(incremental: !anyResize);
        }
      }
      if (yieldBudgetUs > 0 &&
          !(shouldStop?.call() ?? false) &&
          (_decoder.zrleInflateDurationUs +
                  _decoder.pixelCompositeDurationUs -
                  _lastYieldDecoderWorkUs) >=
              yieldBudgetUs) {
        _lastYieldDecoderWorkUs =
            _decoder.zrleInflateDurationUs + _decoder.pixelCompositeDurationUs;
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      if (!committed) {
        onFramebufferUpdateAborted?.call();
      }
    }
  }
}
