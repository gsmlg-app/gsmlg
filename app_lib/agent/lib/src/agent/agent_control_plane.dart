import 'dart:async';
import 'dart:isolate';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:app_logging/app_logging.dart';
import 'package:isolate_orchestrator/isolate_orchestrator.dart';

import '../isolate/agent_host.dart';
import '../isolate/services_server.dart';
import '../repositories/agent_repository.dart';
import '../repositories/chat_storage_repository.dart';
import '../services/agent_channels.dart';
import '../services/agent_gateway.dart';
import '../services/agent_scheduler.dart';
import '../services/agent_workspace_repository.dart';
import '../services/invocation_journal.dart';
import '../services/local_llm_gateway.dart';
import '../services/secret_reader.dart';
import '../services/tool_data_source.dart';
import 'agent_learning_service.dart';
import 'child_run_service.dart';
import 'goal_coordinator.dart';
import 'memory_provider.dart';
import 'run_coordinator.dart';
import 'shell_service.dart';

/// One host process owns the control plane. Frontends can be replaced without
/// closing it. The caller owns the database, hub and native model resources.
class AgentControlPlane {
  AgentControlPlane({
    required AppDatabase database,
    required IsolateHub hub,
    required VaultRepository vault,
    required LocalLlmGateway localLlm,
    required ScopedMemoryProvider memory,
    required this.workspaces,
    required AgentLearningService learning,
    required this.journal,
    ShellExecutionService? shell,
    SendPort? logIngest,
    Stream<SendPort?>? logIngestChanges,
    List<String> Function()? mcpProfiles,
    Future<String> Function(String, String)? backendToken,
  }) {
    final secrets = VaultSecretReader(vault);
    services = AgentServicesServer(
      journal: journal,
      backendToken: backendToken,
      secrets: secrets,
      data: DatabaseToolDataSource(database),
      workspaces: workspaces,
      memory: memory,
      shell: shell,
      sessionStore: ChatStorageRepository(
        database,
        artifacts: workspaces.artifacts,
      ),
      localLlm: localLlm,
    );
    host = AgentHost(
      hub: hub,
      services: services,
      logIngest: logIngest,
      logIngestChanges: logIngestChanges,
      loadDefinition: AgentRepository(database).get,
      secrets: secrets,
      mcpProfiles: mcpProfiles,
    );
    runs = RunCoordinator(database, host);
    services.children = ChildRunService(runs);
    goals = GoalCoordinator(
      database,
      runs,
      workspaces,
      learning: learning,
      cleanupJobs: workspaces.jobs.cleanupGoal,
    );
    channels = AgentChannels(database, vault, workspaces: workspaces);
    scheduler = AgentScheduler(
      database,
      runs,
      workspaces,
      deliver: channels.deliver,
    );
    services.scheduler = scheduler;
    gateway = AgentGateway(
      workspaces,
      vault,
      runs: runs,
      goals: goals,
      scheduler: scheduler,
      webhook: channels.handleWebhook,
    );
  }

  final AgentWorkspaceRepository workspaces;
  final InvocationJournal journal;
  late final AgentServicesServer services;
  late final AgentHost host;
  late final RunCoordinator runs;
  late final GoalCoordinator goals;
  late final AgentChannels channels;
  late final AgentScheduler scheduler;
  late final AgentGateway gateway;
  Future<void>? _startup;
  Future<void>? _closing;
  bool _stopRequested = false;
  int _closedPhases = 0;

  Future<void> start({required bool desktopHost}) {
    if (_stopRequested) throw StateError('Agent host is closing');
    return _startup ??= _start(desktopHost);
  }

  Future<void> _start(bool desktopHost) async {
    await workspaces.jobs.recover();
    await runs.start();
    try {
      await workspaces.artifacts.purgeDeletedFiles();
    } on FileSystemException catch (error, trace) {
      // The unlink receipt survives. Other sessions can still resume.
      AppLogger().e('Deferred private artifact deletion', error, trace);
    }
    await goals.start();
    if (desktopHost && !_stopRequested) {
      channels.start();
      scheduler.start();
    }
  }

  Future<void> close() {
    _stopRequested = true;
    return _closing ??= _close().whenComplete(() => _closing = null);
  }

  Future<void> _close() async {
    // A failed start may have opened some resources. Always drain them.
    try {
      await _startup;
    } catch (_) {
      /* Reported through start(). */
    }
    final shutdown = <Future<void> Function()>[
      gateway.close,
      scheduler.close,
      channels.close,
      () async {
        final drainingGoals = goals.close();
        await Future.wait([runs.close(), drainingGoals]);
      },
      host.dispose,
      services.close,
      workspaces.jobs.close,
      workspaces.close,
    ];
    while (_closedPhases < shutdown.length) {
      await shutdown[_closedPhases]();
      _closedPhases++;
    }
  }
}
