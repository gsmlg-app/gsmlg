import 'dart:convert';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../models/message.dart';
import '../models/wire_codecs.dart';

/// Immutable snapshots of the non-system messages supplied by a caller. A run
/// stores only the head hash; appending a turn shares all earlier nodes. This
/// also preserves the exact submitted input if the visible chat is edited.
class RunHistory {
  RunHistory(this.db);

  final AppDatabase db;

  static String _encode(Message message) {
    final wire = message.toWire();
    if (message is UserMessage) {
      for (final field in ['imageBytes', 'audioBytes']) {
        final bytes = wire[field] as Uint8List?;
        if (bytes != null) wire[field] = base64Encode(bytes);
      }
      for (final attachment in (wire['attachments'] as List).cast<Map>()) {
        final bytes = attachment['bytes'] as Uint8List?;
        if (bytes != null) attachment['bytes'] = base64Encode(bytes);
      }
    }
    return jsonEncode(wire);
  }

  static Message _decode(String raw) {
    final wire = jsonDecode(raw) as Map<String, dynamic>;
    if (wire['kind'] == 'user') {
      for (final field in ['imageBytes', 'audioBytes']) {
        if (wire[field] case final String encoded) {
          wire[field] = base64Decode(encoded);
        }
      }
      for (final attachment in (wire['attachments'] as List).cast<Map>()) {
        if (attachment['bytes'] case final String encoded) {
          attachment['bytes'] = base64Decode(encoded);
        }
      }
    }
    return messageFromWire(wire);
  }

  /// Called in the same transaction as the run row. Insert only the suffix
  /// following the nearest existing node. Missing roots cannot be committed.
  Future<String> save(String sessionId, List<Message> messages) async {
    final hashes = <String>[];
    for (final message in messages) {
      final previous = hashes.lastOrNull ?? '';
      hashes.add(
        sha256.convert(utf8.encode('$previous:${_encode(message)}')).toString(),
      );
    }
    final table = db.agentRunHistoryTable;
    for (var i = hashes.length - 1; i >= 0; i--) {
      final inserted = await db.customUpdate(
        'INSERT INTO agent_run_history_table(session_id,hash,previous_hash,message_json) '
        'VALUES (?,?,?,?) ON CONFLICT(session_id,hash) DO NOTHING',
        variables: [
          Variable.withString(sessionId),
          Variable.withString(hashes[i]),
          Variable<String>(i == 0 ? null : hashes[i - 1]),
          Variable.withString(_encode(messages[i])),
        ],
        updates: {table},
      );
      if (inserted == 0) break;
    }
    return hashes.last;
  }

  Future<List<Message>> load(String sessionId, Map request) async {
    final inline = [
      for (final raw in request['history'] as List)
        messageFromWire((raw as Map).cast<String, dynamic>()),
    ];
    final head = request['historyHead'] as String?;
    if (head == null) return inline; // Includes pre-v28 inline histories.
    final count = request['historyCount'] as int;
    final rows = await db
        .customSelect(
          'WITH RECURSIVE chain(hash,previous_hash,message_json,depth) AS ('
          'SELECT hash,previous_hash,message_json,1 FROM agent_run_history_table WHERE session_id=? AND hash=? '
          'UNION ALL SELECT p.hash,p.previous_hash,p.message_json,c.depth+1 FROM agent_run_history_table p '
          'JOIN chain c ON p.hash=c.previous_hash WHERE p.session_id=? AND c.depth<?) '
          'SELECT previous_hash,message_json FROM chain ORDER BY depth DESC',
          variables: [
            Variable.withString(sessionId),
            Variable.withString(head),
            Variable.withString(sessionId),
            Variable.withInt(count),
          ],
        )
        .get();
    if (rows.length != count || rows.first.data['previous_hash'] != null) {
      throw StateError('The run history snapshot is incomplete');
    }
    final result = [
      for (final r in rows) _decode(r.read<String>('message_json')),
    ];
    final positions = (request['systemPositions'] as List).cast<int>();
    for (var i = 0; i < inline.length; i++) {
      result.insert(positions[i], inline[i]);
    }
    return result;
  }
}
