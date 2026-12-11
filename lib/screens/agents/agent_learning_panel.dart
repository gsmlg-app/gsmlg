import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:duskmoon_ui/duskmoon_ui.dart';
import 'package:flutter/material.dart';

typedef _LearningView = ({
  LearningPolicy policy,
  List<Map<String, dynamic>> candidates,
  List<Map<String, dynamic>> skills,
});

class AgentLearningPanel extends StatefulWidget {
  const AgentLearningPanel({
    super.key,
    required this.agentId,
    required this.sessionIds,
    required this.onMemoryChanged,
  });
  final String agentId;
  final List<String> sessionIds;
  final VoidCallback onMemoryChanged;
  @override
  State<AgentLearningPanel> createState() => _AgentLearningPanelState();
}

class _AgentLearningPanelState extends State<AgentLearningPanel> {
  late Future<_LearningView> _view;
  bool _busy = false;
  String? _error;
  AgentLearningService get service => context.read<AgentLearningService>();
  Future<_LearningView> _load() async {
    final agent = widget.agentId;
    final repo = service;
    return (
      policy: await repo.policy(agent),
      candidates: await repo.items(agent, 'candidate'),
      skills: await repo.items(agent, 'skill'),
    );
  }

  @override
  void initState() {
    super.initState();
    _view = _load();
  }

  @override
  void didUpdateWidget(AgentLearningPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.agentId != oldWidget.agentId) _view = _load();
  }

  Future<void> _action(
    Future<void> Function() action, {
    bool memoryChanged = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted && memoryChanged) widget.onMemoryChanged();
    } catch (e) {
      if (mounted) _error = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _view = _load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ExpansionTile(
      title: Text(l.agentLearningTitle),
      children: [
        FutureBuilder<_LearningView>(
          future: _view,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return SelectableText(snapshot.error.toString());
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final view = snapshot.requireData;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButton<LearningPolicy>(
                  value: view.policy,
                  isExpanded: true,
                  items: [
                    for (final mode in LearningPolicy.values)
                      DropdownMenuItem(
                        value: mode,
                        child: Text(switch (mode) {
                          LearningPolicy.off => l.agentLearningOff,
                          LearningPolicy.suggest => l.agentLearningSuggest,
                          LearningPolicy.autoScoped => l.agentLearningAuto,
                        }),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) {
                          if (v != null) {
                            _action(() => service.setPolicy(widget.agentId, v));
                          }
                        },
                ),
                if (widget.sessionIds.isNotEmpty &&
                    view.policy != LearningPolicy.off)
                  PopupMenuButton<String>(
                    enabled: !_busy,
                    onSelected: (id) => _action(() async {
                      await service.collect(
                        agentId: widget.agentId,
                        sessionId: id,
                      );
                    }, memoryChanged: true),
                    itemBuilder: (_) => [
                      for (final id in widget.sessionIds)
                        PopupMenuItem(value: id, child: Text(id)),
                    ],
                    child: ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(l.agentLearningCollect),
                    ),
                  ),
                if (_error != null) SelectableText(_error!),
                if (_busy) const LinearProgressIndicator(),
                for (final candidate in view.candidates.where(
                  (c) => c['status'] == 'suggested',
                ))
                  _candidate(candidate, view),
                for (final skill in view.skills) _skill(skill),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _candidate(Map<String, dynamic> c, _LearningView view) {
    final l = context.l10n;
    final current = view.skills
        .where((s) => s['name'] == c['name'])
        .firstOrNull;
    final body = c['body'] as String;
    final source = (c['source'] as List).map((e) => e['id']).join(', ');
    return ExpansionTile(
      title: Text(
        c['name'] as String? ?? body,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text('${c['scope']} · ${c['status']}'),
      children: [
        SelectableText(l.memoryInspectorSource(source)),
        if (current != null)
          SelectableText(
            (current['body'] as String)
                .split('\n')
                .map((s) => '- $s')
                .join('\n'),
          ),
        SelectableText(body.split('\n').map((s) => '+ $s').join('\n')),
        Wrap(
          children: [
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _action(() async {
                      final status = await service.apply(
                        widget.agentId,
                        c['id'] as String,
                        expectedRevision: c['revision'] as int,
                      );
                      if (status == 'requires_review') {
                        throw StateError(l.memoryInspectorConflict);
                      }
                    }, memoryChanged: true),
              child: Text(l.agentLearningApply),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _action(
                      () => service.dismiss(
                        widget.agentId,
                        c['id'] as String,
                        c['revision'] as int,
                      ),
                    ),
              child: Text(l.agentLearningDismiss),
            ),
          ],
        ),
      ],
    );
  }

  Widget _skill(Map<String, dynamic> item) {
    final l = context.l10n;
    final name = item['name'] as String;
    final rev = item['revision'] as int;
    return ExpansionTile(
      title: Text(name),
      subtitle: Text(l.memoryInspectorRevision(rev)),
      children: [
        SelectableText(item['body'] as String),
        SelectableText(l.memoryInspectorSource(item['source'] as String)),
        Wrap(
          children: [
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _action(
                      () => service.reviseSkill(
                        widget.agentId,
                        name,
                        expectedRevision: rev,
                        enabled: item['enabled'] != true,
                      ),
                    ),
              child: Text(
                item['enabled'] == true
                    ? l.memoryInspectorDisable
                    : l.memoryInspectorEnable,
              ),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _action(
                      () => service.reviseSkill(
                        widget.agentId,
                        name,
                        expectedRevision: rev,
                        locked: item['locked'] != true,
                      ),
                    ),
              child: Text(
                item['locked'] == true
                    ? l.agentLearningUnlock
                    : l.agentLearningLock,
              ),
            ),
            if (rev > 1)
              PopupMenuButton<int>(
                enabled: !_busy,
                onSelected: (n) => _action(
                  () => service.reviseSkill(
                    widget.agentId,
                    name,
                    expectedRevision: rev,
                    restoreVersion: n,
                  ),
                ),
                itemBuilder: (_) => [
                  for (var n = rev - 1; n >= 1; n--)
                    PopupMenuItem(
                      value: n,
                      child: Text(l.memoryInspectorRevision(n)),
                    ),
                ],
                child: Text(l.agentLearningRollback),
              ),
          ],
        ),
      ],
    );
  }
}
