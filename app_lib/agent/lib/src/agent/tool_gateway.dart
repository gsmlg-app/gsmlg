import 'dart:async';
import 'dart:convert';

import 'package:app_logging/app_logging.dart' show LogContext;
import 'package:agent_runtime/agent_runtime.dart';
import 'package:path/path.dart' as p;

import '../models/message.dart' as app_msg;
import '../services/tool_executor.dart';
import '../services/invocation_journal.dart';
import '../services/workspace_tools.dart' show workspaceToolNames;
import 'agent_event.dart';
import 'agent_invocation.dart';
import 'memory_provider.dart';
import 'shell_service.dart';
import 'skill_registry.dart';
import 'sub_agent_supervisor.dart';

/// Callback to persist or handle an audited tool receipt immediately.
typedef ToolReceiptHandler =
    Future<void> Function(ToolInvocationReceipt receipt);

/// Callback invoked by [ToolExecutionGateway] to build and persist the
/// canonical [app_msg.ToolResponseMessage] for a completed tool call before
/// emitting [ToolCallCompletedEvent].
typedef ToolMessagePersister =
    Future<app_msg.ToolResponseMessage?> Function({
      required ToolInvocationReceipt receipt,
      required String sessionId,
      required String callId,
      required String toolName,
      required String arguments,
    });

/// Internal sentinel so persistence errors are never swallowed into tool
/// execution error results and instead fail the agent run cleanly.
class _ToolPersistenceException implements Exception {
  _ToolPersistenceException(this.cause, this.stackTrace);

  final Object cause;
  final StackTrace stackTrace;

  @override
  String toString() => cause.toString();
}

/// A single application-owned gateway for tool discovery, validation,
/// capability enforcement, execution journaling, and serial/concurrent dispatch.
class ToolExecutionGateway {
  ToolExecutionGateway({
    ToolExecutor? toolExecutor,
    AgentMetrics? metrics,
    ShellExecutionService? shellService,
    AgentSupervisor? subAgentSupervisor,
    ScopedMemoryProvider? memoryProvider,
    SkillRegistry? skillRegistry,
    this.onEvent,
    this.invocations,
    this.onReceipt,
    this.persistToolMessage,
    Set<String>? allowedTools,
    bool awaitAcknowledgements = false,
    int? Function()? currentTurn,
  }) : metrics = metrics ?? AgentMetrics(),
       _currentTurn = currentTurn,
       _toolExecutor = toolExecutor,
       _awaitAcknowledgements = awaitAcknowledgements,
       _shellService = shellService,
       _subAgentSupervisor = subAgentSupervisor,
       _memoryProvider = memoryProvider,
       _skillRegistry = skillRegistry,
       _allowedTools = allowedTools;

  /// Returns the 1-based model turn the run is currently in, if known.
  final int? Function()? _currentTurn;
  final ToolExecutor? _toolExecutor;
  final InvocationControl? invocations;

  String _invocationId(String callId) => '${_currentTurn?.call() ?? 0}:$callId';
  final ShellExecutionService? _shellService;
  final AgentSupervisor? _subAgentSupervisor;
  final ScopedMemoryProvider? _memoryProvider;
  final SkillRegistry? _skillRegistry;
  final Set<String>? _allowedTools;

  /// Whether a tool call waits for its [ToolCallCompletedEvent] to be
  /// acknowledged before returning its result to the model.
  final bool _awaitAcknowledgements;
  final void Function(ChatAgentEvent event)? onEvent;
  final ToolReceiptHandler? onReceipt;
  final ToolMessagePersister? persistToolMessage;

  final AgentMetrics metrics;

  // Include waiting operations so a later read cannot bypass a queued write.
  // A null path covers the workspace. The host still checks resolved paths
  // across workers and sessions.
  final _accesses =
      <String, Set<({String? path, bool read, Future<void> done})>>{};

  Future<void Function()?> _acquire(
    String runId,
    String tool,
    Map<String, dynamic> args,
  ) async {
    final read = isReadOnly(tool);
    final workspace =
        _toolExecutor?.workspaceToolCaller != null &&
        workspaceToolNames.contains(tool) &&
        !_isMcp(tool);
    if (read && !workspace) return null;
    final path = args['path'];
    final file =
        workspace &&
        (tool == 'read_file' || tool == 'edit_file' || tool == 'write_file') &&
        path is String &&
        path.isNotEmpty;
    final key = file ? p.normalize(path).toLowerCase() : null;
    final accesses = _accesses.putIfAbsent(runId, () => {});
    final before = [
      for (final prior in accesses)
        if (!(read && prior.read) &&
            (key == null || prior.path == null || key == prior.path))
          prior.done,
    ];
    final done = Completer<void>();
    final access = (path: key, read: read, done: done.future);
    accesses.add(access);
    if (before.isNotEmpty) {
      await metrics.measure('tool_lock_wait', () => Future.wait(before));
    }
    return () {
      done.complete();
      accesses.remove(access);
      if (accesses.isEmpty && identical(_accesses[runId], accesses)) {
        _accesses.remove(runId);
      }
    };
  }

  /// Prepared calls mapped by `${runId}:${callId}`.
  final Map<String, FunctionCall> _preparedCalls = {};

  /// Only independent built-ins can overlap planning. A tool that observes
  /// mutable run state (e.g. process output) still needs a complete batch.
  static const _independentReads = {
    'whois_lookup',
    'ip_geolocation',
    'web_fetch',
    'web_search',
    'domain_list_zones',
    'domain_list_records',
    'vultr_list_servers',
    'list_files',
    'read_file',
    'search_files',
  };
  static const _readOnlyTools = {
    ..._independentReads,
    'list_shell_hosts',
    'read_process_output',
    'memory_search',
    'read_skill',
    'list_skills',
  };

  bool _isMcp(String name) =>
      _toolExecutor?.hostMcpTools.any((t) => t.name == name) ?? false;

  bool isReadOnly(String toolName) =>
      _readOnlyTools.contains(toolName) && !_isMcp(toolName);

  /// Returns all available `agent_runtime.Tool` definitions exposed by the gateway.
  List<Tool> getTools({required String runId, required String sessionId}) {
    final definitions = <Tool>[];

    // 1. Built-in and MCP tools from ToolExecutor
    if (_toolExecutor != null) {
      for (final def in _toolExecutor.toolDefinitions) {
        if (_isToolAllowed(def.name)) {
          definitions.add(
            _createTool(
              runId: runId,
              sessionId: sessionId,
              name: def.name,
              description: def.description,
              parameters: def.parameters,
            ),
          );
        }
      }
    }

    // 2. Shell tools from ShellExecutionService
    if (_shellService != null) {
      for (final def in _shellService.toolDefinitions) {
        if (_isToolAllowed(def.name)) {
          definitions.add(
            _createTool(
              runId: runId,
              sessionId: sessionId,
              name: def.name,
              description: def.description,
              parameters: def.parameters,
            ),
          );
        }
      }
    }

    // 3. Sub-agent delegation tools from AgentSupervisor
    if (_subAgentSupervisor != null) {
      for (final def in _subAgentSupervisor.toolDefinitions) {
        if (_isToolAllowed(def.name)) {
          definitions.add(
            _createTool(
              runId: runId,
              sessionId: sessionId,
              name: def.name,
              description: def.description,
              parameters: def.parameters,
            ),
          );
        }
      }
    }

    // 4. Memory tools from ScopedMemoryProvider
    if (_memoryProvider != null) {
      for (final def in _memoryProvider.toolDefinitions) {
        if (_isToolAllowed(def.name)) {
          definitions.add(
            _createTool(
              runId: runId,
              sessionId: sessionId,
              name: def.name,
              description: def.description,
              parameters: def.parameters,
            ),
          );
        }
      }
    }

    // 5. Skill tools from SkillRegistry
    if (_skillRegistry != null) {
      for (final def in _skillRegistry.toolDefinitions) {
        if (_isToolAllowed(def.name)) {
          definitions.add(
            _createTool(
              runId: runId,
              sessionId: sessionId,
              name: def.name,
              description: def.description,
              parameters: def.parameters,
            ),
          );
        }
      }
    }

    return definitions;
  }

  bool _isToolAllowed(String name) {
    if (_allowedTools == null) return true;
    return _allowedTools.contains(name);
  }

  Tool _createTool({
    required String runId,
    required String sessionId,
    required String name,
    required String description,
    required Map<String, dynamic> parameters,
  }) {
    return Tool(
      name: name,
      description: description,
      parameters: parameters,
      parameterMode: ToolParameterMode.object,
      independentRead: _independentReads.contains(name) && !_isMcp(name),
      executable: (Map<String, dynamic> args) async {
        return await execute(
          runId: runId,
          sessionId: sessionId,
          toolName: name,
          arguments: args,
        );
      },
    );
  }

  /// Called by hook when a function call is prepared.
  Future<String?> onPreparedCall(
    String runId,
    String sessionId,
    FunctionCall call,
  ) async {
    final key = '$runId:${call.id}';
    final args = call.arguments.trim().isEmpty ? '{}' : call.arguments;
    // Normalize JSON whitespace while preserving the model's original call.
    final parsed = jsonDecode(args);
    await invocations?.prepareInvocation(
      _invocationId(call.id),
      call.name,
      jsonEncode(parsed),
    );
    _preparedCalls[key] = call;

    onEvent?.call(
      ToolCallPreparedEvent(
        runId: runId,
        sessionId: sessionId,
        callId: call.id,
        toolName: call.name,
        arguments: call.arguments,
      ),
    );
    return _isToolAllowed(call.name)
        ? null
        : 'Tool ${call.name} is outside this run capability scope';
  }

  /// Records a per-call refusal without dispatching the backend.
  Future<FunctionExecutionResult> rejectToolCall(
    String runId,
    String sessionId,
    FunctionCall call,
    String reason,
  ) async {
    _preparedCalls.remove('$runId:${call.id}');
    final receipt = ToolInvocationReceipt(
      runId: runId,
      callId: call.id,
      invocationId: _invocationId(call.id),
      toolName: call.name,
      arguments: call.arguments,
      status: InvocationStatus.failed,
      isError: true,
      result: reason,
      backend: 'policy',
      timestamp: DateTime.now(),
    );
    await _recordReceipt(
      receipt,
      runId,
      sessionId,
      call.id,
      call.name,
      call.arguments,
    );
    return FunctionExecutionResult(
      id: call.id,
      name: call.name,
      arguments: call.arguments,
      isError: true,
      content: [TextPart(reason)],
    );
  }

  Future<AgentToolResult> execute({
    required String runId,
    required String sessionId,
    required String toolName,
    required Map<String, dynamic> arguments,
  }) async {
    final context = AgentCallToolContext.current;
    final cancelToken = context?.cancelToken;
    final rawArguments = jsonEncode(arguments);
    final stopwatch = Stopwatch()..start();
    var backend = 'none';

    // The runtime supplies the exact id, even for simultaneous identical
    // calls. Keep argument matching for standalone callers without a zone.
    final scopedId = context?.callId;
    String? consumedKey;
    if (scopedId != null) {
      consumedKey = '$runId:$scopedId';
    } else {
      for (final entry in _preparedCalls.entries) {
        if (!entry.key.startsWith('$runId:') || entry.value.name != toolName) {
          continue;
        }
        consumedKey ??= entry.key;
        if (entry.value.arguments == rawArguments) {
          consumedKey = entry.key;
          break;
        }
      }
    }
    final callId =
        _preparedCalls.remove(consumedKey)?.id ??
        scopedId ??
        'call_${DateTime.now().microsecondsSinceEpoch}';
    // Capture before awaiting. A slow read may complete during the next turn.
    final turn = _currentTurn?.call();
    final invocationId = '${turn ?? 0}:$callId';

    // 1. Immediate pre-dispatch cancellation check
    if (cancelToken?.isCancelled ?? false) {
      final receipt = ToolInvocationReceipt(
        runId: runId,
        callId: callId,
        invocationId: invocationId,
        toolName: toolName,
        arguments: rawArguments,
        status: InvocationStatus.cancelled,
        isError: true,
        result: 'Cancelled before execution',
        timestamp: DateTime.now(),
        backend: backend,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      await _recordReceipt(
        receipt,
        runId,
        sessionId,
        callId,
        toolName,
        rawArguments,
      );
      throw cancelToken!.cancelError!;
    }

    // 2. Capability check
    if (!_isToolAllowed(toolName)) {
      final receipt = ToolInvocationReceipt(
        runId: runId,
        callId: callId,
        invocationId: invocationId,
        toolName: toolName,
        arguments: rawArguments,
        status: InvocationStatus.failed,
        isError: true,
        result: 'Tool $toolName is not allowed in current capability scope',
        timestamp: DateTime.now(),
        backend: backend,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      await _recordReceipt(
        receipt,
        runId,
        sessionId,
        callId,
        toolName,
        rawArguments,
      );
      return AgentToolResult(
        content: TextPart('Error: Tool $toolName is not allowed'),
        metadata: {'isError': true},
      );
    }

    final release = await _acquire(runId, toolName, arguments);

    try {
      // The catch below records one cancellation receipt after a queued wait.
      if (cancelToken?.cancelError case final error?) throw error;

      final Map<String, dynamic>? decision;
      try {
        decision = invocations == null
            ? null
            : await metrics.measure(
                'tool_admission',
                () => invocations!.beginInvocation(
                  invocationId,
                  toolName,
                  rawArguments,
                ),
              );
      } catch (error, stack) {
        // A missed claim or an uncertain earlier dispatch is not a receipt
        // that this worker is entitled to replace with a failure.
        throw _ToolPersistenceException(error, stack);
      }
      if (decision?['receipt'] case final Map saved) {
        final prior = ToolInvocationReceipt.fromJson(
          Map<String, dynamic>.from(saved),
        );
        // The host receipt can precede the transcript write at a crash.
        // Recreate that projection under the same stable message id.
        try {
          if (decision?['denied'] != null) {
            await _recordReceipt(
              prior,
              runId,
              sessionId,
              callId,
              toolName,
              rawArguments,
            );
          } else {
            await persistToolMessage?.call(
              receipt: prior,
              sessionId: sessionId,
              callId: callId,
              toolName: toolName,
              arguments: rawArguments,
            );
          }
        } catch (error, stack) {
          throw _ToolPersistenceException(error, stack);
        }
        return AgentToolResult(
          content: TextPart(
            prior.result is String
                ? prior.result as String
                : jsonEncode(prior.result),
          ),
          metadata: {
            'toolCallId': callId,
            'invocationId': invocationId,
            'toolName': toolName,
            'isError': prior.isError,
          },
        );
      }
      if (decision != null && decision['allowed'] != true) {
        throw StateError(decision['denied']?.toString() ?? 'Invocation denied');
      }
      // Approval can return after cancellation. Never start a new effect then.
      if (cancelToken?.cancelError case final error?) throw error;
      onEvent?.call(
        ToolCallStartedEvent(
          runId: runId,
          sessionId: sessionId,
          callId: callId,
          toolName: toolName,
          arguments: rawArguments,
        ),
      );

      context?.backendStarted?.call();
      // Execute through registered backend. HTTP calls made by the backend
      // are captured with this run/tool-call context.
      bool isError = false;
      final dynamic rawResult = await metrics.measure(
        'tool_backend',
        () => LogContext.runZoned(
          LogContext(
            conversationId: sessionId,
            runId: runId,
            turn: turn,
            toolCallId: callId,
          ),
          () async {
            if (_shellService != null && _shellService.handlesTool(toolName)) {
              backend = 'shell';
              return await _shellService.executeTool(
                toolName: toolName,
                arguments: arguments,
                runId: runId,
                sessionId: sessionId,
                cancelToken: cancelToken,
              );
            } else if (_subAgentSupervisor != null &&
                _subAgentSupervisor.handlesTool(toolName)) {
              backend = 'sub_agent';
              return await _subAgentSupervisor.executeTool(
                invocationId: invocationId,
                toolName: toolName,
                arguments: arguments,
                parentRunId: runId,
                sessionId: sessionId,
                cancelToken: cancelToken,
              );
            } else if (_memoryProvider != null &&
                _memoryProvider.handlesTool(toolName)) {
              backend = 'memory';
              return await _memoryProvider.executeTool(
                toolName: toolName,
                arguments: arguments,
                sessionId: sessionId,
              );
            } else if (_skillRegistry != null &&
                _skillRegistry.handlesTool(toolName)) {
              backend = 'skill';
              return await _skillRegistry.executeTool(
                toolName: toolName,
                arguments: arguments,
              );
            } else if (_toolExecutor != null) {
              backend = 'tool_executor';
              return await _toolExecutor.execute(toolName, arguments);
            } else {
              isError = true;
              return {'error': 'No executor available for tool: $toolName'};
            }
          },
        ),
      );

      if (rawResult is Map && rawResult['error'] != null) {
        isError = true;
      }

      final resultString = rawResult is String
          ? rawResult
          : jsonEncode(rawResult);
      final receipt = ToolInvocationReceipt(
        runId: runId,
        callId: callId,
        invocationId: invocationId,
        toolName: toolName,
        arguments: rawArguments,
        status: isError ? InvocationStatus.failed : InvocationStatus.succeeded,
        isError: isError,
        result: rawResult,
        timestamp: DateTime.now(),
        backend: backend,
        durationMs: stopwatch.elapsedMilliseconds,
      );

      await _recordReceipt(
        receipt,
        runId,
        sessionId,
        callId,
        toolName,
        rawArguments,
      );

      return AgentToolResult(
        content: TextPart(resultString),
        metadata: {
          'toolCallId': callId,
          'invocationId': invocationId,
          'toolName': toolName,
          'isError': isError,
        },
      );
    } on _ToolPersistenceException {
      rethrow;
    } catch (e, st) {
      final isCancel = cancelToken?.isCancelled ?? false;
      final receipt = ToolInvocationReceipt(
        runId: runId,
        callId: callId,
        invocationId: invocationId,
        toolName: toolName,
        arguments: rawArguments,
        status: isCancel ? InvocationStatus.cancelled : InvocationStatus.failed,
        isError: true,
        result: e.toString(),
        timestamp: DateTime.now(),
        errorType: e.runtimeType.toString(),
        stackTrace: st.toString(),
        backend: backend,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      await _recordReceipt(
        receipt,
        runId,
        sessionId,
        callId,
        toolName,
        rawArguments,
      );
      if (isCancel) rethrow;
      return AgentToolResult(
        content: TextPart('Tool execution failed: $e'),
        metadata: {'isError': true},
      );
    } finally {
      release?.call();
    }
  }

  Future<void> _recordReceipt(
    ToolInvocationReceipt receipt,
    String runId,
    String sessionId,
    String callId,
    String toolName,
    String arguments,
  ) async {
    try {
      if (invocations != null) {
        await metrics.measure(
          'tool_receipt',
          () => invocations!.finishInvocation(receipt.invocationId, receipt),
        );
      }
    } catch (error, stack) {
      throw _ToolPersistenceException(error, stack);
    }
    app_msg.ToolResponseMessage? persistedMessage;
    if (persistToolMessage != null) {
      try {
        persistedMessage = await persistToolMessage!(
          receipt: receipt,
          sessionId: sessionId,
          callId: callId,
          toolName: toolName,
          arguments: arguments,
        );
      } catch (error, stackTrace) {
        throw _ToolPersistenceException(error, stackTrace);
      }
    }

    final completer = Completer<void>();
    onEvent?.call(
      ToolCallCompletedEvent(
        runId: runId,
        sessionId: sessionId,
        callId: callId,
        toolName: toolName,
        arguments: arguments,
        receipt: receipt,
        message: persistedMessage,
        persisted: persistedMessage != null,
        acknowledgement: completer,
      ),
    );

    if (_awaitAcknowledgements) {
      try {
        // A detached read may finish after its event subscriber has closed.
        final cancel = AgentCallToolContext.current?.cancelToken;
        await metrics.measure(
          'tool_ack',
          () => cancel == null
              ? completer.future
              : Future.any<void>([completer.future, cancel.whenCancel]),
        );
      } catch (_) {
        // Tool errors become tool results, so a rejection cannot fail the run
        // from here; the acknowledging side cancels the run instead.
      }
    }

    if (onReceipt != null) {
      await onReceipt!(receipt);
    }
  }

  void cleanupRun(String runId) {
    _accesses.remove(runId);
    _preparedCalls.removeWhere((k, _) => k.startsWith('$runId:'));
    _shellService?.cleanupRun(runId);
    _subAgentSupervisor?.cleanupRun(runId);
  }
}
