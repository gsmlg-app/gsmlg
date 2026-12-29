import 'dart:io';

// Flutter 3.50 still ships the UI types used by Duskmoon and gen-l10n.
// Keep these migration notices visible until the workspace and its plugins
// can switch to the standalone Material and Cupertino packages together.
bool isSdkMigrationNotice(String line) {
  const replacements = {
    'package:flutter/material.dart': 'package:material_ui/material_ui.dart',
    'package:flutter/cupertino.dart': 'package:cupertino_ui/cupertino_ui.dart',
    'GlobalMaterialLocalizations':
        'GlobalMaterialLocalizations from package:material_ui/material_ui.dart',
    'GlobalCupertinoLocalizations':
        'GlobalCupertinoLocalizations from package:cupertino_ui/cupertino_ui.dart',
  };
  return replacements.entries.any(
    (entry) => line.startsWith(
      "[info] '${entry.key}' is deprecated and shouldn't be used. "
      'Use ${entry.value} instead.',
    ),
  );
}

Future<void> main() async {
  final temp = Directory.systemTemp.createTempSync('gsmlg-analyze-');
  try {
    final report = File('${temp.path}/diagnostics.txt');
    final process = await Process.start(
      'flutter',
      [
        'analyze',
        '--fatal-warnings',
        '--no-fatal-infos',
        '--write',
        report.path,
      ],
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows,
    );
    exitCode = await process.exitCode;
    if (exitCode != 0) return;

    // --write records one diagnostic per line. Keep every other info fatal.
    // A missing report or a change in the report format must fail closed.
    if (!report.readAsLinesSync().every(isSdkMigrationNotice)) {
      exitCode = 1;
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
}
