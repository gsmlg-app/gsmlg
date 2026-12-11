import 'dart:convert';
import 'widgets/agent_channels_panel.dart';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AutomationScreen extends StatefulWidget {
  const AutomationScreen({
    super.key,
    required this.agentId,
    required this.sessionId,
  });
  final String agentId;
  final String sessionId;

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  late final scheduler = context.read<AgentScheduler>();
  late final schedules = scheduler.schedules(widget.agentId);
  final prompt = TextEditingController(),
      cron = TextEditingController(text: '0 9 * * *'),
      zone = TextEditingController(text: 'UTC'),
      first = TextEditingController(
        text: DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String(),
      ),
      minutes = TextEditingController(text: '60'),
      timeout = TextEditingController(text: '15'),
      startHour = TextEditingController(),
      endHour = TextEditingController();
  String mode = 'cron';
  bool overlap = false, catchUp = true, reuse = false;
  int retries = 0;
  bool heartbeat = true;
  bool saving = false;
  String? error;
  String? deliveryChannel;

  @override
  void dispose() {
    for (final field in [
      prompt,
      cron,
      zone,
      first,
      minutes,
      timeout,
      startHour,
      endHour,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final now = DateTime.now();
      final interval = mode == 'interval'
          ? Duration(minutes: int.parse(minutes.text.trim()))
          : null;
      final at = mode == 'once' ? DateTime.parse(first.text.trim()) : null;
      if (at != null && !at.isUtc) {
        throw FormatException(context.l10n.agentScheduleFirst);
      }
      await scheduler.configure(
        id: 'schedule-${now.microsecondsSinceEpoch}',
        agentId: widget.agentId,
        prompt: prompt.text,
        zone: zone.text.trim(),
        cron: mode == 'cron' ? cron.text.trim() : null,
        interval: interval,
        timeout: Duration(minutes: int.parse(timeout.text.trim())),
        maxRetries: retries,
        overlap: overlap,
        catchUp: catchUp,
        reuseSession: reuse,
        startHour: startHour.text.trim().isEmpty
            ? null
            : int.parse(startHour.text.trim()),
        endHour: endHour.text.trim().isEmpty
            ? null
            : int.parse(endHour.text.trim()),
        boundSession: widget.sessionId,
        first:
            at ??
            (interval == null
                ? AgentScheduleClock.nextCron(cron.text, zone.text.trim(), now)
                : now.add(interval)),
        heartbeat: heartbeat,
        deliveryChannel: deliveryChannel,
      );
      prompt.clear();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.agentAutomation)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: prompt,
            decoration: InputDecoration(labelText: l.agentGoalOutcome),
          ),
          DropdownButtonFormField<String>(
            initialValue: mode,
            decoration: InputDecoration(labelText: l.agentScheduleTiming),
            items: [
              for (final entry in {
                'cron': 'Cron',
                'once': l.agentScheduleOnce,
                'interval': l.agentScheduleInterval,
              }.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => mode = v);
            },
          ),
          if (mode == 'once')
            TextField(
              controller: first,
              decoration: InputDecoration(labelText: l.agentScheduleFirst),
            ),
          if (mode == 'interval')
            TextField(
              controller: minutes,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l.agentScheduleMinutes),
            ),
          if (mode == 'cron')
            TextField(
              controller: cron,
              decoration: InputDecoration(labelText: l.agentAutomationCron),
            ),
          TextField(
            controller: zone,
            decoration: InputDecoration(labelText: l.agentAutomationZone),
          ),
          SwitchListTile(
            title: const Text('HEARTBEAT.md'),
            value: heartbeat,
            onChanged: (v) => setState(() => heartbeat = v),
          ),
          ExpansionTile(
            title: Text(l.settingsTitle),
            children: [
              for (final (field, label) in [
                (timeout, l.agentScheduleTimeout),
                (startHour, l.agentScheduleStart),
                (endHour, l.agentScheduleEnd),
              ])
                TextField(
                  controller: field,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: label),
                ),
              DropdownButtonFormField<int>(
                initialValue: retries,
                decoration: InputDecoration(labelText: l.agentScheduleRetries),
                items: [
                  for (var count = 0; count <= 3; count++)
                    DropdownMenuItem(value: count, child: Text('$count')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => retries = v);
                },
              ),
              SwitchListTile(
                value: catchUp,
                title: Text(l.agentScheduleCatchUp),
                onChanged: (v) => setState(() => catchUp = v),
              ),
              SwitchListTile(
                value: overlap,
                title: Text(l.agentScheduleOverlap),
                onChanged: (v) => setState(() => overlap = v),
              ),
              SwitchListTile(
                value: reuse,
                title: Text(l.agentScheduleReuse),
                onChanged: (v) => setState(() => reuse = v),
              ),
            ],
          ),
          AgentChannelsPanel(
            agentId: widget.agentId,
            sessionId: widget.sessionId,
            onSelection: (value) => deliveryChannel = value,
          ),
          FilledButton(onPressed: saving ? null : save, child: Text(l.save)),
          if (error != null) SelectableText(error!),
          StreamBuilder<List<AgentScheduleTableData>>(
            stream: schedules,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SelectableText(snapshot.error.toString());
              }
              return Column(
                children: [
                  for (final row in snapshot.data ?? <AgentScheduleTableData>[])
                    _ScheduleRow(
                      key: ValueKey(row.id),
                      row: row,
                      scheduler: scheduler,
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

class _ScheduleRow extends StatefulWidget {
  const _ScheduleRow({super.key, required this.row, required this.scheduler});
  final AgentScheduleTableData row;
  final AgentScheduler scheduler;
  @override
  State<_ScheduleRow> createState() => _ScheduleRowState();
}

class _ScheduleRowState extends State<_ScheduleRow> {
  late final history = widget.scheduler.history(widget.row.id);
  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    return ExpansionTile(
      title: Text(jsonDecode(row.configJson)['prompt']),
      subtitle: Text(row.nextAt?.toLocal().toString() ?? '—'),
      trailing: Switch(
        value: row.enabled,
        onChanged: row.nextAt == null
            ? null
            : (v) => widget.scheduler.toggle(row.id, v),
      ),
      children: [
        ListTile(
          title: SelectableText(row.id),
          trailing: row.nextAt == null
              ? null
              : IconButton(
                  tooltip: context.l10n.delete,
                  icon: const Icon(Icons.archive_outlined),
                  onPressed: () => widget.scheduler.archive(row.id),
                ),
        ),
        StreamBuilder(
          stream: history,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return SelectableText(snapshot.error.toString());
            }
            return Column(
              children: [
                for (final item in snapshot.data ?? [])
                  ListTile(
                    title: Text(
                      context.l10n.agentStatusLabel(item.data['status']),
                    ),
                    subtitle: SelectableText(
                      [
                        if (item.data['result_json'] != null)
                          jsonDecode(item.data['result_json'])['result'],
                        if (item.data['delivery'] case final String delivery)
                          context.l10n.agentStatusLabel(delivery),
                        item.data['error'],
                      ].whereType<String>().join('\n'),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
