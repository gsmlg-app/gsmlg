import 'dart:convert';
import 'dart:typed_data';

import '../models/vnc_exceptions.dart';
import '../models/vnc_models.dart';
import '../transport/vnc_transport.dart';
import 'apple_rfb.dart';
import 'byte_reader.dart';
import 'framebuffer.dart';

/// Post-handshake RFB/VNC message loop and client-to-server wire writers
/// (RFC 6143 §7.5 & §7.6, plus Apple RFB `003.889` extensions).
class RfbSession {
  RfbSession({
    required VncTransport transport,
    required BufferedByteReader reader,
    required VncFramebuffer framebuffer,
    RfbRectDecoder? decoder,
    this.isApple889 = false,
  }) : _transport = transport,
       _reader = reader,
       _framebuffer = framebuffer,
       _decoder = decoder ?? RfbRectDecoder(isApple889: isApple889);

  /// Maximum accepted client or server cut-text payload length (1 MiB).
  static const int maxCutTextLength = 1024 * 1024;

  static const int _msgFramebufferUpdate = 0;
  static const int _msgSetColourMapEntries = 1;
  static const int _msgBell = 2;
  static const int _msgServerCutText = 3;
  static const int _msgAppleMiscStatus = 0x14;

  static const int _clientMsgFramebufferUpdateRequest = 3;
  static const int _clientMsgKeyEvent = 4;
  static const int _clientMsgPointerEvent = 5;
  static const int _clientMsgClientCutText = 6;

  final VncTransport _transport;
  final BufferedByteReader _reader;
  final VncFramebuffer _framebuffer;
  final RfbRectDecoder _decoder;

  /// Whether this session uses native macOS `RFB 003.889` extensions.
  final bool isApple889;

  VncScreenInfo? _activeRegion;
  bool _appleArmed = false;
  int _framebufferUpdateCount = 0;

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
  void sendKeyEvent(int keysym, {required bool down}) {
    final bytes = Uint8List(8);
    ByteData.sublistView(bytes)
      ..setUint8(0, _clientMsgKeyEvent)
      ..setUint8(1, down ? 1 : 0)
      ..setUint16(2, 0, Endian.big)
      ..setUint32(4, keysym & 0xFFFFFFFF, Endian.big);
    _transport.add(bytes);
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
  }

  /// Sends a `ClientCutText` message (RFC 6143 §7.5.6) encoded as ISO-8859-1
  /// (Latin-1), replacing non-Latin-1 code units with `?` (`0x3F`) and bounding
  /// the payload to [maxCutTextLength] bytes.
  void sendClientCutText(String text) {
    final length = text.length > maxCutTextLength
        ? maxCutTextLength
        : text.length;
    final bytes = Uint8List(8 + length);
    ByteData.sublistView(bytes)
      ..setUint8(0, _clientMsgClientCutText)
      ..setUint8(1, 0)
      ..setUint8(2, 0)
      ..setUint8(3, 0)
      ..setUint32(4, length, Endian.big);
    for (var i = 0; i < length; i++) {
      final codeUnit = text.codeUnitAt(i);
      bytes[8 + i] = codeUnit <= 0xFF ? codeUnit : 0x3F;
    }
    _transport.add(bytes);
  }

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
          await _reader.skip(3);
          final length = await _reader.readUint32();
          if (length > maxCutTextLength) {
            throw VncProtocolException(
              'ServerCutText length $length exceeds limit '
              '($maxCutTextLength bytes)',
            );
          }
          final bytes = await _reader.readBytes(length);
          final text = latin1.decode(bytes, allowInvalid: true);
          onServerCutText?.call(text);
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
    } finally {
      if (!committed) {
        onFramebufferUpdateAborted?.call();
      }
    }
  }
}
