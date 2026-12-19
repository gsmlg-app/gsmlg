import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:gao_knowledge_api/gao_knowledge_api.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';

part 'local_files.dart';
part 'sync.dart';
part 'commit.dart';

typedef _Json = Map<String, dynamic>;

class KnowledgeRepository extends _LocalFiles {
  KnowledgeRepository({
    required AppDatabase database,
    required this._vault,
    Future<Directory> Function()? applicationSupport,
    this._transport,
  }) : _db = database,
       _root = applicationSupport ?? getApplicationSupportDirectory;

  @override
  final AppDatabase _db;
  final VaultRepository _vault;
  @override
  final Future<Directory> Function() _root;
  final KnowledgeTransport Function(String id)? _transport;
  final _runs = <String, Future<void>>{};
  final _clients = <String, KnowledgeTransport>{};
  final _cancelled = <String>{};
  final _delays = <String, Timer>{};
  final _failures = <String, int>{};
  AppLifecycleListener? _lifecycle;
  StreamSubscription<List<ConnectivityResult>>? _network;
  final _retryOnline = <String>{};

  // Subscribe only after an actual connectivity failure. A connectivity event
  // is a reason to retry, never evidence that the configured Admin is reachable.
  void _retryOnReconnect(String id) {
    if (_lifecycle == null) return;
    _retryOnline.add(id);
    _network ??= Connectivity().onConnectivityChanged.listen(
      (links) {
        if (!_active || !links.any((link) => link != ConnectivityResult.none)) {
          return;
        }
        for (final pending in _retryOnline) {
          _schedule(pending, Duration.zero);
        }
      },
      onError: (Object error) {
        // Some desktop platforms do not provide connectivity events. Keep
        // scheduled retries active and surface the failure without its payload.
        for (final pending in _retryOnline) {
          _schedule(pending, const Duration(seconds: 5));
        }
      },
    );
  }

  bool _active = false;
  bool _closed = false;

  void start() {
    _lifecycle ??= AppLifecycleListener(
      onResume: _resume,
      onPause: _suspend,
      onHide: _suspend,
      onShow: _resume,
    );
    _resume();
  }

  void _suspend() {
    _active = false;
    for (final delay in _delays.values) {
      delay.cancel();
    }
    _delays.clear();
  }

  void _resume() {
    if (_active || _closed) return;
    _active = true;
    unawaited(_resumeConnections());
  }

  Future<void> _resumeConnections() async {
    final rows = await _db.select(_db.knowledgeReplicas).get();
    for (final r in rows) {
      if (r.connected && !r.paused) _schedule(r.id, Duration.zero);
    }
  }

  @override
  void _schedule(String id, [Duration delay = const Duration(seconds: 1)]) {
    if (!_active || _closed) return;
    _delays.remove(id)?.cancel();
    _delays[id] = Timer(delay, () {
      _delays.remove(id);
      unawaited(sync(id));
    });
  }

  Future<void> dispose() async {
    _closed = true;
    _suspend();
    _lifecycle?.dispose();
    await _network?.cancel();
    for (final client in _clients.values) {
      client.close();
    }
    await Future.wait(_runs.values.toList());
  }

  @override
  Future<ReplicaRow> _replica(String id) => (_db.select(
    _db.knowledgeReplicas,
  )..where((r) => r.id.equals(id))).getSingle();
  Future<void> _update(String id, KnowledgeReplicasCompanion fields) async {
    await (_db.update(
      _db.knowledgeReplicas,
    )..where((r) => r.id.equals(id))).write(fields);
  }

  Stream<List<KnowledgeReplica>> watchReplicas() => _db
      .customSelect(
        '''
    SELECT r.*,
      COUNT(f.remote_hash) AS total,
      COALESCE(SUM(f.remote_size),0) AS total_bytes,
      COUNT(CASE WHEN f.downloaded THEN f.remote_hash END) AS downloaded,
      COALESCE(SUM(CASE WHEN f.downloaded THEN f.remote_size ELSE 0 END),0) AS bytes,
      COUNT(CASE WHEN f.dirty OR f.move_from IS NOT NULL THEN 1 END) AS pending,
      COUNT(CASE WHEN f.conflict THEN 1 END) AS conflicts,
      (SELECT COUNT(*) FROM knowledge_intents i WHERE i.replica=r.id AND i.sent) AS uncertain
    FROM knowledge_replicas r LEFT JOIN knowledge_files f ON r.id=f.replica
    GROUP BY r.id ORDER BY r.name,r.id
  ''',
        readsFrom: {
          _db.knowledgeReplicas,
          _db.knowledgeFiles,
          _db.knowledgeIntents,
        },
      )
      .watch()
      .map(
        (rows) => rows.map((row) {
          final r = _db.knowledgeReplicas.map(row.data);
          final total = row.read<int>('total');
          final downloaded = row.read<int>('downloaded');
          return KnowledgeReplica(
            id: r.id,
            name: r.name,
            admin: r.admin,
            s3: r.s3,
            bundle: r.bundle,
            paused: r.paused,
            connected: r.connected,
            ready: r.cursor != null,
            complete: r.caughtUp && !r.rebuilding && total == downloaded,
            syncing: _runs.containsKey(r.id),
            adminReady:
                r.scope != null &&
                !const {
                  'unauthorized',
                  'forbidden',
                  'scope_changed',
                  'tls_error',
                }.contains(r.error),
            s3Ready: r.s3Ready,
            pages: r.pages,
            total: total,
            downloaded: downloaded,
            bytes: row.read<int>('bytes'),
            totalBytes: row.read<int>('total_bytes'),
            pending: row.read<int>('pending'),
            uncertain: row.read<int>('uncertain'),
            conflicts: row.read<int>('conflicts'),
            error: r.error,
            lastSync: r.lastSync,
          );
        }).toList(),
      );

  Stream<List<KnowledgeEntry>> watchEntries(String id) =>
      (_db.select(_db.knowledgeFiles)
            ..where((f) => f.replica.equals(id))
            ..orderBy([(f) => OrderingTerm.asc(f.path)]))
          .watch()
          .map(
            (rows) => rows
                .where(
                  (f) =>
                      f.localHash != null ||
                      f.remoteHash != null ||
                      f.dirty ||
                      f.conflict,
                )
                .map(
                  (f) => KnowledgeEntry(
                    path: f.path,
                    seq: f.seq,
                    size: f.localHash == null ? f.remoteSize : f.localSize,
                    deleted: f.localHash == null && f.dirty,
                    available: f.localHash != null,
                    pending: f.dirty || f.moveFrom != null,
                    error: f.rejected,
                    conflict: f.conflict,
                    remoteDeleted: f.remoteHash == null && !f.unknownRemote,
                    remoteAvailable:
                        f.downloaded &&
                        f.remoteHash != null &&
                        !f.unknownRemote,
                    remoteRevision: f.remoteRevision,
                    remoteSize: f.remoteHash == null ? null : f.remoteSize,
                  ),
                )
                .toList(),
          );

  Future<String> connect({
    required String name,
    required String admin,
    required String s3,
    required String bundle,
    required String token,
    required String accessKey,
    required String secretKey,
    String? fallbackAdmin,
    String? fallbackS3,
    String? certificatePem,
    String? privateKeyPem,
  }) async {
    final id = const Uuid().v4();
    if (name.trim().isEmpty ||
        (fallbackAdmin == null) != (fallbackS3 == null)) {
      throw const KnowledgeException('invalid_configuration');
    }
    final row = ReplicaRow(
      id: id,
      name: name.trim(),
      admin: admin,
      s3: s3,
      bundle: bundle,
      fallbackAdmin: fallbackAdmin,
      fallbackS3: fallbackS3,
      paused: false,
      connected: true,
      caughtUp: false,
      rebuilding: true,
      s3Ready: false,
      pages: 0,
    );
    await _vault.write(
      key: _vaultKey(id),
      value: _validatedCredentials(
        row,
        token,
        accessKey,
        secretKey,
        certificatePem,
        privateKeyPem,
      ),
    );
    try {
      await _db.into(_db.knowledgeReplicas).insert(row);
    } catch (_) {
      await _vault.delete(key: _vaultKey(id));
      rethrow;
    }
    _schedule(id, Duration.zero);
    return id;
  }

  String _vaultKey(String id) => 'gao_knowledge_$id';

  KnowledgeTransport _client(ReplicaRow row, _Json credentials, bool fallback) {
    final cert = credentials['certificate'];
    final key = credentials['privateKey'];
    SecurityContext? context;
    if (cert != null || key != null) {
      context = SecurityContext(withTrustedRoots: true)
        ..useCertificateChainBytes(utf8.encode(cert as String))
        ..usePrivateKeyBytes(utf8.encode(key as String));
    }
    return KnowledgeHttpTransport(
      admin: Uri.parse(fallback ? row.fallbackAdmin! : row.admin),
      s3: Uri.parse(fallback ? row.fallbackS3! : row.s3),
      bundle: row.bundle,
      token: credentials['token'] as String,
      accessKey: credentials['accessKey'] as String,
      secretKey: credentials['secretKey'] as String,
      securityContext: context,
    );
  }

  String _validatedCredentials(
    ReplicaRow row,
    String token,
    String accessKey,
    String secretKey,
    String? certificate,
    String? key,
  ) {
    final credentials = <String, dynamic>{
      'token': token,
      'accessKey': accessKey,
      'secretKey': secretKey,
      'certificate': certificate,
      'privateKey': key,
    };
    try {
      _client(row, credentials, false).close();
      if (row.fallbackAdmin != null) _client(row, credentials, true).close();
    } catch (_) {
      throw const KnowledgeException('invalid_configuration');
    }
    return jsonEncode(credentials);
  }

  Future<void> updateCredentials(
    String id, {
    required String token,
    required String accessKey,
    required String secretKey,
    String? certificatePem,
    String? privateKeyPem,
  }) async {
    final row = await _replica(id);
    final credentials = _validatedCredentials(
      row,
      token,
      accessKey,
      secretKey,
      certificatePem,
      privateKeyPem,
    );
    await setPaused(id, true);
    try {
      // One vault mutation prevents mixing keys from different rotations.
      await _vault.write(key: _vaultKey(id), value: credentials);
    } catch (_) {
      await setPaused(id, row.paused);
      rethrow;
    }
    await _update(
      id,
      const KnowledgeReplicasCompanion(
        connected: Value(true),
        paused: Value(false),
        s3Ready: Value(false),
        error: Value(null),
      ),
    );
    _schedule(id, Duration.zero);
  }

  Future<void> disconnect(String id) async {
    await setPaused(id, true);
    await _vault.delete(key: _vaultKey(id));
    await _update(
      id,
      const KnowledgeReplicasCompanion(connected: Value(false)),
    );
  }

  Future<void> _stop(String id) async {
    _delays.remove(id)?.cancel();
    _cancelled.add(id);
    _retryOnline.remove(id);
    _clients[id]?.close();
    await _runs[id];
  }

  Future<void> setPaused(String id, bool paused) async {
    await _update(id, KnowledgeReplicasCompanion(paused: Value(paused)));
    if (paused) {
      await _stop(id);
    } else {
      _schedule(id, Duration.zero);
    }
  }

  Future<void> sync(String id) {
    if (_closed) throw StateError('Repository closed');
    return _runs.putIfAbsent(
      id,
      () => _run(id).whenComplete(() async {
        _runs.remove(id);
        _clients.remove(id)?.close();
        // Refresh the transient running flag without persisting it across crashes.
        _db.markTablesUpdated({_db.knowledgeReplicas});
      }),
    );
  }

  void _check(String id) {
    if (_closed || _cancelled.contains(id)) {
      throw const KnowledgeException('cancelled');
    }
  }

  Future<void> _run(String id) async {
    _cancelled.remove(id);
    final row = await _replica(id);
    if (!row.connected || row.paused || _closed) return;
    await _update(id, const KnowledgeReplicasCompanion(error: Value(null)));
    String? error;
    try {
      final value = await _vault.read(key: _vaultKey(id));
      if (value == null) throw const KnowledgeException('unauthorized');
      final credentials = jsonDecode(value) as _Json;
      for (final fallback in [false, if (row.fallbackAdmin != null) true]) {
        _check(id);
        final client = _clients[id] =
            _transport?.call(id) ?? _client(row, credentials, fallback);
        try {
          error = await _Sync(this, id, client).run();
          break;
        } on KnowledgeApiException catch (e) {
          if (fallback ||
              row.fallbackAdmin == null ||
              !{'network_error', 'timeout'}.contains(e.code)) {
            rethrow;
          }
          client.close();
        }
      }
    } on KnowledgeApiException catch (e) {
      error = e.code;
    } on KnowledgeException catch (e) {
      error = e.code;
    } on FileSystemException {
      error = 'file_error';
    } catch (_) {
      // Never expose arbitrary transport/plugin exception strings to UI or logs.
      error = 'storage_error';
    }
    if (_closed || _cancelled.contains(id)) return;
    final blocked = const {
      'scope_changed',
      'unauthorized',
      'forbidden',
      's3_forbidden',
      'tls_error',
      'invalid_configuration',
      'idempotency_conflict',
      'invalid_input',
      'invalid_path',
    }.contains(error);
    await _update(
      id,
      KnowledgeReplicasCompanion(
        error: Value(error),
        paused: blocked ? const Value(true) : const Value.absent(),
        s3Ready: error == 's3_forbidden'
            ? const Value(false)
            : const Value.absent(),
      ),
    );
    if (error == 'network_error' || error == 'timeout') {
      _retryOnReconnect(id);
    } else {
      _retryOnline.remove(id);
    }
    if (blocked) return;
    final count = _failures[id] = error == null
        ? 0
        : ((_failures[id] ?? 0) + 1).clamp(1, 7);
    if (!_delays.containsKey(id)) {
      _schedule(id, Duration(seconds: count == 0 ? 30 : 1 << count));
    }
  }
}
