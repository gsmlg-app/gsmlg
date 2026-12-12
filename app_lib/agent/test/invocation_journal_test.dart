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
    'three consecutive matching failures record a denial before a fourth dispatch',
    () async {
      const name = 'memory_search';
      const first = '{"query":"term","option":{"a":1,"b":2}}';
      const reordered = '{"option":{"b":2,"a":1},"query":"term"}';
      for (var n = 0; n < 3; n++) {
        final id = '$n:call';
        final args = n.isEven ? first : reordered;
        expect(await journal.begin(runId, id, name, args), {'allowed': true});
        await journal.finish(
          runId,
          id,
          ToolInvocationReceipt(
            runId: runId,
            callId: 'call',
            invocationId: id,
            toolName: name,
            arguments: args,
            status: InvocationStatus.failed,
            result: 'check failed',
            isError: true,
            timestamp: DateTime.now(),
          ),
        );
      }
      final denial = await journal.begin(runId, '3:call', name, reordered);
      expect(denial.containsKey('allowed'), isFalse);
      expect(denial['denied'], contains('Three consecutive'));
      expect(denial['receipt']['errorType'], 'RepeatedToolFailure');
      final saved = await (db.select(
        db.agentInvocationTable,
      )..where((i) => i.invocationId.equals('3:call'))).getSingle();
      expect(saved.status, 'failed');
      expect(jsonDecode(saved.receiptJson!), denial['receipt']);
      final replay = await InvocationJournal(
        db,
      ).begin(runId, '3:call', name, reordered);
      expect(replay['receipt'], denial['receipt']);
      expect(
        await journal.begin(runId, '4:call', name, '{"query":"changed"}'),
        {'allowed': true},
      );
      expect(await journal.begin(runId, '5:call', name, first), {
        'allowed': true,
      });
    },
  );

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

  test(
    'ordinary chat can decide a descendant approval only in its owning session',
    () async {
      for (final (id, parent, session) in [
        ('child', runId, 'inner'),
        ('grandchild', 'child', 'deep'),
        ('foreign', null, 'elsewhere'),
      ]) {
        await db
            .into(db.agentRunTable)
            .insert(
              AgentRunTableCompanion.insert(
                runId: id,
                parentRunId: Value(parent),
                sessionId: session,
                agentId: 'agent',
                requestHash: 'hash',
                requestJson: '{"approvalPolicy":"ask"}',
                status: 'active',
              ),
            );
      }
      final wait = journal.begin('grandchild', 'deep-call', tool, args);
      final foreign = journal.begin('foreign', 'other-call', tool, args);
      final prompt =
          (await journal.pending(sessionId).firstWhere((r) => r.isNotEmpty))
              .single;
      expect(prompt.sessionId, 'deep');
      expect((await journal.pending('inner').first).single.id, prompt.id);
      expect(
        await journal.resolve(prompt.id, sessionId: sessionId, allow: true),
        false,
      );
      expect(
        await journal.resolve(
          prompt.id,
          sessionId: prompt.sessionId,
          allow: true,
        ),
        true,
      );
      expect(await wait, {'allowed': true});
      final other =
          (await journal.pending('elsewhere').firstWhere((r) => r.isNotEmpty))
              .single;
      expect(other.id, isNot(prompt.id));
      await journal.resolve(other.id, sessionId: other.sessionId, allow: false);
      expect((await foreign)['denied'], isNotNull);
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
