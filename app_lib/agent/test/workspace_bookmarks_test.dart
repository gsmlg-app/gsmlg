import 'dart:io';
import 'dart:typed_data';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _Bookmarks extends WorkspaceBookmarks {
  bool denied = false;
  Uint8List? refreshed;
  final acquired = <List<int>>[];
  List<String> retained = [];

  @override
  Future<Uint8List?> activate(String path, Uint8List bookmark) async {
    if (denied) throw WorkspaceReauthorizationRequired(path);
    acquired.add(bookmark);
    return refreshed;
  }

  @override
  Future<void> releaseExcept(List<String> paths) async {
    retained = [...paths];
  }
}

void main() {
  test(
    'restart restores a project before reading; reauthorization preserves its grant',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'gsmlg-workspace-bookmark',
      );
      addTearDown(() => dir.delete(recursive: true));
      final root = await (await Directory(
        p.join(dir.path, 'external'),
      ).create()).resolveSymbolicLinks();
      final support = await Directory(p.join(dir.path, 'support')).create();
      await File(p.join(root, 'project.txt')).writeAsString('restored');
      final file = File(p.join(dir.path, 'state.sqlite'));
      var db = AppDatabase(NativeDatabase(file));
      var access = _Bookmarks();
      AgentWorkspaceRepository makeRepo() => AgentWorkspaceRepository(
        db,
        bookmarks: access,
        applicationSupport: () async => support,
      );
      var repo = makeRepo();
      final bytes = Uint8List.fromList([11, 22]);
      final original = await repo.bind(
        agentId: 'a',
        sessionId: 's',
        root: root,
        securityBookmark: bytes,
        retainSessionJobs: true,
      );
      final grant = (await repo.binding('a', 's'))!.grantVersion;
      expect(access.retained, [root]);
      await repo.close();
      await db.close();
      expect(access.retained, isEmpty);
      db = AppDatabase(NativeDatabase(file));
      addTearDown(() => db.close());
      access = _Bookmarks()..refreshed = Uint8List.fromList([33]);
      repo = makeRepo();
      Future<Map<String, dynamic>> read() => repo.execute(
        agentId: 'a',
        sessionId: 's',
        runId: 'restored',
        invocationId: 'read',
        workspaceId: original.id,
        revision: original.revision,
        grantVersion: grant,
        name: 'read_file',
        arguments: {'path': 'project.txt'},
      );
      expect((await read())['content'], 'restored');
      expect(access.acquired.single, bytes);
      expect((await repo.current('a', 's'))!.securityBookmark, [33]);
      access
        ..denied = true
        ..refreshed = null;
      await expectLater(
        read(),
        throwsA(isA<WorkspaceReauthorizationRequired>()),
      );
      access.denied = false;
      final other = await (await Directory(
        p.join(dir.path, 'other'),
      ).create()).resolveSymbolicLinks();
      await expectLater(
        repo.bind(
          agentId: 'a',
          sessionId: 's',
          root: other,
          securityBookmark: bytes,
          reauthorizeGrant: grant,
        ),
        throwsStateError,
      );
      expect(access.retained, [root]);
      await repo.bind(
        agentId: 'a',
        sessionId: 's',
        root: root,
        securityBookmark: bytes,
        reauthorizeGrant: grant,
      );
      expect((await repo.binding('a', 's'))!.retainSessionJobs, isTrue);
      expect((await read())['content'], 'restored');
      await repo.bind(
        agentId: 'a',
        sessionId: 'shared',
        root: root,
        securityBookmark: bytes,
      );
      await repo.unbind('a', 's');
      expect(access.retained, [root]);
      expect((await repo.current('a', 'shared'))!.securityBookmark, bytes);
      // Direct conversation/scheduler cleanup must revoke the last grant, too.
      await (db.delete(
        db.agentWorkspaceBindingTable,
      )..where((b) => b.sessionId.equals('shared'))).go();
      expect(
        (await db.select(db.agentWorkspaceTable).getSingle()).securityBookmark,
        isNull,
      );
      await expectLater(
        Stream.periodic(const Duration(milliseconds: 5))
            .firstWhere((_) => access.retained.isEmpty)
            .timeout(const Duration(seconds: 2)),
        completes,
      );
      await repo.close();
    },
  );

  test(
    'legacy external paths require a picker while application-owned paths still open',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'gsmlg-workspace-legacy',
      );
      addTearDown(() => dir.delete(recursive: true));
      final support = await Directory(p.join(dir.path, 'support')).create();
      final external = await Directory(p.join(dir.path, 'external')).create();
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final legacy = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => support,
      );
      final old = await legacy.bind(
        agentId: 'a',
        sessionId: 's',
        root: external.path,
      );
      final repo = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => support,
        bookmarks: _Bookmarks(),
      );
      await expectLater(
        repo.openWorkspace(old),
        throwsA(isA<WorkspaceReauthorizationRequired>()),
      );
      final own = await repo.applicationWorkspace('a');
      final owned = await repo.bind(
        agentId: 'a',
        sessionId: 'private',
        root: own.path,
      );
      expect(
        (await repo.openWorkspace(owned)).root,
        await own.resolveSymbolicLinks(),
      );
    },
  );
}
