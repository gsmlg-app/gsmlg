import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:app_agent/app_agent.dart';
import 'package:app_agent/src/services/session_checkpoint_writer.dart';
import 'package:app_database/app_database.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase db;
  late IncrementalSessionStore store;
  late rt.AgentState state;
  setUp(() {
    db = AppDatabase.forTesting();
    store = ChatStorageRepository(db) as IncrementalSessionStore;
    state = rt.AgentState(sessionId: 's');
  });
  tearDown(() => db.close());

  test(
    'legacy state migrates on write, metadata and append avoid rewriting history',
    () async {
      state.history.messages.add(rt.UserMessage([rt.TextPart('x' * 50000)]));
      await store.saveAgentState('s', jsonEncode(state.toJson()));
      final legacy = await store.readSnapshot('s');
      expect(legacy.chunks, 0);
      final writer = SessionCheckpointWriter(store, state, legacy);
      await writer.save();
      final base = await db.select(db.agentStateChunkTable).getSingle();
      expect(base.payload.length, greaterThan(50000));
      state.metadata['runCheckpoint'] = {'phase': 'generating'};
      await writer.save();
      expect(await db.select(db.agentStateChunkTable).getSingle(), base);
      final head = await db.select(db.agentSessionStateTable).getSingle();
      expect(head.stateJson.length, lessThan(500));
      state.history.messages.add(
        const rt.ModelMessage(model: 'model', textOutput: 'ok'),
      );
      state.usages.add(const rt.ModelUsage(totalTokens: 3));
      await writer.save();
      final rows = await db.select(db.agentStateChunkTable).get();
      expect(rows, hasLength(2));
      expect(rows.first, base);
      expect(rows.last.payload.length, lessThan(500));
      expect(jsonDecode((await store.loadAgentState('s'))!), state.toJson());
      final snapshot = await store.readSnapshot('s');
      final reloaded = rt.AgentState.fromJson(jsonDecode(snapshot.json!));
      final next = SessionCheckpointWriter(store, reloaded, snapshot);
      reloaded.history.messages.add(
        const rt.UserMessage([rt.TextPart('next')]),
      );
      await next.save();
      expect((await store.readSnapshot('s')).chunks, 3);
      await expectLater(writer.save(), throwsStateError);
      expect(jsonDecode((await store.loadAgentState('s'))!), reloaded.toJson());
      await ChatStorageRepository(db).clearConversationMessages('s');
      expect(await db.select(db.agentStateChunkTable).get(), isEmpty);
      expect(await store.loadAgentState('s'), isNull);
      await expectLater(next.save(), throwsStateError);
    },
  );

  test(
    'bounded snapshots compact, replace changed prefixes, and invalidate on full save',
    () async {
      final writer = SessionCheckpointWriter(
        store,
        state,
        await store.readSnapshot('s'),
      );
      for (var i = 0; i <= SessionCheckpointWriter.snapshotInterval; i++) {
        state.history.messages.add(rt.UserMessage([rt.TextPart('input $i')]));
        await writer.save();
      }
      expect((await store.readSnapshot('s')).chunks, 1);
      expect(jsonDecode((await store.loadAgentState('s'))!), state.toJson());
      state.history.messages[0] = const rt.UserMessage([
        rt.TextPart('changed'),
      ]);
      await writer.save();
      expect(jsonDecode((await store.loadAgentState('s'))!), state.toJson());
      await store.saveAgentState('s', '{}');
      expect(await db.select(db.agentStateChunkTable).get(), isEmpty);
      expect(await store.loadAgentState('s'), '{}');
    },
  );

  test(
    'a failed head write rolls back the suffix and can be retried',
    () async {
      final writer = SessionCheckpointWriter(
        store,
        state,
        await store.readSnapshot('s'),
      );
      await writer.save();
      final before = await store.readSnapshot('s');
      state.history.messages.add(rt.UserMessage.text('only once'));
      await db.customStatement('''
      CREATE TRIGGER fail_head BEFORE UPDATE ON agent_session_state_table
      BEGIN SELECT RAISE(ABORT, 'injected checkpoint error'); END
    ''');
      await expectLater(
        writer.save(),
        throwsA(
          predicate((e) => e.toString().contains('injected checkpoint error')),
        ),
      );
      final unchanged = await store.readSnapshot('s');
      expect(unchanged.revision, before.revision);
      expect(unchanged.segments, before.segments);
      await db.customStatement('DROP TRIGGER fail_head');
      await writer.save();
      final after = await store.readSnapshot('s');
      expect(after.chunks, 2);
      expect(after.decode(), state.toJson());
    },
  );

  test(
    'bad index or missing segment never yields a truncated transcript',
    () async {
      final writer = SessionCheckpointWriter(
        store,
        state,
        await store.readSnapshot('s'),
      );
      await writer.save();
      final snap = await store.readSnapshot('s');
      final reformatted = const JsonEncoder.withIndent(
        '  ',
      ).convert(jsonDecode(snap.head!));
      await db.customStatement(
        'UPDATE agent_session_state_table SET state_json = ? WHERE session_id = ?',
        [reformatted, 's'],
      );
      final formatted = await store.readSnapshot('s');
      expect(formatted.decode(), state.toJson());
      await expectLater(
        store.commitDelta('s', (
          expectedRevision: formatted.revision,
          index: 2,
          header: jsonEncode(state.header()),
          payload: '{}',
        )),
        throwsStateError,
      );
      expect((await store.readSnapshot('s')).json, snap.json);
      await db.delete(db.agentStateChunkTable).go();
      await expectLater(store.loadAgentState('s'), throwsStateError);
    },
  );
}
