part of 'gao_knowledge_screen.dart';

Future<String?> _pathDialog(
  BuildContext context,
  String title,
  String initial,
) {
  var path = initial;
  return showDialog<String>(
    context: context,
    builder: (context) {
      void submit() {
        if (path.isNotEmpty) Navigator.pop(context, path);
      }

      return AlertDialog(
        title: Text(title),
        content: TextFormField(
          key: const Key('knowledge-path'),
          initialValue: initial,
          autofocus: true,
          autocorrect: false,
          decoration: InputDecoration(labelText: context.l10n.knowledgePath),
          onChanged: (value) => path = value,
          onFieldSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(onPressed: submit, child: Text(context.l10n.save)),
        ],
      );
    },
  );
}

Future<void> _export(
  KnowledgeBloc bloc,
  String id,
  KnowledgeEntry entry, {
  bool remote = false,
}) async {
  final bytes = await bloc.read(id, entry, remote: remote);
  await FilePicker.saveFile(fileName: entry.path.split('/').last, bytes: bytes);
}

class _EditorDialog extends StatefulWidget {
  const _EditorDialog({
    required this.bloc,
    required this.id,
    required this.path,
    required this.seq,
    required this.source,
  });
  final KnowledgeBloc bloc;
  final String id, path;
  final int seq;
  final EditorText source;

  @override
  State<_EditorDialog> createState() => _EditorDialogState();
}

class _EditorDialogState extends State<_EditorDialog> {
  late final controller = dm.EditorViewController(
    text: widget.source.text,
    extensions: [dm.historyExtension()],
  );
  String? error;
  bool busy = false;

  VoidCallback? _unregister;

  @override
  void initState() {
    super.initState();
    _unregister = AppExitGuard.register(context, _confirmExit);
  }

  Future<bool> _confirmExit() async {
    if (busy || ModalRoute.of(context)?.isCurrent != true) return false;
    if (controller.text == widget.source.text) return true;
    return confirmUnsavedChanges(context, save: _save, name: widget.path);
  }

  @override
  void dispose() {
    _unregister?.call();
    controller.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (busy) return;
    if (controller.text != widget.source.text &&
        !await _confirm(
          context,
          context.l10n.editorDiscard,
          context.l10n.editorConfirmMessage,
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<bool> _save({bool copy = false}) async {
    final path = copy
        ? await _pathDialog(context, context.l10n.editorSaveAs, widget.path)
        : widget.path;
    if (!mounted || path == null) return false;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.bloc.save(
        widget.id,
        path,
        widget.source.encode(controller.text),
        expectedSeq: copy ? 0 : widget.seq,
      );
      if (mounted) Navigator.pop(context);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is EditorFileException
              ? context.l10n.editorTooLarge
              : _message(context, e);
        });
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _close();
    },
    child: Dialog.fullscreen(
      child: SafeArea(
        child: Column(
          children: [
            AppBar(
              leading: CloseButton(onPressed: _close),
              title: Text(widget.path),
              actions: [
                IconButton(
                  tooltip: context.l10n.editorSaveAs,
                  icon: const Icon(Icons.save_as_outlined),
                  onPressed: busy ? null : () => _save(copy: true),
                ),
                TextButton(
                  key: const Key('knowledge-save'),
                  onPressed: busy ? null : _save,
                  child: Text(context.l10n.save),
                ),
              ],
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: ExcludeFocus(
                excluding: busy,
                child: AbsorbPointer(
                  absorbing: busy,
                  child: dm.DmCodeEditor(
                    key: const Key('knowledge-editor'),
                    controller: controller,
                    language: dm.LanguageRegistry.byExtension(
                      widget.path.split('.').last.toLowerCase(),
                    )?.language.name,
                    readOnly: busy,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ConflictDialog extends StatefulWidget {
  const _ConflictDialog({
    required this.bloc,
    required this.id,
    required this.entry,
  });
  final KnowledgeBloc bloc;
  final String id;
  final KnowledgeEntry entry;

  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  static const _previewLimit = 128 * 1024;
  KnowledgeEntry get entry => widget.entry;
  bool busy = false;
  String? error;
  late final previews = {
    for (final remote in [false, true]) remote: _preview(remote),
  };

  Future<String?> _preview(bool remote) async {
    if ((remote ? !entry.remoteAvailable : !entry.available) ||
        (remote ? entry.remoteSize ?? 0 : entry.size) > _previewLimit) {
      return null;
    }
    try {
      return EditorText.decode(
        await widget.bloc.read(widget.id, entry, remote: remote),
      ).text;
    } on EditorFileException {
      return null;
    }
  }

  Future<void> _resolve(KnowledgeResolution resolution) async {
    String? newPath;
    if (resolution == KnowledgeResolution.both) {
      newPath = await _pathDialog(
        context,
        context.l10n.editorSaveAs,
        entry.path,
      );
      if (!mounted || newPath == null) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.bloc.resolve(widget.id, entry, resolution, newPath: newPath);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = _message(context, e);
        });
      }
    }
  }

  Widget _version(bool remote) {
    final l = context.l10n;
    final deleted = remote ? entry.remoteDeleted : entry.deleted;
    final available = remote ? entry.remoteAvailable : entry.available;
    final size = remote ? entry.remoteSize : entry.size;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    remote ? l.knowledgeRemote : l.knowledgeLocal,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (available && size != null) Text(_size(size)),
                if (available)
                  IconButton(
                    tooltip: l.knowledgeExport,
                    icon: const Icon(Icons.file_download_outlined),
                    onPressed: () => _run(
                      context,
                      () => _export(
                        widget.bloc,
                        widget.id,
                        entry,
                        remote: remote,
                      ),
                    ),
                  ),
              ],
            ),
            if (!available)
              Text(deleted ? l.knowledgeDeleted : l.knowledgeWaiting)
            else
              Expanded(
                child: FutureBuilder<String?>(
                  future: previews[remote],
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return SingleChildScrollView(
                      primary: false,
                      child: SelectableText(
                        snapshot.hasError
                            ? l.editorReadFailed
                            : snapshot.data ?? l.knowledgeBinary,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ready = !busy && (entry.remoteAvailable || entry.remoteDeleted);
    return PopScope(
      canPop: !busy,
      child: Dialog.fullscreen(
        child: SafeArea(
          child: Column(
            children: [
              AppBar(
                title: Text(l.knowledgeCompare),
                leading: CloseButton(
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
              Text(entry.path, maxLines: 2, overflow: TextOverflow.ellipsis),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, bounds) => Flex(
                    direction: bounds.maxWidth < 600
                        ? Axis.vertical
                        : Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _version(false)),
                      Expanded(child: _version(true)),
                    ],
                  ),
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in [
                      (KnowledgeResolution.local, l.knowledgeKeepLocal),
                      (KnowledgeResolution.remote, l.knowledgeKeepRemote),
                      if (entry.available)
                        (KnowledgeResolution.both, l.knowledgeKeepBoth),
                    ])
                      OutlinedButton(
                        onPressed: ready ? () => _resolve(item.$1) : null,
                        child: Text(item.$2),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
