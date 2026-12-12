import 'dart:io';
import 'dart:convert';
import 'dart:math';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:path/path.dart' as p;

String newAgentStorageId() {
  final random = Random.secure();
  return List.generate(
    20,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// Creates one private storage directory beneath an already trusted directory.
/// Refuses redirected components before reading or writing managed content.
Future<Directory> agentPrivateDirectory(Directory parent, String name) async {
  final canonicalParent = await parent.resolveSymbolicLinks();
  final dir = Directory(p.join(canonicalParent, name));
  if (await FileSystemEntity.type(dir.path, followLinks: false) ==
      FileSystemEntityType.notFound) {
    await dir.create();
  }
  if (await FileSystemEntity.type(dir.path, followLinks: false) !=
          FileSystemEntityType.directory ||
      !p.equals(await dir.resolveSymbolicLinks(), dir.path)) {
    throw FileSystemException('Invalid private directory', dir.path);
  }
  return dir;
}

/// Immutable stored bytes. A read requires the owning agent, session, and
/// workspace. Artifact ids never double as user-controlled file paths.
class AgentArtifactStore {
  AgentArtifactStore(this.database, this.storageDirectory);

  final AppDatabase database;
  final Future<Directory> Function() storageDirectory;
  static const maxArtifactBytes = 128 * 1024 * 1024;

  Future<Directory> _directory() async =>
      agentPrivateDirectory(await storageDirectory(), 'artifacts');

  Future<Map<String, dynamic>> save({
    required String agentId,
    required String sessionId,
    required String workspaceId,
    required String hostId,
    required String runId,
    required String invocationId,
    required String name,
    required String mediaType,
    required Stream<List<int>> bytes,
    String? taskId,
  }) async {
    final id = newAgentStorageId();
    final dir = await _directory();
    final file = File(p.join(dir.path, id));
    await file.create(exclusive: true);
    var size = 0;
    try {
      await bytes
          .map((chunk) {
            size += chunk.length;
            if (size > maxArtifactBytes) {
              throw StateError('Artifact exceeds the size limit');
            }
            return chunk;
          })
          .pipe(file.openWrite());
      final digest = (await sha256.bind(file.openRead()).single).toString();
      await database.transaction(() async {
        // A lost worker's streamed upload can finish after its session was
        // deleted. Check again at publication while holding the writer lock.
        final removed =
            await (database.selectOnly(database.agentRunTable)
                  ..addColumns([database.agentRunTable.runId])
                  ..where(
                    database.agentRunTable.runId.equals(runId) &
                        database.agentRunTable.requestJson.equals(
                          '{"redacted":true}',
                        ),
                  ))
                .getSingleOrNull();
        if (removed != null) throw StateError('Artifact session was deleted');
        await database
            .into(database.agentArtifactTable)
            .insert(
              AgentArtifactTableCompanion.insert(
                id: id,
                agentId: agentId,
                sessionId: sessionId,
                workspaceId: workspaceId,
                hostId: hostId,
                runId: runId,
                taskId: Value(taskId),
                invocationId: invocationId,
                name: name,
                mediaType: mediaType,
                sizeBytes: size,
                contentHash: digest,
              ),
            );
      });
      return {
        'id': id,
        'name': name,
        'mediaType': mediaType,
        'sizeBytes': size,
        'sha256': digest,
      };
    } catch (_) {
      await file.delete();
      rethrow;
    }
  }

  /// Remove access and retain only the opaque unlink receipts in the same
  /// transaction as conversation deletion. A host crash cannot lose a receipt.
  Future<void> forgetSession(String? sessionId) async {
    final artifacts = database.agentArtifactTable;
    final cleanup = database.agentArtifactCleanupTable;
    final query = database.delete(artifacts);
    if (sessionId != null) query.where((a) => a.sessionId.equals(sessionId));
    await database.customUpdate(
      'INSERT OR IGNORE INTO agent_artifact_cleanup_table(id) '
      'SELECT id FROM agent_artifact_table WHERE (? IS NULL OR session_id=?)',
      variables: [Variable<String>(sessionId), Variable<String>(sessionId)],
      updates: {cleanup},
    );
    await query.go();
  }

  /// Unlink only the private objects whose database records have been removed.
  /// A failed unlink leaves its receipt for a later retry, including on restart.
  Future<void> purgeDeletedFiles() async {
    final cleanup = database.agentArtifactCleanupTable;
    final pending = await database.select(cleanup).get();
    if (pending.isEmpty) return;
    final directory = await _directory();
    for (final row in pending) {
      if (RegExp(r'^[0-9a-f]{40}$').hasMatch(row.id)) {
        final file = File(p.join(directory.path, row.id));
        try {
          await file.delete();
        } on PathNotFoundException {
          // A previous cleanup already unlinked this id before a crash.
        }
      }
      await (database.delete(cleanup)..where((r) => r.id.equals(row.id))).go();
    }
  }

  Future<List<AgentArtifactTableData>> list({
    required String agentId,
    required String sessionId,
    required String workspaceId,
  }) =>
      (database.select(database.agentArtifactTable)
            ..where(
              (t) =>
                  t.agentId.equals(agentId) &
                  t.sessionId.equals(sessionId) &
                  t.workspaceId.equals(workspaceId),
            )
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();

  Future<Stream<List<int>>> open({
    required String id,
    required String agentId,
    required String sessionId,
    required String workspaceId,
    int start = 0,
    int? end,
  }) async {
    final row =
        await (database.select(database.agentArtifactTable)..where(
              (t) =>
                  t.id.equals(id) &
                  t.agentId.equals(agentId) &
                  t.sessionId.equals(sessionId) &
                  t.workspaceId.equals(workspaceId),
            ))
            .getSingleOrNull();
    if (row == null || !RegExp(r'^[0-9a-f]{40}$').hasMatch(row.id)) {
      throw StateError('Artifact unavailable');
    }
    final file = File(p.join((await _directory()).path, row.id));
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FileSystemException('Artifact unavailable');
    }
    if (start < 0 || start > row.sizeBytes || end != null && end < start) {
      throw RangeError('Invalid artifact byte range');
    }
    return file.openRead(start, end == null ? null : min(end, row.sizeBytes));
  }

  Future<Map<String, dynamic>> readSlice({
    required String agentId,
    required String sessionId,
    required String workspaceId,
    required Map<String, dynamic> arguments,
  }) async {
    final id = arguments['id'] as String;
    final offset = arguments['offset'] as int? ?? 0;
    final limit = arguments['limit'] as int? ?? 256;
    if (limit < 1 || limit > 1024) throw RangeError.range(limit, 1, 1024);
    final stream = await open(
      id: id,
      agentId: agentId,
      sessionId: sessionId,
      workspaceId: workspaceId,
      start: offset,
      end: offset + limit + 1,
    );
    final bytes = await stream.expand((chunk) => chunk).toList();
    final slice = bytes.take(limit).toList();
    final encoded = arguments['base64'] == true;
    return {
      'id': id,
      'offset': offset,
      if (bytes.length > limit) 'nextOffset': offset + limit,
      'encoding': encoded ? 'base64' : 'utf8',
      'content': encoded
          ? base64Encode(slice)
          : utf8.decode(slice, allowMalformed: true),
    };
  }
}
