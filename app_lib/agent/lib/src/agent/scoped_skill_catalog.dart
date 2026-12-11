import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:path/path.dart' as p;

import '../services/workspace_service.dart';
import 'agent_learning_service.dart';
import 'agent_plugin_repository.dart';
import 'skill_references.dart';

/// The host retains pinned bodies. Only bounded descriptions cross into model
/// context until the run explicitly activates one of its visible skill IDs.
class ScopedSkillCatalog {
  ScopedSkillCatalog(this.database);
  final AppDatabase database;
  static const maxSkills = 64;
  static const maxBytes = 16 * 1024;

  Future<List<Map<String, dynamic>>> capture({
    required String agentId,
    required Directory home,
    required Directory global,
    WorkspaceService? workspace,
    String? workspaceId,
    Iterable<Map<String, dynamic>> plugins = const [],
  }) async {
    final rows = <Map<String, dynamic>>[];
    void add(
      String source,
      String name,
      String description,
      String body,
      int priority, {
      Map<String, String> references = const {},
      String? managedId,
      String? path,
    }) {
      if (rows.length >= maxSkills) return;
      final revision = sha256
          .convert(
            utf8.encode(
              references.isEmpty ? body : jsonEncode([body, references]),
            ),
          )
          .toString();
      rows.add({
        'id': '$source::$name',
        'source': source,
        'name': name,
        'description': description,
        'hash': revision,
        'version': revision,
        'priority': priority,
        'body': body,
        'references': references,
        'resourceNames': references.keys.toList(),
        'managedId': ?managedId,
        'path': ?path,
      });
    }

    final managed = await (database.select(
      database.agentKnowledgeTable,
    )..where((t) => t.agentId.equals(agentId) & t.kind.equals('skill'))).get();
    final managedNames = {
      for (final row in managed) row.id.substring('skill:'.length),
    };
    Future<void> scan(
      Directory root,
      String source,
      int priority, {
      Set<String> skip = const {},
    }) async {
      if (await FileSystemEntity.type(root.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      final canonical = await root.resolveSymbolicLinks();
      if (!p.equals(canonical, root.path)) return;
      var visited = 0;
      await for (final dir in root.list(followLinks: false)) {
        if (++visited > 2048 || rows.length >= maxSkills) break;
        if (dir is! Directory || skip.contains(p.basename(dir.path))) continue;
        final file = File(p.join(dir.path, 'SKILL.md'));
        if (await FileSystemEntity.type(file.path, followLinks: false) !=
                FileSystemEntityType.file ||
            !p.isWithin(canonical, await file.resolveSymbolicLinks())) {
          continue;
        }
        final handle = await file.open();
        try {
          final bytes = await handle.read(maxBytes + 1);
          if (bytes.length > maxBytes) continue;
          final body = utf8.decode(bytes);
          final skill = AgentLearningService.parseSkill(body);
          if (skill != null) {
            add(
              source,
              skill.name,
              skill.description,
              body,
              priority,
              path: file.path,
              references: await captureSkillReferences(file.parent),
            );
          }
        } on FormatException {
          continue;
        } finally {
          await handle.close();
        }
      }
    }

    if (workspace != null) {
      final path = p.join(workspace.root, '.agents', 'skills');
      if (await Directory(path).exists()) {
        final real = await workspace.resolve(path);
        if (p.equals(path, real)) {
          await scan(Directory(real), 'workspace:$workspaceId', 3);
        }
      }
    }
    for (final row in managed) {
      final data = jsonDecode(row.payloadJson) as Map;
      if (data['enabled'] != true) continue;
      final body = data['body'] as String,
          skill = AgentLearningService.parseSkill(body);
      if (skill != null) {
        add(
          'agent:$agentId',
          skill.name,
          skill.description,
          body,
          2,
          managedId: row.id,
        );
      }
    }
    await scan(
      Directory(p.join(home.path, 'skills')),
      'agent:$agentId',
      2,
      skip: managedNames,
    );
    await scan(global, 'global', 1);
    for (final plugin in plugins) {
      if (plugin['enabled'] != true) continue;
      for (final skill in (plugin['skills'] as List).cast<Map>()) {
        add(
          AgentPluginRepository.source(plugin),
          skill['name'] as String,
          skill['description'] as String,
          skill['body'] as String,
          0,
          references: Map<String, String>.from(
            skill['references'] as Map? ?? {},
          ),
        );
      }
    }
    rows.sort((a, b) {
      final priority = (b['priority'] as int).compareTo(a['priority'] as int);
      return priority == 0
          ? (a['id'] as String).compareTo(b['id'] as String)
          : priority;
    });
    return rows;
  }

  /// Select an explicit source-qualified ID or visible alias before considering
  /// a description match. Ambiguous descriptions remain in the normal catalog.
  static Map? select(List rows, String input) {
    final skills = rows.cast<Map>();
    final text = String.fromCharCodes(input.runes.take(4096)).trim();
    final token = RegExp(r'(?:^|\s)\$([^\s,;]+)').firstMatch(text)?.group(1);
    if (token != null) {
      return skills
          .where((s) => s['id'] == token || s['name'] == token)
          .firstOrNull;
    }
    Set<String> words(String value) => RegExp(r'[\p{L}\p{N}]+', unicode: true)
        .allMatches(value.toLowerCase())
        .map((m) => m.group(0)!)
        .where((w) => w.length >= 3)
        .toSet();
    final query = words(text);
    final matches = <Map>[];
    final names = <String>{};
    for (final skill in skills) {
      if (!names.add(skill['name'] as String)) continue;
      final terms = words(skill['description'] as String);
      if (terms.length >= 3 && query.containsAll(terms) ||
          terms.isNotEmpty &&
              (skill['description'] as String).length >= 6 &&
              (skill['description'] as String).toLowerCase() ==
                  text.toLowerCase()) {
        matches.add(skill);
      }
    }
    return matches.length == 1 ? matches.single : null;
  }

  static Set<String> toolsFor(Map selected, Set<String>? parent) {
    final lines = (selected['body'] as String).split('\n');
    final header = lines.skip(1).takeWhile((line) => line.trim() != '---');
    final declaration = header
        .where((l) => RegExp(r'^(?:allowed-tools|tools):').hasMatch(l))
        .firstOrNull;
    final tools = {
      'read_skill',
      'list_skills',
      'read_artifact',
      if (declaration == null) ...[
        'read_file',
        'list_files',
        'search_files',
      ] else
        ...declaration
            .substring(declaration.indexOf(':') + 1)
            .split(RegExp(r"""[\s,\[\]"']+"""))
            .where((name) => RegExp(r'^[a-zA-Z0-9_]{1,128}$').hasMatch(name)),
    };
    return parent == null ? tools : tools.intersection(parent);
  }

  static List<Map<String, dynamic>> descriptions(List rows) => [
    for (final raw in rows)
      {
        for (final field in [
          'id',
          'source',
          'name',
          'version',
          'description',
          'priority',
          'resourceNames',
        ])
          field: (raw as Map)[field],
      },
  ];
}
