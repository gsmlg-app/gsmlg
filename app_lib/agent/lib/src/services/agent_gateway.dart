import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide Column;

import '../agent/goal_coordinator.dart';
import '../agent/run_coordinator.dart';
import '../models/inference.dart';
import '../models/model_config.dart';
import 'agent_scheduler.dart';
import 'agent_artifact_store.dart' show newAgentStorageId;
import 'agent_workspace_repository.dart';
import 'invocation_journal.dart';

typedef GatewayPair = ({String id, String token});
typedef _Grant = ({AgentChannelBindingTableData binding, String version});

class GatewayProblem implements Exception {
  const GatewayProblem(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// The host owns grant selection, file resolution and the read-only run profile.
/// A remote request records an intent. Only a local confirmation applies it.
class AgentGateway {
  AgentGateway(
    this.workspaces,
    this.vault, {
    this.runs,
    this.goals,
    this.scheduler,
    this.webhook,
  });
  final AgentWorkspaceRepository workspaces;
  final VaultRepository vault;
  final RunCoordinator? runs;
  final GoalCoordinator? goals;
  final AgentScheduler? scheduler;
  final Future<void> Function(HttpRequest)? webhook;
  AppDatabase get db => workspaces.database;
  HttpServer? _server;
  InternetAddress? get address => _server?.address;
  int? get port => _server?.port;
  final _sockets = <WebSocket>{};
  int _inFlight = 0;
  final _rates = <String, ({DateTime start, int count})>{};
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
  static const _maxBody = 16 * 1024;

  // A host crash between external dispatch and its receipt is indeterminate.
  // Never replay that side effect without another local decision.
  late final _recovery =
      (db.update(
        db.agentGatewayRequestTable,
      )..where((r) => r.status.equals('applying'))).write(
        const AgentGatewayRequestTableCompanion(status: Value('unknown')),
      );

  Future<int> start({int port = 0}) async {
    await _recovery;
    if (_server != null) return _server!.port;
    if (!Platform.isLinux && !Platform.isMacOS && !Platform.isWindows) {
      throw UnsupportedError('Gateway hosting requires a desktop');
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    if (_server != null) {
      await server.close(force: true);
      return _server!.port;
    }
    _server = server;
    server.idleTimeout = const Duration(seconds: 15);
    server.listen(_serve);
    return server.port;
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    final sockets = _sockets.toList();
    _sockets.clear();
    await server?.close(force: true);
    await Future.wait([for (final socket in sockets) socket.close()]);
    _rates.clear();
  }

  Future<GatewayPair> pair(
    String agentId,
    String sessionId,
    String subject,
  ) async {
    if (subject.trim().isEmpty || subject.length > 100) {
      throw const GatewayProblem(400, 'A device label is required');
    }
    final selected = await workspaces.binding(agentId, sessionId);
    if (selected == null) {
      throw const GatewayProblem(409, 'Select a workspace first');
    }
    final id = newAgentStorageId();
    final token = base64Url
        .encode(List.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
    final ref = 'agent.gateway.$id';
    await vault.write(
      key: ref,
      value: jsonEncode({'token': token, 'grant': selected.grantVersion}),
    );
    try {
      await db
          .into(db.agentChannelBindingTable)
          .insert(
            AgentChannelBindingTableCompanion.insert(
              id: id,
              transport: 'gateway',
              subject: subject.trim(),
              agentId: agentId,
              sessionId: sessionId,
              workspaceId: Value(selected.workspaceId),
              credentialRef: ref,
            ),
          );
    } catch (_) {
      await vault.delete(key: ref);
      rethrow;
    }
    return (id: id, token: '$id.$token');
  }

  Stream<List<AgentChannelBindingTableData>> bindings(
    String agent,
    String session,
  ) =>
      (db.select(db.agentChannelBindingTable)..where(
            (r) =>
                r.transport.equals('gateway') &
                r.agentId.equals(agent) &
                r.sessionId.equals(session) &
                r.enabled.equals(true),
          ))
          .watch();

  Future<void> revoke(String id) async {
    final row = await _binding(id);
    await (db.update(db.agentChannelBindingTable)
          ..where((r) => r.id.equals(id)))
        .write(const AgentChannelBindingTableCompanion(enabled: Value(false)));
    await vault.delete(key: row.credentialRef);
  }

  Future<AgentChannelBindingTableData> _binding(String id) async {
    final row =
        await (db.select(db.agentChannelBindingTable)..where(
              (r) =>
                  r.id.equals(id) &
                  r.transport.equals('gateway') &
                  r.enabled.equals(true),
            ))
            .getSingleOrNull();
    if (row == null) {
      throw const GatewayProblem(401, 'Device access unavailable');
    }
    return row;
  }

  Future<_Grant> _grant(String id, {String? token}) async {
    final binding = await _binding(id);
    final value = await vault.read(key: binding.credentialRef);
    if (value == null) {
      throw const GatewayProblem(401, 'Device access unavailable');
    }
    final secret = jsonDecode(value) as Map;
    if (token != null && !_equal(token, secret['token'] as String)) {
      throw const GatewayProblem(401, 'Device access unavailable');
    }
    final current = await workspaces.binding(
      binding.agentId,
      binding.sessionId,
    );
    if (current == null ||
        current.workspaceId != binding.workspaceId ||
        current.grantVersion != secret['grant']) {
      throw const GatewayProblem(403, 'Workspace permission changed');
    }
    return (binding: binding, version: current.grantVersion);
  }

  static bool _equal(String a, String b) {
    final left = sha256.convert(utf8.encode(a)).bytes;
    final right = sha256.convert(utf8.encode(b)).bytes;
    var different = 0;
    for (var i = 0; i < left.length; i++) {
      different |= left[i] ^ right[i];
    }
    return different == 0;
  }

  void _rate(String key, int limit) {
    final now = DateTime.now();
    _rates.removeWhere(
      (_, window) => now.difference(window.start).inMinutes >= 1,
    );
    final window = _rates[key] ?? (start: now, count: 0);
    if (window.count >= limit) {
      throw const GatewayProblem(429, 'Request rate exceeded');
    }
    _rates[key] = (start: window.start, count: window.count + 1);
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    response.headers.set('Cache-Control', 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    if (_inFlight >= 24) {
      response.statusCode = 429;
      _json(response, {'error': 'Request capacity reached'});
      await response.close();
      return;
    }
    _inFlight++;
    try {
      final path = request.uri.pathSegments;
      if (path.isEmpty || path.first != 'v1') {
        throw const GatewayProblem(404, 'Unknown endpoint');
      }
      // Browser origins cannot access native-client credentials or WebSockets.
      if (request.headers.value('origin') != null) {
        throw const GatewayProblem(403, 'Browser origin denied');
      }
      _rate('ingress', 1200);
      if (request.method == 'POST' &&
          path.length == 4 &&
          path[1] == 'channels' &&
          path[2] == 'webhook' &&
          webhook != null) {
        await webhook!(request);
        return;
      }
      final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
      final parts = auth.startsWith('Bearer ')
          ? auth.substring(7).split('.')
          : <String>[];
      if (parts.length != 2 ||
          !_idPattern.hasMatch(parts[0]) ||
          parts[1].length != 43) {
        throw const GatewayProblem(401, 'Device credential required');
      }
      final grant = await _grant(parts[0], token: parts[1]);
      _rate(grant.binding.id, 240);
      if (path.length == 2 &&
          path[1] == 'events' &&
          request.method == 'GET' &&
          WebSocketTransformer.isUpgradeRequest(request)) {
        if (_sockets.length >= 8) {
          throw const GatewayProblem(429, 'Observer limit reached');
        }
        final cursor = int.tryParse(
          request.uri.queryParameters['after'] ?? '0',
        );
        if (cursor == null || cursor < 0) {
          throw const GatewayProblem(400, 'Invalid cursor');
        }
        final socket = await WebSocketTransformer.upgrade(
          request,
          compression: CompressionOptions.compressionOff,
          maxPayloadLength: 32,
        );
        _sockets.add(socket);
        await _observe(socket, grant, cursor);
        return;
      }
      if (request.method == 'GET' && path.length == 2 && path[1] == 'files') {
        final file = request.uri.queryParameters['path'] ?? '.';
        final kind = request.uri.queryParameters['kind'] ?? 'list';
        if (file.length > 512 || !['list', 'read'].contains(kind)) {
          throw const GatewayProblem(400, 'Invalid file request');
        }
        _json(response, await _projectRead(grant, file, list: kind == 'list'));
        return;
      }
      if (request.method == 'GET' &&
          path.length == 2 &&
          [
            'snapshot',
            'agents',
            'sessions',
            'workspaces',
            'tasks',
            'runs',
            'approvals',
            'artifacts',
            'schedules',
            'requests',
          ].contains(path[1])) {
        final state = await _snapshot(grant);
        _json(
          response,
          path[1] == 'snapshot' ? state : {path[1]: state[path[1]]},
        );
      } else if (request.method == 'GET' &&
          path.length == 3 &&
          path[1] == 'artifacts') {
        final g = grant.binding;
        final bytes = await workspaces.artifacts.open(
          id: path[2],
          agentId: g.agentId,
          sessionId: g.sessionId,
          workspaceId: g.workspaceId!,
        );
        final descriptor =
            await (db.select(db.agentArtifactTable)..where(
                  (a) =>
                      a.id.equals(path[2]) &
                      a.agentId.equals(g.agentId) &
                      a.sessionId.equals(g.sessionId) &
                      a.workspaceId.equals(g.workspaceId!),
                ))
                .getSingle();
        response.contentLength = descriptor.sizeBytes;
        response.headers.contentType = ContentType.binary;
        final timer = Stopwatch()..start();
        var checkedAt = Duration.zero;
        try {
          await for (final chunk in bytes) {
            if (timer.elapsed > const Duration(seconds: 30)) break;
            if (timer.elapsed - checkedAt > const Duration(seconds: 1)) {
              await _grant(g.id);
              checkedAt = timer.elapsed;
            }
            response.add(chunk);
            await response.flush().timeout(const Duration(seconds: 5));
          }
        } on GatewayProblem {
          // Revocation ends the transfer. Content-Length lets the client
          // detect incomplete bytes without appending an error to the file.
          return;
        }
      } else if (request.method == 'POST' &&
          path.length == 2 &&
          path[1] == 'requests') {
        final body = await _body(request);
        final result = await _record(grant, body);
        response.statusCode = result['status'] == 'pending'
            ? HttpStatus.accepted
            : HttpStatus.ok;
        _json(response, result);
      } else {
        throw const GatewayProblem(404, 'Unknown endpoint');
      }
    } on GatewayProblem catch (e) {
      response.statusCode = e.status;
      _json(response, {'error': e.message});
    } on FormatException {
      response.statusCode = 400;
      _json(response, {'error': 'Invalid request'});
    } catch (_) {
      try {
        response.statusCode = 409;
        _json(response, {'error': 'Resource unavailable or state changed'});
      } catch (_) {
        // The peer may have closed while download headers were being sent.
      }
    } finally {
      _inFlight--;
      try {
        await response.close();
      } on IOException {
        /* Disconnected observer or incomplete download. */
      }
    }
  }

  void _json(HttpResponse response, Map value) {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(value));
  }

  Future<Map<String, dynamic>> _body(HttpRequest req) async {
    if (req.contentLength > _maxBody) {
      throw const GatewayProblem(413, 'Request too large');
    }
    final bytes = <int>[];
    await for (final chunk in req.timeout(const Duration(seconds: 5))) {
      if (bytes.length + chunk.length > _maxBody) {
        throw const GatewayProblem(413, 'Request too large');
      }
      bytes.addAll(chunk);
    }
    final body = jsonDecode(utf8.decode(bytes));
    if (body is! Map<String, dynamic>) {
      throw const GatewayProblem(400, 'Expected request object');
    }
    return body;
  }

  // Event revisions are immutable. Keep the most recent 128 in the resumption
  // window. A cursor outside that window receives a fresh atomic snapshot.
  Future<List<Map<String, dynamic>>> _events(_Grant grant) async {
    final b = grant.binding;
    final rows = await db
        .customSelect(
          r'''
      SELECT e.cursor, e.revision, e.run_id, json_extract(e.event_json, '$.type') AS kind,
        CASE WHEN r.session_id=r.run_id AND substr(r.run_id, 1, length(?))=? THEN
          CASE json_extract(e.event_json, '$.type')
            WHEN 'turnCompleted' THEN substr(json_extract(e.event_json,'$.message.content'),1,2000)
            WHEN 'runCompleted' THEN substr(json_extract(e.event_json,'$.finalResponse.textOutput'),1,2000)
          END END AS answer
      FROM agent_run_event_table e JOIN agent_run_table r ON r.run_id=e.run_id
      LEFT JOIN agent_goal_table g ON g.id=r.goal_id
      WHERE r.agent_id=? AND ((r.session_id=? AND g.workspace_id=?) OR
        (r.session_id=r.run_id AND substr(r.run_id,1,length(?))=?))
      ORDER BY e.cursor DESC LIMIT 128
    ''',
          variables: [
            Variable.withString('gateway:${b.id}:'),
            Variable.withString('gateway:${b.id}:'),
            Variable.withString(b.agentId),
            Variable.withString(b.sessionId),
            Variable.withString(b.workspaceId!),
            Variable.withString('gateway:${b.id}:'),
            Variable.withString('gateway:${b.id}:'),
          ],
        )
        .get();
    return [for (final row in rows.reversed) row.data];
  }

  Future<Map<String, dynamic>> _snapshot(_Grant grant) =>
      db.transaction(() async {
        final b = grant.binding;
        final tasks =
            await (db.select(db.agentGoalTable)
                  ..where(
                    (t) =>
                        t.agentId.equals(b.agentId) &
                        t.sessionId.equals(b.sessionId) &
                        t.workspaceId.equals(b.workspaceId!),
                  )
                  ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
                  ..limit(100))
                .get();
        final prefix = 'gateway:${b.id}:';
        final runs =
            await (db.select(db.agentRunTable)
                  ..where(
                    (r) =>
                        r.agentId.equals(b.agentId) &
                        ((r.sessionId.equals(b.sessionId) &
                                r.goalId.isIn(tasks.map((t) => t.id))) |
                            (r.sessionId.equalsExp(r.runId) &
                                r.runId.like('$prefix%'))),
                  )
                  ..orderBy([(r) => OrderingTerm.desc(r.sequence)])
                  ..limit(100))
                .get();
        final approvals =
            await (db.select(db.agentApprovalTable)
                  ..where(
                    (a) =>
                        a.runId.isIn(runs.map((r) => r.runId)) &
                        a.status.equals('pending'),
                  )
                  ..limit(100))
                .get();
        final schedules =
            await (db.select(db.agentScheduleTable)
                  ..where(
                    (s) =>
                        s.agentId.equals(b.agentId) &
                        s.workspaceId.equals(b.workspaceId!),
                  )
                  ..limit(100))
                .get();
        final artifacts =
            await (db.select(db.agentArtifactTable)
                  ..where(
                    (a) =>
                        a.agentId.equals(b.agentId) &
                        a.sessionId.equals(b.sessionId) &
                        a.workspaceId.equals(b.workspaceId!),
                  )
                  ..orderBy([(a) => OrderingTerm.desc(a.createdAt)])
                  ..limit(100))
                .get();
        final requests =
            await (db.select(db.agentGatewayRequestTable)
                  ..where((r) => r.bindingId.equals(b.id))
                  ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])
                  ..limit(100))
                .get();
        final events = await _events(grant);
        final runById = {for (final run in runs) run.runId: run};
        return {
          'version': 1,
          'subject': b.subject,
          'agents': [b.agentId],
          'sessions': [b.sessionId],
          'workspaces': [b.workspaceId],
          'tasks': [
            for (final t in tasks)
              {
                'id': t.id,
                'status': t.status,
                'revision': t.revision,
                'readOnlyControls':
                    _delegatedGoal(grant, t) &&
                    (t.activeRunId == null ||
                        _delegatedRun(runById[t.activeRunId], t)),
                'steerable': t.activeRunId != null,
              },
          ],
          'runs': [
            for (final r in runs)
              {'id': r.runId, 'status': r.status, 'revision': r.revision},
          ],
          'approvals': [
            for (final a in approvals)
              {'id': a.id, 'runId': a.runId, 'status': a.status},
          ],
          'artifacts': [
            for (final a in artifacts)
              {
                'id': a.id,
                'name': a.name,
                'size': a.sizeBytes,
                'mediaType': a.mediaType,
              },
          ],
          'schedules': [
            for (final s in schedules)
              if ((jsonDecode(s.configJson) as Map)['session'] == b.sessionId)
                {
                  'id': s.id,
                  'enabled': s.enabled,
                  'manageable':
                      s.id.startsWith('gateway:${b.id}:') &&
                      (jsonDecode(s.configJson) as Map)['localModelOnly'] ==
                          true &&
                      s.nextAt != null,
                },
          ],
          'requests': [
            for (final r in requests)
              {
                'id': r.id,
                'status': r.status,
                if (r.resultJson != null) 'result': jsonDecode(r.resultJson!),
              },
          ],
          'events': events,
          'cursor': events.isEmpty ? 0 : events.last['cursor'],
        };
      });

  // At most one unacknowledged frame per observer. Network backpressure never
  // enters a worker/event commit, and idle peers are reauthorized periodically.
  Future<void> _observe(WebSocket socket, _Grant first, int cursor) async {
    final input = StreamIterator(socket);
    try {
      var grant = first;
      while (_server != null && socket.readyState == WebSocket.open) {
        grant = await _grant(first.binding.id);
        final state = await _snapshot(grant);
        final events = (state['events'] as List).cast<Map>();
        final latest = state['cursor'] as int;
        final reset =
            cursor > latest ||
            cursor > 0 && !events.any((e) => e['cursor'] == cursor);
        final batch = [
          for (final e in events)
            if ((e['cursor'] as int) > cursor) e,
        ];
        final packet = {
          'type': reset ? 'reset' : 'update',
          'state': {...state, 'events': reset ? events : batch},
        };
        socket.add(jsonEncode(packet));
        if (!await input.moveNext().timeout(const Duration(seconds: 12))) break;
        final ack = input.current;
        if (ack is! String || ack.length > 32 || ack != 'ack:$latest') break;
        cursor = latest;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } catch (_) {
      // A disconnected or expired observer never changes the host's task state.
    } finally {
      _sockets.remove(socket);
      await input.cancel();
      await socket.close();
    }
  }

  static const _existingGoalControls = {
    'goalResume': 'resume',
    'goalQueue': 'queue',
    'goalSteer': 'steer',
  };

  Map? _storedProfile(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded : null;
    } on FormatException {
      // Legacy or unreadable profiles can still be inspected on the host.
      return null;
    }
  }

  bool _localModel(Object? profile) =>
      profile is Map &&
      profile['inferenceMode'] == 'local' &&
      profile['allowFallbackToCloud'] == false &&
      (profile['fallbackTargets'] == null ||
          profile['fallbackTargets'] is List &&
              (profile['fallbackTargets'] as List).isEmpty);

  bool _delegatedRun(AgentRunTableData? row, AgentGoalTableData goal) {
    if (row == null ||
        row.goalId != goal.id ||
        row.sessionId != goal.sessionId ||
        row.agentId != goal.agentId) {
      return false;
    }
    final request = _storedProfile(row.requestJson);
    if (request == null) return false;
    final children = request['allowedChildAgents'];
    return request['goalId'] == goal.id &&
        request['agentId'] == goal.agentId &&
        request['sessionId'] == goal.sessionId &&
        request['parentRunId'] == null &&
        request['instanceId'] == null &&
        request['skillId'] == null &&
        (children == null || children is List && children.isEmpty) &&
        request['allowedTools'] is List &&
        (request['allowedTools'] as List).isEmpty &&
        _localModel(request['modelConfig']);
  }

  bool _delegatedGoal(_Grant grant, AgentGoalTableData goal) {
    if (goal.agentId != grant.binding.agentId ||
        goal.sessionId != grant.binding.sessionId ||
        goal.workspaceId != grant.binding.workspaceId ||
        ['completed', 'cancelled'].contains(goal.status)) {
      return false;
    }
    final bounds = _storedProfile(goal.contractJson)?['boundaries'];
    return bounds is Map &&
        bounds['workspaceId'] == goal.workspaceId &&
        bounds['grantVersion'] == grant.version &&
        bounds['hostId'] == AgentWorkspaceRepository.localHost &&
        bounds['allowedTools'] is List &&
        (bounds['allowedTools'] as List).isEmpty &&
        bounds['allowedChildAgents'] is List &&
        (bounds['allowedChildAgents'] as List).isEmpty &&
        _localModel(_storedProfile(goal.modelConfigJson));
  }

  Future<Map<String, dynamic>> _existingGoalRequest(
    _Grant grant,
    Map<String, dynamic> data,
    String id,
    String payload,
    String hash,
    String kind,
  ) async {
    final coordinator = goals;
    final target = data['target'];
    final revision = data['revision'];
    final fields = {
      'id',
      'kind',
      'target',
      'revision',
      if (kind != 'resume') 'prompt',
    };
    if (coordinator == null ||
        target is! String ||
        revision is! int ||
        revision < 0 ||
        data.keys.any((key) => !fields.contains(key)) ||
        kind != 'resume' && (data['prompt'] as String? ?? '').trim().isEmpty) {
      throw const GatewayProblem(400, 'Invalid goal command');
    }

    // Validate the grant and write the receipt inside the same transaction as
    // the durable goal command. Wake the goal only after that transaction ends.
    await coordinator.command(
      id: target,
      commandId: 'device-goal:$id',
      caller: grant.binding.id,
      kind: kind,
      expectedRevision: revision,
      message: data['prompt'] as String? ?? '',
      authorize: (goal) async {
        final current = await _grant(grant.binding.id);
        if (!_delegatedGoal(current, goal) ||
            kind == 'steer' && goal.activeRunId == null) {
          throw const GatewayProblem(403, 'Goal requires local control');
        }
        if (goal.activeRunId case final active?) {
          final row =
              await (db.select(db.agentRunTable)..where(
                    (r) =>
                        r.runId.equals(active) &
                        r.goalId.equals(goal.id) &
                        r.agentId.equals(goal.agentId) &
                        r.sessionId.equals(goal.sessionId),
                  ))
                  .getSingleOrNull();
          if (!_delegatedRun(row, goal)) {
            throw const GatewayProblem(
              403,
              'Active run requires local control',
            );
          }
        }
        await db
            .into(db.agentGatewayRequestTable)
            .insert(
              AgentGatewayRequestTableCompanion.insert(
                id: id,
                bindingId: grant.binding.id,
                requestHash: hash,
                payloadJson: payload,
                status: 'applied',
              ),
            );
      },
    );
    final receipt = await (db.select(
      db.agentGatewayRequestTable,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (receipt?.requestHash != hash) {
      throw const GatewayProblem(409, 'Request identifier already used');
    }
    return {'id': id, 'status': 'applied'};
  }

  Future<Map<String, dynamic>> _record(
    _Grant grant,
    Map<String, dynamic> data,
  ) async {
    final requestId = data['id'];
    final kind = data['kind'];
    if (requestId is! String ||
        !_idPattern.hasMatch(requestId) ||
        !{
          ..._existingGoalControls.keys,
          'scheduleCreate',
          'scheduleEnable',
          'scheduleDisable',
          'scheduleArchive',
          'resume',
          'start',
          'queue',
          'steer',
          'stop',
          'pause',
          'interrupt',
          'cancel',
          'approveRead',
          'deny',
          'list',
          'read',
        }.contains(kind)) {
      throw const GatewayProblem(400, 'Unsupported request');
    }
    const keys = {
      'id',
      'kind',
      'target',
      'prompt',
      'path',
      'revision',
      'cron',
      'zone',
      'first',
    };
    if (data.keys.any((k) => !keys.contains(k))) {
      throw const GatewayProblem(400, 'Unexpected request field');
    }
    for (final key in ['target', 'path', 'prompt', 'first', 'cron', 'zone']) {
      final value = data[key];
      if (value != null &&
          (value is! String || value.length > (key == 'prompt' ? 4000 : 512))) {
        throw const GatewayProblem(400, 'Invalid text field');
      }
    }
    if (['start', 'queue', 'steer', 'scheduleCreate'].contains(kind) &&
        (data['prompt'] as String? ?? '').trim().isEmpty) {
      throw const GatewayProblem(400, 'Expected a document question');
    }
    if (['pause', 'interrupt', 'cancel'].contains(kind) &&
        data['revision'] is! int) {
      throw const GatewayProblem(400, 'Expected a task revision');
    }
    final id = '${grant.binding.id}:$requestId';
    final payload = jsonEncode({
      for (final key in keys)
        if (data.containsKey(key)) key: data[key],
    });
    final hash = sha256.convert(utf8.encode(payload)).toString();
    if (_existingGoalControls[kind] case final control?) {
      return _existingGoalRequest(grant, data, id, payload, hash, control);
    }
    return db.transaction(() async {
      final old = await (db.select(
        db.agentGatewayRequestTable,
      )..where((r) => r.id.equals(id))).getSingleOrNull();
      if (old != null) {
        if (old.requestHash != hash) {
          throw const GatewayProblem(409, 'Request identifier already used');
        }
        return {'id': id, 'status': old.status};
      }
      await (db.update(db.agentGatewayRequestTable)..where(
            (r) =>
                r.bindingId.equals(grant.binding.id) &
                r.status.equals('pending') &
                r.createdAt.isSmallerThanValue(
                  DateTime.now().subtract(const Duration(minutes: 15)),
                ),
          ))
          .write(
            const AgentGatewayRequestTableCompanion(status: Value('expired')),
          );
      final pending =
          await (db.select(db.agentGatewayRequestTable)
                ..where(
                  (r) =>
                      r.bindingId.equals(grant.binding.id) &
                      r.status.equals('pending'),
                )
                ..limit(16))
              .get();
      if (pending.length >= 16) {
        throw const GatewayProblem(429, 'Too many pending requests');
      }
      var review = payload;
      if (kind == 'approveRead' || kind == 'deny') {
        final op = await _approvalInvocation(
          grant,
          data['target'] as String? ?? '',
          kind as String,
        );
        final arguments = jsonDecode(op.arguments);
        review = jsonEncode({
          ...jsonDecode(payload) as Map,
          'tool': op.toolName,
          'targetHash': op.targetHash,
          if ([
                'list_files',
                'read_file',
                'search_files',
              ].contains(op.toolName) &&
              arguments is Map &&
              arguments['path'] is String)
            'projectPath': arguments['path'],
        });
      }
      await db
          .into(db.agentGatewayRequestTable)
          .insert(
            AgentGatewayRequestTableCompanion.insert(
              id: id,
              bindingId: grant.binding.id,
              requestHash: hash,
              payloadJson: review,
              status: 'pending',
            ),
          );
      return {'id': id, 'status': 'pending'};
    });
  }

  Stream<List<AgentGatewayRequestTableData>> pending(String bindingId) =>
      (db.select(db.agentGatewayRequestTable)
            ..where(
              (r) => r.bindingId.equals(bindingId) & r.status.equals('pending'),
            )
            ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
          .watch();

  Future<void> decide(
    String bindingId,
    String id, {
    required bool allow,
    ModelConfig? model,
  }) async {
    final grant = await _grant(bindingId);
    final row = await db.transaction(() async {
      final request =
          await (db.select(db.agentGatewayRequestTable)
                ..where((r) => r.bindingId.equals(bindingId) & r.id.equals(id)))
              .getSingle();
      if (request.status != 'pending') {
        throw const GatewayProblem(409, 'Request already processed');
      }
      final expired =
          DateTime.now().difference(request.createdAt) >
          const Duration(minutes: 15);
      await (db.update(
        db.agentGatewayRequestTable,
      )..where((r) => r.id.equals(id))).write(
        AgentGatewayRequestTableCompanion(
          status: Value(
            expired
                ? 'expired'
                : allow
                ? 'applying'
                : 'denied',
          ),
        ),
      );
      return allow && !expired ? request : null;
    });
    if (row == null) return;
    try {
      final result = await _apply(grant, row, model);
      await (db.update(
        db.agentGatewayRequestTable,
      )..where((r) => r.id.equals(id))).write(
        AgentGatewayRequestTableCompanion(
          status: const Value('applied'),
          resultJson: Value(jsonEncode(result)),
        ),
      );
    } catch (_) {
      await (db.update(
        db.agentGatewayRequestTable,
      )..where((r) => r.id.equals(id))).write(
        const AgentGatewayRequestTableCompanion(status: Value('failed')),
      );
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _projectRead(
    _Grant grant,
    String path, {
    required bool list,
  }) async {
    final b = grant.binding;
    await _grant(b.id);
    final row = await workspaces.current(b.agentId, b.sessionId);
    if (row == null || row.id != b.workspaceId) {
      throw const GatewayProblem(403, 'Workspace permission changed');
    }
    final workspace = await workspaces.openWorkspace(row);
    final result = list
        ? await workspace.list(path, limit: 50)
        : await workspace.read(path, lines: 100);
    await _grant(b.id);
    return result;
  }

  Future<AgentInvocationTableData> _approvalInvocation(
    _Grant grant,
    String target,
    String kind,
  ) async {
    final b = grant.binding;
    final ownPrefix = 'gateway:${b.id}:';
    final approval =
        await (db.select(db.agentApprovalTable)..where(
              (a) => a.id.equals(target) & a.sessionId.equals(b.sessionId),
            ))
            .getSingleOrNull();
    if (approval == null) {
      throw const GatewayProblem(404, 'Approval unavailable');
    }
    final run =
        await (db.select(db.agentRunTable)..where(
              (r) =>
                  r.runId.equals(approval.runId) &
                  r.sessionId.equals(b.sessionId) &
                  r.agentId.equals(b.agentId),
            ))
            .getSingleOrNull();
    final scope = run?.goalId == null ? null : await goals?.get(run!.goalId!);
    if (run == null ||
        (!run.runId.startsWith(ownPrefix) &&
            scope?.workspaceId != b.workspaceId)) {
      throw const GatewayProblem(403, 'Approval scope unavailable');
    }
    final invocation =
        await (db.select(db.agentInvocationTable)..where(
              (i) =>
                  i.runId.equals(run.runId) &
                  i.invocationId.equals(approval.invocationId) &
                  i.targetHash.equals(approval.targetHash),
            ))
            .getSingleOrNull();
    if (invocation == null ||
        kind == 'approveRead' &&
            ![
              'read_file',
              'list_files',
              'search_files',
            ].contains(invocation.toolName)) {
      throw const GatewayProblem(
        403,
        'Approval requires the local tool inspector',
      );
    }
    return invocation;
  }

  Future<Map<String, dynamic>> _apply(
    _Grant g,
    AgentGatewayRequestTableData req,
    ModelConfig? model,
  ) async {
    final args = jsonDecode(req.payloadJson) as Map;
    final b = g.binding;
    final kind = args['kind'] as String;
    final target = args['target'] as String? ?? '';
    final path = args['path'] as String? ?? '.';
    Future<void> authorized() async {
      await _grant(b.id);
    }

    if (kind == 'read' || kind == 'list') {
      final result = await _projectRead(g, path, list: kind == 'list');
      if (kind == 'list') {
        return {'entries': result['entries'], 'truncated': result['truncated']};
      }
      final content = result['content'] as String?;
      if (content == null) {
        throw const GatewayProblem(409, 'Choose a text document');
      }
      return {
        'content': content.substring(0, min(content.length, 8000)),
        'truncated': result['truncated'] == true || content.length > 8000,
      };
    }
    if (kind.startsWith('schedule')) {
      final service = scheduler;
      if (service == null) {
        throw const GatewayProblem(503, 'Scheduler unavailable');
      }
      await authorized();
      return db.transaction(() async {
        // Hold the database transaction while checking the pin and changing
        // schedule configuration. A concurrent edit cannot expand the grant.
        final grant = await workspaces.binding(b.agentId, b.sessionId);
        if (grant?.grantVersion != g.version) {
          throw const GatewayProblem(403, 'Workspace permission changed');
        }
        if (kind == 'scheduleCreate') {
          final first = DateTime.tryParse(
            args['first'] as String? ?? '',
          )?.toUtc();
          if (first == null || !first.isAfter(DateTime.now().toUtc())) {
            throw const GatewayProblem(400, 'Choose a future schedule time');
          }
          final id = 'gateway:${req.id}';
          await service.configure(
            id: id,
            agentId: b.agentId,
            prompt: args['prompt'] as String,
            zone: args['zone'] as String? ?? 'UTC',
            first: first,
            cron: args['cron'] as String?,
            boundSession: b.sessionId,
            localModelOnly: true,
            catchUp: false,
          );
          return {'scheduleId': id};
        }
        final row =
            await (db.select(db.agentScheduleTable)..where(
                  (s) =>
                      s.id.equals(target) &
                      s.agentId.equals(b.agentId) &
                      s.workspaceId.equals(b.workspaceId!),
                ))
                .getSingleOrNull();
        final config = row == null ? null : jsonDecode(row.configJson) as Map;
        if (!target.startsWith('gateway:${b.id}:') ||
            config?['localModelOnly'] != true ||
            config?['session'] != b.sessionId ||
            config?['grant'] != g.version) {
          throw const GatewayProblem(403, 'Schedule scope unavailable');
        }
        if (kind == 'scheduleArchive') {
          await service.archive(target);
        } else {
          if (row!.nextAt == null) {
            throw const GatewayProblem(409, 'Schedule has ended');
          }
          await service.toggle(target, kind == 'scheduleEnable');
        }
        return {'scheduleId': target};
      });
    }
    final ownPrefix = 'gateway:${b.id}:';
    if (['start', 'queue', 'steer', 'stop', 'resume'].contains(kind)) {
      if (runs == null) {
        throw const GatewayProblem(503, 'Host model service unavailable');
      }
      if (kind == 'stop' || kind == 'steer') {
        final old =
            await (db.select(db.agentRunTable)..where(
                  (r) =>
                      r.runId.equals(target) &
                      r.agentId.equals(b.agentId) &
                      r.sessionId.equals(target),
                ))
                .getSingleOrNull();
        if (!target.startsWith(ownPrefix) ||
            old == null ||
            !['queued', 'active'].contains(old.status)) {
          throw const GatewayProblem(409, 'Read task unavailable');
        }
      }
      if (kind == 'stop') {
        await runs!.stop(target);
        return {'runId': target};
      }
      if (model == null || model.inferenceMode != ChatInferenceMode.local) {
        throw const GatewayProblem(409, 'Select a local model');
      }
      Map intent = args;
      if (kind == 'resume') {
        if (!target.startsWith(ownPrefix)) {
          throw const GatewayProblem(403, 'Read task scope unavailable');
        }
        final original =
            await (db.select(db.agentGatewayRequestTable)..where(
                  (r) =>
                      r.bindingId.equals(b.id) &
                      r.id.equals(target.substring('gateway:'.length)) &
                      r.status.equals('applied'),
                ))
                .getSingleOrNull();
        final run =
            await (db.select(db.agentRunTable)..where(
                  (r) =>
                      r.runId.equals(target) &
                      r.sessionId.equals(target) &
                      r.agentId.equals(b.agentId),
                ))
                .getSingleOrNull();
        if (original == null ||
            run == null ||
            !['cancelled', 'failed'].contains(run.status)) {
          throw const GatewayProblem(409, 'Read task cannot resume');
        }
        intent = jsonDecode(original.payloadJson) as Map;
        // Only immutable original instructions may be resumed.
        if (!['start', 'queue', 'steer'].contains(intent['kind'])) {
          throw const GatewayProblem(409, 'Original read task unavailable');
        }
      }
      String? excerpt;
      if (intent['path'] != null) {
        final content =
            (await _projectRead(
                  g,
                  intent['path'] as String,
                  list: false,
                ))['content']
                as String?;
        if (content == null) {
          throw const GatewayProblem(409, 'Choose a text document');
        }
        excerpt = content.substring(0, min(content.length, 8000));
      }
      await authorized();
      if (kind == 'steer') await runs!.stop(target);
      final runId = 'gateway:${req.id}';
      // Read the selected source only at approval. No host tools, fallback
      // provider, external model or free-form action can run in this profile.
      await runs!.submit(
        runId: runId,
        agentId: b.agentId,
        sessionId: runId,
        internalOwner: b.sessionId,
        modelConfig: model.copyWith(
          acceptsTools: false,
          allowFallbackToCloud: false,
          fallbackTargets: const [],
        ),
        maxTurns: 1,
        allowedTools: const {},
        historyMessages: const [],
        userPrompt: [intent['prompt'] as String, ?excerpt].join('\n\n'),
      );
      return {'runId': runId};
    }
    if (['pause', 'interrupt', 'cancel'].contains(kind)) {
      final goal = await goals?.get(target);
      if (goal == null ||
          goal.sessionId != b.sessionId ||
          goal.agentId != b.agentId ||
          goal.workspaceId != b.workspaceId ||
          goal.revision != args['revision']) {
        throw const GatewayProblem(409, 'Task state changed');
      }
      await authorized();
      final status = await goals!.command(
        id: target,
        commandId: 'gateway:${req.id}',
        kind: kind,
        caller: b.id,
        expectedRevision: args['revision'] as int,
      );
      return {'status': status};
    }
    final invocation = await _approvalInvocation(g, target, kind);
    if (args['targetHash'] != invocation.targetHash) {
      throw const GatewayProblem(409, 'Approval target changed');
    }
    await authorized();
    final applied = await InvocationJournal(
      db,
    ).resolve(target, sessionId: b.sessionId, allow: kind == 'approveRead');
    if (!applied) throw const GatewayProblem(409, 'Approval expired');
    return {'resolved': true};
  }
}
