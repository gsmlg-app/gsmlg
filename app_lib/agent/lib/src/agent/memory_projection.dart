import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import '../services/workspace_service.dart';
import 'memory_provider.dart';

/// The generated section contains agent-scoped rows only. Human-authored text
/// outside it is preserved and never written back to the memory database.
class MemoryProjection {
  MemoryProjection(this.database);
  final AppDatabase database;
  static const _start = '<!-- GSMLG:BEGIN:MEMORY -->';
  static const _end = '<!-- GSMLG:END:MEMORY -->';

  Future<String> refresh(String agentId, Directory home) async {
    final service = await WorkspaceService.open(root: home.path);
    for (var attempt = 0; attempt < 3; attempt++) {
      final snapshot = await service.read('MEMORY.md', lines: 2000);
      if (snapshot['truncated'] == true) {
        throw StateError('Agent Home/MEMORY.md exceeds the projection limit');
      }
      final current = snapshot['content'] as String;
      final start = current.indexOf(_start), end = current.indexOf(_end);
      if ((start < 0) != (end < 0) ||
          end < start ||
          start >= 0 &&
              (current.indexOf(_start, start + _start.length) >= 0 ||
                  current.indexOf(_end, end + _end.length) >= 0)) {
        throw FormatException(
          'Agent Home/MEMORY.md has ambiguous generated-section markers',
        );
      }
      final manual = start < 0
          ? current
          : current.replaceRange(start, end + _end.length, '');
      if (utf8.encode(manual).length > 16384) {
        throw StateError('Agent memory notes exceed 16 KiB');
      }
      final entries = await DriftMemoryStore(
        database,
      ).listByScopes({'agent:$agentId'});
      entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final projection = StringBuffer(_start)..writeln();
      var bytes = 0;
      for (final row in entries.where((row) => row.isActive).take(32)) {
        final line = jsonEncode({
          'id': row.id,
          'revision': row.revision,
          'provenance': row.provenance,
          if (row.sourceId != null) 'sourceId': row.sourceId,
          'content': row.content,
        }).replaceAll('<', r'\u003c');
        final size = utf8.encode(line).length;
        if (bytes + size > 24576) continue;
        projection.writeln(line);
        bytes += size;
      }
      projection.write(_end);
      final rendered = start < 0
          ? (entries.any((row) => row.isActive)
                ? '$current\n$projection'
                : current)
          : current.replaceRange(
              start,
              end + _end.length,
              projection.toString(),
            );
      if (rendered == current) return manual;
      final result = await service.change(
        'MEMORY.md',
        expectedRevision: snapshot['revision'] as String,
        content: rendered,
      );
      if (result['code'] != 'conflict') return manual;
    }
    throw StateError('Memory projection changed during refresh');
  }
}
