import 'package:app_adaptive_widgets/app_adaptive_widgets.dart';
import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:duskmoon_ui/duskmoon_ui.dart';
import 'package:flutter/material.dart';
import 'package:gsmlg/destination.dart';
import 'package:gsmlg/screens/home/home_screen.dart';

import 'agent_learning_panel.dart';
import 'agent_plugins_panel.dart';

typedef _Inspection = ({
  List<String> sessionIds,
  List<MemoryEntry> entries,
  MemoryScopeAccess access,
});

class MemoryInspectorScreen extends StatefulWidget {
  const MemoryInspectorScreen({required this.agentId, super.key});

  static const name = 'MemoryInspector';
  static const path = 'memory';
  final String agentId;

  @override
  State<MemoryInspectorScreen> createState() => _MemoryInspectorScreenState();
}

class _MemoryInspectorScreenState extends State<MemoryInspectorScreen> {
  late Future<_Inspection> _view;
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _view = _load();
  }

  @override
  void didUpdateWidget(MemoryInspectorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.agentId != widget.agentId) {
      _status = null;
      _view = _load();
    }
  }

  Future<_Inspection> _load() async {
    final id = widget.agentId;
    final storage = context.read<ChatStorageRepository>();
    final memory = context.read<ScopedMemoryProvider>();
    final sessions = await storage.loadConversations(agentId: id);
    final ids = sessions.map((s) => s.id).toList();
    return (
      sessionIds: ids,
      entries: await memory.inspect(agentId: id, sessionIds: ids),
      access: await memory.scopeAccess(id),
    );
  }

  Future<void> _operate(Future<String?> Function() action) async {
    if (_busy) return;
    final id = widget.agentId;
    setState(() => _busy = true);
    String? status;
    try {
      status = await action();
    } catch (e) {
      status = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (id == widget.agentId) {
            _status = status;
            _view = _load();
          }
        });
      }
    }
  }

  Future<void> _backfill(_Inspection view) => _operate(() async {
    final l10n = context.l10n;
    final result = await context
        .read<ScopedMemoryProvider>()
        .backfillAgentIndex(
          agentId: widget.agentId,
          sessionIds: view.sessionIds,
        );
    return result.version == null
        ? l10n.memoryInspectorUnavailable
        : l10n.memoryInspectorIndexProgress(
            result.indexed,
            result.total,
            result.failed,
          );
  });

  Future<void> _revise(
    _Inspection view,
    MemoryEntry entry,
    MemoryEntryState state, {
    String? text,
  }) => _operate(() async {
    final l10n = context.l10n;
    final result = await context
        .read<ScopedMemoryProvider>()
        .reviseFromInspector(
          agentId: widget.agentId,
          sessionIds: view.sessionIds,
          id: entry.id,
          expectedRevision: entry.revision,
          state: state,
          content: text,
        );
    return result['status'] == 'conflict'
        ? l10n.memoryInspectorConflict
        : result['error'] as String?;
  });

  Future<void> _edit(_Inspection view, MemoryEntry entry) async {
    final l10n = context.l10n;
    var text = entry.content;
    final value = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.edit),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          minLines: 2,
          maxLines: 8,
          onChanged: (value) => text = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, text),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (mounted && value != null) {
      await _revise(view, entry, entry.state, text: value);
    }
  }

  Future<void> _forget(_Inspection view, MemoryEntry entry) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.delete),
        content: Text(l10n.memoryInspectorDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _revise(view, entry, MemoryEntryState.deleted);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppAdaptiveScaffold(
      navigationRestoreInHeader: true,
      selectedIndex: Destinations.indexOf(const Key(HomeScreen.name), context),
      destinations: Destinations.navs(context),
      onSelectedIndexChange: (idx) => Destinations.changeHandler(idx, context),
      body: (_) => Scaffold(
        appBar: DmAppBar(
          restoreNavigation: true,
          title: Text(l10n.memoryInspectorTitle),
        ),
        body: FutureBuilder<_Inspection>(
          future: _view,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(snapshot.error.toString()),
                    TextButton(
                      onPressed: () => setState(() => _view = _load()),
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData ||
                snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final view = snapshot.requireData;
            return ListView.builder(
              itemCount: view.entries.length + 1,
              itemBuilder: (_, index) {
                if (index != 0) return _entry(view, view.entries[index - 1]);
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.manage_search),
                        onPressed: _busy ? null : () => _backfill(view),
                        label: Text(l10n.memoryInspectorBackfill),
                      ),
                      if (_busy) const LinearProgressIndicator(),
                      if (_status != null) Text(_status!),
                      ExpansionTile(
                        title: Text(l10n.agentMemoryAccess),
                        children: [
                          for (final kind in MemoryScopeAccess.kinds)
                            ListTile(
                              title: Text(kind),
                              subtitle: Wrap(
                                spacing: 8,
                                children: [
                                  for (final writing in [false, true])
                                    FilterChip(
                                      label: Text(
                                        writing
                                            ? l10n.agentMemoryWrite
                                            : l10n.agentMemoryRead,
                                      ),
                                      selected:
                                          (writing
                                                  ? view.access.write
                                                  : view.access.read)
                                              .contains(kind),
                                      onSelected: _busy
                                          ? null
                                          : (allow) => _operate(() async {
                                              await context
                                                  .read<ScopedMemoryProvider>()
                                                  .setScopeAccess(
                                                    widget.agentId,
                                                    kind: kind,
                                                    write: writing,
                                                    allow: allow,
                                                  );
                                              return null;
                                            }),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      AgentPluginsPanel(agentId: widget.agentId),
                      AgentLearningPanel(
                        agentId: widget.agentId,
                        sessionIds: view.sessionIds,
                        onMemoryChanged: () => setState(() => _view = _load()),
                      ),
                      if (view.entries.isEmpty) Text(l10n.memoryInspectorEmpty),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _entry(_Inspection view, MemoryEntry entry) {
    final l10n = context.l10n;
    final indexed = context.read<ScopedMemoryProvider>().isIndexed(entry);
    final status = switch (entry.state) {
      MemoryEntryState.disabled => l10n.memoryInspectorDisabled,
      MemoryEntryState.deleted => l10n.memoryInspectorDeleted,
      MemoryEntryState.active =>
        indexed == true
            ? l10n.memoryInspectorIndexed
            : l10n.memoryInspectorPending,
    };
    return ExpansionTile(
      key: ValueKey(entry.id),
      title: Text(
        entry.state == MemoryEntryState.deleted
            ? l10n.memoryInspectorDeleted
            : entry.content,
      ),
      subtitle: Text(
        [
          entry.scope,
          l10n.memoryInspectorRevision(entry.revision),
          status,
        ].join(' · '),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        SelectableText(
          l10n.memoryInspectorSource(
            [entry.provenance, ?entry.sourceId].join(' · '),
          ),
        ),
        for (final rev in entry.revisions.reversed)
          SelectableText(
            [
              l10n.memoryInspectorRevision(rev['revision'] as int),
              rev['changedBy'],
              rev['at'],
            ].join(' · '),
          ),
        if (entry.state != MemoryEntryState.deleted)
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: _busy ? null : () => _edit(view, entry),
                child: Text(l10n.edit),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _revise(
                        view,
                        entry,
                        entry.isActive
                            ? MemoryEntryState.disabled
                            : MemoryEntryState.active,
                      ),
                child: Text(
                  entry.isActive
                      ? l10n.memoryInspectorDisable
                      : l10n.memoryInspectorEnable,
                ),
              ),
              TextButton(
                onPressed: _busy ? null : () => _forget(view, entry),
                child: Text(l10n.delete),
              ),
            ],
          ),
      ],
    );
  }
}
