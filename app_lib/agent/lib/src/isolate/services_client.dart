import 'dart:async';
import 'dart:isolate';

import 'package:app_database/app_database.dart';
import 'package:dio/dio.dart' show CancelToken;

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
/// errors are thrown as [RemoteAgentError]. Call [close] when done.
class AgentServicesClient
    implements
        SecretReader,
        ToolDataSource,
        LocalLlmGateway,
        AgentMemoryGateway,
        AgentShellGateway,
        AgentSessionStore {
  AgentServicesClient(
    SendPort serverPort, {
    this.timeout = const Duration(seconds: 30),
  }) : _server = serverPort {
    _port.listen(_onMessage);
  }

  final SendPort _server;
  final Duration timeout;
  final _port = ReceivePort('agent-services-client');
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
      for (final id in _streams.keys) {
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
    if (m.containsKey('ok')) {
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

  RemoteAgentError _remoteError(Object? e) {
    final m = (e as Map).cast<String, Object?>();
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

  static Map<String, dynamic> _json(Object? v) =>
      Map<String, dynamic>.from(v as Map);

  static List<DnsZoneTableData> _zones(Object? v) => [
    for (final z in v as List) DnsZoneTableData.fromJson(_json(z)),
  ];

  @override
  Future<String?> read(String key) async =>
      await _call(opSecretsRead, {'key': key}) as String?;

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
    final result = await _call(opMemoryExecute, {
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
      await _call(opSessionLoadState, {'sessionId': sessionId}) as String?;

  @override
  Future<void> saveAgentState(String sessionId, String stateJson) async {
    await _call(opSessionSaveState, {
      'sessionId': sessionId,
      'stateJson': stateJson,
    });
  }

  @override
  Future<void> deleteAgentState(String sessionId) async {
    await _call(opSessionDeleteState, {'sessionId': sessionId});
  }

  @override
  Future<void> saveMessage(Message message) async {
    await _call(opSessionSaveMessage, {'message': message.toWire()});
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
    await _call(opLocalLlmStop);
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
