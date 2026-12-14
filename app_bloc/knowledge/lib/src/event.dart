part of 'bloc.dart';

@immutable
sealed class KnowledgeEvent extends Equatable {
  const KnowledgeEvent();
}

final class KnowledgeBrowse extends KnowledgeEvent {
  const KnowledgeBrowse(this.replicaId);

  final String? replicaId;

  @override
  List<Object?> get props => [replicaId];
}

final class _Replicas extends KnowledgeEvent {
  const _Replicas(this.items);

  final List<KnowledgeReplica>? items;

  @override
  List<Object?> get props => [items];
}

final class _Entries extends KnowledgeEvent {
  const _Entries(this.id, this.items);

  final String id;
  final List<KnowledgeEntry>? items;

  @override
  List<Object?> get props => [id, items];
}
