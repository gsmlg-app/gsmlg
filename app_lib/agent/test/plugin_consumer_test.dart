import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('PluginConsumer', () {
    late String fixturePath;

    setUp(() async {
      final root = await Directory.systemTemp.createTemp('plugin_consumer_');
      addTearDown(() => root.delete(recursive: true));
      fixturePath = await root.resolveSymbolicLinks();

      await File(p.join(fixturePath, 'plugin.json')).writeAsString(
        jsonEncode({'name': 'backplane-example', 'version': '1.0.0'}),
      );
      await File(p.join(fixturePath, 'mcp.json')).writeAsString(
        jsonEncode({
          'mcpServers': {
            'echo': {
              'type': 'stdio',
              'command': 'python3',
              'args': [r'${PLUGIN_ROOT}/scripts/server.py'],
              'cwd': r'${PLUGIN_ROOT}',
              'env': {
                'MARKER':
                    r'${PLUGIN_ROOT}/skills/plugin-hello/references/marker.txt',
              },
            },
          },
        }),
      );
      final skill = Directory(p.join(fixturePath, 'skills', 'plugin-hello'));
      await skill.create(recursive: true);
      await File(p.join(skill.path, 'SKILL.md')).writeAsString('# Hello\n');
    });

    test('loads Plugin 1.0 fixture with variable expansion', () async {
      final consumer = PluginConsumer();
      final pkg = await consumer.loadFromDirectory(fixturePath);

      expect(pkg.manifest.name, equals('backplane-example'));
      expect(pkg.manifest.version, equals('1.0.0'));
      expect(pkg.pluginRoot, fixturePath);
      expect(pkg.skills.single.name, 'plugin-hello');
      expect(pkg.isEnabled, isTrue);

      expect(pkg.mcpServers.containsKey('echo'), isTrue);
      final echo = pkg.mcpServers['echo']!;
      expect(echo.command, equals('python3'));
      expect(echo.cwd, fixturePath);
      expect(
        p.normalize(echo.args.single),
        p.join(fixturePath, 'scripts', 'server.py'),
      );
      expect(
        p.normalize(echo.env['MARKER']!),
        p.join(
          fixturePath,
          'skills',
          'plugin-hello',
          'references',
          'marker.txt',
        ),
      );
    });

    test('pins plugin snapshot for an active run', () async {
      final consumer = PluginConsumer();
      await consumer.install(fixturePath);

      final pinned = consumer.pinPluginsForRun('run_123');
      expect(pinned.containsKey('backplane-example'), isTrue);

      // Disabling after pinning does not affect the pinned snapshot
      consumer.disable('backplane-example');
      expect(consumer.installedPlugins.first.isEnabled, isFalse);
      expect(pinned['backplane-example']!.isEnabled, isTrue);
      expect(consumer.pinPluginsForRun('run_456'), isEmpty);

      consumer.cleanupRun('run_123');
      consumer.cleanupRun('run_456');
    });
  });
}
