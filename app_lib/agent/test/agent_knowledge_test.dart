import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:isolate_orchestrator/isolate_orchestrator.dart';
import 'support/desktop_agent_fixtures.dart';

void main() {
  late AppDatabase db;
  late Directory temp;
  late AgentWorkspaceRepository workspaces;
  late ScopedMemoryProvider memory;
  late AgentLearningService learning;
  const name = 'build-test';
  String body(String revision) =>
      '---\nname: $name\ndescription: Run the fixture check.\n---\n$revision';
  Future<void> source(
    String id,
    String role,
    String text, {
    String session = 's',
    String? metadata,
  }) => db.customStatement(
    'INSERT INTO chat_message_table(id,conversation_id,role,content,agent_metadata) VALUES(?,?,?,?,?)',
    [id, session, role, text, metadata],
  );
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('gsmlg-knowledge-');
    db = AppDatabase.forTesting();
    workspaces = AgentWorkspaceRepository(
      db,
      applicationSupport: () async => temp,
    );
    memory = ScopedMemoryProvider(store: DriftMemoryStore(db));
    learning = AgentLearningService(db, memory, workspaces: workspaces);
    for (final (id, agent) in [('s', 'a'), ('s2', 'b')]) {
      await db.customStatement(
        'INSERT INTO chat_conversation_table(id,title,agent_id) VALUES(?,?,?)',
        [id, id, agent],
      );
    }
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });
  test(
    'persistent memory read and write scopes can be independently revoked',
    () async {
      Future<Map<String, dynamic>> put(String scope) =>
          memory.executeMemoryTool(
            toolName: 'memory_store',
            arguments: {'scope': scope, 'content': 'shared fixture'},
            sessionId: 's',
            agentId: 'a',
          );
      expect((await put('global'))['status'], 'scope_denied');
      await memory.setScopeAccess(
        'a',
        kind: 'global',
        write: true,
        allow: true,
      );
      expect((await put('global'))['status'], 'stored');
      await memory.setScopeAccess(
        'a',
        kind: 'global',
        write: false,
        allow: false,
      );
      memory = ScopedMemoryProvider(store: DriftMemoryStore(db));
      final result = await memory.executeMemoryTool(
        toolName: 'memory_search',
        arguments: {'scope': 'global', 'query': 'fixture'},
        sessionId: 's',
        agentId: 'a',
      );
      expect(result['searchMode'], 'scope_denied');
      expect((await memory.scopeAccess('a')).write, contains('global'));
      expect((await put('agent:b'))['status'], 'scope_denied');
      expect((await memory.scopeAccess('b')).write, isNot(contains('global')));
    },
  );
  test(
    'Agent Home projects only current agent rows; manual notes survive rebuild and deletion',
    () async {
      final home = await workspaces.agentHome('a');
      final file = File(p.join(home.path, 'MEMORY.md'));
      await file.writeAsString('Handwritten note.');
      final store = DriftMemoryStore(db);
      final row = MemoryEntry.create(scope: 'agent:a', content: 'Agent fact.');
      for (final entry in [
        row,
        MemoryEntry.create(scope: 'agent:b', content: 'Private other agent.'),
        MemoryEntry.create(
          scope: 'conversation:s',
          content: 'Private conversation.',
        ),
      ]) {
        await store.store(entry);
      }
      final snapshot = await workspaces.context('a', 's');
      final projected = await file.readAsString();
      expect(projected, contains('Agent fact.'));
      expect(projected, contains('Handwritten note.'));
      expect(projected, isNot(contains('Private')));
      expect(
        jsonEncode(snapshot['instructions']),
        contains('Handwritten note.'),
      );
      expect(
        jsonEncode(snapshot['instructions']),
        isNot(contains('Agent fact.')),
      );
      await store.store(
        row.revise(newState: MemoryEntryState.deleted, actor: 'user'),
      );
      await workspaces.context('a', 's');
      expect(await file.readAsString(), isNot(contains('Agent fact.')));
      expect(await file.readAsString(), contains('Handwritten note.'));
    },
  );
  test(
    'source validation, memory tombstones and scoped transcript search survive collection',
    () async {
      await source('u', 'user', 'Remember that the fixture uses blue');
      await source(
        'other',
        'user',
        'Remember that the private fixture uses orange',
        session: 's2',
      );
      expect(await learning.collect(agentId: 'a', sessionId: 's2'), 0);
      expect(await learning.collect(agentId: 'a', sessionId: 's'), 1);
      var candidate = (await learning.items('a', 'candidate')).single;
      await learning.apply(
        'a',
        candidate['id'],
        expectedRevision: candidate['revision'],
      );
      final result = (await memory.inspect(
        agentId: 'a',
        sessionIds: ['s'],
      )).single;
      expect(result.provenance, 'user_fact');
      expect(result.metadata['sourceMessageId'], 'u');
      await memory.reviseFromInspector(
        agentId: 'a',
        sessionIds: ['s'],
        id: result.id,
        expectedRevision: 1,
        state: MemoryEntryState.deleted,
      );
      await learning.setPolicy('a', LearningPolicy.autoScoped);
      expect(await learning.collect(agentId: 'a', sessionId: 's'), 0);
      expect(
        (await memory.inspect(agentId: 'a', sessionIds: ['s'])).single.isActive,
        isFalse,
      );
      await source('u2', 'user', 'Remember that the fixture uses blue');
      await learning.collect(agentId: 'a', sessionId: 's');
      expect(
        (await memory.inspect(
          agentId: 'a',
          sessionIds: ['s'],
        )).where((m) => m.isActive),
        isEmpty,
      );
      final found = await memory.executeTool(
        toolName: 'session_search',
        agentId: 'a',
        sessionId: 's',
        arguments: {'query': 'fixture'},
      );
      expect(
        (found['results'] as List).map((m) => m['messageId']),
        unorderedEquals(['u', 'u2']),
      );
    },
  );
  test(
    'skill revisions reject stale updates and a restored version is available to a new run',
    () async {
      await source('u', 'user', 'Please record our build steps');
      await source(
        't',
        'tool_response',
        '{"status":"completed","exitCode":0}',
        metadata: const AgentMessageMetadata(
          version: 1,
          toolName: 'exec_command',
          toolCallId: 'call1',
          isError: false,
        ).encode(),
      );
      await source('a1', 'assistant', body('first revision'));
      await learning.collect(agentId: 'a', sessionId: 's');
      final first = (await learning.items('a', 'candidate')).single;
      await learning.apply('a', first['id'], expectedRevision: 1);
      await source('a2', 'assistant', body('changed revision'));
      await learning.collect(agentId: 'a', sessionId: 's');
      final second = (await learning.items(
        'a',
        'candidate',
      )).singleWhere((r) => r['status'] == 'suggested');
      await learning.reviseSkill('a', name, expectedRevision: 1, locked: true);
      await expectLater(
        learning.apply('a', second['id'], expectedRevision: 1),
        throwsStateError,
      );
      await learning.reviseSkill(
        'a',
        name,
        expectedRevision: 2,
        enabled: false,
      );
      expect((await workspaces.context('a', 's'))['skills'], isEmpty);
      await learning.reviseSkill(
        'a',
        name,
        expectedRevision: 3,
        restoreVersion: 1,
      );
      final skill =
          ((await workspaces.context('a', 's'))['skills'] as List).single;
      expect(skill['body'], body('first revision'));
      expect((await workspaces.context('b', 's2'))['skills'], isEmpty);
    },
  );
  test(
    'mixed mobile plugin is snapshotted, revoked and replaced independently of shadowing skills',
    () async {
      final dir = await Directory(p.join(temp.path, 'plugin')).create();
      await File(
        p.join(dir.path, 'plugin.json'),
      ).writeAsString('{"name":"example","version":"1"}');
      final skill = await File(
        p.join(dir.path, 'skills', name, 'SKILL.md'),
      ).create(recursive: true);
      await skill.writeAsString(body('plugin revision'));
      final reference = await File(
        p.join(skill.parent.path, 'references', 'guide.md'),
      ).create(recursive: true);
      await reference.writeAsString('Pinned plugin reference');
      await File(p.join(dir.path, 'mcp.json')).writeAsString(
        jsonEncode({
          'mcpServers': {
            'web': {
              'type': 'http',
              'url': 'https://example.test/mcp',
              'headerRefs': {'Authorization': 'fixture-ref'},
            },
            'local': {'type': 'stdio', 'command': 'never-launched', 'args': []},
          },
        }),
      );
      final plugins = AgentPluginRepository(
        db,
        parser: PluginConsumer(isMobileOverride: true),
      );
      expect(await plugins.install('a', dir.path), 1);
      expect((await plugins.mcpServers('a')).single['name'], 'web');
      final root = await Directory(p.join(temp.path, 'project')).create();
      await workspaces.bind(agentId: 'a', sessionId: 's', root: root.path);
      final local = await File(
        p.join(root.path, '.agents', 'skills', name, 'SKILL.md'),
      ).create(recursive: true);
      await local.writeAsString(body('workspace revision'));
      final captured = await workspaces.context('a', 's');
      final rows = (captured['skills'] as List).cast<Map>();
      expect(rows.map((r) => r['priority']), [3, 0]);
      final registry = SkillRegistry.fromSnapshot(
        rows,
        (id, v) async {
          final r = rows.singleWhere((r) => r['id'] == id && r['version'] == v);
          await workspaces.checkSkillGrant('a', 's', captured, r);
          return r['body'] as String;
        },
        readReference: (id, version, path) async {
          final r = rows.singleWhere(
            (r) => r['id'] == id && r['version'] == version,
          );
          await workspaces.checkSkillGrant('a', 's', captured, r);
          return (r['references'] as Map)[path] as String;
        },
      );
      expect(await registry.readSkillContent(name), body('workspace revision'));
      await skill.writeAsString(body('changed on disk'));
      await reference.writeAsString('Changed on disk');
      final pluginId = rows.last['id'] as String;
      expect(
        await registry.readSkillContent(pluginId),
        body('plugin revision'),
      );
      expect(
        await registry.readSkillContent(
          pluginId,
          resource: 'references/guide.md',
        ),
        'Pinned plugin reference',
      );
      await expectLater(
        registry.readSkillContent(pluginId, resource: '../private'),
        throwsStateError,
      );
      await plugins.change('a', 'example', expectedRevision: 1, enabled: false);
      await expectLater(
        registry.readSkillContent(pluginId, resource: 'references/guide.md'),
        throwsStateError,
      );
      await expectLater(registry.readSkillContent(pluginId), throwsStateError);
      await plugins.change('a', 'example', expectedRevision: 2, enabled: true);
      await expectLater(registry.readSkillContent(pluginId), throwsStateError);
      expect(await plugins.install('a', dir.path, expectedRevision: 3), 4);
      await expectLater(
        plugins.install('a', dir.path, expectedRevision: 3),
        throwsStateError,
      );
      await plugins.change(
        'a',
        'example',
        expectedRevision: 4,
        uninstall: true,
      );
      expect(await AgentPluginRepository(db).installed('a'), isEmpty);
      expect((await workspaces.context('a', 's'))['skills'], hasLength(1));
      expect(await plugins.installed('b'), isEmpty);
    },
  );
  test(
    'explicit and description selections load a pinned skill and advertise only permitted tools to the provider',
    () async {
      final project = await Directory(p.join(temp.path, 'notes')).create();
      final skill = await Directory(
        p.join(project.path, '.agents', 'skills', 'inspect-notes'),
      ).create(recursive: true);
      await File(p.join(skill.path, 'SKILL.md')).writeAsString(
        '---\nname: inspect-notes\ndescription: Inspect weekly release notes\nallowed-tools: [read_file, list_files]\n---\nCheck the release heading against the calendar.',
      );
      await workspaces.bind(agentId: 'a', sessionId: 's', root: project.path);
      final hub = IsolateHub();
      await hub.start();
      final llm = FixtureLlmServer()..mode = 'verified';
      await llm.start();
      final server = AgentServicesServer(
        secrets: FixtureSecrets(),
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        workspaces: workspaces,
      );
      final host = AgentHost(
        logIngest: null,
        hub: hub,
        services: server,
        secrets: FixtureSecrets(),
        loadDefinition: (id) async => AgentDefinition(
          id: id,
          name: id,
          config: const ModelConfig(),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      addTearDown(() async {
        await host.dispose();
        await hub.stop();
        await server.close();
        await llm.close();
      });
      final parent = {'read_skill', 'read_file', 'write_file'};
      for (final (n, input) in [
        r'$inspect-notes please',
        'Please inspect weekly release notes',
      ].indexed) {
        final stream = host.runStream(
          runId: 'verify-skill-$n',
          sessionId: 's',
          agentId: 'a',
          modelConfig: ModelConfig(
            inferenceMode: ChatInferenceMode.remote,
            remoteBaseUrl: llm.baseUrl,
            remoteModel: 'fake-model',
            remoteAccountId: 7,
          ),
          historyMessages: const [],
          userPrompt: input,
          allowedTools: parent,
        );
        final events = await stream.map((e) {
          if (e is ModelTurnCompletedEvent) e.acknowledge();
          if (e is ToolCallCompletedEvent) e.acknowledge();
          return e;
        }).toList();
        expect(events.last, isA<AgentRunCompletedEvent>());
        final request = llm.requests.last;
        expect(
          request['messages'].toString(),
          contains('Check the release heading against the calendar.'),
        );
        expect([
          for (final tool in request['tools'] as List) tool['function']['name'],
        ], unorderedEquals(['read_skill', 'read_file']));
      }
      final restricted = AgentServicesClient(
        server.bindRun(
          'restricted',
          'a',
          's',
          allowedTools: parent,
          userPrompt: r'$inspect-notes',
        ),
      );
      addTearDown(restricted.close);
      // The host also enforces the selected schema if an isolate skips discovery.
      await expectLater(
        restricted.beginInvocation('1:attempt', 'write_file', '{}'),
        throwsA(anything),
      );
      final snapshot = await restricted.workspaceContext();
      expect(
        snapshot['skillTools'],
        unorderedEquals(['read_skill', 'read_file']),
      );
    },
  );
}
