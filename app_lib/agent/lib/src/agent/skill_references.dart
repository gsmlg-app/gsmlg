import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

/// A reference is a bounded UTF-8 document captured with its SKILL.md. No
/// scripts, symlinks or arbitrary read paths enter a run's resource map.
Future<Map<String, String>> captureSkillReferences(Directory skill) async {
  final root = Directory(p.join(skill.path, 'references'));
  if (await FileSystemEntity.type(root.path, followLinks: false) !=
          FileSystemEntityType.directory ||
      !p.equals(await root.resolveSymbolicLinks(), root.path)) {
    return {};
  }
  final candidates = <File>[];
  var visited = 0;
  await for (final entry in root.list(recursive: true, followLinks: false)) {
    if (++visited > 128) {
      throw const FormatException('Skill reference directory is too large');
    }
    if (entry is File &&
        const {
          '.md',
          '.txt',
          '.json',
          '.yaml',
          '.yml',
        }.contains(p.extension(entry.path).toLowerCase())) {
      candidates.add(entry);
    }
  }
  if (candidates.length > 16) {
    throw const FormatException('Too many skill references');
  }
  candidates.sort((a, b) => a.path.compareTo(b.path));
  final references = <String, String>{};
  var remaining = 16384;
  for (final file in candidates) {
    final real = await file.resolveSymbolicLinks();
    if (!p.equals(real, file.path) || !p.isWithin(root.path, real)) {
      throw const FormatException('Invalid skill reference path');
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(remaining + 1);
      if (bytes.length > remaining) {
        throw const FormatException('Skill references exceed 16 KiB');
      }
      remaining -= bytes.length;
      final name = p.split(p.relative(real, from: skill.path)).join('/');
      references[name] = utf8.decode(bytes);
    } finally {
      await handle.close();
    }
  }
  return references;
}
