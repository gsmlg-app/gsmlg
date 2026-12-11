import 'dart:async';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/widgets/agent_channels_panel.dart';

class _Channels extends Fake implements AgentChannels {
  final rows = StreamController<List<AgentChannelBindingTableData>>.broadcast();
  String? secret, scope, reviewed;
  final reviews =
      StreamController<List<AgentChannelInboxTableData>>.broadcast();
  @override
  Stream<List<AgentChannelInboxTableData>> pendingReads(String channel) =>
      reviews.stream;
  @override
  Future<void> reviewRead({
    required String id,
    required String agentId,
    required String sessionId,
    required bool allow,
  }) async {
    reviewed = '$agentId/$sessionId/$id/$allow';
    reviews.add([]);
  }

  @override
  Map<String, String> get issues => {};
  @override
  Stream<List<AgentChannelBindingTableData>> bindings(String agent) =>
      rows.stream;
  @override
  Future<String> configure({
    required String agentId,
    required String sessionId,
    required String transport,
    required String secret,
    String? sender,
    String? chat,
    Uri? endpoint,
  }) async {
    scope = '$agentId/$sessionId';
    this.secret = secret;
    rows.add([
      AgentChannelBindingTableData(
        id: 'binding123',
        transport: transport,
        subject: '{"endpoint":"https://example.invalid/status"}',
        agentId: agentId,
        sessionId: sessionId,
        credentialRef: 'vault:ref',
        cursor: 0,
        enabled: true,
      ),
    ]);
    return 'binding123';
  }

  @override
  Future<void> revoke(String agent, String id) async {
    rows.add([]);
  }
}

void main() {
  testWidgets(
    'binds the current automation session and clears selection on revoke',
    (tester) async {
      final channels = _Channels();
      addTearDown(channels.rows.close);
      addTearDown(channels.reviews.close);
      String? selected;
      await tester.pumpWidget(
        RepositoryProvider<AgentChannels>.value(
          value: channels,
          child: MaterialApp(
            localizationsDelegates: AppLocale.localizationsDelegates,
            home: Scaffold(
              body: ListView(
                children: [
                  AgentChannelsPanel(
                    agentId: 'a',
                    sessionId: 's',
                    onSelection: (v) => selected = v,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Notification channels'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Webhook'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'https://example.invalid/status');
      await tester.enterText(fields.at(1), 'fixture signing secret');
      expect(tester.widget<TextField>(fields.at(1)).obscureText, isTrue);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(channels.scope, 'a/s');
      expect(selected, 'binding123');
      expect(
        find.textContaining('/v1/channels/webhook/binding123'),
        findsOneWidget,
      );
      expect(find.text('fixture signing secret'), findsNothing);
      channels.reviews.add([
        AgentChannelInboxTableData(
          id: 'request',
          channelId: 'binding123',
          contentHash: 'fixture',
          commandJson: '{"op":"list_workspace"}',
          status: 'awaitingReview',
          attempts: 0,
          nextAt: DateTime.now().add(const Duration(minutes: 15)),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'list_files (./, 24) → https://example.invalid/status',
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byTooltip("Approve"));
      await tester.tap(find.byTooltip("Approve"));
      await tester.pumpAndSettle();
      expect(channels.reviewed, 'a/s/request/true');
      await tester.ensureVisible(find.byIcon(Icons.link_off));
      await tester.tap(find.byIcon(Icons.link_off));
      await tester.pumpAndSettle();
      expect(selected, isNull);
    },
  );
}
