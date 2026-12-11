import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AgentGatewayScreen extends StatefulWidget {
  const AgentGatewayScreen({super.key, this.agentId, this.sessionId});
  final String? agentId;
  final String? sessionId;
  @override
  State<AgentGatewayScreen> createState() => _AgentGatewayScreenState();
}

class _AgentGatewayScreenState extends State<AgentGatewayScreen>
    with WidgetsBindingObserver {
  late final gateway = context.read<AgentGateway>();
  late final client = context.read<RemoteGatewayClient>();
  final port = TextEditingController(text: '8765');
  final endpoint = TextEditingController();
  final token = TextEditingController();
  final label = TextEditingController();
  final prompt = TextEditingController();
  final path = TextEditingController();
  late final hostAvailable =
      widget.sessionId != null &&
      widget.agentId != null &&
      (Platform.isLinux || Platform.isMacOS || Platform.isWindows);
  late bool local = hostAvailable;
  StreamSubscription<Map<String, dynamic>>? observer;
  Map<String, dynamic>? remote;
  Map<String, dynamic>? file;
  String? error;
  bool busy = false;
  int generation = 0;
  late final bindings = hostAvailable
      ? gateway.bindings(widget.agentId!, widget.sessionId!)
      : null;
  final pending = <String, Stream<List<AgentGatewayRequestTableData>>>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!local) unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      if (await client.restore() && mounted && !local) {
        endpoint.text = client.endpoint.toString();
        await _observe();
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (local) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_pause());
    } else if (state == AppLifecycleState.resumed && client.endpoint != null) {
      unawaited(_observe());
    }
  }

  Future<void> _pause() async {
    generation++;
    final sub = observer;
    observer = null;
    await client.pause();
    await sub?.cancel();
  }

  Future<void> _observe([Map<String, dynamic>? initial]) async {
    await _pause();
    if (!mounted || local) return;
    final attempt = generation;
    observer = client
        .observe(initial: initial)
        .listen(
          (snapshot) {
            if (mounted && attempt == generation) {
              setState(() => remote = snapshot);
            }
          },
          onError: (Object e) {
            if (mounted && attempt == generation) {
              setState(() {
                remote = null;
                error = e.toString();
              });
            }
          },
        );
  }

  Future<void> _act(Future<void> Function() run) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await run();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!local) unawaited(_pause());
    for (final field in [port, endpoint, token, label, prompt, path]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pair() async {
    final pair = await gateway.pair(
      widget.agentId!,
      widget.sessionId!,
      label.text,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.agentGatewayToken),
        content: SelectableText(pair.token),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: pair.token)),
            child: Text(ctx.l10n.copy),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.l10n.close),
          ),
        ],
      ),
    );
  }

  Future<void> _submit(
    String kind, {
    String? target,
    int? revision,
    DateTime? first,
  }) async {
    final data = {
      'kind': kind,
      if (first != null) ...{
        'first': first.toUtc().toIso8601String(),
        'prompt': prompt.text,
        'zone': 'UTC',
      },
      'target': ?target,
      'revision': ?revision,
      if (kind == 'goalQueue' || kind == 'goalSteer') 'prompt': prompt.text,
      if (['start', 'queue', 'steer'].contains(kind)) ...{
        'prompt': prompt.text,
        if (path.text.trim().isNotEmpty &&
            !(file?['entries'] != null && file?['path'] == path.text.trim()))
          'path': path.text.trim(),
      },
    };
    final result = await client.submitIntent(data);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result['status'] == 'pending'
              ? '${context.l10n.agentApprovalRequested} · ${result['id']}'
              : '${context.l10n.agentStatusLabel(result['status'])} · ${result['id']}',
        ),
      ),
    );
  }

  Future<void> _schedule() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
      initialDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !mounted) return;
    await _submit(
      'scheduleCreate',
      first: DateTime(day.year, day.month, day.day, time.hour, time.minute),
    );
  }

  Widget _host() {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (gateway.port == null)
          TextField(
            controller: port,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: l.textLabelServerPort),
          ),
        SwitchListTile(
          title: Text(l.agentGatewayLocal),
          subtitle: gateway.port == null
              ? null
              : SelectableText('http://127.0.0.1:${gateway.port}'),
          value: gateway.port != null,
          onChanged: busy
              ? null
              : (on) => _act(() async {
                  if (on) {
                    final number = int.tryParse(port.text);
                    if (number == null || number < 1 || number > 65535) {
                      throw FormatException(l.invalidPort);
                    }
                    await gateway.start(port: number);
                  } else {
                    await gateway.close();
                  }
                }),
        ),
        if (gateway.port != null) ...[
          TextField(
            controller: label,
            decoration: InputDecoration(labelText: l.agentGatewayDevice),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: busy ? null : () => _act(_pair),
              child: Text(l.agentGatewayPair),
            ),
          ),
        ],
        StreamBuilder(
          stream: bindings,
          builder: (context, snapshot) => Column(
            children: [
              for (final b
                  in snapshot.data ?? <AgentChannelBindingTableData>[]) ...[
                ListTile(
                  title: Text(b.subject),
                  subtitle: Text('${b.agentId} · ${b.sessionId}'),
                  trailing: IconButton(
                    tooltip: l.vncDisconnect,
                    icon: const Icon(Icons.link_off),
                    onPressed: busy
                        ? null
                        : () => _act(() => gateway.revoke(b.id)),
                  ),
                ),
                StreamBuilder(
                  stream: pending.putIfAbsent(
                    b.id,
                    () => gateway.pending(b.id),
                  ),
                  builder: (context, requests) => Column(
                    children: [
                      for (final row
                          in requests.data ?? <AgentGatewayRequestTableData>[])
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${l.agentApprovalRequested} · ${b.subject}',
                                ),
                                SelectableText(
                                  const JsonEncoder.withIndent(
                                    '  ',
                                  ).convert(jsonDecode(row.payloadJson)),
                                ),
                                Wrap(
                                  children: [
                                    for (final allow in [false, true])
                                      TextButton(
                                        onPressed: busy
                                            ? null
                                            : () => _act(
                                                () => gateway.decide(
                                                  b.id,
                                                  row.id,
                                                  allow: allow,
                                                  model: context
                                                      .read<ChatSettingsBloc>()
                                                      .state
                                                      .config,
                                                ),
                                              ),
                                        child: Text(
                                          allow ? l.agentApprove : l.agentDeny,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _file(String name, bool list) async {
    final result = await client.projectFile(name, list: list);
    if (mounted) {
      setState(() {
        file = result;
        path.text = name;
      });
    }
  }

  Future<void> _artifact(Map row, {bool save = false}) async {
    final id = row['id'] as String;
    if (save) {
      final location = await getSaveLocation(
        suggestedName: (row['name'] as String).split(RegExp(r'[/\\]')).last,
      );
      if (location == null || !mounted) return;
      await context.read<AgentWorkspaceRepository>().exportArtifact(
        client.artifact(id),
        location.path,
      );
      return;
    }
    final image =
        (row['mediaType'] as String? ?? '').startsWith('image/') &&
        (row['size'] as int) <= 4 * 1024 * 1024;
    final limit = image ? 4 * 1024 * 1024 : 32 * 1024;
    final bytes = BytesBuilder();
    await for (final chunk in client.artifact(id)) {
      bytes.add(chunk.take(limit - bytes.length).toList());
      if (bytes.length >= limit) break;
    }
    if (!mounted) return;
    final data = bytes.takeBytes();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(row['name']),
        content: SingleChildScrollView(
          child: image
              ? Image.memory(data)
              : SelectableText(
                  data.contains(0)
                      ? '${row['mediaType']} · ${row['size']} B'
                      : utf8.decode(data, allowMalformed: true),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.l10n.close),
          ),
        ],
      ),
    );
  }

  Widget _remote() {
    final l = context.l10n;
    final current = remote;
    final answers = {
      for (final e in current?['events'] as List? ?? const [])
        if (e['answer'] is String) e['run_id']: e['answer'] as String,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (current == null) ...[
          TextField(
            controller: endpoint,
            decoration: InputDecoration(
              labelText: l.agentGatewayRemote,
              hintText: 'https://…',
            ),
            autocorrect: false,
          ),
          TextField(
            controller: token,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: l.agentGatewayToken),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () => _act(() async {
                    final initial = await client.connect(
                      endpoint.text,
                      token.text,
                    );
                    token.clear();
                    await _observe(initial);
                  }),
            child: Text(l.vncConnect),
          ),
        ] else ...[
          ListTile(
            title: Text('${l.agentGatewayRemote} · ${current['subject']}'),
            subtitle: Text(
              '${client.endpoint} · ${current['disconnected'] == true ? l.monitorDisconnected : l.monitorConnected}',
            ),
            trailing: IconButton(
              icon: const Icon(Icons.link_off),
              tooltip: l.vncDisconnect,
              onPressed: busy
                  ? null
                  : () => _act(() async {
                      await _pause();
                      await client.forget();
                      if (mounted) {
                        setState(() {
                          remote = null;
                          file = null;
                        });
                      }
                    }),
            ),
          ),
          SelectableText(
            [
              ...(current['agents'] as List),
              ...(current['sessions'] as List),
              ...(current['workspaces'] as List),
            ].join(' · '),
          ),
          TextField(
            controller: path,
            decoration: InputDecoration(labelText: l.agentGatewayFile),
          ),
          Wrap(
            children: [
              IconButton(
                tooltip: l.agentWorkspace,
                icon: const Icon(Icons.folder_open),
                onPressed: busy
                    ? null
                    : () => _act(
                        () => _file(path.text.isEmpty ? '.' : path.text, true),
                      ),
              ),
              IconButton(
                tooltip: l.agentGatewayFile,
                icon: const Icon(Icons.article_outlined),
                onPressed: busy
                    ? null
                    : () => _act(() => _file(path.text, false)),
              ),
            ],
          ),
          if (file?['content'] case final String text) SelectableText(text),
          if (file?['entries'] case final List entries)
            for (final e in entries)
              ListTile(
                title: Text(e['name'] as String),
                leading: Icon(
                  e['type'] == 'directory'
                      ? Icons.folder
                      : Icons.description_outlined,
                ),
                onTap: busy
                    ? null
                    : () => _act(
                        () => _file(
                          '${file!['path']}/${e['name']}',
                          e['type'] == 'directory',
                        ),
                      ),
              ),
          TextField(
            controller: prompt,
            decoration: InputDecoration(labelText: l.agentGoalInput),
            maxLines: 3,
            minLines: 1,
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: busy ? null : () => _act(() => _submit('start')),
                child: Text(l.agentGoalStart),
              ),
              IconButton(
                icon: const Icon(Icons.schedule),
                tooltip: l.agentAutomation,
                onPressed: busy ? null : () => _act(_schedule),
              ),
              TextButton(
                onPressed: busy ? null : () => _act(() => _submit('queue')),
                child: Text(l.agentGoalQueue),
              ),
            ],
          ),
          for (final r in current['runs'] as List)
            ListTile(
              title: Text(r['id']),
              subtitle: Text(l.agentStatusLabel(r['status'])),
              trailing:
                  r['id'].toString().startsWith('gateway:') &&
                      ['active', 'queued'].contains(r['status'])
                  ? Wrap(
                      children: [
                        IconButton(
                          tooltip: l.agentGoalSteer,
                          icon: const Icon(Icons.edit),
                          onPressed: busy
                              ? null
                              : () => _act(
                                  () => _submit('steer', target: r['id']),
                                ),
                        ),
                        IconButton(
                          tooltip: l.stop,
                          icon: const Icon(Icons.stop),
                          onPressed: busy
                              ? null
                              : () => _act(
                                  () => _submit('stop', target: r['id']),
                                ),
                        ),
                      ],
                    )
                  : null,
            ),
          for (final r in current['runs'] as List)
            if (r['id'].toString().startsWith('gateway:') &&
                ['failed', 'cancelled'].contains(r['status']))
              TextButton(
                onPressed: busy
                    ? null
                    : () => _act(() => _submit('resume', target: r['id'])),
                child: Text('${l.resume} · ${r['id']}'),
              ),
          for (final answer in answers.values) SelectableText(answer),
          for (final t in current['tasks'] as List)
            ListTile(
              title: Text(t['id']),
              subtitle: Text(l.agentStatusLabel(t['status'])),
              trailing: PopupMenuButton<String>(
                enabled: !busy,
                onSelected: (action) => _act(
                  () =>
                      _submit(action, target: t['id'], revision: t['revision']),
                ),
                itemBuilder: (_) => [
                  if (t['readOnlyControls'] == true) ...[
                    if (['paused', 'blocked', 'waiting'].contains(t['status']))
                      PopupMenuItem(value: 'goalResume', child: Text(l.resume)),
                    PopupMenuItem(
                      value: 'goalQueue',
                      child: Text(l.agentGoalQueue),
                    ),
                    if (t['steerable'] == true)
                      PopupMenuItem(
                        value: 'goalSteer',
                        child: Text(l.agentGoalSteer),
                      ),
                  ],
                  PopupMenuItem(value: 'pause', child: Text(l.pause)),
                  PopupMenuItem(value: 'cancel', child: Text(l.cancel)),
                ],
              ),
            ),
          for (final approval in current['approvals'] as List)
            ListTile(
              title: Text(l.agentApprovalRequested),
              subtitle: Text(approval['id']),
              trailing: Wrap(
                children: [
                  for (final allow in [false, true])
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _act(
                              () => _submit(
                                allow ? 'approveRead' : 'deny',
                                target: approval['id'],
                              ),
                            ),
                      child: Text(allow ? l.agentApprove : l.agentDeny),
                    ),
                ],
              ),
            ),
          if ((current['requests'] as List).isNotEmpty)
            Text(
              l.agentGatewayRequests,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          for (final r in current['requests'] as List)
            ListTile(
              title: Text(r['id']),
              subtitle: Text(l.agentStatusLabel(r['status'])),
            ),
          for (final a in current['artifacts'] as List)
            ListTile(
              leading: const Icon(Icons.attachment),
              title: Text(a['name']),
              subtitle: Text('${a['size']} B'),
              onTap: busy ? null : () => _act(() => _artifact(a)),
              trailing: Platform.isAndroid || Platform.isIOS
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.download),
                      tooltip: l.save,
                      onPressed: busy
                          ? null
                          : () => _act(() => _artifact(a, save: true)),
                    ),
            ),
          for (final s in current['schedules'] as List)
            ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(s['id']),
              subtitle: Text(s['enabled'] == true ? l.start : l.pause),
              trailing: s['manageable'] != true
                  ? null
                  : Wrap(
                      children: [
                        IconButton(
                          icon: Icon(
                            s['enabled'] == true
                                ? Icons.pause
                                : Icons.play_arrow,
                          ),
                          tooltip: s['enabled'] == true ? l.pause : l.start,
                          onPressed: busy
                              ? null
                              : () => _act(
                                  () => _submit(
                                    s['enabled'] == true
                                        ? 'scheduleDisable'
                                        : 'scheduleEnable',
                                    target: s['id'],
                                  ),
                                ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.archive_outlined),
                          tooltip: l.delete,
                          onPressed: busy
                              ? null
                              : () => _act(
                                  () => _submit(
                                    'scheduleArchive',
                                    target: s['id'],
                                  ),
                                ),
                        ),
                      ],
                    ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(local ? l.agentGatewayLocal : l.agentGatewayRemote),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (hostAvailable)
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(l.agentGatewayLocal)),
                ButtonSegment(value: false, label: Text(l.agentGatewayRemote)),
              ],
              selected: {local},
              onSelectionChanged: busy
                  ? null
                  : (s) {
                      setState(() => local = s.first);
                      if (local) {
                        unawaited(_pause());
                      } else {
                        unawaited(_restore());
                      }
                    },
            ),
          if (busy) const LinearProgressIndicator(),
          if (error != null) SelectableText(error!),
          local ? _host() : _remote(),
        ],
      ),
    );
  }
}
