import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  group('EL 1 (CSI 1 K) erase line to cursor', () {
    test('does not throw at column 0 and keeps parsing subsequent output', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(40, 5);

      terminal.write('hello\r\x1b[1Kworld');

      expect(terminal.buffer.lines[0].getText(), 'world');
      expect(terminal.buffer.cursorX, 5);
    });

    test('erases inclusively through the cursor cell', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(40, 5);

      terminal.write('ABCDEF\x1b[4G\x1b[1K');

      expect(terminal.buffer.lines[0].getText(), '    EF');
    });

    test('clears trailing placeholder when cursor splits a wide character', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('你好A\x1b[1G\x1b[1K');

      final line = terminal.buffer.lines[0];
      expect(line.getCodePoint(0), 0);
      expect(line.getWidth(0), 0);
      expect(line.getCodePoint(1), 0);
      expect(line.getText(), '  好A');
    });
  });

  group('DECAWM (CSI ? 7 l / h) auto-wrap mode', () {
    test('does not wrap or scroll when disabled for narrow characters', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('\x1b[?7lABCDEFGHIJKLMNO\x1b[?7h');

      expect(terminal.buffer.lines[0].getText(), 'ABCDEFGHIO');
      expect(terminal.buffer.lines[1].getText(), '');
      expect(terminal.buffer.cursorX, 9);
      expect(terminal.buffer.cursorY, 0);
    });

    test('does not wrap or write wide character that cannot fit at right edge',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('\x1b[?7l123456789你\x1b[?7h');

      expect(terminal.buffer.lines[0].getText(), '123456789');
      expect(terminal.buffer.lines[1].getText(), '');
      expect(terminal.buffer.cursorX, 9);
      expect(terminal.buffer.cursorY, 0);
    });

    test('does not leave pending-wrap when re-enabled at right edge', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('\x1b[?7lABCDEFGHIJ\x1b[?7hX');

      expect(terminal.buffer.lines[0].getText(), 'ABCDEFGHIX');
      expect(terminal.buffer.lines[1].getText(), '');
    });

    test('VS16 at right margin with DECAWM off does not widen previous cell',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('\x1b[?7l12345678\u26A0X\uFE0F\x1b[?7h');

      expect(terminal.buffer.lines[0].getText(), '12345678\u26A0X');
      expect(terminal.buffer.lines[0].getWidth(8), 1);
      expect(terminal.buffer.lines[0].getCodePoint(9), 'X'.codeUnitAt(0));
    });
  });

  group('Tabulation controls (CBT, CHT, DECST8C, HTS, HT)', () {
    test('CBT (CSI Ps Z) moves cursor backward across tab stops', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(100, 10);

      terminal.write('\x1b[81G\x1b[6Z');
      expect(terminal.buffer.cursorX, 32);

      terminal.write('\x1b[20Z');
      expect(terminal.buffer.cursorX, 0);
    });

    test('CBT clears pending-wrap when last column is a tab stop', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(9, 4);

      terminal.write('012345678\x1b[1Z');
      expect(terminal.buffer.cursorX, 0);
    });

    test('CHT (CSI Ps I) moves cursor forward across tab stops', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(30, 5);

      terminal.write('\x1b[2I');
      expect(terminal.buffer.cursorX, 16);

      terminal.write('\x1b[10I');
      expect(terminal.buffer.cursorX, 29);
    });

    test('HTS (ESC H), TBC (CSI 3 g), and DECST8C (CSI ? 5 W) manage stops',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(40, 5);

      terminal.write('\x1b[3g\x1b[6G\x1bH\r\t');
      expect(terminal.buffer.cursorX, 5);

      terminal.write('\x1b[?5W\r\t');
      expect(terminal.buffer.cursorX, 8);
    });

    test('HT past the last tab stop stops at last column without pending-wrap',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('123456789\tX');

      expect(terminal.buffer.lines[0].getText(), '123456789X');
      expect(terminal.buffer.lines[1].getText(), '');
    });

    test('renders agy CBT + DECAWM inline update without misalignment or drift',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(100, 30);

      terminal.write('\x1b[28;1H> ');
      terminal.write(
        '\x1b[?25l\x1b[?7l\x1b[K你好世界！这是一段用来测试终端'
        '\x1b[?7h\x1b[33G\n\n\x1b[46C\x1b[1K \x1b[2mG\x1b[m\x1b[2A\x1b[6Z\x1b[?25h',
      );

      expect(terminal.buffer.cursorX, 32);
      expect(terminal.buffer.cursorY, 27);

      terminal.write('\x1b[?7l\x1b[K渲染对齐\x1b[?7h');
      expect(
        terminal.buffer.lines[27].getText(),
        '> 你好世界！这是一段用来测试终端渲染对齐',
      );
    });
  });

  group('Pending-wrap clearing at the right margin', () {
    test('CUB and BS move left from the last column rather than staying put',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('0123456789\x1b[1DX');
      expect(terminal.buffer.lines[0].getText(), '01234567X9');

      terminal.write('\r\n0123456789\x08Y');
      expect(terminal.buffer.lines[1].getText(), '01234567Y9');

      terminal.write('\r\n0123456789');
      terminal.buffer.backspace();
      terminal.write('Z');
      expect(terminal.buffer.lines[2].getText(), '01234567Z9');
    });

    test('CUU and LF clear pending-wrap so next write does not double-wrap',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('aaaaaaaaaa\r\n0123456789\x1b[1AX');
      expect(terminal.buffer.lines[0].getText(), 'aaaaaaaaaX');
      expect(terminal.buffer.lines[1].getText(), '0123456789');

      terminal.write('\x1b[2J\x1b[H0123456789\nZ');
      expect(terminal.buffer.lines[0].getText(), '0123456789');
      expect(terminal.buffer.lines[1].getText(), '         Z');
      expect(terminal.buffer.lines[2].getText(), '');
    });

    test('EL 0, ECH, DCH, and ICH operate on last column at pending-wrap', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(10, 4);

      terminal.write('0123456789\x1b[K');
      expect(terminal.buffer.lines[0].getText(), '012345678');

      terminal.write('\r\n0123456789\x1b[1X');
      expect(terminal.buffer.lines[1].getText(), '012345678');

      terminal.write('\r\n0123456789\x1b[1P');
      expect(terminal.buffer.lines[2].getText(), '012345678');

      terminal.write('\r\n0123456789\x1b[1@');
      expect(terminal.buffer.lines[3].getText(), '012345678');
    });
  });

  group('CSI parameter parsing, DECSTBM, SGR 22, and DECRST 1049', () {
    test('CUP handles single parameter and omitted row parameter', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 10);

      terminal.write('\x1b[3HA');
      expect(terminal.buffer.cursorX, 1);
      expect(terminal.buffer.cursorY, 2);
      expect(terminal.buffer.lines[2].getText(), 'A');

      terminal.write('\x1b[;5HB');
      expect(terminal.buffer.cursorX, 5);
      expect(terminal.buffer.cursorY, 0);
      expect(terminal.buffer.lines[0].getText(), '    B');
    });

    test('DECSTBM handles omitted params and homes cursor', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 10);

      terminal.write('\x1b[5;10H\x1b[;5r');
      expect(terminal.buffer.marginTop, 0);
      expect(terminal.buffer.marginBottom, 4);
      expect(terminal.buffer.cursorX, 0);
      expect(terminal.buffer.cursorY, 0);

      terminal.write('\x1b[4;8H\x1b[;r');
      expect(terminal.buffer.marginTop, 0);
      expect(terminal.buffer.marginBottom, 9);
      expect(terminal.buffer.cursorX, 0);
      expect(terminal.buffer.cursorY, 0);
    });

    test('zero parameter defaults to 1 for ECH, DCH, IL, DL, VPA', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('ABCDE\x1b[2G\x1b[0X');
      expect(terminal.buffer.lines[0].getText(), 'A CDE');

      terminal.write('\x1b[2G\x1b[0P');
      expect(terminal.buffer.lines[0].getText(), 'ACDE');

      terminal.write('\x1b[0d');
      expect(terminal.buffer.cursorY, 0);
    });

    test('SGR 22 clears both bold and faint', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('\x1b[94;1mA\x1b[90;22mB\x1b[2mC\x1b[22mD');

      final line = terminal.buffer.lines[0];
      expect(line.getAttributes(0) & CellAttr.bold, isNonZero);
      expect(line.getAttributes(1) & CellAttr.bold, 0);
      expect(line.getAttributes(2) & CellAttr.faint, isNonZero);
      expect(line.getAttributes(3) & CellAttr.faint, 0);
    });

    test('DECRST 1049 restores saved cursor style and clamps position safely',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(30, 10);

      terminal.write('\x1b[1m\x1b[8;25H\x1b[?1049h\x1b[0m\x1b[2mAlt');
      terminal.resize(15, 6);
      terminal.write('\x1b[?1049lZ');

      expect(terminal.isUsingAltBuffer, isFalse);
      expect(terminal.buffer.cursorY, lessThan(6));
      expect(terminal.cursor.isBold, isTrue);
      expect(terminal.cursor.isFaint, isFalse);
    });

    test('prefixed Kitty keyboard sequences do not trigger SCORC', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal
          .write('\x1b[1;1H\x1b[s\x1b[3;7H\x1b[>5u\x1b[?u\x1b[<1u\x1b[=5;1u');
      expect(terminal.buffer.cursorX, 6);
      expect(terminal.buffer.cursorY, 2);

      terminal.write('\x1b[u');
      expect(terminal.buffer.cursorX, 0);
      expect(terminal.buffer.cursorY, 0);
    });
  });

  group('Wide character overwrite and modern Unicode widths', () {
    test('overwriting right half of a wide character clears its left cell', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('你好\x1b[2GX');

      final line = terminal.buffer.lines[0];
      expect(line.getCodePoint(0), 0);
      expect(line.getWidth(0), 0);
      expect(line.getCodePoint(1), 'X'.codeUnitAt(0));
      expect(line.getWidth(1), 1);
      expect(line.getText(), ' X好');
    });

    test('overwriting left half or middle of wide chars leaves no orphans', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('你好\x1b[1GX');
      expect(terminal.buffer.lines[0].getText(), 'X 好');

      terminal.write('\r\n你好\x1b[2G中');
      expect(terminal.buffer.lines[1].getText(), ' 中');
      expect(terminal.buffer.lines[1].getWidth(0), 0);
      expect(terminal.buffer.lines[1].getWidth(1), 2);
      expect(terminal.buffer.lines[1].getWidth(3), 0);
    });

    test(
        'modern emojis, VS16 symbols, ZWJ clusters, and skin tones are width 2',
        () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(40, 5);

      for (final emoji in [
        '🥹',
        '🫡',
        '🪩',
        '⚠️',
        '⚙️',
        '☀️',
        '👨‍💻',
        '👍🏽'
      ]) {
        terminal.write('\x1b[2J\x1b[H$emoji');
        expect(terminal.buffer.cursorX, 2, reason: 'width of $emoji');
      }
    });
  });

  group('Resize reflow cursor tracking and ghost-cell clearing', () {
    test('shrink -> erase -> grow does not resurrect old truncated cells', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('0123456789ABCDEFGHIJ');
      terminal.resize(10, 5);
      terminal.write('\x1b[1;1H\x1b[2J');
      terminal.resize(20, 5);

      expect(terminal.buffer.lines[0].getText(), '');
      expect(terminal.buffer.lines[1].getText(), '');
    });

    test('shrink -> erase -> grow with reflow disabled clears erased overflow',
        () {
      final terminal = Terminal(reflowEnabled: false);
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('0123456789ABCDEFGHIJ');
      terminal.resize(10, 5);
      terminal.write('\x1b[1;1H\x1b[K');
      terminal.resize(20, 5);

      expect(terminal.buffer.lines[0].getText(), '');
    });

    test('reflow updates cursorY across shrink and grow without drift', () {
      final terminal = Terminal();
      addTearDown(terminal.dispose);
      terminal.resize(20, 5);

      terminal.write('12345678901234567890\r\nPrompt>');
      expect(terminal.buffer.cursorX, 7);
      expect(terminal.buffer.cursorY, 1);

      terminal.resize(10, 5);
      expect(terminal.buffer.cursorX, 7);
      expect(terminal.buffer.cursorY, 2);

      terminal.resize(20, 5);
      expect(terminal.buffer.cursorX, 7);
      expect(terminal.buffer.cursorY, 1);
    });

    test('batched writes drain before resize parses at new width', () {
      final terminal = Terminal(batchWrites: true);
      addTearDown(terminal.dispose);
      terminal.resize(10, 5);

      terminal.write('1234567890AB');
      terminal.resize(20, 5);

      expect(terminal.buffer.lines[0].getText(), '1234567890AB');
      expect(terminal.buffer.cursorX, 12);
      expect(terminal.buffer.cursorY, 0);
    });
  });

  group('RenderTerminal horizontal padding alignment', () {
    testWidgets('accounts for horizontal MediaQuery padding in cols and cursor',
        (tester) async {
      final terminal = Terminal();
      addTearDown(terminal.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              padding: EdgeInsets.only(left: 24, right: 24),
            ),
            child: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: TerminalView(terminal),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final viewState =
          tester.state<TerminalViewState>(find.byType(TerminalView));
      final render = viewState.renderTerminal;
      final expectedCols = (300 - 48) ~/ render.cellSize.width;
      expect(terminal.viewWidth, expectedCols);
      expect(render.cursorOffset.dx, closeTo(24, 0.001));
    });
  });
}
