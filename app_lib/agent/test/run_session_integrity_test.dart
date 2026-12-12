import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';

class _Recorder implements AgentRunner {
  final histories = <String, List<Message>>{};
  @override
  Stream<ChatAgentEvent> runStream({
    required String agentId,
    required String runId,
    required String sessionId,
    required String userPrompt,
    required ModelConfig modelConfig,
    required List<Message> historyMessages,
    String? instanceId,
    String? generationId,
    CancelToken? cancelToken,
    int maxTurns = 25,
    Set<String>? allowedTools,
    void Function()? onFirstToken,
  }) async* {
    histories[runId] = historyMessages;
    yield AgentRunCompletedEvent(
      runId: runId,
      sessionId: sessionId,
      finalResponse: rt.ModelMessage(
        model: 'fixture',
        textOutput: 'Answer to $userPrompt',
      ),
    );
  }

  @override
  Future<void> stop(String id) async {}
}

void main() {
  late AppDatabase db;
  late RunCoordinator runs;
  late _Recorder runner;
  late AgentWorkspaceRepository workspaces;
  late ChatStorageRepository chats;
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('run-session-test');
    db = AppDatabase(NativeDatabase(File('${temp.path}/session.sqlite')));
    workspaces = AgentWorkspaceRepository(
      db,
      applicationSupport: () async => temp,
    );
    chats = ChatStorageRepository(db, artifacts: workspaces.artifacts);
    runner = _Recorder();
    runs = RunCoordinator(db, runner);
  });
  tearDown(() async {
    await runs.close();
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<void> submit(
    String session,
    String id, {
    List<Message> history = const [],
    String? owner,
    bool defer = false,
  }) => runs.submit(
    sessionId: session,
    runId: id,
    agentId: 'agent',
    internalOwner: owner,
    modelConfig: const ModelConfig(),
    userPrompt: 'Input $id',
    historyMessages: history,
    deferDispatch: defer,
  );

  test(
    'queued runs share immutable history and recover exact system and attachment inputs',
    () async {
      final bytes = Uint8List.fromList(List.generate(8192, (i) => i % 251));
      final image = UserMessage(
        id: 'image',
        content: 'attachment',
        conversationId: 'chat',
        timestamp: DateTime.utc(2026),
        attachments: [ChatAttachment(id: 'f', name: 'first.bin', bytes: bytes)],
      );
      final system = SystemMessage(
        id: 's',
        content: 'system',
        conversationId: 'chat',
        timestamp: DateTime.utc(2026),
      );
      final prefix = <Message>[image, system];
      for (var i = 0; i < 8; i++) {
        prefix.add(
          UserMessage(
            id: 'msg-$i',
            content: 'msg-$i',
            conversationId: 'chat',
            timestamp: DateTime.utc(2026, 1, 1, 0, i),
          ),
        );
        await submit('chat', 'r$i', history: prefix, defer: true);
      }
      await submit('chat', 'r7', history: prefix, defer: true);
      await expectLater(
        submit('chat', 'r7', history: prefix.reversed.toList(), defer: true),
        throwsStateError,
      );
      final rows = await db.select(db.agentRunTable).get();
      expect(rows, hasLength(8));
      for (final r in rows) {
        expect(r.requestJson.length, lessThan(4000));
        expect(r.requestJson, isNot(contains('first.bin')));
      }
      final nodes = await db.select(db.agentRunHistoryTable).get();
      expect(nodes, hasLength(9));
      expect(
        nodes.where((n) => n.messageJson.contains('first.bin')),
        hasLength(1),
      );
      bytes[1] = 255;
      await runs.close();
      runs = RunCoordinator(db, runner);
      await runs.start();
      await runs.observe('r7').drain<void>();
      final input = runner.histories['r7']!;
      expect(input.map((m) => m.id), prefix.map((m) => m.id));
      expect((input.first as UserMessage).attachments.single.bytes![1], 1);
    },
  );

  test(
    'legacy inline requests retain exact retry and queued replay behavior',
    () async {
      final message = UserMessage(
        id: 'old',
        content: 'old body',
        conversationId: 's',
        timestamp: DateTime.utc(2025),
      );
      await submit('s', 'legacy', history: [message], defer: true);
      final row = await db.select(db.agentRunTable).getSingle();
      final request = jsonDecode(row.requestJson) as Map<String, dynamic>;
      request['schemaVersion'] = 1;
      request['history'] = [message.toWire()];
      for (final key in ['historyHead', 'historyCount', 'systemPositions']) {
        request.remove(key);
      }
      final inline = jsonEncode(request);
      await db
          .update(db.agentRunTable)
          .write(
            AgentRunTableCompanion(
              requestJson: Value(inline),
              requestHash: Value(
                sha256.convert(utf8.encode(inline)).toString(),
              ),
            ),
          );
      await db.delete(db.agentRunHistoryTable).go();
      await submit('s', 'legacy', history: [message], defer: true);
      await runs.close();
      runs = RunCoordinator(db, runner);
      await runs.start();
      await runs.observe('legacy').drain<void>();
      expect(runner.histories['legacy'], [message]);
    },
  );

  test(
    'a deleted v27 session cannot replay or recover queued child work after upgrade',
    () async {
      final file = File('${temp.path}/session.sqlite');
      final old = db;
      final oldStore = ChatStorageRepository(old);
      await oldStore.saveConversation(
        Conversation.create(id: 'unrelated', agentId: 'agent'),
      );
      await oldStore.saveConversation(
        Conversation.create(id: 'child', agentId: 'agent'),
      );
      for (final (session, id, status) in [
        ('gone', 'root', 'completed'),
        ('gone', 'queued-root', 'queued'),
        ('child', 'child-run', 'queued'),
        ('unrelated', 'keep', 'completed'),
      ]) {
        await old
            .into(old.agentRunTable)
            .insert(
              AgentRunTableCompanion.insert(
                runId: id,
                sessionId: session,
                agentId: 'agent',
                requestHash: 'fixture',
                requestJson: jsonEncode({
                  'schemaVersion': 1,
                  'agentId': 'agent',
                  'sessionId': session,
                  'userPrompt': 'private $session',
                }),
                status: status,
              ),
            );
      }
      await old
          .into(old.agentChildTable)
          .insert(
            AgentChildTableCompanion.insert(
              id: 'child-task',
              parentRunId: 'root',
              rootRunId: 'root',
              spawnId: 'spawn',
              sessionId: 'child',
              agentId: 'agent',
              role: 'child',
              prompt: 'private child',
              currentRunId: 'child-run',
              depth: 1,
            ),
          );
      await old
          .into(old.agentRunEventTable)
          .insert(
            AgentRunEventTableCompanion.insert(
              runId: 'root',
              ownerEpoch: 1,
              revision: 1,
              eventJson: '{"type":"chunk","text":"private event"}',
            ),
          );
      for (final ddl in [
        'DROP TRIGGER agent_workspace_bookmark_delete',
        'DROP TRIGGER agent_workspace_bookmark_replace',
        'DROP TABLE agent_artifact_cleanup_table',
        'DROP TABLE agent_run_history_table',
        'ALTER TABLE chat_conversation_table DROP COLUMN internal_owner',
        'ALTER TABLE agent_workspace_table DROP COLUMN security_bookmark',
        'PRAGMA user_version=27',
      ]) {
        await old.customStatement(ddl);
      }
      await runs.close();
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      runs = RunCoordinator(db, runner);
      // An observer asking for replay before the first worker wake is protected too.
      expect(await runs.observe('root').toList(), isEmpty);
      await runs.start();
      final rows = await db.select(db.agentRunTable).get();
      expect(
        rows
            .where((r) => r.runId != 'keep')
            .every((r) => r.requestJson == '{"redacted":true}'),
        isTrue,
      );
      expect(
        rows
            .where((r) => r.runId.contains('queued') || r.runId == 'child-run')
            .every((r) => r.status == 'interrupted'),
        isTrue,
      );
      expect(
        rows.singleWhere((r) => r.runId == 'keep').requestJson,
        contains('private unrelated'),
      );
      expect(runner.histories, isEmpty);
      expect(await ChatStorageRepository(db).loadConversation('child'), isNull);
    },
  );

  test(
    'deleting a chat purges owned replay and artifacts while preserving separate conversations and exports',
    () async {
      for (final pair in [
        ('main', null),
        ('hidden', 'main'),
        ('other', null),
      ]) {
        await submit(pair.$1, 'run-${pair.$1}', owner: pair.$2);
        await runs.observe('run-${pair.$1}').drain<void>();
      }
      final stored = await workspaces.artifacts.save(
        agentId: 'agent',
        sessionId: 'hidden',
        workspaceId: 'private',
        hostId: 'local',
        runId: 'run-hidden',
        invocationId: 'archive',
        name: 'copy.txt',
        mediaType: 'text/plain',
        bytes: Stream.value(utf8.encode('private copy')),
      );
      final id = stored['id'] as String;
      final path = File(
        '${(await workspaces.storeDirectory()).path}/artifacts/$id',
      );
      final exported = await path.copy('${temp.path}/export.txt');
      await submit('nested', 'queued-child', owner: 'hidden', defer: true);
      await expectLater(chats.deleteConversation('main'), throwsStateError);
      expect(await path.exists(), true);
      runs.dispatch('nested');
      await runs.observe('queued-child').drain<void>();
      final uploading = Completer<void>();
      final finish = Completer<void>();
      Stream<List<int>> lateBytes() async* {
        yield [1];
        uploading.complete();
        await finish.future;
        yield [2];
      }

      final lateSave = workspaces.artifacts.save(
        agentId: 'agent',
        sessionId: 'hidden',
        workspaceId: 'private',
        hostId: 'local',
        runId: 'run-hidden',
        invocationId: 'late',
        name: 'late.txt',
        mediaType: 'text/plain',
        bytes: lateBytes(),
      );
      await uploading.future;
      await chats.deleteConversation('main');
      final rejected = expectLater(lateSave, throwsStateError);
      finish.complete();
      await rejected;
      expect(await db.select(db.agentArtifactTable).get(), isEmpty);
      expect(await path.exists(), false);
      expect(await exported.readAsString(), 'private copy');
      await expectLater(
        workspaces.artifacts.open(
          id: id,
          agentId: 'agent',
          sessionId: 'hidden',
          workspaceId: 'private',
        ),
        throwsStateError,
      );
      for (final run in ['run-main', 'run-hidden', 'queued-child']) {
        final row = await (db.select(
          db.agentRunTable,
        )..where((r) => r.runId.equals(run))).getSingle();
        expect(jsonDecode(row.requestJson), {'redacted': true});
        expect(await runs.observe(run).toList(), isEmpty);
        expect(await chats.loadConversation(row.sessionId), isNull);
      }
      expect(await runs.observe('run-other').toList(), isNotEmpty);
      expect((await chats.loadConversations()).map((c) => c.id), ['other']);
      await expectLater(submit('main', 'run-main'), throwsStateError);
      await chats.deleteAllConversations();
      expect(await runs.observe('run-other').toList(), isEmpty);
    },
  );

  test(
    'failed private unlink is inaccessible and retryable after restart',
    () async {
      await submit('main', 'run');
      await runs.observe('run').drain<void>();
      final item = await workspaces.artifacts.save(
        agentId: 'agent',
        sessionId: 'main',
        workspaceId: 'scope',
        hostId: 'local',
        runId: 'run',
        invocationId: 'archive',
        name: 'chunk',
        mediaType: 'text/plain',
        bytes: Stream.value([1, 2]),
      );
      final id = item['id'] as String;
      final location =
          '${(await workspaces.storeDirectory()).path}/artifacts/$id';
      await File(location).delete();
      await Directory(location).create();
      await File('$location/block-unlink').writeAsString('fixture');
      await expectLater(
        chats.deleteConversation('main'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await db.select(db.agentArtifactTable).get(), isEmpty);
      expect(
        (await db.select(db.agentArtifactCleanupTable).getSingle()).id,
        id,
      );
      expect(await chats.loadConversation('main'), isNull);
      await Directory(location).delete(recursive: true);
      // A crash after unlink and before acknowledging its receipt is also safe.
      final restored = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      await restored.artifacts.purgeDeletedFiles();
      expect(await db.select(db.agentArtifactCleanupTable).get(), isEmpty);
    },
  );

  test(
    'fresh scheduled sessions stay private and reused sessions remain in chat',
    () async {
      final clock = DateTime.utc(2026);
      final scheduler = AgentScheduler(db, runs, workspaces, now: () => clock);
      addTearDown(scheduler.close);
      await AgentRepository(db).save(
        AgentDefinition(
          id: 'agent',
          name: 'Agent',
          config: const ModelConfig(),
          createdAt: clock,
          updatedAt: clock,
        ),
      );
      await chats.saveConversation(
        Conversation.create(id: 'user-chat', agentId: 'agent'),
      );
      for (final reuse in [false, true]) {
        await scheduler.configure(
          id: 'schedule-$reuse',
          agentId: 'agent',
          prompt: 'Poll',
          zone: 'UTC',
          first: clock,
          boundSession: 'user-chat',
          reuseSession: reuse,
        );
      }
      await scheduler.tick();
      final records = await db.select(db.agentRunTable).get();
      expect(records, hasLength(2));
      for (final r in records) {
        await runs.observe(r.runId).drain<void>();
      }
      final owners = await db.select(db.chatConversationTable).get();
      expect(
        owners.singleWhere((c) => c.id != 'user-chat').internalOwner,
        'user-chat',
      );
      expect(
        owners.singleWhere((c) => c.id == 'user-chat').internalOwner,
        isNull,
      );
      expect((await chats.loadConversations()).map((c) => c.id), ['user-chat']);
    },
  );
}
