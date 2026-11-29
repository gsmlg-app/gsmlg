import 'dart:typed_data';

import 'package:app_vnc/app_vnc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vnc_viewer_widgets/vnc_viewer_widgets.dart';

VncCursorData _cursorFromAscii(
  List<String> rows, {
  required int hotspotX,
  required int hotspotY,
}) {
  final height = rows.length;
  final width = rows.first.length;
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final row = rows[y];
    for (var x = 0; x < width; x++) {
      final ch = row[x];
      final alpha = ch == '#' ? 255 : (ch == '.' ? 60 : 0);
      final idx = (y * width + x) * 4;
      rgba[idx] = 255;
      rgba[idx + 1] = 255;
      rgba[idx + 2] = 255;
      rgba[idx + 3] = alpha;
    }
  }
  return VncCursorData(
    width: width,
    height: height,
    hotspotX: hotspotX,
    hotspotY: hotspotY,
    rgbaPixels: rgba,
  );
}

void main() {
  group('VncCursorClassifier', () {
    test('detects standard macOS/X11 vertical I-Beam cursor', () {
      final iBeam = _cursorFromAscii(
        const [
          '................',
          '  ###      ###  ',
          ' ######  ###### ',
          '################',
          '################',
          '  ############  ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '     ######     ',
          '  ############  ',
          '################',
          '################',
          ' ######  ###### ',
          '  ###      ###  ',
          '................',
        ],
        hotspotX: 8,
        hotspotY: 13,
      );

      expect(VncCursorClassifier.isTextInputCursor(iBeam), isTrue);
    });

    test('detects horizontal I-Beam cursor for vertical CJK layout', () {
      final horizontalIBeam = _cursorFromAscii(
        const [
          '###                 ###',
          '####               ####',
          '#####             #####',
          '#######################',
          '#######################',
          '#####             #####',
          '####               ####',
          '###                 ###',
        ],
        hotspotX: 11,
        hotspotY: 4,
      );

      expect(VncCursorClassifier.isTextInputCursor(horizontalIBeam), isTrue);
    });

    test('rejects arrow, crosshair, resize, and hand cursors', () {
      final arrow = _cursorFromAscii(
        const [
          '#         ',
          '##        ',
          '###       ',
          '####      ',
          '#####     ',
          '######    ',
          '#######   ',
          '########  ',
          '#####     ',
          '## ###    ',
          '#   ###   ',
          '     ###  ',
          '      ##  ',
        ],
        hotspotX: 0,
        hotspotY: 0,
      );

      final crosshair = _cursorFromAscii(
        const [
          '     ##     ',
          '     ##     ',
          '     ##     ',
          '     ##     ',
          '     ##     ',
          '############',
          '############',
          '     ##     ',
          '     ##     ',
          '     ##     ',
          '     ##     ',
          '     ##     ',
        ],
        hotspotX: 6,
        hotspotY: 6,
      );

      final resizeUpDown = _cursorFromAscii(
        const [
          '    ##    ',
          '   ####   ',
          '  ######  ',
          ' ######## ',
          '##########',
          '   ####   ',
          '   ####   ',
          '   ####   ',
          '          ',
          '   ####   ',
          '   ####   ',
          '   ####   ',
          '##########',
          ' ######## ',
          '  ######  ',
          '   ####   ',
          '    ##    ',
        ],
        hotspotX: 5,
        hotspotY: 8,
      );

      expect(VncCursorClassifier.isTextInputCursor(null), isFalse);
      expect(VncCursorClassifier.isTextInputCursor(arrow), isFalse);
      expect(VncCursorClassifier.isTextInputCursor(crosshair), isFalse);
      expect(VncCursorClassifier.isTextInputCursor(resizeUpDown), isFalse);
    });
  });
}
