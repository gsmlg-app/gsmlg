enum KnowledgeResolution { local, remote, both }

class KnowledgeException implements Exception {
  const KnowledgeException(this.code);
  final String code;
  @override
  String toString() => code;
}

class KnowledgeReplica {
  const KnowledgeReplica({
    required this.id,
    required this.name,
    required this.admin,
    required this.s3,
    required this.bundle,
    this.paused = false,
    this.connected = false,
    this.ready = false,
    this.complete = false,
    this.syncing = false,
    this.adminReady = false,
    this.s3Ready = false,
    this.pages = 0,
    this.total = 0,
    this.downloaded = 0,
    this.bytes = 0,
    this.totalBytes = 0,
    this.pending = 0,
    this.uncertain = 0,
    this.conflicts = 0,
    this.error,
    this.lastSync,
  });
  final String id, name, admin, s3, bundle;
  final bool paused, connected, ready, complete, syncing, adminReady, s3Ready;
  final int pages,
      total,
      downloaded,
      bytes,
      totalBytes,
      pending,
      uncertain,
      conflicts;
  final String? error;
  final DateTime? lastSync;
}

class KnowledgeEntry {
  const KnowledgeEntry({
    required this.path,
    required this.seq,
    this.size = 0,
    this.deleted = false,
    this.available = false,
    this.pending = false,
    this.conflict = false,
    this.remoteDeleted = false,
    this.remoteAvailable = false,
    this.error,
    this.remoteRevision,
    this.remoteSize,
  });
  final String path;
  final int seq, size;
  final bool deleted,
      available,
      pending,
      conflict,
      remoteDeleted,
      remoteAvailable;
  final String? error, remoteRevision;
  final int? remoteSize;
}
