import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _Unused implements SecretReader, LocalLlmGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory temporary;
  late Directory project;
  late Directory support;
  late WorkspaceService service;
  late AppDatabase db;
  late AgentWorkspaceRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('gsmlg-workspace-');
    project = await Directory(p.join(temporary.path, 'project')).create();
    support = await Directory(p.join(temporary.path, 'support')).create();
    service = await WorkspaceService.open(root: project.path);
    db = AppDatabase.forTesting();
    repository = AgentWorkspaceRepository(
      db,
      applicationSupport: () async => support,
    );
  });
  tearDown(() async {
    await db.close();
    await temporary.delete(recursive: true);
  });

  test(
    'A25 blocks traversal, foreign link ancestors, dangling links and private storage',
    () async {
      final external = await File(
        p.join(support.path, 'private.txt'),
      ).writeAsString('secret');
      await Link(p.join(project.path, 'outside')).create(support.path);
      await Link(
        p.join(project.path, 'dangling'),
      ).create(p.join(support.path, 'missing'));
      for (final path in [
        '../support/private.txt',
        'outside/private.txt',
        'outside/new',
        'dangling',
      ]) {
        await expectLater(
          service.change(path, expectedRevision: 'absent', content: 'replaced'),
          throwsA(isA<FileSystemException>()),
        );
        await expectLater(
          service.read(path),
          throwsA(isA<FileSystemException>()),
        );
      }
      expect(await external.readAsString(), 'secret');
      expect((await service.search('.', 'secret'))['matches'], isEmpty);
      expect(await File(p.join(support.path, 'new')).exists(), isFalse);
      final ws = await repository.bind(
        agentId: 'agent',
        sessionId: 'session',
        root: temporary.path,
      );
      final home = await repository.agentHome('agent');
      for (final name in ['USER.md', 'MEMORY.md', 'skills/new.md']) {
        await expectLater(
          repository.execute(
            agentId: 'agent',
            sessionId: 'session',
            runId: 'r',
            invocationId: 'call',
            workspaceId: ws.id,
            revision: ws.revision,
            name: 'write_file',
            arguments: {
              'path': p.join(home.path, name),
              'expectedRevision': 'absent',
              'content': 'private projection',
            },
          ),
          throwsA(isA<FileSystemException>()),
        );
      }
    },
  );

  test(
    'A26 two callers at same revision, exact-match preview and write, retain BOM and CRLF',
    () async {
      const original = '\ufeffleft\r\nright\r\n';
      await File(
        p.join(project.path, 'file'),
      ).writeAsBytes(utf8.encode(original));
      final opened = await service.read('file');
      expect(opened['content'], original);
      final revision = opened['revision'] as String;
      final preview = await service.change(
        'file',
        expectedRevision: revision,
        find: 'left',
        replacement: 'ready',
        preview: true,
      );
      expect(preview['preview'], '\ufeffready\r\nright\r\n');
      final concurrent = await Future.wait([
        for (final value in ['ready', 'done'])
          service.change(
            'file',
            expectedRevision: revision,
            find: 'left',
            replacement: value,
          ),
      ]);
      expect(concurrent.where((r) => r['code'] == 'conflict'), hasLength(1));
      final saved = await service.read('file');
      expect(
        saved['content'],
        anyOf('\ufeffready\r\nright\r\n', '\ufeffdone\r\nright\r\n'),
      );
      final stale = await service.change(
        'file',
        expectedRevision: revision,
        content: 'late',
      );
      expect(stale['code'], 'conflict');
      final found = await service.search('.', 'right', limit: 1);
      expect((found['matches'] as List).single['line'], 2);
    },
  );

  test(
    'Git view shows staged and working tree changes within a live grant',
    () async {
      Future<void> git(List<String> args) async {
        final result = await Process.run(
          'git',
          args,
          workingDirectory: project.path,
        );
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }

      await git(['init', '-q']);
      final file = File(p.join(project.path, 'tracked.txt'));
      await file.writeAsString('first staged line\n');
      await git(['add', 'tracked.txt']);
      await file.writeAsString('working tree line\n');
      await repository.bind(agentId: 'a', sessionId: 's', root: project.path);
      final grant = (await repository.binding('a', 's'))!.grantVersion;
      expect(
        await repository.gitView('a', 's', grant),
        contains('AM tracked.txt'),
      );
      final patch = await repository.gitView('a', 's', grant, patch: true);
      expect(patch, contains('+first staged line'));
      expect(patch, contains('+working tree line'));
      await repository.unbind('a', 's');
      await expectLater(repository.gitView('a', 's', grant), throwsStateError);
    },
  );

  test(
    'bound host dispatch, instruction versions, revocation and artifact authorization',
    () async {
      final nested = await Directory(p.join(project.path, 'nested')).create();
      await File(
        p.join(project.path, 'AGENTS.md'),
      ).writeAsString('root instructions');
      await File(
        p.join(nested.path, 'AGENTS.md'),
      ).writeAsString('nested instructions');
      final bytes = [0, 1, 254, 255];
      await File(p.join(nested.path, 'image')).writeAsBytes(bytes);
      final ws = await repository.bind(
        agentId: 'a',
        sessionId: 's',
        root: project.path,
        cwd: nested.path,
      );
      final server = AgentServicesServer(
        secrets: _Unused(),
        data: DatabaseToolDataSource(db),
        localLlm: _Unused(),
        workspaces: repository,
      );
      addTearDown(server.close);
      final unbound = AgentServicesClient(server.port);
      final client = AgentServicesClient(server.bindRun('run', 'a', 's'));
      addTearDown(client.close);
      addTearDown(unbound.close);
      await expectLater(
        unbound.workspaceContext(),
        throwsA(isA<RemoteAgentError>()),
      );
      final context = await client.workspaceContext();
      expect(context['workspaceId'], ws.id);
      expect(
        [for (final entry in context['instructions']) entry['text']],
        ['root instructions', 'nested instructions'],
      );
      final executor = ToolExecutor(
        workspaceToolCaller: (name, args, id) =>
            client.executeWorkspace(ws.id, ws.revision, name, args, id),
      );
      final gateway = ToolExecutionGateway(
        toolExecutor: executor,
        allowedTools: {'read_file', 'write_file'},
      );
      expect(
        gateway.getTools(runId: 'run', sessionId: 's').map((t) => t.name),
        unorderedEquals(['read_file', 'write_file']),
      );
      final receipt = await gateway.execute(
        runId: 'run',
        sessionId: 's',
        toolName: 'read_file',
        arguments: {'path': 'image'},
      );
      expect(receipt.metadata['isError'], false);
      final artifact = (await repository.artifacts.list(
        agentId: 'a',
        sessionId: 's',
        workspaceId: ws.id,
      )).single;
      expect(artifact.invocationId, receipt.metadata['invocationId']);
      expect(artifact.invocationId, '0:${receipt.metadata['toolCallId']}');
      final saved = await repository.artifacts.open(
        id: artifact.id,
        agentId: 'a',
        sessionId: 's',
        workspaceId: ws.id,
      );
      expect(await saved.expand((chunk) => chunk).toList(), bytes);
      await expectLater(
        repository.artifacts.open(
          id: artifact.id,
          agentId: 'b',
          sessionId: 's',
          workspaceId: ws.id,
        ),
        throwsA(isA<StateError>()),
      );
      await repository.unbind('a', 's');
      final denied = await gateway.execute(
        runId: 'run',
        sessionId: 's',
        toolName: 'write_file',
        arguments: {
          'path': 'new',
          'content': 'x',
          'expectedRevision': 'absent',
        },
      );
      expect(denied.metadata['isError'], true);
      expect(await File(p.join(nested.path, 'new')).exists(), isFalse);
    },
  );
}
