import 'dart:math' show max, min;

import 'package:xterm/src/core/buffer/cell_offset.dart';
import 'package:xterm/src/core/buffer/line.dart';
import 'package:xterm/src/core/buffer/range_line.dart';
import 'package:xterm/src/core/buffer/range.dart';
import 'package:xterm/src/core/cell.dart';
import 'package:xterm/src/core/charset.dart';
import 'package:xterm/src/core/cursor.dart';
import 'package:xterm/src/core/reflow.dart';
import 'package:xterm/src/core/state.dart';
import 'package:xterm/src/utils/circular_buffer.dart';
import 'package:xterm/src/utils/unicode_v11.dart';

class Buffer {
  final TerminalState terminal;

  final int maxLines;

  final bool isAltBuffer;

  /// Characters that break selection when calling [getWordBoundary]. If null,
  /// defaults to [defaultWordSeparators].
  final Set<int>? wordSeparators;

  Buffer(
    this.terminal, {
    required this.maxLines,
    required this.isAltBuffer,
    this.wordSeparators,
  }) {
    for (int i = 0; i < terminal.viewHeight; i++) {
      lines.push(_newEmptyLine());
    }

    resetVerticalMargins();
  }

  int _cursorX = 0;

  int _cursorY = 0;

  late int _marginTop;

  late int _marginBottom;

  var _savedCursorX = 0;

  var _savedCursorY = 0;

  int _lastCharX = -1;

  bool _pendingZwj = false;

  final _savedCursorStyle = CursorStyle();

  final charset = Charset();

  /// Width of the viewport in columns. Also the index of the last column.
  int get viewWidth => terminal.viewWidth;

  /// Height of the viewport in rows. Also the index of the last line.
  int get viewHeight => terminal.viewHeight;

  /// lines of the buffer. the length of [lines] should always be equal or
  /// greater than [viewHeight].
  late final lines = IndexAwareCircularBuffer<BufferLine>(maxLines);

  /// Total number of lines in the buffer. Always equal or greater than
  /// [viewHeight].
  int get height => lines.length;

  /// Horizontal position of the cursor relative to the top-left cornor of the
  /// screen, starting from 0.
  int get cursorX => _cursorX.clamp(0, terminal.viewWidth - 1);

  /// Vertical position of the cursor relative to the top-left cornor of the
  /// screen, starting from 0.
  int get cursorY => _cursorY;

  /// Index of the first line in the scroll region.
  int get marginTop => _marginTop;

  /// Index of the last line in the scroll region.
  int get marginBottom => _marginBottom;

  /// The number of lines above the viewport.
  int get scrollBack => height - viewHeight;

  /// Vertical position of the cursor relative to the top of the buffer,
  /// starting from 0.
  int get absoluteCursorY => _cursorY + scrollBack;

  /// Absolute index of the first line in the scroll region.
  int get absoluteMarginTop => _marginTop + scrollBack;

  /// Absolute index of the last line in the scroll region.
  int get absoluteMarginBottom => _marginBottom + scrollBack;

  /// Writes data to the _terminal. Terminal sequences or special characters are
  /// not interpreted and directly added to the buffer.
  ///
  /// See also: [Terminal.write]
  void write(String text) {
    for (var char in text.runes) {
      writeChar(char);
    }
  }

  void _resetGraphemeState() {
    _lastCharX = -1;
    _pendingZwj = false;
  }

  void _clearPendingWrap() {
    if (_cursorX >= viewWidth) {
      _cursorX = viewWidth - 1;
    }
  }

  /// Writes a single character to the _terminal. Escape sequences or special
  /// characters are not interpreted and directly added to the buffer.
  ///
  /// See also: [Terminal.writeChar]
  void writeChar(int codePoint) {
    codePoint = charset.translate(codePoint);

    // Zero-Width Joiner connects the preceding emoji with the next component.
    if (codePoint == 0x200D) {
      if (_lastCharX >= 0) {
        _pendingZwj = true;
      }
      return;
    }

    // Variation Selector-16 upgrades eligible text-default symbols to 2-cell
    // emoji width so cursor columns match modern TUI layout engines.
    if (codePoint == 0xFE0F) {
      if (_lastCharX >= 0 && _lastCharX < viewWidth) {
        final prevX = _lastCharX;
        final prevCp = currentLine.getCodePoint(prevX);
        final prevWidth = currentLine.getWidth(prevX);
        if (prevWidth == 1 && unicodeV11.isEmojiPresentationCandidate(prevCp)) {
          _widenPreviousCell(prevX, prevCp);
        }
      }
      return;
    }

    if (_pendingZwj) {
      _pendingZwj = false;
      if (unicodeV11.isEmojiJoinerContinuation(codePoint)) {
        return;
      }
    }

    // Emoji skin-tone modifiers attach to the preceding emoji without
    // consuming extra columns.
    if (_lastCharX >= 0 && codePoint >= 0x1F3FB && codePoint <= 0x1F3FF) {
      return;
    }

    final cellWidth = unicodeV11.wcwidth(codePoint);
    if (cellWidth == 0) {
      return;
    }

    final wideAtLastColumn =
        cellWidth == 2 && viewWidth > 1 && _cursorX == viewWidth - 1;
    if (!terminal.autoWrapMode) {
      if (cellWidth == 2 && viewWidth == 1) {
        _resetGraphemeState();
        return;
      }
      if (_cursorX >= viewWidth) {
        _cursorX = viewWidth - 1;
      }
      if (cellWidth == 2 && _cursorX == viewWidth - 1) {
        _resetGraphemeState();
        return;
      }
    } else if (_cursorX >= viewWidth || wideAtLastColumn) {
      if (wideAtLastColumn) {
        currentLine.eraseCell(_cursorX, terminal.cursor);
      }
      index();
      setCursorX(0);
      currentLine.isWrapped = true;
    }

    final writeX = _cursorX;
    _clearOverwrittenWidePartners(writeX, cellWidth);
    _putCell(codePoint, cellWidth);
    if (cellWidth == 2) {
      _putCell(0, 0);
    }

    if (!terminal.autoWrapMode && _cursorX >= viewWidth) {
      _cursorX = viewWidth - 1;
    }
    _lastCharX = writeX;
  }

  void _widenPreviousCell(int prevX, int prevCp) {
    if (prevX + 1 < viewWidth) {
      if (currentLine.getWidth(prevX + 1) == 2 && prevX + 2 < viewWidth) {
        currentLine.setContent(prevX + 2, 0);
      }
      currentLine.setContent(prevX, prevCp | (2 << CellContent.widthShift));
      final style = CursorStyle(
        foreground: currentLine.getForeground(prevX),
        background: currentLine.getBackground(prevX),
        attrs: currentLine.getAttributes(prevX),
      );
      currentLine.setCell(prevX + 1, 0, 0, style);
      _cursorX = prevX + 2;
      if (!terminal.autoWrapMode && _cursorX >= viewWidth) {
        _cursorX = viewWidth - 1;
      }
      _lastCharX = prevX;
    } else if (terminal.autoWrapMode && viewWidth > 1) {
      final style = CursorStyle(
        foreground: currentLine.getForeground(prevX),
        background: currentLine.getBackground(prevX),
        attrs: currentLine.getAttributes(prevX),
      );
      currentLine.eraseCell(prevX, terminal.cursor);
      index();
      setCursorX(0);
      currentLine.isWrapped = true;
      _clearOverwrittenWidePartners(0, 2);
      currentLine.setCell(0, prevCp, 2, style);
      currentLine.setCell(1, 0, 0, style);
      _cursorX = 2;
      _lastCharX = 0;
    }
  }

  void _clearOverwrittenWidePartners(int col, int cellWidth) {
    if (col > 0 && col < viewWidth && currentLine.getWidth(col - 1) == 2) {
      currentLine.setContent(col - 1, 0);
    }
    final endCol = col + cellWidth;
    if (endCol - 1 >= 0 &&
        endCol - 1 < viewWidth &&
        currentLine.getWidth(endCol - 1) == 2 &&
        endCol < viewWidth) {
      currentLine.setContent(endCol, 0);
    }
  }

  void _putCell(int codePoint, int cellWidth) {
    if (_cursorX >= viewWidth) {
      return;
    }
    currentLine.setCell(_cursorX, codePoint, cellWidth, terminal.cursor);
    _cursorX++;
  }

  /// The line at the current cursor position.
  BufferLine get currentLine {
    return lines[absoluteCursorY];
  }

  void backspace() {
    if (_cursorX == 0 && currentLine.isWrapped) {
      currentLine.isWrapped = false;
      moveCursor(viewWidth - 1, -1);
    } else {
      moveCursor(-1, 0);
    }
  }

  /// Erases the viewport from the cursor position to the end of the buffer,
  /// including the cursor position.
  void eraseDisplayFromCursor() {
    eraseLineFromCursor();

    for (var i = absoluteCursorY + 1; i < height; i++) {
      final line = lines[i];
      line.isWrapped = false;
      line.eraseRange(0, viewWidth, terminal.cursor);
    }
  }

  /// Erases the viewport from the top-left corner to the cursor, including the
  /// cursor.
  void eraseDisplayToCursor() {
    eraseLineToCursor();

    for (var i = 0; i < _cursorY; i++) {
      final line = lines[i + scrollBack];
      line.isWrapped = false;
      line.eraseRange(0, viewWidth, terminal.cursor);
    }
  }

  /// Erases the whole viewport.
  void eraseDisplay() {
    _resetGraphemeState();
    for (var i = 0; i < viewHeight; i++) {
      final line = lines[i + scrollBack];
      line.isWrapped = false;
      line.eraseRange(0, viewWidth, terminal.cursor);
    }
  }

  /// Erases the line from the cursor to the end of the line, including the
  /// cursor position.
  void eraseLineFromCursor() {
    _clearPendingWrap();
    _resetGraphemeState();
    currentLine.isWrapped = false;
    currentLine.eraseRange(_cursorX, viewWidth, terminal.cursor);
  }

  /// Erases the line from the start of the line to the cursor, including the
  /// cursor.
  void eraseLineToCursor() {
    _clearPendingWrap();
    _resetGraphemeState();
    currentLine.isWrapped = false;
    currentLine.eraseRange(0, _cursorX + 1, terminal.cursor);
  }

  /// Erases the line at the current cursor position.
  void eraseLine() {
    _resetGraphemeState();
    currentLine.isWrapped = false;
    currentLine.eraseRange(0, viewWidth, terminal.cursor);
  }

  /// Erases [count] cells starting at the cursor position.
  void eraseChars(int count) {
    _clearPendingWrap();
    _resetGraphemeState();
    final start = _cursorX;
    currentLine.eraseRange(start, start + count, terminal.cursor);
  }

  void scrollDown(int lines) {
    _resetGraphemeState();
    for (var i = absoluteMarginBottom; i >= absoluteMarginTop; i--) {
      if (i >= absoluteMarginTop + lines) {
        this.lines[i] = this.lines.swap(i - lines, _newEmptyLine());
      } else {
        this.lines[i] = _newEmptyLine();
      }
    }
  }

  void scrollUp(int lines) {
    _resetGraphemeState();
    for (var i = absoluteMarginTop; i <= absoluteMarginBottom; i++) {
      if (i <= absoluteMarginBottom - lines) {
        this.lines[i] = this.lines.swap(i + lines, _newEmptyLine());
      } else {
        this.lines[i] = _newEmptyLine();
      }
    }
  }

  /// https://vt100.net/docs/vt100-ug/chapter3.html#IND IND – Index
  ///
  /// ESC D
  ///
  /// [index] causes the active position to move downward one line without
  /// changing the column position. If the active position is at the bottom
  /// margin, a scroll up is performed.
  void index() {
    _clearPendingWrap();
    _resetGraphemeState();
    if (isInVerticalMargin) {
      if (_cursorY == _marginBottom) {
        if (marginTop == 0 && !isAltBuffer) {
          lines.insert(absoluteMarginBottom + 1, _newEmptyLine());
        } else {
          scrollUp(1);
        }
      } else {
        moveCursorY(1);
      }
      return;
    }

    // the cursor is not in the scrollable region
    if (_cursorY >= viewHeight - 1) {
      // we are at the bottom
      if (isAltBuffer) {
        scrollUp(1);
      } else {
        lines.push(_newEmptyLine());
      }
    } else {
      // there're still lines so we simply move cursor down.
      moveCursorY(1);
    }
  }

  void lineFeed() {
    index();
    if (terminal.lineFeedMode) {
      setCursorX(0);
    }
  }

  /// https://terminalguide.namepad.de/seq/a_esc_cm/
  void reverseIndex() {
    _clearPendingWrap();
    _resetGraphemeState();
    if (isInVerticalMargin) {
      if (_cursorY == _marginTop) {
        scrollDown(1);
      } else {
        moveCursorY(-1);
      }
    } else {
      moveCursorY(-1);
    }
  }

  void cursorGoForward() {
    _resetGraphemeState();
    _cursorX = min(_cursorX + 1, viewWidth);
  }

  void setCursorX(int cursorX) {
    _resetGraphemeState();
    _cursorX = cursorX.clamp(0, viewWidth - 1);
  }

  void setCursorY(int cursorY) {
    _clearPendingWrap();
    _resetGraphemeState();
    _cursorY = cursorY.clamp(0, viewHeight - 1);
  }

  void moveCursorX(int offset) {
    _clearPendingWrap();
    setCursorX(_cursorX + offset);
  }

  void moveCursorY(int offset) {
    _clearPendingWrap();
    setCursorY(_cursorY + offset);
  }

  void setCursor(int cursorX, int cursorY) {
    _resetGraphemeState();
    var maxCursorY = viewHeight - 1;

    if (terminal.originMode) {
      cursorY += _marginTop;
      maxCursorY = _marginBottom;
    }

    _cursorX = cursorX.clamp(0, viewWidth - 1);
    _cursorY = cursorY.clamp(0, maxCursorY);
  }

  void moveCursor(int offsetX, int offsetY) {
    _clearPendingWrap();
    final cursorX = _cursorX + offsetX;
    final cursorY = _cursorY + offsetY;
    setCursor(cursorX, cursorY);
  }

  /// Save cursor position, charmap and text attributes.
  void saveCursor() {
    _savedCursorX = _cursorX;
    _savedCursorY = _cursorY;
    _savedCursorStyle.foreground = terminal.cursor.foreground;
    _savedCursorStyle.background = terminal.cursor.background;
    _savedCursorStyle.attrs = terminal.cursor.attrs;
    charset.save();
  }

  /// Restore cursor position, charmap and text attributes.
  void restoreCursor() {
    _resetGraphemeState();
    _cursorX = _savedCursorX.clamp(0, viewWidth - 1);
    _cursorY = _savedCursorY.clamp(0, viewHeight - 1);
    terminal.cursor.foreground = _savedCursorStyle.foreground;
    terminal.cursor.background = _savedCursorStyle.background;
    terminal.cursor.attrs = _savedCursorStyle.attrs;
    charset.restore();
  }

  /// Sets the vertical scrolling margin to [top] and [bottom].
  /// Both values must be between 0 and [viewHeight] - 1.
  void setVerticalMargins(int top, int bottom) {
    _marginTop = top.clamp(0, viewHeight - 1);
    _marginBottom = bottom.clamp(0, viewHeight - 1);

    _marginTop = min(_marginTop, _marginBottom);
    _marginBottom = max(_marginTop, _marginBottom);
  }

  bool get isInVerticalMargin {
    return _cursorY >= _marginTop && _cursorY <= _marginBottom;
  }

  void resetVerticalMargins() {
    setVerticalMargins(0, viewHeight - 1);
  }

  void deleteChars(int count) {
    _clearPendingWrap();
    _resetGraphemeState();
    final start = _cursorX.clamp(0, viewWidth - 1);
    count = min(count, viewWidth - start);
    currentLine.removeCells(start, count, terminal.cursor);
  }

  /// Remove all lines above the top of the viewport.
  void clearScrollback() {
    if (height <= viewHeight) {
      return;
    }

    lines.trimStart(scrollBack);
  }

  /// Clears the viewport and scrollback buffer. Then fill with empty lines.
  void clear() {
    _resetGraphemeState();
    lines.clear();
    for (int i = 0; i < viewHeight; i++) {
      lines.push(_newEmptyLine());
    }
  }

  void insertBlankChars(int count) {
    _clearPendingWrap();
    _resetGraphemeState();
    currentLine.insertCells(_cursorX, count, terminal.cursor);
  }

  void insertLines(int count) {
    if (!isInVerticalMargin) {
      return;
    }

    setCursorX(0);

    // Number of lines from the cursor to the bottom of the scrollable region
    // including the cursor itself.
    final linesBelow = absoluteMarginBottom - absoluteCursorY + 1;

    // Number of empty lines to insert.
    final linesToInsert = min(count, linesBelow);

    // Number of lines to move up.
    final linesToMove = linesBelow - linesToInsert;

    for (var i = 0; i < linesToMove; i++) {
      final index = absoluteMarginBottom - i;
      lines[index] = lines.swap(index - linesToInsert, _newEmptyLine());
    }

    for (var i = linesToMove; i < linesToInsert; i++) {
      lines[absoluteCursorY + i] = _newEmptyLine();
    }
  }

  /// Remove [count] lines starting at the current cursor position. Lines below
  /// the removed lines are shifted up. This only affects the scrollable region.
  /// Lines outside the scrollable region are not affected.
  void deleteLines(int count) {
    if (!isInVerticalMargin) {
      return;
    }

    setCursorX(0);

    count = min(count, absoluteMarginBottom - absoluteCursorY + 1);

    final linesToMove = absoluteMarginBottom - absoluteCursorY + 1 - count;

    for (var i = 0; i < linesToMove; i++) {
      final index = absoluteCursorY + i;
      lines[index] = lines.swap(index + count, _newEmptyLine());
    }

    for (var i = 0; i < count; i++) {
      lines[absoluteMarginBottom - i] = _newEmptyLine();
    }
  }

  void resize(int oldWidth, int oldHeight, int newWidth, int newHeight) {
    _resetGraphemeState();

    final maxOldX = max(0, oldWidth - 1);
    final clampedCurX = _cursorX.clamp(0, maxOldX).toInt();
    final curLineIndex =
        (_cursorY + (lines.length - oldHeight)).clamp(0, lines.length - 1);
    final cursorAnchor = lines[curLineIndex].createAnchor(clampedCurX);

    final clampedSavedX = _savedCursorX.clamp(0, maxOldX).toInt();
    final savedLineIndex =
        (_savedCursorY + (lines.length - oldHeight)).clamp(0, lines.length - 1);
    final savedAnchor = lines[savedLineIndex].createAnchor(clampedSavedX);

    try {
      // 1. Adjust the height.
      if (newHeight > oldHeight) {
        // Grow larger
        for (var i = 0; i < newHeight - oldHeight; i++) {
          if (newHeight > lines.length) {
            lines.push(_newEmptyLine(newWidth));
          } else {
            _cursorY++;
          }
        }
      } else {
        // Shrink smaller
        for (var i = 0; i < oldHeight - newHeight; i++) {
          if (_cursorY > newHeight - 1) {
            _cursorY--;
          } else {
            lines.pop();
          }
        }
      }

      // 2. Adjust the width.
      if (newWidth != oldWidth) {
        if (terminal.reflowEnabled && !isAltBuffer) {
          final reflowResult = reflow(lines, oldWidth, newWidth);

          while (reflowResult.length < newHeight) {
            reflowResult.add(_newEmptyLine(newWidth));
          }

          while (reflowResult.length > newHeight) {
            final last = reflowResult.last;
            if (identical(cursorAnchor.line, last) ||
                identical(savedAnchor.line, last)) {
              break;
            }
            if (last.getTrimmedLength(newWidth) != 0) {
              break;
            }
            reflowResult.removeLast();
          }

          lines.replaceWith(reflowResult);
        } else {
          lines.forEach((item) => item.resize(newWidth));
        }
      }

      final newScrollBack = max(0, lines.length - newHeight);
      if (cursorAnchor.attached) {
        _cursorX = cursorAnchor.x.clamp(0, newWidth - 1);
        _cursorY = (cursorAnchor.y - newScrollBack).clamp(0, newHeight - 1);
      } else {
        _cursorX = _cursorX.clamp(0, newWidth - 1);
        _cursorY = _cursorY.clamp(0, newHeight - 1);
      }

      if (savedAnchor.attached) {
        _savedCursorX = savedAnchor.x.clamp(0, newWidth - 1);
        _savedCursorY = (savedAnchor.y - newScrollBack).clamp(0, newHeight - 1);
      } else {
        _savedCursorX = _savedCursorX.clamp(0, newWidth - 1);
        _savedCursorY = _savedCursorY.clamp(0, newHeight - 1);
      }
    } finally {
      cursorAnchor.dispose();
      savedAnchor.dispose();
    }
  }

  /// Create a new [CellAnchor] at the specified [x] and [y] coordinates.
  CellAnchor createAnchor(int x, int y) {
    return lines[y].createAnchor(x);
  }

  /// Create a new [CellAnchor] at the specified [x] and [y] coordinates.
  CellAnchor createAnchorFromOffset(CellOffset offset) {
    return lines[offset.y].createAnchor(offset.x);
  }

  CellAnchor createAnchorFromCursor() {
    return createAnchor(cursorX, absoluteCursorY);
  }

  /// Create a new empty [BufferLine] with the current [viewWidth] if [width]
  /// is not specified.
  BufferLine _newEmptyLine([int? width]) {
    final line = BufferLine(width ?? viewWidth);
    return line;
  }

  static final defaultWordSeparators = <int>{
    0,
    r' '.codeUnitAt(0),
    r'.'.codeUnitAt(0),
    r':'.codeUnitAt(0),
    r'-'.codeUnitAt(0),
    r'\'.codeUnitAt(0),
    r'"'.codeUnitAt(0),
    r'*'.codeUnitAt(0),
    r'+'.codeUnitAt(0),
    r'/'.codeUnitAt(0),
    r'\'.codeUnitAt(0),
  };

  BufferRangeLine? getWordBoundary(CellOffset position) {
    var separators = wordSeparators ?? defaultWordSeparators;
    if (position.y >= lines.length) {
      return null;
    }

    var line = lines[position.y];
    var start = position.x;
    var end = position.x;

    do {
      if (start == 0) {
        break;
      }
      final char = line.getCodePoint(start - 1);
      if (separators.contains(char)) {
        break;
      }
      start--;
    } while (true);

    do {
      if (end >= viewWidth) {
        break;
      }
      final char = line.getCodePoint(end);
      if (separators.contains(char)) {
        break;
      }
      end++;
    } while (true);

    if (start == end) {
      return null;
    }

    return BufferRangeLine(
      CellOffset(start, position.y),
      CellOffset(end, position.y),
    );
  }

  /// Get the plain text content of the buffer including the scrollback.
  /// Accepts an optional [range] to get a specific part of the buffer.
  String getText([BufferRange? range]) {
    range ??= BufferRangeLine(
      CellOffset(0, 0),
      CellOffset(viewWidth - 1, height - 1),
    );

    range = range.normalized;

    final builder = StringBuffer();

    for (var segment in range.toSegments()) {
      if (segment.line < 0 || segment.line >= height) {
        continue;
      }
      final line = lines[segment.line];
      if (!(segment.line == range.begin.y ||
          segment.line == 0 ||
          line.isWrapped)) {
        builder.write("\n");
      }
      final text = line.getText(segment.start, segment.end);
      final nextLine = segment.line + 1;
      final continuesOnNextLine =
          nextLine < height && lines[nextLine].isWrapped;
      builder.write(continuesOnNextLine ? text : text.trimRight());
    }

    return builder.toString();
  }

  /// Returns a debug representation of the buffer.
  @override
  String toString() {
    final builder = StringBuffer();
    final lineNumberLength = lines.length.toString().length;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];

      builder.write('${i.toString().padLeft(lineNumberLength)}: |${lines[i]}|');

      if (line.isWrapped) {
        builder.write(' (⏎)');
      }

      builder.write('\n');
    }

    return builder.toString();
  }
}
