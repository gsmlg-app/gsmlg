import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/vnc_exceptions.dart';
import 'byte_reader.dart';

/// RFB ClientCutText/ServerCutText, including Extended Clipboard UTF-8 text.
class RfbClipboard {
  RfbClipboard(this._send);

  static const int maxTextLength = 1024 * 1024;
  // The signed wire length includes flags and zlib framing. Keep a separate
  // limit for inflated data.
  static const int _maxExtendedLength = maxTextLength + 1024;
  static const int _text = 1;
  static const int _formats = 0xFFFF;
  static const int _actions = 0xFF000000;
  static const int _caps = 1 << 24;
  static const int _request = 1 << 25;
  static const int _peek = 1 << 26;
  static const int _notify = 1 << 27;
  static const int _provide = 1 << 28;

  final void Function(Uint8List) _send;
  int _peerFlags = 0;
  int _peerTextLimit = 0;
  Uint8List? _localText;

  /// Returns false when the text cannot be encoded for this server.
  bool sendText(String text) {
    final normalized = _toLf(text);
    if (_peerSupports(_text | _provide)) {
      final crlf = normalized.replaceAll('\n', '\r\n');
      final wireText = utf8.encode('$crlf\x00');
      if (wireText.length <= maxTextLength) {
        if (wireText.length <= _peerTextLimit) {
          _localText = wireText;
          _sendProvide(wireText);
          return true;
        }
        if (_peerSupports(_notify)) {
          _localText = wireText;
          _sendExtended(_notify | _text);
          return true;
        }
      }
    }

    if (normalized.codeUnits.any((unit) => unit > 0xFF)) return false;
    _localText = null;
    final length = normalized.length.clamp(0, maxTextLength);
    final bytes = Uint8List(8 + length);
    ByteData.sublistView(bytes)
      ..setUint8(0, 6) // ClientCutText
      ..setInt32(4, length);
    bytes.setRange(8, bytes.length, normalized.codeUnits);
    _send(bytes);
    return true;
  }

  Future<String?> readServerText(BufferedByteReader reader) async {
    await reader.skip(3); // padding
    final length = await reader.readInt32();
    final limit = length < 0 ? _maxExtendedLength : maxTextLength;
    if (length.abs() > limit) {
      throw VncProtocolException(
        'ServerCutText length ${length.abs()} exceeds limit ($limit bytes)',
      );
    }
    final bytes = await reader.readBytes(length.abs());
    if (length >= 0) {
      _localText = null;
      return latin1.decode(bytes);
    }
    return _readExtended(bytes);
  }

  bool _peerSupports(int flags) => (_peerFlags & flags) == flags;

  String? _readExtended(Uint8List bytes) {
    if (bytes.length < 4) {
      throw const VncProtocolException('Truncated Extended Clipboard header');
    }
    final header = ByteData.sublistView(bytes);
    final flags = header.getUint32(0);
    final hasText = (flags & _text) != 0;
    if ((flags & _caps) != 0) {
      var sizeCount = 0;
      for (var bits = flags & _formats; bits != 0; bits &= bits - 1) {
        sizeCount++;
      }
      if (bytes.length != 4 + 4 * sizeCount) {
        throw const VncProtocolException('Invalid Extended Clipboard caps');
      }
      _peerFlags = flags;
      _peerTextLimit = hasText ? header.getUint32(4) : 0;
      // Ask the server to notify before sending any clipboard contents.
      _sendExtended(
        _caps | _text | _request | _peek | _notify | _provide,
        Uint8List(4),
      );
      return null;
    }

    switch (flags & _actions) {
      case _notify:
        _localText = null;
        if (hasText && _peerSupports(_request)) _sendExtended(_request | _text);
      case _request:
        final text = _localText;
        if (hasText && text != null && _peerSupports(_provide)) {
          _sendProvide(text);
        }
      case _peek:
        if (_peerSupports(_notify)) {
          _sendExtended(_notify | (_localText == null ? 0 : _text));
        }
      case _provide:
        if (hasText) {
          final text = _decodeText(bytes);
          _localText = null;
          return text;
        }
    }
    return null;
  }

  static String _decodeText(Uint8List bytes) {
    final inflater = RawZLibFilter.inflateFilter();
    final output = BytesBuilder(copy: false);
    try {
      inflater.process(bytes, 4, bytes.length);
      for (
        var chunk = inflater.processed(end: true);
        chunk != null;
        chunk = inflater.processed(end: true)
      ) {
        if (output.length + chunk.length > maxTextLength + 4) {
          throw const VncProtocolException(
            'Extended Clipboard text exceeds the decompressed size limit',
          );
        }
        output.add(chunk);
      }
      final payload = output.takeBytes();
      if (payload.length < 5) throw const FormatException('Missing text data');
      final length = ByteData.sublistView(payload).getUint32(0);
      if (length == 0 ||
          length > payload.length - 4 ||
          payload[4 + length - 1] != 0) {
        throw const FormatException('Invalid UTF-8 clipboard text length');
      }
      return _toLf(
        utf8.decode(Uint8List.sublistView(payload, 4, 4 + length - 1)),
      );
    } on FormatException catch (error) {
      throw VncProtocolException('Invalid Extended Clipboard data', error);
    }
  }

  static String _toLf(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  void _sendProvide(Uint8List text) {
    final data = Uint8List(4 + text.length);
    ByteData.sublistView(data).setUint32(0, text.length);
    data.setRange(4, data.length, text);
    _sendExtended(_provide | _text, zlib.encode(data));
  }

  void _sendExtended(int flags, [List<int> body = const []]) {
    final bytes = Uint8List(12 + body.length);
    ByteData.sublistView(bytes)
      ..setUint8(0, 6) // ClientCutText
      ..setInt32(4, -(4 + body.length))
      ..setUint32(8, flags);
    bytes.setRange(12, bytes.length, body);
    _send(bytes);
  }
}
