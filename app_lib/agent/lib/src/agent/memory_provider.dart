import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:app_database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../services/tool_executor.dart';
import 'memory_semantic_index.dart';

enum MemoryEntryState { active, disabled, deleted }

/// Represents a single persistent memory entry with provenance and hash.
class MemoryEntry {
  MemoryEntry({
    required this.id,
    required this.scope,
    required this.content,
    required this.provenance,
    this.sourceId,
    required this.contentHash,
    required this.createdAt,
    required this.updatedAt,
    this.metadata = const {},
  });

  final String id;
  final String scope;
  final String content;
  final String provenance; // 'user_fact', 'agent_inference', 'tool_observation'
  final String? sourceId;
  final String contentHash;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, dynamic> metadata;

  static const _controlKey = '_gsmlgMemoryV1';
  Map get _control => metadata[_controlKey] as Map? ?? const {};
  int get revision => _control['revision'] as int? ?? 1;
  MemoryEntryState get state =>
      MemoryEntryState.values.byName(_control['state'] as String? ?? 'active');
  bool get isActive => state == MemoryEntryState.active;
  List<Map<String, dynamic>> get revisions => [
    for (final record in _control['history'] as List? ?? const [])
      Map<String, dynamic>.from(record as Map),
  ];
  static String normalizedHash(String text) => sha256
      .convert(
        utf8.encode(text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')),
      )
      .toString();

  bool suppresses(String hash) =>
      (_control['suppressed'] as List? ?? const []).contains(hash) ||
      (!isActive && normalizedHash(content) == hash);

  MemoryEntry revise({
    String? text,
    required MemoryEntryState newState,
    required String actor,
    String? newProvenance,
  }) {
    final when = DateTime.now();
    final next = text ?? content;
    final suppress = <String>{
      ...(_control['suppressed'] as List? ?? const []).cast<String>(),
    };
    if (newState != MemoryEntryState.active || next != content) {
      suppress.add(normalizedHash(content));
    }
    if (newState == MemoryEntryState.active) {
      suppress.remove(normalizedHash(next));
    }
    return copyWith(
      content: newState == MemoryEntryState.deleted ? '' : next,
      updatedAt: when,
      provenance: newProvenance ?? provenance,
      metadata: {
        ...metadata,
        _controlKey: {
          'revision': revision + 1,
          'state': newState.name,
          'suppressed': suppress.toList(),
          'history': [
            ...revisions,
            {
              'revision': revision,
              'hash': contentHash,
              'state': state.name,
              'changedBy': actor,
              'at': when.toUtc().toIso8601String(),
            },
          ],
        },
      },
    );
  }

  factory MemoryEntry.create({
    required String scope,
    required String content,
    String provenance = 'agent_inference',
    String? sourceId,
    Map<String, dynamic> metadata = const {},
  }) {
    final now = DateTime.now();
    final id =
        'mem_${now.microsecondsSinceEpoch}_${Random.secure().nextInt(0x7fffffff)}';
    final hash = sha256.convert(utf8.encode(content)).toString();
    return MemoryEntry(
      id: id,
      scope: scope,
      content: content,
      provenance: provenance,
      sourceId: sourceId,
      contentHash: hash,
      createdAt: now,
      updatedAt: now,
      metadata: metadata,
    );
  }

  factory MemoryEntry.fromJson(Map<String, dynamic> json) => MemoryEntry(
    id: json['id'] as String,
    scope: json['scope'] as String,
    content: json['content'] as String,
    provenance: (json['provenance'] as String?) ?? 'agent_inference',
    sourceId: json['sourceId'] as String?,
    contentHash: json['contentHash'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    metadata: json['metadata'] is Map
        ? Map<String, dynamic>.from(json['metadata'] as Map)
        : const {},
  );

  MemoryEntry copyWith({
    String? content,
    String? provenance,
    Map<String, dynamic>? metadata,
    DateTime? updatedAt,
  }) {
    final nextContent = content ?? this.content;
    return MemoryEntry(
      id: id,
      scope: scope,
      content: nextContent,
      provenance: provenance ?? this.provenance,
      sourceId: sourceId,
      contentHash: sha256.convert(utf8.encode(nextContent)).toString(),
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      metadata: metadata ?? this.metadata,
    );
  }

  Map<String, dynamic> toSummary({double? score}) => {
    'id': id,
    'scope': scope,
    'content': content,
    'provenance': provenance,
    if (sourceId != null) 'sourceId': sourceId,
    'contentHash': contentHash,
    if (score != null) 'score': double.parse(score.toStringAsFixed(4)),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'revision': revision,
    'state': state.name,
    if (metadata.keys.any((key) => key != _controlKey))
      'metadata': {
        for (final item in metadata.entries)
          if (item.key != _controlKey) item.key: item.value,
      },
  };
}

/// Durable storage abstraction for [MemoryEntry] records.
abstract interface class MemoryStore {
  Future<T> transaction<T>(Future<T> Function() body);

  Future<MemoryEntry> store(MemoryEntry entry);

  Future<MemoryEntry?> update({
    required String id,
    required String content,
    String? provenance,
    Map<String, dynamic>? metadata,
  });

  Future<bool> delete(String id);

  Future<MemoryEntry?> getById(String id);

  Future<List<MemoryEntry>> listByScopes(Set<String> scopes);
}

/// In-memory [MemoryStore] used in unit tests and ephemeral runs.
class InMemoryMemoryStore implements MemoryStore {
  InMemoryMemoryStore([Iterable<MemoryEntry>? initialEntries]) {
    if (initialEntries != null) {
      for (final entry in initialEntries) {
        _entries[entry.id] = entry;
      }
    }
  }

  final Map<String, MemoryEntry> _entries = {};

  Future<void> _tail = Future<void>.value();

  @override
  Future<T> transaction<T>(Future<T> Function() body) {
    final result = _tail.then((_) => body());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<MemoryEntry> store(MemoryEntry entry) async {
    _entries[entry.id] = entry;
    return entry;
  }

  @override
  Future<MemoryEntry?> update({
    required String id,
    required String content,
    String? provenance,
    Map<String, dynamic>? metadata,
  }) async {
    final existing = _entries[id];
    if (existing == null) return null;
    final updated = existing.copyWith(
      content: content,
      provenance: provenance,
      metadata: metadata,
    );
    _entries[id] = updated;
    return updated;
  }

  @override
  Future<bool> delete(String id) async => _entries.remove(id) != null;

  @override
  Future<MemoryEntry?> getById(String id) async => _entries[id];

  @override
  Future<List<MemoryEntry>> listByScopes(Set<String> scopes) async =>
      _entries.values.where((e) => scopes.contains(e.scope)).toList();
}

/// SQLite-backed [MemoryStore] persisting memories in Drift's `agent_memory_table`.
class DriftMemoryStore implements MemoryStore {
  DriftMemoryStore(this._db);

  final AppDatabase _db;

  @override
  Future<T> transaction<T>(Future<T> Function() body) => _db.transaction(body);

  Future<Set<String>> workspaceScopes(
    String agentId,
    Iterable<String> sessionIds,
  ) async {
    final ids = sessionIds.toSet();
    if (ids.isEmpty) return {};
    final rows = await (_db.select(
      _db.agentWorkspaceBindingTable,
    )..where((t) => t.agentId.equals(agentId) & t.sessionId.isIn(ids))).get();
    return {for (final row in rows) 'workspace:${row.workspaceId}'};
  }

  /// Searches the actual transcript with a literal SQLite substring query.
  /// Neighbours come only from the same authorized conversation.
  Future<List<Map<String, dynamic>>> searchHistory({
    required String agentId,
    required String sessionId,
    required String query,
    required int limit,
  }) async {
    if (query.trim().isEmpty || query.length > 512) {
      throw ArgumentError('Expected 1–512 search characters');
    }
    final rows = await _db
        .customSelect(
          '''
      WITH allowed AS (
        SELECT c.id, b.workspace_id FROM chat_conversation_table c
        LEFT JOIN agent_workspace_binding_table b ON b.session_id = c.id AND b.agent_id = c.agent_id
        WHERE c.agent_id = ? AND (c.id = ? OR b.workspace_id =
          (SELECT workspace_id FROM agent_workspace_binding_table WHERE agent_id = ? AND session_id = ?))
      )
      SELECT m.id, m.conversation_id, m.role, m.timestamp, a.workspace_id,
        substr(m.content, max(1, instr(lower(m.content), lower(?)) - 128), 768) AS excerpt,
        (SELECT substr(p.content,1,256) FROM chat_message_table p WHERE p.conversation_id = m.conversation_id
          AND (p.timestamp, p.rowid) < (m.timestamp, m.rowid) ORDER BY p.timestamp DESC,p.rowid DESC LIMIT 1) AS previous,
        (SELECT substr(n.content,1,256) FROM chat_message_table n WHERE n.conversation_id = m.conversation_id
          AND (n.timestamp, n.rowid) > (m.timestamp, m.rowid) ORDER BY n.timestamp,n.rowid LIMIT 1) AS following
      FROM chat_message_table m JOIN allowed a ON a.id = m.conversation_id
      WHERE instr(lower(m.content), lower(?)) > 0 ORDER BY m.timestamp DESC, m.rowid DESC LIMIT ?
    ''',
          variables: [
            Variable.withString(agentId),
            Variable.withString(sessionId),
            Variable.withString(agentId),
            Variable.withString(sessionId),
            Variable.withString(query),
            Variable.withString(query),
            Variable.withInt(limit.clamp(1, 20)),
          ],
        )
        .get();
    return [
      for (final row in rows)
        {
          'messageId': row.read<String>('id'),
          'sessionId': row.read<String>('conversation_id'),
          'workspaceId': row.readNullable<String>('workspace_id'),
          'role': row.read<String>('role'),
          'timestamp': row
              .read<DateTime>('timestamp')
              .toUtc()
              .toIso8601String(),
          'excerpt': row.read<String>('excerpt'),
          'previous': row.readNullable<String>('previous'),
          'following': row.readNullable<String>('following'),
        },
    ];
  }

  MemoryEntry _fromRow(AgentMemoryTableData row) {
    Map<String, dynamic> decodedMetadata = const {};
    try {
      final parsed = jsonDecode(row.metadataJson);
      if (parsed is Map) {
        decodedMetadata = Map<String, dynamic>.from(parsed);
      }
    } catch (_) {}
    return MemoryEntry(
      id: row.id,
      scope: row.scope,
      content: row.content,
      provenance: row.provenance,
      sourceId: row.sourceId,
      contentHash: row.contentHash,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      metadata: decodedMetadata,
    );
  }

  @override
  Future<MemoryEntry> store(MemoryEntry entry) async {
    await _db
        .into(_db.agentMemoryTable)
        .insertOnConflictUpdate(
          AgentMemoryTableCompanion.insert(
            id: entry.id,
            scope: entry.scope,
            content: entry.content,
            provenance: Value(entry.provenance),
            sourceId: Value(entry.sourceId),
            contentHash: entry.contentHash,
            metadataJson: Value(jsonEncode(entry.metadata)),
            createdAt: Value(entry.createdAt),
            updatedAt: Value(entry.updatedAt),
          ),
        );
    return entry;
  }

  @override
  Future<MemoryEntry?> update({
    required String id,
    required String content,
    String? provenance,
    Map<String, dynamic>? metadata,
  }) async {
    final existing = await getById(id);
    if (existing == null) return null;
    final updated = existing.copyWith(
      content: content,
      provenance: provenance,
      metadata: metadata,
    );
    await store(updated);
    return updated;
  }

  @override
  Future<bool> delete(String id) async {
    final count = await (_db.delete(
      _db.agentMemoryTable,
    )..where((t) => t.id.equals(id))).go();
    return count > 0;
  }

  @override
  Future<MemoryEntry?> getById(String id) async {
    final row = await (_db.select(
      _db.agentMemoryTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<List<MemoryEntry>> listByScopes(Set<String> scopes) async {
    if (scopes.isEmpty) return const [];
    final rows =
        await (_db.select(_db.agentMemoryTable)
              ..where((t) => t.scope.isIn(scopes.toList(growable: false)))
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();
    return [for (final row in rows) _fromRow(row)];
  }
}

/// Bridge interface so agent isolates can delegate persistent memory operations
/// to the single main-isolate store and MediaPipe vector index.
abstract interface class AgentMemoryGateway {
  Future<Map<String, dynamic>> executeMemoryTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String sessionId,
    String? agentId,
  });
}

/// Progress for one authorized scope set and embedding model version.
typedef MemoryIndexProgress = ({
  String? version,
  int total,
  int indexed,
  int failed,
});

/// Scope *kinds* are user settings. Actual ids are always derived from the
/// host-bound agent, conversation and workspace.
class MemoryScopeAccess {
  const MemoryScopeAccess({
    this.read = kinds,
    this.write = const {'conversation', 'agent', 'workspace'},
  });
  static const kinds = {'conversation', 'agent', 'workspace', 'global'};
  final Set<String> read;
  final Set<String> write;
}

/// Provider for scoped, provenance-tracked memory retrieval and updates.
class ScopedMemoryProvider implements AgentMemoryGateway {
  ScopedMemoryProvider({
    List<MemoryEntry>? initialEntries,
    MemoryStore? store,
    MemorySemanticIndex? semanticIndex,
    AgentMemoryGateway? remoteGateway,
    this.defaultAgentId,
  }) : _store = store ?? InMemoryMemoryStore(initialEntries),
       _semanticIndex = semanticIndex,
       _remoteGateway = remoteGateway;

  final MemoryStore _store;
  final MemorySemanticIndex? _semanticIndex;
  final AgentMemoryGateway? _remoteGateway;
  final String? defaultAgentId;
  final _backfills = <String, Future<MemoryIndexProgress>>{};
  Future<void> _indexWriteTail = Future<void>.value();

  static const _searchTool = 'memory_search';
  static const _storeTool = 'memory_store';
  static const _updateTool = 'memory_update';
  static const _deleteTool = 'memory_delete';

  /// Canonical list of memory tool definitions exposed to agents and editor UI.
  static const List<ChatToolDefinition> defaultToolDefinitions = [
    ChatToolDefinition(
      name: 'session_search',
      description:
          'Find verbatim transcript passages in this conversation and authorized conversations in the same workspace.',
      parameters: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'limit': {'type': 'integer'},
        },
        'required': ['query'],
      },
    ),
    ChatToolDefinition(
      name: _searchTool,
      description:
          'Search persistent memory within allowed scopes using on-device '
          'semantic retrieval (with keyword fallback) and provenance.',
      parameters: {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description':
                'The search keywords or natural-language query to find relevant memories.',
          },
          'scope': {
            'type': 'string',
            'description':
                'Optional scope filter (e.g., "conversation:123", "agent:abc", "global").',
          },
          'limit': {
            'type': 'integer',
            'description': 'Maximum number of memories to return (default 10).',
          },
        },
        'required': ['query'],
      },
    ),
    ChatToolDefinition(
      name: _storeTool,
      description:
          'Store a new fact, observation, or inference into persistent memory '
          'with scope and provenance.',
      parameters: {
        'type': 'object',
        'properties': {
          'content': {
            'type': 'string',
            'description': 'The detailed text content of the memory.',
          },
          'scope': {
            'type': 'string',
            'description':
                'Target scope (e.g., "conversation:123", "agent:abc", "global"). '
                'Defaults to the current conversation scope.',
          },
          'provenance': {
            'type': 'string',
            'enum': ['user_fact', 'agent_inference', 'tool_observation'],
            'description':
                'Source type of the memory (default "agent_inference").',
          },
        },
        'required': ['content'],
      },
    ),
    ChatToolDefinition(
      name: _updateTool,
      description: 'Update an existing persistent memory entry by ID.',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {
            'type': 'string',
            'description': 'The memory entry ID to update.',
          },
          'content': {
            'type': 'string',
            'description': 'The updated memory content.',
          },
          'provenance': {
            'type': 'string',
            'enum': ['user_fact', 'agent_inference', 'tool_observation'],
            'description': 'Optional updated provenance.',
          },
        },
        'required': ['id', 'content'],
      },
    ),
    ChatToolDefinition(
      name: _deleteTool,
      description: 'Delete a persistent memory entry by ID.',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {
            'type': 'string',
            'description': 'The memory entry ID to delete.',
          },
        },
        'required': ['id'],
      },
    ),
  ];

  bool handlesTool(String toolName) => {
    _searchTool,
    _storeTool,
    _updateTool,
    _deleteTool,
    'session_search',
  }.contains(toolName);

  List<ChatToolDefinition> get toolDefinitions => defaultToolDefinitions;

  @override
  Future<Map<String, dynamic>> executeMemoryTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String sessionId,
    String? agentId,
  }) async {
    final result = await executeTool(
      toolName: toolName,
      arguments: arguments,
      sessionId: sessionId,
      agentId: agentId,
    );
    return result is Map<String, dynamic> ? result : {'result': result};
  }

  Future<dynamic> executeTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String sessionId,
    String? agentId,
  }) async {
    final effectiveAgentId = agentId ?? defaultAgentId;
    final remote = _remoteGateway;
    if (remote != null) {
      return remote.executeMemoryTool(
        toolName: toolName,
        arguments: arguments,
        sessionId: sessionId,
        agentId: effectiveAgentId,
      );
    }

    switch (toolName) {
      case 'session_search':
        final store = _store;
        if (store is! DriftMemoryStore || effectiveAgentId == null) {
          return {'error': 'Persistent scoped transcripts unavailable'};
        }
        return {
          'results': await store.searchHistory(
            agentId: effectiveAgentId,
            sessionId: sessionId,
            query: arguments['query'] as String,
            limit: arguments['limit'] as int? ?? 5,
          ),
        };
      case _searchTool:
        return _search(arguments, sessionId, effectiveAgentId);
      case _storeTool:
        return _storeEntry(arguments, sessionId, effectiveAgentId);
      case _updateTool:
        return _updateEntry(arguments, sessionId, effectiveAgentId);
      case _deleteTool:
        return _deleteEntry(arguments, sessionId, effectiveAgentId);
      default:
        return {'error': 'Unknown memory tool: $toolName'};
    }
  }

  final _ephemeralAccess = <String, MemoryScopeAccess>{};
  Future<MemoryScopeAccess> scopeAccess(String agentId) async {
    final store = _store;
    if (store is! DriftMemoryStore) {
      return _ephemeralAccess[agentId] ?? const MemoryScopeAccess();
    }
    final db = store._db;
    final row =
        await (db.select(db.agentKnowledgeTable)..where(
              (r) => r.agentId.equals(agentId) & r.id.equals('memory-scopes'),
            ))
            .getSingleOrNull();
    if (row == null) return const MemoryScopeAccess();
    final value = jsonDecode(row.payloadJson) as Map;
    if (value['schemaVersion'] != 1) {
      throw const FormatException('Unknown memory policy version');
    }
    return MemoryScopeAccess(
      read: (value['read'] as List).cast<String>().toSet(),
      write: (value['write'] as List).cast<String>().toSet(),
    );
  }

  Future<void> setScopeAccess(
    String agentId, {
    required String kind,
    required bool write,
    required bool allow,
  }) async {
    if (!MemoryScopeAccess.kinds.contains(kind) || agentId.isEmpty) {
      throw ArgumentError('Invalid memory policy');
    }
    await _store.transaction(() async {
      final previous = await scopeAccess(agentId);
      final read = previous.read.toSet(), writes = previous.write.toSet();
      final changed = write ? writes : read;
      if (allow) {
        changed.add(kind);
      } else {
        changed.remove(kind);
      }
      final store = _store;
      if (store is DriftMemoryStore) {
        final db = store._db;
        final old =
            await (db.select(db.agentKnowledgeTable)..where(
                  (r) =>
                      r.agentId.equals(agentId) & r.id.equals('memory-scopes'),
                ))
                .getSingleOrNull();
        await db
            .into(db.agentKnowledgeTable)
            .insertOnConflictUpdate(
              AgentKnowledgeTableCompanion.insert(
                agentId: agentId,
                id: 'memory-scopes',
                kind: 'policy',
                scope: 'agent:$agentId',
                revision: (old?.revision ?? 0) + 1,
                payloadJson: jsonEncode({
                  'schemaVersion': 1,
                  'read': read.toList(),
                  'write': writes.toList(),
                }),
                updatedAt: Value(DateTime.now()),
              ),
            );
      } else {
        _ephemeralAccess[agentId] = MemoryScopeAccess(
          read: read,
          write: writes,
        );
      }
    });
  }

  Future<Set<String>> _scopes(
    String? agentId,
    Iterable<String> sessionIds, {
    bool write = false,
    bool human = false,
  }) async {
    final ids = sessionIds.where((id) => id.isNotEmpty).toSet();
    final store = _store;
    final scopes = {
      'global',
      for (final id in ids) 'conversation:$id',
      if (agentId != null && agentId.isNotEmpty) 'agent:$agentId',
      if (agentId != null && store is DriftMemoryStore)
        ...await store.workspaceScopes(agentId, ids),
    };
    if (human || agentId == null) return scopes;
    final permission = await scopeAccess(agentId);
    final kinds = write ? permission.write : permission.read;
    return scopes.where((s) => kinds.contains(s.split(':').first)).toSet();
  }

  Future<bool> canLearn(String agent, String session, String scope) async =>
      (await _scopes(agent, [session], write: true)).contains(scope);

  /// Reconciles existing authorized memories when a model becomes available,
  /// including rows created before embeddings were configured. Subsequent
  /// calls resume from the records actually present in the index.
  Future<MemoryIndexProgress> backfillIndex({
    required String sessionId,
    String? agentId,
  }) async {
    final scopes = await _scopes(agentId ?? defaultAgentId, [sessionId]);
    return _backfillScopes(scopes);
  }

  Future<MemoryIndexProgress> _backfillScopes(Set<String> scopes) {
    final key = jsonEncode(scopes.toList()..sort());
    return _backfills.putIfAbsent(
      key,
      () => _backfill(scopes).whenComplete(() {
        _backfills.remove(key);
      }),
    );
  }

  Future<MemoryIndexProgress> _backfill(Set<String> scopes) async {
    final index = _semanticIndex;
    final version = index is RecoverableMemorySemanticIndex
        ? await index.prepare()
        : null;
    final rows = (await _store.listByScopes(
      scopes,
    )).where((row) => row.isActive).toList();
    if (index is! RecoverableMemorySemanticIndex || version == null) {
      return (version: null, total: rows.length, indexed: 0, failed: 0);
    }
    var failed = 0;
    for (final entry in rows) {
      if (!index.covers(entry)) {
        try {
          await _syncIndex(entry.id);
        } catch (error, stack) {
          failed++;
          developer.log(
            'Memory index backfill failed for ${entry.id}',
            name: 'app_agent.memory',
            error: error,
            stackTrace: stack,
          );
        }
      }
    }
    final current = (await _store.listByScopes(
      scopes,
    )).where((row) => row.isActive).toList();
    final indexed = current.where(index.covers).length;
    return (
      version: version,
      total: current.length,
      indexed: indexed,
      failed: failed,
    );
  }

  Future<void> _syncIndex(String id) {
    final index = _semanticIndex;
    if (index == null) return Future.value();
    // Read the latest authoritative row inside the queue. An older backfill
    // snapshot cannot resurrect a deletion or replace a more recent edit.
    final next = _indexWriteTail.then((_) async {
      final current = await _store.getById(id);
      if (current == null || !current.isActive) {
        await index.delete(id);
      } else if (index is! RecoverableMemorySemanticIndex ||
          !index.covers(current)) {
        await index.upsert(current);
        if (index is RecoverableMemorySemanticIndex &&
            index.isReady &&
            !index.covers(current)) {
          throw StateError('Vector write was not confirmed for $id');
        }
      }
    });
    _indexWriteTail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _projectMutation(String id) async {
    try {
      await _syncIndex(id);
    } catch (error, stack) {
      // The Drift mutation already committed. Keep its receipt accurate. A
      // failed projection remains uncovered and can be rebuilt later.
      developer.log(
        'Memory projection update failed for $id',
        name: 'app_agent.memory',
        error: error,
        stackTrace: stack,
      );
    }
  }

  Future<Map<String, dynamic>> _search(
    Map<String, dynamic> args,
    String sessionId,
    String? agentId,
  ) async {
    final rawQuery = (args['query'] as String?)?.trim() ?? '';
    final requestedScope = (args['scope'] as String?)?.trim();
    final limit = ((args['limit'] as num?)?.toInt() ?? 10).clamp(1, 50);

    final allowed = await _scopes(agentId, [sessionId]);
    final targetScopes = (requestedScope != null && requestedScope.isNotEmpty)
        ? {if (allowed.contains(requestedScope)) requestedScope}
        : allowed;

    if (targetScopes.isEmpty) {
      return {
        'query': rawQuery,
        'searchMode': 'scope_denied',
        'total': 0,
        'results': const <Map<String, dynamic>>[],
      };
    }

    final semanticIndex = _semanticIndex;
    final hits = rawQuery.isEmpty
        ? null
        : await semanticIndex?.search(
            query: rawQuery,
            scopes: targetScopes,
            limit: limit,
          );
    // Read the source of truth after the asynchronous vector query. Deleted
    // rows, stale revisions, and rows outside these scopes cannot be returned.
    targetScopes.retainAll(await _scopes(agentId, [sessionId]));
    final candidates = (await _store.listByScopes(
      targetScopes,
    )).where((row) => row.isActive).toList();
    final byId = {for (final entry in candidates) entry.id: entry};
    final semantic = <String, double>{};
    for (final hit in hits ?? const <MemorySemanticHit>[]) {
      final entry = byId[hit.entryId];
      if (entry != null &&
          (hit.contentHash == null || hit.contentHash == entry.contentHash)) {
        semantic[entry.id] = hit.score;
      }
    }
    if (semanticIndex is RecoverableMemorySemanticIndex &&
        semanticIndex.isReady &&
        candidates.any((entry) => !semanticIndex.covers(entry))) {
      unawaited(
        _backfillScopes(targetScopes).then<void>(
          (_) {},
          onError: (Object e, StackTrace stack) {
            developer.log(
              'Memory backfill failed',
              name: 'app_agent.memory',
              error: e,
              stackTrace: stack,
            );
          },
        ),
      );
    }

    final query = rawQuery.toLowerCase();
    final queryTokens = query
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final scored = <({MemoryEntry entry, int score})>[];
    for (final entry in candidates) {
      final text = entry.content.toLowerCase();
      var score = 0;
      for (final token in queryTokens) {
        if (text.contains(token)) {
          score += 10;
          if (text.startsWith(token)) score += 5;
        }
      }
      if (score > 0 || queryTokens.isEmpty) {
        scored.add((entry: entry, score: score));
      }
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byDate = b.entry.updatedAt.compareTo(a.entry.updatedAt);
      return byDate == 0 ? a.entry.id.compareTo(b.entry.id) : byDate;
    });
    // Reciprocal-rank fusion gives the full lexical index and the optional
    // vector projection equal influence, including during a partial backfill.
    final ranks = <String, double>{};
    var rank = 0;
    for (final id in semantic.keys) {
      ranks[id] = 1 / (60 + ++rank);
    }
    rank = 0;
    for (final match in scored) {
      final id = match.entry.id;
      ranks[id] = (ranks[id] ?? 0) + 1 / (60 + ++rank);
    }
    final ranked = ranks.keys.toList()
      ..sort((a, b) {
        final byRank = ranks[b]!.compareTo(ranks[a]!);
        if (byRank != 0) return byRank;
        if (semantic.containsKey(a) != semantic.containsKey(b)) {
          return semantic.containsKey(a) ? 1 : -1;
        }
        return a.compareTo(b);
      });
    final results = [
      for (final id in ranked.take(limit))
        byId[id]!.toSummary(score: semantic[id]),
    ];
    return {
      'query': rawQuery,
      'searchMode': semantic.isEmpty
          ? 'keyword_fallback'
          : scored.any((match) => !semantic.containsKey(match.entry.id))
          ? 'hybrid'
          : 'semantic',
      'total': results.length,
      'results': results,
    };
  }

  Future<Map<String, dynamic>> _storeEntry(
    Map<String, dynamic> args,
    String sessionId,
    String? agentId,
  ) async {
    final content = (args['content'] as String).trim();
    final requestedScope = (args['scope'] as String?)?.trim();
    final scope = (requestedScope != null && requestedScope.isNotEmpty)
        ? requestedScope
        : (sessionId.isNotEmpty ? 'conversation:$sessionId' : 'global');
    if (!(await _scopes(agentId, [sessionId], write: true)).contains(scope)) {
      return {
        'status': 'scope_denied',
        'error': 'Memory entry is outside allowed scopes',
      };
    }
    // The model may describe a source but cannot attest a user statement.
    // Verified user facts are created from transcript evidence by learning.
    final reported = args['provenance'] as String?;

    final entry = MemoryEntry.create(
      scope: scope,
      content: content,
      provenance: 'agent_inference',
      metadata: {
        'reportedProvenance': ?reported,
        if (args['_sourceInvocation'] != null)
          'sourceInvocationId': args['_sourceInvocation'],
      },
      sourceId: sessionId.isNotEmpty ? sessionId : agentId,
    );

    final stored = await _store.transaction(() async {
      if (!(await _scopes(agentId, [sessionId], write: true)).contains(scope)) {
        throw StateError('Memory write permission changed');
      }
      final hash = MemoryEntry.normalizedHash(content);
      if ((await _store.listByScopes({
        scope,
      })).any((row) => row.suppresses(hash))) {
        return false;
      }
      await _store.store(entry);
      return true;
    });
    if (!stored) {
      return {
        'status': 'suppressed',
        'error': 'A prior memory revision suppresses this content',
      };
    }
    await _projectMutation(entry.id);

    return {
      'status': 'stored',
      'id': entry.id,
      'contentHash': entry.contentHash,
      'scope': entry.scope,
      'provenance': entry.provenance,
    };
  }

  Future<Map<String, dynamic>> _updateEntry(
    Map<String, dynamic> args,
    String sessionId,
    String? agentId,
  ) async {
    final id = args['id'] as String;
    final content = (args['content'] as String).trim();
    final result = await _reviseEntry(
      id: id,
      scopes: () => _scopes(agentId, [sessionId], write: true),
      actor: 'agent',
      text: content,
      provenance: 'agent_inference',
      expectedRevision: args['revision'] as int?,
      state: MemoryEntryState.active,
    );
    return {...result, 'updated': result['status'] == 'updated'};
  }

  Future<Map<String, dynamic>> _deleteEntry(
    Map<String, dynamic> args,
    String sessionId,
    String? agentId,
  ) async {
    final result = await _reviseEntry(
      id: args['id'] as String,
      scopes: () => _scopes(agentId, [sessionId], write: true),
      actor: 'agent',
      state: MemoryEntryState.deleted,
      expectedRevision: args['revision'] as int?,
    );
    return {...result, 'deleted': result['status'] == 'deleted'};
  }

  /// Inspector callers obtain [sessionIds] from the local agent's stored conversation bindings.
  Future<List<MemoryEntry>> inspect({
    required String agentId,
    required Iterable<String> sessionIds,
  }) async =>
      _store.listByScopes(await _scopes(agentId, sessionIds, human: true));

  Future<MemoryIndexProgress> backfillAgentIndex({
    required String agentId,
    required Iterable<String> sessionIds,
  }) async => _backfillScopes(await _scopes(agentId, sessionIds));

  bool? isIndexed(MemoryEntry entry) {
    final index = _semanticIndex;
    return index is RecoverableMemorySemanticIndex && index.isReady
        ? index.covers(entry)
        : null;
  }

  Future<Map<String, dynamic>> reviseFromInspector({
    required String agentId,
    required Iterable<String> sessionIds,
    required String id,
    required int expectedRevision,
    required MemoryEntryState state,
    String? content,
  }) async => _reviseEntry(
    id: id,
    scopes: () => _scopes(agentId, sessionIds, human: true),
    actor: 'user',
    expectedRevision: expectedRevision,
    state: state,
    text: content,
  );

  Future<Map<String, dynamic>> _reviseEntry({
    required String id,
    required Future<Set<String>> Function() scopes,
    required String actor,
    required MemoryEntryState state,
    int? expectedRevision,
    String? text,
    String? provenance,
  }) async {
    final result = await _store.transaction<Map<String, dynamic>>(() async {
      final old = await _store.getById(id);
      if (old == null || old.state == MemoryEntryState.deleted) {
        return {'id': id, 'error': 'Memory entry not found'};
      }
      if (!(await scopes()).contains(old.scope) ||
          (actor != 'user' && !old.isActive)) {
        return {'id': id, 'error': 'Memory entry is outside allowed scopes'};
      }
      if (expectedRevision != null && old.revision != expectedRevision) {
        return {
          'id': id,
          'status': 'conflict',
          'error': 'Memory revision changed',
        };
      }
      if (text != null && text.trim().isEmpty) {
        return {'id': id, 'error': 'Memory content is empty'};
      }
      if (text != null && actor != 'user') {
        final hash = MemoryEntry.normalizedHash(text);
        if ((await _store.listByScopes({
          old.scope,
        })).any((row) => row.suppresses(hash))) {
          return {
            'id': id,
            'status': 'suppressed',
            'error': 'A prior memory revision suppresses this content',
          };
        }
      }
      final entry = old.revise(
        text: text?.trim(),
        newState: state,
        newProvenance: actor == 'user' && text != null
            ? 'user_fact'
            : provenance,
        actor: actor,
      );
      await _store.store(entry);
      return {
        'id': id,
        'status': state == MemoryEntryState.deleted ? 'deleted' : 'updated',
        'scope': entry.scope,
        'contentHash': entry.contentHash,
        'provenance': entry.provenance,
        'revision': entry.revision,
      };
    });
    if (!result.containsKey('error')) await _projectMutation(id);
    return result;
  }
}
