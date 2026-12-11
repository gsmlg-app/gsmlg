import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// A local, immutable capability. Constructed by the host from a user grant.
/// Absolute paths are meaningful only on this host.
class WorkspaceService {
  WorkspaceService._(
    this.root,
    this.cwd,
    this.allowedRoots,
    this.protectedRoots,
  );

  final String root;
  final String cwd;
  final List<String> allowedRoots;
  final List<String> protectedRoots;
  static const editableBytes = 4 * 1024 * 1024;
  static const previewBytes = 64 * 1024;
  static const missingRevision = 'absent';
  static final _writers = <String, Future<void>>{};

  static Future<WorkspaceService> open({
    required String root,
    String? cwd,
    Iterable<String> additionalRoots = const [],
    Iterable<String> protectedRoots = const [],
  }) async {
    Future<String> directory(String value) async {
      if (!p.isAbsolute(value) || !await Directory(value).exists()) {
        throw FileSystemException(
          'Expected an existing absolute directory',
          value,
        );
      }
      return Directory(value).resolveSymbolicLinks();
    }

    final canonical = await directory(root);
    final roots = <String>{
      canonical,
      for (final r in additionalRoots) await directory(r),
    };
    final service = WorkspaceService._(
      canonical,
      cwd == null ? canonical : await directory(cwd),
      List.unmodifiable(roots),
      List.unmodifiable([for (final r in protectedRoots) await directory(r)]),
    );
    service._check(service.cwd);
    for (final granted in roots) {
      service._check(granted);
    }
    return service;
  }

  static bool _inside(String root, String path) =>
      p.equals(root, path) || p.isWithin(root, path);

  // Denial is conservative on filesystems commonly mounted case-insensitive.
  static bool containsProtectedPath(String root, String path) {
    if (Platform.isMacOS || Platform.isWindows) {
      return _inside(root.toLowerCase(), path.toLowerCase());
    }
    return _inside(root, path);
  }

  static Future<List<int>> readEditableBytes(File file) => _boundedBytes(file);

  void _check(String path) {
    if (!allowedRoots.any((r) => _inside(r, path)) ||
        protectedRoots.any((r) => containsProtectedPath(r, path))) {
      throw FileSystemException('Path outside granted workspace', path);
    }
  }

  /// Resolve existing ancestors, including links; keep missing leaf names
  /// separate. A dangling link is an error, never a candidate for creation.
  Future<String> resolve(String input) async {
    if (input.isEmpty ||
        input.contains('\x00') ||
        p.split(input).contains('..')) {
      throw FileSystemException('Invalid workspace path', input);
    }
    final candidate = p.normalize(p.join(cwd, input));
    _check(candidate);
    var ancestor = candidate;
    final tail = <String>[];
    while (await FileSystemEntity.type(ancestor, followLinks: false) ==
        FileSystemEntityType.notFound) {
      tail.add(p.basename(ancestor));
      final parent = p.dirname(ancestor);
      if (parent == ancestor) {
        throw FileSystemException('No existing ancestor', input);
      }
      ancestor = parent;
    }
    final canonical = await File(ancestor).resolveSymbolicLinks();
    _check(canonical);
    final result = p.joinAll([canonical, ...tail.reversed]);
    _check(result);
    return result;
  }

  Future<Map<String, dynamic>> list(String path, {int limit = 100}) async {
    _limit(limit, 200);
    final dir = Directory(await resolve(path));
    final entries = <Map<String, dynamic>>[];
    var truncated = false;
    await for (final entry in dir.list(followLinks: false)) {
      if (protectedRoots.any((r) => containsProtectedPath(r, entry.path))) {
        continue;
      }
      if (entries.length == limit) {
        truncated = true;
        break;
      }
      entries.add({
        'name': p.basename(entry.path),
        'type': entry is Directory
            ? 'directory'
            : entry is Link
            ? 'link'
            : 'file',
      });
    }
    entries.sort(
      (a, b) => (a['name'] as String).compareTo(b['name'] as String),
    );
    return {'path': path, 'entries': entries, 'truncated': truncated};
  }

  /// Reads only bounded regular files. Oversize or binary files can instead
  /// be streamed to the host's artifact store by the caller.
  /// Checks an entire UTF-8 file while hashing the same byte stream. The
  /// retained suffix also covers a match spanning two decoder chunks.
  Future<Map<String, dynamic>> verifyText(
    String path,
    String requiredText,
  ) async {
    final file = File(await resolve(path));
    if ((await file.stat()).type != FileSystemEntityType.file) {
      throw FileSystemException('Expected a regular file', path);
    }
    var matches = false;
    var suffix = '';
    // Latin-1 maps each byte to one code unit for bounded byte matching.
    final needle = latin1.decode(utf8.encode(requiredText));
    final digest = await sha256
        .bind(
          file.openRead().map((chunk) {
            if (!matches) {
              final combined = suffix + latin1.decode(chunk);
              matches = combined.contains(needle);
              suffix = combined.substring(
                math.max(0, combined.length - needle.length + 1),
              );
            }
            return chunk;
          }),
        )
        .single;
    return {'passed': matches, 'revision': digest.toString()};
  }

  Future<Map<String, dynamic>> read(
    String path, {
    int startLine = 1,
    int lines = 200,
    Future<Map<String, dynamic>> Function(File source)? saveArtifact,
  }) async {
    _limit(lines, 2000);
    if (startLine < 1) throw RangeError.value(startLine, 'startLine');
    final file = File(await resolve(path));
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      throw FileSystemException('Expected a regular file', path);
    }
    if (stat.size <= editableBytes) {
      final bytes = await _boundedBytes(file);
      String? content;
      if (!bytes.contains(0)) {
        try {
          content = utf8.decode(bytes);
        } on FormatException {
          // Preserve the original bytes through the artifact path.
        }
      }
      if (content != null) {
        final all = const LineSplitter().convert(content);
        final complete = startLine == 1 && all.length <= lines;
        final hasBom =
            bytes.length >= 3 &&
            bytes[0] == 0xef &&
            bytes[1] == 0xbb &&
            bytes[2] == 0xbf;
        final selected = complete
            ? (hasBom ? '\ufeff' : '') + content
            : all.skip(startLine - 1).take(lines).join('\n');
        final preview = _preview(selected);
        return {
          'path': path,
          'revision': sha256.convert(bytes).toString(),
          'content': preview,
          'startLine': startLine,
          'totalLines': all.length,
          'truncated':
              preview.length < selected.length ||
              startLine + lines - 1 < all.length,
        };
      }
    }
    if (saveArtifact == null) {
      throw FileSystemException('An artifact is required for this file', path);
    }
    return {'path': path, 'artifact': await saveArtifact(file)};
  }

  Future<Map<String, dynamic>> change(
    String path, {
    required String expectedRevision,
    String? content,
    String? find,
    String? replacement,
    bool preview = false,
    Future<void> Function()? checkGrant,
  }) async {
    if ((content == null) == (find == null) ||
        (find != null && (find.isEmpty || replacement == null))) {
      throw ArgumentError('Supply either new content or one exact replacement');
    }
    final target = await resolve(path);
    final writerKey = Platform.isMacOS || Platform.isWindows
        ? target.toLowerCase()
        : target;
    final previous = _writers[writerKey];
    final done = Completer<void>();
    _writers[writerKey] = done.future;
    try {
      if (previous != null) await previous;
      if (await resolve(path) != target) {
        throw StateError('Workspace path changed');
      }
      final file = File(target);
      final existing = await _existingBytes(file);
      final current = existing == null
          ? missingRevision
          : sha256.convert(existing).toString();
      if (expectedRevision != current) {
        return {
          'error': 'File revision conflict',
          'code': 'conflict',
          'revision': current,
        };
      }
      var updated = content;
      if (updated == null) {
        if (existing == null || existing.contains(0)) {
          throw StateError('Expected an existing text file');
        }
        // Utf8Decoder strips a leading BOM; preserve it through exact edits.
        final bom =
            existing.length >= 3 &&
            existing[0] == 0xef &&
            existing[1] == 0xbb &&
            existing[2] == 0xbf;
        final source = utf8.decode(existing);
        final index = source.indexOf(find!);
        if (index < 0 || source.indexOf(find, index + 1) >= 0) {
          return {
            'error': 'Expected one exact match',
            'code': 'match_conflict',
          };
        }
        updated =
            (bom ? '\ufeff' : '') +
            source.replaceRange(index, index + find.length, replacement!);
      }
      final bytes = utf8.encode(updated);
      if (bytes.length > editableBytes) {
        throw StateError('File exceeds editable size limit');
      }
      final revision = sha256.convert(bytes).toString();
      if (preview) {
        return {
          'path': path,
          'baseRevision': current,
          'revision': revision,
          'preview': _preview(updated),
        };
      }
      if (!await file.parent.exists()) {
        throw FileSystemException(
          'Parent directory does not exist',
          file.parent.path,
        );
      }
      final staging = await file.parent.createTemp('.gsmlg-edit-');
      try {
        final temporary = File(p.join(staging.path, 'content'));
        if (existing != null) {
          if (((await file.stat()).mode & 0x92) == 0) {
            throw FileSystemException('File is read only', path);
          }
          await file.copy(temporary.path);
        }
        await temporary.writeAsBytes(bytes, flush: true);
        if (await resolve(path) != target) {
          throw StateError('Workspace path changed');
        }
        final latest = await _existingBytes(file);
        final latestRevision = latest == null
            ? missingRevision
            : sha256.convert(latest).toString();
        if (latestRevision != current) {
          return {
            'error': 'File revision conflict',
            'code': 'conflict',
            'revision': latestRevision,
          };
        }
        await checkGrant?.call();
        await temporary.rename(target);
      } finally {
        await staging.delete(recursive: true);
      }
      return {'path': path, 'revision': revision, 'sizeBytes': bytes.length};
    } finally {
      done.complete();
      if (identical(_writers[writerKey], done.future)) {
        _writers.remove(writerKey);
      }
    }
  }

  Future<Map<String, dynamic>> search(
    String path,
    String query, {
    int limit = 50,
  }) async {
    _limit(limit, 200);
    if (query.isEmpty || query.length > 2048) {
      throw ArgumentError.value(query, 'query');
    }
    final base = Directory(await resolve(path));
    final timer = Stopwatch()..start();
    var remaining = 16 * 1024 * 1024;
    var visited = 0;
    var skipped = 0;
    final results = <Map<String, dynamic>>[];
    final pending = <Directory>[base];
    while (pending.isNotEmpty) {
      final dir = Directory(await resolve(pending.removeLast().path));
      await for (final entry in dir.list(followLinks: false)) {
        if (++visited > 10000 ||
            timer.elapsed.inSeconds >= 3 ||
            remaining <= 0 ||
            results.length >= limit) {
          return {
            'matches': results,
            'truncated': true,
            'skippedFiles': skipped,
          };
        }
        if (entry is Link ||
            protectedRoots.any((r) => containsProtectedPath(r, entry.path))) {
          continue;
        }
        if (entry is Directory) {
          pending.add(entry);
          continue;
        }
        if (entry is! File) continue;
        final file = File(await resolve(entry.path));
        final stat = await file.stat();
        if (stat.type != FileSystemEntityType.file ||
            stat.size > 512 * 1024 ||
            stat.size > remaining) {
          skipped++;
          continue;
        }
        final bytes = await _boundedBytes(
          file,
          maxBytes: math.min(remaining, 512 * 1024),
        );
        remaining -= bytes.length;
        if (bytes.contains(0)) {
          skipped++;
          continue;
        }
        String body;
        try {
          body = utf8.decode(bytes);
        } on FormatException {
          skipped++;
          continue;
        }
        var line = 0;
        for (final value in const LineSplitter().convert(body)) {
          line++;
          final index = value.indexOf(query);
          if (index >= 0) {
            results.add({
              'path': p.relative(file.path, from: base.path),
              'line': line,
              'excerpt': _preview(
                value.substring(math.max(index - 80, 0)),
                maxBytes: 256,
              ),
            });
            if (results.length >= limit) {
              return {
                'matches': results,
                'truncated': true,
                'skippedFiles': skipped,
              };
            }
          }
        }
      }
    }
    return {'matches': results, 'truncated': false, 'skippedFiles': skipped};
  }

  static Future<List<int>?> _existingBytes(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) {
      throw FileSystemException('Expected a regular file', file.path);
    }
    return _boundedBytes(file);
  }

  static Future<List<int>> _boundedBytes(
    File file, {
    int maxBytes = editableBytes,
  }) async {
    final input = await file.open();
    try {
      final length = await input.length();
      if (length > maxBytes) throw StateError('File exceeds size limit');
      final bytes = await input.read(length + 1);
      if (bytes.length != length) throw StateError('File changed during read');
      if (bytes.length > maxBytes) throw StateError('File exceeds size limit');
      return bytes;
    } finally {
      await input.close();
    }
  }

  static String _preview(String text, {int maxBytes = previewBytes}) {
    if (text.length * 3 < maxBytes) return text;
    var bytes = 0;
    final output = StringBuffer();
    for (final rune in text.runes) {
      bytes += rune < 128
          ? 1
          : rune < 2048
          ? 2
          : rune < 65536
          ? 3
          : 4;
      if (bytes > maxBytes) break;
      output.writeCharCode(rune);
    }
    return output.toString();
  }

  static void _limit(int value, int max) {
    if (value < 1 || value > max) throw RangeError.range(value, 1, max);
  }
}
