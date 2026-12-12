import 'package:app_agent/app_agent.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/goal_screen.dart';
import 'package:gsmlg/screens/chat/workspace_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:gsmlg/screens/chat/chat_screen.dart';
import 'package:gsmlg/screens/chat/widgets/chat_input_bar.dart';

import '../agents/agents_test_support.dart';

/// `b2` is ready to send (local endpoint); the active `a1` has no endpoint.
final _reviewer = AgentDefinition(
  id: 'b2',
  name: 'Reviewer',
  config: const ModelConfig(
    inferenceMode: ChatInferenceMode.remote,
    remoteBaseUrl: 'http://localhost:8000/v1',
    remoteModel: 'review-model',
  ),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _UnusedRunner extends Mock implements AgentRunner {}

void main() {
  Future<RealChatHarness> harness(WidgetTester tester) =>
      RealChatHarness.create(
        tester,
        agents: [_reviewer],
        conversations: [
          testConversation('c2', agentId: 'b2', title: 'Review thread'),
        ],
      );

  ChatInputBar inputBar(WidgetTester tester) =>
      tester.widget<ChatInputBar>(find.byType(ChatInputBar));

  testWidgets(
    'restored task routes and chat actions resolve the session owner',
    (tester) async {
      final h = await harness(tester);
      final workspaces = AgentWorkspaceRepository(h.database);
      final runs = RunCoordinator(h.database, _UnusedRunner());
      final goals = GoalCoordinator(h.database, runs, workspaces);
      addTearDown(() async {
        await tester.runAsync(() async {
          await goals.close();
          await runs.close();
          await workspaces.close();
        });
      });
      final router = await pumpChatRoutes(
        tester,
        location: '/chat/sessions/c2/goals',
        settingsBloc: h.settingsBloc,
        chatBloc: h.chatBloc,
        preferences: h.preferences,
        workspaces: workspaces,
        goals: goals,
        settle: false,
      );
      await h.settle(
        tester,
        () => find.byType(GoalScreen).evaluate().isNotEmpty,
      );
      final page = tester.widget<GoalScreen>(find.byType(GoalScreen));
      expect(page.sessionId, 'c2');
      expect(page.agentId, 'b2');
      expect(page.config.remoteModel, 'review-model');
      router.go('/chat/conversation?id=c2');
      await tester.pump();
      await h.settle(
        tester,
        () => find.byTooltip('Workspace').evaluate().isNotEmpty,
      );
      for (final (label, type, path) in [
        ('Workspace', ChatWorkspaceScreen, '/chat/sessions/c2/workspace'),
        ('Persistent tasks', GoalScreen, '/chat/sessions/c2/goals'),
      ]) {
        await tester.tap(find.byTooltip(label));
        await tester.pump();
        await h.settle(tester, () => find.byType(type).evaluate().isNotEmpty);
        final context = tester.element(find.byType(type));
        expect(GoRouterState.of(context).uri.path, path);
        if (type == ChatWorkspaceScreen) {
          expect(
            tester.widget<ChatWorkspaceScreen>(find.byType(type)).agentId,
            'b2',
          );
        }
        router.pop();
        await tester.pump();
        expect(find.byType(ChatScreen), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('ordinary chat approves a tool for its hidden child session', (
    tester,
  ) async {
    final h = await harness(tester);
    final db = h.database;
    final journal = InvocationJournal(db);
    Map<String, dynamic>? decision;
    await tester.runAsync(() async {
      for (final (id, parent, session) in [
        ('parent', null, 'c2'),
        ('child', 'parent', 'child-session'),
      ]) {
        await db.customStatement(
          'INSERT INTO agent_run_table(run_id,parent_run_id,session_id,agent_id,request_hash,request_json,status) '
          'VALUES(?,?,?,?,?,?,?)',
          [
            id,
            parent,
            session,
            'b2',
            'fixture',
            '{"approvalPolicy":"ask"}',
            'active',
          ],
        );
      }
      journal
          .begin('child', 'request', 'web_search', '{"query":"example"}')
          .then((result) {
            decision = result;
          });
      final requests = await journal
          .pending('c2')
          .firstWhere((requests) => requests.isNotEmpty)
          .timeout(const Duration(seconds: 5));
      expect(requests.single.sessionId, 'child-session');
    });
    await pumpChatRoutes(
      tester,
      location: '/chat/conversation?id=c2',
      settingsBloc: h.settingsBloc,
      chatBloc: h.chatBloc,
      preferences: h.preferences,
      journal: journal,
      settle: false,
    );
    final approve = find.text('Approve');
    await h.settle(tester, () => approve.evaluate().isNotEmpty);
    expect(find.text('web_search'), findsOneWidget);
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await h.settle(
      tester,
      () => decision != null && approve.evaluate().isEmpty,
    );
    // begin returns only after the journal transaction consumes the grant.
    expect(decision, {'allowed': true});
    expect(approve, findsNothing);
    // Unmount the journal stream before closing its database.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }, timeout: const Timeout(Duration(seconds: 20)));

  testWidgets('sending keeps the effort picked in the conversation composer', (
    tester,
  ) async {
    final h = await harness(tester);
    await h.pump(tester, '/chat/conversation?id=c2');
    await h.settle(
      tester,
      () =>
          h.chatBloc.state.conversation?.id == 'c2' &&
          h.settingsBloc.state.activeAgentId == 'b2',
    );

    await tester.tap(find.byTooltip('Thinking: Off'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Max').last);
    await tester.pumpAndSettle();
    await h.settle(
      tester,
      () => inputBar(tester).thinkingEffort == RemoteThinkingEffort.max,
    );
    expect(
      h.chatBloc.state.currentSession!.config!.remoteThinkingEffort,
      RemoteThinkingEffort.max,
    );
    expect(inputBar(tester).thinkingEffort, RemoteThinkingEffort.max);

    await tester.tapAt(const Offset(10, 150));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Review this');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await h.settle(
      tester,
      () =>
          h.chatBloc.state.messages.whereType<UserMessage>().isNotEmpty &&
          !h.chatBloc.state.isBusy,
    );
    expect(
      h.chatBloc.state.messages.whereType<UserMessage>().single.content,
      'Review this',
    );
    expect(find.byTooltip('Thinking: Max'), findsOneWidget);
    expect(
      h.settingsBloc.state.config.remoteThinkingEffort,
      RemoteThinkingEffort.off,
    );
  });

  testWidgets('opening another agent\'s session makes its owner active', (
    tester,
  ) async {
    final h = await harness(tester);
    expect(h.settingsBloc.state.activeAgentId, 'a1');

    await h.pump(tester, '/chat/conversation?id=c2');
    await h.settle(
      tester,
      () =>
          h.chatBloc.state.conversation?.id == 'c2' &&
          h.settingsBloc.state.activeAgentId == 'b2',
    );
    await h.settle(tester, () => false);

    expect(find.byType(ChatScreen), findsOneWidget);
    expect(h.chatBloc.state.conversation?.id, 'c2');
    expect(h.settingsBloc.state.activeAgentId, 'b2');
    expect(inputBar(tester).selectedAgentId, 'b2');
    expect(inputBar(tester).selectedAgentName, 'Reviewer');
    expect(inputBar(tester).enabled, isTrue);
  });

  testWidgets('opening a session from the agent sessions screen makes its '
      'owner active', (tester) async {
    final h = await harness(tester);
    await h.pump(tester, '/chat/agents/b2');
    await h.settle(
      tester,
      () => find.text('Review thread').evaluate().isNotEmpty,
    );

    await tester.tap(find.text('Review thread'));
    await tester.pump();
    await h.settle(
      tester,
      () =>
          h.chatBloc.state.conversation?.id == 'c2' &&
          h.settingsBloc.state.activeAgentId == 'b2',
    );
    await h.settle(tester, () => false);

    expect(h.settingsBloc.state.activeAgentId, 'b2');
    expect(inputBar(tester).selectedAgentName, 'Reviewer');
    expect(inputBar(tester).enabled, isTrue);
  });
}
