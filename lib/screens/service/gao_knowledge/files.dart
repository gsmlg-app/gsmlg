part of 'gao_knowledge_screen.dart';

enum _ListMode { files, pending, conflicts }

enum _Action { edit, saveAs, rename, replace, export, delete, compare }

class _FileBrowser extends StatefulWidget {
  const _FileBrowser({super.key, required this.replica, required this.entries});
  final KnowledgeReplica replica;
  final List<KnowledgeEntry> entries;

  @override
  State<_FileBrowser> createState() => _FileBrowserState();
}

class _FileBrowserState extends State<_FileBrowser> {
  String prefix = '';
  _ListMode mode = _ListMode.files;
  String get id => widget.replica.id;
  KnowledgeBloc get bloc => context.read<KnowledgeBloc>();

  Future<void> _import([KnowledgeEntry? entry]) async {
    final l = context.l10n;
    final file = await FilePicker.pickFile();
    if (!mounted || file == null) return;
    final path =
        entry?.path ??
        await _pathDialog(context, l.knowledgeImport, '$prefix${file.name}');
    if (path == null || !mounted) return;
    if (entry != null &&
        !await _confirm(
          context,
          l.knowledgeReplace,
          l.knowledgeConfirmReplace(path),
        )) {
      return;
    }
    if (mounted) {
      await bloc.save(
        id,
        path,
        await file.readAsBytes(),
        expectedSeq: entry?.seq ?? 0,
      );
    }
  }

  Future<void> _openEditor([KnowledgeEntry? entry]) async {
    final path =
        entry?.path ??
        await _pathDialog(context, context.l10n.knowledgeNew, prefix);
    if (!mounted || path == null) return;
    var text = const EditorText();
    if (entry != null) {
      try {
        if (entry.size > editorMaximumFileSize) {
          throw const EditorFileException(EditorFailure.tooLarge);
        }
        text = EditorText.decode(await bloc.read(id, entry));
      } on EditorFileException {
        if (!mounted) return;
        final l = context.l10n;
        if (await _confirm(context, l.knowledgeExport, l.knowledgeBinary) &&
            mounted) {
          await _export(bloc, id, entry);
        }
        return;
      }
    }
    if (!mounted) return;
    final controller = bloc;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditorDialog(
        bloc: controller,
        id: id,
        path: path,
        seq: entry?.seq ?? 0,
        source: text,
      ),
    );
  }

  Future<void> _action(KnowledgeEntry entry, _Action action) =>
      _run(context, () async {
        final l = context.l10n;
        switch (action) {
          case _Action.edit:
            await _openEditor(entry);
          case _Action.export:
            await _export(bloc, id, entry);
          case _Action.replace:
            await _import(entry);
          case _Action.delete:
            if (await _confirm(
                  context,
                  l.delete,
                  l.knowledgeConfirmDelete(entry.path),
                ) &&
                mounted) {
              await bloc.delete(id, entry);
            }
          case _Action.rename:
          case _Action.saveAs:
            final rename = action == _Action.rename;
            final target = await _pathDialog(
              context,
              rename ? l.knowledgeRename : l.editorSaveAs,
              entry.path,
            );
            if (!mounted || target == null || target == entry.path) return;
            if (rename) {
              await bloc.rename(id, entry, target);
            } else {
              await bloc.save(
                id,
                target,
                await bloc.read(id, entry),
                expectedSeq: 0,
              );
            }
          case _Action.compare:
            final controller = bloc;
            await showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) =>
                  _ConflictDialog(bloc: controller, id: id, entry: entry),
            );
        }
      });

  @override
  Widget build(BuildContext context) {
    final r = widget.replica;
    final l = context.l10n;
    final folders = <String>{};
    final files = <KnowledgeEntry>[];
    for (final entry in widget.entries) {
      switch (mode) {
        case _ListMode.pending:
          if (entry.pending) files.add(entry);
        case _ListMode.conflicts:
          if (entry.conflict) files.add(entry);
        case _ListMode.files:
          if (!entry.path.startsWith(prefix)) continue;
          final rest = entry.path.substring(prefix.length);
          final slash = rest.indexOf('/');
          if (slash < 0) {
            files.add(entry);
          } else {
            folders.add(rest.substring(0, slash));
          }
      }
    }
    final directories = folders.toList()..sort();
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _Progress(replica: r)),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: Wrap(
              spacing: 8,
              children: [
                for (final item in _ListMode.values)
                  ChoiceChip(
                    label: Text(switch (item) {
                      _ListMode.files => l.knowledgeFiles,
                      _ListMode.pending =>
                        '${l.knowledgePending} · ${r.pending}',
                      _ListMode.conflicts =>
                        '${l.knowledgeConflicts} · ${r.conflicts}',
                    }),
                    selected: item == mode,
                    onSelected: (_) => setState(() => mode = item),
                  ),
              ],
            ),
          ),
        ),
        if (mode == _ListMode.files)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  if (prefix.isNotEmpty)
                    BackButton(
                      onPressed: () => setState(() {
                        prefix = prefix.substring(
                          0,
                          prefix.lastIndexOf('/', prefix.length - 2) + 1,
                        );
                      }),
                    ),
                  Expanded(
                    child: Text(
                      '/$prefix',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: l.knowledgeImport,
                    icon: const Icon(Icons.file_upload_outlined),
                    onPressed: r.ready ? () => _run(context, _import) : null,
                  ),
                  IconButton(
                    tooltip: l.knowledgeNew,
                    icon: const Icon(Icons.note_add_outlined),
                    onPressed: r.ready
                        ? () => _run(context, _openEditor)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        if (directories.isEmpty && files.isEmpty && r.ready)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(l.knowledgeEmpty)),
            ),
          ),
        SliverList.builder(
          itemCount: directories.length + files.length,
          itemBuilder: (context, index) {
            if (index < directories.length) {
              final folder = directories[index];
              return ListTile(
                leading: Icon(
                  Icons.folder_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(folder),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => prefix += '$folder/'),
              );
            }
            final e = files[index - directories.length];
            final actions = <_Action, String>{
              if (e.conflict) _Action.compare: l.knowledgeCompare,
              if (e.available && !e.deleted) ...{
                if (!e.conflict) _Action.edit: l.edit,
                _Action.export: l.knowledgeExport,
                _Action.saveAs: l.editorSaveAs,
                if (!e.conflict) ...{
                  _Action.replace: l.knowledgeReplace,
                  _Action.rename: l.knowledgeRename,
                  _Action.delete: l.delete,
                },
              },
            };
            return ListTile(
              leading: Icon(
                e.conflict || e.error != null
                    ? Icons.warning_amber_rounded
                    : e.deleted
                    ? Icons.delete_outline
                    : !e.available
                    ? Icons.cloud_download_outlined
                    : e.pending
                    ? Icons.cloud_upload_outlined
                    : Icons.description_outlined,
                color: e.conflict || e.error != null
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
              title: Text(
                mode == _ListMode.files
                    ? e.path.substring(prefix.length)
                    : e.path,
              ),
              subtitle: Text(
                [
                  if (e.error case final code?) _message(context, code),
                  if (e.conflict) l.knowledgeConflicts,
                  if (e.deleted) l.knowledgeDeleted else _size(e.size),
                  if (!e.available && !e.deleted)
                    l.knowledgeWaiting
                  else if (e.pending && !e.conflict)
                    l.knowledgePending,
                ].join(' · '),
              ),
              onTap: actions.isEmpty
                  ? null
                  : () => _action(e, actions.keys.first),
              trailing: actions.isEmpty
                  ? null
                  : PopupMenuButton<_Action>(
                      itemBuilder: (_) => [
                        for (final action in actions.entries)
                          PopupMenuItem(
                            value: action.key,
                            child: Text(action.value),
                          ),
                      ],
                      onSelected: (action) => _action(e, action),
                    ),
            );
          },
        ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.replica});
  final KnowledgeReplica replica;

  @override
  Widget build(BuildContext context) {
    final r = replica;
    final l = context.l10n;
    final theme = Theme.of(context);
    final bloc = context.read<KnowledgeBloc>();
    final last = r.lastSync?.toLocal();
    final format = MaterialLocalizations.of(context);
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _status(context, r),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (r.connected) ...[
                  IconButton(
                    onPressed: () =>
                        _run(context, () => bloc.setPaused(r.id, !r.paused)),
                    tooltip: r.paused ? l.resume : l.pause,
                    icon: Icon(r.paused ? Icons.play_arrow : Icons.pause),
                  ),
                  IconButton(
                    onPressed: r.paused || r.syncing
                        ? null
                        : () => _run(context, () => bloc.sync(r.id)),
                    tooltip: l.knowledgeSync,
                    icon: const Icon(Icons.sync),
                  ),
                ],
              ],
            ),
            if (!r.ready)
              Text(l.knowledgePages(r.pages))
            else
              Text(
                '${r.downloaded}/${r.total} · ${_size(r.bytes)} / ${_size(r.totalBytes)}',
              ),
            if (!r.complete || r.syncing)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(
                  value: r.ready && r.total > 0 && r.downloaded < r.total
                      ? r.downloaded / r.total
                      : r.syncing
                      ? null
                      : 0,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final item in [
                  ('Admin', r.adminReady),
                  (l.knowledgeInventory, r.ready),
                  ('S3', r.s3Ready),
                  (l.knowledgeReady, r.complete),
                ])
                  Tooltip(
                    message: item.$2
                        ? l.knowledgeVerified
                        : l.knowledgeUnverified,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.$2
                              ? Icons.check_circle_outline
                              : Icons.circle_outlined,
                          size: 16,
                          color: item.$2
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outline,
                        ),
                        const SizedBox(width: 4),
                        Text(item.$1, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
              ],
            ),
            if (r.uncertain > 0)
              Text('${l.knowledgeUncertain} · ${r.uncertain}'),
            if (last != null)
              Text(
                l.knowledgeLast(
                  '${format.formatMediumDate(last)} ${format.formatTimeOfDay(TimeOfDay.fromDateTime(last))}',
                ),
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
