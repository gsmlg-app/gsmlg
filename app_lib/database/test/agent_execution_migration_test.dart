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
    expect(await db.select(db.agentChannelInboxTable).get(), isEmpty);
    expect(await db.select(db.agentGatewayRequestTable).get(), isEmpty);
  });
  test('v26 upgrades preserve binding and add dedup and Gateway request tables',
      () async {
    final db = AppDatabase(NativeDatabase.memory(setup: (old) {
      old.execute(
          'CREATE TABLE agent_channel_binding_table (id TEXT PRIMARY KEY, transport TEXT NOT NULL, subject TEXT NOT NULL,agent_id TEXT NOT NULL,session_id TEXT NOT NULL, workspace_id TEXT, credential_ref TEXT NOT NULL, cursor INTEGER NOT NULL, enabled INTEGER NOT NULL)');
      old.execute(
          "INSERT INTO agent_channel_binding_table VALUES ('c','webhook','{}','a','s',NULL,'vault',14,1)");
      old.execute('CREATE TABLE chat_conversation_table (id TEXT PRIMARY KEY)');
      old.execute('CREATE TABLE agent_workspace_table (id TEXT PRIMARY KEY)');
      old.execute(
          'CREATE TABLE agent_workspace_binding_table (workspace_id TEXT)');
      old.execute(
          'CREATE TABLE agent_schedule_table (id TEXT PRIMARY KEY, config_json TEXT NOT NULL)');
      old.execute(
          'CREATE TABLE agent_occurrence_table (id TEXT PRIMARY KEY, schedule_id TEXT NOT NULL)');
      old.execute('PRAGMA user_version = 26');
    }));
    addTearDown(db.close);
    expect(
        (await db.select(db.agentChannelBindingTable).getSingle()).cursor, 14);
    final entry = AgentChannelInboxTableCompanion.insert(
        id: 'c/u',
        channelId: 'c',
        contentHash: 'hash',
        commandJson: '{}',
        status: 'accepted',
        nextAt: DateTime.now());
    await db.into(db.agentChannelInboxTable).insert(entry);
    await expectLater(db.into(db.agentChannelInboxTable).insert(entry),
        throwsA(isA<SqliteException>()));
    expect(await db.select(db.agentGatewayRequestTable).get(), isEmpty);
  });
  test(
      'v27 restores ownership, leaves legacy bookmarks unset, and fences paired runs',
      () async {
    final db = AppDatabase(NativeDatabase.memory(setup: (old) {
      old.execute("""
        CREATE TABLE chat_conversation_table (id TEXT PRIMARY KEY);
        INSERT INTO chat_conversation_table VALUES ('s'), ('scheduled:o1:session'), ('scheduled:o2:session');
        CREATE TABLE agent_workspace_table (id TEXT PRIMARY KEY);
        CREATE TABLE agent_workspace_binding_table (workspace_id TEXT);
        INSERT INTO agent_workspace_table VALUES ('project');
        CREATE TABLE agent_schedule_table (id TEXT PRIMARY KEY, config_json TEXT NOT NULL);
        INSERT INTO agent_schedule_table VALUES ('fresh','{"session":"s","reuse":false}'),('shared','{"session":"s","reuse":true}');
        CREATE TABLE agent_occurrence_table (id TEXT PRIMARY KEY, schedule_id TEXT NOT NULL);
        INSERT INTO agent_occurrence_table VALUES ('o1','fresh'), ('o2','shared');
        CREATE TABLE agent_run_table (run_id TEXT PRIMARY KEY, session_id TEXT, status TEXT, stop_requested INTEGER DEFAULT 0);
        INSERT INTO agent_run_table (run_id,session_id,status) VALUES ('gateway:r','s','active'),('normal','s','queued');
        CREATE TABLE agent_channel_binding_table (id TEXT PRIMARY KEY, transport TEXT, session_id TEXT);
        INSERT INTO agent_channel_binding_table VALUES ('b','gateway','s');
        CREATE TABLE agent_gateway_request_table (id TEXT PRIMARY KEY,binding_id TEXT);
        INSERT INTO agent_gateway_request_table VALUES ('r','b');
        PRAGMA user_version = 27;
      """);
    }));
    addTearDown(db.close);
    final chats = await db
        .customSelect('SELECT id, internal_owner FROM chat_conversation_table')
        .get();
    expect({
      for (final r in chats)
        r.read<String>('id'): r.readNullable<String>('internal_owner')
    }, {
      's': null,
      'scheduled:o1:session': 's',
      'scheduled:o2:session': null
    });
    expect(
        (await db
                .customSelect(
                    'SELECT security_bookmark FROM agent_workspace_table')
                .getSingle())
            .data['security_bookmark'],
        isNull);
    final runs = await db
        .customSelect(
            'SELECT run_id,status,stop_requested FROM agent_run_table ORDER BY run_id')
        .get();
    expect(
        runs.map(
            (r) => [r.read<String>('status'), r.read<int>('stop_requested')]),
        [
          ['interrupted', 1],
          ['queued', 0]
        ]);
    expect(await db.select(db.agentRunHistoryTable).get(), isEmpty);
    expect(await db.select(db.agentArtifactCleanupTable).get(), isEmpty);
  });
}
