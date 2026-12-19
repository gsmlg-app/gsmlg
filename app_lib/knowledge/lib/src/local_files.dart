part of 'repository.dart';

void _validatePath(String path) {
  final bytes = utf8.encode(path);
  if (bytes.length > 1024 ||
      path.runes.any((r) => r >= 0xd800 && r <= 0xdfff) ||
      RegExp(r'^[A-Za-z]:|[\\\x00]').hasMatch(path) ||
      path.split('/').any((s) => s.isEmpty || s.startsWith('.'))) {
    throw const KnowledgeException('invalid_path');
  }
}

KnowledgeRow _empty(String id, String path) => KnowledgeRow(
  replica: id,
  path: path,
  seq: 0,
  localSize: 0,
  remoteSize: 0,
  downloaded: false,
  dirty: false,
  conflict: false,
  unknownRemote: false,
);

abstract class _LocalFiles {
  AppDatabase get _db;
  Future<Directory> Function() get _root;
  late final Future<Directory> _support = _root();
  Future<ReplicaRow> _replica(String id);
  void _schedule(String id);

  Future<KnowledgeRow?> _file(String id, String path) =>
      (_db.select(_db.knowledgeFiles)
            ..where((f) => f.replica.equals(id) & f.path.equals(path)))
          .getSingleOrNull();

  Future<IntentRow?> _intent(String id, String path) =>
      (_db.select(_db.knowledgeIntents)
            ..where((f) => f.replica.equals(id) & f.path.equals(path)))
          .getSingleOrNull();

  Future<void> _put(KnowledgeRow row) async {
    await _db
        .into(_db.knowledgeFiles)
        .insert(row, mode: InsertMode.insertOrReplace);
  }

  Future<File> _blob(String id, String hash) async {
    if (!Uuid.isValidUUID(fromString: id) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const KnowledgeException('invalid_input');
    }
    return File(p.join((await _support).path, 'gao_knowledge', id, hash));
  }

  Future<File> _temporary(File finalFile) async {
    await finalFile.parent.create(recursive: true);
    return File(p.join(finalFile.parent.path, '.${const Uuid().v4()}.part'));
  }

  Future<bool> _valid(File file, String hash, int size) async =>
      await file.exists() &&
      await file.length() == size &&
      (await sha256.bind(file.openRead()).single).toString() == hash;

  final _lastCleanup = <String, DateTime>{};

  // Only inspect our private, generated file names. An interrupted publish
  // can leave bytes without a row, and a replaced file may still be in use by
  // a conflict, a shared asset or an immutable in-flight upload.
  Future<void> _collectUnused(String id) async {
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(days: 1));
    if (_lastCleanup[id]?.isAfter(cutoff) ?? false) return;
    final directory = Directory(
      p.join((await _support).path, 'gao_knowledge', id),
    );
    if (!await directory.exists()) return;
    final candidates = <File>[];
    final generated = RegExp(r'^(?:[a-f0-9]{64}|\.[a-f0-9-]{36}\.part)$');
    await for (final item in directory.list(followLinks: false)) {
      if (item is File &&
          generated.hasMatch(p.basename(item.path)) &&
          (await item.lastModified()).isBefore(cutoff)) {
        candidates.add(item);
      }
    }
    if (candidates.isNotEmpty) {
      await _db.transaction(() async {
        final files = await (_db.select(
          _db.knowledgeFiles,
        )..where((f) => f.replica.equals(id))).get();
        final intents = await (_db.select(
          _db.knowledgeIntents,
        )..where((i) => i.replica.equals(id))).get();
        final retained = <String?>{
          for (final row in files) ...[
            row.baseHash,
            row.localHash,
            row.remoteHash,
          ],
          for (final intent in intents)
            (jsonDecode(intent.commitJson) as _Json)['sha256'] as String?,
        };
        for (final file in candidates) {
          if (!retained.contains(p.basename(file.path)) &&
              await file.exists() &&
              (await file.lastModified()).isBefore(cutoff)) {
            await file.delete();
          }
        }
      });
    }
    _lastCleanup[id] = now;
  }

  Future<Uint8List> read(
    String id,
    String path, {
    bool remote = false,
    int? expectedSeq,
  }) async {
    final f = await _file(id, path);
    if (f == null || expectedSeq != null && expectedSeq != f.seq) {
      throw const KnowledgeException('revision_conflict');
    }
    final hash = remote ? f.remoteHash : f.localHash;
    if (hash == null || remote && (!f.downloaded || f.unknownRemote)) {
      throw const KnowledgeException('not_found');
    }
    final file = await _blob(id, hash);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (sha256.convert(bytes).toString() == hash) return bytes;
    }
    await (_db.update(_db.knowledgeFiles)
          ..where((t) => t.replica.equals(id) & t.remoteHash.equals(hash)))
        .write(const KnowledgeFilesCompanion(downloaded: Value(false)));
    _schedule(id);
    throw const KnowledgeException('file_error');
  }

  Future<KnowledgeRow> _editable(
    String id,
    String path,
    int expectedSeq,
  ) async {
    _validatePath(path);
    if ((await _replica(id)).cursor == null) {
      throw const KnowledgeException('sync_not_ready');
    }
    final f = await _file(id, path) ?? _empty(id, path);
    final recreating =
        expectedSeq == 0 &&
        f.localHash == null &&
        !f.dirty &&
        f.remoteHash == null;
    if (f.conflict ||
        !recreating && (expectedSeq == 0 || f.seq != expectedSeq)) {
      throw const KnowledgeException('revision_conflict');
    }
    return f;
  }

  Future<void> save(
    String id,
    String path,
    Uint8List bytes, {
    required int expectedSeq,
  }) async {
    _validatePath(path);
    final snapshot = Uint8List.fromList(bytes);
    final hash = sha256.convert(snapshot).toString();
    final target = await _blob(id, hash);
    Future<void> publish() async {
      final tmp = await _temporary(target);
      try {
        await tmp.writeAsBytes(snapshot, flush: true);
        await tmp.rename(target.path);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }

    if (!await _valid(target, hash, snapshot.length)) await publish();
    await _db.transaction(() async {
      final f = await _editable(id, path, expectedSeq);
      // A previous unreferenced blob may have been reclaimed between the
      // initial hash check and this transaction.
      if (!await target.exists()) await publish();
      if (f.localHash == hash) return;
      await _put(
        f.copyWith(
          seq: f.seq + 1,
          rejected: const Value(null),
          localHash: Value(hash),
          localSize: snapshot.length,
          dirty: hash != f.baseHash || await _intent(id, path) != null,
        ),
      );
    });
    _schedule(id);
  }

  Future<void> delete(
    String id,
    String path, {
    required int expectedSeq,
  }) async {
    await _db.transaction(() async {
      final f = await _editable(id, path, expectedSeq);
      if (f.localHash == null) throw const KnowledgeException('not_found');
      if (f.moveFrom != null && f.moveSeq != null) {
        // Cancel an unsent source delete with its destination. A sent one
        // must keep its request ID until we have checked the receipt.
        await (_db.delete(_db.knowledgeIntents)..where(
              (i) =>
                  i.replica.equals(id) &
                  i.path.equals(f.moveFrom!) &
                  i.seq.equals(f.moveSeq!) &
                  i.stageJson.isNull() &
                  i.sent.not(),
            ))
            .go();
      }
      await _put(
        f.copyWith(
          seq: f.seq + 1,
          rejected: const Value(null),
          localHash: const Value(null),
          localSize: 0,
          dirty: f.baseRevision != null || await _intent(id, path) != null,
          moveFrom: const Value(null),
          moveSeq: const Value(null),
        ),
      );
    });
    _schedule(id);
  }

  Future<void> _copy(
    KnowledgeRow from,
    String newPath, {
    bool move = false,
  }) async {
    if (from.localHash == null) throw const KnowledgeException('not_found');
    final dest = await _editable(from.replica, newPath, 0);
    await _put(
      dest.copyWith(
        localHash: Value(from.localHash),
        localSize: from.localSize,
        seq: dest.seq + 1,
        rejected: const Value(null),
        dirty: true,
        moveFrom: Value(move ? from.path : null),
        moveSeq: Value(move ? from.seq : null),
      ),
    );
  }

  Future<void> rename(
    String id,
    String path,
    String newPath, {
    required int expectedSeq,
  }) async {
    await _db.transaction(() async {
      final source = await _editable(id, path, expectedSeq);
      if (await _intent(id, path) != null) {
        throw const KnowledgeException('operation_pending');
      }
      await _copy(source, newPath, move: true);
    });
    _schedule(id);
  }

  Future<void> resolve(
    String id,
    KnowledgeEntry entry,
    KnowledgeResolution resolution, {
    String? newPath,
  }) async {
    await _db.transaction(() async {
      final f = await _file(id, entry.path);
      if (f == null ||
          !f.conflict ||
          f.seq != entry.seq ||
          f.remoteRevision != entry.remoteRevision ||
          f.unknownRemote ||
          f.remoteHash != null && !f.downloaded ||
          await _intent(id, entry.path) != null) {
        throw const KnowledgeException('revision_conflict');
      }
      if (resolution == KnowledgeResolution.both) {
        if (newPath == null) throw const KnowledgeException('invalid_path');
        await _copy(f, newPath);
      }
      final local = resolution == KnowledgeResolution.local;
      await _put(
        f.copyWith(
          seq: f.seq + 1,
          rejected: const Value(null),
          conflict: false,
          baseRevision: Value(f.remoteRevision),
          baseHash: Value(f.remoteHash),
          dirty: local && f.localHash != f.remoteHash,
          localHash: Value(local ? f.localHash : f.remoteHash),
          localSize: local ? f.localSize : f.remoteSize,
          moveFrom: const Value(null),
          moveSeq: const Value(null),
        ),
      );
    });
    _schedule(id);
  }
}
