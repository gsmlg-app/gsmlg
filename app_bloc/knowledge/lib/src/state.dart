part of 'bloc.dart';

enum KnowledgeStatus { loading, ready, failed }

@immutable
final class KnowledgeState extends Equatable {
  const KnowledgeState({
    this.status = KnowledgeStatus.loading,
    this.replicas = const [],
    this.replicaId,
    this.entries = const [],
    this.filesStatus = KnowledgeStatus.loading,
  });

  final KnowledgeStatus status;
  final List<KnowledgeReplica> replicas;
  final String? replicaId;
  final List<KnowledgeEntry> entries;
  final KnowledgeStatus filesStatus;

  @override
  List<Object?> get props => [
    status,
    replicas,
    replicaId,
    entries,
    filesStatus,
  ];
}
