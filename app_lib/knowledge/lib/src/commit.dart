part of 'repository.dart';

extension _Commit on _Sync {
  Future<IntentRow?> _prepare(String path) => db.transaction(() async {
    final existing = await repo._intent(id, path);
    if (existing != null) return existing;
    final f = await repo._file(id, path);
    if (f == null ||
        f.rejected != null ||
        !f.dirty ||
        f.conflict ||
        f.unknownRemote ||
        f.baseRevision != f.remoteRevision ||
        f.remoteHash != null && !f.downloaded) {
      return null;
    }
    final hash = f.localHash;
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

  Future<void> _submit(IntentRow intent) async {
    final request = jsonDecode(intent.commitJson) as _Json;
    if (request['scope'] != scope) {
      throw const KnowledgeException('scope_changed');
    }
    try {
      _Json? response;
      if (intent.sent) {
        response = await _lookup(intent);
      } else {
        await _stage(intent);
        await (db.update(db.knowledgeIntents)
              ..where((i) => i.requestId.equals(intent.requestId)))
            .write(const KnowledgeIntentsCompanion(sent: Value(true)));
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
        await repo._put(
          f.copyWith(
            baseRevision: Value(revision),
            baseHash: Value(hash),
            remoteRevision: newer ? const Value.absent() : Value(revision),
            remoteHash: newer ? const Value.absent() : Value(hash),
            remoteSize: newer ? f.remoteSize : request['size'] as int? ?? 0,
            downloaded: newer ? f.downloaded : !deleted,
            dirty: f.seq != intent.seq,
            conflict: false,
          ),
        );
        await _remove(intent);
        if (f.moveFrom != null && !deleted && f.seq == intent.seq) {
          await _finishMove(f);
        }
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
          await repo._put(f.copyWith(rejected: Value(e.code)));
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

  Future<void> _finishMove(KnowledgeRow dest) async {
    final source = await repo._file(id, dest.moveFrom!);
    final current = (await repo._file(id, dest.path))!;
    await repo._put(
      current.copyWith(moveFrom: const Value(null), moveSeq: const Value(null)),
    );
    if (source == null ||
        source.seq != dest.moveSeq ||
        source.conflict ||
        source.localHash != dest.localHash ||
        await repo._intent(id, source.path) != null) {
      error = 'revision_conflict';
      return;
    }
    if (source.baseRevision != null) moveDeletes.add(source.path);
    await repo._put(
      source.copyWith(
        seq: source.seq + 1,
        dirty: source.baseRevision != null,
        rejected: const Value(null),
        localHash: const Value(null),
        localSize: 0,
      ),
    );
  }
}
