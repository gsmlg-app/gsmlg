import 'dart:convert';

import 'package:accounts_bloc/accounts_bloc.dart';
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_knowledge/app_knowledge.dart';
import 'package:app_locale/app_locale.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:audio_bloc/audio_bloc.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:duskmoon_settings/duskmoon_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/screens/service/gao_knowledge/gao_knowledge_screen.dart';
import 'package:gsmlg/screens/settings/gao_knowledge_settings_screen.dart';
import 'package:gsmlg/screens/settings/settings_routes.dart';
import 'package:gsmlg/screens/settings/settings_screen.dart';
import 'package:gsmlg/screens/sign/auth_screen.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theme_bloc/theme_bloc.dart';

void main() {
  group('SettingsScreen', () {
    late AppDatabase database;
    late SharedPreferences sharedPreferences;
    late _MemoryVaultRepository vault;
    late ToolExecutor toolExecutor;
    late DmThemeBloc themeBloc;
    late AccountsBloc accountsBloc;
    late ChatSettingsBloc chatSettingsBloc;
    late GemmaModelBloc gemmaModelBloc;
    late AudioSettingsBloc audioSettingsBloc;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sharedPreferences = await SharedPreferences.getInstance();
      database = AppDatabase.forTesting();
      vault = _MemoryVaultRepository();
      toolExecutor = ToolExecutor(database: database, vault: vault);
      themeBloc = DmThemeBloc(prefs: sharedPreferences);
      accountsBloc = AccountsBloc(database: database, vault: vault);
      chatSettingsBloc = ChatSettingsBloc(
        repository: ChatStorageRepository(database),
        preferences: sharedPreferences,
        agentRepository: AgentRepository(database),
      );
      gemmaModelBloc = GemmaModelBloc(
        repository: GemmaRepository(),
        preferences: sharedPreferences,
      );
      audioSettingsBloc = AudioSettingsBloc(preferences: sharedPreferences);
    });

    tearDown(() async {
      await audioSettingsBloc.close();
      await gemmaModelBloc.close();
      await chatSettingsBloc.close();
      await accountsBloc.close();
      await themeBloc.close();
      await database.close();
      await sharedPreferences.clear();
    });

    testWidgets('renders core settings options', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(SliverAppBar), findsOneWidget);
      expect(find.text('App Setting'), findsAtLeastNWidgets(1));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.brightness_medium), findsOneWidget);
      expect(find.byIcon(Icons.palette), findsOneWidget);
      expect(find.byIcon(Icons.api), findsOneWidget);
    });

    testWidgets('shows Agent under Chat and preserves AI Model options', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await sharedPreferences.setStringList('remote_mcp_profiles', [
        '{"id":"docs","name":"Docs MCP","url":"https://mcp.example.com/http","transport":"http","enabled":true,"accountId":null}',
      ]);

      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );

      final sections = tester
          .widget<SettingsList>(find.byType(SettingsList))
          .sections;
      final aiModelsSection = sections[1];
      final chatSection = sections[2];

      expect((aiModelsSection.title as Text).data, 'AI Models');
      expect(
        aiModelsSection.tiles
            .cast<SettingsTile>()
            .map((tile) => (tile.title as Text).data)
            .toList(),
        [
          'Local Models',
          'Remote Models',
          'Local Tools',
          'Remote Tools',
          'Audio Settings',
        ],
      );
      expect((chatSection.title as Text).data, 'Chat');
      expect(
        chatSection.tiles
            .cast<SettingsTile>()
            .map((tile) => (tile.title as Text).data)
            .toList(),
        ['Agent'],
      );
      expect(find.text('Agent'), findsOneWidget);
      expect(find.text('0 agents configured'), findsOneWidget);
      expect(find.text('Remote Tools'), findsOneWidget);
      expect(
        (aiModelsSection.tiles[3] as SettingsTile).leading,
        isA<Icon>().having((icon) => icon.icon, 'icon', Icons.hub_outlined),
      );
      expect(find.text('1 service configured'), findsOneWidget);
      expect(
        (aiModelsSection.tiles.last as SettingsTile).leading,
        isA<Icon>().having((icon) => icon.icon, 'icon', Icons.graphic_eq),
      );
      expect(find.text('Audio Settings'), findsOneWidget);
      expect(find.text('Backplane'), findsWidgets);
    });

    testWidgets('shows Backplane after Service Accounts and navigates', (
      WidgetTester tester,
    ) async {
      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );

      final accountSection = tester
          .widget<SettingsList>(find.byType(SettingsList))
          .sections
          .first;
      expect(
        accountSection.tiles
            .cast<SettingsTile>()
            .map((tile) => (tile.title as Text).data)
            .toList(),
        ['GSMLG Backend', 'Service Accounts', 'Backplane', 'GaoKnowledge'],
      );

      await tester.tap(find.text('Backplane').first);
      await tester.pumpAndSettle();

      expect(find.text('Backplane route'), findsOneWidget);
    });

    testWidgets('opens the GSMLG Backend account screen', (tester) async {
      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );
      await tester.tap(find.text('GSMLG Backend'));
      await tester.pumpAndSettle();
      expect(find.text('Backend route'), findsOneWidget);
    });

    testWidgets('opens GaoKnowledge from Account', (tester) async {
      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );
      await tester.tap(find.text('GaoKnowledge'));
      await tester.pumpAndSettle();
      expect(find.text('GaoKnowledge route'), findsOneWidget);
    });

    testWidgets('navigates to Agent from the Chat section', (
      WidgetTester tester,
    ) async {
      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agent'));
      await tester.pumpAndSettle();

      expect(find.text('Agent route'), findsOneWidget);
    });

    testWidgets('shows Audio Settings in AI Models and navigates', (
      WidgetTester tester,
    ) async {
      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );

      await tester.ensureVisible(find.text('Audio Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Audio Settings'));
      await tester.pumpAndSettle();

      expect(find.text('AudioSettings route'), findsOneWidget);
    });

    testWidgets('shows Activity Monitor under Device and navigates', (
      WidgetTester tester,
    ) async {
      await _pumpScreen(
        tester,
        sharedPreferences: sharedPreferences,
        toolExecutor: toolExecutor,
        themeBloc: themeBloc,
        accountsBloc: accountsBloc,
        chatSettingsBloc: chatSettingsBloc,
        gemmaModelBloc: gemmaModelBloc,
        audioSettingsBloc: audioSettingsBloc,
      );

      final deviceSection = tester
          .widget<SettingsList>(find.byType(SettingsList))
          .sections
          .last;
      expect((deviceSection.title as Text).data, 'Device');
      expect(
        deviceSection.tiles.cast<SettingsTile>().map(
          (tile) => (tile.title as Text).data,
        ),
        contains('Activity Monitor'),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activity Monitor'));
      await tester.pumpAndSettle();
      expect(find.text('Activity Monitor route'), findsOneWidget);
    });
  });
  testWidgets(
    'GaoKnowledge settings manage the service replica and its vault entry',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(closeStreamsSynchronously: true);
      addTearDown(database.close);
      final vault = _MemoryVaultRepository();
      final repo = KnowledgeRepository(database: database, vault: vault);
      addTearDown(repo.dispose);
      final bloc = KnowledgeBloc(repository: repo);
      addTearDown(bloc.close);
      final router = GoRouter(
        initialLocation: '/settings/gao-knowledge',
        routes: [
          GoRoute(
            path: SettingsScreen.path,
            builder: (_, _) => const SizedBox.shrink(),
            routes: settingsRoutes().routes,
          ),
          GoRoute(
            path: '/library',
            builder: (_, _) => const GaoKnowledgeScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        BlocProvider.value(
          value: bloc,
          child: MaterialApp.router(
            localizationsDelegates: AppLocale.localizationsDelegates,
            supportedLocales: AppLocale.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GaoKnowledgeSettingsScreen), findsOneWidget);
      await tester.tap(find.text('Add connection'));
      await tester.pumpAndSettle();

      Future<void> fill(String field, String value) async {
        final input = find.byKey(Key('knowledge-$field'));
        await tester.ensureVisible(input);
        await tester.enterText(input, value);
      }

      Future<void> saveCredentials(String suffix) async {
        for (final field in ['token', 'access', 'secret']) {
          await fill(field, 'test-$field-$suffix');
        }
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      }

      await fill('name', 'Team library');
      await fill('bundle', 'team');
      await fill('admin', 'https://admin.invalid');
      await fill('s3', 'https://objects.invalid');
      await saveCredentials('first');
      expect(find.text('Team library'), findsOneWidget);
      final id = bloc.state.replicas.single.id;
      final key = 'gao_knowledge_$id';
      expect(
        jsonDecode((await vault.read(key: key))!)['token'],
        'test-token-first',
      );

      await tester.tap(find.text('Team library'));
      await tester.pumpAndSettle();
      expect(find.text('Update credentials'), findsOneWidget);
      expect(find.byKey(const Key('knowledge-admin')), findsNothing);
      for (final field in ['token', 'access', 'secret']) {
        final input = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(Key('knowledge-$field')),
            matching: find.byType(TextField),
          ),
        );
        expect(input.obscureText, isTrue);
        expect(input.controller!.text, isEmpty);
      }
      await saveCredentials('second');
      expect(bloc.state.replicas.single.id, id);
      expect(
        jsonDecode((await vault.read(key: key))!),
        containsPair('secretKey', 'test-secret-second'),
      );

      await tester.tap(find.byTooltip('Show menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(await vault.containsKey(key: key), isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
      await tester.pumpAndSettle();
      expect(await vault.containsKey(key: key), isFalse);
      expect(bloc.state.replicas.single.connected, isFalse);

      router.go('/library');
      await tester.pumpAndSettle();
      expect(find.text('Team library'), findsOneWidget);
      expect(find.textContaining('Disconnected'), findsOneWidget);
    },
  );
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required SharedPreferences sharedPreferences,
  required ToolExecutor toolExecutor,
  required DmThemeBloc themeBloc,
  required AccountsBloc accountsBloc,
  required ChatSettingsBloc chatSettingsBloc,
  required GemmaModelBloc gemmaModelBloc,
  required AudioSettingsBloc audioSettingsBloc,
}) {
  final router = GoRouter(
    initialLocation: SettingsScreen.path,
    routes: [
      GoRoute(
        path: SettingsScreen.path,
        name: SettingsScreen.name,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: AuthScreen.path,
        name: AuthScreen.name,
        builder: (context, state) => const Text('Backend route'),
      ),
      GoRoute(
        path: '/test/account',
        name: 'Account',
        builder: (context, state) => const Text('Account route'),
      ),
      GoRoute(
        path: '/test/gao-knowledge',
        name: GaoKnowledgeSettingsScreen.name,
        builder: (context, state) => const Text('GaoKnowledge route'),
      ),
      GoRoute(
        path: '/test/backplane',
        name: 'Backplane',
        builder: (context, state) => const Text('Backplane route'),
      ),
      GoRoute(
        path: '/test/chat-agents',
        name: 'Agents',
        builder: (context, state) => const Text('Agent route'),
      ),
      GoRoute(
        path: '/test/audio',
        name: 'AudioSettings',
        builder: (context, state) => const Text('AudioSettings route'),
      ),
      GoRoute(
        path: '/test/activity-monitor',
        name: 'Activity Monitor',
        builder: (context, state) => const Text('Activity Monitor route'),
      ),
    ],
  );
  addTearDown(router.dispose);

  return tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<SharedPreferences>.value(value: sharedPreferences),
        RepositoryProvider<ToolExecutor>.value(value: toolExecutor),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<DmThemeBloc>.value(value: themeBloc),
          BlocProvider<AccountsBloc>.value(value: accountsBloc),
          BlocProvider<ChatSettingsBloc>.value(value: chatSettingsBloc),
          BlocProvider<GemmaModelBloc>.value(value: gemmaModelBloc),
          BlocProvider<AudioSettingsBloc>.value(value: audioSettingsBloc),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocale.localizationsDelegates,
          supportedLocales: AppLocale.supportedLocales,
          routerConfig: router,
        ),
      ),
    ),
  );
}

class _MemoryVaultRepository implements VaultRepository {
  final _values = <String, String>{};

  @override
  Future<bool> containsKey({required String key}) async {
    return _values.containsKey(key);
  }

  @override
  Future<void> delete({required String key}) async {
    _values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _values.clear();
  }

  @override
  Future<String?> read({required String key}) async {
    return _values[key];
  }

  @override
  Future<Map<String, String>> readAll() async {
    return Map.unmodifiable(_values);
  }

  @override
  Future<void> write({required String key, required String value}) async {
    _values[key] = value;
  }
}
