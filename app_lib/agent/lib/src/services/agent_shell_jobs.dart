import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_database/app_database.dart';
import 'package:drift/drift.dart' hide Column;

import '../agent/shell_service.dart';
import 'agent_artifact_store.dart' show newAgentStorageId;
import 'agent_workspace_repository.dart';

class AgentShellJobs {
  AgentShellJobs(this.workspaces);

  final AgentWorkspaceRepository workspaces;
  AppDatabase get _db => workspaces.database;
  final _live = <String, ShellSession>{};
  final _finishing = <String, Future<void>>{};
  final _starting =
      <
        (String, String),
        ({String signature, Future<Map<String, dynamic>> result})
      >{};
  bool _closing = false;
  late final Future<void> _recovered = _recover();
  static const maxLogBytes = 32 * 1024 * 1024;

  Future<void> recover() => _recovered;

  Future<void> _recover() async {
    await (_db.update(
      _db.agentShellJobTable,
    )..where((t) => t.status.isIn(['starting', 'running', 'stopping']))).write(
      AgentShellJobTableCompanion(
        status: const Value('unknown'),
        failure: const Value(
          'Host process exited before completion was recorded',
        ),
        finishedAt: Value(DateTime.now()),
      ),
    );
  }

  static bool handles(String name, Map<String, dynamic> args) =>
      name == 'exec_command' && (args['lifetime'] ?? 'run') != 'run' ||
      [
            'write_stdin',
            'read_process_output',
            'terminate_session',
          ].contains(name) &&
          (args['sessionId'] as String? ?? '').startsWith('job_');

  Future<void> _validateRun(
    String runId,
    String agentId,
    String sessionId,
    String workspaceId,
    String grantVersion,
  ) async {
    final run = await (_db.select(
      _db.agentRunTable,
    )..where((r) => r.runId.equals(runId))).getSingleOrNull();
    if (run == null ||
        run.agentId != agentId ||
        run.sessionId != sessionId ||
        run.status != 'active' ||
        run.stopRequested ||
        _closing) {
      throw StateError('Shell operation has no active owner');
    }
    final grant = await workspaces.binding(agentId, sessionId);
    if (grant == null ||
        grant.workspaceId != workspaceId ||
        grant.grantVersion != grantVersion) {
      throw StateError('Shell workspace grant changed');
    }
  }

  Future<AgentGoalTableData?> _goal(
    String runId,
    String agentId,
    String sessionId,
  ) async {
    final goal =
        await (_db.select(_db.agentGoalTable)..where(
              (g) =>
                  g.activeRunId.equals(runId) &
                  g.agentId.equals(agentId) &
                  g.sessionId.equals(sessionId),
            ))
            .getSingleOrNull();
    return goal?.status == 'active' ? goal : null;
  }

  Future<Map<String, dynamic>> execute({
    required String agentId,
    required String sessionId,
    required String runId,
    required String invocationId,
    required String workspaceId,
    required String grantVersion,
    required String name,
    required Map<String, dynamic> arguments,
    required void Function() checkPort,
  }) async {
    await _recovered;
    Future<void> checkGrant() async {
      await _validateRun(runId, agentId, sessionId, workspaceId, grantVersion);
      checkPort();
    }

    await checkGrant();
    final goal = await _goal(runId, agentId, sessionId);
    if (name == 'exec_command') {
      final lifetime = arguments['lifetime'];
      if (lifetime != 'task' && lifetime != 'session') {
        throw ArgumentError('Unsupported job lifetime');
      }
      final binding = await workspaces.binding(agentId, sessionId);
      if (lifetime == 'task' && goal == null ||
          lifetime == 'session' && binding?.retainSessionJobs != true) {
        throw StateError('The requested job lifetime has not been granted');
      }
      if ((arguments['host'] ?? 'local') != 'local' ||
          Platform.isAndroid ||
          Platform.isIOS ||
          arguments['pty'] == true) {
        throw UnsupportedError('Retained jobs require a local desktop process');
      }
      final ws = await workspaces.current(agentId, sessionId);
      if (ws == null || ws.id != workspaceId) {
        throw StateError('Workspace unavailable');
      }
      final service = await workspaces.openWorkspace(ws);
      final cwd = await service.resolve(
        arguments['workingDirectory'] as String? ?? '.',
      );
      if (!await Directory(cwd).exists()) {
        throw FileSystemException('Invalid job working directory', cwd);
      }
      final token = (runId, invocationId);
      final signature = jsonEncode([
        arguments['command'],
        arguments['args'],
        arguments['timeout'],
        cwd,
        lifetime,
        grantVersion,
      ]);
      final entry = _starting.putIfAbsent(
        token,
        () => (
          signature: signature,
          result: _start(
            agentId: agentId,
            sessionId: sessionId,
            runId: runId,
            workspaceId: workspaceId,
            invocationId: invocationId,
            grantVersion: grantVersion,
            goalId: lifetime == 'task' ? goal!.id : null,
            lifetime: lifetime as String,
            cwd: cwd,
            arguments: arguments,
            checkGrant: checkGrant,
          ),
        ),
      );
      if (entry.signature != signature) {
        throw StateError('Job invocation conflicts with an in-flight request');
      }
      try {
        return await entry.result;
      } finally {
        if (identical(_starting[token]?.result, entry.result)) {
          _starting.remove(token);
        }
      }
    }
    final job = await _authorized(
      arguments['sessionId'] as String,
      agentId,
      sessionId,
      workspaceId,
    );
    if (job.grantVersion != grantVersion) {
      throw StateError('Job workspace authorization was revoked');
    }
    if (job.lifetime == 'task' && job.taskId != goal?.id) {
      throw StateError('Job belongs to another goal');
    }
    await checkGrant();
    switch (name) {
      case 'read_process_output':
        return output(
          job.id,
          agentId,
          sessionId,
          workspaceId,
          cursor: arguments['cursor'] as int? ?? 0,
          maxLength: arguments['maxLength'] as int? ?? 16000,
        );
      case 'write_stdin':
        final process = _live[job.id];
        if (process == null || process.isCompleted) {
          throw StateError('Job is no longer attached');
        }
        await process.write(arguments['input'] as String);
        return {'sessionId': job.id, 'status': 'written'};
      case 'terminate_session':
        return _terminate(job, signal: arguments['signal'] as String?);
      default:
        throw ArgumentError.value(name, 'name');
    }
  }

  Future<Map<String, dynamic>> _start({
    required String agentId,
    required String sessionId,
    required String runId,
    required String workspaceId,
    required String invocationId,
    required String? goalId,
    required String grantVersion,
    required String lifetime,
    required String cwd,
    required Map<String, dynamic> arguments,
    required Future<void> Function() checkGrant,
  }) async {
    final command = arguments['command'] as String;
    final args = (arguments['args'] as List?)?.cast<String>();
    final timeout = arguments['timeout'] as int?;
    final id = 'job_${newAgentStorageId()}';
    final snapshot = jsonEncode([command, args, timeout]);
    final row = await _db.transaction(() async {
      final known =
          await (_db.select(_db.agentShellJobTable)..where(
                (j) =>
                    j.runId.equals(runId) & j.invocationId.equals(invocationId),
              ))
              .getSingleOrNull();
      if (known != null) {
        if (known.command != snapshot ||
            known.cwd != cwd ||
            known.lifetime != lifetime ||
            known.workspaceId != workspaceId ||
            known.grantVersion != grantVersion) {
          throw StateError('Job invocation conflicts with an earlier request');
        }
        return known;
      }
      return _db
          .into(_db.agentShellJobTable)
          .insertReturning(
            AgentShellJobTableCompanion.insert(
              id: id,
              agentId: agentId,
              sessionId: sessionId,
              workspaceId: workspaceId,
              grantVersion: grantVersion,
              hostId: 'local',
              runId: runId,
              invocationId: invocationId,
              lifetime: lifetime,
              taskId: Value(goalId),
              command: snapshot,
              cwd: cwd,
              status: 'starting',
            ),
          );
    });
    if (row.id != id) {
      return {
        'sessionId': row.id,
        'status': row.status,
        'exitCode': row.exitCode,
      };
    }
    ShellSession? session;
    try {
      await checkGrant();
      if (goalId != null &&
          (await _goal(runId, agentId, sessionId))?.id != goalId) {
        throw StateError('Goal no longer active');
      }
      final process = await startLocalShellProcess(command, args, cwd);
      var recorded = 0;
      var truncated = false;
      Future<void> log(String channel, List<int> bytes) async {
        final count = min(bytes.length, maxLogBytes - recorded);
        recorded += count;
        final marker = !truncated && count < bytes.length;
        if (marker) truncated = true;
        if (count == 0 && !marker) return;
        await _db.transaction(() async {
          if (count > 0) {
            await _db
                .into(_db.agentShellLogTable)
                .insert(
                  AgentShellLogTableCompanion.insert(
                    jobId: id,
                    channel: channel,
                    bytes: Uint8List.fromList(bytes.sublist(0, count)),
                  ),
                );
          }
          if (marker) {
            await _db
                .into(_db.agentShellLogTable)
                .insert(
                  AgentShellLogTableCompanion.insert(
                    jobId: id,
                    channel: 'truncated',
                    bytes: Uint8List(0),
                  ),
                );
          }
        });
      }

      session = ShellSession(
        sessionId: id,
        runId: runId,
        command: command,
        host: 'local',
        isPty: false,
        startedAt: row.startedAt,
        process: process,
        persistOutput: log,
      );
      _live[id] = session;
      if (timeout != null && timeout > 0) {
        session.setTimeout(Duration(milliseconds: timeout));
      }
      await _set(
        id,
        const AgentShellJobTableCompanion(status: Value('running')),
      );
      final currentGrant = await workspaces.binding(agentId, sessionId);
      final goal = goalId == null
          ? null
          : await (_db.select(
              _db.agentGoalTable,
            )..where((g) => g.id.equals(goalId))).getSingleOrNull();
      if (_closing ||
          currentGrant?.grantVersion != grantVersion ||
          lifetime == 'session' && currentGrant?.retainSessionJobs != true ||
          goalId != null &&
              (goal == null ||
                  ['cancelled', 'completed'].contains(goal.status))) {
        await session.terminate('SIGKILL');
      }
      final finished = _finish(id, session);
      _finishing[id] = finished;
      finished.then((_) {
        _finishing.remove(id);
      }, onError: (Object _, StackTrace _) {}).ignore();
      // Keep the future observable for explicit stop/disposal. Storage errors
      // also surface on job reads while the host remains alive.
      finished.ignore();
      final waitMs = (arguments['waitForOutput'] as int? ?? 3000).clamp(
        0,
        3000,
      );
      if (waitMs > 0) {
        try {
          await finished.timeout(Duration(milliseconds: waitMs));
        } on TimeoutException {
          /* Running job handle returned below. */
        }
      }
      return await output(id, agentId, sessionId, workspaceId);
    } catch (error) {
      if (session != null && !session.isCompleted) {
        await session.terminate('SIGKILL');
      }
      await _set(
        id,
        AgentShellJobTableCompanion(
          status: Value(session == null ? 'failed' : 'unknown'),
          failure: Value(error.toString()),
          finishedAt: Value(DateTime.now()),
        ),
      );
      rethrow;
    }
  }

  Future<void> _finish(String id, ShellSession session) async {
    try {
      int? code;
      String? failure;
      try {
        code = await session.done;
        failure = session.error;
      } catch (error) {
        failure = error.toString();
      }
      final status = switch (code) {
        null => 'unknown',
        0 when failure != null => 'unknown',
        0 => 'completed',
        _ => 'failed',
      };
      await _set(
        id,
        AgentShellJobTableCompanion(
          status: Value(status),
          exitCode: Value(code),
          failure: Value(failure),
          finishedAt: Value(DateTime.now()),
        ),
      );
    } finally {
      _live.remove(id);
    }
  }

  Future<void> _set(String id, AgentShellJobTableCompanion values) async {
    await (_db.update(
      _db.agentShellJobTable,
    )..where((j) => j.id.equals(id))).write(values);
  }

  Future<AgentShellJobTableData> _authorized(
    String id,
    String agentId,
    String sessionId,
    String workspaceId,
  ) async {
    final job =
        await (_db.select(_db.agentShellJobTable)..where(
              (j) =>
                  j.id.equals(id) &
                  j.agentId.equals(agentId) &
                  j.sessionId.equals(sessionId) &
                  j.workspaceId.equals(workspaceId),
            ))
            .getSingleOrNull();
    if (job == null) throw StateError('Job unavailable');
    return job;
  }

  Stream<List<AgentShellJobTableData>> watch(
    String agentId,
    String sessionId,
    String workspaceId,
  ) async* {
    await _recovered;
    yield* (_db.select(_db.agentShellJobTable)
          ..where(
            (j) =>
                j.agentId.equals(agentId) &
                j.sessionId.equals(sessionId) &
                j.workspaceId.equals(workspaceId),
          )
          ..orderBy([(j) => OrderingTerm.desc(j.startedAt)]))
        .watch();
  }

  Stream<List<AgentShellLogTableData>> recentOutput(
    String id,
    String agentId,
    String sessionId,
    String workspaceId,
  ) async* {
    await _recovered;
    await _authorized(id, agentId, sessionId, workspaceId);
    yield* (_db.select(_db.agentShellLogTable)
          ..where((row) => row.jobId.equals(id))
          ..orderBy([(row) => OrderingTerm.desc(row.cursor)])
          ..limit(16))
        .watch()
        .map((rows) => rows.reversed.toList());
  }

  Future<Map<String, dynamic>> output(
    String id,
    String agentId,
    String sessionId,
    String workspaceId, {
    int cursor = 0,
    int maxLength = 16000,
  }) async {
    await _recovered;
    final job = await _authorized(id, agentId, sessionId, workspaceId);
    final terminal = _finishing[id];
    if (!_live.containsKey(id) && terminal != null) await terminal;
    final rows =
        await (_db.select(_db.agentShellLogTable)
              ..where(
                (r) => r.jobId.equals(id) & r.cursor.isBiggerThanValue(cursor),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.cursor)])
              ..limit(32))
            .get();
    final data = <Map<String, dynamic>>[];
    var count = 0;
    var end = cursor;
    for (final row in rows) {
      if (data.isNotEmpty &&
          count + row.bytes.length > maxLength.clamp(1, 65536)) {
        break;
      }
      data.add({
        'channel': row.channel,
        'text': utf8.decode(row.bytes, allowMalformed: true),
        'cursor': row.cursor,
      });
      count += row.bytes.length;
      end = row.cursor;
    }
    return {
      'sessionId': id,
      'status': job.status,
      'isRunning': _live.containsKey(id),
      'exitCode': job.exitCode,
      'cursor': end,
      'chunks': data,
      'output': data.map((entry) => entry['text']).join(),
      'isTruncated': data.any((e) => e['channel'] == 'truncated'),
      if (job.failure != null) 'error': job.failure,
    };
  }

  Future<Map<String, dynamic>> _terminate(
    AgentShellJobTableData job, {
    String? signal,
  }) async {
    final session = _live[job.id];
    if (session == null || session.isCompleted) {
      return {'sessionId': job.id, 'status': job.status, 'terminated': false};
    }
    final stopped = await session.terminate(signal);
    if (stopped) {
      await _drain(session);
      await _finishing[job.id];
    }
    return {
      'sessionId': job.id,
      'terminated': stopped,
      'exitCode': session.exitCode,
    };
  }

  Future<void> _checkCurrentGrant(AgentShellJobTableData job) async {
    final grant = await workspaces.binding(job.agentId, job.sessionId);
    if (grant == null ||
        grant.workspaceId != job.workspaceId ||
        grant.grantVersion != job.grantVersion ||
        _closing) {
      throw StateError('Job workspace authorization was revoked');
    }
  }

  /// Only the direct process currently held in memory can receive user input.
  Future<void> userInput(
    String id,
    String agentId,
    String sessionId,
    String workspaceId,
    String input,
  ) async {
    await _checkCurrentGrant(
      await _authorized(id, agentId, sessionId, workspaceId),
    );
    final live = _live[id];
    if (live == null) throw StateError('Job unavailable');
    await live.write(input);
  }

  Future<Map<String, dynamic>> userStop(
    String id,
    String agentId,
    String sessionId,
    String workspaceId,
  ) async {
    final job = await _authorized(id, agentId, sessionId, workspaceId);
    await _checkCurrentGrant(job);
    return _terminate(job, signal: 'SIGKILL');
  }

  Future<void> revokeGrant(
    String grantVersion, {
    bool sessionJobsOnly = false,
  }) async {
    await _recovered;
    final jobs =
        await (_db.select(_db.agentShellJobTable)..where(
              (j) =>
                  j.grantVersion.equals(grantVersion) &
                  j.status.isIn(['starting', 'running', 'stopping']),
            ))
            .get();
    for (final job in jobs) {
      if (!sessionJobsOnly || job.lifetime == 'session') {
        await _terminate(job, signal: 'SIGKILL');
      }
    }
  }

  Future<void> cleanupGoal(String id) async {
    await _recovered;
    final jobs = await (_db.select(
      _db.agentShellJobTable,
    )..where((j) => j.taskId.equals(id))).get();
    for (final job in jobs) {
      await _terminate(job, signal: 'SIGKILL');
    }
  }

  Future<void> _drain(ShellSession session) async {
    if (session.isCompleted) return;
    try {
      // _finish records stream failures before releasing the live handle.
      await session.done
          .then<void>((_) {}, onError: (Object _) {})
          .timeout(const Duration(seconds: 3));
    } on TimeoutException {
      await session.detachUnconfirmedOutput();
    }
  }

  Future<void> close() async {
    _closing = true;
    await _recovered;
    for (final pending in _starting.values.toList()) {
      try {
        await pending.result;
      } catch (_) {
        /* Caller observes the dispatch failure. */
      }
    }
    for (final job in _live.values.toList()) {
      await job.terminate('SIGKILL');
      await _drain(job);
    }
    await Future.wait(_finishing.values.toList());
    _finishing.clear();
  }
}
