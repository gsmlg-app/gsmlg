import 'dart:convert';
import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/goal_screen.dart';
import 'package:integration_test/integration_test.dart';
import 'package:isolate_orchestrator/isolate_orchestrator.dart';

import '../app_lib/agent/test/support/desktop_agent_fixtures.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'desktop task form verifies a granted project using the host isolate',
    (tester) async {
      final db = AppDatabase.forTesting();
      final temp = await Directory.systemTemp.createTemp('gsmlg-desktop-host');
      final workspace = AgentWorkspaceRepository(
        db,
        applicationSupport: () async => temp,
      );
      final project = await Directory('${temp.path}/project').create();
      await File('${project.path}/config.txt').writeAsString('verified');
      await workspace.bind(
        agentId: 'desktop-agent',
        sessionId: 'desktop-ui',
        root: project.path,
      );
      final hub = IsolateHub();
      await hub.start();
      final llm = FixtureLlmServer()..mode = 'verified';
      await llm.start();
      final journal = InvocationJournal(db);
      final services = AgentServicesServer(
        secrets: FixtureSecrets(),
        data: FixtureToolData(),
        localLlm: FixtureNoLocal(),
        workspaces: workspace,
        journal: journal,
        sessionStore: ChatStorageRepository(db),
      );
      final host = AgentHost(
        logIngest: null,
        loadDefinition: (id) async => AgentDefinition(
          id: id,
          name: id,
          config: const ModelConfig(),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
        hub: hub,
        services: services,
        secrets: FixtureSecrets(),
      );
      final runs = RunCoordinator(db, host);
      final goals = GoalCoordinator(db, runs, workspace);
      addTearDown(() async {
        await goals.close();
        await runs.close();
        await host.dispose();
        await services.close();
        await workspace.jobs.close();
        await hub.stop();
        await llm.close();
        await db.close();
        await temp.delete(recursive: true);
      });
      await tester.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider.value(value: workspace),
            RepositoryProvider.value(value: goals),
            RepositoryProvider.value(value: journal),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocale.localizationsDelegates,
            supportedLocales: AppLocale.supportedLocales,
            home: GoalScreen(
              sessionId: 'desktop-ui',
              agentId: 'desktop-agent',
              allowedTools: const {},
              config: ModelConfig(
                inferenceMode: ChatInferenceMode.remote,
                remoteBaseUrl: llm.baseUrl,
                remoteModel: 'fixture',
                remoteAccountId: 7,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Verify the project configuration');
      await tester.enterText(fields.at(1), 'config.txt');
      await tester.enterText(fields.at(2), 'verified');
      await tester.tap(find.text('Start task'));
      await tester.pump();
      final done = await goals
          .forSession('desktop-ui')
          .firstWhere(
            (rows) =>
                rows.isNotEmpty &&
                ['blocked', 'paused', 'completed'].contains(rows.single.status),
          )
          .timeout(const Duration(seconds: 30));
      expect(done.single.status, 'completed', reason: done.single.waitJson);
      expect(jsonDecode(done.single.checksJson).single['passed'], isTrue);
      await tester.pumpAndSettle();
      expect(find.text('completed'), findsWidgets);
      expect(llm.requests, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
