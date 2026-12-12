import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:app_logging/app_logging.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../agent/scoped_skill_catalog.dart';
import '../agent/memory_projection.dart';
import '../agent/agent_plugin_repository.dart';
import 'agent_artifact_store.dart';
import 'workspace_service.dart';
import 'workspace_bookmarks.dart';
import 'workspace_git.dart';
import 'agent_shell_jobs.dart';

enum WorkspaceEditorWrite { unmanaged, committed, conflict }

class AgentWorkspaceRepository {
  AgentWorkspaceRepository(
    this.database, {
    Future<Directory> Function()? applicationSupport,
    this.bookmarks,
  }) : _applicationSupport =
           applicationSupport ?? getApplicationSupportDirectory;

  final AppDatabase database;
  final WorkspaceBookmarks? bookmarks;
  final _pendingScopes = <String, int>{};
  StreamSubscription<void>? _bindingChanges;
  final Future<Directory> Function() _applicationSupport;
  static const localHost = 'local';
  late final artifacts = AgentArtifactStore(database, storeDirectory);
  late final jobs = AgentShellJobs(this);
  late final plugins = AgentPluginRepository(database);

  Future<Map<String, dynamic>> archiveContextPart({
    required String agentId,
    required String sessionId,
    required String workspaceId,
    required String runId,
    required String sourceId,
    required String name,
    required String mediaType,
    required List<int> bytes,
  }) async {
    if (bytes.length > AgentArtifactStore.maxArtifactBytes) {
      throw StateError('Artifact exceeds the size limit');
    }
    final digest = sha256.convert(bytes).toString();
    final existing =
        await (database.select(database.agentArtifactTable)
              ..where(
                (a) =>
                    a.agentId.equals(agentId) &
                    a.sessionId.equals(sessionId) &
                    a.workspaceId.equals(workspaceId) &
                    a.runId.equals(runId) &
                    a.invocationId.equals(sourceId) &
                    a.contentHash.equals(digest) &
                    a.mediaType.equals(mediaType),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) {
      return {
        'id': existing.id,
        'name': existing.name,
        'sizeBytes': existing.sizeBytes,
        'mediaType': existing.mediaType,
        'sha256': digest,
      };
    }
    return artifacts.save(
      agentId: agentId,
      sessionId: sessionId,
      workspaceId: workspaceId,
      hostId: localHost,
      runId: runId,
      invocationId: sourceId,
      name: name,
      mediaType: mediaType,
      bytes: Stream.value(bytes),
    );
  }

  Future<Directory> storeDirectory() async =>
      agentPrivateDirectory(await _applicationSupport(), 'gsmlg-agent');

  /// The ordinary document editor can also open a granted project file.
  /// Resolve its user-selected local URI before routing the save, so a stale
  /// editor buffer cannot overwrite a newer tool edit.
  Future<WorkspaceEditorWrite> writeFromEditor(
    String uri,
    List<int>? original,
    List<int> bytes,
  ) async {
    final selected = Uri.parse(uri);
    if (selected.scheme.isNotEmpty && selected.scheme != 'file') {
      return WorkspaceEditorWrite.unmanaged;
    }
    final file = selected.scheme.isEmpty ? File(uri) : File.fromUri(selected);
    // Keep lexical paths relative to their real ancestors as well as the
    // fully resolved target. This handles OS aliases such as /var on macOS
    // without treating a workspace symlink to an external file as unmanaged.
    final aliases = <String>{p.normalize(file.absolute.path)};
    var ancestor = file.absolute.parent;
    while (true) {
      if (await ancestor.exists()) {
        aliases.add(
          p.join(
            await ancestor.resolveSymbolicLinks(),
            p.relative(file.absolute.path, from: ancestor.path),
          ),
        );
      }
      if (p.equals(ancestor.path, ancestor.parent.path)) break;
      ancestor = ancestor.parent;
    }
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    final target = type == FileSystemEntityType.notFound
        ? p.join(
            await file.parent.resolveSymbolicLinks(),
            p.basename(file.path),
          )
        : await file.resolveSymbolicLinks();
    final storage = await storeDirectory();
    if ([target, ...aliases].any(
      (path) => WorkspaceService.containsProtectedPath(storage.path, path),
    )) {
      throw FileSystemException(
        'Use the owning Agent Home or artifact service to edit this file',
        target,
      );
    }
    final active = database.select(database.agentWorkspaceBindingTable);
    final grants = await active.join([
      innerJoin(
        database.agentWorkspaceTable,
        database.agentWorkspaceTable.id.equalsExp(
          database.agentWorkspaceBindingTable.workspaceId,
        ),
      ),
    ]).get();
    for (final grant in grants) {
      final row = grant.readTable(database.agentWorkspaceTable);
      final roots = [
        row.rootPath,
        ...(jsonDecode(row.allowedRootsJson) as List).cast<String>(),
      ];
      bool contains(String path) =>
          roots.any((r) => p.equals(path, r) || p.isWithin(r, path));
      final enteredPath = aliases.where(contains).firstOrNull;
      if (enteredPath == null && !contains(target)) continue;
      final service = await openWorkspace(row);
      final checkedPath = enteredPath ?? target;
      await service.resolve(checkedPath);
      // Save As replaces the specific file selected by the user. A normal
      // save always uses the revision opened or previously saved by the editor.
      final observed =
          original ??
          (type == FileSystemEntityType.notFound
              ? null
              : await WorkspaceService.readEditableBytes(File(target)));
      final revision = observed == null
          ? WorkspaceService.missingRevision
          : sha256.convert(observed).toString();
      final bom =
          bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf;
      final result = await service.change(
        checkedPath,
        expectedRevision: revision,
        content: (bom ? '\ufeff' : '') + utf8.decode(bytes),
      );
      return result['code'] == 'conflict'
          ? WorkspaceEditorWrite.conflict
          : WorkspaceEditorWrite.committed;
    }
    return WorkspaceEditorWrite.unmanaged;
  }

  /// Export to a newly selected file. Never truncate an existing document or
  /// write a private artifact, projection, or skill through the download UI.
  Future<void> exportArtifact(
    Stream<List<int>> bytes,
    String destination,
  ) async {
    final parent = await Directory(
      p.dirname(destination),
    ).resolveSymbolicLinks();
    final guard = await WorkspaceService.open(
      root: parent,
      protectedRoots: [(await storeDirectory()).path],
    );
    final resolved = await guard.resolve(p.basename(destination));
    final file = File(resolved);
    await file.create(exclusive: true);
    try {
      await bytes.pipe(file.openWrite());
    } catch (_) {
      await file.delete();
      rethrow;
    }
  }

  Future<Directory> applicationWorkspace(String agentId) async {
    final root = await agentPrivateDirectory(
      await _applicationSupport(),
      'gsmlg-projects',
    );
    return agentPrivateDirectory(
      root,
      sha256.convert(utf8.encode(agentId)).toString(),
    );
  }

  Future<Directory> agentHome(String agentId) async {
    final homes = await agentPrivateDirectory(await storeDirectory(), 'homes');
    final home = await agentPrivateDirectory(
      homes,
      sha256.convert(utf8.encode(agentId)).toString(),
    );
    await agentPrivateDirectory(home, 'skills');
    for (final name in [
      'SOUL.md',
      'USER.md',
      'AGENTS.md',
      'MEMORY.md',
      'HEARTBEAT.md',
    ]) {
      final file = File(p.join(home.path, name));
      if (await FileSystemEntity.type(file.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        try {
          await file.create(exclusive: true);
        } on PathExistsException {
          // Another run using the same Agent Home won creation.
        }
      }
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw FileSystemException('Invalid Agent Home entry', file.path);
      }
    }
    return home;
  }

  Future<AgentWorkspaceBindingTableData?> binding(
    String agentId,
    String sessionId,
  ) =>
      (database.select(database.agentWorkspaceBindingTable)..where(
            (t) => t.agentId.equals(agentId) & t.sessionId.equals(sessionId),
          ))
          .getSingleOrNull();

  Future<AgentWorkspaceTableData?> current(
    String agentId,
    String sessionId,
  ) async {
    final binding = await this.binding(agentId, sessionId);
    if (binding == null) return null;
    return (database.select(
      database.agentWorkspaceTable,
    )..where((t) => t.id.equals(binding.workspaceId))).getSingle();
  }

  Future<AgentWorkspaceTableData> bind({
    required String agentId,
    required String sessionId,
    required String root,
    String? cwd,
    List<String> additionalRoots = const [],
    bool retainSessionJobs = false,
    Uint8List? securityBookmark,
    String? reauthorizeGrant,
  }) async {
    // Acquire the capability obtained by the macOS picker before probing the
    // project. A failed bind releases scopes which no committed grant owns.
    final path = p.normalize(root);
    _pendingScopes.update(path, (count) => count + 1, ifAbsent: () => 1);
    try {
      if (securityBookmark != null) {
        _watchBookmarkGrants();
        securityBookmark =
            await bookmarks?.activate(path, securityBookmark) ??
            securityBookmark;
      }
      return await _bind(
        agentId: agentId,
        sessionId: sessionId,
        root: root,
        cwd: cwd,
        additionalRoots: additionalRoots,
        retainSessionJobs: retainSessionJobs,
        securityBookmark: securityBookmark,
        reauthorizeGrant: reauthorizeGrant,
      );
    } finally {
      final remaining = _pendingScopes[path]! - 1;
      if (remaining == 0) {
        _pendingScopes.remove(path);
      } else {
        _pendingScopes[path] = remaining;
      }
      await _releaseUnusedBookmarks();
    }
  }

  Future<AgentWorkspaceTableData> _bind({
    required String agentId,
    required String sessionId,
    required String root,
    required String? cwd,
    required List<String> additionalRoots,
    required bool retainSessionJobs,
    required Uint8List? securityBookmark,
    required String? reauthorizeGrant,
  }) async {
    final guard = await storeDirectory();
    final service = await WorkspaceService.open(
      root: root,
      cwd: cwd,
      additionalRoots: additionalRoots,
      protectedRoots: [guard.path],
    );
    final roots = service.allowedRoots.where((p) => p != service.root).toList()
      ..sort();
    final id = sha256
        .convert(
          utf8.encode(
            jsonEncode([localHost, service.root, service.cwd, roots]),
          ),
        )
        .toString();
    final (row, oldGrant) = await database.transaction(() async {
      final old = await binding(agentId, sessionId);
      if (reauthorizeGrant != null &&
          (old?.workspaceId != id ||
              old?.grantVersion != reauthorizeGrant ||
              securityBookmark == null)) {
        throw StateError(
          'The selected folder must match the original workspace grant',
        );
      }
      await database
          .into(database.agentWorkspaceTable)
          .insert(
            AgentWorkspaceTableCompanion.insert(
              id: id,
              hostId: localHost,
              rootPath: service.root,
              cwd: service.cwd,
              allowedRootsJson: Value(jsonEncode(roots)),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      if (securityBookmark != null) {
        await (database.update(
          database.agentWorkspaceTable,
        )..where((t) => t.id.equals(id))).write(
          AgentWorkspaceTableCompanion(
            securityBookmark: Value(securityBookmark),
          ),
        );
      }
      final row = await (database.select(
        database.agentWorkspaceTable,
      )..where((t) => t.id.equals(id))).getSingle();
      if (bookmarks != null && securityBookmark == null) {
        await _restoreAccess(row);
      }
      if (reauthorizeGrant != null) return (row, null);
      await database
          .into(database.agentWorkspaceBindingTable)
          .insertOnConflictUpdate(
            AgentWorkspaceBindingTableCompanion.insert(
              sessionId: sessionId,
              agentId: agentId,
              workspaceId: row.id,
              grantVersion: newAgentStorageId(),
              retainSessionJobs: Value(retainSessionJobs),
            ),
          );
      return (row, old?.grantVersion);
    });
    if (oldGrant != null) await jobs.revokeGrant(oldGrant);
    return row;
  }

  Future<void> setRetainSessionJobs({
    required String agentId,
    required String sessionId,
    required String grantVersion,
    required bool enabled,
  }) async {
    final updated =
        await (database.update(database.agentWorkspaceBindingTable)..where(
              (b) =>
                  b.agentId.equals(agentId) &
                  b.sessionId.equals(sessionId) &
                  b.grantVersion.equals(grantVersion),
            ))
            .write(
              AgentWorkspaceBindingTableCompanion(
                retainSessionJobs: Value(enabled),
              ),
            );
    if (updated != 1) throw StateError('Workspace grant changed');
    if (!enabled) await jobs.revokeGrant(grantVersion, sessionJobsOnly: true);
  }

  Future<void> unbind(String agentId, String sessionId) async {
    final removed =
        await (database.delete(database.agentWorkspaceBindingTable)..where(
              (t) => t.agentId.equals(agentId) & t.sessionId.equals(sessionId),
            ))
            .goAndReturn();
    for (final grant in removed) {
      await jobs.revokeGrant(grant.grantVersion);
    }
    await _releaseUnusedBookmarks();
  }

  Future<String> gitView(
    String agentId,
    String sessionId,
    String grantVersion, {
    bool patch = false,
  }) async {
    final grant = await binding(agentId, sessionId);
    final workspace = await current(agentId, sessionId);
    if (grant == null ||
        grant.grantVersion != grantVersion ||
        workspace == null ||
        workspace.id != grant.workspaceId) {
      throw StateError('Workspace unavailable');
    }
    final service = await openWorkspace(workspace);
    final view = await WorkspaceGit.inspect(
      service.root,
      patch: patch,
      exclude: [
        for (final path in service.protectedRoots)
          if (WorkspaceService.containsProtectedPath(service.root, path))
            p.split(p.relative(path, from: service.root)).join('/'),
      ],
    );
    if ((await binding(agentId, sessionId))?.grantVersion != grantVersion) {
      throw StateError('Workspace grant changed');
    }
    return view;
  }

  void _watchBookmarkGrants() {
    if (bookmarks == null) return;
    _bindingChanges ??= database
        .tableUpdates(
          TableUpdateQuery.onTable(database.agentWorkspaceBindingTable),
        )
        .asyncMap((_) => _releaseUnusedBookmarks())
        .listen(
          null,
          onError: (Object error, StackTrace trace) {
            AppLogger().e('Failed to release workspace access', error, trace);
          },
        );
  }

  Future<void> _releaseUnusedBookmarks() async {
    final access = bookmarks;
    if (access == null) return;
    // A new binding cannot commit between the ownership snapshot and the
    // native release. Pickers still gathering their grant own a pending scope.
    await database.transaction(() async {
      final active = await database
          .customSelect(
            'SELECT DISTINCT w.root_path FROM agent_workspace_table w '
            'JOIN agent_workspace_binding_table b ON b.workspace_id=w.id',
          )
          .get();
      await access.releaseExcept(
        {
          for (final row in active) row.read<String>('root_path'),
          ..._pendingScopes.keys,
        }.toList(),
      );
    });
  }

  Future<void> close() async {
    await _bindingChanges?.cancel();
    _bindingChanges = null;
    await bookmarks?.releaseExcept(const []);
  }

  Future<void> _restoreAccess(AgentWorkspaceTableData workspace) async {
    final access = bookmarks;
    if (access == null) return;
    final bookmark = workspace.securityBookmark;
    if (bookmark == null) {
      final container = await (await _applicationSupport())
          .resolveSymbolicLinks();
      if (p.equals(container, workspace.rootPath) ||
          p.isWithin(container, workspace.rootPath)) {
        return;
      }
      throw WorkspaceReauthorizationRequired(workspace.rootPath);
    }
    _watchBookmarkGrants();
    final refreshed = await access.activate(workspace.rootPath, bookmark);
    if (refreshed != null) {
      await (database.update(database.agentWorkspaceTable)..where(
            (t) =>
                t.id.equals(workspace.id) & t.securityBookmark.equals(bookmark),
          ))
          .write(
            AgentWorkspaceTableCompanion(securityBookmark: Value(refreshed)),
          );
    }
  }

  Future<WorkspaceService> openWorkspace(
    AgentWorkspaceTableData workspace,
  ) async {
    if (workspace.hostId != localHost) {
      throw StateError('Workspace belongs to another host');
    }
    await _restoreAccess(workspace);
    final granted = (jsonDecode(workspace.allowedRootsJson) as List)
        .cast<String>();
    final service = await WorkspaceService.open(
      root: workspace.rootPath,
      cwd: workspace.cwd,
      additionalRoots: granted,
      protectedRoots: [(await storeDirectory()).path],
    );
    // A persisted root might have been replaced by a symlink since selection.
    if (!p.equals(service.root, workspace.rootPath) ||
        !p.equals(service.cwd, workspace.cwd) ||
        !granted.every(service.allowedRoots.contains)) {
      throw StateError('Workspace grant changed on disk');
    }
    return service;
  }

  Future<Map<String, dynamic>> context(String agentId, String sessionId) async {
    final home = await agentHome(agentId);
    final instructions = <Map<String, dynamic>>[];
    Future<void> include(String label, File file) async {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return;
      }
      final input = await file.open();
      try {
        final bytes = await input.read(16 * 1024 + 1);
        if (bytes.isEmpty) return;
        if (bytes.length > 16 * 1024) {
          throw FileSystemException(
            'Instruction exceeds size limit',
            file.path,
          );
        }
        if (instructions.length >= 32) {
          throw StateError('Too many instruction files');
        }
        instructions.add({
          'source': label,
          'sha256': sha256.convert(bytes).toString(),
          'text': utf8.decode(bytes),
        });
      } finally {
        await input.close();
      }
    }

    for (final name in ['SOUL.md', 'AGENTS.md', 'USER.md']) {
      await include('Agent Home/$name', File(p.join(home.path, name)));
    }
    final manual = await MemoryProjection(database).refresh(agentId, home);
    if (manual.trim().isNotEmpty) {
      instructions.add({
        'source': 'Agent Home/MEMORY.md (handwritten)',
        'sha256': sha256.convert(utf8.encode(manual)).toString(),
        'text': manual,
      });
    }
    final (grant, workspace) = await database.transaction(
      () async => (
        await binding(agentId, sessionId),
        await current(agentId, sessionId),
      ),
    );
    final service = workspace == null ? null : await openWorkspace(workspace);
    final catalog = await ScopedSkillCatalog(database).capture(
      agentId: agentId,
      home: home,
      global: await agentPrivateDirectory(await storeDirectory(), 'skills'),
      workspace: service,
      workspaceId: workspace?.id,
      plugins: await plugins.installed(agentId),
    );
    if (workspace == null || grant == null || service == null) {
      return {'instructions': instructions, 'skills': catalog};
    }
    final parents = <String>[];
    var location = workspace.cwd;
    while (true) {
      parents.add(location);
      if (service.allowedRoots.contains(location)) break;
      location = p.dirname(location);
    }
    for (final dir in parents.reversed) {
      final path = p.join(dir, 'AGENTS.md');
      // Project instructions do not follow links.
      if (await FileSystemEntity.type(path, followLinks: false) ==
          FileSystemEntityType.file) {
        await include(
          'Workspace/${p.relative(path, from: parents.last)}',
          File(await service.resolve(path)),
        );
      }
    }
    return {
      'workspaceId': workspace.id,
      'skills': catalog,
      'grantVersion': grant.grantVersion,
      'retainSessionJobs': grant.retainSessionJobs,
      'revision': workspace.revision,
      'hostId': workspace.hostId,
      'root': workspace.rootPath,
      'cwd': workspace.cwd,
      'instructions': instructions,
    };
  }

  Future<void> checkSkillGrant(
    String agentId,
    String sessionId,
    Map<String, dynamic> context,
    Map skill,
  ) async {
    final agent = await (database.select(
      database.agentDefinitionTable,
    )..where((a) => a.id.equals(agentId))).getSingleOrNull();
    final allowed = agent?.allowedTools;
    if (allowed != null &&
        !(jsonDecode(allowed) as List).contains('read_skill')) {
      throw StateError('Skill permission was revoked');
    }
    if ((skill['source'] as String).startsWith('plugin:')) {
      await plugins.requireActive(agentId, skill['source'] as String);
    }
    if ((skill['source'] as String).startsWith('workspace:') &&
        (await binding(agentId, sessionId))?.grantVersion !=
            context['grantVersion']) {
      throw StateError('Workspace grant changed');
    }
    final id = skill['managedId'] as String?;
    if (id != null) {
      final current =
          await (database.select(database.agentKnowledgeTable)
                ..where((t) => t.agentId.equals(agentId) & t.id.equals(id)))
              .getSingleOrNull();
      if (current == null ||
          (jsonDecode(current.payloadJson) as Map)['enabled'] != true) {
        throw StateError('Skill is disabled');
      }
    }
  }

  Future<Map<String, dynamic>> execute({
    required String agentId,
    required String sessionId,
    required String runId,
    required String invocationId,
    required String workspaceId,
    required int revision,
    required String name,
    required Map<String, dynamic> arguments,
    String? grantVersion,
    Future<void> Function()? checkOwner,
  }) async {
    Future<AgentWorkspaceTableData> checkGrant() async {
      await checkOwner?.call();
      if (grantVersion != null &&
          (await binding(agentId, sessionId))?.grantVersion != grantVersion) {
        throw StateError('Workspace grant revoked or replaced');
      }
      final row = await current(agentId, sessionId);
      if (row == null || row.id != workspaceId || row.revision != revision) {
        throw StateError('Workspace grant changed');
      }
      return row;
    }

    final workspace = await checkGrant();
    final service = await openWorkspace(workspace);
    final path = arguments['path'] as String? ?? '.';
    return switch (name) {
      'list_files' => service.list(
        path,
        limit: arguments['limit'] as int? ?? 100,
      ),
      'search_files' => service.search(
        path,
        arguments['query'] as String,
        limit: arguments['limit'] as int? ?? 50,
      ),
      'read_file' => service.read(
        path,
        startLine: arguments['startLine'] as int? ?? 1,
        lines: arguments['lines'] as int? ?? 200,
        saveArtifact: (file) async {
          await checkGrant();
          return artifacts.save(
            agentId: agentId,
            sessionId: sessionId,
            workspaceId: workspaceId,
            hostId: workspace.hostId,
            runId: runId,
            invocationId: invocationId,
            name: p.basename(file.path),
            mediaType: 'application/octet-stream',
            bytes: file.openRead(),
          );
        },
      ),
      'write_file' || 'edit_file' => service.change(
        path,
        expectedRevision: arguments['expectedRevision'] as String,
        content: name == 'write_file' ? arguments['content'] as String : null,
        find: name == 'edit_file' ? arguments['find'] as String : null,
        replacement: name == 'edit_file'
            ? arguments['replacement'] as String
            : null,
        preview: arguments['preview'] as bool? ?? false,
        checkGrant: () async {
          await checkGrant();
        },
      ),
      _ => throw ArgumentError.value(name, 'name', 'Unknown workspace tool'),
    };
  }
}
