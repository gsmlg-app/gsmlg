import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('opens a populated v24 database and preserves prior agent data',
      () async {
    final directory = await Directory.systemTemp.createTemp('agent-v24');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/app.db');
    final old = sqlite3.open(file.path);
    try {
      // Captured from sqlite_schema after e491715b created a fresh database.
      final ddl = jsonDecode(
              await File('test/fixtures/agent_v24_schema.json').readAsString())
          as List;
      for (final sql in ddl.cast<String>()) {
        old.execute(sql);
      }
      old.execute(
          "INSERT INTO chat_conversation_table (id,title,created_at,updated_at) VALUES ('s','Saved',1,1)");
      old.execute(
          "INSERT INTO agent_session_state_table (session_id,state_json) VALUES ('s','{}')");
      old.execute(
          "INSERT INTO agent_memory_table (id,scope,content,content_hash) VALUES ('m','conversation:s','old note','abc')");
      old.execute('PRAGMA user_version = 24');
    } finally {
      old.close();
    }
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(
        (await db.select(db.chatConversationTable).getSingle()).title, 'Saved');
    expect((await db.select(db.agentSessionStateTable).getSingle()).stateJson,
        '{}');
    expect(
        (await db.select(db.agentMemoryTable).getSingle()).content, 'old note');
    expect(await db.select(db.agentRunTable).get(), isEmpty);
    expect(await db.select(db.agentRunEventTable).get(), isEmpty);
    expect(await db.select(db.agentWorkspaceBindingTable).get(), isEmpty);
    expect(await db.select(db.agentScheduleTable).get(), isEmpty);
    expect(await db.select(db.agentDeliveryTable).get(), isEmpty);
    expect(await db.select(db.agentChannelBindingTable).get(), isEmpty);
  });
}
