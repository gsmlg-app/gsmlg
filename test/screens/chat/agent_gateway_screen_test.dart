import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/agent_gateway_screen.dart';

class _Client extends Fake implements RemoteGatewayClient {
  int submissions = 0;
  @override
  Uri? get endpoint => Uri.parse('https://reader.example.test');
  @override
  Future<bool> restore() async => true;
  @override
  Future<void> pause() async {}
  @override
  Stream<Map<String, dynamic>> observe({Map<String, dynamic>? initial}) =>
      Stream.value({
        'subject': 'Paired phone',
        'agents': ['agent'],
        'sessions': ['session'],
        'workspaces': ['project'],
        'runs': [],
        'tasks': [],
        'artifacts': [],
        'schedules': [],
        'requests': [],
        'approvals': [],
        'events': [
          {'run_id': 'read', 'cursor': 1, 'answer': 'Read complete'},
          {'run_id': 'read', 'cursor': 2, 'answer': 'Read complete'},
        ],
      });
  @override
  Future<Map<String, dynamic>> submitIntent(Map<String, dynamic> fields) async {
    submissions++;
    expect(fields['kind'], 'queue');
    expect(fields['prompt'], 'Read the project');
    return {'id': 'request', 'status': 'pending'};
  }
}

void main() {
  testWidgets(
    'mobile remote view identifies its host and renders one answer per document task',
    (tester) async {
      final client = _Client();
      await tester.pumpWidget(
        RepositoryProvider<RemoteGatewayClient>.value(
          value: client,
          child: MaterialApp(
            localizationsDelegates: AppLocale.localizationsDelegates,
            home: const AgentGatewayScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Paired phone'), findsOneWidget);
      expect(
        find.textContaining('https://reader.example.test'),
        findsOneWidget,
      );
      expect(find.text('Read complete'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Task message'),
        'Read the project',
      );
      final queue = find.text('Queue for later');
      await tester.ensureVisible(queue);
      await tester.tap(queue);
      await tester.pumpAndSettle();
      expect(client.submissions, 1);
      expect(find.textContaining('Approval requested'), findsOneWidget);
    },
  );
}
