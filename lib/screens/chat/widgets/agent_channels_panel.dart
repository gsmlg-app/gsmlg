import 'dart:convert';
import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AgentChannelsPanel extends StatefulWidget {
  const AgentChannelsPanel({
    super.key,
    required this.agentId,
    required this.sessionId,
    required this.onSelection,
  });
  final String agentId;
  final String sessionId;
  final ValueChanged<String?> onSelection;
  @override
  State<AgentChannelsPanel> createState() => _AgentChannelsPanelState();
}

class _AgentChannelsPanelState extends State<AgentChannelsPanel> {
  late final channels = context.read<AgentChannels>();
  late var rows = channels.bindings(widget.agentId);
  String? selected, error;
  @override
  void didUpdateWidget(AgentChannelsPanel old) {
    super.didUpdateWidget(old);
    if (widget.agentId != old.agentId || widget.sessionId != old.sessionId) {
      rows = channels.bindings(widget.agentId);
      selected = null;
      error = null;
    }
  }

  Future<void> add(String transport) async {
    final chosen =
        await showDialog<
          ({String secret, String sender, String chat, String endpoint})
        >(context: context, builder: (dialog) => _ChannelForm(transport));
    if (chosen == null || !mounted) return;
    try {
      final id = await channels.configure(
        agentId: widget.agentId,
        sessionId: widget.sessionId,
        transport: transport,
        secret: chosen.secret,
        sender: transport == 'telegram' ? chosen.sender : null,
        chat: transport == 'telegram' ? chosen.chat : null,
        endpoint: transport == 'webhook' ? Uri.parse(chosen.endpoint) : null,
      );
      if (mounted) {
        setState(() {
          selected = id;
          error = null;
        });
        widget.onSelection(id);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> decide(String id, bool allow) async {
    try {
      await channels.reviewRead(
        id: id,
        agentId: widget.agentId,
        sessionId: widget.sessionId,
        allow: allow,
      );
      if (mounted) setState(() => error = null);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> remove(String id) async {
    try {
      await channels.revoke(widget.agentId, id);
      if (mounted && selected == id) {
        setState(() => selected = null);
        widget.onSelection(null);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ExpansionTile(
      title: Text(l.agentChannels),
      children: [
        OverflowBar(
          children: [
            for (final transport in ['telegram', 'webhook'])
              TextButton.icon(
                onPressed: () => add(transport),
                icon: const Icon(Icons.add),
                label: Text(transport == 'telegram' ? 'Telegram' : 'Webhook'),
              ),
          ],
        ),
        if (error != null) SelectableText(error!),
        StreamBuilder<List<AgentChannelBindingTableData>>(
          stream: rows,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return SelectableText(snapshot.error.toString());
            }
            final current = (snapshot.data ?? [])
                .where((b) => b.sessionId == widget.sessionId && b.enabled)
                .toList();
            return Column(
              children: [
                if (current.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey((selected, current.length)),
                    initialValue: current.any((b) => b.id == selected)
                        ? selected
                        : '',
                    decoration: InputDecoration(
                      labelText: l.agentChannelDelivery,
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('—')),
                      for (final row in current)
                        DropdownMenuItem(
                          value: row.id,
                          child: Text(
                            '${row.transport} · ${row.id.substring(0, 8)}',
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      setState(() => selected = v == '' ? null : v);
                      widget.onSelection(selected);
                    },
                  ),
                for (final row in current) ...[
                  ListTile(
                    title: Text(
                      row.transport == 'telegram' ? 'Telegram' : 'Webhook',
                    ),
                    subtitle: SelectableText(
                      [
                        if (row.transport == 'webhook')
                          '/v1/channels/webhook/${row.id}',
                        if (row.transport == 'webhook')
                          jsonDecode(row.subject)['endpoint']
                        else
                          "${jsonDecode(row.subject)['chat']} / ${jsonDecode(row.subject)['sender']}",
                        if (channels.issues[row.id] != null)
                          channels.issues[row.id],
                      ].whereType<String>().join('\n'),
                    ),
                    trailing: IconButton(
                      tooltip: l.delete,
                      onPressed: () => remove(row.id),
                      icon: const Icon(Icons.link_off),
                    ),
                  ),
                  StreamBuilder<List<AgentChannelInboxTableData>>(
                    stream: channels.pendingReads(row.id),
                    builder: (context, requests) => Column(
                      children: [
                        for (final request
                            in requests.data ?? <AgentChannelInboxTableData>[])
                          ListTile(
                            title: Text(l.agentApprovalRequested),
                            subtitle: SelectableText(
                              'list_files (./, 24) → ${jsonDecode(row.subject)[row.transport == 'telegram' ? 'chat' : 'endpoint']}',
                            ),
                            trailing: Wrap(
                              children: [
                                IconButton(
                                  tooltip: l.agentDeny,
                                  icon: const Icon(Icons.close),
                                  onPressed: () => decide(request.id, false),
                                ),
                                IconButton(
                                  tooltip: l.agentApprove,
                                  icon: const Icon(Icons.check),
                                  onPressed: () => decide(request.id, true),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ChannelForm extends StatefulWidget {
  const _ChannelForm(this.transport);
  final String transport;
  @override
  State<_ChannelForm> createState() => _ChannelFormState();
}

class _ChannelFormState extends State<_ChannelForm> {
  final secret = TextEditingController(),
      sender = TextEditingController(),
      chat = TextEditingController(),
      endpoint = TextEditingController();
  @override
  void dispose() {
    for (final c in [secret, sender, chat, endpoint]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget field(
      TextEditingController c,
      String label, {
      bool password = false,
    }) => TextField(
      controller: c,
      obscureText: password,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label),
    );
    return AlertDialog(
      title: Text(widget.transport == 'telegram' ? 'Telegram' : 'Webhook'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.transport == 'telegram') ...[
              field(sender, l.agentChannelSender),
              field(chat, l.agentChannelChat),
            ] else
              field(endpoint, l.agentChannelEndpoint),
            field(secret, l.agentChannelSecret, password: true),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            secret: secret.text.trim(),
            sender: sender.text.trim(),
            chat: chat.text.trim(),
            endpoint: endpoint.text.trim(),
          )),
          child: Text(l.save),
        ),
      ],
    );
  }
}
