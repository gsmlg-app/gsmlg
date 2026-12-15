import 'dart:convert';

import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart';

import '../models/agent_metadata.dart';
import '../models/conversation.dart';
import '../models/inference.dart';
import '../models/message.dart';
import '../models/model_config.dart';
import '../services/agent_session_store.dart';
import '../services/agent_artifact_store.dart';
import '../services/agent_workspace_repository.dart';

/// Repository for persisting chat data using Drift database.
abstract class ChatStorageRepository implements AgentSessionStore {
  factory ChatStorageRepository(
    AppDatabase db, {
    AgentArtifactStore? artifacts,
  }) = _DriftChatStorage;

  ChatStorageRepository._(this._db, {AgentArtifactStore? artifacts})
    : _artifacts = artifacts ?? AgentWorkspaceRepository(_db).artifacts;

  final AppDatabase _db;
  final AgentArtifactStore _artifacts;

  // ==========================================================================
  // Conversations
  // ==========================================================================

  /// Loads all conversations ordered by most recently updated.
  /// When [agentId] is given, only that agent's conversations are returned.
  Future<List<Conversation>> loadConversations({String? agentId}) async {
    final rows =
        await (_db.select(_db.chatConversationTable)
              ..where(
                (t) => agentId == null
                    ? const Constant(true)
                    : t.agentId.equals(agentId),
              )
              ..where((c) => c.internalOwner.isNull())
              ..where(
                (c) => notExistsQuery(
                  _db.select(_db.agentChildTable)
                    ..where((child) => child.sessionId.equalsExp(c.id)),
                ),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();

    return rows.map(_conversationFromRow).toList();
  }

  /// Loads a single conversation by ID, including all its messages.
  Future<Conversation?> loadConversation(String id) async {
    final row = await (_db.select(
      _db.chatConversationTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    if (row == null) return null;

    final messages = await loadMessages(id);
    return _conversationFromRow(row).copyWith(messages: messages);
  }

  /// Saves a new conversation or updates an existing one.
  Future<void> saveConversation(Conversation conversation) async {
    await _db.transaction(() async {
      await _db
          .into(_db.chatConversationTable)
          .insert(
            ChatConversationTableCompanion(
              id: Value(conversation.id),
              title: Value(conversation.title),
              titleSource: Value(conversation.titleSource),
              systemPrompt: Value(conversation.systemPrompt),
              agentId: Value(conversation.agentId),
              createdAt: Value(conversation.createdAt),
              updatedAt: Value(conversation.updatedAt),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      // Persist immediate fallbacks, but never replace generated/manual titles.
      if (conversation.titleSource == 'fallback') {
        await (_db.update(_db.chatConversationTable)..where(
              (t) =>
                  t.id.equals(conversation.id) &
                  t.titleSource.equals('fallback') &
                  t.titleRevision.equals(0),
            ))
            .write(
              ChatConversationTableCompanion(title: Value(conversation.title)),
            );
      }
      // Existing generated/manual titles belong exclusively to conditional title updates.
      await (_db.update(
        _db.chatConversationTable,
      )..where((t) => t.id.equals(conversation.id))).write(
        ChatConversationTableCompanion(
          systemPrompt: Value(conversation.systemPrompt),
          updatedAt: Value(conversation.updatedAt),
        ),
      );
      // An unowned (legacy) conversation is claimed once; an existing owner
      // is never replaced.
      if (conversation.agentId != null) {
        await (_db.update(_db.chatConversationTable)
              ..where((t) => t.id.equals(conversation.id) & t.agentId.isNull()))
            .write(
              ChatConversationTableCompanion(
                agentId: Value(conversation.agentId),
              ),
            );
      }
    });
  }

  /// Manual title writes do not change activity ordering.
  Future<void> updateConversationTitle(String id, String title) async {
    await _db.customUpdate(
      "UPDATE chat_conversation_table SET title = ?, title_source = 'manual', title_revision = title_revision + 1 WHERE id = ?",
      variables: [Variable.withString(title), Variable.withString(id)],
      updates: {_db.chatConversationTable},
    );
  }

  /// Never inserts, and rejects changed content or manually managed titles.
  Future<bool> updateAutomaticTitle(Conversation snapshot, String title) async {
    if (!snapshot.hasAutomaticTitle || snapshot.title == title) return false;
    final changed = await _db.customUpdate(
      "UPDATE chat_conversation_table SET title = ?, title_source = 'generated', title_revision = title_revision + 1 "
      "WHERE id = ? AND content_revision = ? AND title_revision = ? AND title_source IN ('fallback', 'generated') AND title != ?",
      variables: [
        Variable.withString(title),
        Variable.withString(snapshot.id),
        Variable.withInt(snapshot.contentRevision),
        Variable.withInt(snapshot.titleRevision),
        Variable.withString(title),
      ],
      updates: {_db.chatConversationTable},
    );
    return changed == 1;
  }

  Future<void> _requireSessionIdle(String? session) async {
    final busy = await _db
        .customSelect(
          '''
      SELECT r.run_id FROM agent_run_table r
      LEFT JOIN agent_occurrence_table o ON o.run_id = r.run_id
      LEFT JOIN agent_schedule_table s ON s.id = o.schedule_id
      WHERE r.status IN ('active','queued') AND (
        ? = '' OR r.session_id = ? OR json_extract(s.config_json,'\$.session') = ?)
      LIMIT 1
      ''',
          variables: [
            for (var i = 0; i < 3; i++) Variable.withString(session ?? ''),
          ],
        )
        .getSingleOrNull();
    if (busy != null) {
      throw StateError('Stop active work before modifying this conversation');
    }
    final jobs = _db.select(_db.agentShellJobTable)
      ..where((j) => j.status.isIn(['starting', 'running', 'stopping']));
    if (session != null) jobs.where((j) => j.sessionId.equals(session));
    if (await (jobs..limit(1)).getSingleOrNull() != null) {
      throw StateError(
        'Stop active processes before modifying this conversation',
      );
    }
  }

  Future<void> deleteConversation(String id) => _deleteSessions(id);

  /// A bulk delete is atomic, including its associated schedule and channel grants.
  Future<void> deleteAllConversations() => _deleteSessions(null);

  Future<void> _deleteSessions(String? id) async {
    await _db.transaction(() async {
      if (id == null) {
        await _requireSessionIdle(null);
        await _deleteSessionRecords(null);
        return;
      }
      final sessions = await _ownedSessions(id);
      for (final session in sessions) {
        await _requireSessionIdle(session);
      }
      for (final session in sessions) {
        await _deleteSessionRecords(session);
      }
    });
    await _artifacts.purgeDeletedFiles();
  }

  /// Before schema v28 a deletion could leave an executable request and event
  /// stream behind. A v1 coordinator request and its conversation were inserted
  /// together, so a missing conversation identifies a formerly deleted session.
  Future<void> redactLegacyOrphans() => _db.transaction(() async {
    final orphans = await _db.customSelect(r"""
      SELECT DISTINCT r.session_id FROM agent_run_table r
      WHERE NOT EXISTS (SELECT 1 FROM chat_conversation_table c WHERE c.id=r.session_id)
        AND json_valid(r.request_json)
        AND json_extract(r.request_json,'$.schemaVersion')=1
        AND json_extract(r.request_json,'$.sessionId')=r.session_id
        AND json_extract(r.request_json,'$.agentId')=r.agent_id
    """).get();
    final sessions = <String>{};
    for (final row in orphans) {
      sessions.addAll(await _ownedSessions(row.read<String>('session_id')));
    }
    for (final session in sessions) {
      // Recovery runs before dispatch. No process can legitimately claim the
      // old records or run a queued descendant of a deleted session again.
      await (_db.update(_db.agentRunTable)..where(
            (r) =>
                r.sessionId.equals(session) &
                r.status.isIn(['active', 'queued']),
          ))
          .write(
            const AgentRunTableCompanion(
              status: Value('interrupted'),
              stopRequested: Value(true),
            ),
          );
      await _deleteSessionRecords(session);
    }
  });

  Future<List<String>> _ownedSessions(String owner) async {
    // Hidden document, scheduler and child sessions can themselves own children.
    final rows = await _db
        .customSelect(
          'WITH RECURSIVE owned(id) AS (SELECT ? UNION '
          'SELECT c.id FROM chat_conversation_table c JOIN owned o ON c.internal_owner=o.id UNION '
          'SELECT c.session_id FROM agent_child_table c JOIN agent_run_table r ON c.parent_run_id=r.run_id '
          'JOIN owned o ON r.session_id=o.id) SELECT id FROM owned',
          variables: [Variable.withString(owner)],
        )
        .get();
    return [for (final r in rows) r.read<String>('id')];
  }

  Future<void> _deleteSessionRecords(String? id) async {
    await _redactExecutions(id);
    await _db.customUpdate(
      "UPDATE agent_schedule_table SET enabled=0,next_at=NULL WHERE json_extract(config_json,'\$.session') IS NOT NULL "
      "AND (?='' OR json_extract(config_json,'\$.session')=?)",
      variables: [Variable.withString(id ?? ''), Variable.withString(id ?? '')],
      updates: {_db.agentScheduleTable},
    );
    final channels = _db.update(_db.agentChannelBindingTable);
    final goals = _db.update(_db.agentGoalTable)
      ..where((g) => g.status.isNotIn(['completed', 'cancelled']));
    final workspace = _db.delete(_db.agentWorkspaceBindingTable);
    final chunks = _db.delete(_db.agentStateChunkTable);
    final state = _db.delete(_db.agentSessionStateTable);
    final messages = _db.delete(_db.chatMessageTable);
    final conversations = _db.delete(_db.chatConversationTable);
    if (id != null) {
      channels.where((c) => c.sessionId.equals(id));
      goals.where((g) => g.sessionId.equals(id));
      workspace.where((b) => b.sessionId.equals(id));
      chunks.where((s) => s.sessionId.equals(id));
      state.where((s) => s.sessionId.equals(id));
      messages.where((m) => m.conversationId.equals(id));
      conversations.where((c) => c.id.equals(id));
    }
    await channels.write(
      const AgentChannelBindingTableCompanion(enabled: Value(false)),
    );
    await goals.write(
      const AgentGoalTableCompanion(status: Value('cancelled')),
    );
    await workspace.go();
    await chunks.go();
    await state.go();
    await messages.go();
    await conversations.go();
  }

  /// Keep ownership, counters and statuses for audit. Prompts, output, command
  /// payloads and immutable history snapshots have the conversation's lifetime.
  Future<void> _redactExecutions(String? id) async {
    final runs = _db.selectOnly(_db.agentRunTable)
      ..addColumns([_db.agentRunTable.runId]);
    final goals = _db.selectOnly(_db.agentGoalTable)
      ..addColumns([_db.agentGoalTable.id]);
    final bindings = _db.selectOnly(_db.agentChannelBindingTable)
      ..addColumns([_db.agentChannelBindingTable.id]);
    final jobs = _db.selectOnly(_db.agentShellJobTable)
      ..addColumns([_db.agentShellJobTable.id]);
    final history = _db.delete(_db.agentRunHistoryTable);
    final requests = _db.update(_db.agentRunTable);
    final goalRows = _db.update(_db.agentGoalTable);
    final invocations = _db.update(_db.agentInvocationTable);
    final children = _db.update(_db.agentChildTable);
    final shell = _db.update(_db.agentShellJobTable);
    if (id != null) {
      runs.where(_db.agentRunTable.sessionId.equals(id));
      goals.where(_db.agentGoalTable.sessionId.equals(id));
      bindings.where(_db.agentChannelBindingTable.sessionId.equals(id));
      jobs.where(_db.agentShellJobTable.sessionId.equals(id));
      history.where((r) => r.sessionId.equals(id));
      requests.where((r) => r.sessionId.equals(id));
      goalRows.where((g) => g.sessionId.equals(id));
      invocations.where((i) => i.sessionId.equals(id));
      children.where((c) => c.sessionId.equals(id));
      shell.where((j) => j.sessionId.equals(id));
    }
    await _artifacts.forgetSession(id);
    await history.go();
    await (_db.delete(
      _db.agentRunEventTable,
    )..where((e) => e.runId.isInQuery(runs))).go();
    await requests.write(
      const AgentRunTableCompanion(requestJson: Value('{"redacted":true}')),
    );
    await goalRows.write(
      const AgentGoalTableCompanion(
        contractJson: Value(
          '{"schemaVersion":1,"outcome":"","verification":[],"boundaries":{}}',
        ),
        planJson: Value('[]'),
        checksJson: Value('[]'),
        waitJson: Value(null),
      ),
    );
    await (_db.delete(
      _db.agentCommandTable,
    )..where((c) => c.goalId.isInQuery(goals))).go();
    await (_db.update(_db.agentApprovalTable)..where(
          (a) =>
              a.runId.isInQuery(runs) &
              a.status.isIn(['pending', 'allowed']) &
              a.consumedAt.isNull(),
        ))
        .write(const AgentApprovalTableCompanion(status: Value('cancelled')));
    await invocations.write(
      const AgentInvocationTableCompanion(
        arguments: Value('{}'),
        receiptJson: Value(null),
      ),
    );
    await children.write(const AgentChildTableCompanion(prompt: Value('')));
    await shell.write(
      const AgentShellJobTableCompanion(
        command: Value('[]'),
        cwd: Value(''),
        failure: Value(null),
      ),
    );
    await (_db.delete(
      _db.agentShellLogTable,
    )..where((l) => l.jobId.isInQuery(jobs))).go();
    await (_db.delete(
      _db.agentGatewayRequestTable,
    )..where((r) => r.bindingId.isInQuery(bindings))).go();
    await (_db.delete(
      _db.agentChannelInboxTable,
    )..where((r) => r.channelId.isInQuery(bindings))).go();
    final occurrences = _db.selectOnly(_db.agentOccurrenceTable)
      ..addColumns([_db.agentOccurrenceTable.id])
      ..where(_db.agentOccurrenceTable.runId.isInQuery(runs));
    await (_db.delete(
      _db.agentDeliveryTable,
    )..where((d) => d.occurrenceId.isInQuery(occurrences))).go();
    await (_db.update(_db.agentOccurrenceTable)
          ..where((o) => o.runId.isInQuery(runs) & o.status.equals('running')))
        .write(const AgentOccurrenceTableCompanion(status: Value('cancelled')));
    await (_db.update(_db.agentOccurrenceTable)
          ..where((o) => o.runId.isInQuery(runs)))
        .write(const AgentOccurrenceTableCompanion(resultJson: Value(null)));
  }

  // ==========================================================================
  // Agent Session State
  // ==========================================================================

  Future<void> _deleteChunks(String sessionId) async {
    await (_db.delete(
      _db.agentStateChunkTable,
    )..where((t) => t.sessionId.equals(sessionId))).go();
  }

  @override
  Future<void> saveAgentState(String sessionId, String stateJson) =>
      _db.transaction(() async {
        await _deleteChunks(sessionId);
        await _saveHead(sessionId, stateJson);
      });

  Future<void> _saveHead(String sessionId, String stateJson) async {
    await _db
        .into(_db.agentSessionStateTable)
        .insertOnConflictUpdate(
          AgentSessionStateTableCompanion(
            sessionId: Value(sessionId),
            stateJson: Value(stateJson),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  @override
  Future<void> deleteAgentState(String sessionId) => _db.transaction(() async {
    await _deleteChunks(sessionId);
    await (_db.delete(
      _db.agentSessionStateTable,
    )..where((t) => t.sessionId.equals(sessionId))).go();
  });

  // ==========================================================================
  // Messages
  // ==========================================================================

  /// Loads all messages for a conversation ordered chronologically.
  @override
  Future<List<Message>> loadMessages(String conversationId) async {
    final rows =
        await (_db.select(_db.chatMessageTable)
              ..where((t) => t.conversationId.equals(conversationId))
              ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
            .get();

    final indexed = rows.indexed.toList();
    indexed.sort((a, b) {
      final aMicros = _rowMicrosecondTimestamp(a.$2);
      final bMicros = _rowMicrosecondTimestamp(b.$2);
      final cmp = aMicros.compareTo(bMicros);
      return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
    });

    return [for (final (_, row) in indexed) _messageFromRow(row)];
  }

  int _rowMicrosecondTimestamp(ChatMessageTableData row) {
    final meta = AgentMessageMetadata.decode(row.agentMetadata);
    return meta?.microsecondTimestamp ?? row.timestamp.microsecondsSinceEpoch;
  }

  /// Saves a new message or updates an existing one.
  @override
  Future<void> saveMessage(Message message) async {
    int? tokenCount;
    ChatResponseInfo? responseInfo;
    Uint8List? primaryImageBytes;
    String? metadata;
    if (message is AssistantMessage) {
      tokenCount = message.tokenCount;
      responseInfo = message.responseInfo;
      final existing = AgentMessageMetadata.decode(message.agentMetadata);
      if (existing?.microsecondTimestamp != null) {
        metadata = message.agentMetadata;
      } else {
        metadata = AgentMessageMetadata(
          version: existing?.version ?? 1,
          toolCalls: existing?.toolCalls ?? const [],
          contentBlocks: existing?.contentBlocks ?? const [],
          thought: existing?.thought ?? message.thinkingContent,
          thoughtSignature: existing?.thoughtSignature,
          responseId: existing?.responseId,
          model: existing?.model,
          toolCallId: existing?.toolCallId,
          toolName: existing?.toolName,
          toolArguments: existing?.toolArguments,
          isError: existing?.isError,
          receiptStatus: existing?.receiptStatus,
          microsecondTimestamp: message.timestamp.microsecondsSinceEpoch,
        ).encode();
      }
    } else if (message is ToolResponseMessage) {
      final existing = AgentMessageMetadata.decode(message.agentMetadata);
      metadata = AgentMessageMetadata(
        version: existing?.version ?? 1,
        toolCalls: existing?.toolCalls ?? const [],
        contentBlocks: existing?.contentBlocks ?? const [],
        thought: existing?.thought,
        thoughtSignature: existing?.thoughtSignature,
        responseId: existing?.responseId,
        model: existing?.model,
        toolCallId: message.toolCallId ?? existing?.toolCallId,
        toolName: message.toolName.isNotEmpty
            ? message.toolName
            : existing?.toolName,
        toolArguments: existing?.toolArguments,
        isError: message.isError || (existing?.isError ?? false),
        receiptId: existing?.receiptId,
        receiptStatus: existing?.receiptStatus,
        microsecondTimestamp:
            existing?.microsecondTimestamp ??
            message.timestamp.microsecondsSinceEpoch,
      ).encode();
    } else if (message is UserMessage) {
      primaryImageBytes =
          message.imageBytes ?? message.inlineImages.firstOrNull?.bytes;
      metadata = _encodeUserAttachments(
        message.attachments,
        primaryImageBytes,
        timestamp: message.timestamp,
      );
    } else if (message is SystemMessage) {
      metadata = AgentMessageMetadata(
        version: 1,
        microsecondTimestamp: message.timestamp.microsecondsSinceEpoch,
      ).encode();
    }

    await _db
        .into(_db.chatMessageTable)
        .insertOnConflictUpdate(
          ChatMessageTableCompanion(
            id: Value(message.id),
            conversationId: Value(message.conversationId),
            role: Value(message.role),
            content: Value(message.content),
            tokenCount: Value(tokenCount),
            completedSuccessfully: Value(
              message is AssistantMessage &&
                  message.completedSuccessfully &&
                  !message.isStreaming,
            ),
            responseOutputTokens: Value(responseInfo?.outputTokens),
            responseContextTokens: Value(responseInfo?.contextTokens),
            responseMaxOutputTokens: Value(responseInfo?.maxOutputTokens),
            responseDurationMs: Value(responseInfo?.duration.inMilliseconds),
            responseTimeToFirstTokenMs: Value(
              responseInfo?.timeToFirstToken?.inMilliseconds,
            ),
            imageBytes: Value(primaryImageBytes),
            toolName: Value(
              message is ToolResponseMessage ? message.toolName : null,
            ),
            agentMetadata: Value(metadata),
            timestamp: Value(message.timestamp),
          ),
        );

    // Update conversation's updatedAt
    await (_db.update(
      _db.chatConversationTable,
    )..where((t) => t.id.equals(message.conversationId))).write(
      ChatConversationTableCompanion(updatedAt: Value(DateTime.now())),
    );
  }

  /// Updates the content of an existing message.
  Future<void> updateMessageContent(String id, String content) async {
    await (_db.update(_db.chatMessageTable)..where((t) => t.id.equals(id)))
        .write(ChatMessageTableCompanion(content: Value(content)));
  }

  /// Deletes a message by ID.
  @override
  Future<void> deleteMessage(String id) async {
    await (_db.delete(
      _db.chatMessageTable,
    )..where((t) => t.id.equals(id))).go();
  }

  /// Deletes all messages in a conversation and clears its persisted agent state.
  Future<void> clearConversationMessages(String conversationId) =>
      _db.transaction(() async {
        await _requireSessionIdle(conversationId);
        await deleteAgentState(conversationId);
        await (_db.delete(
          _db.chatMessageTable,
        )..where((t) => t.conversationId.equals(conversationId))).go();
      });

  // ==========================================================================
  // Settings
  // ==========================================================================

  /// Loads the model configuration from the database.
  Future<ModelConfig> loadSettings() async {
    final row = await (_db.select(
      _db.chatSettingsTable,
    )..where((t) => t.key.equals('default'))).getSingleOrNull();

    if (row == null) {
      return ModelConfig.platformDefaultConfig;
    }

    return ModelConfig(
      inferenceMode: _parseInferenceMode(row.inferenceMode),
      modelType: _parseModelType(row.modelType),
      customModelPath: row.customModelPath,
      localModelId: row.localModelId,
      maxTokens: row.maxTokens,
      temperature: row.temperatureX100 / 100.0,
      topK: row.topK,
      backend: _parseBackend(row.backend),
      remoteProvider: _parseRemoteProvider(row.remoteProvider),
      remoteApiType: _parseRemoteApiType(
        row.remoteApiType,
        providerName: row.remoteProvider,
      ),
      remoteAccountId: row.remoteAccountId,
      remoteBaseUrl: row.remoteBaseUrl,
      remoteModel: row.remoteModel,
      remoteAuthType: _parseRemoteAuthType(row.remoteAuthType),
      remoteAuthHeaderName: row.remoteAuthHeaderName,
      remoteStreamingEnabled: row.remoteStreamingEnabled,
      remoteThinkingEffort: _parseRemoteThinkingEffort(
        row.remoteThinkingEffort,
      ),
    ).withSupportedBackendForCurrentPlatform();
  }

  /// Saves the model configuration to the database.
  Future<void> saveSettings(ModelConfig config) async {
    await _db
        .into(_db.chatSettingsTable)
        .insertOnConflictUpdate(
          ChatSettingsTableCompanion(
            key: const Value('default'),
            inferenceMode: Value(_inferenceModeToString(config.inferenceMode)),
            modelType: Value(_modelTypeToString(config.modelType)),
            customModelPath: Value(config.customModelPath),
            localModelId: Value(config.localModelId),
            maxTokens: Value(config.maxTokens),
            temperatureX100: Value((config.temperature * 100).round()),
            topK: Value(config.topK),
            backend: Value(_backendToString(config.backend)),
            remoteProvider: Value(
              _remoteProviderToString(config.remoteProvider),
            ),
            remoteApiType: Value(_remoteApiTypeToString(config.remoteApiType)),
            remoteAccountId: Value(config.remoteAccountId),
            remoteBaseUrl: Value(config.remoteBaseUrl),
            remoteModel: Value(config.remoteModel),
            remoteAuthType: Value(
              _remoteAuthTypeToString(config.remoteAuthType),
            ),
            remoteAuthHeaderName: Value(config.remoteAuthHeaderName),
            remoteStreamingEnabled: Value(config.remoteStreamingEnabled),
            remoteThinkingEffort: Value(
              _remoteThinkingEffortToString(config.remoteThinkingEffort),
            ),
          ),
        );
  }

  /// Loads the default system prompt from settings.
  Future<String?> loadDefaultSystemPrompt() async {
    final row = await (_db.select(
      _db.chatSettingsTable,
    )..where((t) => t.key.equals('default'))).getSingleOrNull();

    return row?.defaultSystemPrompt;
  }

  /// Saves the default system prompt to settings.
  Future<void> saveDefaultSystemPrompt(String? prompt) async {
    await _db
        .into(_db.chatSettingsTable)
        .insertOnConflictUpdate(
          ChatSettingsTableCompanion(
            key: const Value('default'),
            defaultSystemPrompt: Value(prompt),
          ),
        );
  }

  // ==========================================================================
  // Helpers
  // ==========================================================================

  Conversation _conversationFromRow(ChatConversationTableData row) {
    return Conversation(
      id: row.id,
      title: row.title,
      titleSource: row.titleSource,
      titleRevision: row.titleRevision,
      contentRevision: row.contentRevision,
      systemPrompt: row.systemPrompt,
      agentId: row.agentId,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  Message _messageFromRow(ChatMessageTableData row) {
    return switch (row.role) {
      'user' => UserMessage(
        id: row.id,
        content: row.content,
        conversationId: row.conversationId,
        timestamp: row.timestamp,
        imageBytes: row.imageBytes,
        attachments: _decodeUserAttachments(row.agentMetadata, row.imageBytes),
      ),
      'assistant' => () {
        final meta = AgentMessageMetadata.decode(row.agentMetadata);
        return AssistantMessage(
          completedSuccessfully: row.completedSuccessfully,
          id: row.id,
          content: row.content,
          conversationId: row.conversationId,
          timestamp: row.timestamp,
          tokenCount: row.tokenCount,
          thinkingContent: meta?.thought,
          responseInfo: _responseInfoFromRow(row),
          agentMetadata: row.agentMetadata,
        );
      }(),
      'system' => SystemMessage(
        id: row.id,
        content: row.content,
        conversationId: row.conversationId,
        timestamp: row.timestamp,
      ),
      'tool_response' => () {
        final meta = AgentMessageMetadata.decode(row.agentMetadata);
        return ToolResponseMessage(
          id: row.id,
          content: row.content,
          conversationId: row.conversationId,
          timestamp: row.timestamp,
          toolName: row.toolName ?? meta?.toolName ?? 'unknown',
          toolCallId: meta?.toolCallId,
          isError: meta?.isError ?? false,
          agentMetadata: row.agentMetadata,
        );
      }(),
      _ => UserMessage(
        id: row.id,
        content: row.content,
        conversationId: row.conversationId,
        timestamp: row.timestamp,
      ),
    };
  }

  ChatResponseInfo? _responseInfoFromRow(ChatMessageTableData row) {
    final outputTokens = row.responseOutputTokens;
    final durationMs = row.responseDurationMs;
    if (outputTokens == null || durationMs == null) return null;

    return ChatResponseInfo(
      outputTokens: outputTokens,
      contextTokens: row.responseContextTokens,
      maxOutputTokens: row.responseMaxOutputTokens,
      duration: Duration(milliseconds: durationMs),
      timeToFirstToken: row.responseTimeToFirstTokenMs == null
          ? null
          : Duration(milliseconds: row.responseTimeToFirstTokenMs!),
    );
  }

  GemmaModelType _parseModelType(String value) {
    return switch (value) {
      'gemma2bIt' => GemmaModelType.gemma2bIt,
      'gemma7bIt' => GemmaModelType.gemma7bIt,
      'custom' => GemmaModelType.custom,
      _ => GemmaModelType.gemma2bIt,
    };
  }

  ChatInferenceMode _parseInferenceMode(String value) {
    return switch (value) {
      'remote' => ChatInferenceMode.remote,
      _ => ChatInferenceMode.local,
    };
  }

  String _inferenceModeToString(ChatInferenceMode mode) {
    return switch (mode) {
      ChatInferenceMode.local => 'local',
      ChatInferenceMode.remote => 'remote',
    };
  }

  RemoteLlmProvider _parseRemoteProvider(String value) {
    return switch (value) {
      'openAiCompatible' => RemoteLlmProvider.openAiCompatible,
      'openAi' => RemoteLlmProvider.openAi,
      'anthropic' => RemoteLlmProvider.anthropic,
      'openRouter' => RemoteLlmProvider.openRouter,
      'groq' => RemoteLlmProvider.groq,
      'deepSeek' => RemoteLlmProvider.deepSeek,
      _ => RemoteLlmProvider.openAiCompatible,
    };
  }

  String _remoteProviderToString(RemoteLlmProvider provider) {
    return switch (provider) {
      RemoteLlmProvider.openAiCompatible => 'openAiCompatible',
      RemoteLlmProvider.openAi => 'openAi',
      RemoteLlmProvider.anthropic => 'anthropic',
      RemoteLlmProvider.openRouter => 'openRouter',
      RemoteLlmProvider.groq => 'groq',
      RemoteLlmProvider.deepSeek => 'deepSeek',
    };
  }

  RemoteLlmApiType _parseRemoteApiType(
    String value, {
    required String providerName,
  }) {
    return switch (value) {
      'openAiChatCompletions' => RemoteLlmApiType.openAiChatCompletions,
      'openAiResponses' => RemoteLlmApiType.openAiResponses,
      'anthropicMessages' => RemoteLlmApiType.anthropicMessages,
      _ => _parseRemoteProvider(providerName).defaultApiType,
    };
  }

  String _remoteApiTypeToString(RemoteLlmApiType apiType) {
    return switch (apiType) {
      RemoteLlmApiType.openAiChatCompletions => 'openAiChatCompletions',
      RemoteLlmApiType.openAiResponses => 'openAiResponses',
      RemoteLlmApiType.anthropicMessages => 'anthropicMessages',
    };
  }

  RemoteAuthType _parseRemoteAuthType(String value) {
    return switch (value) {
      'bearerToken' => RemoteAuthType.bearerToken,
      'xApiKey' => RemoteAuthType.xApiKey,
      'customHeader' => RemoteAuthType.customHeader,
      _ => RemoteAuthType.providerDefault,
    };
  }

  String _remoteAuthTypeToString(RemoteAuthType authType) {
    return switch (authType) {
      RemoteAuthType.providerDefault => 'providerDefault',
      RemoteAuthType.bearerToken => 'bearerToken',
      RemoteAuthType.xApiKey => 'xApiKey',
      RemoteAuthType.customHeader => 'customHeader',
    };
  }

  RemoteThinkingEffort _parseRemoteThinkingEffort(String value) {
    return switch (value) {
      'high' => RemoteThinkingEffort.high,
      'max' => RemoteThinkingEffort.max,
      _ => RemoteThinkingEffort.off,
    };
  }

  String _remoteThinkingEffortToString(RemoteThinkingEffort effort) {
    return switch (effort) {
      RemoteThinkingEffort.off => 'off',
      RemoteThinkingEffort.high => 'high',
      RemoteThinkingEffort.max => 'max',
    };
  }

  String _modelTypeToString(GemmaModelType type) {
    return switch (type) {
      GemmaModelType.gemma2bIt => 'gemma2bIt',
      GemmaModelType.gemma7bIt => 'gemma7bIt',
      GemmaModelType.custom => 'custom',
    };
  }

  GemmaBackend _parseBackend(String value) {
    final backend = switch (value) {
      'cpu' => GemmaBackend.cpu,
      'metal' || 'gpu' => GemmaBackend.metal,
      'cuda' => GemmaBackend.cuda,
      'vulkan' => GemmaBackend.vulkan,
      _ => defaultGemmaBackendForCurrentPlatform(),
    };
    return backend.isSupportedOnCurrentPlatform
        ? backend
        : defaultGemmaBackendForCurrentPlatform();
  }

  String _backendToString(GemmaBackend backend) {
    return backend.name;
  }

  static const int _maxPersistedInlineAttachmentBytes = 16 * 1024 * 1024;

  String _encodeUserAttachments(
    List<ChatAttachment> attachments,
    Uint8List? primaryImageBytes, {
    required DateTime timestamp,
  }) {
    var usedPrimaryImageBytes = false;
    final encoded = <Map<String, dynamic>>[];

    for (final attachment in attachments) {
      final bytes = attachment.bytes;
      final item = <String, dynamic>{
        'id': attachment.id,
        'name': attachment.name,
        if (attachment.mimeType != null) 'mimeType': attachment.mimeType,
        if (attachment.sizeBytes != null)
          'sizeBytes': attachment.sizeBytes
        else if (bytes != null)
          'sizeBytes': bytes.length,
      };
      if (bytes != null && bytes.isNotEmpty) {
        if (!usedPrimaryImageBytes &&
            primaryImageBytes != null &&
            identical(bytes, primaryImageBytes)) {
          item['usesImageBytes'] = true;
          usedPrimaryImageBytes = true;
        } else if (bytes.length <= _maxPersistedInlineAttachmentBytes) {
          item['bytesBase64'] = base64Encode(bytes);
        }
      }
      encoded.add(item);
    }

    return jsonEncode({
      'version': 1,
      'microsecondTimestamp': timestamp.microsecondsSinceEpoch,
      if (encoded.isNotEmpty) 'attachments': encoded,
    });
  }

  List<ChatAttachment> _decodeUserAttachments(
    String? rawMetadata,
    Uint8List? imageBytes,
  ) {
    if (rawMetadata == null || rawMetadata.isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawMetadata);
      if (decoded is! Map<String, dynamic>) return const [];
      final rawList = decoded['attachments'];
      if (rawList is! List) return const [];

      final attachments = <ChatAttachment>[];
      for (final entry in rawList) {
        if (entry is! Map) continue;
        final id = entry['id'];
        final name = entry['name'];
        if (id is! String || name is! String) continue;

        Uint8List? bytes;
        if (entry['usesImageBytes'] == true) {
          bytes = imageBytes;
        } else {
          final b64 = entry['bytesBase64'];
          if (b64 is String && b64.isNotEmpty) {
            try {
              bytes = base64Decode(b64);
            } on FormatException {
              bytes = null;
            }
          }
        }

        final sizeBytes = entry['sizeBytes'] is int
            ? entry['sizeBytes'] as int
            : bytes?.length;
        final mimeType = entry['mimeType'] is String
            ? entry['mimeType'] as String
            : null;

        attachments.add(
          ChatAttachment(
            id: id,
            name: name,
            sizeBytes: sizeBytes,
            mimeType: mimeType,
            bytes: bytes,
          ),
        );
      }
      return attachments;
    } on FormatException {
      return const [];
    }
  }
}

/// Keep the optional incremental protocol off the public repository interface:
/// in-memory and external implementations may only support full state writes.
final class _DriftChatStorage extends ChatStorageRepository
    implements IncrementalSessionStore {
  _DriftChatStorage(super.db, {super.artifacts}) : super._();

  Future<String?> _readHead(String sessionId) async {
    final row = await (_db.select(
      _db.agentSessionStateTable,
    )..where((t) => t.sessionId.equals(sessionId))).getSingleOrNull();
    return row?.stateJson;
  }

  @override
  Future<String?> loadAgentState(String sessionId) async =>
      (await readSnapshot(sessionId)).json;

  @override
  Future<SessionSnapshot> readSnapshot(String sessionId) =>
      _db.transaction(() async {
        final raw = await _readHead(sessionId);
        final revision = agentStateRevision(raw);
        // Old JSON may be large. Avoid decoding it on the host. A segmented
        // head is small and must be recognized regardless of JSON key order.
        if (raw == null || !raw.contains('"_segments"')) {
          return (head: raw, revision: revision, segments: const <String>[]);
        }
        final head = jsonDecode(raw);
        if (head is! Map || !head.containsKey('_segments')) {
          return (head: raw, revision: revision, segments: const <String>[]);
        }
        if (head['sessionId'] != sessionId || head['_chain'] is! String) {
          throw StateError('Invalid agent session head');
        }
        final count = head['_segments'];
        final rows =
            await (_db.select(_db.agentStateChunkTable)
                  ..where((t) => t.sessionId.equals(sessionId))
                  ..orderBy([(t) => OrderingTerm.asc(t.sequence)]))
                .get();
        if (count is! int || count < 1 || count != rows.length) {
          throw StateError('Incomplete agent session snapshot');
        }
        for (final (i, row) in rows.indexed) {
          if (row.sequence != i) throw StateError('Agent session segment gap');
        }
        return (
          head: raw,
          revision: revision,
          segments: [for (final row in rows) row.payload],
        );
      });

  @override
  Future<String> commitDelta(String sessionId, SessionDelta delta) =>
      _db.transaction(() async {
        final raw = await _readHead(sessionId);
        if (agentStateRevision(raw) != delta.expectedRevision) {
          throw StateError('Session state changed before worker commit');
        }
        final header = jsonDecode(delta.header) as Map<String, dynamic>;
        final index = delta.index;
        if (header['sessionId'] != sessionId ||
            header.containsKey('_segments') ||
            header.containsKey('_chain') ||
            header.containsKey('history') ||
            header.containsKey('usages') ||
            index < 0 ||
            (index == 0 && delta.payload == null) ||
            (index > 0 &&
                (raw == null || jsonDecode(raw)['_segments'] != index))) {
          throw StateError('Invalid agent session segment');
        }
        if (index == 0) await _deleteChunks(sessionId);
        final payload = delta.payload;
        if (payload != null) {
          await _db
              .into(_db.agentStateChunkTable)
              .insert(
                AgentStateChunkTableCompanion.insert(
                  sessionId: sessionId,
                  sequence: index,
                  payload: payload,
                ),
              );
        }
        final head = jsonEncode({
          '_segments': index + (payload == null ? 0 : 1),
          '_chain': agentStateRevision(
            '${delta.expectedRevision}:${payload ?? ''}',
          ),
          ...header,
        });
        await _saveHead(sessionId, head);
        return agentStateRevision(head)!;
      });
}
