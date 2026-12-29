import 'dart:async';
import 'dart:isolate';

import 'package:agent_runtime/agent_runtime.dart'
    show AgentException, AgentExceptionCode;
import 'package:app_database/app_database.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:app_logging/app_logging.dart' show LogContext;

import '../agent/agent_invocation.dart';
import '../services/invocation_journal.dart';
import '../agent/memory_provider.dart';
import '../agent/shell_service.dart';
import '../models/inference.dart';
import '../models/message.dart';
import '../models/model_config.dart';
import '../models/wire_codecs.dart';
import '../services/agent_session_store.dart';
import '../services/local_llm_gateway.dart';
import '../services/secret_reader.dart';
import '../services/tool_data_source.dart';
import 'services_protocol.dart';
import 'wire.dart' show RemoteAgentError;

/// Agent-isolate side of the services bridge. Forwards every call to the
/// `AgentServicesServer` behind [serverPort].
///
/// Unary calls time out after [timeout]; a generation fails with
/// `AgentServicesTimeout` if the server does not acknowledge it within
/// [timeout], has no total timeout once started, and sends a cancel when its
/// subscription is cancelled or the client is closed. Server
/// cancellation is preserved across the bridge. Other server errors are
/// thrown as [RemoteAgentError]. Call [close] when done.
class AgentServicesClient
    implements
        SecretReader,
        ToolDataSource,
        LocalLlmGateway,
        InvocationControl,
        AgentMemoryGateway,
        AgentShellGateway,
        IncrementalSessionStore {
  AgentServicesClient(
    SendPort serverPort, {
    this.timeout = const Duration(seconds: 30),
  }) : _server = serverPort {
    _port.listen(_onMessage);
  }

  final SendPort _server;
  final Duration timeout;
  final _port = ReceivePort('agent-services-client');
  final _stateRevisions = <String, String?>{};
  final _unary = <int, Completer<Object?>>{};
  final _streams = <int, StreamController<ChatGenerationChunk>>{};

  /// First-response timers of generations the server has not answered yet.
  final _startTimers = <int, Timer>{};
  var _nextId = 0;
  bool _closed = false;

  /// Cancels generations still running on the main isolate, fails pending
  /// calls and releases the reply port.
  void close() {
    if (!_closed) {
      for (final id in [..._unary.keys, ..._streams.keys]) {
        _sendCancel(id);
      }
    }
    _port.close();
    _shutDown();
  }

  RemoteAgentError get _closedError => const RemoteAgentError(
    type: servicesClosedType,
    message: 'Agent services bridge is closed',
  );

  void _shutDown() {
    _closed = true;
    final unary = _unary.values.toList();
    final streams = _streams.values.toList();
    _unary.clear();
    _streams.clear();
    for (final t in _startTimers.values) {
      t.cancel();
    }
    _startTimers.clear();
    for (final c in unary) {
      c.completeError(_closedError);
    }
    for (final s in streams) {
      s.addError(_closedError);
      s.close();
    }
  }

  void _onMessage(Object? raw) {
    if (raw is! Map) return;
    final m = raw.cast<String, Object?>();
    if (m['closed'] == true) return _shutDown();
    final id = m['id'];
    if (id is! int) return;
    if (m.containsKey('ok') && _unary.containsKey(id)) {
      final c = _unary.remove(id);
      if (c == null) return;
      if (m['ok'] == true) {
        c.complete(m['value']);
      } else {
        c.completeError(_remoteError(m['error']));
      }
      return;
    }
    final s = _streams[id];
    if (s == null) return;
    _startTimers.remove(id)?.cancel();
    if (m.containsKey('chunk')) {
      final ChatGenerationChunk chunk;
      try {
        chunk = chatGenerationChunkFromWire((m['chunk'] as Map).cast());
      } catch (e, st) {
        _streams.remove(id);
        _sendCancel(id);
        s.addError(e, st);
        s.close();
        return;
      }
      s.add(chunk);
    } else if (m.containsKey('error')) {
      _streams.remove(id);
      s.addError(_remoteError(m['error']));
      s.close();
    } else if (m['done'] == true) {
      _streams.remove(id);
      s.close();
    }
  }

  void _sendCancel(int id) {
    _server.send({'id': id, 'op': opCancel, 'reply': _port.sendPort});
  }

  Object _remoteError(Object? e) {
    final m = (e as Map).cast<String, Object?>();
    if (m['cancelled'] == true) {
      return AgentException(
        AgentExceptionCode.cancelled,
        m['message'] as String,
      );
    }
    return RemoteAgentError(
      type: m['type'] as String,
      message: m['message'] as String,
    );
  }

  Future<Object?> _call(
    String op, [
    Map<String, Object?> args = const {},
    Duration? callTimeout,
    CancelToken? cancelToken,
  ]) {
    if (_closed) return Future.error(_closedError);
    final id = _nextId++;
    final completer = Completer<Object?>();
    _unary[id] = completer;
    if (cancelToken != null) {
      if (cancelToken.isCancelled) {
        _unary.remove(id);
        return Future.error(
          cancelToken.cancelError ?? StateError('Cancelled before dispatch'),
        );
      }
      unawaited(
        cancelToken.whenCancel.then((_) {
          if (!_closed && _unary.containsKey(id)) {
            _sendCancel(id);
          }
        }),
      );
    }
    _server.send({'id': id, 'op': op, 'args': args, 'reply': _port.sendPort});
    final effectiveTimeout = callTimeout ?? timeout;
    return completer.future.timeout(
      effectiveTimeout,
      onTimeout: () {
        _unary.remove(id);
        if (!_closed) _sendCancel(id);
        throw TimeoutException(
          'Agent services call $op timed out',
          effectiveTimeout,
        );
      },
    );
  }

  Future<List<String>> steerForTurn() async =>
      (await _call(opSteerForTurn, const {}) as List).cast<String>();

  Future<void> reserveGeneration(String account, int tokens) async {
    await _call(opReserveGeneration, {'account': account, 'tokens': tokens});
  }

  @override
  Future<void> prepareInvocation(
    String id,
    String tool,
    String arguments,
  ) async {
    await _call(opPrepareInvocation, {
      'invocationId': id,
      'toolName': tool,
      'arguments': arguments,
    });
  }

  @override
  Future<Map<String, dynamic>> beginInvocation(
    String id,
    String tool,
    String arguments,
  ) async {
    // The host owns the approval deadline. A client close still releases
    // the local waiter independently of a human's decision.
    return _json(
      await _call(opBeginInvocation, {
        'invocationId': id,
        'toolName': tool,
        'arguments': arguments,
      }, const Duration(days: 1)),
    );
  }

  @override
  Future<void> finishInvocation(
    String id,
    ToolInvocationReceipt receipt,
  ) async {
    await _call(opFinishInvocation, {
      'invocationId': id,
      'receipt': receipt.toJson(),
    });
  }

  static Map<String, dynamic> _json(Object? v) =>
      Map<String, dynamic>.from(v as Map);

  Future<Map<String, dynamic>> childOperation(
    String name,
    String id,
    Map<String, dynamic> args,
  ) async => _json(
    await _call(opChildOperation, {
      'toolName': name,
      'invocationId': id,
      'arguments': args,
    }, const Duration(minutes: 6)),
  );

  Future<Map<String, dynamic>> discoverMcp(CancelToken cancel) async =>
      _json(await _call(opMcpDiscover, {}, const Duration(minutes: 2), cancel));

  Future<Map<String, dynamic>> callMcp(
    String name,
    Map<String, dynamic> args,
    String invocationId,
    CancelToken cancel,
  ) async => _json(
    await _call(
      opMcpCall,
      {'toolName': name, 'arguments': args, 'invocationId': invocationId},
      const Duration(minutes: 2),
      cancel,
    ),
  );

  Future<String> readSkillResource(
    String id,
    String version,
    String resource,
  ) async =>
      await _call(opReadSkill, {
            'skillId': id,
            'version': version,
            'resource': resource,
          })
          as String;

  Future<String> readSkill(String id, String version) async =>
      await _call(opReadSkill, {'skillId': id, 'version': version}) as String;

  Future<Map<String, dynamic>> archiveContext(
    String sourceId,
    String name,
    String mediaType,
    List<int> bytes,
  ) async => _json(
    await _call(opArchiveContext, {
      'sourceId': sourceId,
      'name': name,
      'mediaType': mediaType,
      'bytes': bytes,
    }),
  );
  Future<Map<String, dynamic>> scheduleOperation(
    String name,
    Map<String, dynamic> arguments,
    String invocationId,
  ) async => _json(
    await _call(opScheduleOperation, {
      'toolName': name,
      'arguments': arguments,
      'invocationId': invocationId,
    }),
  );
  Future<Map<String, dynamic>> readArtifact(
    String name,
    Map<String, dynamic> arguments,
    String invocationId,
  ) async => _json(
    await _call(opReadArtifact, {
      'arguments': arguments,
      'invocationId': invocationId,
    }),
  );

  Future<Map<String, dynamic>> workspaceContext() async =>
      _json(await _call(opWorkspaceContext));

  Future<Map<String, dynamic>> executeWorkspace(
    String workspaceId,
    int revision,
    String name,
    Map<String, dynamic> arguments,
    String invocationId,
  ) async => _json(
    await _call(opWorkspaceExecute, {
      'workspaceId': workspaceId,
      'revision': revision,
      'toolName': name,
      'arguments': arguments,
      'invocationId': invocationId,
    }),
  );

  static List<DnsZoneTableData> _zones(Object? v) => [
    for (final z in v as List) DnsZoneTableData.fromJson(_json(z)),
  ];

  Future<String> backendToken(String apiBaseUrl, String accountId) async =>
      await _call(opBackendToken, {
            'apiBaseUrl': apiBaseUrl,
            'accountId': accountId,
          })
          as String;

  @override
  Future<String?> read(String key) async =>
      await _call(opSecretsRead, {
            'key': key,
            if (LogContext.current?.toolCallId case final id?)
              'invocationId': '${LogContext.current?.turn ?? 0}:$id',
          })
          as String?;

  @override
  Future<List<DnsZoneTableData>> listDnsZones() async =>
      _zones(await _call(opListDnsZones));

  @override
  Future<List<DnsZoneTableData>> findDnsZones({
    int? localZoneId,
    String? zoneId,
    String? zoneName,
    String? provider,
  }) async => _zones(
    await _call(opFindDnsZones, {
      'localZoneId': localZoneId,
      'zoneId': zoneId,
      'zoneName': zoneName,
      'provider': provider,
    }),
  );

  @override
  Future<ServiceAccountTableData?> serviceAccountById(int id) async {
    final v = await _call(opServiceAccountById, {'id': id});
    return v == null ? null : ServiceAccountTableData.fromJson(_json(v));
  }

  @override
  Future<List<ServiceAccountTableData>> serviceAccountsByProvider(
    ServiceProvider provider, {
    int? id,
  }) async {
    final v = await _call(opServiceAccountsByProvider, {
      'provider': provider.name,
      'id': id,
    });
    return [
      for (final a in v as List) ServiceAccountTableData.fromJson(_json(a)),
    ];
  }

  @override
  Future<Map<String, dynamic>> executeMemoryTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String sessionId,
    String? agentId,
  }) async {
    final log = LogContext.current;
    final result = await _call(opMemoryExecute, {
      if (log?.toolCallId != null)
        'invocationId': '${log!.turn ?? 0}:${log.toolCallId}',
      'toolName': toolName,
      'arguments': arguments,
      'sessionId': sessionId,
      'agentId': agentId,
    });
    return _json(result);
  }

  @override
  Future<Map<String, dynamic>> executeShellTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String runId,
    required String sessionId,
    CancelToken? cancelToken,
  }) async {
    final waitMs = (arguments['waitForOutput'] as num?)?.toInt() ?? 0;
    final deadlineMs = (arguments['timeout'] as num?)?.toInt() ?? 0;
    final maxRequestedMs = waitMs > deadlineMs ? waitMs : deadlineMs;
    // Account for SSH connect/auth overhead (up to 90s) plus requested wait/timeout.
    final computed = Duration(milliseconds: maxRequestedMs + 95000);
    final rpcTimeout = computed > timeout ? computed : timeout;

    final result = await _call(
      opShellExecute,
      {
        if (LogContext.current?.toolCallId case final id?)
          'invocationId': '${LogContext.current?.turn ?? 0}:$id',
        'toolName': toolName,
        'arguments': arguments,
        'runId': runId,
        'sessionId': sessionId,
      },
      rpcTimeout,
      cancelToken,
    );
    return _json(result);
  }

  @override
  Future<void> cleanupShellRun(String runId) async {
    await _call(opShellCleanupRun, {'runId': runId});
  }

  @override
  Future<String?> loadAgentState(String sessionId) async =>
      (await readSnapshot(sessionId)).json;

  @override
  Future<SessionSnapshot> readSnapshot(String sessionId) async {
    final response = await _call(opSessionLoadState, {'sessionId': sessionId});
    final snapshot = response is SessionSnapshot
        ? response
        : (
            head: response as String?,
            revision: agentStateRevision(response),
            segments: null,
          );
    _stateRevisions[sessionId] = snapshot.revision;
    return snapshot;
  }

  @override
  Future<String> commitDelta(String sessionId, SessionDelta delta) async {
    final revision =
        await _call(opSessionSaveState, {
              'sessionId': sessionId,
              'delta': delta,
            })
            as String;
    _stateRevisions[sessionId] = revision;
    return revision;
  }

  @override
  Future<void> saveAgentState(String sessionId, String stateJson) async {
    if (!_stateRevisions.containsKey(sessionId)) {
      await loadAgentState(sessionId);
    }
    await _call(opSessionSaveState, {
      'sessionId': sessionId,
      'stateJson': stateJson,
      'expectedRevision': _stateRevisions[sessionId],
    });
    _stateRevisions[sessionId] = agentStateRevision(stateJson);
  }

  @override
  Future<void> deleteAgentState(String sessionId) async {
    if (!_stateRevisions.containsKey(sessionId)) {
      await loadAgentState(sessionId);
    }
    await _call(opSessionDeleteState, {
      'sessionId': sessionId,
      'expectedRevision': _stateRevisions[sessionId],
    });
    _stateRevisions[sessionId] = null;
  }

  @override
  Future<void> saveMessage(Message message) async {
    await _call(opSessionSaveMessage, {'message': message.toWire()});
  }

  Future<void> saveCancelledPartial(AssistantMessage message) async {
    await _call(opSessionSaveCancelledPartial, {
      'sessionId': message.conversationId,
      'messageId': message.id,
      'content': message.content,
      'thought': message.thinkingContent,
      'timestamp': message.timestamp.microsecondsSinceEpoch,
      'responseInfo': message.responseInfo?.toWire(),
    });
  }

  @override
  Future<void> deleteMessage(String id) async {
    await _call(opSessionDeleteMessage, {'id': id});
  }

  @override
  Future<List<Message>> loadMessages(String sessionId) async {
    final v = await _call(opSessionLoadMessages, {'sessionId': sessionId});
    return [
      for (final m in v as List)
        messageFromWire((m as Map).cast<String, Object?>()),
    ];
  }

  @override
  Future<void> stop() async {
    await _call(opLocalLlmStop, {'requestIds': _streams.keys.toList()});
  }

  @override
  Stream<ChatGenerationChunk> generate(
    List<Message> messages, {
    required ModelConfig config,
    List<Map<String, dynamic>> tools = const [],
    String? runId,
  }) {
    late final StreamController<ChatGenerationChunk> controller;
    int? id;
    controller = StreamController<ChatGenerationChunk>(
      onListen: () {
        if (_closed) {
          controller.addError(_closedError);
          controller.close();
          return;
        }
        final requestId = id = _nextId++;
        _streams[requestId] = controller;
        // The server acknowledges at once; silence means it is gone.
        _startTimers[requestId] = Timer(timeout, () {
          _startTimers.remove(requestId);
          if (_streams.remove(requestId) == null) return;
          _sendCancel(requestId);
          controller.addError(
            RemoteAgentError(
              type: servicesTimeoutType,
              message: 'Agent services generate got no response in $timeout',
            ),
          );
          controller.close();
        });
        _server.send({
          'id': requestId,
          'op': opLocalLlmGenerate,
          'args': {
            'messages': [for (final m in messages) m.toWire()],
            'config': config.toWire(),
            'tools': tools,
            'runId': ?runId,
          },
          'reply': _port.sendPort,
        });
      },
      onCancel: () {
        final requestId = id;
        if (requestId == null) return;
        _startTimers.remove(requestId)?.cancel();
        if (_streams.remove(requestId) == null) return;
        if (!_closed) _sendCancel(requestId);
      },
    );
    return controller.stream;
  }
}
