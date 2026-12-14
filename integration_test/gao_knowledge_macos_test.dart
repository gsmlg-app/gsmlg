import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:app_knowledge/app_knowledge.dart';
import 'package:app_locale/app_locale.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:duskmoon_ui/duskmoon_ui.dart' as dm;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/screens/service/service_routes.dart';
import 'package:integration_test/integration_test.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';

import 'support/gao_knowledge_loopback.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('macOS syncs an offline editor change to a second replica', (
    tester,
  ) async {
    final server = await KnowledgeLoopback.start();
    addTearDown(server.close);
    final temp = await Directory.systemTemp.createTemp('knowledge-native-');
    addTearDown(() => temp.delete(recursive: true));
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final vault = SecureStorageVaultRepository(
      namespace: temp.uri.pathSegments.where((s) => s.isNotEmpty).last,
    );
    final repo = KnowledgeRepository(
      database: db,
      vault: vault,
      applicationSupport: () async => temp,
    );
    addTearDown(repo.dispose);

    Future<String> connect(String name) async {
      final id = await repo.connect(
        name: name,
        admin: server.url,
        s3: '${server.url}/ess',
        bundle: 'team',
        token: 'loopback-token',
        accessKey: 'loopback-key',
        secretKey: 'loopback-secret',
      );
      // Remove only the test connection's secret, never enumerate the vault.
      addTearDown(() => repo.disconnect(id));
      await repo.sync(id);
      final replica = (await repo.watchReplicas().first).singleWhere(
        (r) => r.id == id,
      );
      expect(replica.error, isNull);
      expect(replica.complete, isTrue);
      expect(replica.s3Ready, isTrue);
      return id;
    }

    const name = 'Mac test replica';
    final writer = await connect(name);
    final reader = await connect('Second replica');
    expect(server.downloads, 2);
    final bloc = KnowledgeBloc(repository: repo);
    addTearDown(bloc.close);
    final router = GoRouter(
      initialLocation: '/service/gao-knowledge',
      routes: [
        // Mount production Service subroutes without starting unrelated services.
        GoRoute(
          path: '/service',
          builder: (_, _) => const SizedBox.shrink(),
          routes: serviceRoutes().routes,
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      RepositoryProvider.value(
        value: repo,
        child: BlocProvider.value(
          value: bloc,
          child: MaterialApp.router(
            theme: dm.DmThemeData.sunshine(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocale.localizationsDelegates,
            supportedLocales: AppLocale.supportedLocales,
            routerConfig: router,
          ),
        ),
      ),
    );

    Future<void> waitFor(Finder finder) async {
      final clock = Stopwatch()..start();
      while (finder.evaluate().isEmpty &&
          clock.elapsed < const Duration(seconds: 10)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(finder, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
    }

    Future<void> tap(Finder finder) async {
      await waitFor(finder);
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
    }

    await tap(find.text(name));
    await tap(find.byTooltip('Pause'));
    await waitFor(find.text('Paused'));
    server.offline = true;
    final prior = server.requests;
    await tap(find.text('docs'));
    await tap(find.text('start.md'));
    final editor = find.byKey(const Key('knowledge-editor'));
    await waitFor(editor);
    final controller = tester.widget<dm.DmCodeEditor>(editor).controller!;
    expect(controller.text, KnowledgeLoopback.initial);
    const edited = '离线保存 · macOS';
    controller.text = edited;
    await tester.pump();
    await tap(find.byKey(const Key('knowledge-save')));
    await waitFor(find.text('Pending uploads · 1'));
    expect(
      utf8.decode(await repo.read(writer, KnowledgeLoopback.path)),
      edited,
    );
    expect(
      utf8.decode(await repo.read(reader, KnowledgeLoopback.path)),
      KnowledgeLoopback.initial,
    );
    expect(server.requests, prior);

    server.offline = false;
    await tap(find.byTooltip('Resume'));
    await waitFor(find.byTooltip('Pause'));
    await tap(find.byTooltip('Sync now'));
    await waitFor(find.text('Synced at last check'));
    expect(server.uploads, 1);
    expect(server.commits, 1);
    expect(utf8.decode(server.bytes), edited);
    await repo.sync(reader);
    expect(
      utf8.decode(await repo.read(reader, KnowledgeLoopback.path)),
      edited,
    );
    await repo.sync(writer);
    expect(server.commits, 1);
    expect(server.uploads, 1);
    expect(server.downloads, 3);
    for (final replica in await repo.watchReplicas().first) {
      expect(replica.error, isNull);
      expect(replica.pending, 0);
      expect(replica.uncertain, 0);
      expect(replica.conflicts, 0);
      expect(replica.complete, isTrue);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isMacOS);
}
