import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:isolate_orchestrator/isolate_orchestrator.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _EmptyVault extends Fake implements VaultRepository {}

class _Unused implements SecretReader, LocalLlmGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AgentWorkspaceRepository repository;
  late AppDatabase db;
  late Directory temporary;
  late Directory project;
  late AgentWorkspaceTableData workspace;
  late AgentWorkspaceBindingTableData binding;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('gsmlg-job-');
    project = await Directory(p.join(temporary.path, 'project')).create();
    final support = await Directory(p.join(temporary.path, 'support')).create();
    db = AppDatabase.forTesting();
    repository = AgentWorkspaceRepository(
      db,
      applicationSupport: () async => support,
    );
    workspace = await repository.bind(
      agentId: 'a',
      sessionId: 's',
      root: project.path,
      retainSessionJobs: true,
    );
    binding = (await repository.binding('a', 's'))!;
  });
  tearDown(() async {
    await repository.jobs.close();
    await db.close();
    await temporary.delete(recursive: true);
  });

  Future<void> activeRun(String runId, {String? goalId}) async {
    await db
        .into(db.agentRunTable)
        .insert(
          AgentRunTableCompanion.insert(
            runId: runId,
            sessionId: 's',
            agentId: 'a',
            goalId: Value(goalId),
            requestHash: 'test',
            requestJson: '{}',
            status: 'active',
          ),
        );
  }

  Future<Map<String, dynamic>> call(
    String run,
    String id,
    String name,
    Map<String, dynamic> args,
  ) => repository.jobs.execute(
    agentId: 'a',
    sessionId: 's',
    runId: run,
    invocationId: id,
    workspaceId: workspace.id,
    grantVersion: binding.grantVersion,
    name: name,
    arguments: args,
    checkPort: () {},
  );

  Future<AgentShellJobTableData> terminal(String id) => repository.jobs
      .watch('a', 's', workspace.id)
      .map((rows) => rows.singleWhere((r) => r.id == id))
      .firstWhere(
        (j) => !['starting', 'running', 'stopping'].contains(j.status),
      )
      .timeout(const Duration(seconds: 10));

  test(
    'A23 a goal retains its job across runs but cannot acquire another goal job',
    () async {
      await activeRun('run1', goalId: 'goal');
      await db
          .into(db.agentGoalTable)
          .insert(
            AgentGoalTableCompanion.insert(
              id: 'goal',
              agentId: 'a',
              sessionId: 's',
              contractJson: '{}',
              planJson: '[]',
              budgetJson: '{}',
              checksJson: '[]',
              status: 'active',
              modelConfigJson: '{}',
              workspaceId: Value(workspace.id),
              activeRunId: const Value('run1'),
            ),
          );
      final args = {
        'command': r'read line; echo "saved $line"; echo done >&2',
        'waitForOutput': 0,
        'lifetime': 'task',
      };
      final result = await call('run1', 'start', 'exec_command', args);
      final jobId = result['sessionId'] as String;
      expect(
        (await call('run1', 'start', 'exec_command', args))['sessionId'],
        jobId,
      );
      await (db.update(db.agentRunTable)..where((r) => r.runId.equals('run1')))
          .write(const AgentRunTableCompanion(status: Value('completed')));
      await activeRun('run2', goalId: 'goal');
      await expectLater(
        call('run2', 'foreign', 'write_stdin', {
          'sessionId': jobId,
          'input': 'wrong\n',
        }),
        throwsStateError,
      );
      await (db.update(db.agentGoalTable)..where((g) => g.id.equals('goal')))
          .write(const AgentGoalTableCompanion(activeRunId: Value('run2')));
      await call('run2', 'next', 'write_stdin', {
        'sessionId': jobId,
        'input': 'accepted\n',
      });
      expect((await terminal(jobId)).exitCode, 0);
      final log = await call('run2', 'read', 'read_process_output', {
        'sessionId': jobId,
      });
      expect(log['output'], contains('saved accepted'));
      expect(
        (log['chunks'] as List).map((r) => r['channel']),
        containsAll(['stdout', 'stderr']),
      );
      expect(
        (await call('run2', 'read2', 'read_process_output', {
          'sessionId': jobId,
          'cursor': log['cursor'],
        }))['chunks'],
        isEmpty,
      );
      await expectLater(
        call('run1', 'stale', 'write_stdin', {
          'sessionId': jobId,
          'input': 'late\n',
        }),
        throwsStateError,
      );
    },
    skip: Platform.isWindows,
  );

  test(
    'revoked workspace stops a retained job before a new grant can write',
    () async {
      await activeRun('run');
      final result = await call('run', 'start', 'exec_command', {
        'command': 'read line',
        'waitForOutput': 0,
        'lifetime': 'session',
      });
      final id = result['sessionId'] as String;
      await repository.unbind('a', 's');
      expect((await terminal(id)).exitCode, isNot(0));
      await repository.bind(agentId: 'a', sessionId: 's', root: project.path);
      await expectLater(
        repository.jobs.userInput(id, 'a', 's', workspace.id, 'ignored\n'),
        throwsStateError,
      );
    },
    skip: Platform.isWindows,
  );

  test(
    'bound Shell gateway uses the selected cwd and keeps only explicitly retained jobs',
    () async {
      await activeRun('first');
      final shell = ShellExecutionService();
      final server = AgentServicesServer(
        secrets: _Unused(),
        data: DatabaseToolDataSource(db),
        localLlm: _Unused(),
        shell: shell,
        workspaces: repository,
      );
      final client = AgentServicesClient(server.bindRun('first', 'a', 's'));
      try {
        expect(
          (await client.workspaceContext())['grantVersion'],
          binding.grantVersion,
        );
        final gateway = ToolExecutionGateway(
          shellService: ShellExecutionService(remoteGateway: client),
        );
        Future<Map> execute(String name, Map<String, dynamic> args) async {
          ToolInvocationReceipt? receipt;
          final audited = ToolExecutionGateway(
            shellService: ShellExecutionService(remoteGateway: client),
            onReceipt: (r) async {
              receipt = r;
            },
          );
          expect(
            gateway
                .getTools(runId: 'first', sessionId: 's')
                .map((tool) => tool.name),
            contains(name),
          );
          final result = await audited.execute(
            runId: 'first',
            sessionId: 's',
            toolName: name,
            arguments: args,
          );
          expect(result.isError, false, reason: receipt?.result.toString());
          return receipt!.result as Map;
        }

        final ordinary = await execute('exec_command', {
          'command': 'pwd',
          'waitForOutput': 3000,
        });
        expect(
          ordinary['output'].toString().trim(),
          await project.resolveSymbolicLinks(),
        );
        final retained = await execute('exec_command', {
          'command': 'read line; pwd',
          'lifetime': 'session',
          'waitForOutput': 0,
        });
        final id = retained['sessionId'] as String;
        expect(id, startsWith('job_'));
        await server.cleanupShellRuns(['first']);
        server.releaseRun('first');
        client.close();
        await repository.jobs.userInput(id, 'a', 's', workspace.id, 'done\n');
        expect((await terminal(id)).exitCode, 0);
        expect(
          (await repository.jobs.output(
            id,
            'a',
            's',
            workspace.id,
          ))['output'].toString().trim(),
          await project.resolveSymbolicLinks(),
        );
      } finally {
        client.close();
        await server.close();
        await shell.dispose();
      }
    },
    skip: Platform.isWindows,
  );

  test(
    'restoring the control plane wakes a goal waiting on a lost process without a jobs UI',
    () async {
      await db
          .into(db.agentShellJobTable)
          .insert(
            AgentShellJobTableCompanion.insert(
              id: 'orphan',
              agentId: 'a',
              sessionId: 's',
              workspaceId: workspace.id,
              grantVersion: binding.grantVersion,
              hostId: 'local',
              runId: 'old',
              invocationId: 'call',
              taskId: const Value('g'),
              lifetime: 'task',
              command: '["verify",[]]',
              cwd: project.path,
              status: 'running',
            ),
          );
      await db
          .into(db.agentGoalTable)
          .insert(
            AgentGoalTableCompanion.insert(
              id: 'g',
              agentId: 'a',
              sessionId: 's',
              workspaceId: Value(workspace.id),
              contractJson: '{"boundaries":{}}',
              planJson: '[]',
              budgetJson: '{"maxSteps":0,"elapsedMs":600000}',
              checksJson: '[]',
              waitJson: const Value(
                '{"references":[{"kind":"job","id":"orphan"}]}',
              ),
              status: 'waiting',
              modelConfigJson: '{}',
            ),
          );
      final hub = IsolateHub();
      final memory = ScopedMemoryProvider();
      final plane = AgentControlPlane(
        database: db,
        hub: hub,
        vault: _EmptyVault(),
        localLlm: _Unused(),
        memory: memory,
        workspaces: repository,
        learning: AgentLearningService(db, memory, workspaces: repository),
        journal: InvocationJournal(db),
      );
      try {
        await plane.start(desktopHost: false);
        expect(
          (await db.select(db.agentShellJobTable).getSingle()).status,
          'unknown',
        );
        final goal = await plane.goals
            .forSession('s')
            .map((rows) => rows.single)
            .firstWhere((g) => g.status == 'paused')
            .timeout(const Duration(seconds: 3));
        expect(jsonDecode(goal.waitJson!)['reason'], contains('budget'));
      } finally {
        await plane.close();
        await hub.stop();
      }
    },
  );

  test(
    'orderly desktop host shutdown drains running jobs and closes ingress',
    () async {
      final hub = IsolateHub();
      final memory = ScopedMemoryProvider();
      final plane = AgentControlPlane(
        database: db,
        hub: hub,
        vault: _EmptyVault(),
        localLlm: _Unused(),
        memory: memory,
        workspaces: repository,
        learning: AgentLearningService(db, memory, workspaces: repository),
        journal: InvocationJournal(db),
      );
      try {
        await plane.start(desktopHost: true);
        final port = await plane.gateway.start();
        await activeRun('foreground');
        final result = await call('foreground', 'start', 'exec_command', {
          'command': 'read line',
          'lifetime': 'session',
          'waitForOutput': 0,
        });
        final id = result['sessionId'] as String;
        expect(
          (await repository.jobs.output(id, 'a', 's', workspace.id))['status'],
          'running',
        );
        await Future.wait([
          plane.close(),
          plane.close(),
        ]).timeout(const Duration(seconds: 12));
        final row = await terminal(id);
        expect(row.status, 'failed');
        expect(row.exitCode, isNot(0));
        await expectLater(
          Socket.connect(InternetAddress.loopbackIPv4, port),
          throwsA(isA<SocketException>()),
        );
      } finally {
        await plane.close();
        await hub.stop();
      }
    },
    skip: Platform.isWindows,
  );

  test(
    'A24 restart keeps uncertain status and prior log; old identifiers cannot signal a process',
    () async {
      final child = await Process.start('/bin/cat', []);
      final output = child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first;
      try {
        final stale = 'job_${child.pid}';
        await db
            .into(db.agentShellJobTable)
            .insert(
              AgentShellJobTableCompanion.insert(
                id: stale,
                agentId: 'a',
                sessionId: 's',
                workspaceId: workspace.id,
                grantVersion: binding.grantVersion,
                hostId: 'local',
                runId: 'lost',
                invocationId: 'old',
                lifetime: 'session',
                command: 'old',
                cwd: project.path,
                status: 'running',
              ),
            );
        await db
            .into(db.agentShellLogTable)
            .insert(
              AgentShellLogTableCompanion.insert(
                jobId: stale,
                channel: 'stdout',
                bytes: Uint8List.fromList(utf8.encode('retained')),
              ),
            );
        final log = await repository.jobs.output(stale, 'a', 's', workspace.id);
        expect(log['status'], 'unknown');
        expect(log['output'], 'retained');
        expect(
          (await repository.jobs.userStop(
            stale,
            'a',
            's',
            workspace.id,
          ))['terminated'],
          false,
        );
        child.stdin.writeln('still live');
        await child.stdin.flush();
        expect(await output.timeout(const Duration(seconds: 5)), 'still live');
      } finally {
        child.kill(ProcessSignal.sigkill);
        await child.exitCode;
      }
    },
    skip: Platform.isWindows,
  );
}
