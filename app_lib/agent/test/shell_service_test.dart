import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:terminal_core/terminal_core.dart';
import 'package:terminal_hosts/terminal_hosts.dart';
import 'package:test/test.dart';

void main() {
  group('ShellSession output after process exit', () {
    late _DelayedPipes process;
    late ShellSession session;

    setUp(() async {
      process = _DelayedPipes();
      session = ShellSession(
        sessionId: 'pipes',
        runId: 'run',
        command: 'fixture',
        host: 'local',
        isPty: false,
        startedAt: DateTime.now(),
        process: process,
      );
      process.exit.complete(0);
      await process.exitCode;
    });

    tearDown(() async {
      await process.out.close();
      await process.err.close();
    });

    test('completion waits for stdout and stderr EOF', () async {
      expect(session.isCompleted, isFalse);
      process.out.add(utf8.encode('first'));
      await process.out.close();
      expect(session.isCompleted, isFalse);
      process.err.add(utf8.encode(' last'));
      await process.err.close();
      expect(await session.done, 0);
      expect(session.read()['output'], 'first last');
    });

    test(
      'cleanup detaches inherited pipes without signalling a dead process',
      () async {
        expect(await session.terminate(), isTrue);
        expect(process.out.hasListener, isFalse);
        expect(process.err.hasListener, isFalse);
        expect(await session.done, -1);
        expect(session.exitCode, -1);
      },
    );
  });

  group('ShellExecutionService', () {
    late ShellExecutionService service;

    setUp(() {
      service = ShellExecutionService();
    });

    tearDown(() async {
      await service.dispose();
    });

    test('executes short command and captures output on desktop', () async {
      if (Platform.isAndroid || Platform.isIOS) return;

      final res = await service.executeTool(
        toolName: 'exec_command',
        arguments: {
          'command': Platform.isWindows ? 'cmd.exe' : '/bin/sh',
          'args': Platform.isWindows
              ? ['/c', 'echo GSMLG_SHELL_OK']
              : ['-c', 'echo GSMLG_SHELL_OK'],
          'waitForOutput': 3000,
        },
        runId: 'test_run',
        sessionId: 'session_1',
      );

      expect(res, isA<Map<String, dynamic>>());
      final map = res as Map<String, dynamic>;
      expect(map['status'], equals('completed'));
      expect(map['output'], contains('GSMLG_SHELL_OK'));
      expect(map['exitCode'], equals(0));
      expect(map['isRunning'], isFalse);
    });

    test(
      'mobile capability override rejects local execution when no mobile host provider is configured',
      () async {
        final mobileService = ShellExecutionService(isMobileOverride: true);

        final res = await mobileService.executeTool(
          toolName: 'exec_command',
          arguments: {'command': 'ls', 'host': 'local'},
          runId: 'mobile_run',
          sessionId: 'session_1',
        );

        expect(res, isA<Map<String, dynamic>>());
        final map = res as Map<String, dynamic>;
        expect(map['supported'], isFalse);
        expect(
          map['error'],
          contains('Local shell execution is not supported on mobile'),
        );
      },
    );

    test(
      'mobile local host provider executes commands and supports read_process_output',
      () async {
        final fakeMobileHost = _FakeHost(
          onExecute: (cmd, args) => _FakeExecutionResult(
            exitCode: 0,
            stdout: 'MOBILE_OK:$cmd:${args.join(",")}',
          ),
        );
        final mobileService = ShellExecutionService(
          isMobileOverride: true,
          mobileLocalHostProvider: () async => fakeMobileHost,
        );
        addTearDown(mobileService.dispose);

        final hostsRes =
            await mobileService.executeTool(
                  toolName: 'list_shell_hosts',
                  arguments: const {},
                  runId: 'mobile_run',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;
        final hosts = hostsRes['hosts'] as List;
        expect(hosts.any((h) => (h as Map)['id'] == 'local'), isTrue);

        final res =
            await mobileService.executeTool(
                  toolName: 'exec_command',
                  arguments: {
                    'command': 'uname',
                    'args': ['-a'],
                    'host': 'local',
                  },
                  runId: 'mobile_run',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;

        expect(res['status'], equals('completed'));
        expect(res['exitCode'], equals(0));
        expect(res['output'], equals('MOBILE_OK:uname:-a'));
        expect(fakeMobileHost.disconnected, isFalse);

        final readRes =
            await mobileService.executeTool(
                  toolName: 'read_process_output',
                  arguments: {'sessionId': res['sessionId'], 'cursor': 0},
                  runId: 'mobile_run',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;
        expect(readRes['output'], equals('MOBILE_OK:uname:-a'));
      },
    );

    test(
      'unknown host returns an explicit error instead of falling back to local',
      () async {
        final res =
            await service.executeTool(
                  toolName: 'exec_command',
                  arguments: {
                    'command': 'echo SHOULD_NOT_RUN',
                    'host': 'nonexistent-host',
                  },
                  runId: 'test_run',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;

        expect(res['status'], equals('failed'));
        expect(res['host'], equals('nonexistent-host'));
        expect(res['error'], contains('Unknown shell host'));
        expect(res['output'], isNull);
      },
    );

    test(
      'list_shell_hosts includes local, static, and resolver-provided SSH hosts',
      () async {
        final resolver = _FakeHostResolver(
          descriptors: const [
            ShellHostDescriptor(
              id: 'ssh:42',
              name: 'prod-web',
              type: 'ssh',
              hostname: '10.0.0.10',
              port: 22,
              username: 'deploy',
              identityType: 'key',
            ),
          ],
        );
        final svc = ShellExecutionService(
          hosts: {'staging': _FakeHost()},
          hostResolver: resolver,
        );
        addTearDown(svc.dispose);

        final res =
            await svc.executeTool(
                  toolName: 'list_shell_hosts',
                  arguments: const {},
                  runId: 'test_run',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;

        final hosts = (res['hosts'] as List).cast<Map<String, dynamic>>();
        final ids = hosts.map((h) => h['id']).toList();
        expect(ids, containsAll(['local', 'staging', 'ssh:42']));
      },
    );

    test(
      'dynamic remote host disconnects after non-PTY completion and PTY cleanup',
      () async {
        final nonPtyHost = _FakeHost(
          onExecute: (cmd, args) =>
              _FakeExecutionResult(exitCode: 0, stdout: 'REMOTE_OK:$cmd'),
        );
        final ptySession = _FakeExecutionSession();
        final ptyHost = _FakeHost(ptySession: ptySession);
        var resolveCount = 0;

        final resolver = _FakeHostResolver(
          onResolve: (hostId) async {
            if (hostId != 'ssh:1') return null;
            resolveCount++;
            return ResolvedShellHost(
              id: 'ssh:1',
              host: resolveCount == 1 ? nonPtyHost : ptyHost,
              disconnectOnClose: true,
            );
          },
        );
        final svc = ShellExecutionService(hostResolver: resolver);
        addTearDown(svc.dispose);

        final nonPtyRes =
            await svc.executeTool(
                  toolName: 'exec_command',
                  arguments: {'command': 'hostname', 'host': 'ssh:1'},
                  runId: 'run_ssh',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;
        expect(nonPtyRes['status'], equals('completed'));
        expect(nonPtyRes['output'], equals('REMOTE_OK:hostname'));
        expect(nonPtyHost.disconnected, isTrue);

        final ptyRes =
            await svc.executeTool(
                  toolName: 'exec_command',
                  arguments: {
                    'command': 'top',
                    'host': 'ssh:1',
                    'pty': true,
                    'waitForOutput': 50,
                  },
                  runId: 'run_ssh',
                  sessionId: 'session_1',
                )
                as Map<String, dynamic>;
        expect(ptyRes['status'], equals('running'));
        expect(ptyHost.disconnected, isFalse);

        await svc.cleanupRun('run_ssh');
        expect(ptySession.closed, isTrue);
        expect(ptyHost.disconnected, isTrue);
      },
    );

    test('supports incremental output reading via cursor', () async {
      if (Platform.isAndroid || Platform.isIOS) return;

      final res = await service.executeTool(
        toolName: 'exec_command',
        arguments: {
          'command': Platform.isWindows ? 'cmd.exe' : '/bin/sh',
          'args': Platform.isWindows
              ? ['/c', 'echo line1 && echo line2']
              : ['-c', 'echo line1 && echo line2'],
          'waitForOutput': 3000,
        },
        runId: 'test_run',
        sessionId: 'session_1',
      );

      final map = res as Map<String, dynamic>;
      final sessionId = map['sessionId'] as String;

      final readRes = await service.executeTool(
        toolName: 'read_process_output',
        arguments: {'sessionId': sessionId, 'cursor': 0},
        runId: 'test_run',
        sessionId: 'session_1',
      );

      expect(readRes['output'], contains('line1'));
      expect(readRes['cursor'], greaterThan(0));
    });

    test('terminate_session stops running process', () async {
      if (Platform.isAndroid || Platform.isIOS) return;

      final res = await service.executeTool(
        toolName: 'exec_command',
        arguments: {
          'command': Platform.isWindows ? 'cmd.exe' : '/bin/sh',
          'args': Platform.isWindows
              ? ['/c', 'ping -n 10 127.0.0.1']
              : ['-c', 'sleep 10'],
          'waitForOutput': 100,
        },
        runId: 'test_run',
        sessionId: 'session_1',
      );

      final map = res as Map<String, dynamic>;
      final sessionId = map['sessionId'] as String;

      final termRes = await service.executeTool(
        toolName: 'terminate_session',
        arguments: {'sessionId': sessionId},
        runId: 'test_run',
        sessionId: 'session_1',
      );

      expect(termRes['status'], equals('terminated'));
      expect(termRes['terminated'], isTrue);
    });
  });

  group('DatabaseSshShellHostResolver', () {
    late AppDatabase db;
    late _MemoryVault sshVault;
    late _MemoryVault hostKeyVault;
    late SshCredentialRepository credentials;
    late SshHostKeyStore hostKeyStore;

    setUp(() {
      db = AppDatabase.forTesting();
      sshVault = _MemoryVault();
      hostKeyVault = _MemoryVault();
      credentials = SshCredentialRepository(db, vault: sshVault);
      hostKeyStore = SshHostKeyStore(vault: hostKeyVault);
    });

    tearDown(() async {
      await db.close();
    });

    test('lists saved SSH hosts and rejects ambiguous display names', () async {
      final id1 = await credentials.addHost(
        SshHostsCompanion.insert(
          host: const Value('web'),
          hostname: const Value('10.0.0.1'),
          port: const Value(22),
          username: const Value('root'),
          password: const Value('secret1'),
          identityType: Value(SshIdentityType.password.value),
        ),
      );
      final id2 = await credentials.addHost(
        SshHostsCompanion.insert(
          host: const Value('web'),
          hostname: const Value('10.0.0.2'),
          port: const Value(2222),
          username: const Value('admin'),
          password: const Value('secret2'),
          identityType: Value(SshIdentityType.password.value),
        ),
      );

      final resolver = DatabaseSshShellHostResolver(
        database: db,
        credentials: credentials,
        hostKeyStore: hostKeyStore,
      );

      final hosts = await resolver.listHosts();
      expect(hosts.map((h) => h.id), ['ssh:$id1', 'ssh:$id2']);
      expect(hosts.first.hostname, '10.0.0.1');
      expect(hosts.last.port, 2222);

      await expectLater(
        resolver.resolveHost('web'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Ambiguous SSH host name'),
          ),
        ),
      );

      expect(await resolver.resolveHost('ssh:9999'), isNull);
    });

    test(
      'surfaces actionable guidance when SSH host key is not yet trusted',
      () async {
        final id = await credentials.addHost(
          SshHostsCompanion.insert(
            host: const Value('box'),
            hostname: const Value('10.0.0.9'),
            port: const Value(22),
            username: const Value('ops'),
            password: const Value('pw'),
            identityType: Value(SshIdentityType.password.value),
          ),
        );

        final resolver = DatabaseSshShellHostResolver(
          database: db,
          credentials: credentials,
          hostKeyStore: hostKeyStore,
          connect: (connector) async {
            final ok = await connector.verifyHostKey!(
              'ssh-ed25519',
              Uint8List(32),
            );
            if (!ok) {
              throw const SshHostKeyVerificationException('rejected');
            }
            throw StateError('should not trust unknown key');
          },
        );

        await expectLater(
          resolver.resolveHost('ssh:$id'),
          throwsA(
            isA<SshHostKeyVerificationException>().having(
              (e) => e.message,
              'message',
              contains('Connect to this host once in the Terminal screen'),
            ),
          ),
        );
      },
    );
  });
}

class _DelayedPipes implements Process {
  final exit = Completer<int>();
  final out = StreamController<List<int>>();
  final err = StreamController<List<int>>();

  @override
  Future<int> get exitCode => exit.future;
  @override
  Stream<List<int>> get stdout => out.stream;
  @override
  Stream<List<int>> get stderr => err.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHost implements Host {
  _FakeHost({this.onExecute, this.ptySession});

  final ExecutionResult Function(String command, List<String> args)? onExecute;
  final ExecutionSession? ptySession;
  bool disconnected = false;
  final _done = Completer<void>();

  @override
  Future<ExecutionResult> execute(
    String executable, {
    List<String> args = const [],
    bool root = false,
    Map<String, String>? environment,
  }) async {
    return onExecute?.call(executable, args) ??
        _FakeExecutionResult(exitCode: 0, stdout: '');
  }

  @override
  Future<FileSystem> connectFileSystem() => throw UnimplementedError();

  @override
  Future<ExecutionSession> shell({
    int width = 80,
    int height = 25,
    Map<String, String>? environment,
  }) async => ptySession ?? _FakeExecutionSession();

  @override
  Future<void> disconnect() async {
    disconnected = true;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

class _FakeExecutionResult implements ExecutionResult {
  _FakeExecutionResult({required this.exitCode, this.stdout = ''});

  @override
  final int exitCode;

  @override
  final String stdout;

  @override
  String get stderr => '';
}

class _FakeExecutionSession implements ExecutionSession {
  final _output = StreamController<Uint8List>.broadcast();
  final _exit = Completer<int>();
  bool closed = false;
  final written = <String>[];

  @override
  Stream<Uint8List> get output => _output.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  Future<void> write(Uint8List data) async {
    written.add(utf8.decode(data));
  }

  @override
  Future<void> resize(int width, int height) async {}

  @override
  void ackRead() {}

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _output.close();
    if (!_exit.isCompleted) _exit.complete(0);
  }
}

class _FakeHostResolver implements ShellHostResolver {
  _FakeHostResolver({this.descriptors = const [], this.onResolve});

  final List<ShellHostDescriptor> descriptors;
  final Future<ResolvedShellHost?> Function(String hostId)? onResolve;

  @override
  Future<List<ShellHostDescriptor>> listHosts() async => descriptors;

  @override
  Future<ResolvedShellHost?> resolveHost(String hostId) async =>
      onResolve?.call(hostId);
}

class _MemoryVault implements VaultRepository {
  final _values = <String, String>{};

  @override
  Future<bool> containsKey({required String key}) async =>
      _values.containsKey(key);

  @override
  Future<void> delete({required String key}) async => _values.remove(key);

  @override
  Future<void> deleteAll() async => _values.clear();

  @override
  Future<String?> read({required String key}) async => _values[key];

  @override
  Future<Map<String, String>> readAll() async => Map.of(_values);

  @override
  Future<void> write({required String key, required String value}) async =>
      _values[key] = value;
}
