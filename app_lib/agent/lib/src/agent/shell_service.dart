import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_database/app_database.dart'
    show AppDatabase, SshHost, SshIdentityType;
import 'package:app_secure_storage/app_secure_storage.dart'
    show SshCredentialRepository;
import 'package:dio/dio.dart';
import 'package:terminal_core/terminal_core.dart';
import 'package:terminal_hosts/terminal_hosts.dart';

import '../services/tool_executor.dart';

/// Bridge interface so agent isolates can delegate shell execution and
/// run-scoped session cleanup to the main isolate (where mobile platform
/// channels, Drift SSH host records, and secure credentials live).
abstract interface class AgentShellGateway {
  Future<Map<String, dynamic>> executeShellTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String runId,
    required String sessionId,
    CancelToken? cancelToken,
  });

  Future<void> cleanupShellRun(String runId);
}

/// Metadata describing an available shell execution target host.
class ShellHostDescriptor {
  const ShellHostDescriptor({
    required this.id,
    required this.name,
    required this.type,
    this.platform,
    this.hostname,
    this.port,
    this.username,
    this.identityType,
    this.ptySupported = true,
  });

  final String id;
  final String name;
  final String type;
  final String? platform;
  final String? hostname;
  final int? port;
  final String? username;
  final String? identityType;
  final bool ptySupported;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    if (platform != null) 'platform': platform,
    if (hostname != null) 'hostname': hostname,
    if (port != null) 'port': port,
    if (username != null) 'username': username,
    if (identityType != null) 'identityType': identityType,
    'ptySupported': ptySupported,
  };
}

/// Connected host returned by a [ShellHostResolver].
class ResolvedShellHost {
  const ResolvedShellHost({
    required this.id,
    required this.host,
    this.disconnectOnClose = false,
  });

  final String id;
  final Host host;
  final bool disconnectOnClose;
}

/// Discovers and connects dynamic remote shell hosts (e.g. saved SSH hosts).
abstract interface class ShellHostResolver {
  Future<List<ShellHostDescriptor>> listHosts();

  Future<ResolvedShellHost?> resolveHost(String hostId);
}

/// Resolves SSH hosts saved in [AppDatabase] using [SshCredentialRepository]
/// and verifies host keys strictly against [SshHostKeyStore].
class DatabaseSshShellHostResolver implements ShellHostResolver {
  DatabaseSshShellHostResolver({
    required AppDatabase database,
    required SshCredentialRepository credentials,
    required SshHostKeyStore hostKeyStore,
    Future<SSHHost> Function(SSHConnector connector)? connect,
  }) : _database = database,
       _credentials = credentials,
       _hostKeyStore = hostKeyStore,
       _connect = connect ?? ((connector) => connector.createHost());

  final AppDatabase _database;
  final SshCredentialRepository _credentials;
  final SshHostKeyStore _hostKeyStore;
  final Future<SSHHost> Function(SSHConnector connector) _connect;

  static String hostIdFor(int id) => 'ssh:$id';

  @override
  Future<List<ShellHostDescriptor>> listHosts() async {
    final rows = await _database.select(_database.sshHosts).get();
    return [for (final row in rows) _describe(row)];
  }

  ShellHostDescriptor _describe(SshHost row) {
    final displayName = row.host?.trim();
    final hostname = row.hostname?.trim();
    return ShellHostDescriptor(
      id: hostIdFor(row.id),
      name: (displayName != null && displayName.isNotEmpty)
          ? displayName
          : ((hostname != null && hostname.isNotEmpty)
                ? hostname
                : 'SSH #${row.id}'),
      type: 'ssh',
      hostname: hostname,
      port: row.port ?? 22,
      username: row.username,
      identityType: SshIdentityType.fromValue(row.identityType)?.name,
      ptySupported: true,
    );
  }

  @override
  Future<ResolvedShellHost?> resolveHost(String hostId) async {
    final query = hostId.trim();
    if (query.isEmpty) return null;

    final rows = await _database.select(_database.sshHosts).get();
    final match = _matchRow(rows, query);
    if (match == null) return null;

    final hostname = match.hostname?.trim() ?? '';
    final port = match.port ?? 22;
    if (hostname.isEmpty) {
      throw StateError('SSH host ${hostIdFor(match.id)} has no hostname');
    }

    SshKeyData? keyData;
    if (SshIdentityType.fromValue(match.identityType) == SshIdentityType.key) {
      final keyId = match.identityKeyId;
      if (keyId == null) {
        throw StateError(
          'SSH host ${hostIdFor(match.id)} uses key auth but has no key assigned',
        );
      }
      final keyRow = await (_database.select(
        _database.sshKeys,
      )..where((k) => k.id.equals(keyId))).getSingleOrNull();
      if (keyRow == null) {
        throw StateError(
          'SSH key #$keyId not found for ${hostIdFor(match.id)}',
        );
      }
      keyData = SshKeyData(
        content: await _credentials.readPrivateKey(keyRow),
        passphrase: await _credentials.readKeyPassphrase(keyRow),
      );
    }

    var untrustedFirstUse = false;
    final connector = SSHConnector(
      match,
      keyData: keyData,
      passwordProvider: () => _credentials.readHostPassword(match),
      verifyHostKey: (type, fingerprint) async {
        final verified = await _hostKeyStore.verify(
          hostname,
          port,
          type,
          fingerprint,
          onFirstUse: (_) async {
            untrustedFirstUse = true;
            return false;
          },
        );
        return verified;
      },
    );

    try {
      final sshHost = await _connect(connector);
      return ResolvedShellHost(
        id: hostIdFor(match.id),
        host: sshHost,
        disconnectOnClose: true,
      );
    } on SshHostKeyMismatchException {
      rethrow;
    } on SshHostKeyVerificationException {
      if (untrustedFirstUse) {
        throw SshHostKeyVerificationException(
          'SSH host key for $hostname:$port is not yet trusted. '
          'Connect to this host once in the Terminal screen to verify and save its host key.',
        );
      }
      rethrow;
    }
  }

  SshHost? _matchRow(List<SshHost> rows, String query) {
    final lower = query.toLowerCase();

    // 1. Exact canonical ID ("ssh:<id>") or raw numeric ID.
    for (final row in rows) {
      if (lower == hostIdFor(row.id) || lower == '${row.id}') {
        return row;
      }
    }

    // 2. Case-insensitive display name (`host`).
    final byName = [
      for (final row in rows)
        if ((row.host?.trim().toLowerCase() ?? '') == lower) row,
    ];
    if (byName.length == 1) return byName.single;
    if (byName.length > 1) {
      final ids = byName.map((r) => hostIdFor(r.id)).join(', ');
      throw ArgumentError(
        'Ambiguous SSH host name "$query" matches multiple hosts ($ids). '
        'Specify one of the canonical host IDs.',
      );
    }

    // 3. Case-insensitive hostname.
    final byHostname = [
      for (final row in rows)
        if ((row.hostname?.trim().toLowerCase() ?? '') == lower) row,
    ];
    if (byHostname.length == 1) return byHostname.single;
    if (byHostname.length > 1) {
      final ids = byHostname.map((r) => hostIdFor(r.id)).join(', ');
      throw ArgumentError(
        'Ambiguous SSH hostname "$query" matches multiple hosts ($ids). '
        'Specify one of the canonical host IDs.',
      );
    }

    return null;
  }
}

/// The local process entry point shared by short invocations and retained jobs.
Future<Process> startLocalShellProcess(
  String command,
  List<String>? args,
  String? workingDirectory,
) {
  final direct = args != null && args.isNotEmpty;
  final executable = direct
      ? command
      : (Platform.isWindows ? 'cmd.exe' : '/bin/sh');
  final arguments = direct
      ? args
      : (Platform.isWindows ? ['/c', command] : ['-c', command]);
  return Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
  );
}

/// A session representing a running or completed shell command.
class ShellSession {
  ShellSession({
    required this.sessionId,
    required this.runId,
    required this.command,
    required this.host,
    required this.isPty,
    required this.startedAt,
    Process? process,
    ExecutionSession? ptySession,
    Future<void> Function()? onClose,
    this.persistOutput,
    String? initialOutput,
    int? initialExitCode,
    String? initialError,
    int maxBufferChars = 500000,
  }) : _process = process,
       _ptySession = ptySession,
       _onClose = onClose,
       _maxBufferChars = maxBufferChars {
    if (initialOutput != null && initialOutput.isNotEmpty) {
      _appendString(initialOutput);
    }
    if (initialError != null) {
      _error = initialError;
    }
    _initDraining(initialExitCode: initialExitCode);
  }

  final String sessionId;
  final String runId;
  final String command;
  final String host;
  final bool isPty;
  final DateTime startedAt;
  final Future<void> Function(String channel, List<int> bytes)? persistOutput;
  final Process? _process;
  final ExecutionSession? _ptySession;
  final Future<void> Function()? _onClose;
  final int _maxBufferChars;

  final StringBuffer _buffer = StringBuffer();
  final Completer<int> _exitCompleter = Completer<int>();
  final List<Completer<void>> _outputWaiters = [];

  StreamSubscription<List<int>>? _stdoutSub;
  StreamSubscription<List<int>>? _stderrSub;
  StreamSubscription<Uint8List>? _ptySub;
  Timer? _timeoutTimer;

  final Completer<void> _outputDetached = Completer<void>();
  bool _processExited = false;
  bool _isClosed = false;
  bool _closeHookRan = false;
  int? _exitCode;
  String? _error;
  int _droppedChars = 0;

  bool get isCompleted => _exitCompleter.isCompleted;
  int? get exitCode => _exitCode;
  String? get error => _error;
  Future<int> get done => _exitCompleter.future;

  void _initDraining({int? initialExitCode}) {
    final proc = _process;
    final pty = _ptySession;
    if (proc != null) {
      final persist = persistOutput;
      final streamsDone = <Future<void>>[];
      StreamSubscription<List<int>> listen(
        Stream<List<int>> stream,
        String channel,
      ) {
        final done = Completer<void>();
        streamsDone.add(done.future);
        final output = persist == null
            ? stream
            : stream.asyncMap((bytes) async {
                await persist(channel, bytes);
                return bytes;
              });
        return output.listen(
          _appendBytes,
          onError: _onError,
          onDone: done.complete,
        );
      }

      _stdoutSub = listen(proc.stdout, 'stdout');
      _stderrSub = listen(proc.stderr, 'stderr');
      proc.exitCode
          .then((code) async {
            _processExited = true;
            // Process.exitCode can arrive before either pipe delivers data.
            // A descendant can also keep a pipe open after the parent exits.
            await Future.any([
              Future.wait(streamsDone),
              _outputDetached.future,
            ]);
            _timeoutTimer?.cancel();
            if (_exitCompleter.isCompleted) return;
            _exitCode = code;
            _exitCompleter.complete(code);
            _notifyWaiters();
            await _runCloseHook();
          })
          .catchError((Object err) {
            _timeoutTimer?.cancel();
            _onError(err);
            if (persist != null && !_exitCompleter.isCompleted) {
              _exitCompleter.completeError(err);
            }
            unawaited(_runCloseHook());
          });
    } else if (pty != null) {
      _ptySub = pty.output.listen((data) {
        _appendBytes(data);
        pty.ackRead();
      }, onError: _onError);
      pty.exitCode
          .then((code) {
            _timeoutTimer?.cancel();
            _exitCode = code;
            if (!_exitCompleter.isCompleted) {
              _exitCompleter.complete(code);
            }
            _notifyWaiters();
            unawaited(_runCloseHook());
          })
          .catchError((Object err) {
            _timeoutTimer?.cancel();
            _onError(err);
            unawaited(_runCloseHook());
          });
    } else {
      // Completed / synthetic session (e.g. non-PTY remote/mobile command).
      _exitCode = initialExitCode ?? 0;
      if (!_exitCompleter.isCompleted) {
        _exitCompleter.complete(_exitCode!);
      }
      unawaited(_runCloseHook());
    }
  }

  /// Schedules automatic SIGKILL termination after [timeout].
  void setTimeout(Duration timeout) {
    _timeoutTimer?.cancel();
    if (isCompleted) return;
    _timeoutTimer = Timer(timeout, () {
      if (!isCompleted) {
        unawaited(terminate('SIGKILL'));
      }
    });
  }

  Future<void> _runCloseHook() async {
    if (_closeHookRan) return;
    _closeHookRan = true;
    final hook = _onClose;
    if (hook == null) return;
    try {
      await hook();
    } catch (_) {}
  }

  void _appendBytes(List<int> bytes) {
    if (_isClosed) return;
    try {
      final decoded = utf8.decode(bytes, allowMalformed: true);
      _appendString(decoded);
    } catch (_) {}
  }

  void _appendString(String text) {
    if (_isClosed) return;
    _buffer.write(text);
    if (_buffer.length > _maxBufferChars) {
      final excess = _buffer.length - _maxBufferChars;
      _droppedChars += excess;
      final remaining = _buffer.toString().substring(excess);
      _buffer.clear();
      _buffer.write(remaining);
    }
    _notifyWaiters();
  }

  void _onError(Object err) {
    _error = err.toString();
    _notifyWaiters();
  }

  void _notifyWaiters() {
    final waiters = List<Completer<void>>.from(_outputWaiters);
    _outputWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.complete();
      }
    }
  }

  Future<void> waitForNewOutput({
    Duration timeout = const Duration(milliseconds: 3000),
  }) async {
    if (isCompleted) return;
    final completer = Completer<void>();
    _outputWaiters.add(completer);
    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      // Return on timeout
    } finally {
      _outputWaiters.remove(completer);
    }
  }

  /// Reads buffered output starting from the given character cursor.
  Map<String, dynamic> read({int cursor = 0, int maxLength = 16000}) {
    final currentText = _buffer.toString();
    final effectiveStart = (cursor - _droppedChars).clamp(
      0,
      currentText.length,
    );
    final available = currentText.length - effectiveStart;
    final toRead = available > maxLength ? maxLength : available;
    final output = currentText.substring(
      effectiveStart,
      effectiveStart + toRead,
    );
    final nextCursor = _droppedChars + effectiveStart + toRead;
    final isTruncated =
        (available > maxLength) ||
        (_droppedChars > 0 && cursor < _droppedChars);

    return {
      'sessionId': sessionId,
      'output': output,
      'cursor': nextCursor,
      'isTruncated': isTruncated,
      'isRunning': !isCompleted,
      'exitCode': _exitCode,
      if (_error != null) 'error': _error,
    };
  }

  /// Writes text data to process or PTY standard input.
  Future<void> write(String input) async {
    if (_isClosed || isCompleted) {
      throw StateError('Cannot write to terminated shell session $sessionId');
    }
    final proc = _process;
    final pty = _ptySession;
    if (proc != null) {
      proc.stdin.write(input);
      await proc.stdin.flush();
    } else if (pty != null) {
      final bytes = Uint8List.fromList(utf8.encode(input));
      await pty.write(bytes);
    }
  }

  /// Releases pipes which cannot be drained during host shutdown (for
  /// example, inherited descriptors kept open by a detached descendant).
  /// An interrupted exit or log is recorded as unknown by the durable owner.
  Future<void> detachUnconfirmedOutput() async {
    if (isCompleted) return;
    _isClosed = true;
    _timeoutTimer?.cancel();
    if (!_outputDetached.isCompleted) _outputDetached.complete();
    final error = StateError(
      'Host could not confirm process exit and complete output',
    );
    _error = error.toString();
    if (!_exitCompleter.isCompleted) _exitCompleter.completeError(error);
    await Future.wait([
      if (_stdoutSub != null) _stdoutSub!.cancel(),
      if (_stderrSub != null) _stderrSub!.cancel(),
    ]);
    await _runCloseHook();
  }

  /// Terminates the process tree or closes PTY.
  Future<bool> terminate([String? signal]) async {
    if (persistOutput != null && _process != null) {
      // Report only the exit code actually observed. A persisted PID is never
      // used to reconnect to a process after the host exits.
      if (_processExited || isCompleted) return true;
      final force = signal?.toUpperCase() == 'SIGKILL';
      await _terminateProcessTree(_process.pid, forceKill: force);
      if (!_processExited &&
          !_process.kill(
            force ? ProcessSignal.sigkill : ProcessSignal.sigterm,
          )) {
        return false;
      }
      try {
        await done.timeout(const Duration(seconds: 3));
        return true;
      } on TimeoutException {
        return false;
      }
    }
    if (_isClosed) return true;
    _isClosed = true;
    _timeoutTimer?.cancel();

    var terminated = false;
    final proc = _process;
    final pty = _ptySession;
    final forceKill = signal?.toUpperCase() == 'SIGKILL';
    final processSignal = forceKill
        ? ProcessSignal.sigkill
        : ProcessSignal.sigterm;

    if (proc != null) {
      // Best-effort termination of child processes spawned by this process.
      if (!_processExited) {
        await _terminateProcessTree(proc.pid, forceKill: forceKill);
      }
      try {
        if (!_processExited) proc.kill(processSignal);
        terminated = true;
      } catch (_) {
        try {
          proc.kill(ProcessSignal.sigkill);
          terminated = true;
        } catch (_) {}
      }
    }

    if (pty != null) {
      try {
        await pty.close();
        terminated = true;
      } catch (_) {}
    }

    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    await _ptySub?.cancel();
    await _runCloseHook();

    if (!_exitCompleter.isCompleted) {
      _exitCode = -1;
      _exitCompleter.complete(-1);
    }
    // Cancelled subscriptions never deliver onDone.
    if (!_outputDetached.isCompleted) _outputDetached.complete();
    _notifyWaiters();

    return terminated;
  }

  static Future<void> _terminateProcessTree(
    int pid, {
    required bool forceKill,
  }) async {
    if (pid <= 0) return;
    try {
      if (Platform.isWindows) {
        await Process.run('taskkill', [
          '/PID',
          '$pid',
          '/T',
          if (forceKill) '/F',
        ]).timeout(const Duration(seconds: 2));
      } else if (Platform.isLinux || Platform.isMacOS) {
        await Process.run('pkill', [
          forceKill ? '-KILL' : '-TERM',
          '-P',
          '$pid',
        ]).timeout(const Duration(seconds: 2));
      }
    } catch (_) {
      // Best-effort child cleanup; primary process is killed directly next.
    }
  }
}

/// Service managing shell execution sessions and tools across desktop, mobile
/// sandboxes (Android/iOS), and configured remote SSH hosts.
class ShellExecutionService implements AgentShellGateway {
  ShellExecutionService({
    Map<String, Host>? hosts,
    ShellHostResolver? hostResolver,
    Future<Host> Function()? mobileLocalHostProvider,
    AgentShellGateway? remoteGateway,
    bool? isMobileOverride,
  }) : _hosts = hosts ?? const {},
       _hostResolver = hostResolver,
       _mobileLocalHostProvider = mobileLocalHostProvider,
       _remoteGateway = remoteGateway,
       _isMobileOverride = isMobileOverride;

  final Map<String, Host> _hosts;
  final ShellHostResolver? _hostResolver;
  final Future<Host> Function()? _mobileLocalHostProvider;
  final AgentShellGateway? _remoteGateway;
  final bool? _isMobileOverride;

  /// Cached mobile local host (AndroidHost / IosHost) initialized lazily.
  Future<Host>? _mobileLocalHostFuture;

  /// Active sessions mapped by sessionId.
  final Map<String, ShellSession> _sessions = {};

  /// Session IDs grouped by runId for run-scoped cleanup.
  final Map<String, List<String>> _sessionsByRunId = {};

  bool get _isMobile =>
      _isMobileOverride ?? (Platform.isAndroid || Platform.isIOS);

  static const _listHostsTool = 'list_shell_hosts';
  static const _execCommandTool = 'exec_command';
  static const _writeStdinTool = 'write_stdin';
  static const _readOutputTool = 'read_process_output';
  static const _terminateSessionTool = 'terminate_session';

  /// Canonical list of shell tool definitions exposed to agents and UI.
  static const List<ChatToolDefinition> defaultToolDefinitions = [
    ChatToolDefinition(
      name: _listHostsTool,
      description:
          'List available shell execution hosts, including the local environment '
          'and any configured remote SSH hosts.',
      parameters: {'type': 'object', 'properties': <String, dynamic>{}},
    ),
    ChatToolDefinition(
      name: _execCommandTool,
      description:
          'Execute a shell command locally or on a configured remote SSH host. '
          'Short tasks finish and return output directly; long-running tasks return a session handle.',
      parameters: {
        'type': 'object',
        'properties': {
          'command': {
            'type': 'string',
            'description': 'The command line string or executable to run.',
          },
          'args': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': 'Optional arguments list for executable.',
          },
          'lifetime': {
            'type': 'string',
            'enum': ['run', 'task', 'session'],
            'description':
                'Use task for a goal-owned process, or session only with an explicit user grant. The default is run.',
          },
          'workingDirectory': {
            'type': 'string',
            'description': 'Optional working directory.',
          },
          'host': {
            'type': 'string',
            'description':
                'Target host ID ("local" or a configured SSH host ID/name from list_shell_hosts). '
                'Defaults to "local".',
          },
          'pty': {
            'type': 'boolean',
            'description':
                'Whether to run in an interactive PTY session. Defaults to false.',
          },
          'waitForOutput': {
            'type': 'integer',
            'description':
                'Milliseconds to wait for execution to complete before backgrounding (default 3000ms).',
          },
          'timeout': {
            'type': 'integer',
            'description': 'Optional execution deadline in milliseconds.',
          },
        },
        'required': ['command'],
      },
    ),
    ChatToolDefinition(
      name: _writeStdinTool,
      description:
          'Write input data to standard input of an active shell session.',
      parameters: {
        'type': 'object',
        'properties': {
          'sessionId': {
            'type': 'string',
            'description': 'The active shell session ID.',
          },
          'input': {
            'type': 'string',
            'description': 'Input string to write to standard input.',
          },
          'waitForOutput': {
            'type': 'integer',
            'description':
                'Milliseconds to wait for response output after writing (default 1000ms).',
          },
        },
        'required': ['sessionId', 'input'],
      },
    ),
    ChatToolDefinition(
      name: _readOutputTool,
      description:
          'Read incremental output from an active or completed shell session using an output cursor.',
      parameters: {
        'type': 'object',
        'properties': {
          'sessionId': {
            'type': 'string',
            'description': 'The shell session ID.',
          },
          'cursor': {
            'type': 'integer',
            'description':
                'Character cursor offset from which to read output (default 0).',
          },
          'maxLength': {
            'type': 'integer',
            'description':
                'Maximum characters of output to return (default 16000).',
          },
          'waitForOutput': {
            'type': 'integer',
            'description':
                'Milliseconds to wait for new output if buffer is empty.',
          },
        },
        'required': ['sessionId'],
      },
    ),
    ChatToolDefinition(
      name: _terminateSessionTool,
      description:
          'Terminate an active shell execution session and cleanup its process tree.',
      parameters: {
        'type': 'object',
        'properties': {
          'sessionId': {
            'type': 'string',
            'description': 'The shell session ID to terminate.',
          },
          'signal': {
            'type': 'string',
            'description': 'Optional termination signal (SIGTERM, SIGKILL).',
          },
        },
        'required': ['sessionId'],
      },
    ),
  ];

  bool handlesTool(String toolName) => const {
    _listHostsTool,
    _execCommandTool,
    _writeStdinTool,
    _readOutputTool,
    _terminateSessionTool,
  }.contains(toolName);

  List<ChatToolDefinition> get toolDefinitions => defaultToolDefinitions;

  @override
  Future<Map<String, dynamic>> executeShellTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String runId,
    required String sessionId,
    CancelToken? cancelToken,
  }) async {
    final result = await executeTool(
      toolName: toolName,
      arguments: arguments,
      runId: runId,
      sessionId: sessionId,
      cancelToken: cancelToken,
    );
    return result is Map<String, dynamic> ? result : {'result': result};
  }

  /// Executes shell tools through the gateway (or forwards to [_remoteGateway]).
  Future<dynamic> executeTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    required String runId,
    required String sessionId,
    CancelToken? cancelToken,
  }) async {
    final remote = _remoteGateway;
    if (remote != null) {
      return remote.executeShellTool(
        toolName: toolName,
        arguments: arguments,
        runId: runId,
        sessionId: sessionId,
        cancelToken: cancelToken,
      );
    }

    switch (toolName) {
      case _listHostsTool:
        return _listHosts();
      case _execCommandTool:
        return _execCommand(arguments, runId, cancelToken);
      case _writeStdinTool:
        return _writeStdin(arguments, runId);
      case _readOutputTool:
        return _readOutput(arguments, runId);
      case _terminateSessionTool:
        return _terminateSession(arguments, runId);
      default:
        return {'error': 'Unknown shell tool: $toolName'};
    }
  }

  Future<Map<String, dynamic>> _listHosts() async {
    final descriptors = <Map<String, dynamic>>[];

    final localSupported = !_isMobile || _mobileLocalHostProvider != null;
    if (localSupported) {
      descriptors.add(
        ShellHostDescriptor(
          id: 'local',
          name: _localHostDisplayName(),
          type: 'local',
          platform: Platform.operatingSystem,
          ptySupported: !Platform.isIOS,
        ).toJson(),
      );
    }

    for (final entry in _hosts.entries) {
      descriptors.add(
        ShellHostDescriptor(
          id: entry.key,
          name: entry.key,
          type: 'configured',
          ptySupported: true,
        ).toJson(),
      );
    }

    final resolver = _hostResolver;
    if (resolver != null) {
      try {
        final dynamicHosts = await resolver.listHosts();
        for (final host in dynamicHosts) {
          descriptors.add(host.toJson());
        }
      } catch (e) {
        return {
          'hosts': descriptors,
          'warning': 'Failed to load configured SSH hosts: $e',
        };
      }
    }

    return {'hosts': descriptors};
  }

  String _localHostDisplayName() {
    if (Platform.isAndroid) return 'Local (Android Sandbox)';
    if (Platform.isIOS) return 'Local (iOS Sandbox)';
    return 'Local (${Platform.operatingSystem})';
  }

  Future<Host> _getMobileLocalHost() {
    final provider = _mobileLocalHostProvider!;
    return _mobileLocalHostFuture ??= provider().catchError((Object err) {
      _mobileLocalHostFuture = null;
      throw err;
    });
  }

  Future<dynamic> _execCommand(
    Map<String, dynamic> args,
    String runId,
    CancelToken? cancelToken,
  ) async {
    final command = args['command'] as String;
    final cmdArgs = (args['args'] as List?)?.cast<String>();
    final workingDir = (args['workingDirectory'] as String?)?.trim();
    final effectiveWorkingDir = (workingDir != null && workingDir.isNotEmpty)
        ? workingDir
        : null;
    final rawHost = (args['host'] as String?)?.trim();
    final host = (rawHost == null || rawHost.isEmpty) ? 'local' : rawHost;
    final isPty = args['pty'] == true;
    final waitForOutputMs = (args['waitForOutput'] as num?)?.toInt() ?? 3000;
    final timeoutMs = (args['timeout'] as num?)?.toInt();

    final newSessionId = 'sh_${DateTime.now().microsecondsSinceEpoch}';

    try {
      if (host == 'local') {
        if (_isMobile) {
          if (_mobileLocalHostProvider == null) {
            return {
              'error':
                  'Local shell execution is not supported on mobile platforms. '
                  'Use remote SSH hosts instead.',
              'host': host,
              'supported': false,
            };
          }
          final mobileHost = await _getMobileLocalHost();
          return await _execOnHost(
            targetHost: mobileHost,
            hostId: 'local',
            disconnectOnClose: false,
            sessionId: newSessionId,
            runId: runId,
            command: command,
            cmdArgs: cmdArgs,
            workingDir: effectiveWorkingDir,
            isPty: isPty,
            waitForOutputMs: waitForOutputMs,
            timeoutMs: timeoutMs,
            cancelToken: cancelToken,
          );
        }

        // Desktop local execution
        Process? process;
        ExecutionSession? ptySession;
        if (isPty) {
          final localHost = LocalHost(workingDirectory: effectiveWorkingDir);
          ptySession = await localHost.shell();
          if (command.isNotEmpty) {
            await ptySession.write(
              Uint8List.fromList(utf8.encode('$command\n')),
            );
          }
        } else {
          process = await startLocalShellProcess(
            command,
            cmdArgs,
            effectiveWorkingDir,
          );
        }

        return await _startAndAwaitSession(
          sessionId: newSessionId,
          runId: runId,
          command: command,
          host: host,
          isPty: isPty,
          process: process,
          ptySession: ptySession,
          waitForOutputMs: waitForOutputMs,
          timeoutMs: timeoutMs,
          cancelToken: cancelToken,
        );
      }

      // Remote / named host execution: resolve from static map or dynamic resolver.
      ResolvedShellHost? resolved;
      if (_hosts.containsKey(host)) {
        resolved = ResolvedShellHost(id: host, host: _hosts[host]!);
      } else if (_hostResolver != null) {
        resolved = await _hostResolver.resolveHost(host);
      }

      if (resolved == null) {
        return {
          'error':
              'Unknown shell host: $host. Call list_shell_hosts to see available hosts.',
          'host': host,
          'status': 'failed',
        };
      }

      return await _execOnHost(
        targetHost: resolved.host,
        hostId: resolved.id,
        disconnectOnClose: resolved.disconnectOnClose,
        sessionId: newSessionId,
        runId: runId,
        command: command,
        cmdArgs: cmdArgs,
        workingDir: effectiveWorkingDir,
        isPty: isPty,
        waitForOutputMs: waitForOutputMs,
        timeoutMs: timeoutMs,
        cancelToken: cancelToken,
      );
    } catch (e) {
      return {
        'error': 'Failed to execute command: $e',
        'command': command,
        'host': host,
        'status': 'failed',
      };
    }
  }

  Future<Map<String, dynamic>> _execOnHost({
    required Host targetHost,
    required String hostId,
    required bool disconnectOnClose,
    required String sessionId,
    required String runId,
    required String command,
    required List<String>? cmdArgs,
    required String? workingDir,
    required bool isPty,
    required int waitForOutputMs,
    required int? timeoutMs,
    required CancelToken? cancelToken,
  }) async {
    if (isPty) {
      ExecutionSession ptySession;
      try {
        if (targetHost case final DirectoryShellHost dirHost
            when workingDir != null) {
          ptySession = await dirHost.shellIn(workingDir);
        } else {
          ptySession = await targetHost.shell();
          if (workingDir != null) {
            await ptySession.write(
              Uint8List.fromList(
                utf8.encode('cd -- ${_posixQuote(workingDir)}\n'),
              ),
            );
          }
        }
        if (command.isNotEmpty) {
          await ptySession.write(Uint8List.fromList(utf8.encode('$command\n')));
        }
      } catch (_) {
        if (disconnectOnClose) {
          try {
            await targetHost.disconnect();
          } catch (_) {}
        }
        rethrow;
      }

      return _startAndAwaitSession(
        sessionId: sessionId,
        runId: runId,
        command: command,
        host: hostId,
        isPty: true,
        ptySession: ptySession,
        onClose: disconnectOnClose ? targetHost.disconnect : null,
        waitForOutputMs: waitForOutputMs,
        timeoutMs: timeoutMs,
        cancelToken: cancelToken,
      );
    }

    // Non-PTY execution on AndroidHost, IosHost, SSHHost, or custom Host.
    try {
      final Future<ExecutionResult> execFuture;
      if (targetHost is AndroidHost) {
        if (cmdArgs != null && cmdArgs.isNotEmpty) {
          if (workingDir != null) {
            execFuture = targetHost.execute(
              '/bin/sh',
              args: [
                '-c',
                r'cd -- "$1" && shift && exec "$@"',
                '_',
                workingDir,
                command,
                ...cmdArgs,
              ],
            );
          } else {
            execFuture = targetHost.execute(command, args: cmdArgs);
          }
        } else {
          final shellCmd = workingDir != null
              ? 'cd -- ${_posixQuote(workingDir)} && $command'
              : command;
          execFuture = targetHost.execute('/bin/sh', args: ['-c', shellCmd]);
        }
      } else if (targetHost is IosHost) {
        // ios_system executes commands directly inside the app sandbox.
        final shellCmd = workingDir != null
            ? 'cd ${_posixQuote(workingDir)} ; $command'
            : command;
        execFuture = targetHost.execute(shellCmd, args: cmdArgs ?? const []);
      } else if (targetHost is SSHHost) {
        final fullCommand = _buildPosixCommand(
          command: command,
          args: cmdArgs,
          workingDir: workingDir,
        );
        execFuture = targetHost.execute(fullCommand);
      } else {
        // Custom/mock Host implementation.
        execFuture = targetHost.execute(command, args: cmdArgs ?? const []);
      }

      Future<ExecutionResult> guarded = execFuture;
      if (timeoutMs != null && timeoutMs > 0) {
        guarded = guarded.timeout(
          Duration(milliseconds: timeoutMs),
          onTimeout: () {
            if (disconnectOnClose) {
              unawaited(targetHost.disconnect());
            }
            throw TimeoutException(
              'Command timed out after ${timeoutMs}ms',
              Duration(milliseconds: timeoutMs),
            );
          },
        );
      }
      if (cancelToken != null) {
        unawaited(
          cancelToken.whenCancel.then((_) {
            if (disconnectOnClose) {
              unawaited(targetHost.disconnect());
            }
          }),
        );
      }

      final res = await guarded;
      final combinedOutput =
          res.stdout + (res.stderr.isNotEmpty ? '\n${res.stderr}' : '');

      // Record completed session so cursor-based read_process_output works uniformly.
      final session = ShellSession(
        sessionId: sessionId,
        runId: runId,
        command: command,
        host: hostId,
        isPty: false,
        startedAt: DateTime.now(),
        initialOutput: combinedOutput,
        initialExitCode: res.exitCode,
      );
      _sessions[sessionId] = session;
      _sessionsByRunId.putIfAbsent(runId, () => []).add(sessionId);

      final readResult = session.read();
      return {
        'sessionId': sessionId,
        'host': hostId,
        'status': 'completed',
        'output': readResult['output'],
        'cursor': readResult['cursor'],
        'exitCode': res.exitCode,
        'isTruncated': readResult['isTruncated'],
        'isRunning': false,
      };
    } finally {
      if (disconnectOnClose) {
        try {
          await targetHost.disconnect();
        } catch (_) {}
      }
    }
  }

  Future<Map<String, dynamic>> _startAndAwaitSession({
    required String sessionId,
    required String runId,
    required String command,
    required String host,
    required bool isPty,
    Process? process,
    ExecutionSession? ptySession,
    Future<void> Function()? onClose,
    required int waitForOutputMs,
    required int? timeoutMs,
    required CancelToken? cancelToken,
  }) async {
    final session = ShellSession(
      sessionId: sessionId,
      runId: runId,
      command: command,
      host: host,
      isPty: isPty,
      startedAt: DateTime.now(),
      process: process,
      ptySession: ptySession,
      onClose: onClose,
    );

    _sessions[sessionId] = session;
    _sessionsByRunId.putIfAbsent(runId, () => []).add(sessionId);

    if (timeoutMs != null && timeoutMs > 0) {
      session.setTimeout(Duration(milliseconds: timeoutMs));
    }

    if (cancelToken != null) {
      if (cancelToken.isCancelled) {
        await session.terminate('SIGTERM');
      } else {
        unawaited(
          cancelToken.whenCancel.then((_) {
            if (!session.isCompleted) {
              unawaited(session.terminate('SIGTERM'));
            }
          }),
        );
      }
    }

    // Wait up to waitForOutputMs for process to complete or produce initial output
    if (waitForOutputMs > 0 && !session.isCompleted) {
      final waitFuture = session.done;
      final timeoutFuture = Future<void>.delayed(
        Duration(milliseconds: waitForOutputMs),
      );
      await Future.any([waitFuture, timeoutFuture]);
    }

    final readResult = session.read();

    if (session.isCompleted) {
      return {
        'sessionId': sessionId,
        'host': host,
        'status': 'completed',
        'output': readResult['output'],
        'cursor': readResult['cursor'],
        'exitCode': session.exitCode,
        'isTruncated': readResult['isTruncated'],
        'isRunning': false,
      };
    } else {
      return {
        'sessionId': sessionId,
        'host': host,
        'status': 'running',
        'output': readResult['output'],
        'cursor': readResult['cursor'],
        'isTruncated': readResult['isTruncated'],
        'isRunning': true,
      };
    }
  }

  static String _posixQuote(String value) =>
      "'${value.replaceAll("'", r"'\''")}'";

  static String _buildPosixCommand({
    required String command,
    List<String>? args,
    String? workingDir,
  }) {
    final body = (args != null && args.isNotEmpty)
        ? [_posixQuote(command), ...args.map(_posixQuote)].join(' ')
        : command;
    if (workingDir != null && workingDir.isNotEmpty) {
      return 'cd -- ${_posixQuote(workingDir)} && $body';
    }
    return body;
  }

  Future<dynamic> _writeStdin(Map<String, dynamic> args, String runId) async {
    final sessionId = args['sessionId'] as String;
    final input = args['input'] as String;
    final waitForOutputMs = (args['waitForOutput'] as num?)?.toInt() ?? 1000;

    final session = _sessions[sessionId];
    if (session == null) {
      return {'error': 'Shell session $sessionId not found'};
    }
    if (session.runId != runId) {
      return {'error': 'Shell session $sessionId belongs to a different run'};
    }

    try {
      await session.write(input);
      if (waitForOutputMs > 0) {
        await session.waitForNewOutput(
          timeout: Duration(milliseconds: waitForOutputMs),
        );
      }
      return {
        'sessionId': sessionId,
        'status': 'written',
        'isCompleted': session.isCompleted,
      };
    } catch (e) {
      return {'error': 'Failed to write to stdin: $e'};
    }
  }

  Future<dynamic> _readOutput(Map<String, dynamic> args, String runId) async {
    final sessionId = args['sessionId'] as String;
    final cursor = (args['cursor'] as num?)?.toInt() ?? 0;
    final maxLength = (args['maxLength'] as num?)?.toInt() ?? 16000;
    final waitForOutputMs = (args['waitForOutput'] as num?)?.toInt();

    final session = _sessions[sessionId];
    if (session == null) {
      return {'error': 'Shell session $sessionId not found'};
    }
    if (session.runId != runId) {
      return {'error': 'Shell session $sessionId belongs to a different run'};
    }

    if (waitForOutputMs != null &&
        waitForOutputMs > 0 &&
        !session.isCompleted) {
      await session.waitForNewOutput(
        timeout: Duration(milliseconds: waitForOutputMs),
      );
    }

    return session.read(cursor: cursor, maxLength: maxLength);
  }

  Future<dynamic> _terminateSession(
    Map<String, dynamic> args,
    String runId,
  ) async {
    final sessionId = args['sessionId'] as String;
    final signal = args['signal'] as String?;

    final session = _sessions[sessionId];
    if (session == null) {
      return {'error': 'Shell session $sessionId not found'};
    }
    if (session.runId != runId) {
      return {'error': 'Shell session $sessionId belongs to a different run'};
    }

    final terminated = await session.terminate(signal);
    return {
      'sessionId': sessionId,
      'status': 'terminated',
      'terminated': terminated,
      'exitCode': session.exitCode,
    };
  }

  @override
  Future<void> cleanupShellRun(String runId) => cleanupRun(runId);

  /// Clean up all sessions owned by the given run.
  Future<void> cleanupRun(String runId) async {
    final remote = _remoteGateway;
    if (remote != null) {
      try {
        await remote.cleanupShellRun(runId);
      } catch (_) {
        // Best-effort during teardown when bridge may already be closed.
      }
      return;
    }

    final sessionIds = _sessionsByRunId.remove(runId);
    if (sessionIds != null) {
      for (final id in sessionIds) {
        final session = _sessions.remove(id);
        if (session != null && !session.isCompleted) {
          await session.terminate();
        }
      }
    }
  }

  /// Terminates all active sessions across all runs and disconnects cached hosts.
  Future<void> dispose() async {
    final runIds = _sessionsByRunId.keys.toList(growable: false);
    for (final runId in runIds) {
      await cleanupRun(runId);
    }
    for (final session in _sessions.values.toList(growable: false)) {
      if (!session.isCompleted) {
        await session.terminate();
      }
    }
    _sessions.clear();
    _sessionsByRunId.clear();

    final mobileHostFuture = _mobileLocalHostFuture;
    _mobileLocalHostFuture = null;
    if (mobileHostFuture != null) {
      try {
        final host = await mobileHostFuture;
        await host.disconnect();
      } catch (_) {}
    }
  }
}
