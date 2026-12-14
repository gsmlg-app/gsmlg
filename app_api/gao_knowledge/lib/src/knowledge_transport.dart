import 'dart:io';

/// A single authorized bundle. The sync engine owns request and page state.
abstract interface class KnowledgeTransport {
  Future<Map<String, dynamic>> post(String action, Map<String, dynamic> body);

  Future<void> download({
    required String bucket,
    required String key,
    required String versionId,
    required File target,
  });

  Future<void> upload({
    required String bucket,
    required String key,
    required File source,
    required String sha256,
  });

  void close();
}

class KnowledgeApiException implements Exception {
  const KnowledgeApiException(this.status, this.code, [this.body = const {}]);

  /// HTTP status, or zero for a local failure.
  final int status;
  final String code;
  final Map<String, dynamic> body;

  // Error bodies can contain paths, revision tokens and request identifiers.
  @override
  String toString() => 'KnowledgeApiException($status, $code)';
}
