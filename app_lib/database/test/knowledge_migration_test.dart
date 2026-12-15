import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('v28 preserves agent knowledge and persists the five v29 sync tables',
      () async {
    final directory = await Directory.systemTemp.createTemp('knowledge-v28-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/app.db');

    // The existing Agent memory store must remain separate from file replicas.
    final old = sqlite3.open(file.path);
    try {
      old.execute("""
        CREATE TABLE agent_knowledge_table (
          agent_id TEXT NOT NULL, id TEXT NOT NULL,
          kind TEXT NOT NULL, scope TEXT NOT NULL, revision INTEGER NOT NULL,
          payload_json TEXT NOT NULL, updated_at INTEGER NOT NULL,
          PRIMARY KEY (agent_id, id)
        );
        INSERT INTO agent_knowledge_table
          VALUES ('agent-1', 'note', 'document', 'private', 7, '{"text":"saved"}', 1767225600);
        PRAGMA user_version = 28;
      """);
    } finally {
      old.close();
    }

    final db = AppDatabase(NativeDatabase(file));
    const path = '资料/Note.md';
    try {
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 30);
      expect(await db.select(db.knowledgeReplicas).get(), isEmpty);
      await db
          .into(db.knowledgeReplicas)
          .insert(KnowledgeReplicasCompanion.insert(
            id: 'r',
            name: 'Team',
            bundle: 'team',
            admin: 'https://admin.invalid',
            s3: 'https://s3.invalid',
            baselineCursor: const Value('next-page'),
          ));
      await db
          .into(db.knowledgeInventory)
          .insert(KnowledgeInventoryCompanion.insert(
            replica: 'r',
            path: path,
            observation: '{"kind":"upsert"}',
          ));
      await db.into(db.knowledgeFiles).insert(KnowledgeFilesCompanion.insert(
            replica: 'r',
            path: path,
            seq: const Value(3),
            dirty: const Value(true),
          ));
      await db
          .into(db.knowledgeIntents)
          .insert(KnowledgeIntentsCompanion.insert(
            replica: 'r',
            path: path,
            requestId: 'request',
            seq: 3,
            commitJson: '{"request_id":"request"}',
            sent: const Value(true),
          ));
      await db
          .into(db.knowledgeObservations)
          .insert(KnowledgeObservationsCompanion.insert(
            replica: 'r',
            operationId: 'operation',
            receipt: const Value('{"committed":true}'),
          ));
    } finally {
      await db.close();
    }

    final reopened = AppDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final prior =
        await reopened.select(reopened.agentKnowledgeTable).getSingle();
    expect(prior.agentId, 'agent-1');
    expect(prior.revision, 7);
    expect(prior.payloadJson, '{"text":"saved"}');
    final replica =
        await reopened.select(reopened.knowledgeReplicas).getSingle();
    expect(replica.baselineCursor, 'next-page');
    expect(replica.cursor, isNull);
    expect(replica.rebuilding, isTrue);
    expect(
        (await reopened.select(reopened.knowledgeInventory).getSingle()).path,
        path);
    final entry = await reopened.select(reopened.knowledgeFiles).getSingle();
    expect(entry.dirty, isTrue);
    expect(entry.rejected, isNull);
    final intent = await reopened.select(reopened.knowledgeIntents).getSingle();
    expect(intent.seq, entry.seq);
    expect(intent.sent, isTrue);
    expect(intent.commitJson, '{"request_id":"request"}');
    final observation =
        await reopened.select(reopened.knowledgeObservations).getSingle();
    expect(observation.operationId, 'operation');
    expect(observation.consumed, isFalse);
    expect(observation.receipt, '{"committed":true}');
  });
}
