import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

class _UnusedSecrets extends Fake implements SecretReader {}

class _UnusedLocal extends Fake implements LocalLlmGateway {}

class _NoRunner extends Fake implements AgentRunner {}

// Use the real submit/storage path. These tests supply the terminal outcome
// explicitly so they can put two scheduler instances at the same wake instant.
class _Queue extends RunCoordinator {
  _Queue(AppDatabase db) : super(db, _NoRunner());
  @override
  void dispatch(String sessionId) {}
}

void main() {
  test('calendar skips to annual dates and uses cron day alternatives', () {
    DateTime next(String expression, DateTime after) =>
        AgentScheduleClock.nextCron(expression, 'UTC', after);
    expect(
      next('0 9 1 * 1', DateTime.utc(2026, 12, 1, 9)),
      DateTime.utc(2026, 12, 7, 9),
    );
    expect(
      next('0 9 1 * 1', DateTime.utc(2026, 12, 31)),
      DateTime.utc(2027, 1, 1, 9),
    );
    expect(
      next('0 9 * * 1', DateTime.utc(2026, 12, 31)),
      DateTime.utc(2027, 1, 4, 9),
    );
    expect(
      next('0 9 1 * *', DateTime.utc(2026, 12, 7)),
      DateTime.utc(2027, 1, 1, 9),
    );
    expect(next('0 0 29 2 *', DateTime.utc(2025)), DateTime.utc(2028, 2, 29));
    expect(() => next('0 0 31 2 *', DateTime.utc(2026)), throwsFormatException);
  });

  late AppDatabase db;
  late AgentWorkspaceRepository spaces;
  late _Queue queue;
  late AgentScheduler scheduler;
  late DateTime clock;

  setUp(() async {
    clock = DateTime.utc(2026, 12, 11, 23);
    db = AppDatabase.forTesting();
    spaces = AgentWorkspaceRepository(db);
    queue = _Queue(db);
    scheduler = AgentScheduler(db, queue, spaces, now: () => clock);
    await AgentRepository(db).save(
      AgentDefinition(
        id: 'watcher',
        name: 'Watcher',
        config: const ModelConfig(),
        allowedTools: const ['read_file'],
        createdAt: clock,
        updatedAt: clock,
      ),
    );
    await ChatStorageRepository(
      db,
    ).saveConversation(Conversation.create(id: 'source', agentId: 'watcher'));
  });
  tearDown(() async {
    await scheduler.close();
    await queue.close();
    await db.close();
  });

  test(
    'cross-midnight window, catch-up, overlap and duplicate wakes persist one occurrence',
    () async {
      final other = AgentScheduler(db, queue, spaces, now: () => clock);
      addTearDown(other.close);
      await scheduler.configure(
        id: 'night',
        agentId: 'watcher',
        prompt: 'Inspect',
        zone: 'UTC',
        first: clock,
        interval: const Duration(minutes: 10),
        startHour: 22,
        endHour: 6,
        catchUp: false,
        boundSession: 'source',
      );
      await Future.wait([scheduler.tick(), other.tick()]);
      final first = await db.select(db.agentRunTable).getSingle();
      expect(jsonDecode(first.requestJson)['allowedTools'], ['read_file']);
      clock = clock.add(const Duration(minutes: 10));
      await scheduler
          .tick(); // Overlap is disabled while the first run is queued.
      await (db.update(
        db.agentRunTable,
      )).write(const AgentRunTableCompanion(status: Value('completed')));
      clock = clock.add(const Duration(minutes: 12));
      await scheduler.tick(); // The missed occurrence is recorded and skipped.
      clock = DateTime.utc(2026, 12, 12, 12);
      await scheduler.tick(); // Outside the night window.
      expect(
        (await db.select(db.agentOccurrenceTable).get()).map((o) => o.status),
        ['completed', 'skipped', 'skipped', 'skipped'],
      );
      expect(await db.select(db.agentRunTable).get(), hasLength(1));
    },
  );

  test(
    'bounded inference retries share the original deadline and do not rerun delivery',
    () async {
      await scheduler.configure(
        id: 'retry',
        agentId: 'watcher',
        prompt: 'Inspect',
        zone: 'UTC',
        first: clock,
        maxRetries: 1,
        deliveryChannel: 'receiver',
      );
      await scheduler.tick();
      final original = await db.select(db.agentOccurrenceTable).getSingle();
      await (db.update(
        db.agentRunTable,
      )).write(const AgentRunTableCompanion(status: Value('failed')));
      final second = AgentScheduler(db, queue, spaces, now: () => clock);
      addTearDown(second.close);
      await Future.wait([scheduler.tick(), second.tick()]);
      final occurrence = await db.select(db.agentOccurrenceTable).getSingle();
      final retry = jsonDecode(occurrence.resultJson!);
      expect(occurrence.id, original.id);
      expect(occurrence.runId, isNot(original.runId));
      expect(retry['deadline'], jsonDecode(original.resultJson!)['deadline']);
      expect(retry['retries'], 1);
      expect(
        (await db.select(db.agentRunTable).get())
            .map((r) => r.sessionId)
            .toSet(),
        hasLength(1),
      );
      await (db.update(
        db.agentRunTable,
      )).write(const AgentRunTableCompanion(status: Value('failed')));
      await scheduler.tick();
      expect(
        (await db.select(db.agentOccurrenceTable).getSingle()).status,
        'attention',
      );
      final began = Completer<void>(), finish = Completer<String>();
      var count = 0;
      Future<String> send(AgentDeliveryTableData _) async {
        count++;
        began.complete();
        return finish.future;
      }

      scheduler.deliver = send;
      second.deliver = send;
      final sending = scheduler.tick();
      await began.future;
      await second.tick();
      finish.complete('confirmed');
      await sending;
      expect(count, 1);
      expect(
        (await db.select(db.agentDeliveryTable).getSingle()).remoteId,
        'confirmed',
      );
      expect(await db.select(db.agentRunTable).get(), hasLength(2));
    },
  );

  test(
    'source deletion and clear reject queued work and atomically revoke future activity',
    () async {
      final storage = ChatStorageRepository(db);
      await storage.saveConversation(
        Conversation.create(id: 'unrelated', agentId: 'another'),
      );
      await expectLater(
        scheduler.configure(
          id: 'wrong',
          agentId: 'watcher',
          prompt: 'Inspect',
          zone: 'UTC',
          first: clock,
          boundSession: 'unrelated',
        ),
        throwsStateError,
      );
      await expectLater(
        scheduler.configure(
          id: 'missing',
          agentId: 'watcher',
          prompt: 'Inspect',
          zone: 'UTC',
          first: clock,
          boundSession: 'missing',
          reuseSession: true,
        ),
        throwsStateError,
      );
      await scheduler.configure(
        id: 'ok',
        agentId: 'watcher',
        prompt: 'Inspect',
        zone: 'UTC',
        first: clock,
        boundSession: 'source',
        interval: const Duration(minutes: 5),
      );
      await scheduler.tick();
      await expectLater(
        storage.clearConversationMessages('source'),
        throwsStateError,
      );
      await expectLater(storage.deleteConversation('source'), throwsStateError);
      await expectLater(storage.deleteAllConversations(), throwsStateError);
      await expectLater(
        AgentRepository(db).delete('watcher'),
        throwsStateError,
      );
      expect(await storage.loadConversation('unrelated'), isNotNull);
      await (db.update(
        db.agentRunTable,
      )).write(const AgentRunTableCompanion(status: Value('completed')));
      await scheduler.tick();
      await storage.deleteConversation('source');
      expect(
        (await db.select(db.agentScheduleTable).getSingle()).nextAt,
        isNull,
      );
      await expectLater(scheduler.toggle('ok', true), throwsStateError);
      expect(await storage.loadConversation('source'), isNull);
      clock = clock.add(const Duration(hours: 1));
      await scheduler.tick();
      expect(await db.select(db.agentRunTable).get(), hasLength(1));
    },
  );
  test(
    'bound schedule RPC requires a local approval for every mutation even in full access',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'agent-schedule-approval',
      );
      final support = await Directory('${root.path}/support').create();
      final project = await Directory('${root.path}/project').create();
      final workspace = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => support,
      );
      await workspace.bind(
        agentId: 'watcher',
        sessionId: 'source',
        root: project.path,
      );
      final existing = (await AgentRepository(db).get('watcher'))!;
      const tools = {'schedule_create', 'schedule_toggle', 'schedule_delete'};
      await AgentRepository(
        db,
      ).save(existing.copyWith(allowedTools: tools.toList()));
      await db
          .into(db.agentRunTable)
          .insert(
            AgentRunTableCompanion.insert(
              runId: 'review',
              agentId: 'watcher',
              sessionId: 'source',
              status: 'active',
              requestHash: 'review',
              ownerEpoch: const Value(1),
              requestJson: jsonEncode({
                'approvalPolicy': 'fullAccess',
                'allowedTools': tools.toList(),
              }),
            ),
          );
      final journal = InvocationJournal(db);
      final host = AgentServicesServer(
        secrets: _UnusedSecrets(),
        localLlm: _UnusedLocal(),
        data: DatabaseToolDataSource(db),
        workspaces: workspace,
        journal: journal,
      )..scheduler = scheduler;
      final client = AgentServicesClient(
        host.bindRun(
          'review',
          'watcher',
          'source',
          allowedTools: tools,
          ownerEpoch: 1,
        ),
      );
      addTearDown(() async {
        client.close();
        await host.close();
        await root.delete(recursive: true);
      });
      expect((await client.workspaceContext())['scheduleTools'], true);
      Future<Map<String, dynamic>> approved(
        String id,
        String tool,
        Map<String, dynamic> args,
      ) async {
        final waiting = client.beginInvocation(id, tool, jsonEncode(args));
        final approval =
            (await journal.pending('source').firstWhere((p) => p.isNotEmpty))
                .single;
        expect(approval.tool, tool);
        await expectLater(
          client.scheduleOperation(tool, args, id),
          throwsA(anything),
        );
        expect(
          await journal.resolve(approval.id, sessionId: 'source', allow: true),
          true,
        );
        expect((await waiting)['allowed'], true);
        return client.scheduleOperation(tool, args, id);
      }

      final created = await approved('1:create', 'schedule_create', {
        'intervalMinutes': 60,
      });
      final id = created['id'] as String;
      await expectLater(
        client.scheduleOperation('schedule_create', {
          'intervalMinutes': 60,
        }, '1:create'),
        throwsA(anything),
      );
      expect(
        (await db.select(db.agentScheduleTable).getSingle()).workspaceId,
        isNotNull,
      );
      expect(
        (await approved('2:pause', 'schedule_toggle', {
          'id': id,
          'enabled': false,
        }))['enabled'],
        false,
      );
      expect(
        (await approved('3:archive', 'schedule_delete', {
          'id': id,
        }))['archived'],
        true,
      );
      expect(
        (await db.select(db.agentScheduleTable).getSingle()).nextAt,
        isNull,
      );
    },
  );
}
