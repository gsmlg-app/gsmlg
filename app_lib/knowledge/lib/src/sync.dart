part of 'repository.dart';

Never _invalid() => throw const KnowledgeException('invalid_response');

String _string(_Json data, String key) {
  final s = data[key];
  return s is String && s.isNotEmpty ? s : _invalid();
}

void _validateEntry(_Json entry, {bool baseline = false}) {
  _validatePath(_string(entry, 'path'));
  _string(entry, 'operation_id');
  if (!baseline && entry['kind'] == 'delete') return;
  if (entry['kind'] != 'upsert') _invalid();
  _validateFile(entry);
}

void _validateFile(_Json entry) {
  _string(entry, 'revision');
  final size = entry['size'];
  if (size is! int ||
      size < 0 ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(_string(entry, 'sha256'))) {
    _invalid();
  }
}

class _Sync {
  _Sync(this.repo, this.id, this.client);
  final KnowledgeRepository repo;
  final String id;
  final KnowledgeTransport client;
  AppDatabase get db => repo._db;
  late String scope;
  String? error;
  bool wrote = false;
  final moveTargets = <String>{};

  Future<_Json> post(String action, _Json body) {
    repo._check(id);
    return client.post(action, body);
  }

  Future<String?> run() async {
    final r = await repo._replica(id);
    if (r.scope != null) {
      scope = r.scope!;
      final sent = await (db.select(
        db.knowledgeIntents,
      )..where((i) => i.replica.equals(id) & i.sent)).get();
      for (final intent in sent) {
        await _submit(intent);
      }
    }
    await _pull();
    await _apply();
    final dirty = await (db.select(
      db.knowledgeFiles,
    )..where((f) => f.replica.equals(id) & f.dirty & f.conflict.not())).get();
    for (final file in dirty) {
      repo._check(id);
      final intent = await _prepare(file.path);
      if (intent == null || intent.sent) continue;
      await _submit(intent);
    }
    if (wrote ||
        error == 'version_unavailable' ||
        error == 'checksum_mismatch') {
      await _pull();
      await _apply();
    }
    // Reconcile complete pages and finish both sides in the same sync. A
    // restart rebuilds the candidates from the persisted destination links.
    var deleted = false;
    for (final path in moveTargets) {
      repo._check(id);
      final intent = await _prepareMove(path);
      if (intent == null) continue;
      await _submit(intent);
      deleted = true;
    }
    if (deleted) {
      await _pull();
      await _apply();
    }
    final pending =
        await (db.select(db.knowledgeFiles)
              ..where(
                (f) =>
                    f.replica.equals(id) &
                    (f.dirty |
                        f.moveFrom.isNotNull() |
                        f.conflict |
                        f.unknownRemote |
                        (f.remoteHash.isNotNull() & f.downloaded.not())),
              )
              ..limit(1))
            .get();
    if (error == null) await repo._collectUnused(id);
    if (error == null && pending.isEmpty) {
      await repo._update(
        id,
        KnowledgeReplicasCompanion(lastSync: Value(DateTime.now())),
      );
    }
    return error;
  }

  Future<void> _resetInventory() async {
    await db.transaction(() async {
      await (db.delete(
        db.knowledgeInventory,
      )..where((t) => t.replica.equals(id))).go();
      await repo._update(
        id,
        const KnowledgeReplicasCompanion(
          rebuilding: Value(true),
          baselineCursor: Value(null),
          pages: Value(0),
          caughtUp: Value(false),
        ),
      );
    });
  }

  Future<void> _pull() async {
    var restarted = false;
    final continuations = <String>{};
    while (true) {
      final r = await repo._replica(id);
      final baseline = r.rebuilding;
      final cursor = baseline ? r.baselineCursor : r.cursor;
      late final _Json page;
      try {
        page = await post(baseline ? 'baseline' : 'changes', {
          'limit': 100,
          'cursor': ?cursor,
        });
      } on KnowledgeApiException catch (e) {
        if (restarted ||
            !{'cursor_expired', 'invalid_cursor'}.contains(e.code)) {
          rethrow;
        }
        await _resetInventory();
        continuations.clear();
        restarted = true;
        continue;
      }
      scope = _string(page, 'scope');
      if (r.scope != null && r.scope != scope) {
        throw const KnowledgeException('scope_changed');
      }
      final next = _string(page, 'cursor');
      final entries = page['entries'];
      final done = page['complete'];
      if (done is! bool ||
          entries is! List ||
          entries.length > 100 ||
          !done &&
              (entries.isEmpty || cursor == next || !continuations.add(next))) {
        _invalid();
      }
      for (final item in entries) {
        if (item is! _Json) _invalid();
        _validateEntry(item, baseline: baseline);
      }
      repo._check(id);
      await db.transaction(() async {
        if (baseline) {
          await db.batch((b) {
            for (final item in entries.cast<_Json>()) {
              b.insert(
                db.knowledgeInventory,
                InventoryRow(
                  replica: id,
                  path: item['path'] as String,
                  observation: jsonEncode(item),
                ),
              );
            }
          });
          if (done) await _installInventory();
          await repo._update(
            id,
            KnowledgeReplicasCompanion(
              scope: Value(scope),
              pages: Value(r.pages + 1),
              rebuilding: Value(!done),
              baselineCursor: Value(done ? null : next),
              cursor: done ? Value(next) : const Value.absent(),
              caughtUp: const Value(false),
            ),
          );
        } else {
          for (final item in entries.cast<_Json>()) {
            final op = _string(item, 'operation_id');
            final known =
                await (db.select(db.knowledgeObservations)..where(
                      (o) => o.replica.equals(id) & o.operationId.equals(op),
                    ))
                    .getSingleOrNull();
            if (known?.consumed != true) {
              await _observe(
                item['path'] as String,
                item['kind'] == 'delete' ? null : item,
              );
              await db
                  .into(db.knowledgeObservations)
                  .insertOnConflictUpdate(
                    ObservationRow(
                      replica: id,
                      operationId: op,
                      consumed: true,
                      receipt: known?.receipt,
                    ),
                  );
            }
          }
          await repo._update(
            id,
            KnowledgeReplicasCompanion(
              cursor: Value(next),
              caughtUp: Value(done),
            ),
          );
        }
      });
      if (!baseline && done) break;
    }
  }

  // The cursor and every outstanding download target commit together. Only a
  // complete same-scope inventory can remove paths missing from a snapshot.
  Future<void> _installInventory() async {
    final inventory = await (db.select(
      db.knowledgeInventory,
    )..where((i) => i.replica.equals(id))).get();
    final previous = await (db.select(
      db.knowledgeFiles,
    )..where((f) => f.replica.equals(id))).get();
    final missing = previous.map((f) => f.path).toSet();
    for (final row in inventory) {
      missing.remove(row.path);
      await _observe(
        row.path,
        jsonDecode(row.observation) as _Json,
        revalidate: true,
      );
    }
    for (final path in missing) {
      await _observe(path, null);
    }
    await (db.delete(
      db.knowledgeInventory,
    )..where((i) => i.replica.equals(id))).go();
  }

  Future<void> _observe(
    String path,
    _Json? remote, {
    bool revalidate = false,
  }) async {
    final f = await repo._file(id, path) ?? _empty(id, path);
    final hash = remote?['sha256'] as String?;
    final revision = remote?['revision'] as String?;
    await repo._put(
      f.copyWith(
        remoteRevision: Value(revision),
        remoteHash: Value(hash),
        remoteSize: remote?['size'] as int? ?? 0,
        unknownRemote: false,
        downloaded:
            !revalidate && hash != null && f.remoteHash == hash && f.downloaded,
        seq: f.conflict && f.remoteRevision != revision ? f.seq + 1 : f.seq,
      ),
    );
  }

  Future<void> _apply() async {
    moveTargets.clear();
    final files = await (db.select(
      db.knowledgeFiles,
    )..where((f) => f.replica.equals(id))).get();
    // Bound simultaneous streams and wait for the group before propagating
    // failures, so closing a client cannot race an unfinished installation.
    for (var i = 0; i < files.length; i += 3) {
      await Future.wait(files.skip(i).take(3).map(_applyFile));
    }
  }

  final _fetches = <String, Future<void>>{};

  Future<void> _applyFile(KnowledgeRow target) async {
    repo._check(id);
    if (target.unknownRemote) return;
    final hash = target.remoteHash;
    if (hash != null) {
      final file = await repo._blob(id, hash);
      final exists =
          await file.exists() && await file.length() == target.remoteSize;
      if (!target.downloaded || !exists) {
        if (target.downloaded) {
          await (db.update(db.knowledgeFiles)..where(
                (f) => f.replica.equals(id) & f.path.equals(target.path),
              ))
              .write(const KnowledgeFilesCompanion(downloaded: Value(false)));
        }
        try {
          if (!exists || !await repo._valid(file, hash, target.remoteSize)) {
            // Several logical paths can refer to the same immutable bytes.
            await _fetches.putIfAbsent(
              hash,
              () => _download(target, file).whenComplete(() {
                _fetches.remove(hash);
              }),
            );
          }
        } on KnowledgeApiException catch (e) {
          if (e.code != 'version_unavailable') rethrow;
          error = e.code;
          return;
        } on KnowledgeException catch (e) {
          if (e.code != 'checksum_mismatch') rethrow;
          error = e.code;
          return;
        }
      } else if (!target.dirty &&
          target.baseRevision == target.remoteRevision &&
          !target.conflict &&
          target.moveFrom == null) {
        return;
      }
    }
    await db.transaction(() async {
      final current = await repo._file(id, target.path);
      if (current == null ||
          current.remoteRevision != target.remoteRevision ||
          current.unknownRemote) {
        return;
      }
      final f = current.copyWith(downloaded: hash != null);
      if (await repo._intent(id, f.path) != null) {
        await repo._put(f);
        return;
      }
      // A failed move requires explicit resolution even when a later writer
      // restores the same bytes. It has not authorized deleting the source.
      if (f.moveFrom != null && f.conflict) {
        await repo._put(f);
        return;
      }
      if (f.moveFrom != null && !f.dirty) {
        await repo._put(f);
        moveTargets.add(f.path);
        return;
      }
      if (f.dirty && (f.localHash != hash || f.moveFrom != null)) {
        await repo._put(
          f.copyWith(
            conflict: f.conflict || f.baseRevision != f.remoteRevision,
          ),
        );
        return;
      }
      final changed =
          f.localHash != hash ||
          f.conflict ||
          f.baseRevision != f.remoteRevision;
      if (!changed && !f.dirty && f.downloaded == current.downloaded) return;
      await repo._put(
        f.copyWith(
          seq: changed ? f.seq + 1 : f.seq,
          dirty: false,
          conflict: false,
          baseRevision: Value(f.remoteRevision),
          baseHash: Value(hash),
          localHash: Value(hash),
          localSize: f.remoteSize,
        ),
      );
    });
  }

  Future<void> _download(KnowledgeRow f, File file) async {
    final locator = await post('download', {
      'scope': scope,
      'path': f.path,
      'revision': f.remoteRevision,
    });
    if (locator['sha256'] != f.remoteHash) {
      throw const KnowledgeException('checksum_mismatch');
    }
    final temp = await repo._temporary(file);
    try {
      repo._check(id);
      await client.download(
        bucket: _string(locator, 'bucket'),
        key: _string(locator, 'key'),
        versionId: _string(locator, 'version_id'),
        target: temp,
      );
      if (!await repo._valid(temp, f.remoteHash!, f.remoteSize)) {
        throw const KnowledgeException('checksum_mismatch');
      }
      await temp.rename(file.path);
      await repo._update(
        id,
        const KnowledgeReplicasCompanion(s3Ready: Value(true)),
      );
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
