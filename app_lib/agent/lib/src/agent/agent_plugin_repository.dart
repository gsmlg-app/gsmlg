import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import 'agent_learning_service.dart';
import 'plugin_consumer.dart';
import 'skill_references.dart';

/// Installation takes a snapshot of manifests and skill documents. A stdio
/// executable remains at its configured host location. Importing a package
/// never launches the executable or connects to an MCP endpoint.
class AgentPluginRepository {
  AgentPluginRepository(this.db, {PluginConsumer? parser})
    : parser = parser ?? PluginConsumer();
  final AppDatabase db;
  final PluginConsumer parser;

  Future<AgentKnowledgeTableData?> _get(String agentId, String id) =>
      (db.select(db.agentKnowledgeTable)..where(
            (r) =>
                r.agentId.equals(agentId) &
                r.kind.equals('plugin') &
                r.id.equals(id),
          ))
          .getSingleOrNull();

  Future<List<Map<String, dynamic>>> installed(String agentId) async {
    final rows =
        await (db.select(db.agentKnowledgeTable)
              ..where(
                (r) => r.agentId.equals(agentId) & r.kind.equals('plugin'),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.id)]))
            .get();
    return [
      for (final r in rows)
        if (_payload(r)['removed'] != true)
          {..._payload(r), 'revision': r.revision},
    ];
  }

  Map<String, dynamic> _payload(AgentKnowledgeTableData r) {
    final value = jsonDecode(r.payloadJson) as Map<String, dynamic>;
    if (value['schemaVersion'] != 1) {
      throw FormatException('Unknown plugin record version');
    }
    return value;
  }

  Future<int> install(
    String agentId,
    String directory, {
    int? expectedRevision,
    String? expectedName,
    Future<void> Function(Map<String, dynamic> manifest)? review,
  }) async {
    final pkg = await parser.loadFromDirectory(directory);
    if (pkg.skills.length > 64 || pkg.mcpServers.length > 32) {
      throw FormatException('Too many plugin components');
    }
    final skills = <String, Map<String, dynamic>>{};
    final skillRoot = p.join(pkg.pluginRoot, 'skills');
    for (final entry in pkg.skills) {
      final file = File(entry.pathToSkillMd);
      final resolved = await file.resolveSymbolicLinks();
      if (!p.isWithin(skillRoot, resolved) || !p.equals(resolved, file.path)) {
        throw FileSystemException('Invalid plugin skill path', file.path);
      }
      final input = await file.open();
      try {
        final bytes = await input.read(16385);
        if (bytes.length > 16384) {
          throw FormatException('Plugin skill exceeds 16 KiB');
        }
        final body = utf8.decode(bytes);
        final info = AgentLearningService.parseSkill(body);
        if (info == null || skills.containsKey(info.name)) {
          throw FormatException('Invalid or duplicate SKILL.md');
        }
        skills[info.name] = {
          'name': info.name,
          'description': info.description,
          'body': body,
          'version': sha256.convert(bytes).toString(),
          'references': await captureSkillReferences(file.parent),
        };
      } finally {
        await input.close();
      }
    }
    final name = pkg.manifest.name;
    if (expectedName != null && expectedName != name) {
      throw StateError('Selected plugin is not the installed plugin');
    }
    final manifest = {
      'schemaVersion': 1,
      'name': name,
      'version': pkg.manifest.version,
      'description': pkg.manifest.description,
      'root': pkg.pluginRoot,
      'servers': {
        for (final s in pkg.mcpServers.values) s.serverName: s.toJson(),
      },
      'skills': skills.values.toList(),
    };
    await review?.call(
      jsonDecode(jsonEncode(manifest)) as Map<String, dynamic>,
    );
    return db.transaction(() async {
      final prior = await _get(agentId, 'plugin:$name');
      if (prior != null &&
              _payload(prior)['removed'] != true &&
              expectedRevision != prior.revision ||
          expectedRevision != null && expectedRevision != prior?.revision) {
        throw StateError(
          'Plugin revision changed. Review the installed version before updating.',
        );
      }
      final revision = (prior?.revision ?? 0) + 1;
      await _write(agentId, name, revision, {
        ...manifest,
        'enabled': prior == null || _payload(prior)['removed'] == true
            ? pkg.isEnabled
            : _payload(prior)['enabled'],
        'removed': false,
      });
      return revision;
    });
  }

  Future<void> _write(
    String agentId,
    String name,
    int revision,
    Map<String, dynamic> value,
  ) async {
    await db
        .into(db.agentKnowledgeTable)
        .insertOnConflictUpdate(
          AgentKnowledgeTableCompanion.insert(
            agentId: agentId,
            id: 'plugin:$name',
            kind: 'plugin',
            scope: 'agent:$agentId',
            revision: revision,
            payloadJson: jsonEncode(value),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> change(
    String agentId,
    String name, {
    required int expectedRevision,
    bool? enabled,
    bool uninstall = false,
  }) => db.transaction(() async {
    final row = await _get(agentId, 'plugin:$name');
    if (row == null ||
        row.revision != expectedRevision ||
        _payload(row)['removed'] == true) {
      throw StateError('Plugin revision changed');
    }
    final data = _payload(row);
    if (uninstall) {
      await _write(agentId, name, row.revision + 1, {
        'schemaVersion': 1,
        'name': name,
        'removed': true,
        'enabled': false,
      });
    } else if (enabled != null && enabled != data['enabled']) {
      await _write(agentId, name, row.revision + 1, {
        ...data,
        'enabled': enabled,
      });
    }
  });

  /// Stable source plus install revision prevents a disabled or reinstalled
  /// plugin from regaining access under an earlier run's id.
  static String source(Map plugin) =>
      'plugin:${plugin['name']}@${plugin['revision']}';

  Future<void> requireActive(String agentId, String pinnedSource) async {
    final delimiter = pinnedSource.lastIndexOf('@');
    if (!pinnedSource.startsWith('plugin:') || delimiter <= 7) {
      throw StateError('Invalid plugin source');
    }
    final row = await _get(
      agentId,
      'plugin:${pinnedSource.substring(7, delimiter)}',
    );
    if (row == null ||
        row.revision.toString() != pinnedSource.substring(delimiter + 1) ||
        _payload(row)['enabled'] != true) {
      throw StateError('Plugin is disabled, removed or replaced');
    }
  }

  Future<List<Map<String, dynamic>>> mcpServers(String agentId) async => [
    for (final pkg in await installed(agentId))
      if (pkg['enabled'] == true)
        for (final entry in (pkg['servers'] as Map).entries)
          if ((entry.value as Map)['unsupportedReason'] == null)
            {
              ...Map<String, dynamic>.from(entry.value as Map),
              'name': entry.key,
              'source': source(pkg),
              'pluginVersion': pkg['version'],
              'agentId': agentId,
            },
  ];
}
