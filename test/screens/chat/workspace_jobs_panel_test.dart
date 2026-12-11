import 'dart:convert';
import 'dart:typed_data';
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/widgets/workspace_jobs_panel.dart';

class _Jobs extends Fake implements AgentShellJobs {
  @override
  Stream<List<AgentShellJobTableData>> watch(
    String agentId,
    String sessionId,
    String workspaceId,
  ) => Stream.value([
    AgentShellJobTableData(
      id: 'job_123',
      agentId: agentId,
      sessionId: sessionId,
      workspaceId: workspaceId,
      grantVersion: 'old',
      hostId: 'local',
      runId: 'r',
      invocationId: 'call',
      lifetime: 'session',
      command: 'prior command',
      cwd: '.',
      status: 'unknown',
      startedAt: DateTime(2026),
    ),
  ]);
  @override
  Stream<List<AgentShellLogTableData>> recentOutput(
    String id,
    String a,
    String s,
    String w,
  ) => Stream.value([
    AgentShellLogTableData(
      cursor: 1,
      jobId: id,
      channel: 'stdout',
      bytes: Uint8List.fromList(utf8.encode('previous output')),
    ),
  ]);
}

class _Workspace extends Fake implements AgentWorkspaceRepository {
  @override
  final jobs = _Jobs();
}

void main() {
  testWidgets('recovered job displays prior output on every expansion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocale.localizationsDelegates,
        home: Scaffold(
          body: WorkspaceJobsPanel(
            repository: _Workspace(),
            agentId: 'agent',
            sessionId: 'session',
            workspaceId: 'ws',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final command = find.text('prior command');
    final output = find.text('[stdout] previous output');
    expect(command, findsOneWidget);
    for (var index = 0; index < 2; index++) {
      await tester.tap(command);
      await tester.pumpAndSettle();
      expect(output, findsOneWidget);
      expect(find.byIcon(Icons.stop), findsNothing);
      await tester.tap(command);
      await tester.pumpAndSettle();
      expect(output, findsNothing);
    }
  });
}
