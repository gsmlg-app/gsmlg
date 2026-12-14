import 'dart:async';

import 'package:app_knowledge/app_knowledge.dart';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

part 'event.dart';
part 'state.dart';

/// The sync worker is independent of the current screen. Only subscribe to the
/// selected replica's file list, and drop events that belong to a previous one.
class KnowledgeBloc extends Bloc<KnowledgeEvent, KnowledgeState> {
  KnowledgeBloc({required KnowledgeRepository repository})
    : _repository = repository,
      super(const KnowledgeState()) {
    on<KnowledgeBrowse>(_onBrowse);
    on<_Replicas>((event, emit) {
      emit(
        KnowledgeState(
          status: event.items == null
              ? KnowledgeStatus.failed
              : KnowledgeStatus.ready,
          replicas: event.items ?? state.replicas,
          replicaId: state.replicaId,
          entries: state.entries,
          filesStatus: state.filesStatus,
        ),
      );
    });
    on<_Entries>((event, emit) {
      if (event.id != state.replicaId) return;
      emit(
        KnowledgeState(
          status: state.status,
          replicas: state.replicas,
          replicaId: event.id,
          entries: event.items ?? state.entries,
          filesStatus: event.items == null
              ? KnowledgeStatus.failed
              : KnowledgeStatus.ready,
        ),
      );
    });
    _watchReplicas();
  }

  final KnowledgeRepository _repository;
  late StreamSubscription<List<KnowledgeReplica>> _replicas;
  StreamSubscription<List<KnowledgeEntry>>? _entries;

  void _watchReplicas() {
    _replicas = _repository.watchReplicas().listen(
      (items) => add(_Replicas(items)),
      onError: (Object _) => add(const _Replicas(null)),
    );
  }

  void _onBrowse(KnowledgeBrowse event, Emitter<KnowledgeState> emit) {
    if (state.status == KnowledgeStatus.failed) {
      unawaited(_replicas.cancel());
      _watchReplicas();
    }
    final id = event.replicaId;
    if (id == state.replicaId && state.filesStatus != KnowledgeStatus.failed) {
      return;
    }
    unawaited(_entries?.cancel());
    emit(
      KnowledgeState(
        status: state.status,
        replicas: state.replicas,
        replicaId: id,
      ),
    );
    if (id == null) return;
    _entries = _repository
        .watchEntries(id)
        .listen(
          (items) => add(_Entries(id, items)),
          onError: (Object _) => add(_Entries(id, null)),
        );
  }

  // Awaiting commands lets dialogs keep unsaved input on failure. Credentials
  // and document bytes must never be part of observable events or state.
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
  }) => _repository.connect(
    name: name,
    admin: admin,
    s3: s3,
    bundle: bundle,
    token: token,
    accessKey: accessKey,
    secretKey: secretKey,
    fallbackAdmin: fallbackAdmin,
    fallbackS3: fallbackS3,
    certificatePem: certificatePem,
    privateKeyPem: privateKeyPem,
  );

  Future<void> updateCredentials(
    String id, {
    required String token,
    required String accessKey,
    required String secretKey,
    String? certificatePem,
    String? privateKeyPem,
  }) => _repository.updateCredentials(
    id,
    token: token,
    accessKey: accessKey,
    secretKey: secretKey,
    certificatePem: certificatePem,
    privateKeyPem: privateKeyPem,
  );

  Future<void> sync(String id) => _repository.sync(id);
  Future<void> setPaused(String id, bool paused) =>
      _repository.setPaused(id, paused);
  Future<void> disconnect(String id) => _repository.disconnect(id);
  Future<Uint8List> read(
    String id,
    KnowledgeEntry entry, {
    bool remote = false,
  }) =>
      _repository.read(id, entry.path, expectedSeq: entry.seq, remote: remote);
  Future<void> save(
    String id,
    String path,
    Uint8List bytes, {
    required int expectedSeq,
  }) => _repository.save(id, path, bytes, expectedSeq: expectedSeq);
  Future<void> delete(String id, KnowledgeEntry entry) =>
      _repository.delete(id, entry.path, expectedSeq: entry.seq);
  Future<void> rename(String id, KnowledgeEntry entry, String newPath) =>
      _repository.rename(id, entry.path, newPath, expectedSeq: entry.seq);
  Future<void> resolve(
    String id,
    KnowledgeEntry entry,
    KnowledgeResolution resolution, {
    String? newPath,
  }) => _repository.resolve(id, entry, resolution, newPath: newPath);

  @override
  Future<void> close() async {
    // Start cancellation and close input immediately on provider disposal.
    // Drift may finish disposing a stream on the next event-loop turn.
    await Future.wait([
      if (_entries != null) _entries!.cancel(),
      _replicas.cancel(),
      super.close(),
    ]);
  }
}
