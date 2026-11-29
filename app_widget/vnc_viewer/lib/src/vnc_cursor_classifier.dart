import 'dart:math' as math;

import 'package:app_vnc/app_vnc.dart';

/// Scale-invariant geometric classifier for remote VNC cursor bitmaps.
///
/// Used on touch platforms (iPadOS / iOS / Android) to detect when the remote
/// macOS/X11/Windows host switches to an I-Beam text-insertion cursor after a
/// tap, enabling automatic soft-keyboard presentation without protocol-side
/// accessibility hooks.
abstract final class VncCursorClassifier {
  static const int _alphaThreshold = 128;
  static const int _maxCursorDim = 256;

  /// Returns `true` when [cursor] matches the geometric signature of a
  /// standard vertical or horizontal (CJK vertical layout) I-Beam text cursor.
  static bool isTextInputCursor(VncCursorData? cursor) {
    if (cursor == null) return false;
    final w = cursor.width;
    final h = cursor.height;
    if (w < 5 || h < 5 || w > _maxCursorDim || h > _maxCursorDim) {
      return false;
    }
    final rgba = cursor.rgbaPixels;
    if (rgba.length < w * h * 4) return false;

    var minX = w;
    var maxX = -1;
    var minY = h;
    var maxY = -1;

    for (var y = 0; y < h; y++) {
      final rowBase = y * w * 4;
      for (var x = 0; x < w; x++) {
        if (rgba[rowBase + x * 4 + 3] >= _alphaThreshold) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }

    if (minX > maxX || minY > maxY) return false;

    final bw = maxX - minX + 1;
    final bh = maxY - minY + 1;

    // Hotspot must lie inside the central region of the opaque cursor shape.
    final relHotX = (cursor.hotspotX - minX) / bw;
    final relHotY = (cursor.hotspotY - minY) / bh;
    if (relHotX < 0.25 || relHotX > 0.75 || relHotY < 0.20 || relHotY > 0.80) {
      return false;
    }

    return _matchesVerticalIBeam(rgba, w, minX, maxX, minY, maxY) ||
        _matchesHorizontalIBeam(rgba, w, minX, maxX, minY, maxY);
  }

  static bool _matchesVerticalIBeam(
    List<int> rgba,
    int stride,
    int minX,
    int maxX,
    int minY,
    int maxY,
  ) {
    final bw = maxX - minX + 1;
    final bh = maxY - minY + 1;
    if (bw < 3 || bh < 7) return false;
    if (bh / bw < 1.35) return false;

    final rowWidths = List<int>.filled(bh, 0);
    final rowCenters = List<double>.filled(bh, 0.0);
    for (var dy = 0; dy < bh; dy++) {
      final rowBase = (minY + dy) * stride * 4;
      var rMin = maxX + 1;
      var rMax = minX - 1;
      for (var x = minX; x <= maxX; x++) {
        if (rgba[rowBase + x * 4 + 3] >= _alphaThreshold) {
          if (x < rMin) rMin = x;
          if (x > rMax) rMax = x;
        }
      }
      if (rMax >= rMin) {
        rowWidths[dy] = rMax - rMin + 1;
        rowCenters[dy] = (rMin + rMax) / 2.0;
      }
    }

    // Middle third must be a continuous, narrow, horizontally centered stem.
    final midStart = bh ~/ 3;
    final midEnd = (2 * bh) ~/ 3;
    var minMidW = bw + 1;
    var maxMidW = 0;
    var midCenterSum = 0.0;
    var midCount = 0;
    for (var dy = midStart; dy <= midEnd; dy++) {
      final rw = rowWidths[dy];
      if (rw < minMidW) minMidW = rw;
      if (rw > maxMidW) maxMidW = rw;
      midCenterSum += rowCenters[dy];
      midCount++;
    }
    if (minMidW < 1 || maxMidW <= 0 || maxMidW > bw * 0.55) {
      return false;
    }

    final bboxCenterX = (minX + maxX) / 2.0;
    final avgMidCenterX = midCenterSum / midCount;
    if ((avgMidCenterX - bboxCenterX).abs() > bw * 0.18) {
      return false;
    }

    // Top and bottom bands must have serifs substantially wider than the stem.
    final band = math.max(1, bh ~/ 5);
    var topMaxW = 0;
    for (var dy = 0; dy <= band && dy < bh; dy++) {
      if (rowWidths[dy] > topMaxW) topMaxW = rowWidths[dy];
    }
    var botMaxW = 0;
    for (var dy = math.max(0, bh - 1 - band); dy < bh; dy++) {
      if (rowWidths[dy] > botMaxW) botMaxW = rowWidths[dy];
    }
    if (math.min(topMaxW, botMaxW) < maxMidW * 1.45) {
      return false;
    }

    // Strong horizontal symmetry around the vertical stem.
    var symMatch = 0;
    var symTotal = 0;
    final halfW = bw ~/ 2;
    for (var y = minY; y <= maxY; y++) {
      final rowBase = y * stride * 4;
      for (var dx = 0; dx < halfW; dx++) {
        final left = rgba[rowBase + (minX + dx) * 4 + 3] >= _alphaThreshold;
        final right = rgba[rowBase + (maxX - dx) * 4 + 3] >= _alphaThreshold;
        if (left || right) {
          symTotal++;
          if (left == right) symMatch++;
        }
      }
    }
    return symTotal > 0 && (symMatch / symTotal) >= 0.78;
  }

  static bool _matchesHorizontalIBeam(
    List<int> rgba,
    int stride,
    int minX,
    int maxX,
    int minY,
    int maxY,
  ) {
    final bw = maxX - minX + 1;
    final bh = maxY - minY + 1;
    if (bh < 3 || bw < 7) return false;
    if (bw / bh < 1.35) return false;

    final colHeights = List<int>.filled(bw, 0);
    final colCenters = List<double>.filled(bw, 0.0);
    for (var dx = 0; dx < bw; dx++) {
      final x = minX + dx;
      var cMin = maxY + 1;
      var cMax = minY - 1;
      for (var y = minY; y <= maxY; y++) {
        if (rgba[(y * stride + x) * 4 + 3] >= _alphaThreshold) {
          if (y < cMin) cMin = y;
          if (y > cMax) cMax = y;
        }
      }
      if (cMax >= cMin) {
        colHeights[dx] = cMax - cMin + 1;
        colCenters[dx] = (cMin + cMax) / 2.0;
      }
    }

    final midStart = bw ~/ 3;
    final midEnd = (2 * bw) ~/ 3;
    var minMidH = bh + 1;
    var maxMidH = 0;
    var midCenterSum = 0.0;
    var midCount = 0;
    for (var dx = midStart; dx <= midEnd; dx++) {
      final ch = colHeights[dx];
      if (ch < minMidH) minMidH = ch;
      if (ch > maxMidH) maxMidH = ch;
      midCenterSum += colCenters[dx];
      midCount++;
    }
    if (minMidH < 1 || maxMidH <= 0 || maxMidH > bh * 0.55) {
      return false;
    }

    final bboxCenterY = (minY + maxY) / 2.0;
    final avgMidCenterY = midCenterSum / midCount;
    if ((avgMidCenterY - bboxCenterY).abs() > bh * 0.18) {
      return false;
    }

    final band = math.max(1, bw ~/ 5);
    var leftMaxH = 0;
    for (var dx = 0; dx <= band && dx < bw; dx++) {
      if (colHeights[dx] > leftMaxH) leftMaxH = colHeights[dx];
    }
    var rightMaxH = 0;
    for (var dx = math.max(0, bw - 1 - band); dx < bw; dx++) {
      if (colHeights[dx] > rightMaxH) rightMaxH = colHeights[dx];
    }
    if (math.min(leftMaxH, rightMaxH) < maxMidH * 1.45) {
      return false;
    }

    var symMatch = 0;
    var symTotal = 0;
    final halfH = bh ~/ 2;
    for (var x = minX; x <= maxX; x++) {
      for (var dy = 0; dy < halfH; dy++) {
        final top = rgba[((minY + dy) * stride + x) * 4 + 3] >= _alphaThreshold;
        final bot = rgba[((maxY - dy) * stride + x) * 4 + 3] >= _alphaThreshold;
        if (top || bot) {
          symTotal++;
          if (top == bot) symMatch++;
        }
      }
    }
    return symTotal > 0 && (symMatch / symTotal) >= 0.78;
  }
}
