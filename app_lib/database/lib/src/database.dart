import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'tables/agent_definition.dart';
import 'tables/agent_execution.dart';
import 'tables/agent_automation.dart';
import 'tables/agent_workspace.dart';
import 'tables/agent_knowledge.dart';
import 'tables/agent_memory.dart';
import 'tables/agent_session_state.dart';
import 'tables/chat_conversation.dart';
import 'tables/chat_message.dart';
import 'tables/chat_settings.dart';
import 'tables/dns_zone.dart';
import 'tables/github_repo.dart';
import 'tables/knowledge.dart';
import 'tables/monitor_host.dart';
import 'tables/monitor_trusted_cert.dart';
import 'tables/service_account.dart';
import 'tables/tts_dataset_clip.dart';
import 'tables/tts_dataset_project.dart';
import 'tables/tts_dataset_prompt.dart';
import 'tables/tts_dataset_speaker.dart';
import 'tables/tts_dataset_validation_issue.dart';
import 'tables/whois_history.dart';
import 'tables/ssh_keys.dart';
import 'tables/ssh_hosts.dart';
import 'tables/shell_profiles.dart';
import 'tables/vnc_hosts.dart';
import 'type_converter.dart';

export 'tables/agent_definition.dart';
export 'tables/agent_memory.dart';
export 'tables/agent_session_state.dart';
export 'tables/chat_conversation.dart';
export 'tables/chat_message.dart';
export 'tables/chat_settings.dart';
export 'tables/dns_zone.dart';
export 'tables/github_repo.dart';
export 'tables/monitor_host.dart';
export 'tables/monitor_trusted_cert.dart';
export 'tables/service_account.dart';
export 'tables/tts_dataset_clip.dart';
export 'tables/tts_dataset_project.dart';
export 'tables/tts_dataset_prompt.dart';
export 'tables/tts_dataset_speaker.dart';
export 'tables/tts_dataset_validation_issue.dart';
export 'tables/whois_history.dart';
export 'tables/ssh_keys.dart' show SshKeyAlgorithm;
export 'tables/ssh_hosts.dart' show SshIdentityType;
export 'tables/shell_profiles.dart' show ShellType, CursorStyleType;
export 'tables/vnc_hosts.dart' show VncHostAuthType;
export 'type_converter.dart';

part 'database.g.dart';

@DriftDatabase(tables: [
  WhoisHistoryTable,
  DnsZoneTable,
  GitHubRepoTable,
  ChatConversationTable,
  AgentDefinitionTable,
  AgentMemoryTable,
  AgentRunTable,
  AgentRunHistoryTable,
  AgentArtifactCleanupTable,
  AgentRunEventTable,
  AgentCommandTable,
  AgentChildTable,
  AgentScheduleTable,
  AgentOccurrenceTable,
  AgentDeliveryTable,
  AgentChannelBindingTable,
  AgentChannelInboxTable,
  AgentGatewayRequestTable,
  AgentGoalTable,
  AgentKnowledgeTable,
  AgentApprovalTable,
  AgentInvocationTable,
  AgentWorkspaceTable,
  AgentWorkspaceBindingTable,
  AgentArtifactTable,
  AgentShellJobTable,
  AgentShellLogTable,
  AgentSessionStateTable,
  AgentStateChunkTable,
  ChatMessageTable,
  ChatSettingsTable,
  ServiceAccountTable,
  MonitorHostTable,
  MonitorTrustedCertTable,
  TtsDatasetProjectTable,
  TtsDatasetSpeakerTable,
  TtsDatasetPromptTable,
  TtsDatasetClipTable,
  TtsDatasetValidationIssueTable,
  SshKeys,
  SshHosts,
  ShellProfiles,
  VncHosts,
  KnowledgeReplicas,
  KnowledgeInventory,
  KnowledgeFiles,
  KnowledgeIntents,
  KnowledgeObservations,
])
class AppDatabase extends _$AppDatabase {
  // After generating code, this class needs to define a `schemaVersion` getter
  // and a constructor telling drift where the database should be stored.
  // These are described in the getting started guide: https://drift.simonbinder.eu/setup/
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  /// Widget tests can close query streams without a timer on their fake clock.
  factory AppDatabase.forTesting({bool closeStreamsSynchronously = false}) {
    return AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: closeStreamsSynchronously,
    ));
  }

  @override
  int get schemaVersion => 30;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        await _installWorkspaceBookmarkTriggers();
        await _installAgentRunIndexes();
        await _installChatRevisionTriggers();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await m.createTable(dnsZoneTable);
        }
        if (from < 3) {
          await m.createTable(gitHubRepoTable);
        }
        if (from < 4) {
          await m.createTable(chatConversationTable);
          await m.createTable(chatMessageTable);
          await m.createTable(chatSettingsTable);
        }
        if (from < 5) {
          // v5 had an earlier version of this table; drop it for v6.
          await m.createTable(serviceAccountTable);
        }
        if (from < 6) {
          // Recreate service_account_table with name + description columns.
          await m.deleteTable('service_account_table');
          await m.createTable(serviceAccountTable);
        }
        if (from < 7) {
          await m.createTable(monitorHostTable);
          await m.createTable(monitorTrustedCertTable);
        }
        if (from < 8) {
          // Recreate dns_zone_table with serviceAccountId column,
          // replacing the old per-zone credentials field.
          await m.deleteTable('dns_zone_table');
          await m.createTable(dnsZoneTable);
        }
        if (from < 9) {
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.imageBytes,
          );
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.toolName,
          );
        }
        if (from < 10) {
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.inferenceMode,
          );
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteProvider,
          );
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteAccountId,
          );
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteBaseUrl,
          );
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteModel,
          );
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteStreamingEnabled,
          );
        }
        if (from < 11) {
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteThinkingEffort,
          );
        }
        if (from < 12) {
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.responseOutputTokens,
          );
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.responseContextTokens,
          );
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.responseMaxOutputTokens,
          );
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.responseDurationMs,
          );
        }
        if (from < 13) {
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteApiType,
          );
          await customStatement(
            "UPDATE chat_settings_table SET remote_api_type = "
            "CASE WHEN remote_provider = 'openAi' THEN 'openAiResponses' "
            "ELSE 'openAiChatCompletions' END",
          );
        }
        if (from < 14) {
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.localModelId,
          );
        }
        if (from < 15) {
          await m.createTable(ttsDatasetProjectTable);
          await m.createTable(ttsDatasetSpeakerTable);
          await m.createTable(ttsDatasetPromptTable);
          await m.createTable(ttsDatasetClipTable);
          await m.createTable(ttsDatasetValidationIssueTable);
        }
        if (from < 16) {
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteAuthType,
          );
          await _addColumnIfMissing(
            m,
            chatSettingsTable,
            chatSettingsTable.remoteAuthHeaderName,
          );
        }
        if (from < 18) {
          await _addColumnIfMissing(
              m, chatMessageTable, chatMessageTable.completedSuccessfully);
          await _addColumnIfMissing(
              m, chatConversationTable, chatConversationTable.titleSource);
          await _addColumnIfMissing(
              m, chatConversationTable, chatConversationTable.titleRevision);
          await _addColumnIfMissing(
              m, chatConversationTable, chatConversationTable.contentRevision);
          await _installChatRevisionTriggers();
        }
        if (from < 17) {
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.responseTimeToFirstTokenMs,
          );
        }
        // Newer steps run after the older ones: they alter tables created
        // above (e.g. the chat tables at v4).
        if (from < 19) {
          await m.createTable(sshKeys);
          await m.createTable(sshHosts);
          await m.createTable(shellProfiles);
        }
        if (from < 20) {
          await _addColumnIfMissing(
            m,
            chatMessageTable,
            chatMessageTable.agentMetadata,
          );
        }
        if (from < 21) {
          await m.createTable(agentDefinitionTable);
          await _addColumnIfMissing(
            m,
            chatConversationTable,
            chatConversationTable.agentId,
          );
        }
        if (from < 22) {
          await m.createTable(agentMemoryTable);
        }
        if (from < 23) {
          await m.createTable(vncHosts);
        }
        if (from < 24) {
          await m.createTable(agentSessionStateTable);
        }
        if (from < 25) {
          await m.createTable(agentRunTable);
          await m.createTable(agentRunEventTable);
          await m.createTable(agentCommandTable);
          await m.createTable(agentChildTable);
          await m.createTable(agentGoalTable);
          await m.createTable(agentKnowledgeTable);
          await m.createTable(agentApprovalTable);
          await m.createTable(agentInvocationTable);
          await m.createTable(agentWorkspaceTable);
          await m.createTable(agentWorkspaceBindingTable);
          await m.createTable(agentArtifactTable);
          await m.createTable(agentShellJobTable);
          await m.createTable(agentShellLogTable);
          await _installAgentRunIndexes();
        }
        if (from < 26) {
          await m.createTable(agentScheduleTable);
          await m.createTable(agentOccurrenceTable);
          await m.createTable(agentDeliveryTable);
          await m.createTable(agentChannelBindingTable);
        }
        if (from < 27) {
          await m.createTable(agentChannelInboxTable);
          await m.createTable(agentGatewayRequestTable);
        }
        if (from < 28) {
          await m.createTable(agentRunHistoryTable);
          await m.createTable(agentArtifactCleanupTable);
          await _addColumnIfMissing(
              m, agentWorkspaceTable, agentWorkspaceTable.securityBookmark);
          await _addColumnIfMissing(
              m, chatConversationTable, chatConversationTable.internalOwner);
          await _installWorkspaceBookmarkTriggers();
          await customStatement("""
            WITH private_sessions(id, owner) AS (
              SELECT 'scheduled:' || occurrence.id || ':session',
                     COALESCE(json_extract(schedule.config_json, '\$.session'), '')
              FROM agent_occurrence_table occurrence
              JOIN agent_schedule_table schedule ON schedule.id = occurrence.schedule_id
              WHERE COALESCE(json_extract(schedule.config_json, '\$.reuse'), 0) = 0
            )
            UPDATE chat_conversation_table
            SET internal_owner = (SELECT owner FROM private_sessions WHERE private_sessions.id = chat_conversation_table.id)
            WHERE internal_owner IS NULL AND id IN (SELECT id FROM private_sessions)
          """);
          if (from >= 27) {
            // Pre-isolation document requests cannot resume in the paired chat.
            await customStatement("""
              UPDATE agent_run_table SET status='interrupted', stop_requested=1
              WHERE status IN ('active','queued') AND run_id IN (
                SELECT 'gateway:' || q.id FROM agent_gateway_request_table q
                JOIN agent_channel_binding_table b ON b.id=q.binding_id
                WHERE b.transport='gateway' AND b.session_id=agent_run_table.session_id
              )
            """);
          }
        }
        if (from < 29) {
          await m.createTable(knowledgeReplicas);
          await m.createTable(knowledgeInventory);
          await m.createTable(knowledgeFiles);
          await m.createTable(knowledgeIntents);
          await m.createTable(knowledgeObservations);
        }
        if (from < 30) {
          await m.createTable(agentStateChunkTable);
        }
      },
    );
  }

  Future<void> _installWorkspaceBookmarkTriggers() async {
    // Deletion and scheduler cleanup also remove bindings directly. Revoke the
    // persisted OS capability atomically with removal of its last grant.
    for (final (name, event) in [
      ('delete', 'DELETE'),
      ('replace', 'UPDATE OF workspace_id'),
    ]) {
      await customStatement("""
        CREATE TRIGGER IF NOT EXISTS agent_workspace_bookmark_$name
        AFTER $event ON agent_workspace_binding_table
        BEGIN
          UPDATE agent_workspace_table SET security_bookmark = NULL
          WHERE id = OLD.workspace_id AND security_bookmark IS NOT NULL
            AND NOT EXISTS (SELECT 1 FROM agent_workspace_binding_table
                            WHERE workspace_id = OLD.workspace_id);
        END
      """);
    }
  }

  Future<void> _installAgentRunIndexes() async {
    await customStatement(
      "CREATE UNIQUE INDEX IF NOT EXISTS agent_session_active_writer "
      "ON agent_run_table(session_id) WHERE status = 'active'",
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS agent_session_run_queue '
      'ON agent_run_table(session_id, status, sequence)',
    );
  }

  Future<void> _installChatRevisionTriggers() async {
    for (final operation in ['INSERT', 'UPDATE', 'DELETE']) {
      final row = operation == 'DELETE' ? 'OLD' : 'NEW';
      final condition = operation == 'UPDATE'
          ? 'WHEN OLD.content IS NOT NEW.content OR OLD.role IS NOT NEW.role OR OLD.conversation_id IS NOT NEW.conversation_id OR OLD.completed_successfully IS NOT NEW.completed_successfully OR OLD.agent_metadata IS NOT NEW.agent_metadata'
          : '';
      await customStatement(
          '''CREATE TRIGGER IF NOT EXISTS chat_content_revision_${operation.toLowerCase()}
        AFTER $operation ON chat_message_table $condition BEGIN
        UPDATE chat_conversation_table SET content_revision = content_revision + 1 WHERE id = $row.conversation_id;
        END''');
    }
  }

  Future<void> _addColumnIfMissing(
    Migrator migrator,
    TableInfo table,
    GeneratedColumn column,
  ) async {
    final existing = await customSelect(
      'SELECT name FROM pragma_table_info(?) WHERE name = ? LIMIT 1',
      variables: [
        Variable.withString(table.actualTableName),
        Variable.withString(column.name),
      ],
    ).getSingleOrNull();

    if (existing == null) {
      await migrator.addColumn(table, column);
    }
  }

  // ---------------------------------------------------------------------------
  // Monitor host methods
  // ---------------------------------------------------------------------------

  /// Watch all monitor hosts, ordered by creation date.
  Stream<List<MonitorHostTableData>> watchMonitorHosts() {
    return (select(monitorHostTable)
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch();
  }

  /// Get all monitor hosts.
  Future<List<MonitorHostTableData>> getMonitorHosts() {
    return (select(monitorHostTable)
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  /// Insert or replace a monitor host.
  Future<void> insertMonitorHost(MonitorHostTableCompanion entry) {
    return into(monitorHostTable).insertOnConflictUpdate(entry);
  }

  /// Delete a monitor host (and its pinned cert via cascade).
  Future<void> deleteMonitorHost(String id) async {
    // Remove trusted cert first (foreign key).
    await (delete(monitorTrustedCertTable)..where((t) => t.hostId.equals(id)))
        .go();
    await (delete(monitorHostTable)..where((t) => t.id.equals(id))).go();
  }

  // ---------------------------------------------------------------------------
  // Monitor trusted cert methods
  // ---------------------------------------------------------------------------

  /// Get the pinned fingerprint for a host, or null if none.
  Future<String?> getPinnedFingerprint(String hostId) async {
    final row = await (select(monitorTrustedCertTable)
          ..where((t) => t.hostId.equals(hostId)))
        .getSingleOrNull();
    return row?.fingerprint;
  }

  /// Pin (insert or update) a fingerprint for a host.
  Future<void> pinFingerprint(String hostId, String fingerprint) {
    return into(monitorTrustedCertTable).insertOnConflictUpdate(
      MonitorTrustedCertTableCompanion.insert(
        hostId: hostId,
        fingerprint: fingerprint,
      ),
    );
  }

  /// Remove a pinned fingerprint for a host.
  Future<void> removePinnedFingerprint(String hostId) {
    return (delete(monitorTrustedCertTable)
          ..where((t) => t.hostId.equals(hostId)))
        .go();
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'flutter_app_template',
      native: const DriftNativeOptions(
        // By default, `driftDatabase` from `package:drift_flutter` stores the
        // database files in `getApplicationDocumentsDirectory()`.
        databaseDirectory: getApplicationSupportDirectory,
      ),
      // If you need web support, see https://drift.simonbinder.eu/platforms/web/
    );
  }
}
