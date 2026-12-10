import 'package:xterm/src/core/color.dart';
import 'package:xterm/src/core/mouse/mode.dart';
import 'package:xterm/src/core/escape/handler.dart';
import 'package:xterm/src/utils/ascii.dart';
import 'package:xterm/src/utils/byte_consumer.dart';
import 'package:xterm/src/utils/char_code.dart';
import 'package:xterm/src/utils/lookup_table.dart';

/// [EscapeParser] translates control characters and escape sequences into
/// function calls that the terminal can handle.
///
/// Design goals:
///  * Minimize allocation for ordinary terminal output.
///  * Bounded streaming control strings across arbitrary input chunks.
class EscapeParser {
  final EscapeHandler handler;

  EscapeParser(
    this.handler, {
    bool allowTmuxPassthrough = true,
    this.osc52Capability,
  }) : _allowTmuxPassthrough = allowTmuxPassthrough;

  final bool _allowTmuxPassthrough;
  // When provided, an OSC 52 (including outer tmux DCS) must begin and end
  // under the same attached UI authority. Other escapes are unaffected.
  final int? Function()? osc52Capability;
  int? _escapeCapability;
  int? _stringEscapeCapability;
  EscapeParser? _passthroughParser;

  /// Bounds encoded control strings, including OSC 52 and tmux envelopes.
  static const maxControlStringLength = 256 * 1024;

  final _queue = ByteConsumer();
  bool _pendingEscape = false;
  bool _escapeRetry = false;

  /// Start of sequence or character being processed. Useful for debugging.
  var tokenBegin = 0;

  /// End of sequence or character being processed. Useful for debugging.
  int get tokenEnd => _queue.totalConsumed;

  void write(String chunk) {
    // A capability change anywhere inside a fragmented sequence poisons that
    // sequence even if a caller later reuses the original capability.
    if (osc52Capability != null) {
      final current = osc52Capability!();
      if (_escapeCapability != current) _escapeCapability = null;
      if (_stringEscapeCapability != current) _stringEscapeCapability = null;
    }
    _queue.unrefConsumedBlocks();
    _queue.add(chunk);
    _process();
  }

  void _process() {
    while (_queue.isNotEmpty) {
      if (_stringKind != null) {
        _consumeControlString();
        continue;
      }
      if (_pendingEscape) {
        tokenBegin = _queue.totalConsumed;
        _pendingEscape = false;
        if (!_processEscape()) {
          _queue.rollback(tokenEnd - tokenBegin);
          _pendingEscape = true;
          return;
        }
        continue;
      }
      tokenBegin = _queue.totalConsumed;
      final char = _queue.consume();

      if (char == Ascii.ESC) {
        final fromEarlierChunk = _escapeRetry;
        _escapeRetry = false;
        if (!fromEarlierChunk) _escapeCapability = osc52Capability?.call();
        final processed = _processEscape();
        if (!processed) {
          _escapeRetry = true;
          _queue.rollback(tokenEnd - tokenBegin);
          return;
        }
      } else {
        _processChar(char);
      }
    }
  }

  void _processChar(int char) {
    if (char > _sbcHandlers.maxIndex) {
      handler.writeChar(char);
      return;
    }

    final sbcHandler = _sbcHandlers[char];
    if (sbcHandler == null) {
      handler.unkownEscape(char);
      return;
    }

    sbcHandler();
  }

  /// Processes a sequence of characters that starts with an escape character.
  /// Returns [true] if the sequence was processed, [false] if it was not.
  bool _processEscape() {
    if (_queue.isEmpty) return false;

    final escapeChar = _queue.consume();
    final escapeHandler = _escHandlers[escapeChar];

    if (escapeHandler == null) {
      handler.unkownEscape(escapeChar);
      return true;
    }

    return escapeHandler();
  }

  late final _sbcHandlers = FastLookupTable<_SbcHandler>({
    0x07: handler.bell,
    0x08: handler.backspaceReturn,
    0x09: handler.tab,
    0x0a: handler.lineFeed,
    0x0b: handler.lineFeed,
    0x0c: handler.lineFeed,
    0x0d: handler.carriageReturn,
    0x0e: handler.shiftOut,
    0x0f: handler.shiftIn,
  });

  late final _escHandlers = FastLookupTable<_EscHandler>({
    '['.charCode: _escHandleCSI,
    ']'.charCode: _escHandleOSC,
    '7'.charCode: _escHandleSaveCursor,
    '8'.charCode: _escHandleRestoreCursor,
    'D'.charCode: _escHandleIndex,
    'E'.charCode: _escHandleNextLine,
    'H'.charCode: _escHandleTabSet,
    'M'.charCode: _escHandleReverseIndex,
    'P'.charCode: _escHandleDCS,
    'X'.charCode: _escHandleControlString,
    '^'.charCode: _escHandleControlString,
    '_'.charCode: _escHandleControlString,
    // 'c'.charCode: _unsupportedHandler,
    // '#'.charCode: _unsupportedHandler,
    '('.charCode: _escHandleDesignateCharset0, //  SCS - G0
    ')'.charCode: _escHandleDesignateCharset1, //  SCS - G1
    // '*'.charCode: _voidHandler(1), // TODO: G2 (vt220)
    // '+'.charCode: _voidHandler(1), // TODO: G3 (vt220)
    '>'.charCode: _escHandleResetAppKeypadMode, // TODO: Normal Keypad
    '='.charCode: _escHandleSetAppKeypadMode, // TODO: Application Keypad
  });

  /// `ESC P`, `ESC X`, `ESC ^`, `ESC _` Control strings (DCS, SOS, PM, APC)
  ///
  /// Only tmux's escaped OSC 52 envelope is interpreted. Other strings are
  /// discarded. CAN and SUB abort a string; ESC begins ST or a new sequence.
  bool _escHandleControlString() {
    _stringKind = _ControlStringKind.other;
    _consumeControlString();
    return true;
  }

  bool _escHandleDCS() {
    _stringKind = _ControlStringKind.dcs;
    _consumeControlString();
    return true;
  }

  /// `ESC 7` Save Cursor (DECSC)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_a7/
  bool _escHandleSaveCursor() {
    handler.saveCursor();
    return true;
  }

  /// `ESC 8` Restore Cursor (DECRC)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_a8/
  bool _escHandleRestoreCursor() {
    handler.restoreCursor();
    return true;
  }

  /// `ESC D` Index (IND)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_cd/
  bool _escHandleIndex() {
    handler.index();
    return true;
  }

  /// `ESC E` Next Line (NEL)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_ce/
  bool _escHandleNextLine() {
    handler.nextLine();
    return true;
  }

  /// `ESC H` Horizontal Tab Set (HTS)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_ch/
  bool _escHandleTabSet() {
    handler.setTapStop();
    return true;
  }

  /// `ESC M` Reverse Index (RI)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_cm/
  bool _escHandleReverseIndex() {
    handler.reverseIndex();
    return true;
  }

  bool _escHandleDesignateCharset0() {
    if (_queue.isEmpty) return false;
    int name = _queue.consume();
    handler.designateCharset(0, name);
    return true;
  }

  bool _escHandleDesignateCharset1() {
    if (_queue.isEmpty) return false;
    int name = _queue.consume();
    handler.designateCharset(1, name);
    return true;
  }

  /// `ESC >` Reset Application Keypad Mode (DECKPNM)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_x3c_greater_than/
  bool _escHandleSetAppKeypadMode() {
    handler.setAppKeypadMode(true);
    return true;
  }

  /// `ESC =` Set Application Keypad Mode (DECKPAM)
  ///
  /// https://terminalguide.namepad.de/seq/a_esc_x3d_equals/
  bool _escHandleResetAppKeypadMode() {
    handler.setAppKeypadMode(false);
    return true;
  }

  bool _escHandleCSI() {
    final consumed = _consumeCsi();
    if (!consumed) return false;

    final csiHandler = _csiHandlers[_csi.finalByte];

    if (csiHandler == null) {
      handler.unknownCSI(_csi.finalByte);
    } else {
      csiHandler();
    }

    return true;
  }

  /// The last parsed [_Csi]. This is a mutable singletion by design to reduce
  /// object allocations.
  final _csi = _Csi(finalByte: 0, params: []);

  /// Parse a CSI from the head of the queue. Return false if the CSI isn't
  /// complete. After a CSI is successfully parsed, [_csi] is updated.
  bool _consumeCsi() {
    if (_queue.isEmpty) {
      return false;
    }

    _csi.params.clear();
    _csi.subParams.clear();
    _csi.intermediates.clear();

    // test whether the csi has a private prefix (`<`, `=`, `>`, `?`)
    final prefix = _queue.peek();
    if (prefix >= 0x3c && prefix <= Ascii.questionMark) {
      _csi.prefix = prefix;
      _queue.consume();
    } else {
      _csi.prefix = null;
    }

    var param = 0;
    var hasParam = false;
    var isSubParam = false;
    while (true) {
      // The sequence isn't completed, just ignore it.
      if (_queue.isEmpty) {
        return false;
      }

      final char = _queue.consume();

      if (char == Ascii.colon) {
        _csi.add(param, isSubParam);
        hasParam = true;
        isSubParam = true;
        param = 0;
        continue;
      }

      if (char == Ascii.semicolon) {
        _csi.add(param, isSubParam);
        hasParam = false;
        isSubParam = false;
        param = 0;
        continue;
      }

      if (char >= Ascii.num0 && char <= Ascii.num9) {
        hasParam = true;
        param = param * 10 + char - Ascii.num0;
        if (param > _maxCsiParam) {
          param = _maxCsiParam;
        }
        continue;
      }

      if (char >= 0x20 && char <= 0x2f) {
        _csi.intermediates.add(char);
        continue;
      }

      if (char < 0x20) {
        continue;
      }

      if (char >= Ascii.atSign && char <= Ascii.tilde) {
        if (hasParam || _csi.params.isNotEmpty) {
          _csi.add(param, isSubParam);
        }

        _csi.finalByte = char;
        return true;
      }
    }
  }

  late final _csiHandlers = FastLookupTable<_CsiHandler>({
    '`'.codeUnitAt(0): _csiHandleCursorHorizontalAbsolute,
    'a'.codeUnitAt(0): _csiHandleCursorForward,
    'b'.codeUnitAt(0): _csiHandleRepeatPreviousCharacter,
    'c'.codeUnitAt(0): _csiHandleSendDeviceAttributes,
    'd'.codeUnitAt(0): _csiHandleLinePositionAbsolute,
    'e'.codeUnitAt(0): _csiHandleCursorDown,
    'f'.codeUnitAt(0): _csiHandleCursorPosition,
    'g'.codeUnitAt(0): _csiHandelClearTabStop,
    'h'.codeUnitAt(0): _csiHandleMode,
    'l'.codeUnitAt(0): _csiHandleMode,
    'm'.codeUnitAt(0): _csiHandleSgr,
    'n'.codeUnitAt(0): _csiHandleDeviceStatusReport,
    'r'.codeUnitAt(0): _csiHandleSetMargins,
    's'.codeUnitAt(0): _csiHandleSaveCursor,
    't'.codeUnitAt(0): _csiWindowManipulation,
    'u'.codeUnitAt(0): _csiHandleRestoreCursor,
    'A'.codeUnitAt(0): _csiHandleCursorUp,
    'B'.codeUnitAt(0): _csiHandleCursorDown,
    'C'.codeUnitAt(0): _csiHandleCursorForward,
    'D'.codeUnitAt(0): _csiHandleCursorBackward,
    'E'.codeUnitAt(0): _csiHandleCursorNextLine,
    'F'.codeUnitAt(0): _csiHandleCursorPrecedingLine,
    'G'.codeUnitAt(0): _csiHandleCursorHorizontalAbsolute,
    'H'.codeUnitAt(0): _csiHandleCursorPosition,
    'I'.codeUnitAt(0): _csiHandleCursorForwardTab,
    'J'.codeUnitAt(0): _csiHandleEraseDisplay,
    'K'.codeUnitAt(0): _csiHandleEraseLine,
    'L'.codeUnitAt(0): _csiHandleInsertLines,
    'M'.codeUnitAt(0): _csiHandleDeleteLines,
    'P'.codeUnitAt(0): _csiHandleDelete,
    'S'.codeUnitAt(0): _csiHandleScrollUp,
    'T'.codeUnitAt(0): _csiHandleScrollDown,
    'W'.codeUnitAt(0): _csiHandleTabControl,
    'X'.codeUnitAt(0): _csiHandleEraseCharacters,
    'Z'.codeUnitAt(0): _csiHandleCursorBackwardTab,
    '@'.codeUnitAt(0): _csiHandleInsertBlankCharacters,
  });

  /// `ESC [ Ps b` Repeat Previous Character (REP)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sb/
  void _csiHandleRepeatPreviousCharacter() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.repeatPreviousCharacter(amount);
  }

  /// `ESC [ Ps c` Device Attributes (DA)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sc/
  void _csiHandleSendDeviceAttributes() {
    if (_csi.intermediates.isNotEmpty) return;
    switch (_csi.prefix) {
      case Ascii.greaterThan:
        return handler.sendSecondaryDeviceAttributes();
      case Ascii.equal:
        return handler.sendTertiaryDeviceAttributes();
      case null:
        handler.sendPrimaryDeviceAttributes();
    }
  }

  /// `ESC [ Ps d` Cursor Vertical Position Absolute (VPA)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sd/
  void _csiHandleLinePositionAbsolute() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var y = 1;

    if (_csi.params.isNotEmpty) {
      y = _csi.params[0];
      if (y == 0) y = 1;
    }

    handler.setCursorY(y - 1);
  }

  /// `ESC [ Ps ; Ps f` / `ESC [ Ps ; Ps H` Set Cursor Position (CUP / HVP)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sf/
  void _csiHandleCursorPosition() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var row = 1;
    var col = 1;

    if (_csi.params.isNotEmpty && _csi.params[0] > 0) {
      row = _csi.params[0];
    }

    if (_csi.params.length >= 2 && _csi.params[1] > 0) {
      col = _csi.params[1];
    }

    handler.setCursor(col - 1, row - 1);
  }

  /// `ESC [ Ps g` Tab Clear (TBC)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sg/
  void _csiHandelClearTabStop() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var cmd = 0;

    if (_csi.params.isNotEmpty) {
      cmd = _csi.params[0];
    }

    switch (cmd) {
      case 0:
        return handler.clearTabStopUnderCursor();
      case 3:
        return handler.clearAllTabStops();
    }
  }

  /// `ESC [ ? 5 W` Set Tab Every 8 Columns (DECST8C)
  void _csiHandleTabControl() {
    if (_csi.prefix == Ascii.questionMark &&
        _csi.intermediates.isEmpty &&
        _csi.params.length == 1 &&
        _csi.params[0] == 5) {
      handler.resetTabStops();
    }
  }

  /// `ESC [ s` Save Cursor Position (SCOSC)
  void _csiHandleSaveCursor() {
    if (_csi.prefix != null ||
        _csi.intermediates.isNotEmpty ||
        _csi.params.isNotEmpty) {
      return;
    }
    handler.saveCursor();
  }

  /// `ESC [ u` Restore Cursor Position (SCORC)
  void _csiHandleRestoreCursor() {
    if (_csi.prefix != null ||
        _csi.intermediates.isNotEmpty ||
        _csi.params.isNotEmpty) {
      return;
    }
    handler.restoreCursor();
  }

  /// - `ESC [ [ Pm ] h Set Mode (SM)` https://terminalguide.namepad.de/seq/csi_sm/
  /// - `ESC [ ? [ Pm ] h` Set Mode (?) (SM) https://terminalguide.namepad.de/seq/csi_sh__p/
  /// - `ESC [ [ Pm ] l` Reset Mode (RM) https://terminalguide.namepad.de/seq/csi_rm/
  /// - `ESC [ ? [ Pm ] l` Reset Mode (?) (RM) https://terminalguide.namepad.de/seq/csi_sl__p/
  void _csiHandleMode() {
    if (_csi.intermediates.isNotEmpty) return;

    final isEnabled = _csi.finalByte == Ascii.h;

    if (_csi.prefix == Ascii.questionMark) {
      for (var mode in _csi.params) {
        _setDecMode(mode, isEnabled);
      }
    } else if (_csi.prefix == null) {
      for (var mode in _csi.params) {
        _setMode(mode, isEnabled);
      }
    }
  }

  /// `ESC [ [ Ps ] m` Select Graphic Rendition (SGR)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sm/
  void _csiHandleSgr() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) {
      return;
    }

    final params = _csi.params;

    if (params.isEmpty) {
      return handler.resetCursorStyle();
    }

    // This is a workaround for a bug in the analyzer.
    // ignore: dead_code
    for (var i = 0; i < _csi.params.length; i++) {
      final param = params[i];
      final groupEnd = _csi.subParamGroupEnd(i);
      if (groupEnd > i + 1) {
        _sgrWithSubParams(param, i + 1, groupEnd);
        i = groupEnd - 1;
        continue;
      }
      switch (param) {
        case 0:
          handler.resetCursorStyle();
          continue;
        case 1:
          handler.setCursorBold();
          continue;
        case 2:
          handler.setCursorFaint();
          continue;
        case 3:
          handler.setCursorItalic();
          continue;
        case 4:
          handler.setCursorUnderline();
          continue;
        case 5:
          handler.setCursorBlink();
          continue;
        case 7:
          handler.setCursorInverse();
          continue;
        case 8:
          handler.setCursorInvisible();
          continue;
        case 9:
          handler.setCursorStrikethrough();
          continue;

        case 21:
          handler.unsetCursorBold();
          continue;
        case 22:
          handler.unsetCursorBold();
          handler.unsetCursorFaint();
          continue;
        case 23:
          handler.unsetCursorItalic();
          continue;
        case 24:
          handler.unsetCursorUnderline();
          continue;
        case 25:
          handler.unsetCursorBlink();
          continue;
        case 27:
          handler.unsetCursorInverse();
          continue;
        case 28:
          handler.unsetCursorInvisible();
          continue;
        case 29:
          handler.unsetCursorStrikethrough();
          continue;

        case 30:
          handler.setForegroundColor16(NamedColor.black);
          continue;
        case 31:
          handler.setForegroundColor16(NamedColor.red);
          continue;
        case 32:
          handler.setForegroundColor16(NamedColor.green);
          continue;
        case 33:
          handler.setForegroundColor16(NamedColor.yellow);
          continue;
        case 34:
          handler.setForegroundColor16(NamedColor.blue);
          continue;
        case 35:
          handler.setForegroundColor16(NamedColor.magenta);
          continue;
        case 36:
          handler.setForegroundColor16(NamedColor.cyan);
          continue;
        case 37:
          handler.setForegroundColor16(NamedColor.white);
          continue;
        case 38:
          i += _sgrExtendedColor(_ColorTarget.foreground, i);
          continue;
        case 39:
          handler.resetForeground();
          continue;

        case 40:
          handler.setBackgroundColor16(NamedColor.black);
          continue;
        case 41:
          handler.setBackgroundColor16(NamedColor.red);
          continue;
        case 42:
          handler.setBackgroundColor16(NamedColor.green);
          continue;
        case 43:
          handler.setBackgroundColor16(NamedColor.yellow);
          continue;
        case 44:
          handler.setBackgroundColor16(NamedColor.blue);
          continue;
        case 45:
          handler.setBackgroundColor16(NamedColor.magenta);
          continue;
        case 46:
          handler.setBackgroundColor16(NamedColor.cyan);
          continue;
        case 47:
          handler.setBackgroundColor16(NamedColor.white);
          continue;
        case 48:
          i += _sgrExtendedColor(_ColorTarget.background, i);
          continue;
        case 49:
          handler.resetBackground();
          continue;

        case 58:
          i += _sgrExtendedColor(_ColorTarget.underline, i);
          continue;
        case 59:
          continue;

        case 90:
          handler.setForegroundColor16(NamedColor.brightBlack);
          continue;
        case 91:
          handler.setForegroundColor16(NamedColor.brightRed);
          continue;
        case 92:
          handler.setForegroundColor16(NamedColor.brightGreen);
          continue;
        case 93:
          handler.setForegroundColor16(NamedColor.brightYellow);
          continue;
        case 94:
          handler.setForegroundColor16(NamedColor.brightBlue);
          continue;
        case 95:
          handler.setForegroundColor16(NamedColor.brightMagenta);
          continue;
        case 96:
          handler.setForegroundColor16(NamedColor.brightCyan);
          continue;
        case 97:
          handler.setForegroundColor16(NamedColor.brightWhite);
          continue;

        case 100:
          handler.setBackgroundColor16(NamedColor.brightBlack);
          continue;
        case 101:
          handler.setBackgroundColor16(NamedColor.brightRed);
          continue;
        case 102:
          handler.setBackgroundColor16(NamedColor.brightGreen);
          continue;
        case 103:
          handler.setBackgroundColor16(NamedColor.brightYellow);
          continue;
        case 104:
          handler.setBackgroundColor16(NamedColor.brightBlue);
          continue;
        case 105:
          handler.setBackgroundColor16(NamedColor.brightMagenta);
          continue;
        case 106:
          handler.setBackgroundColor16(NamedColor.brightCyan);
          continue;
        case 107:
          handler.setBackgroundColor16(NamedColor.brightWhite);
          continue;

        default:
          handler.unsupportedStyle(param);
          continue;
      }
    }
  }

  /// Applies an SGR whose arguments are colon-separated sub-parameters in
  /// `params[start..end)`, e.g. `4:3` or `38:2::r:g:b`.
  void _sgrWithSubParams(int code, int start, int end) {
    final params = _csi.params;
    switch (code) {
      case 4:
        if (params[start] == 0) {
          handler.unsetCursorUnderline();
        } else {
          handler.setCursorUnderline();
        }
        return;
      case 38:
      case 48:
      case 58:
        final target = code == 38
            ? _ColorTarget.foreground
            : code == 48
                ? _ColorTarget.background
                : _ColorTarget.underline;
        final mode = params[start];
        final count = end - start - 1;
        if (mode == 2 && count >= 3) {
          final rgbStart = count >= 4 ? start + 2 : start + 1;
          _applyRgb(
            target,
            params[rgbStart],
            params[rgbStart + 1],
            params[rgbStart + 2],
          );
        } else if (mode == 5 && count >= 1) {
          _apply256(target, params[start + 1]);
        }
        return;
    }
  }

  /// Applies a semicolon-form extended color (`38;5;n` or `38;2;r;g;b`)
  /// starting at the SGR code at [index]. Returns how many arguments after the
  /// code were consumed, so truncated sequences never read past the end.
  int _sgrExtendedColor(_ColorTarget target, int index) {
    final params = _csi.params;
    final remaining = params.length - index - 1;
    if (remaining < 1) return 0;

    switch (params[index + 1]) {
      case 2:
        if (remaining < 4) return remaining;
        _applyRgb(
          target,
          params[index + 2],
          params[index + 3],
          params[index + 4],
        );
        return 4;
      case 5:
        if (remaining < 2) return remaining;
        _apply256(target, params[index + 2]);
        return 2;
      default:
        return 1;
    }
  }

  void _applyRgb(_ColorTarget target, int r, int g, int b) {
    r = r > 255 ? 255 : r;
    g = g > 255 ? 255 : g;
    b = b > 255 ? 255 : b;
    switch (target) {
      case _ColorTarget.foreground:
        handler.setForegroundColorRgb(r, g, b);
      case _ColorTarget.background:
        handler.setBackgroundColorRgb(r, g, b);
      case _ColorTarget.underline:
        break;
    }
  }

  void _apply256(_ColorTarget target, int index) {
    if (index > 255) return;
    switch (target) {
      case _ColorTarget.foreground:
        handler.setForegroundColor256(index);
      case _ColorTarget.background:
        handler.setBackgroundColor256(index);
      case _ColorTarget.underline:
        break;
    }
  }

  /// `ESC [ Ps n` Device Status Report [Dispatch] (DSR)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sn/
  void _csiHandleDeviceStatusReport() {
    if (_csi.prefix != null ||
        _csi.intermediates.isNotEmpty ||
        _csi.params.isEmpty) {
      return;
    }

    switch (_csi.params[0]) {
      case 5:
        return handler.sendOperatingStatus();
      case 6:
        return handler.sendCursorPosition();
    }
  }

  /// `ESC [ Ps ; Ps r` Set Top and Bottom Margins (DECSTBM)
  ///
  /// https://terminalguide.namepad.de/seq/csi_sr/
  void _csiHandleSetMargins() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    if (_csi.params.length > 2) return;

    var top = 1;
    int? bottom;

    if (_csi.params.isNotEmpty) {
      final p0 = _csi.params[0];
      top = p0 == 0 ? 1 : p0;

      if (_csi.params.length == 2) {
        final p1 = _csi.params[1];
        if (p1 > 0) {
          bottom = p1 - 1;
        }
      }
    }

    handler.setMargins(top - 1, bottom);
  }

  /// `ESC [ Ps t` Window operations [DISPATCH]
  ///
  /// https://terminalguide.namepad.de/seq/csi_st/
  void _csiWindowManipulation() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    // The sequence needs at least one parameter.
    if (_csi.params.isEmpty) {
      return;
    }
    // Most the commands in this group are either of the scope of this package,
    // or should be disabled for security risks.
    switch (_csi.params.first) {
      // Window handling is currently not in the scope of the package.
      case 1: // Restore Terminal Window (show window if minimized)
      case 2: // Minimize Terminal Window
      case 3: // Set Terminal Window Position
      case 4: // Set Terminal Window Size in Pixels
      case 5: // Raise Terminal Window
      case 6: // Lower Terminal Window
      case 7: // Refresh/Redraw Terminal Window
        return;
      case 8: // Set Terminal Window Size (in characters)
        // This CSI contains 2 more parameters: width and height.
        if (_csi.params.length != 3) {
          return;
        }
        final rows = _csi.params[1];
        final cols = _csi.params[2];
        handler.resize(cols, rows);
        return;
      // Window handling is currently no in the scope of the package.
      case 9: // Maximize Terminal Window
      case 10: // Alias: Maximize Terminal Window
      case 11: // Report Terminal Window State
      case 13: // Report Terminal Window Position
      case 14: // Report Terminal Window Size in Pixels
      case 15: // Report Screen Size in Pixels
      case 16: // Report Cell Size in Pixels
        return;
      case 18: // Report Terminal Size (in characters)
        handler.sendSize();
        return;
      // Screen handling is currently no in the scope of the package.
      case 19: // Report Screen Size (in characters)
      // Disabled as these can a security risk.
      case 20: // Get Icon Title
      case 21: // Get Terminal Title
      // Not implemented.
      case 22: // Push Terminal Title
      case 23: // Pop Terminal Title
        return;
      // Unknown CSI.
      default:
        return;
    }
  }

  /// `ESC [ Ps A` Cursor Up (CUU)
  ///
  /// https://terminalguide.namepad.de/seq/csi_ca/
  void _csiHandleCursorUp() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.moveCursorY(-amount);
  }

  /// `ESC [ Ps B` Cursor Down (CUD)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cb/
  void _csiHandleCursorDown() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.moveCursorY(amount);
  }

  /// `ESC [ Ps C` Cursor Right (CUF)
  ///
  /// Cursor Right (CUF)
  void _csiHandleCursorForward() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.moveCursorX(amount);
  }

  /// `ESC [ Ps D` Cursor Left (CUB)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cd/
  void _csiHandleCursorBackward() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.moveCursorX(-amount);
  }

  /// `ESC [ Ps E` Cursor Next Line (CNL)
  ///
  /// https://terminalguide.namepad.de/seq/csi_ce/
  void _csiHandleCursorNextLine() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.cursorNextLine(amount);
  }

  /// `ESC [ Ps F` Cursor Previous Line (CPL)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cf/
  void _csiHandleCursorPrecedingLine() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.cursorPrecedingLine(amount);
  }

  void _csiHandleCursorHorizontalAbsolute() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var x = 1;

    if (_csi.params.isNotEmpty) {
      x = _csi.params[0];
      if (x == 0) x = 1;
    }

    handler.setCursorX(x - 1);
  }

  /// `ESC [ Ps I` Cursor Forward Tabulation (CHT)
  void _csiHandleCursorForwardTab() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.cursorForwardTab(amount);
  }

  /// `ESC [ Ps Z` Cursor Backward Tabulation (CBT)
  void _csiHandleCursorBackwardTab() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.cursorBackwardTab(amount);
  }

  /// ESC [ Ps J Erase Display [Dispatch] (ED)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cj/
  void _csiHandleEraseDisplay() {
    if (_csi.intermediates.isNotEmpty) return;
    if (_csi.prefix != null && _csi.prefix != Ascii.questionMark) return;
    var cmd = 0;

    if (_csi.params.isNotEmpty) {
      cmd = _csi.params[0];
    }

    switch (cmd) {
      case 0:
        return handler.eraseDisplayBelow();
      case 1:
        return handler.eraseDisplayAbove();
      case 2:
        return handler.eraseDisplay();
      case 3:
        return handler.eraseScrollbackOnly();
    }
  }

  /// `ESC [ Ps K` Erase Line [Dispatch] (EL)
  ///
  /// https://terminalguide.namepad.de/seq/csi_ck/
  void _csiHandleEraseLine() {
    if (_csi.intermediates.isNotEmpty) return;
    if (_csi.prefix != null && _csi.prefix != Ascii.questionMark) return;
    var cmd = 0;

    if (_csi.params.isNotEmpty) {
      cmd = _csi.params[0];
    }

    switch (cmd) {
      case 0:
        return handler.eraseLineRight();
      case 1:
        return handler.eraseLineLeft();
      case 2:
        return handler.eraseLine();
    }
  }

  /// `ESC [ Ps L` Insert Line (IL)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cl/
  void _csiHandleInsertLines() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.insertLines(amount);
  }

  /// ESC [ Ps M Delete Line (DL)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cm/
  void _csiHandleDeleteLines() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.deleteLines(amount);
  }

  /// ESC [ Ps P Delete Character (DCH)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cp/
  void _csiHandleDelete() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.deleteChars(amount);
  }

  /// `ESC [ Ps S` Scroll Up (SU)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cs/
  void _csiHandleScrollUp() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.scrollUp(amount);
  }

  /// `ESC [ Ps T `Scroll Down (SD)
  ///
  /// https://terminalguide.namepad.de/seq/csi_ct_1param/
  void _csiHandleScrollDown() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.scrollDown(amount);
  }

  /// `ESC [ Ps X` Erase Character (ECH)
  ///
  /// https://terminalguide.namepad.de/seq/csi_cx/
  void _csiHandleEraseCharacters() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.eraseChars(amount);
  }

  /// `ESC [ Ps @` Insert Blanks (ICH)
  ///
  /// https://terminalguide.namepad.de/seq/csi_x40_at/
  ///
  /// Inserts amount spaces at current cursor position moving existing cell
  /// contents to the right. The contents of the amount right-most columns in
  /// the scroll region are lost. The cursor position is not changed.
  void _csiHandleInsertBlankCharacters() {
    if (_csi.prefix != null || _csi.intermediates.isNotEmpty) return;
    var amount = 1;

    if (_csi.params.isNotEmpty) {
      amount = _csi.params[0];
      if (amount == 0) amount = 1;
    }

    handler.insertBlankChars(amount);
  }

  void _setMode(int mode, bool enabled) {
    switch (mode) {
      case 4:
        return handler.setInsertMode(enabled);
      case 20:
        return handler.setLineFeedMode(enabled);
      default:
        return handler.setUnknownMode(mode, enabled);
    }
  }

  void _setDecMode(int mode, bool enabled) {
    switch (mode) {
      case 1:
        return handler.setCursorKeysMode(enabled);
      case 3:
        return handler.setColumnMode(enabled);
      case 5:
        return handler.setReverseDisplayMode(enabled);
      case 6:
        return handler.setOriginMode(enabled);
      case 7:
        return handler.setAutoWrapMode(enabled);
      case 9:
        return enabled
            ? handler.setMouseMode(MouseMode.clickOnly)
            : handler.setMouseMode(MouseMode.none);
      case 12:
      case 13:
        return handler.setCursorBlinkMode(enabled);
      case 25:
        return handler.setCursorVisibleMode(enabled);
      case 47:
        if (enabled) {
          return handler.useAltBuffer();
        } else {
          return handler.useMainBuffer();
        }
      case 66:
        return handler.setAppKeypadMode(enabled);
      case 1000:
      case 10061000:
        return enabled
            ? handler.setMouseMode(MouseMode.upDownScroll)
            : handler.setMouseMode(MouseMode.none);
      case 1001:
        return enabled
            ? handler.setMouseMode(MouseMode.upDownScroll)
            : handler.setMouseMode(MouseMode.none);
      case 1002:
        return enabled
            ? handler.setMouseMode(MouseMode.upDownScrollDrag)
            : handler.setMouseMode(MouseMode.none);
      case 1003:
        return enabled
            ? handler.setMouseMode(MouseMode.upDownScrollMove)
            : handler.setMouseMode(MouseMode.none);
      case 1004:
        return handler.setReportFocusMode(enabled);
      case 1005:
        return enabled
            ? handler.setMouseReportMode(MouseReportMode.utf)
            : handler.setMouseReportMode(MouseReportMode.normal);
      case 1006:
        return enabled
            ? handler.setMouseReportMode(MouseReportMode.sgr)
            : handler.setMouseReportMode(MouseReportMode.normal);
      case 1007:
        return handler.setAltBufferMouseScrollMode(enabled);
      case 1015:
        return enabled
            ? handler.setMouseReportMode(MouseReportMode.urxvt)
            : handler.setMouseReportMode(MouseReportMode.normal);
      case 1047:
        if (enabled) {
          handler.useAltBuffer();
        } else {
          handler.clearAltBuffer();
          handler.useMainBuffer();
        }
        return;
      case 1048:
        if (enabled) {
          return handler.saveCursor();
        } else {
          return handler.restoreCursor();
        }
      case 1049:
        if (enabled) {
          handler.saveCursor();
          handler.clearAltBuffer();
          handler.useAltBuffer();
        } else {
          handler.useMainBuffer();
          handler.restoreCursor();
        }
        return;
      case 2004:
        return handler.setBracketedPasteMode(enabled);
      default:
        return handler.setUnknownDecMode(mode, enabled);
    }
  }

  /// Parse a OSC sequence from the queue. Returns true if a sequence was
  /// found and handled.
  bool _escHandleOSC() {
    _stringKind = _ControlStringKind.osc;
    _consumeControlString();
    return true;
  }

  void _dispatchOsc(String body) {
    final osc = body.split(';');

    // Common OSCs
    if (osc.length >= 2) {
      final ps = osc[0];
      final pt = osc[1];

      switch (ps) {
        case '0':
          handler.setTitle(pt);
          handler.setIconName(pt);
          return;
        case '1':
          handler.setIconName(pt);
          return;
        case '2':
          handler.setTitle(pt);
          return;
      }
    }

    // Private extensions
    handler.unknownOSC(osc[0], osc.sublist(1));
  }

  _ControlStringKind? _stringKind;
  final _stringBody = StringBuffer();
  bool _stringEscaped = false;
  bool _stringOverflow = false;
  bool _tmuxEnvelope = false;

  void _consumeControlString() {
    while (_queue.isNotEmpty) {
      final char = _queue.consume();
      if (char == Ascii.CAN || char == Ascii.SUB) {
        _resetControlString();
        return;
      }
      if (_stringEscaped) {
        _stringEscaped = false;
        if (char == Ascii.backslash) {
          _finishControlString();
          return;
        }
        if (_tmuxEnvelope && char == Ascii.ESC) {
          _appendControlChar(Ascii.ESC);
          continue;
        }
        _escapeCapability = _stringEscapeCapability;
        _resetControlString();
        _pendingEscape = true;
        if (char != Ascii.ESC) {
          _queue.rollback();
        }
        return;
      }
      if (char == Ascii.ESC) {
        _stringEscapeCapability = osc52Capability?.call();
        _stringEscaped = true;
        continue;
      }
      if (_stringKind == _ControlStringKind.osc && char == Ascii.BEL) {
        _finishControlString();
        return;
      }
      _appendControlChar(char);
    }
  }

  void _appendControlChar(int char) {
    if (_stringOverflow) return;
    if (_stringBody.length >= maxControlStringLength) {
      _stringOverflow = true;
      _stringBody.clear();
      return;
    }
    _stringBody.writeCharCode(char);
    if (_stringKind == _ControlStringKind.dcs && _stringBody.length == 5) {
      _tmuxEnvelope = _stringBody.toString() == 'tmux;';
    }
  }

  void _finishControlString() {
    final kind = _stringKind;
    final body = _stringBody.toString();
    final overflow = _stringOverflow;
    _resetControlString();
    if (overflow) return;
    final authorized = osc52Capability == null ||
        (_escapeCapability != null && _escapeCapability == osc52Capability!());
    if (!authorized &&
        (kind == _ControlStringKind.dcs || body.startsWith('52;'))) {
      return;
    }
    if (kind == _ControlStringKind.osc) {
      _dispatchOsc(body);
    } else if (kind == _ControlStringKind.dcs &&
        _allowTmuxPassthrough &&
        body.startsWith('tmux;\x1b]52;')) {
      final inner = body.substring(5);
      final end = inner.endsWith('\x1b\\')
          ? inner.length - 2
          : inner.endsWith('\x07')
              ? inner.length - 1
              : null;
      if (end == null ||
          RegExp(r'[\x00-\x1f]').hasMatch(inner.substring(2, end))) {
        return;
      }
      final parser = _passthroughParser ??=
          EscapeParser(handler, allowTmuxPassthrough: false);
      parser.reset();
      parser.write(inner);
      parser.reset();
    }
  }

  void _resetControlString() {
    _stringKind = null;
    _stringEscaped = false;
    _stringEscapeCapability = null;
    _stringOverflow = false;
    _tmuxEnvelope = false;
    _stringBody.clear();
  }

  /// Drops incomplete input at a transport/session boundary.
  void reset() {
    _queue.reset();
    _pendingEscape = false;
    _escapeRetry = false;
    _escapeCapability = null;
    _resetControlString();
    _passthroughParser?.reset();
  }
}

enum _ControlStringKind { osc, dcs, other }

const _maxCsiParam = 65535;

enum _ColorTarget { foreground, background, underline }

class _Csi {
  _Csi({
    required this.params,
    required this.finalByte,
    // required this.intermediates,
  });

  int? prefix;

  List<int> params;

  /// Whether `params[i]` was introduced by a colon, i.e. it is a sub-parameter
  /// of the closest preceding non-sub parameter.
  final subParams = <bool>[];

  final intermediates = <int>[];

  int finalByte;

  void add(int param, bool isSubParam) {
    params.add(param);
    subParams.add(isSubParam);
  }

  /// The index just past the sub-parameters that follow `params[index]`.
  int subParamGroupEnd(int index) {
    var end = index + 1;
    while (end < subParams.length && subParams[end]) {
      end++;
    }
    return end;
  }

  // final List<int> intermediates;

  @override
  String toString() {
    return params.join(';') + String.fromCharCode(finalByte);
  }
}

/// Function that handles a sequence of characters that starts with an escape.
/// Returns [true] if the sequence was processed, [false] if it was not.
typedef _EscHandler = bool Function();

typedef _SbcHandler = void Function();

typedef _CsiHandler = void Function();
