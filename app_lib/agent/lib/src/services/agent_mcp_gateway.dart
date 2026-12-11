import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'dart_mcp_tool_client.dart';
import 'secret_reader.dart';

String _identifier(String s) {
  final value = s
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '_')
      .replaceAll(RegExp('^_|_\$'), '');
  return value.isEmpty ? 'tool' : value;
}

/// The run owns the discovered schemas and source identities. The host separately
/// owns credentials, dispatch authorization and the shared transport.
class AgentMcpCatalog {
  final definitions = <Map<String, dynamic>>[];
  final unavailable = <String>[];
  final _routes = <String, _McpRoute>{};
}

class _McpRoute {
  _McpRoute(this.source, this.tool, this.key);
  final String source;
  final String tool;
  final String key;
}

class AgentMcpGateway {
  AgentMcpGateway(this.secrets, {McpConnectionPool? pool})
    : pool =
          pool ??
          McpConnectionPool(requestTimeout: const Duration(seconds: 20));
  final SecretReader secrets;
  final McpConnectionPool pool;

  static List<Map<String, dynamic>> configured(
    List<String> profiles,
    List<Map<String, dynamic>> plugins,
  ) {
    final servers = <Map<String, dynamic>>[];
    for (final encoded in profiles) {
      try {
        final value = jsonDecode(encoded) as Map<String, dynamic>;
        if (value['enabled'] == false ||
            value['id'] is! String ||
            (value['tools'] as List? ?? []).isEmpty) {
          continue;
        }
        servers.add({
          ...value,
          'source': 'profile:${value['id']}',
          'namespace': value['id'],
          'type': value['transport'] ?? 'http',
        });
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    for (final plugin in plugins) {
      final source = plugin['source'] as String;
      servers.add({
        ...plugin,
        'source': '$source/${plugin['name']}',
        'namespace':
            '${source.substring(0, source.lastIndexOf('@'))}_${plugin['name']}',
      });
    }
    return servers;
  }

  Future<McpConnectionTarget> _resolve(
    String scope,
    Map<String, dynamic> server,
  ) async {
    final headers = <String, String>{};
    final environment = Map<String, String>.from(server['env'] as Map? ?? {});
    Future<String> secret(String ref) async {
      final value = await secrets.read(ref);
      if (value == null || value.isEmpty) {
        throw StateError('MCP credential unavailable');
      }
      return value;
    }

    for (final entry in (server['headerRefs'] as Map? ?? {}).entries) {
      headers[entry.key as String] = await secret(entry.value as String);
    }
    for (final entry in (server['envRefs'] as Map? ?? {}).entries) {
      environment[entry.key as String] = await secret(entry.value as String);
    }
    if (server['accountId'] case final accountId?) {
      final value = await secret('service_account_$accountId');
      switch (server['authType']) {
        case 'xApiKey':
          headers['x-api-key'] = value;
        case 'customHeader':
          final key = server['authHeaderName'] as String?;
          if (key == null || key.isEmpty) {
            throw StateError('Missing MCP header name');
          }
          headers[key] = value;
        default:
          headers['Authorization'] = 'Bearer $value';
      }
    }
    final revision = sha256.convert(utf8.encode(jsonEncode(server))).toString();
    if (server['type'] == 'http' ||
        server['type'] == 'streamableHttp' ||
        server['type'] == 'streamable-http') {
      return McpConnectionTarget(
        scope: scope,
        configurationRevision: revision,
        http: DartMcpHttpServerConfig(
          url: server['url'] as String,
          name: server['name'] as String?,
          headers: headers,
        ),
      );
    }
    if (server['type'] != 'stdio') {
      throw StateError('Unsupported MCP transport');
    }
    return McpConnectionTarget(
      scope: scope,
      configurationRevision: revision,
      stdio: DartMcpStdioServerConfig(
        command: server['command'] as String,
        arguments: (server['args'] as List? ?? []).cast<String>(),
        environment: environment,
        workingDirectory: server['cwd'] as String?,
      ),
    );
  }

  Future<AgentMcpCatalog> discover(
    String scope,
    List<Map<String, dynamic>> servers, {
    Set<String>? allowedTools,
    CancelToken? cancelToken,
  }) async {
    final catalog = AgentMcpCatalog();
    final ambiguous = <String>{};
    for (final server in servers.take(64)) {
      final source = server['source'] as String;
      final prefix = 'mcp_${_identifier(server['namespace'] as String)}_';
      if (allowedTools != null &&
          !allowedTools.any((name) => name.startsWith(prefix))) {
        continue;
      }
      try {
        final target = await _resolve(scope, server);
        final tools = await pool.list(target, cancelToken: cancelToken);
        final selected = (server['tools'] as List?)
            ?.whereType<Map>()
            .map((t) => t['name'])
            .toSet();
        for (final tool in tools) {
          final name = tool['name'] as String;
          if (selected != null && !selected.contains(name)) continue;
          final chatName = '$prefix${_identifier(name)}';
          if (allowedTools != null && !allowedTools.contains(chatName)) {
            continue;
          }
          if (chatName.length > 64 || ambiguous.contains(chatName)) continue;
          if (catalog._routes.containsKey(chatName)) {
            ambiguous.add(chatName);
            catalog._routes.remove(chatName);
            catalog.definitions.removeWhere((d) => d['name'] == chatName);
            continue;
          }
          catalog._routes[chatName] = _McpRoute(source, name, target.key);
          catalog.definitions.add({
            ...tool,
            'name': chatName,
            'description':
                '${server['name'] ?? source}: ${tool['description'] ?? name}',
          });
        }
      } catch (_) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('MCP discovery cancelled');
        }
        // Avoid surfacing endpoint-controlled error payloads or credentials.
        catalog.unavailable.add(source);
      }
    }
    return catalog;
  }

  Future<Map<String, dynamic>> call(
    AgentMcpCatalog catalog,
    String scope,
    List<Map<String, dynamic>> servers,
    String tool,
    Map<String, dynamic> arguments, {
    required Future<void> Function() authorize,
    required CancelToken cancelToken,
  }) async {
    final route = catalog._routes[tool];
    if (route == null) throw StateError('Tool is outside this run catalog');
    final matches = servers.where((s) => s['source'] == route.source);
    if (matches.length != 1) throw StateError('MCP configuration changed');
    final server = matches.single;
    final target = await _resolve(scope, server);
    if (target.key != route.key) {
      throw StateError('MCP configuration or credentials changed');
    }
    await authorize();
    if (cancelToken.isCancelled) throw StateError('MCP request cancelled');
    final response = await pool.call(
      target,
      route.tool,
      arguments,
      cancelToken: cancelToken,
    );
    return {
      'server': server['name'],
      'tool': route.tool,
      'response': response,
      if (response['isError'] == true) 'error': 'MCP tool reported an error',
    };
  }
}
