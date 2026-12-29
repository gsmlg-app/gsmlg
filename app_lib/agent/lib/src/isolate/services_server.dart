import 'dart:async';
import 'dart:convert';
import '../services/agent_mcp_gateway.dart';
import '../services/agent_scheduler.dart';
import 'dart:isolate';

import 'package:app_database/app_database.dart' show ServiceProvider;
import 'package:dio/dio.dart' show CancelToken;

import '../agent/agent_invocation.dart';
import '../agent/child_run_service.dart';
import '../services/invocation_journal.dart';
import '../agent/memory_provider.dart';
import '../agent/shell_service.dart';
import '../models/inference.dart';
import '../models/message.dart' show AssistantMessage;
import '../models/wire_codecs.dart';
import '../services/agent_session_store.dart';
import '../services/agent_workspace_repository.dart';
import '../services/agent_shell_jobs.dart';
import '../agent/scoped_skill_catalog.dart';
import '../services/local_llm_gateway.dart';
import '../services/secret_reader.dart';
import '../services/tool_data_source.dart';
import '../services/tool_executor.dart';
import 'services_protocol.dart';

/// Main-isolate side of the services bridge: serves [SecretReader],
/// [ToolDataSource], [AgentMemoryGateway], [AgentShellGateway],
/// [AgentSessionStore] and [LocalLlmGateway] requests from agent isolates
/// that hold an `AgentServicesClient` built from [port].
class AgentServicesServer {
  AgentServicesServer({
    required SecretReader secrets,
    required ToolDataSource data,
    required LocalLlmGateway localLlm,
    AgentMemoryGateway? memory,
    AgentShellGateway? shell,
    AgentSessionStore? sessionStore,
    this.workspaces,
    this.journal,
    this.backendToken,
  }) : _secrets = secrets,
       _data = data,
       _localLlm = localLlm,
       _memory = memory,
       _shell = shell,
       _sessionStore = sessionStore {
    _port.listen(_onMessage);
  }

  late final _mcp = AgentMcpGateway(_secrets);
  final _mcpBindings = <String, _RunMcpBinding>{};
  final _mcpRequests =
      <(SendPort, int), ({String runId, CancelToken cancel})>{};
  final InvocationJournal? journal;
  final Future<String> Function(String, String)? backendToken;
  ChildRunService? children;
  AgentScheduler? scheduler;
  final AgentWorkspaceRepository? workspaces;
  final _workspaceContexts = <String, Future<Map<String, dynamic>>>{};
  final SecretReader _secrets;
  final ToolDataSource _data;
  late final _credentialTargets = ToolExecutor(data: _data);
  final LocalLlmGateway _localLlm;
  final AgentMemoryGateway? _memory;
  final AgentShellGateway? _shell;
  final AgentSessionStore? _sessionStore;
  final _port = ReceivePort('agent-services');
  final _clients = <SendPort>{};
  final _runPorts = <String, ReceivePort>{};
  final _streams = <(SendPort, int), _ActiveLocalStream>{};
  final _shellCalls = <(SendPort, int), CancelToken>{};
  bool _closed = false;

  SendPort get port => _port.sendPort;

  /// A port is an execution capability for one live attempt. Closing it on
  /// terminal transition prevents a late worker from using the next owner's
  /// identity, even when the new attempt targets the same session.
  SendPort bindRun(
    String runId,
    String agentId,
    String sessionId, {
    Set<String>? allowedTools,
    List<String> Function()? mcpProfiles,
    String userPrompt = '',
    Set<int> modelAccounts = const {},
    Set<(String, String)> backendTargets = const {},
    int? ownerEpoch,
  }) {
    if (_closed || _runPorts.containsKey(runId)) {
      throw StateError('Cannot bind services for run $runId');
    }
    final port = ReceivePort('agent-services-$runId');
    _runPorts[runId] = port;
    _mcpBindings[runId] = _RunMcpBinding(
      mcpProfiles,
      allowedTools,
      userPrompt,
      Set.unmodifiable(modelAccounts),
      Set.unmodifiable(backendTargets),
    );
    port.listen((raw) async {
      if (raw is! Map || !identical(_runPorts[runId], port)) return;
      final envelope = raw.cast<String, Object?>();
      final args = Map<String, Object?>.from(envelope['args'] as Map? ?? {});
      final op = envelope['op'];
      final message = args['message'];
      final binding = _mcpBindings[runId]!;
      final scopedTool =
          op == opMcpCall ||
          op == opChildOperation ||
          op == opScheduleOperation ||
          op == opMemoryExecute ||
          op == opShellExecute ||
          op == opWorkspaceExecute;
      if (args['sessionId'] != null && args['sessionId'] != sessionId ||
          args['agentId'] != null && args['agentId'] != agentId ||
          op == opSessionSaveMessage &&
              (message is! Map || message['conversationId'] != sessionId) ||
          op == opSessionDeleteMessage) {
        final reply = envelope['reply'];
        if (reply is SendPort) {
          _send(reply, {
            'id': envelope['id'],
            'ok': false,
            'error': errorToWire(StateError('Operation outside run scope')),
          });
        }
        return;
      }
      try {
        if (op != opCancel &&
            op != opLocalLlmStop &&
            op != opShellCleanupRun &&
            op != opFinishInvocation &&
            op != opSessionSaveCancelledPartial) {
          await journal?.checkOwner(runId, ownerEpoch);
        }
        if (!identical(_runPorts[runId], port)) {
          throw StateError('Run binding has ended');
        }
        final journalStart =
            op == opBeginInvocation || op == opPrepareInvocation;
        if (binding.userPrompt.isNotEmpty &&
            (scopedTool ||
                journalStart ||
                op == opReadSkill ||
                op == opReadArtifact ||
                op == opMcpDiscover)) {
          await _captureContext(runId, agentId, sessionId, binding);
        }
        final limits = binding.allowedTools;
        final name = op == opReadSkill
            ? 'read_skill'
            : op == opReadArtifact
            ? 'read_artifact'
            : args['toolName'];
        if (limits != null &&
            (scopedTool ||
                op == opReadSkill ||
                op == opReadArtifact ||
                journalStart && binding.skillId != null) &&
            !limits.contains(name)) {
          throw StateError('Operation outside run scope');
        }
        if (!identical(_runPorts[runId], port)) {
          throw StateError('Run binding has ended');
        }
        args.addAll({
          'runId': runId,
          'ownerEpoch': ownerEpoch,
          'requestId': envelope['id'],
          'sessionId': sessionId,
          'agentId': agentId,
        });
        _onMessage({...envelope, 'args': args}, bound: true);
      } catch (error) {
        final reply = envelope['reply'];
        if (reply is SendPort) {
          _send(reply, {
            'id': envelope['id'],
            'ok': false,
            'error': errorToWire(error),
          });
        }
      }
    });
    return port.sendPort;
  }

  void releaseRun(String runId) {
    _mcpBindings.remove(runId);
    for (final request in _mcpRequests.values.where((r) => r.runId == runId)) {
      request.cancel.cancel('Run released');
    }
    _workspaceContexts.remove(runId);
    _runPorts.remove(runId)?.close();
    // A fallback can be using local inference regardless of the primary model.
    unawaited(cancelStreamsForRuns({runId}));
  }

  /// Stops serving: cancels active generations and shell calls and tells every
  /// client that has called in to fail its pending and future requests.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _port.close();
    for (final port in _runPorts.values) {
      port.close();
    }
    _runPorts.clear();
    _mcpBindings.clear();
    for (final request in _mcpRequests.values) {
      request.cancel.cancel('Host closed');
    }
    await _mcp.pool.close();
    _workspaceContexts.clear();
    final active = _streams.values.toList();
    _streams.clear();
    final shellTokens = _shellCalls.values.toList();
    _shellCalls.clear();
    for (final token in shellTokens) {
      if (!token.isCancelled) token.cancel('Agent services server closed');
    }
    for (final client in _clients) {
      client.send(const {'closed': true});
    }
    _clients.clear();
    await Future.wait([for (final entry in active) entry.cancel()]);
  }

  /// Cleans up any main-isolate shell sessions owned by [runIds].
  Future<void> cleanupShellRuns(Iterable<String> runIds) async {
    final shell = _shell;
    if (shell == null) return;
    for (final runId in runIds) {
      try {
        await shell.cleanupShellRun(runId);
      } catch (_) {}
    }
  }

  /// Cancels every active local generation, e.g. after a worker died without
  /// a known run id.
  Future<void> cancelAllStreams() async {
    final active = _streams.values.toList();
    _streams.clear();
    await Future.wait([for (final entry in active) entry.cancel()]);
  }

  /// Cancels only active local generations belonging to [runIds].
  Future<void> cancelStreamsForRuns(Set<String> runIds) async {
    if (runIds.isEmpty) return;
    final matchingKeys = <(SendPort, int)>[];
    for (final entry in _streams.entries) {
      final streamRunId = entry.value.runId;
      if (runIds.contains(streamRunId)) {
        matchingKeys.add(entry.key);
      }
    }
    final toCancel = <_ActiveLocalStream>[];
    for (final key in matchingKeys) {
      final stream = _streams.remove(key);
      if (stream != null) toCancel.add(stream);
    }
    await Future.wait([for (final entry in toCancel) entry.cancel()]);
  }

  void _onMessage(Object? raw, {bool bound = false}) {
    if (raw is! Map) return;
    final m = raw.cast<String, Object?>();
    final reply = m['reply'];
    final id = m['id'];
    if (reply is! SendPort || id is! int) return;
    _clients.add(reply);
    final op = m['op'] as String?;
    if (!bound &&
        (journal != null ||
            op == opSessionSaveCancelledPartial ||
            op == opBackendToken ||
            op == opMcpCall ||
            op == opMcpDiscover ||
            op == opScheduleOperation ||
            op == opArchiveContext ||
            op == opReadArtifact ||
            op == opReadSkill ||
            op == opWorkspaceContext ||
            op == opWorkspaceExecute ||
            op == opChildOperation ||
            op == opBeginInvocation ||
            op == opPrepareInvocation ||
            op == opFinishInvocation)) {
      _send(reply, {
        'id': id,
        'ok': false,
        'error': errorToWire(StateError('Workspace requires a bound run')),
      });
      return;
    }
    final args = (m['args'] as Map?)?.cast<String, Object?>() ?? const {};
    switch (op) {
      case opMcpDiscover:
      case opMcpCall:
        unawaited(_serveMcp(reply, id, op!, args));
      case opCancel:
        _mcpRequests[(reply, id)]?.cancel.cancel('Request cancelled');
        unawaited(_streams.remove((reply, id))?.cancel());
        final token = _shellCalls.remove((reply, id));
        if (token != null && !token.isCancelled) {
          token.cancel('Cancelled by agent isolate');
        }
      case opLocalLlmGenerate:
        _generate(reply, id, args);
      case opShellExecute:
        unawaited(_executeShell(reply, id, args, bound: bound));
      default:
        _unary(reply, id, op, args);
    }
  }

  Future<void> _serveMcp(
    SendPort reply,
    int id,
    String op,
    Map<String, Object?> a,
  ) async {
    final runId = a['runId'] as String;
    final binding = _mcpBindings[runId];
    final agent = a['agentId'] as String;
    final session = a['sessionId'] as String;
    final cancel = CancelToken();
    _mcpRequests[(reply, id)] = (runId: runId, cancel: cancel);
    try {
      if (binding == null) throw StateError('MCP requires a live run');
      final workspace = await _workspaceContexts[runId];
      final repo = workspaces;
      final scope = jsonEncode([
        agent,
        workspace?['hostId'],
        workspace?['workspaceId'],
      ]);
      Future<void> checkGrant() async {
        final current = await repo?.binding(agent, session);
        await journal?.checkOwner(runId, a['ownerEpoch'] as int?);
        if (!identical(_mcpBindings[runId], binding) ||
            cancel.isCancelled ||
            current?.workspaceId != workspace?['workspaceId'] ||
            current?.grantVersion != workspace?['grantVersion']) {
          throw StateError('MCP run or workspace grant changed');
        }
      }

      final servers = AgentMcpGateway.configured(
        binding.profiles?.call() ?? [],
        await repo?.plugins.mcpServers(agent) ?? [],
      );
      await checkGrant();
      final Object result;
      if (op == opMcpDiscover) {
        final catalog = await (binding.catalog ??= _mcp.discover(
          scope,
          servers,
          allowedTools: binding.allowedTools,
          cancelToken: cancel,
        ));
        await checkGrant();
        result = {
          'tools': catalog.definitions,
          'unavailable': catalog.unavailable,
        };
      } else {
        final catalog = await binding.catalog;
        final tool = a['toolName'] as String;
        final args = Map<String, dynamic>.from(a['arguments'] as Map);
        final invocationId = a['invocationId'] as String;
        if (catalog == null || journal == null) {
          throw StateError('MCP requires an authorized invocation');
        }
        result = await _mcp.call(
          catalog,
          scope,
          servers,
          tool,
          args,
          cancelToken: cancel,
          authorize: () async {
            await journal!.requireInvocationDispatch(
              runId,
              invocationId,
              tool,
              args,
            );
            await checkGrant();
            if (!binding.dispatched.add(invocationId)) {
              throw StateError('MCP invocation was dispatched');
            }
          },
        );
      }
      _send(reply, {'id': id, 'ok': true, 'value': result});
    } catch (error) {
      _send(reply, {'id': id, 'ok': false, 'error': errorToWire(error)});
    } finally {
      _mcpRequests.remove((reply, id));
    }
  }

  Future<void> _executeShell(
    SendPort reply,
    int id,
    Map<String, Object?> a, {
    required bool bound,
  }) async {
    final key = (reply, id);
    final cancelToken = CancelToken();
    _shellCalls[key] = cancelToken;
    Map<String, Object?> message;
    try {
      final shell = _shell;
      final name = a['toolName'] as String;
      final args = Map<String, dynamic>.from(a['arguments'] as Map);
      final runId = a['runId'] as String;
      final context = bound ? await _workspaceContexts[runId] : null;
      final repository = workspaces;
      final workspaceId = context?['workspaceId'] as String?;
      final port = _runPorts[runId];
      void checkPort() {
        if (port == null ||
            !identical(_runPorts[runId], port) ||
            cancelToken.isCancelled) {
          throw StateError('Run is no longer active');
        }
      }

      if (journal != null) {
        await journal!.requireInvocationDispatch(
          runId,
          a['invocationId'] as String,
          name,
          args,
        );
        await journal!.checkOwner(runId, a['ownerEpoch'] as int?);
      }
      Map<String, dynamic> value;
      if (AgentShellJobs.handles(name, args)) {
        if (!bound ||
            repository == null ||
            workspaceId == null ||
            shell == null) {
          throw StateError(
            'A bound desktop workspace is required for persistent jobs',
          );
        }
        value = await repository.jobs.execute(
          agentId: a['agentId'] as String,
          sessionId: a['sessionId'] as String,
          runId: runId,
          invocationId: a['invocationId'] as String,
          workspaceId: workspaceId,
          grantVersion: context!['grantVersion'] as String,
          name: name,
          arguments: args,
          checkPort: checkPort,
        );
      } else {
        if (name == 'exec_command' &&
            workspaceId != null &&
            (args['host'] ?? 'local') == 'local') {
          final agent = a['agentId'] as String;
          final session = a['sessionId'] as String;
          final grant = await repository!.binding(agent, session);
          if (grant?.grantVersion != context!['grantVersion']) {
            throw StateError('Workspace grant changed');
          }
          final workspace = await repository.current(agent, session);
          if (workspace == null || workspace.id != workspaceId) {
            throw StateError('Workspace unavailable');
          }
          final service = await repository.openWorkspace(workspace);
          args['workingDirectory'] = await service.resolve(
            args['workingDirectory'] as String? ?? '.',
          );
          checkPort();
        }
        value = shell == null
            ? const {'error': 'Shell execution service is not configured'}
            : await shell.executeShellTool(
                toolName: name,
                arguments: args,
                runId: runId,
                sessionId: a['sessionId'] as String,
                cancelToken: cancelToken,
              );
      }
      message = {'id': id, 'ok': true, 'value': value};
    } catch (e) {
      message = {'id': id, 'ok': false, 'error': errorToWire(e)};
    } finally {
      _shellCalls.remove(key);
    }
    _send(reply, message);
  }

  void _send(SendPort reply, Map<String, Object?> message) {
    if (!_closed) reply.send(message);
  }

  Future<void> _unary(
    SendPort reply,
    int id,
    String? op,
    Map<String, Object?> args,
  ) async {
    Map<String, Object?> message;
    try {
      if (op == opLocalLlmStop) {
        final ids =
            (args['requestIds'] as List?)?.cast<int>() ??
            [
              for (final key in _streams.keys)
                if (key.$1 == reply) key.$2,
            ];
        for (final requestId in ids) {
          final entry = _streams.remove((reply, requestId));
          if (entry != null) {
            await entry.cancel();
            _send(reply, {'id': requestId, 'done': true});
          }
        }
        message = {'id': id, 'ok': true};
      } else {
        final store = journal;
        final write =
            op == opSessionSaveState ||
            op == opSessionSaveMessage ||
            op == opSessionDeleteState;
        final result = store != null && write
            ? await store.commitWorkerWrite(
                args['runId'] as String,
                args['ownerEpoch'] as int?,
                () => _dispatch(op, args),
              )
            : await _dispatch(op, args);
        message = {'id': id, 'ok': true, 'value': result};
      }
    } catch (e) {
      message = {'id': id, 'ok': false, 'error': errorToWire(e)};
    }
    _send(reply, message);
  }

  Future<void> _checkStateRevision(
    AgentSessionStore store,
    Map<String, Object?> request,
  ) async {
    if (journal == null && !request.containsKey('expectedRevision')) return;
    final id = request['sessionId'] as String;
    final version = store is IncrementalSessionStore
        ? (await store.readSnapshot(id)).revision
        : agentStateRevision(await store.loadAgentState(id));
    if (!request.containsKey('expectedRevision') ||
        version != request['expectedRevision']) {
      throw StateError('Session state changed before worker commit');
    }
  }

  Future<Map<String, dynamic>> _captureContext(
    String runId,
    String agent,
    String session,
    _RunMcpBinding binding,
  ) => _workspaceContexts.putIfAbsent(runId, () async {
    // The remote document session receives its explicitly reviewed excerpt only.
    if (runId.startsWith('gateway:') && session == runId) return {};
    final snapshot =
        await workspaces?.context(agent, session) ?? <String, dynamic>{};
    final skill = (binding.allowedTools?.contains('read_skill') ?? true)
        ? ScopedSkillCatalog.select(
            snapshot['skills'] as List? ?? [],
            binding.userPrompt,
          )
        : null;
    if (skill != null) {
      binding.skillId = skill['id'] as String;
      binding.allowedTools = ScopedSkillCatalog.toolsFor(
        skill,
        binding.allowedTools,
      );
    }
    return snapshot;
  });

  Future<Object?> _dispatch(String? op, Map<String, Object?> a) async {
    switch (op) {
      case opSteerForTurn:
        return journal == null
            ? const <String>[]
            : journal!.steerForTurn(
                a['runId'] as String,
                a['ownerEpoch'] as int,
              );
      case opReserveGeneration:
        if (journal != null) {
          await journal!.reserveGeneration(
            a['runId'] as String,
            a['ownerEpoch'] as int,
            a['requestId'] as int,
            a['account'] as String,
            a['tokens'] as int,
          );
        }
        return null;
      case opChildOperation:
        final supervisor = children;
        if (supervisor == null) {
          throw StateError('Child supervisor is unavailable');
        }
        await journal?.requireInvocationDispatch(
          a['runId'] as String,
          a['invocationId'] as String,
          a['toolName'] as String,
          Map<String, dynamic>.from(a['arguments'] as Map),
        );
        return supervisor.execute(
          a['runId'] as String,
          a['invocationId'] as String,
          a['toolName'] as String,
          Map<String, dynamic>.from(a['arguments'] as Map),
          effectiveParentTools: _mcpBindings[a['runId']]!.allowedTools,
        );
      case opPrepareInvocation:
        await journal?.prepare(
          a['runId'] as String,
          a['invocationId'] as String,
          a['toolName'] as String,
          a['arguments'] as String,
          expectedEpoch: a['ownerEpoch'] as int?,
        );
        return null;
      case opBeginInvocation:
        if (journal == null) return {'allowed': true};
        return journal!.begin(
          a['runId'] as String,
          a['invocationId'] as String,
          a['toolName'] as String,
          a['arguments'] as String,
          expectedEpoch: a['ownerEpoch'] as int?,
        );
      case opFinishInvocation:
        await journal?.finish(
          a['runId'] as String,
          a['invocationId'] as String,
          ToolInvocationReceipt.fromJson(
            Map<String, dynamic>.from(a['receipt'] as Map),
          ),
          dispatchEpoch: a['ownerEpoch'] as int?,
        );
        return null;
      case opScheduleOperation:
        final schedules = scheduler;
        final auth = journal;
        if (schedules == null || auth == null) {
          throw StateError('Scheduler unavailable');
        }
        return schedules.applyApprovedTool(
          auth,
          runId: a['runId'] as String,
          invocationId: a['invocationId'] as String,
          epoch: a['ownerEpoch'] as int,
          agentId: a['agentId'] as String,
          sessionId: a['sessionId'] as String,
          tool: a['toolName'] as String,
          args: Map<String, dynamic>.from(a['arguments'] as Map),
        );
      case opArchiveContext:
      case opReadArtifact:
        final runId = a['runId'] as String;
        final agentId = a['agentId'] as String;
        final sessionId = a['sessionId'] as String;
        final port = _runPorts[runId];
        final captured = await _workspaceContexts[runId];
        final repo = workspaces;
        if (repo == null || port == null || captured == null) {
          throw StateError('Run has no artifact store');
        }
        final current = await repo.binding(agentId, sessionId);
        if (current?.workspaceId != captured['workspaceId'] ||
            current?.grantVersion != captured['grantVersion'] ||
            !identical(port, _runPorts[runId])) {
          throw StateError('Artifact grant changed');
        }
        if (op == opReadArtifact) {
          final args = Map<String, dynamic>.from(a['arguments'] as Map);
          await journal?.requireInvocationDispatch(
            runId,
            a['invocationId'] as String,
            'read_artifact',
            args,
          );
          return repo.artifacts.readSlice(
            agentId: agentId,
            sessionId: sessionId,
            workspaceId: current?.workspaceId ?? '',
            arguments: args,
          );
        }
        return repo.archiveContextPart(
          agentId: agentId,
          sessionId: sessionId,
          workspaceId: current?.workspaceId ?? '',
          runId: runId,
          sourceId: a['sourceId'] as String,
          name: a['name'] as String,
          mediaType: a['mediaType'] as String,
          bytes: (a['bytes'] as List).cast<int>(),
        );
      case opWorkspaceContext:
        final runId = a['runId'] as String;
        final binding = _mcpBindings[runId]!;
        final snapshot = await _captureContext(
          runId,
          a['agentId'] as String,
          a['sessionId'] as String,
          binding,
        );
        return {
          ...snapshot,
          if (binding.skillId != null) ...{
            'selectedSkill': binding.skillId,
            'skillTools': binding.allowedTools!.toList(),
          },
          'artifactStore': workspaces != null,
          'scheduleTools':
              scheduler != null &&
              journal != null &&
              snapshot['workspaceId'] != null,
          'skills': ScopedSkillCatalog.descriptions(
            snapshot['skills'] as List? ?? [],
          ),
        };
      case opReadSkill:
        final runId = a['runId'] as String;
        final port = _runPorts[runId];
        final captured = await _workspaceContexts[runId];
        final repository = workspaces;
        if (repository == null || port == null || captured == null) {
          throw StateError('Skill requires an active run');
        }
        final rows = (captured['skills'] as List? ?? []).cast<Map>();
        final skill = rows
            .where(
              (s) => s['id'] == a['skillId'] && s['version'] == a['version'],
            )
            .firstOrNull;
        if (skill == null) {
          throw StateError('Skill is outside this run catalog');
        }
        await repository.checkSkillGrant(
          a['agentId'] as String,
          a['sessionId'] as String,
          captured,
          skill,
        );
        if (!identical(_runPorts[runId], port)) {
          throw StateError('Skill run has finished');
        }
        final resource = a['resource'];
        if (resource != null) {
          final value = (skill['references'] as Map?)?[resource];
          if (value is! String) {
            throw StateError('Reference is outside this run catalog');
          }
          return value;
        }
        return skill['body'];
      case opWorkspaceExecute:
        final repository = workspaces;
        final runId = a['runId'] as String;
        final port = _runPorts[runId];
        final context = await _workspaceContexts[runId];
        if (repository == null ||
            port == null ||
            context == null ||
            context['workspaceId'] == null ||
            context['workspaceId'] != a['workspaceId'] ||
            context['revision'] != a['revision']) {
          throw StateError('Workspace unavailable to this run');
        }
        await journal?.requireInvocationDispatch(
          runId,
          a['invocationId'] as String,
          a['toolName'] as String,
          Map<String, dynamic>.from(a['arguments'] as Map),
        );
        return repository.execute(
          agentId: a['agentId'] as String,
          sessionId: a['sessionId'] as String,
          runId: runId,
          invocationId: a['invocationId'] as String,
          workspaceId: context['workspaceId'] as String,
          grantVersion: context['grantVersion'] as String,
          revision: context['revision'] as int,
          name: a['toolName'] as String,
          arguments: Map<String, dynamic>.from(a['arguments'] as Map),
          checkOwner: () async {
            await journal?.checkOwner(runId, a['ownerEpoch'] as int?);
            if (!identical(_runPorts[runId], port)) {
              throw StateError('Run is no longer active');
            }
          },
        );
      case opBackendToken:
        final runId = a['runId'] as String;
        final binding = _mcpBindings[runId];
        final target = (a['apiBaseUrl'] as String, a['accountId'] as String);
        final resolve = backendToken;
        if (binding == null ||
            !binding.backendTargets.contains(target) ||
            resolve == null) {
          throw StateError('Backend model outside run scope');
        }
        final token = await resolve(target.$1, target.$2);
        if (!identical(binding, _mcpBindings[runId])) {
          throw StateError('Run binding has ended');
        }
        return token;
      case opSecretsRead:
        final key = a['key'] as String;
        final runId = a['runId'] as String?;
        if (runId == null) {
          return _secrets.read(key);
        } // Legacy unbound in-process adapter.
        final binding = _mcpBindings[runId];
        final match = RegExp(
          r'^service_account_([1-9][0-9]*)$',
        ).firstMatch(key);
        final account = match == null ? null : int.tryParse(match.group(1)!);
        if (binding == null || account == null) {
          throw StateError('Credential outside run scope');
        }
        if (!binding.modelAccounts.contains(account)) {
          final auth = journal;
          final invocation = a['invocationId'] as String?;
          final epoch = a['ownerEpoch'] as int?;
          if (auth == null || invocation == null || epoch == null) {
            throw StateError('Credential outside run scope');
          }
          return auth.db.transaction(() async {
            final target = await auth.executingCredentialTarget(
              runId,
              invocation,
              epoch,
            );
            if (!(binding.allowedTools?.contains(target.tool) ?? true) ||
                !await _credentialTargets.usesServiceAccount(
                  target.tool,
                  target.arguments,
                  account,
                )) {
              throw StateError('Credential outside tool target');
            }
            if (!identical(binding, _mcpBindings[runId])) {
              throw StateError('Run binding has ended');
            }
            return _secrets.read(key);
          });
        }
        return _secrets.read(key);
      case opListDnsZones:
        return [for (final z in await _data.listDnsZones()) z.toJson()];
      case opFindDnsZones:
        final zones = await _data.findDnsZones(
          localZoneId: a['localZoneId'] as int?,
          zoneId: a['zoneId'] as String?,
          zoneName: a['zoneName'] as String?,
          provider: a['provider'] as String?,
        );
        return [for (final z in zones) z.toJson()];
      case opServiceAccountById:
        return (await _data.serviceAccountById(a['id'] as int))?.toJson();
      case opServiceAccountsByProvider:
        final accounts = await _data.serviceAccountsByProvider(
          ServiceProvider.values.byName(a['provider'] as String),
          id: a['id'] as int?,
        );
        return [for (final s in accounts) s.toJson()];
      case opMemoryExecute:
        final memory = _memory;
        if (memory == null) {
          return {'error': 'Persistent memory service is not configured'};
        }
        final name = a['toolName'] as String;
        final args = Map<String, dynamic>.from(a['arguments'] as Map);
        if (journal != null &&
            ['memory_store', 'memory_update', 'memory_delete'].contains(name)) {
          final id = a['invocationId'] as String;
          await journal!.requireInvocationDispatch(
            a['runId'] as String,
            id,
            name,
            args,
          );
          args['_sourceInvocation'] = jsonEncode([a['runId'], id]);
        } else {
          args.remove('_sourceInvocation');
        }
        return memory.executeMemoryTool(
          toolName: name,
          arguments: args,
          sessionId: a['sessionId'] as String,
          agentId: a['agentId'] as String?,
        );
      case opShellCleanupRun:
        final shell = _shell;
        if (shell != null) {
          await shell.cleanupShellRun(a['runId'] as String);
        }
        return null;
      case opSessionLoadState:
        final store = _sessionStore;
        final id = a['sessionId'] as String;
        if (store is IncrementalSessionStore) return store.readSnapshot(id);
        return store?.loadAgentState(id);
      case opSessionSaveState:
        final store = _sessionStore;
        if (store is IncrementalSessionStore && a['delta'] is SessionDelta) {
          return store.commitDelta(
            a['sessionId'] as String,
            a['delta'] as SessionDelta,
          );
        }
        if (store != null) {
          await _checkStateRevision(store, a);
          await store.saveAgentState(
            a['sessionId'] as String,
            a['stateJson'] as String,
          );
        }
        return null;
      case opSessionDeleteState:
        final store = _sessionStore;
        if (store != null) {
          await _checkStateRevision(store, a);
          await store.deleteAgentState(a['sessionId'] as String);
        }
        return null;
      case opSessionSaveCancelledPartial:
        final store = _sessionStore;
        if (store == null) return null;
        final info = a['responseInfo'] as Map?;
        final response = info == null
            ? null
            : chatResponseInfoFromWire(info.cast());
        final partial = AssistantMessage(
          id: a['messageId'] as String,
          conversationId: a['sessionId'] as String,
          content: a['content'] as String,
          thinkingContent: a['thought'] as String?,
          timestamp: DateTime.fromMicrosecondsSinceEpoch(a['timestamp'] as int),
          completedSuccessfully: false,
          responseInfo: response,
          tokenCount: response?.outputTokens,
        );
        final control = journal;
        if (control == null) {
          await store.saveMessage(partial);
        } else {
          await control.commitCancelledPartial(
            a['runId'] as String,
            a['ownerEpoch'] as int?,
            partial.conversationId,
            partial.id,
            () => store.saveMessage(partial),
          );
        }
        return null;
      case opSessionSaveMessage:
        final store = _sessionStore;
        if (store != null) {
          final message = messageFromWire(
            (a['message'] as Map).cast<String, Object?>(),
          );
          final db = journal?.db;
          if (db != null) {
            final previous = await (db.select(
              db.chatMessageTable,
            )..where((m) => m.id.equals(message.id))).getSingleOrNull();
            if (previous != null &&
                previous.conversationId != message.conversationId) {
              throw StateError('Message identity belongs to another session');
            }
          }
          await store.saveMessage(message);
        }
        return null;
      case opSessionDeleteMessage:
        final store = _sessionStore;
        if (store != null) {
          await store.deleteMessage(a['id'] as String);
        }
        return null;
      case opSessionLoadMessages:
        final store = _sessionStore;
        if (store == null) return const <Object?>[];
        final messages = await store.loadMessages(a['sessionId'] as String);
        return [for (final m in messages) m.toWire()];
      default:
        throw ArgumentError('Unknown agent services op: $op');
    }
  }

  void _generate(SendPort reply, int id, Map<String, Object?> a) {
    final key = (reply, id);
    final runId = a['runId'] as String?;
    final entry = _ActiveLocalStream(runId: runId);
    _streams[key] = entry;
    // Acknowledge immediately so queued local sub-agent inferences don't hit
    // the client's first-response timeout while waiting for the inference slot.
    _send(reply, {'id': id, 'started': true});

    try {
      final stream = _localLlm.generate(
        [
          for (final m in a['messages'] as List)
            messageFromWire((m as Map).cast()),
        ],
        config: modelConfigFromWire((a['config'] as Map).cast()),
        tools: [
          for (final t in a['tools'] as List)
            Map<String, dynamic>.from(t as Map),
        ],
        runId: runId,
      );
      entry.subscription = stream.listen(
        (chunk) => _send(reply, {'id': id, 'chunk': chunk.toWire()}),
        onError: (Object e) {
          _streams.remove(key);
          _send(reply, {'id': id, 'error': errorToWire(e)});
        },
        onDone: () {
          _streams.remove(key);
          _send(reply, {'id': id, 'done': true});
        },
        cancelOnError: true,
      );
    } catch (e) {
      _streams.remove(key);
      _send(reply, {'id': id, 'error': errorToWire(e)});
    }
  }
}

class _ActiveLocalStream {
  _ActiveLocalStream({this.runId});

  final String? runId;
  StreamSubscription<ChatGenerationChunk>? subscription;

  Future<void> cancel() async {
    final sub = subscription;
    subscription = null;
    if (sub != null) {
      await sub.cancel();
    }
  }
}

class _RunMcpBinding {
  _RunMcpBinding(
    this.profiles,
    this.allowedTools,
    this.userPrompt,
    this.modelAccounts,
    this.backendTargets,
  );
  final Set<int> modelAccounts;
  final Set<(String, String)> backendTargets;
  final String userPrompt;
  String? skillId;
  final List<String> Function()? profiles;
  Set<String>? allowedTools;
  Future<AgentMcpCatalog>? catalog;
  final dispatched = <String>{};
}
