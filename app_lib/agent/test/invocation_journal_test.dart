import 'dart:convert';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late InvocationJournal journal;
  const sessionId = 'session';
  const runId = 'run';
  const tool = 'cloud_update';
  const args = '{"target":"fixture"}';
  setUp(() async {
    db = AppDatabase.forTesting();
    journal = InvocationJournal(db);
    await db
        .into(db.agentRunTable)
        .insert(
          AgentRunTableCompanion.insert(
            runId: runId,
            sessionId: sessionId,
            agentId: 'agent',
            requestHash: 'hash',
            requestJson: jsonEncode({'approvalPolicy': 'ask'}),
            status: 'active',
          ),
        );
  });
  tearDown(() => db.close());

  test(
    'a fresh scheduled session loses access when the source grant changes',
    () async {
      await db
          .into(db.agentWorkspaceTable)
          .insert(
            AgentWorkspaceTableCompanion.insert(
              id: 'workspace',
              hostId: 'host',
              rootPath: '/fixture',
              cwd: '/fixture',
            ),
          );
      await db
          .into(db.chatConversationTable)
          .insert(
            ChatConversationTableCompanion.insert(
              id: 'source',
              title: 'schedule source',
              agentId: const Value('agent'),
            ),
          );
      for (final id in ['source', sessionId]) {
        await db
            .into(db.agentWorkspaceBindingTable)
            .insert(
              AgentWorkspaceBindingTableCompanion.insert(
                sessionId: id,
                agentId: 'agent',
                workspaceId: 'workspace',
                grantVersion: 'version',
              ),
            );
      }
      await db
          .into(db.agentScheduleTable)
          .insert(
            AgentScheduleTableCompanion.insert(
              id: 'schedule',
              agentId: 'agent',
              workspaceId: const Value('workspace'),
              configJson: jsonEncode({
                'session': 'source',
                'grant': 'version',
                'requiresConversation': true,
              }),
            ),
          );
      await db
          .into(db.agentOccurrenceTable)
          .insert(
            AgentOccurrenceTableCompanion.insert(
              id: 'occurrence',
              scheduleId: 'schedule',
              scheduledAt: DateTime.now(),
              runId: runId,
              status: 'running',
            ),
          );
      final epoch = await journal.ownerEpoch(runId);
      await journal.checkOwner(runId, epoch);
      final grant = db.update(db.agentWorkspaceBindingTable)
        ..where((g) => g.sessionId.equals('source'));
      await grant.write(
        const AgentWorkspaceBindingTableCompanion(
          grantVersion: Value('replacement'),
        ),
      );
      await expectLater(journal.checkOwner(runId, epoch), throwsStateError);
      await grant.write(
        const AgentWorkspaceBindingTableCompanion(
          grantVersion: Value('version'),
        ),
      );
      await journal.checkOwner(runId, epoch);
      await (db.delete(
        db.chatConversationTable,
      )..where((c) => c.id.equals('source'))).go();
      await expectLater(journal.checkOwner(runId, epoch), throwsStateError);
    },
  );

  test('delayed approval survives 30 seconds and is consumed once', () async {
    final claimed = journal.begin(runId, 'one', tool, args);
    final pending =
        (await journal.pending(sessionId).firstWhere((p) => p.isNotEmpty))
            .single;
    await Future<void>.delayed(const Duration(seconds: 31));
    expect(
      await journal.resolve(pending.id, sessionId: 'foreign', allow: true),
      isFalse,
    );
    expect(
      await journal.resolve(pending.id, sessionId: sessionId, allow: true),
      isTrue,
    );
    expect(
      await journal.resolve(pending.id, sessionId: sessionId, allow: true),
      isFalse,
    );
    expect(await claimed, {'allowed': true});
    await expectLater(
      journal.begin(runId, 'one', tool, '{"target":"other"}'),
      throwsStateError,
    );
    final receipt = ToolInvocationReceipt(
      runId: runId,
      callId: 'one',
      invocationId: 'one',
      toolName: tool,
      arguments: args,
      status: InvocationStatus.succeeded,
      timestamp: DateTime.now(),
      result: 'original result',
    );
    await journal.finish(runId, 'one', receipt);
    final replay = await journal.begin(runId, 'one', tool, args);
    expect(replay['receipt']['result'], 'original result');
    expect(replay.containsKey('allowed'), isFalse);
  }, timeout: const Timeout(Duration(seconds: 45)));

  test(
    'cancel wakes approval waiters and keeps uncertain effects for reconciliation',
    () async {
      final waiting = journal.begin(runId, 'pending', tool, args);
      final pending =
          (await journal.pending(sessionId).firstWhere((p) => p.isNotEmpty))
              .single;
      await journal.prepare(runId, 'read', 'memory_search', '{}');
      expect(await journal.begin(runId, 'read', 'memory_search', '{}'), {
        'allowed': true,
      });
      await journal.endRun(runId);
      expect((await waiting)['denied'], isNotNull);
      expect(
        await journal.resolve(pending.id, sessionId: sessionId, allow: true),
        isFalse,
      );
      final rows = await db.select(db.agentInvocationTable).get();
      expect(
        rows.singleWhere((r) => r.invocationId == 'read').status,
        'outcomeUnknown',
      );
    },
  );
}
