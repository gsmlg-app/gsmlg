part of 'dart_mcp_tool_client.dart';

/// Resolved connection settings stay on the host. Only the fingerprint is
/// retained in the pool map, including the credential identity and content.
class McpConnectionTarget {
  McpConnectionTarget({
    required String scope,
    required String configurationRevision,
    this.http,
    this.stdio,
  }) {
    if ((http == null) == (stdio == null)) {
      throw ArgumentError('Specify one MCP transport');
    }
    List<List<String>> sorted(Map<String, String>? value) => [
      for (final key in (value?.keys.toList() ?? <String>[])..sort())
        [key, value![key]!],
    ];
    key = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              scope,
              configurationRevision,
              http?.url,
              sorted(http?.headers),
              stdio?.command,
              stdio?.arguments,
              stdio?.workingDirectory,
              sorted(stdio?.environment),
            ]),
          ),
        )
        .toString();
  }
  late final String key;
  final DartMcpHttpServerConfig? http;
  final DartMcpStdioServerConfig? stdio;
}

class McpConnectionPool {
  McpConnectionPool({
    DartMcpToolClient? client,
    this.idleTimeout = const Duration(minutes: 2),
    this.requestTimeout = const Duration(seconds: 90),
  }) : _client = client ?? DartMcpToolClient();

  final DartMcpToolClient _client;
  final Duration idleTimeout;
  final Duration requestTimeout;
  final _entries = <String, _McpEntry>{};
  bool _closed = false;

  Future<T> _use<T>(
    McpConnectionTarget target,
    Future<T> Function(_McpConnection connection) action,
  ) async {
    if (_closed) throw StateError('MCP pool closed');
    final entry = _entries.putIfAbsent(target.key, () {
      if (_entries.length >= 64)
        throw StateError('MCP connection limit reached');
      final entry = _McpEntry();
      void retire() {
        if (identical(_entries[target.key], entry)) {
          _entries.remove(target.key);
          entry.idle?.cancel();
          if (entry.active == 0) unawaited(entry.close());
        }
      }

      entry.opening = _open(target, retire);
      return entry;
    });
    entry.idle?.cancel();
    entry.active++;
    try {
      late final _McpConnection connection;
      try {
        connection = await entry.opening;
      } catch (_) {
        if (identical(_entries[target.key], entry)) _entries.remove(target.key);
        rethrow;
      }
      if (_closed) throw StateError('MCP pool closed');
      if (!connection.server.isActive) {
        _entries.remove(target.key);
        throw StateError('MCP connection closed. Refresh the tool catalog.');
      }
      return await action(connection);
    } finally {
      if (--entry.active == 0) {
        if (!identical(_entries[target.key], entry)) {
          unawaited(entry.close());
        } else {
          entry.idle = Timer(idleTimeout, () {
            if (identical(_entries[target.key], entry)) {
              _entries.remove(target.key);
              unawaited(entry.close());
            }
          });
        }
      }
    }
  }

  Future<_McpConnection> _open(
    McpConnectionTarget target,
    void Function() retire,
  ) async {
    Process? process;
    final StreamChannel<String> wire;
    if (target.http case final http?) {
      wire = _client._httpChannel(http, pooled: true, onSessionExpired: retire);
    } else {
      final config = target.stdio!;
      process = await Process.start(
        config.command,
        config.arguments,
        workingDirectory: config.workingDirectory,
        environment: config.environment,
        includeParentEnvironment: false,
      );
      unawaited(process.stderr.drain<void>());
      wire = stdioChannel(input: process.stdout, output: process.stdin);
    }
    final connection = _McpConnection(_client, wire, process);
    try {
      await _client
          ._initializeAndRun(connection.server, (_) async {})
          .timeout(requestTimeout);
      unawaited(connection.server.done.then((_) => retire()));
      return connection;
    } catch (_) {
      await connection.close();
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> list(
    McpConnectionTarget target, {
    CancelToken? cancelToken,
  }) => _use(target, (connection) async {
    final tools = <Map<String, dynamic>>[];
    final cursors = <String>{};
    String? cursor;
    do {
      final result = await connection.request(
        (token) => connection.server.listTools(
          mcp.ListToolsRequest.fromMap({
            if (cursor != null) 'cursor': cursor,
            '_meta': {'progressToken': token},
          }),
        ),
        requestTimeout,
        cancelToken,
      );
      tools.addAll(result.tools.map(_client._toolToJson));
      cursor = result.nextCursor?.toString();
      if (tools.length > 1024 ||
          jsonEncode(tools).length > 1024 * 1024 ||
          cursor != null && (!cursors.add(cursor) || cursors.length > 32)) {
        throw StateError('MCP tool catalog exceeds limit');
      }
    } while (cursor != null);
    return tools;
  });

  Future<Map<String, dynamic>> call(
    McpConnectionTarget target,
    String name,
    Map<String, dynamic> arguments, {
    CancelToken? cancelToken,
  }) => _use(target, (connection) async {
    final result = await connection.request(
      (token) => connection.server.callTool(
        mcp.CallToolRequest(
          name: name,
          arguments: arguments,
          meta: mcp.MetaWithProgressToken.fromMap({'progressToken': token}),
        ),
      ),
      requestTimeout,
      cancelToken,
    );
    return _client._callToolResultToJson(result);
  });

  Future<void> close() async {
    _closed = true;
    final entries = _entries.values.toList();
    _entries.clear();
    await Future.wait(entries.map((entry) => entry.close()));
  }
}

class _McpEntry {
  late final Future<_McpConnection> opening;
  Timer? idle;
  int active = 0;
  Future<void> close() async {
    idle?.cancel();
    _McpConnection? connection;
    try {
      connection = await opening;
    } catch (_) {
      return;
    }
    await connection.close();
  }
}

/// dart_mcp allocates wire ids internally. Correlate the progress token on
/// the outgoing message with its id so a cancellation addresses one request.
class _McpConnection {
  _McpConnection(DartMcpToolClient client, this.wire, this.process) {
    server = client._client.connectServer(_proxy.foreign);
    wire.stream.listen(
      _proxy.local.sink.add,
      onError: _proxy.local.sink.addError,
      onDone: _proxy.local.sink.close,
    );
    _proxy.local.stream.listen((message) {
      final json = jsonDecode(message) as Map;
      final params = json['params'];
      final metadata = params is Map ? params['_meta'] : null;
      final token = metadata is Map ? metadata['progressToken'] : null;
      if (token is int) {
        final call = _pending[token];
        if (call == null) return;
        call.wireId = json['id'] as int;
      }
      wire.sink.add(message);
    }, onDone: wire.sink.close);
    unawaited(
      server.done.then((_) {
        process?.kill();
      }),
    );
  }
  final StreamChannel<String> wire;
  final Process? process;
  final _proxy = StreamChannelController<String>();
  late final mcp.ServerConnection server;
  final _pending = <int, _McpPending>{};
  int _token = 0;

  Future<T> request<T>(
    Future<T> Function(int token) start,
    Duration timeout,
    CancelToken? cancelToken,
  ) async {
    if (cancelToken?.isCancelled == true)
      throw StateError('MCP request cancelled');
    final token = ++_token;
    final pending = _McpPending();
    _pending[token] = pending;
    final result = Completer<T>();
    void cancel(Object reason) {
      if (result.isCompleted) return;
      result.completeError(reason);
      final id = pending.wireId;
      if (id != null && server.isActive) {
        server.sendNotification(
          'notifications/cancelled',
          mcp.Notification({'requestId': id, 'reason': 'Request cancelled'}),
        );
        _proxy.local.sink.add(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': id,
            'error': {'code': -32800, 'message': 'Request cancelled'},
          }),
        );
      }
    }

    final timer = Timer(
      timeout,
      () => cancel(TimeoutException('MCP request timed out', timeout)),
    );
    if (cancelToken != null) {
      unawaited(
        cancelToken.whenCancel.then(
          (_) => cancel(StateError('MCP request cancelled')),
        ),
      );
    }
    try {
      unawaited(
        start(token).then(
          (value) {
            if (!result.isCompleted) result.complete(value);
          },
          onError: (Object e, StackTrace st) {
            if (!result.isCompleted) result.completeError(e, st);
          },
        ),
      );
      return await result.future;
    } finally {
      timer.cancel();
      _pending.remove(token);
    }
  }

  Future<void> close() async {
    process?.kill();
    await server.shutdown();
  }
}

class _McpPending {
  int? wireId;
}
