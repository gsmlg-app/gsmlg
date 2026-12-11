import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../models/agent_metadata.dart';
import '../services/agent_workspace_repository.dart';
import '../services/agent_artifact_store.dart' show agentPrivateDirectory;
import 'memory_provider.dart';

enum LearningPolicy { off, suggest, autoScoped }

/// Restricted post-run work. The collector has bounded transcript access and
/// permission to propose scoped knowledge. It has no shell, arbitrary file
/// access, model tools, or path to append messages to the source conversation.
class AgentLearningService {
  AgentLearningService(
    this.database,
    this.memory, {
    AgentWorkspaceRepository? workspaces,
  }) : workspaces = workspaces ?? AgentWorkspaceRepository(database);

  final AppDatabase database;
  final ScopedMemoryProvider memory;
  final AgentWorkspaceRepository workspaces;
  static const _sourceLimit = 64;
  static const _textLimit = 16384;
  static final _name = RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$');
  static final _remember = RegExp(
    r'^(?:remember(?: that)?\s*[:：]?\s+|请?记住\s*[:：]?\s*)(.+)$',
    caseSensitive: false,
    dotAll: true,
  );
  static String _digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  Future<AgentKnowledgeTableData?> _record(String agentId, String id) =>
      (database.select(database.agentKnowledgeTable)
            ..where((t) => t.agentId.equals(agentId) & t.id.equals(id)))
          .getSingleOrNull();

  Map<String, dynamic> _data(AgentKnowledgeTableData row) {
    final value = jsonDecode(row.payloadJson) as Map<String, dynamic>;
    if (value['schemaVersion'] != 1) {
      throw FormatException('Unsupported knowledge format');
    }
    return value;
  }

  Future<List<AgentKnowledgeTableData>> records(String agentId, String kind) =>
      (database.select(database.agentKnowledgeTable)
            ..where((t) => t.agentId.equals(agentId) & t.kind.equals(kind))
            ..orderBy([
              (t) => OrderingTerm.desc(t.updatedAt),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .get();

  Future<void> _save(
    String agentId,
    String id,
    String kind,
    String scope,
    Map<String, dynamic> data,
    int revision,
  ) async {
    await database
        .into(database.agentKnowledgeTable)
        .insertOnConflictUpdate(
          AgentKnowledgeTableCompanion.insert(
            agentId: agentId,
            id: id,
            kind: kind,
            scope: scope,
            revision: revision,
            payloadJson: jsonEncode({...data, 'schemaVersion': 1}),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<LearningPolicy> policy(String agentId) async {
    final row = await _record(agentId, 'policy');
    return row == null
        ? LearningPolicy.suggest
        : LearningPolicy.values.byName(_data(row)['mode'] as String);
  }

  Future<void> setPolicy(String agentId, LearningPolicy mode) =>
      database.transaction(() async {
        final old = await _record(agentId, 'policy');
        await _save(agentId, 'policy', 'policy', 'agent:$agentId', {
          'mode': mode.name,
        }, (old?.revision ?? 0) + 1);
      });

  Future<List<_Evidence>> _sources(
    String agentId,
    String sessionId, {
    String? messageId,
  }) async {
    final rows = await database
        .customSelect(
          """
      SELECT m.id, m.role, m.content, substr(m.agent_metadata,1,32768) AS meta
      FROM chat_message_table m JOIN chat_conversation_table c ON c.id = m.conversation_id
      WHERE c.agent_id = ? AND c.id = ? AND length(m.content) BETWEEN 1 AND $_textLimit
        AND (? = '' OR m.id = ?)
      ORDER BY m.timestamp DESC,m.rowid DESC LIMIT $_sourceLimit
    """,
          variables: [
            Variable.withString(agentId),
            Variable.withString(sessionId),
            Variable.withString(messageId ?? ''),
            Variable.withString(messageId ?? ''),
          ],
        )
        .get();
    return [
      for (final row in rows.reversed)
        _Evidence(
          row.read<String>('id'),
          row.read<String>('role'),
          row.read<String>('content'),
          row.readNullable<String>('meta'),
        ),
    ];
  }

  /// Extract exact user requests to remember facts, and reusable SKILL.md
  /// documents with an observed successful check. Runs and retries share the
  /// same evidence-derived candidate IDs.
  Future<int> collect({
    required String agentId,
    required String sessionId,
  }) async {
    final mode = await policy(agentId);
    if (mode == LearningPolicy.off) return 0;
    final sources = await _sources(agentId, sessionId);
    final workspace = await workspaces.current(agentId, sessionId);
    final jobId =
        'learning:${_digest(jsonEncode([agentId, sessionId, for (final s in sources) s.digest]))}';
    final candidates = <String>[];
    final verified = sources.where((s) => s.verifiesCommand).toList();
    for (final (i, source) in sources.indexed) {
      String? type, body, name;
      final evidence = [source];
      final text = source.text.trim();
      final match = source.role == 'user' ? _remember.firstMatch(text) : null;
      if (match != null) {
        type = 'memory';
        body = match.group(1)!.trim();
      } else if (source.role == 'assistant' || source.role == 'user') {
        final skill = parseSkill(text);
        if (skill == null) continue;
        final turnStart = sources.lastIndexWhere((s) => s.role == 'user', i);
        final nextUser = sources.indexWhere((s) => s.role == 'user', i + 1);
        final turn = sources.sublist(
          turnStart < 0 ? 0 : turnStart,
          nextUser < 0 ? sources.length : nextUser,
        );
        final checks = verified.where(turn.contains).toList();
        if (checks.isEmpty) continue;
        evidence.add(checks.last);
        name = skill.name;
        type = 'skill';
        body = text;
      } else {
        continue;
      }
      if (body.isEmpty || body.length > _textLimit) continue;
      final scope = type == 'memory' && workspace != null
          ? 'workspace:${workspace.id}'
          : 'agent:$agentId';
      final candidateId =
          'candidate:${_digest(jsonEncode([sessionId, scope, type, for (final e in evidence) e.digest]))}';
      final inserted = await database.transaction(() async {
        if (await policy(agentId) == LearningPolicy.off ||
            await _record(agentId, candidateId) != null) {
          return false;
        }
        final base = type == 'skill'
            ? await _record(agentId, 'skill:$name')
            : null;
        final data = {
          'kind': type,
          'status': 'suggested',
          'body': body,
          'name': name,
          'sessionId': sessionId,
          'baseRevision': base?.revision ?? 0,
          'jobId': jobId,
          'extractor': 'gsmlg-evidence-v1',
          'source': [
            for (final e in evidence)
              {'id': e.id, 'hash': e.digest, 'role': e.role},
          ],
        };
        await _save(agentId, candidateId, 'candidate', scope, data, 1);
        return true;
      });
      if (inserted) candidates.add(candidateId);
      if (mode == LearningPolicy.autoScoped) {
        final row = await _record(agentId, candidateId);
        if (row != null && _data(row)['status'] == 'suggested') {
          await apply(
            agentId,
            candidateId,
            expectedRevision: row.revision,
            automatic: true,
          );
        }
      }
    }
    if (candidates.isNotEmpty) {
      await database.transaction(() async {
        if (await _record(agentId, jobId) == null) {
          await _save(agentId, jobId, 'job', 'agent:$agentId', {
            'sessionId': sessionId,
            'identity': jobId,
            'budgetMessages': _sourceLimit,
            'examined': sources.length,
            'candidates': candidates,
            'status': 'completed',
          }, 1);
        }
      });
    }
    return candidates.length;
  }

  static ({String name, String description})? parseSkill(String body) {
    if (body.length > _textLimit || body.contains('\x00')) return null;
    final lines = const LineSplitter().convert(body.trim());
    if (lines.length < 5 || lines.first != '---') return null;
    final end = lines.indexOf('---', 1);
    if (end < 3 || end == lines.length - 1) return null;
    String? name, description;
    for (final line in lines.skip(1).take(end - 1)) {
      if (line.startsWith('name:')) name = line.substring(5).trim();
      if (line.startsWith('description:')) {
        description = line.substring(12).trim();
      }
    }
    if (name == null ||
        !_name.hasMatch(name) ||
        description == null ||
        description.isEmpty ||
        description.length > 512) {
      return null;
    }
    return (name: name, description: description);
  }

  /// Validates the evidence and base version again inside the transaction.
  /// The projected files are reconstructible from the committed skill version.
  Future<String> apply(
    String agentId,
    String candidateId, {
    required int expectedRevision,
    bool automatic = false,
  }) async {
    final outcome = await database.transaction(() async {
      final row = await _record(agentId, candidateId);
      if (row == null || row.kind != 'candidate') {
        throw StateError('Missing learning candidate');
      }
      final candidate = _data(row);
      if (candidate['status'] == 'applied') return 'applied';
      if (row.revision != expectedRevision ||
          candidate['status'] != 'suggested') {
        throw StateError('Candidate revision changed');
      }
      if (automatic && await policy(agentId) != LearningPolicy.autoScoped) {
        return 'requires_review';
      }
      final session = candidate['sessionId'] as String;
      final binding = await workspaces.current(agentId, session);
      if (row.scope != 'agent:$agentId' &&
          (binding == null || row.scope != 'workspace:${binding.id}')) {
        throw StateError('Learning scope changed');
      }
      final evidence = (candidate['source'] as List).cast<Map>();
      for (final saved in evidence) {
        final current = await _sources(
          agentId,
          session,
          messageId: saved['id'] as String,
        );
        if (current.length != 1 || current.single.digest != saved['hash']) {
          throw StateError('Source no longer matches');
        }
      }
      var status = 'applied';
      final body = candidate['body'] as String;
      if (candidate['kind'] == 'memory') {
        if (automatic && !await memory.canLearn(agentId, session, row.scope)) {
          return 'requires_review';
        }
        final store = DriftMemoryStore(database);
        final entries = await store.listByScopes({row.scope});
        final hash = MemoryEntry.normalizedHash(body);
        final sourceId = evidence.first['id'] as String;
        final prior = entries
            .where((e) => e.metadata['sourceMessageId'] == sourceId)
            .firstOrNull;
        if (prior != null ||
            entries.any(
              (e) =>
                  e.isActive && MemoryEntry.normalizedHash(e.content) == hash,
            )) {
          status = 'duplicate';
        } else if (automatic && entries.any((e) => e.suppresses(hash))) {
          status = 'requires_review';
        } else {
          final entry = MemoryEntry.create(
            scope: row.scope,
            content: body,
            provenance: 'user_fact',
            sourceId: session,
            metadata: {
              'sourceMessageId': sourceId,
              'sourceHash': evidence.first['hash'],
              'learningJob': candidate['jobId'],
              'extractor': candidate['extractor'],
            },
          );
          await store.store(entry);
        }
      } else {
        final skill = parseSkill(body);
        if (skill == null) throw FormatException('Invalid skill');
        final head = await _record(agentId, 'skill:${skill.name}');
        if ((head?.revision ?? 0) != candidate['baseRevision']) {
          throw StateError('Skill base revision changed');
        }
        if (automatic && head != null && _data(head)['locked'] == true) {
          return 'requires_review';
        }
        await _writeVersion(
          agentId,
          skill.name,
          body,
          head,
          source: candidateId,
          locked: head != null && _data(head)['locked'] == true,
        );
      }
      if (status != 'requires_review') {
        await _save(agentId, candidateId, 'candidate', row.scope, {
          ...candidate,
          'status': status,
        }, row.revision + 1);
      }
      return status;
    });
    if (outcome == 'applied') {
      final row = (await _record(agentId, candidateId))!;
      final c = _data(row);
      if (c['kind'] == 'skill') {
        await projectSkill(agentId, c['name'] as String);
      }
    }
    return outcome;
  }

  Future<void> dismiss(String agentId, String id, int expectedRevision) =>
      database.transaction(() async {
        final row = await _record(agentId, id);
        if (row == null ||
            row.kind != 'candidate' ||
            row.revision != expectedRevision ||
            _data(row)['status'] != 'suggested') {
          throw StateError('Candidate revision changed');
        }
        await _save(agentId, id, 'candidate', row.scope, {
          ..._data(row),
          'status': 'dismissed',
        }, row.revision + 1);
      });

  Future<void> _writeVersion(
    String agentId,
    String name,
    String body,
    AgentKnowledgeTableData? head, {
    required String source,
    required bool locked,
    bool enabled = true,
  }) async {
    final version = (head?.revision ?? 0) + 1;
    final data = {
      'name': name,
      'body': body,
      'enabled': enabled,
      'locked': locked,
      'source': source,
      'version': version,
      'hash': _digest(body),
    };
    await _save(
      agentId,
      'skill:$name@$version',
      'skillVersion',
      'agent:$agentId',
      data,
      version,
    );
    await _save(
      agentId,
      'skill:$name',
      'skill',
      'agent:$agentId',
      data,
      version,
    );
  }

  Future<void> reviseSkill(
    String agentId,
    String name, {
    required int expectedRevision,
    int? restoreVersion,
    bool? enabled,
    bool? locked,
  }) async {
    await database.transaction(() async {
      final head = await _record(agentId, 'skill:$name');
      if (head == null || head.revision != expectedRevision) {
        throw StateError('Skill revision changed');
      }
      final previous = restoreVersion == null
          ? head
          : await _record(agentId, 'skill:$name@$restoreVersion');
      if (previous == null) throw StateError('Missing skill version');
      final data = _data(head), target = _data(previous);
      await _writeVersion(
        agentId,
        name,
        target['body'] as String,
        head,
        source: 'user:${previous.id}',
        enabled: enabled ?? target['enabled'] as bool,
        locked: locked ?? data['locked'] as bool,
      );
    });
    await projectSkill(agentId, name);
  }

  /// Canonical source remains the database. Serialize projections and fetch
  /// the current head after acquiring the per-file lock.
  static final _projections = <String, Future<void>>{};
  Future<void> projectSkill(String agentId, String name) async {
    if (!_name.hasMatch(name)) throw ArgumentError('Invalid skill name');
    final home = await workspaces.agentHome(agentId);
    final skills = await agentPrivateDirectory(home, 'skills');
    final dir = await agentPrivateDirectory(skills, name);
    final file = File(p.join(dir.path, 'SKILL.md'));
    final previous = _projections[file.path] ?? Future<void>.value();
    final next = previous.then((_) async {
      final head = await _record(agentId, 'skill:$name');
      if (head == null) throw StateError('Skill head missing');
      final data = _data(head);
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw FileSystemException(
          'Managed skill is not a regular file',
          file.path,
        );
      }
      if (data['enabled'] == false) {
        if (type == FileSystemEntityType.file) await file.delete();
        return;
      }
      final body = data['body'] as String;
      if (type == FileSystemEntityType.file &&
          await file.length() == utf8.encode(body).length &&
          await file.readAsString() == body) {
        return;
      }
      final temp = await dir.createTemp('.skill-');
      try {
        final draft = File(p.join(temp.path, 'draft'));
        await draft.writeAsString(body, flush: true);
        await draft.rename(file.path);
      } finally {
        await temp.delete(recursive: true);
      }
    });
    final tail = next.catchError((Object _) {});
    _projections[file.path] = tail;
    try {
      await next;
    } finally {
      if (identical(_projections[file.path], tail)) {
        _projections.remove(file.path);
      }
    }
  }

  Future<List<Map<String, dynamic>>> items(String agentId, String kind) async =>
      [
        for (final row in await records(agentId, kind))
          {
            ..._data(row),
            'id': row.id,
            'revision': row.revision,
            'scope': row.scope,
          },
      ];
}

class _Evidence {
  _Evidence(this.id, this.role, this.text, this.meta);
  final String id, role, text;
  final String? meta;
  String get digest =>
      AgentLearningService._digest(jsonEncode([id, role, text, meta]));
  bool get verifiesCommand {
    if (role != 'tool_response') return false;
    final receipt = AgentMessageMetadata.decode(meta);
    if (receipt?.isError != false ||
        receipt?.toolName != 'exec_command' ||
        receipt?.toolCallId == null) {
      return false;
    }
    try {
      final value = jsonDecode(text);
      return value is Map &&
          value['status'] == 'completed' &&
          value['exitCode'] == 0;
    } on FormatException {
      return false;
    }
  }
}
