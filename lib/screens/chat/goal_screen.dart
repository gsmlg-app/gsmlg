import 'dart:convert';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'widgets/approval_panel.dart';
import 'automation_screen.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, kIsWeb;

class GoalScreen extends StatefulWidget {
  static const name = 'ChatGoals';
  static const path = 'sessions/:sessionId/goals';

  const GoalScreen({
    super.key,
    required this.sessionId,
    required this.agentId,
    required this.config,
    required this.allowedTools,
  });
  final String sessionId;
  final String agentId;
  final ModelConfig config;
  final Set<String>? allowedTools;
  @override
  State<GoalScreen> createState() => _GoalScreenState();
}

class _GoalScreenState extends State<GoalScreen> {
  final outcome = TextEditingController(),
      path = TextEditingController(),
      expected = TextEditingController();
  final note = TextEditingController();
  late final goals = context.read<GoalCoordinator>();
  late final records = goals.forSession(widget.sessionId);
  final checks = <Map<String, dynamic>>[];
  final permittedRoles = <String>{};
  late final roles = context.read<AgentRepository?>()?.list();
  String gateKind = 'fileContains';
  bool busy = false;

  Map<String, dynamic> currentCheck() {
    if (path.text.trim().isEmpty) {
      throw FormatException(context.l10n.agentGoalFilePath);
    }
    return switch (gateKind) {
      'fileContains' => {
        'kind': gateKind,
        'path': path.text.trim(),
        'text': expected.text,
      },
      'shellExit' => {
        'kind': gateKind,
        'command': path.text.trim(),
        'args': expected.text.isEmpty
            ? <String>[]
            : (jsonDecode(expected.text) as List).cast<String>(),
      },
      _ => {'kind': gateKind, 'name': path.text.trim()},
    };
  }

  String? error;
  String? requestId;
  AgentGoalTableData? editing;

  @override
  void dispose() {
    for (final field in [outcome, path, expected, note]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> act(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> create() async {
    final workspace = await context.read<AgentWorkspaceRepository>().current(
      widget.agentId,
      widget.sessionId,
    );
    if (!mounted) return;
    if (workspace == null) {
      throw StateError(context.l10n.agentGoalChooseWorkspace);
    }
    final id = requestId ??= 'goal-${DateTime.now().microsecondsSinceEpoch}';
    final verification = [
      ...checks,
      if (path.text.isNotEmpty || checks.isEmpty) currentCheck(),
    ];
    if (editing case final goal?) {
      await goals.revise(
        goal.id,
        commandId: id,
        expectedRevision: goal.revision,
        outcome: outcome.text.trim(),
        verification: verification,
      );
      editing = null;
    } else {
      await goals.create(
        id: id,
        agentId: widget.agentId,
        sessionId: widget.sessionId,
        allowedTools: widget.allowedTools,
        modelConfig: widget.config,
        outcome: outcome.text.trim(),
        verification: verification,
        allowedChildAgents: permittedRoles,
      );
    }
    for (final field in [outcome, path, expected]) {
      field.clear();
    }
    checks.clear();
    requestId = null;
  }

  Future<void> send(AgentGoalTableData goal, String kind) async {
    await goals.command(
      id: goal.id,
      commandId: '${goal.id}:$kind:${DateTime.now().microsecondsSinceEpoch}',
      kind: kind,
      caller: 'local-ui',
      message: ['queue', 'steer'].contains(kind) ? note.text : '',
    );
    if (['queue', 'steer'].contains(kind)) note.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.agentGoals),
        actions: [
          if (!kIsWeb &&
              [
                TargetPlatform.macOS,
                TargetPlatform.linux,
                TargetPlatform.windows,
              ].contains(defaultTargetPlatform))
            IconButton(
              tooltip: l.agentAutomation,
              icon: const Icon(Icons.schedule),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AutomationScreen(
                    agentId: widget.agentId,
                    sessionId: widget.sessionId,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: outcome,
            decoration: InputDecoration(labelText: l.agentGoalOutcome),
          ),
          DropdownButton<String>(
            value: gateKind,
            items: [
              DropdownMenuItem(
                value: 'fileContains',
                child: Text(l.agentGoalFilePath),
              ),
              DropdownMenuItem(
                value: 'shellExit',
                child: Text(l.agentVerificationCommand),
              ),
              DropdownMenuItem(
                value: 'artifact',
                child: Text(l.agentWorkspaceArtifacts),
              ),
            ],
            onChanged: (value) => setState(() {
              gateKind = value!;
              path.clear();
              expected.clear();
            }),
          ),
          TextField(
            controller: path,
            decoration: InputDecoration(
              labelText: switch (gateKind) {
                'shellExit' => l.agentVerificationCommand,
                'artifact' => l.agentWorkspaceArtifacts,
                _ => l.agentGoalFilePath,
              },
            ),
          ),
          if (gateKind != 'artifact')
            TextField(
              controller: expected,
              decoration: InputDecoration(
                labelText: gateKind == 'shellExit'
                    ? l.agentCommandArguments
                    : l.agentGoalExpectedText,
              ),
            ),
          for (final check in checks)
            ListTile(
              title: Text(
                (check['path'] ?? check['command'] ?? check['name']) as String,
              ),
              trailing: IconButton(
                tooltip: l.delete,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => checks.remove(check)),
              ),
            ),
          TextButton.icon(
            onPressed: () => act(() async {
              checks.add(currentCheck());
              path.clear();
              expected.clear();
            }),
            icon: const Icon(Icons.add),
            label: Text(l.agentAddCheck),
          ),
          if (roles != null)
            FutureBuilder(
              future: roles,
              builder: (context, snapshot) => Wrap(
                children: [
                  for (final role in snapshot.data ?? <AgentDefinition>[])
                    if (role.id != widget.agentId)
                      FilterChip(
                        label: Text(role.name),
                        tooltip: l.agentChildRoles,
                        selected: permittedRoles.contains(role.id),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            permittedRoles.add(role.id);
                          } else {
                            permittedRoles.remove(role.id);
                          }
                        }),
                      ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: busy ? null : () => act(create),
              child: Text(editing == null ? l.agentGoalStart : l.save),
            ),
          ),
          if (error != null)
            SelectableText(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ApprovalPanel(sessionId: widget.sessionId),
          StreamBuilder(
            stream: records,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text(snapshot.error.toString());
              final rows = snapshot.data ?? [];
              return Column(
                children: [
                  for (final goal in rows)
                    Card(
                      child: ExpansionTile(
                        initiallyExpanded: goal == rows.first,
                        title: Text(jsonDecode(goal.contractJson)['outcome']),
                        subtitle: Text(l.agentStatusLabel(goal.status)),
                        children: [
                          _GoalDetails(
                            goal: goal,
                            goals: goals,
                            onExtend: () => act(
                              () => goals.extendBudget(
                                goal.id,
                                commandId:
                                    '${goal.id}:budget:${DateTime.now().microsecondsSinceEpoch}',
                                steps: 25,
                                tools: 100,
                                tokens: 32768,
                                elapsed: const Duration(hours: 1),
                              ),
                            ),
                          ),
                          if (['paused', 'blocked'].contains(goal.status) &&
                              goal.activeRunId == null)
                            TextButton(
                              onPressed: () => setState(() {
                                final contract =
                                    jsonDecode(goal.contractJson) as Map;
                                editing = goal;
                                requestId = null;
                                outcome.text = contract['outcome'] as String;
                                checks
                                  ..clear()
                                  ..addAll(
                                    (contract['verification'] as List)
                                        .cast<Map<String, dynamic>>(),
                                  );
                                path.clear();
                                expected.clear();
                              }),
                              child: Text(l.edit),
                            ),
                          for (final step
                              in (jsonDecode(goal.planJson) as List)
                                  .cast<Map>())
                            ListTile(
                              dense: true,
                              title: Text(step['description']),
                              trailing: Text(
                                l.agentStatusLabel(step['status']),
                              ),
                            ),
                          for (final check
                              in (jsonDecode(goal.checksJson) as List)
                                  .cast<Map>())
                            ListTile(
                              leading: Icon(
                                check['passed'] == true
                                    ? Icons.check_circle_outline
                                    : Icons.error_outline,
                              ),
                              title: SelectableText(jsonEncode(check['gate'])),
                              subtitle: SelectableText(
                                (check['revision'] ??
                                        check['error'] ??
                                        check['exitCode'] ??
                                        '')
                                    .toString(),
                              ),
                            ),
                          if (goal.waitJson != null)
                            SelectableText(
                              jsonDecode(
                                    goal.waitJson!,
                                  )['reason']?.toString() ??
                                  goal.waitJson!,
                            ),
                          if (![
                            'completed',
                            'cancelled',
                          ].contains(goal.status)) ...[
                            TextField(
                              controller: note,
                              decoration: InputDecoration(
                                labelText: l.agentGoalInput,
                              ),
                            ),
                            Wrap(
                              children: [
                                for (final action in <String, String>{
                                  'queue': l.agentGoalQueue,
                                  if (goal.activeRunId != null)
                                    'steer': l.agentGoalSteer,
                                  if (![
                                    'paused',
                                    'blocked',
                                  ].contains(goal.status))
                                    'pause': l.pause,
                                  if ([
                                    'paused',
                                    'blocked',
                                  ].contains(goal.status))
                                    'resume': l.resume,
                                  if (goal.activeRunId != null)
                                    'interrupt': l.stop,
                                  'cancel': l.cancel,
                                }.entries)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () =>
                                              act(() => send(goal, action.key)),
                                    child: Text(action.value),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GoalDetails extends StatefulWidget {
  const _GoalDetails({
    required this.goal,
    required this.goals,
    required this.onExtend,
  });
  final AgentGoalTableData goal;
  final GoalCoordinator goals;
  final VoidCallback onExtend;
  @override
  State<_GoalDetails> createState() => _GoalDetailsState();
}

class _GoalDetailsState extends State<_GoalDetails> {
  late final inputs = widget.goals.inputs(widget.goal.id),
      children = widget.goals.children(widget.goal.id);
  @override
  Widget build(BuildContext context) {
    final budget = jsonDecode(widget.goal.budgetJson) as Map;
    final l = context.l10n;
    return Column(
      children: [
        ListTile(
          title: Text(l.agentBudget),
          subtitle: Text(
            '${l.agentModelSteps}: ${budget["maxSteps"]} · ${l.agentModelTools}: ${budget["maxTools"]}',
          ),
        ),
        if (widget.goal.status == 'paused')
          TextButton(
            onPressed: widget.onExtend,
            child: Text(l.agentExtendBudget),
          ),
        StreamBuilder(
          stream: inputs,
          builder: (context, snapshot) => Column(
            children: [
              for (final c in snapshot.data ?? <AgentCommandTableData>[])
                ListTile(
                  title: Text(jsonDecode(c.payloadJson)['message']),
                  subtitle: Text(l.agentStatusLabel(c.status)),
                ),
            ],
          ),
        ),
        StreamBuilder(
          stream: children,
          builder: (context, snapshot) => Column(
            children: [
              for (final row in snapshot.data ?? [])
                ExpansionTile(
                  title: Text(row.data['role']),
                  subtitle: Text(l.agentStatusLabel(row.data['status'])),
                  children: [
                    SelectableText(row.data['prompt']),
                    Text(
                      modelConfigFromWire(
                        (jsonDecode(row.data['request_json'])['modelConfig']
                                as Map)
                            .cast(),
                      ).routeModel,
                    ),
                    ApprovalPanel(sessionId: row.data['session_id']),
                    if (['queued', 'active'].contains(row.data['status']))
                      TextButton(
                        onPressed: () =>
                            widget.goals.runs.stop(row.data['run_id']),
                        child: Text(l.stop),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
