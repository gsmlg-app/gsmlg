import 'dart:convert';

import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AgentPluginsPanel extends StatefulWidget {
  const AgentPluginsPanel({required this.agentId, super.key});
  final String agentId;
  @override
  State<AgentPluginsPanel> createState() => _AgentPluginsPanelState();
}

class _AgentPluginsPanelState extends State<AgentPluginsPanel> {
  AgentPluginRepository get repo =>
      context.read<AgentWorkspaceRepository>().plugins;
  late Future<List<Map<String, dynamic>>> _data;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _data = repo.installed(widget.agentId);
  }

  @override
  void didUpdateWidget(AgentPluginsPanel old) {
    super.didUpdateWidget(old);
    if (widget.agentId != old.agentId) _data = repo.installed(widget.agentId);
  }

  Future<void> action(Future<void> Function(String agentId) work) async {
    if (_busy) return;
    final id = widget.agentId;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work(id);
    } catch (e) {
      if (mounted && id == widget.agentId) _error = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _data = repo.installed(widget.agentId);
        });
      }
    }
  }

  Future<void> import(String id, {Map? previous}) async {
    final directory = await getDirectoryPath();
    if (directory == null || !mounted || id != widget.agentId) return;
    try {
      await repo.install(
        id,
        directory,
        expectedRevision: previous?['revision'] as int?,
        expectedName: previous?['name'] as String?,
        review: (manifest) async {
          if (!mounted || id != widget.agentId) throw const _ImportCancelled();
          final l = context.l10n;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text('${manifest['name']} · ${manifest['version']}'),
              content: SingleChildScrollView(
                child: SelectableText(
                  const JsonEncoder.withIndent('  ').convert({
                    'root': manifest['root'],
                    'servers': manifest['servers'],
                    'skills': [
                      for (final s in (manifest['skills'] as List).cast<Map>())
                        s['name'],
                    ],
                  }),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: Text(l.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: Text(
                    previous == null
                        ? l.agentPluginImport
                        : l.agentPluginUpdate,
                  ),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted || id != widget.agentId) {
            throw const _ImportCancelled();
          }
        },
      );
    } on _ImportCancelled {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ExpansionTile(
      title: Text(l.agentPluginsTitle),
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : () => action(import),
          icon: const Icon(Icons.folder_open),
          label: Text(l.agentPluginImport),
        ),
        if (_error != null) SelectableText(_error!),
        FutureBuilder(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return SelectableText(snapshot.error.toString());
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            return Column(
              children: [
                for (final item in snapshot.requireData)
                  ExpansionTile(
                    title: Text('${item['name']} · ${item['version']}'),
                    subtitle: Text(item['description'] as String),
                    children: [
                      SelectableText(item['root'] as String),
                      for (final entry in (item['servers'] as Map).entries)
                        ListTile(
                          title: Text(entry.key.toString()),
                          subtitle: Text(
                            entry.value['unsupportedReason'] != null
                                ? l.agentPluginDesktopOnly
                                : entry.value['type'] as String,
                          ),
                        ),
                      for (final skill in (item['skills'] as List).cast<Map>())
                        ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text(skill['name'] as String),
                        ),
                      OverflowBar(
                        children: [
                          Switch(
                            value: item['enabled'] as bool,
                            onChanged: _busy
                                ? null
                                : (value) => action(
                                    (id) => repo.change(
                                      id,
                                      item['name'] as String,
                                      expectedRevision: item['revision'] as int,
                                      enabled: value,
                                    ),
                                  ),
                          ),
                          IconButton(
                            tooltip: l.agentPluginUpdate,
                            icon: const Icon(Icons.upgrade),
                            onPressed: _busy
                                ? null
                                : () => action(
                                    (id) => import(id, previous: item),
                                  ),
                          ),
                          IconButton(
                            tooltip: l.delete,
                            icon: const Icon(Icons.delete_outline),
                            onPressed: _busy
                                ? null
                                : () => action(
                                    (id) => repo.change(
                                      id,
                                      item['name'] as String,
                                      expectedRevision: item['revision'] as int,
                                      uninstall: true,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ImportCancelled {
  const _ImportCancelled();
}
