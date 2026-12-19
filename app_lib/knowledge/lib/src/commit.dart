part of 'repository.dart';

extension _Commit on _Sync {
  Future<IntentRow?> _prepare(
    String path, {
    bool moving = false,
  }) => db.transaction(() async {
    final existing = await repo._intent(id, path);
    if (existing != null) {
      // A move submits its conditional deletion only after checking both paths.
      if (!moving && existing.stageJson == null && await _hasMove(existing)) {
        return null;
      }
      return existing;
    }
    final f = await repo._file(id, path);
    if (f == null ||
        f.rejected != null ||
        (!moving && !f.dirty) ||
        f.conflict ||
        f.unknownRemote ||
        f.baseRevision != f.remoteRevision ||
        f.remoteHash != null && !f.downloaded) {
      return null;
    }
    final hash = moving ? null : f.localHash;
    if (hash == null && f.baseRevision == null) return null;
    final request = const Uuid().v4();
    final common = {
      'scope': scope,
      'request_id': request,
      if (hash != null) ...{'size': f.localSize, 'sha256': hash},
    };
    final commit = {
      ...common,
      'path': path,
      'action': hash == null
          ? 'delete'
          : f.baseRevision == null
          ? 'create'
          : 'replace',
      if (f.baseRevision != null) 'expected_revision': f.baseRevision,
    };
    final intent = IntentRow(
      replica: id,
      path: path,
      requestId: request,
      seq: f.seq,
      stageJson: hash == null ? null : jsonEncode(common),
      commitJson: jsonEncode(commit),
      sent: false,
    );
    await db.into(db.knowledgeIntents).insert(intent);
    return intent;
  });

  Future<void> _stage(IntentRow intent) async {
    if (intent.stageJson == null) return;
    final stage = jsonDecode(intent.stageJson!) as _Json;
    final hash = stage['sha256'] as String;
    final file = await repo._blob(id, hash);
    if (!await repo._valid(file, hash, stage['size'] as int)) {
      throw const KnowledgeException('file_error');
    }
    final locator = await post('stage', stage);
    repo._check(id);
    await client.upload(
      bucket: _string(locator, 'bucket'),
      key: _string(locator, 'key'),
      source: file,
      sha256: hash,
    );
    await repo._update(
      id,
      const KnowledgeReplicasCompanion(s3Ready: Value(true)),
    );
  }

  Future<_Json?> _lookup(IntentRow intent) async {
    try {
      return await post('receipt', {
        'scope': scope,
        'request_id': intent.requestId,
      });
    } on KnowledgeApiException catch (e) {
      if (e.status == 404 && e.code == 'not_found') return null;
      rethrow;
    }
  }

  // Check a missing delete receipt in the same transaction that releases
  // the request for retry. A concurrent cancellation sees either state.
  Future<bool> _retryDeleteNow(IntentRow intent) => db.transaction(() async {
    if (await _hasMove(intent)) {
      // Reuse this request ID only after the next pull validates both paths.
      await (db.update(db.knowledgeIntents)
            ..where((i) => i.requestId.equals(intent.requestId)))
          .write(const KnowledgeIntentsCompanion(sent: Value(false)));
      return false;
    }
    if ((await repo._file(id, intent.path))?.localHash == null) return true;
    // No move still requires this delete and the source is present. The
    // user may also have edited it after canceling the move.
    await _remove(intent);
    return false;
  });

  Future<void> _submit(IntentRow intent) async {
    final request = jsonDecode(intent.commitJson) as _Json;
    if (request['scope'] != scope) {
      throw const KnowledgeException('scope_changed');
    }
    try {
      _Json? response;
      if (intent.sent) {
        response = await _lookup(intent);
        if (response == null &&
            request['action'] == 'delete' &&
            !await _retryDeleteNow(intent)) {
          return;
        }
      } else {
        await _stage(intent);
        final marked =
            await (db.update(db.knowledgeIntents)
                  ..where((i) => i.requestId.equals(intent.requestId)))
                .write(const KnowledgeIntentsCompanion(sent: Value(true)));
        // A canceled move can remove its unsent source deletion.
        if (marked == 0) return;
      }
      if (response == null) {
        try {
          response = await post('commit', request);
        } on KnowledgeApiException catch (e) {
          if (e.code != 'staging_mismatch') rethrow;
          response = await _lookup(intent);
          if (response == null) {
            await _stage(intent);
            response = await post('commit', request);
          }
        }
      }
      if (response['committed'] != true ||
          response['request_id'] != intent.requestId) {
        _invalid();
      }
      final op = _string(response, 'operation_id');
      final deleted = request['action'] == 'delete';
      if (deleted && response['deleted'] != true) _invalid();
      final revision = deleted ? null : _string(response, 'revision');
      await db.transaction(() async {
        final f = (await repo._file(id, intent.path))!;
        final hash = request['sha256'] as String?;
        final known =
            await (db.select(db.knowledgeObservations)..where(
                  (o) => o.replica.equals(id) & o.operationId.equals(op),
                ))
                .getSingleOrNull();
        // The change feed may already contain a subsequent writer while an
        // operation was pending. A receipt only confirms the captured edit.
        final newer = intent.sent || known?.consumed == true;
        await db
            .into(db.knowledgeObservations)
            .insertOnConflictUpdate(
              ObservationRow(
                replica: id,
                operationId: op,
                consumed: known?.consumed ?? false,
                receipt: jsonEncode(response),
              ),
            );
        var moved = false;
        if (deleted) {
          final linked =
              await (db.update(db.knowledgeFiles)..where(
                    (d) =>
                        d.replica.equals(id) &
                        d.moveFrom.equals(intent.path) &
                        d.moveSeq.equals(intent.seq),
                  ))
                  .write(
                    const KnowledgeFilesCompanion(
                      moveFrom: Value(null),
                      moveSeq: Value(null),
                    ),
                  );
          // If the user canceled the move while the delete was in flight,
          // the receipt confirms a remote deletion only. Restore the source
          // from the retained local snapshot instead of dropping both paths.
          moved = linked > 0 && f.seq == intent.seq && f.localHash != null;
        }
        await repo._put(
          f.copyWith(
            seq: moved ? f.seq + 1 : f.seq,
            localHash: moved ? const Value(null) : const Value.absent(),
            localSize: moved ? 0 : f.localSize,
            baseRevision: Value(revision),
            baseHash: Value(hash),
            remoteRevision: newer ? const Value.absent() : Value(revision),
            remoteHash: newer ? const Value.absent() : Value(hash),
            remoteSize: newer ? f.remoteSize : request['size'] as int? ?? 0,
            downloaded: newer ? f.downloaded : !deleted,
            dirty:
                f.seq != intent.seq ||
                (deleted && !moved && f.localHash != null),
            conflict: false,
          ),
        );
        await _remove(intent);
      });
      wrote = true;
    } on KnowledgeApiException catch (e) {
      if (e.body.containsKey('request_id') &&
          e.body['request_id'] != intent.requestId) {
        _invalid();
      }
      if (e.status == 400 &&
          {'invalid_input', 'invalid_path'}.contains(e.code)) {
        await db.transaction(() async {
          await _remove(intent);
          final f = (await repo._file(id, intent.path))!;
          if (f.seq == intent.seq) {
            await repo._put(f.copyWith(rejected: Value(e.code)));
          }
        });
        return;
      }
      if (e.code == 'operation_pending') {
        error = e.code;
        return;
      }
      if (e.code == 'staging_mismatch' &&
          e.body['request_id'] == intent.requestId) {
        await _remove(intent);
        error = e.code;
        return;
      }
      if (!{'revision_conflict', 'namespace_conflict'}.contains(e.code)) {
        rethrow;
      }
      final current = e.body['current'];
      if (current != null) {
        if (current is! _Json || current['path'] != intent.path) _invalid();
        _validateFile(current);
      }
      await db.transaction(() async {
        await _remove(intent);
        final unknown =
            (intent.sent || !e.body.containsKey('current')) &&
            e.code == 'revision_conflict';
        if (!unknown && e.body.containsKey('current')) {
          await _observe(intent.path, current as _Json?);
        }
        final f = (await repo._file(id, intent.path))!;
        await repo._put(
          f.copyWith(conflict: true, unknownRemote: unknown, seq: f.seq + 1),
        );
        if (unknown) await _resetInventory();
      });
      wrote = true;
    }
  }

  Future<void> _remove(IntentRow intent) async {
    await (db.delete(
      db.knowledgeIntents,
    )..where((i) => i.requestId.equals(intent.requestId))).go();
  }

  Future<bool> _hasMove(IntentRow intent) async {
    final query = db.select(db.knowledgeFiles)
      ..where(
        (d) =>
            d.replica.equals(id) &
            d.moveFrom.equals(intent.path) &
            d.moveSeq.equals(intent.seq),
      )
      ..limit(1);
    return await query.getSingleOrNull() != null;
  }

  // A create receipt proves only the revision we wrote. Preserve the source
  // and the move dependency until its conditional delete is acknowledged.
  Future<IntentRow?> _prepareMove(String path) => db.transaction(() async {
    final dest = await repo._file(id, path);
    if (dest == null ||
        dest.moveFrom == null ||
        dest.dirty ||
        dest.conflict ||
        dest.unknownRemote) {
      return null;
    }

    final source = await repo._file(id, dest.moveFrom!);
    final intent = await repo._intent(id, dest.moveFrom!);
    if (intent != null &&
        (intent.sent ||
            intent.stageJson != null ||
            intent.seq != dest.moveSeq)) {
      return null;
    }
    if (dest.baseRevision == null ||
        dest.remoteRevision != dest.baseRevision ||
        dest.remoteHash == null ||
        dest.remoteHash != dest.localHash ||
        !dest.downloaded ||
        source == null ||
        source.seq != dest.moveSeq ||
        source.conflict ||
        source.unknownRemote ||
        source.baseRevision != source.remoteRevision ||
        source.localHash != dest.localHash) {
      if (intent != null) await _remove(intent);
      await repo._put(
        dest.copyWith(conflict: true, dirty: true, seq: dest.seq + 1),
      );
      error = 'revision_conflict';
      return null;
    }
    if (source.baseRevision != null) {
      return _prepare(source.path, moving: true);
    }
    // The original never left this device.
    await repo._put(
      dest.copyWith(moveFrom: const Value(null), moveSeq: const Value(null)),
    );
    await repo._put(
      source.copyWith(
        seq: source.seq + 1,
        dirty: false,
        rejected: const Value(null),
        localHash: const Value(null),
        localSize: 0,
      ),
    );
    return null;
  });
}
