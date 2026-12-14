import 'dart:async';

import 'package:app_knowledge/app_knowledge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';

class _Repository implements KnowledgeRepository {
  final replicas = StreamController<List<KnowledgeReplica>>.broadcast();
  final files = {
    'team': StreamController<List<KnowledgeEntry>>.broadcast(),
    'personal': StreamController<List<KnowledgeEntry>>.broadcast(),
  };

  @override
  Stream<List<KnowledgeReplica>> watchReplicas() => replicas.stream;

  @override
  Stream<List<KnowledgeEntry>> watchEntries(String id) => files[id]!.stream;

  @override
  Future<void> delete(
    String id,
    String path, {
    required int expectedSeq,
  }) async {
    if (expectedSeq != 42) throw const KnowledgeException('revision_conflict');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  Future<void> close() =>
      Future.wait([replicas.close(), for (final c in files.values) c.close()]);
}

void main() {
  late _Repository repository;
  late KnowledgeBloc bloc;

  setUp(() {
    repository = _Repository();
    bloc = KnowledgeBloc(repository: repository);
  });
  tearDown(() async {
    await bloc.close();
    expect(repository.replicas.hasListener, isFalse);
    expect(repository.files.values.any((s) => s.hasListener), isFalse);
    await repository.close();
  });

  test(
    'loads replicas, switches file subscriptions and clears stale results',
    () async {
      expect(bloc.state.status, KnowledgeStatus.loading);
      repository.replicas.add(const []);
      expect((await bloc.stream.first).status, KnowledgeStatus.ready);
      bloc.add(const KnowledgeBrowse('team'));
      expect((await bloc.stream.first).replicaId, 'team');
      repository.files['team']!.add(const [KnowledgeEntry(path: 'a', seq: 1)]);
      expect((await bloc.stream.first).entries.single.path, 'a');
      bloc.add(const KnowledgeBrowse('personal'));
      expect((await bloc.stream.first).entries, isEmpty);
      expect(repository.files['team']!.hasListener, isFalse);
      repository.files['personal']!.add(const []);
      expect((await bloc.stream.first).filesStatus, KnowledgeStatus.ready);
      bloc.add(const KnowledgeBrowse(null));
      expect((await bloc.stream.first).replicaId, isNull);
      expect(repository.files['personal']!.hasListener, isFalse);
    },
  );

  test('retries failed streams without recording raw errors', () async {
    repository.replicas.addError(StateError('private data'));
    expect((await bloc.stream.first).status, KnowledgeStatus.failed);
    expect(bloc.state.toString(), isNot(contains('private data')));
    bloc.add(const KnowledgeBrowse('team'));
    await bloc.stream.first;
    repository.replicas.add(const []);
    expect((await bloc.stream.first).status, KnowledgeStatus.ready);
    repository.files['team']!.addError(StateError('private data'));
    expect((await bloc.stream.first).filesStatus, KnowledgeStatus.failed);
    bloc.add(const KnowledgeBrowse('team'));
    expect((await bloc.stream.first).filesStatus, KnowledgeStatus.loading);
    repository.files['team']!.add(const []);
    expect((await bloc.stream.first).filesStatus, KnowledgeStatus.ready);
  });

  test(
    'forwards the selected edit sequence and propagates stale edits',
    () async {
      await bloc.delete('team', const KnowledgeEntry(path: 'a', seq: 42));
      await expectLater(
        bloc.delete('team', const KnowledgeEntry(path: 'a', seq: 41)),
        throwsA(
          isA<KnowledgeException>().having(
            (error) => error.code,
            'code',
            'revision_conflict',
          ),
        ),
      );
    },
  );
}
