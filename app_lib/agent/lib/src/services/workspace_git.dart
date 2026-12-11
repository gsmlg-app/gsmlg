import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Bounded, read-only Git views of the selected project. No external diff
/// drivers, text conversion filters or repository-provided filesystem monitor.
class WorkspaceGit {
  static Future<String> inspect(
    String root, {
    bool patch = false,
    List<String> exclude = const [],
  }) async {
    if (Platform.isIOS || Platform.isAndroid) {
      throw UnsupportedError('Git views require a desktop host');
    }
    Future<String> git(List<String> args) async {
      final process = await Process.start(
        'git',
        [
          '--no-pager',
          '--no-optional-locks',
          '-c',
          'core.fsmonitor=false',
          '-C',
          root,
          ...args,
        ],
        environment: {'GIT_TERMINAL_PROMPT': '0', 'GIT_OPTIONAL_LOCKS': '0'},
      );
      const limit = 64 * 1024;
      var truncated = false;
      var timedOut = false;
      final out = BytesBuilder(copy: false);
      final err = BytesBuilder(copy: false);
      void collect(BytesBuilder builder, List<int> bytes) {
        final count = min(bytes.length, limit - builder.length);
        if (count > 0) builder.add(bytes.sublist(0, count));
        if (count < bytes.length && !truncated) {
          truncated = true;
          process.kill(ProcessSignal.sigkill);
        }
      }

      final timer = Timer(const Duration(seconds: 5), () {
        timedOut = true;
        process.kill(ProcessSignal.sigkill);
      });
      try {
        final (code, _, _) = await (
          process.exitCode,
          process.stdout.forEach((b) => collect(out, b)),
          process.stderr.forEach((b) => collect(err, b)),
        ).wait;
        if (timedOut) throw TimeoutException('Git query exceeded 5 seconds');
        if (code != 0 && !truncated) {
          throw ProcessException(
            'git',
            args,
            utf8.decode(err.takeBytes(), allowMalformed: true),
            code,
          );
        }
        final text = utf8.decode(out.takeBytes(), allowMalformed: true);
        return truncated ? '$text\n…' : text;
      } finally {
        timer.cancel();
      }
    }

    final paths = [
      '--',
      '.',
      for (final path in exclude) ':(exclude,icase,literal)$path',
    ];
    if (!patch) {
      return git([
        'status',
        '--porcelain=v1',
        '--branch',
        '--untracked-files=normal',
        '--ignore-submodules=all',
        ...paths,
      ]);
    }
    final args = [
      '--no-ext-diff',
      '--no-textconv',
      '--no-color',
      '--relative',
      '--ignore-submodules=all',
      ...paths,
    ];
    final staged = await git(['diff', '--cached', ...args]);
    final unstaged = await git(['diff', ...args]);
    return [
      if (staged.isNotEmpty) staged,
      if (unstaged.isNotEmpty) unstaged,
    ].join('\n');
  }
}
