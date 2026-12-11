import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/client.dart' as mcp;
import 'package:dart_mcp/stdio.dart';
import 'package:app_logging/app_logging.dart';
import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';

import 'package:stream_channel/stream_channel.dart';

part 'mcp_connection_pool.dart';

const _mcpSessionIdHeader = 'Mcp-Session-Id';

class DartMcpStdioServerConfig {
  const DartMcpStdioServerConfig({
    required this.command,
    this.arguments = const [],
    this.workingDirectory,
    this.environment,
  });

  final String command;
  final List<String> arguments;
  final String? workingDirectory;
  final Map<String, String>? environment;
}

class DartMcpHttpServerConfig {
  const DartMcpHttpServerConfig({
    required this.url,
    this.headers = const {},
    this.name,
  });

  final String url;
  final String? name;
  final Map<String, String> headers;
}

class DartMcpToolClient {
  DartMcpToolClient({
    String clientName = 'GSMLG',
    String clientVersion = '1.0.0',
    Dio? dio,
  }) : _client = mcp.MCPClient(
         mcp.Implementation(name: clientName, version: clientVersion),
       ),
       _dio = (dio ?? Dio())..addApiCaptureOnce();

  final mcp.MCPClient _client;
  final Dio _dio;

  Future<List<Map<String, dynamic>>> listTools(
    DartMcpStdioServerConfig config,
  ) {
    return _withInitializedServer(config, (server) async {
      final result = await server.listTools(mcp.ListToolsRequest());
      return [for (final tool in result.tools) _toolToJson(tool)];
    });
  }

  Future<List<Map<String, dynamic>>> listHttpTools(
    DartMcpHttpServerConfig config,
  ) {
    return _withInitializedChannel(_httpChannel(config), (server) async {
      final result = await server.listTools(mcp.ListToolsRequest());
      return [for (final tool in result.tools) _toolToJson(tool)];
    });
  }

  Future<Map<String, dynamic>> callTool({
    required DartMcpStdioServerConfig config,
    required String name,
    required Map<String, dynamic> arguments,
  }) {
    return _withInitializedServer(config, (server) async {
      final result = await server.callTool(
        mcp.CallToolRequest(
          name: name,
          arguments: arguments.cast<String, Object?>(),
        ),
      );
      return _callToolResultToJson(result);
    });
  }

  Future<Map<String, dynamic>> callHttpTool({
    required DartMcpHttpServerConfig config,
    required String name,
    required Map<String, dynamic> arguments,
  }) {
    return _withInitializedChannel(_httpChannel(config), (server) async {
      final result = await server.callTool(
        mcp.CallToolRequest(
          name: name,
          arguments: arguments.cast<String, Object?>(),
        ),
      );
      return _callToolResultToJson(result);
    });
  }

  Future<T> _withInitializedServer<T>(
    DartMcpStdioServerConfig config,
    Future<T> Function(mcp.ServerConnection server) callback,
  ) async {
    final process = await Process.start(
      config.command,
      config.arguments,
      workingDirectory: config.workingDirectory,
      environment: config.environment,
    );
    unawaited(process.stderr.drain<void>());

    final server = _client.connectServer(
      stdioChannel(input: process.stdout, output: process.stdin),
    );
    unawaited(server.done.then((_) => process.kill()));

    Object? failure;
    try {
      return await _initializeAndRun(server, callback);
    } catch (error, stackTrace) {
      failure = error;
      Error.throwWithStackTrace(error, stackTrace);
    } finally {
      try {
        await server.shutdown();
      } catch (error, stackTrace) {
        if (failure == null) {
          Error.throwWithStackTrace(error, stackTrace);
        }
      } finally {
        process.kill();
      }
    }
  }

  Future<T> _withInitializedChannel<T>(
    StreamChannel<String> channel,
    Future<T> Function(mcp.ServerConnection server) callback,
  ) async {
    final server = _client.connectServer(channel);
    Object? failure;
    try {
      return await _initializeAndRun(server, callback);
    } catch (error, stackTrace) {
      failure = error;
      Error.throwWithStackTrace(error, stackTrace);
    } finally {
      try {
        await server.shutdown();
      } catch (error, stackTrace) {
        if (failure == null) {
          Error.throwWithStackTrace(error, stackTrace);
        }
      }
    }
  }

  Future<T> _initializeAndRun<T>(
    mcp.ServerConnection server,
    Future<T> Function(mcp.ServerConnection server) callback,
  ) async {
    final initializeResult = await server.initialize(
      mcp.InitializeRequest(
        protocolVersion: mcp.ProtocolVersion.latestSupported,
        capabilities: _client.capabilities,
        clientInfo: _client.implementation,
      ),
    );
    if (initializeResult.capabilities.tools == null) {
      throw StateError('MCP server does not support tools');
    }
    server.notifyInitialized();
    return callback(server);
  }

  StreamChannel<String> _httpChannel(
    DartMcpHttpServerConfig config, {
    bool pooled = false,
    void Function()? onSessionExpired,
  }) {
    final controller = StreamChannelController<String>();
    String? sessionId, protocol;
    var closed = false;
    final pending = <Object, CancelToken>{};
    Map<String, String> headers() => {
      ...config.headers,
      'Accept': 'application/json, text/event-stream',
      'Content-Type': 'application/json',
      if (sessionId != null) _mcpSessionIdHeader: sessionId!,
      if (protocol != null) 'MCP-Protocol-Version': protocol!,
    };
    Options options(ResponseType type) => Options(
      responseType: type,
      followRedirects: false,
      receiveTimeout: const Duration(minutes: 3),
      sendTimeout: const Duration(seconds: 15),
      headers: headers(),
      extra: {
        'log_category': config.name == null ? 'mcp' : 'mcp:${config.name}',
        'log_secret_headers': config.headers.keys.toSet(),
      },
    );
    void receive(String value) {
      if (!closed) controller.local.sink.add(value);
    }

    controller.local.stream.listen(
      (message) async {
        final outgoing = jsonDecode(message) as Map;
        final id = outgoing['id'];
        final method = outgoing['method'];
        final cancel = CancelToken();
        if (id != null) pending[id] = cancel;
        if (method == 'notifications/cancelled') {
          final target = (outgoing['params'] as Map?)?['requestId'];
          pending[target]?.cancel('Request cancelled');
        }
        try {
          final response = await _dio.post<ResponseBody>(
            config.url,
            options: options(ResponseType.stream),
            data: message,
            cancelToken: cancel,
          );
          final sid = response.headers.value(_mcpSessionIdHeader);
          if (sid != null && sid.isNotEmpty) sessionId = sid;
          final stream = response.data?.stream;
          if (stream == null) return;
          const maxBytes = 4 * 1024 * 1024;
          var count = 0;
          final limited = stream.map((chunk) {
            count += chunk.length;
            if (count > maxBytes) {
              throw const FormatException('MCP response exceeds size limit');
            }
            return chunk;
          });
          if (response.headers
                  .value('content-type')
                  ?.startsWith('text/event-stream') ==
              true) {
            final lines = utf8.decoder
                .bind(limited)
                .transform(const LineSplitter());
            final data = <String>[];
            await for (final line in lines) {
              if (line.startsWith('data:')) {
                data.add(line.substring(5).trimLeft());
              }
              if (line.isNotEmpty || data.isEmpty) continue;
              final frame = data.join('\n');
              data.clear();
              if (frame == '[DONE]') break;
              final item = jsonDecode(frame) as Map;
              if (method == 'initialize' && item['id'] == id) {
                protocol =
                    (item['result'] as Map?)?['protocolVersion'] as String?;
              }
              receive(frame);
              if (id != null &&
                  item['id'] == id &&
                  !item.containsKey('method')) {
                break;
              }
            }
          } else {
            final text = await utf8.decoder.bind(limited).join();
            if (text.trim().isEmpty) return;
            final item = jsonDecode(text) as Map;
            if (method == 'initialize' && item['id'] == id) {
              protocol =
                  (item['result'] as Map?)?['protocolVersion'] as String?;
            }
            receive(text);
          }
        } on DioException catch (error, stack) {
          if (cancel.isCancelled || closed) return;
          if (sessionId != null && error.response?.statusCode == 404) {
            onSessionExpired?.call();
          }
          String? bodyDetail;
          final detail = error.response?.data;
          if (!pooled && detail is ResponseBody) {
            final body = detail;
            final bytes = <int>[];
            await for (final chunk in body.stream) {
              bytes.addAll(chunk.take(301 - bytes.length));
              if (bytes.length >= 301) break;
            }
            bodyDetail = utf8.decode(bytes, allowMalformed: true);
          }
          final exception = pooled
              ? DartMcpHttpException(
                  'MCP HTTP request failed (${error.response?.statusCode ?? error.type.name})',
                )
              : _httpExceptionFrom(error, bodyDetail: bodyDetail);
          final rpc = _jsonRpcErrorResponse(message, exception.message);
          if (rpc != null) {
            receive(rpc);
          } else if (!closed) {
            controller.local.sink.addError(exception, stack);
          }
        } catch (error, stack) {
          final rpc = _jsonRpcErrorResponse(message, 'Invalid MCP response');
          if (rpc != null) {
            receive(rpc);
          } else if (!closed) {
            controller.local.sink.addError(error, stack);
          }
        } finally {
          pending.remove(id);
        }
      },
      onError: controller.local.sink.addError,
      onDone: () async {
        closed = true;
        for (final token in pending.values) {
          token.cancel('MCP connection closed');
        }
        if (pooled && sessionId != null) {
          try {
            await _dio
                .delete<void>(config.url, options: options(ResponseType.plain))
                .timeout(const Duration(seconds: 3));
          } on Object {
            // Session termination is optional on the server. Local requests and
            // handles are released even when DELETE is unavailable.
          }
        }
        await controller.local.sink.close();
      },
    );
    return controller.foreign;
  }

  Map<String, dynamic> _toolToJson(mcp.Tool tool) {
    return {
      'name': tool.name,
      if (tool.title != null) 'title': tool.title,
      if (tool.description != null) 'description': tool.description,
      'inputSchema': _mapFrom(tool.inputSchema),
      if (tool.toolAnnotations != null)
        'annotations': _mapFrom(tool.toolAnnotations!),
      if (tool.outputSchema != null)
        'outputSchema': _mapFrom(tool.outputSchema!),
    };
  }

  Map<String, dynamic> _callToolResultToJson(mcp.CallToolResult result) {
    return {
      'isError': result.isError ?? false,
      'content': [
        for (final content in result.content) _contentToJson(content),
      ],
      if (result.structuredContent != null)
        'structuredContent': _mapFrom(result.structuredContent!),
    };
  }

  Map<String, dynamic> _contentToJson(mcp.Content content) {
    final raw = _mapFrom(content);
    if (content.isText) {
      return {...raw, 'text': (content as mcp.TextContent).text};
    }
    return raw;
  }

  Map<String, dynamic> _mapFrom(Object? value) {
    return Map<String, dynamic>.from(value as Map);
  }
}

class DartMcpHttpException implements Exception {
  const DartMcpHttpException(this.message);

  final String message;

  @override
  String toString() => message;
}

DartMcpHttpException _httpExceptionFrom(
  DioException error, {
  String? bodyDetail,
}) {
  final response = error.response;
  if (response == null) {
    return DartMcpHttpException(
      'MCP HTTP request failed: ${error.message ?? error.type.name}',
    );
  }

  final statusCode = response.statusCode;
  final statusMessage = response.statusMessage;
  final buffer = StringBuffer(
    'MCP endpoint returned HTTP $statusCode'
    '${statusMessage == null || statusMessage.isEmpty ? '' : ' $statusMessage'}.',
  );
  if (statusCode == 401) {
    buffer.write(
      ' Check the endpoint URL, Auth Type, and selected service account secret.',
    );
  }

  final challenge = response.headers.value('www-authenticate');
  if (challenge != null && challenge.trim().isNotEmpty) {
    buffer.write(' WWW-Authenticate: ${_truncateHttpDetail(challenge)}');
  }

  final body = bodyDetail?.trim() ?? response.data?.toString().trim();
  if (body != null && body.isNotEmpty) {
    buffer.write(' Response: ${_truncateHttpDetail(body)}');
  }

  return DartMcpHttpException(buffer.toString());
}

String _truncateHttpDetail(String value) {
  const maxLength = 300;
  final trimmed = value.trim();
  if (trimmed.length <= maxLength) return trimmed;
  return '${trimmed.substring(0, maxLength)}...';
}

String? _jsonRpcErrorResponse(String requestMessage, String message) {
  try {
    final decoded = jsonDecode(requestMessage);
    if (decoded is! Map<String, dynamic>) return null;
    final id = decoded['id'];
    if (id == null) return null;
    return jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'error': {'code': -32000, 'message': message},
    });
  } catch (_) {
    return null;
  }
}

extension ApiCaptureDio on Dio {
  /// Adds [ApiCaptureInterceptor] (generic `tool` category, overridden per
  /// request via `extra['log_category']`) unless one is already attached.
  void addApiCaptureOnce() {
    if (interceptors.any((i) => i is ApiCaptureInterceptor)) return;
    interceptors.add(ApiCaptureInterceptor(category: 'tool'));
  }
}
