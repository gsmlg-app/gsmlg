import 'package:test/test.dart';

import '../../tools/analyze_flutter.dart';

void main() {
  test('recognizes only the Flutter UI package transition', () {
    for (final ui in ['material', 'cupertino']) {
      final package = 'package:${ui}_ui/${ui}_ui.dart';
      final delegate =
          'Global${ui[0].toUpperCase()}${ui.substring(1)}Localizations';
      for (final entry in {
        'package:flutter/$ui.dart': package,
        delegate: '$delegate from $package',
      }.entries) {
        final notice =
            "'${entry.key}' is deprecated and shouldn't be used. "
            'Use ${entry.value} instead. (lib/example.dart:1:1)';
        expect(isSdkMigrationNotice('[info] $notice'), isTrue);
        expect(isSdkMigrationNotice('[warning] $notice'), isFalse);
        expect(isSdkMigrationNotice('[error] $notice'), isFalse);
      }
    }
  });

  test('other infos, deprecations and unknown output still fail', () {
    for (final line in [
      '[info] Avoid print calls in production code',
      "[info] 'FlatButton' is deprecated and shouldn't be used. Use TextButton instead.",
      "[info] 'package:flutter/material.dart' is deprecated and shouldn't be used. Use another library instead.",
      'Unexpected report format',
    ]) {
      expect(isSdkMigrationNotice(line), isFalse);
    }
  });
}
