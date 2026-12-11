import 'dart:convert';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';

class WorkspaceJobsPanel extends StatefulWidget {
  const WorkspaceJobsPanel({
    super.key,
    required this.repository,
    required this.agentId,
    required this.sessionId,
    required this.workspaceId,
  });
  final AgentWorkspaceRepository repository;
  final String agentId;
  final String sessionId;
  final String workspaceId;

  @override
  State<WorkspaceJobsPanel> createState() => _WorkspaceJobsPanelState();
}

class _WorkspaceJobsPanelState extends State<WorkspaceJobsPanel> {
  late final jobs = widget.repository.jobs.watch(
    widget.agentId,
    widget.sessionId,
    widget.workspaceId,
  );

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: jobs,
    builder: (context, snapshot) {
      if (snapshot.hasError) return SelectableText(snapshot.error.toString());
      final rows = snapshot.data;
      if (rows == null || rows.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(title: Text(context.l10n.activityMonitorProcesses)),
          for (final job in rows)
            _JobTile(
              key: ValueKey(job.id),
              job: job,
              repository: widget.repository,
            ),
        ],
      );
    },
  );
}

class _JobTile extends StatefulWidget {
  const _JobTile({super.key, required this.job, required this.repository});
  final AgentShellJobTableData job;
  final AgentWorkspaceRepository repository;
  @override
  State<_JobTile> createState() => _JobTileState();
}

class _JobTileState extends State<_JobTile> {
  final input = TextEditingController();
  String? error;
  bool working = false;
  Stream<List<AgentShellLogTableData>>? logs;
  AgentShellJobTableData get job => widget.job;
  void _expand(bool open) {
    setState(() {
      logs = open
          ? widget.repository.jobs.recentOutput(
              job.id,
              job.agentId,
              job.sessionId,
              job.workspaceId,
            )
          : null;
    });
  }

  String get commandLabel {
    try {
      final values = jsonDecode(job.command);
      if (values is List && values.isNotEmpty && values.first is String) {
        final args = values.length > 1 ? values[1] : null;
        return [values.first, if (args is List) ...args].join(' ');
      }
    } on FormatException {
      // A plain command remains readable in a recovered record.
    }
    return job.command;
  }

  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      working = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = switch (job.status) {
      'starting' => l.agentProcessStarting,
      'running' => l.agentProcessRunning,
      'stopping' => l.agentProcessStopping,
      'completed' => l.agentProcessCompleted,
      'failed' => l.agentProcessFailed,
      _ => l.agentProcessUnknown,
    };
    final running = job.status == 'running';
    return ExpansionTile(
      leading: const Icon(Icons.terminal),
      onExpansionChanged: _expand,
      title: Text(commandLabel, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          status,
          if (job.exitCode != null) '${l.agentProcessExitCode} ${job.exitCode}',
        ].join(' · '),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      children: [
        if (job.failure != null) SelectableText(job.failure!),
        if (logs != null)
          StreamBuilder(
            stream: logs,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SelectableText(snapshot.error.toString());
              }
              final rows = snapshot.data;
              if (rows == null || rows.isEmpty) return const SizedBox.shrink();
              final text = rows
                  .map(
                    (row) => row.channel == 'truncated'
                        ? l.agentWorkspaceClipped
                        : '[${row.channel}] ${utf8.decode(row.bytes, allowMalformed: true)}',
                  )
                  .join('\n');
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text.length > 32768
                        ? text.substring(text.length - 32768)
                        : text,
                  ),
                ),
              );
            },
          ),
        if (error != null) SelectableText(error!),
        if (running)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: input,
                  decoration: InputDecoration(labelText: l.agentProcessInput),
                ),
              ),
              IconButton(
                tooltip: l.agentSendProcessInput,
                icon: const Icon(Icons.send),
                onPressed: working
                    ? null
                    : () => _act(() async {
                        await widget.repository.jobs.userInput(
                          job.id,
                          job.agentId,
                          job.sessionId,
                          job.workspaceId,
                          '${input.text}\n',
                        );
                        input.clear();
                      }),
              ),
              IconButton(
                tooltip: l.stop,
                icon: const Icon(Icons.stop),
                onPressed: working
                    ? null
                    : () => _act(() async {
                        await widget.repository.jobs.userStop(
                          job.id,
                          job.agentId,
                          job.sessionId,
                          job.workspaceId,
                        );
                      }),
              ),
            ],
          ),
      ],
    );
  }
}
