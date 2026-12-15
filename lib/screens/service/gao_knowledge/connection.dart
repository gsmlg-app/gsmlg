part of 'gao_knowledge_screen.dart';

Future<String?> showKnowledgeConnectionDialog(
  BuildContext context, {
  KnowledgeReplica? replica,
}) {
  final bloc = context.read<KnowledgeBloc>();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ConnectionDialog(bloc: bloc, replica: replica),
  );
}

class KnowledgeConnectionTile extends StatelessWidget {
  const KnowledgeConnectionTile({
    super.key,
    required this.replica,
    this.onOpen,
  });

  final KnowledgeReplica replica;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final host = Uri.tryParse(replica.admin)?.host ?? '';
    return Card(
      child: ListTile(
        leading: const Icon(Icons.library_books_outlined),
        title: Text(replica.name),
        subtitle: Text(
          '${replica.bundle} · $host\n${_status(context, replica)}',
        ),
        isThreeLine: true,
        trailing: onOpen == null
            ? KnowledgeConnectionMenu(replica: replica)
            : const Icon(Icons.chevron_right),
        onTap:
            onOpen ??
            () => showKnowledgeConnectionDialog(context, replica: replica),
      ),
    );
  }
}

class KnowledgeConnectionMenu extends StatelessWidget {
  const KnowledgeConnectionMenu({super.key, required this.replica});

  final KnowledgeReplica replica;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopupMenuButton<String>(
      onSelected: (action) async {
        if (action == 'credentials') {
          await showKnowledgeConnectionDialog(context, replica: replica);
        } else if (await _confirm(
              context,
              l.knowledgeDisconnect,
              l.knowledgeDisconnectHint,
            ) &&
            context.mounted) {
          await _run(
            context,
            () => context.read<KnowledgeBloc>().disconnect(replica.id),
          );
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'credentials',
          child: Text(l.knowledgeCredentials),
        ),
        if (replica.connected)
          PopupMenuItem(
            value: 'disconnect',
            child: Text(l.knowledgeDisconnect),
          ),
      ],
    );
  }
}

class _ConnectionDialog extends StatefulWidget {
  const _ConnectionDialog({required this.bloc, this.replica});
  final KnowledgeBloc bloc;
  final KnowledgeReplica? replica;

  @override
  State<_ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends State<_ConnectionDialog> {
  final form = GlobalKey<FormState>();
  final fields = <String, String>{};
  final certificates = <String, String>{};
  String? error;
  bool busy = false;

  Future<void> _selectPem(String key) async {
    try {
      final file = await FilePicker.pickFile();
      if (!mounted || file == null) return;
      final pem = utf8.decode(await file.readAsBytes());
      if (!mounted) return;
      setState(() => certificates[key] = pem);
    } catch (_) {
      if (mounted) setState(() => error = context.l10n.editorReadFailed);
    }
  }

  Future<void> _save() async {
    if (busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    if (fields.containsKey('fallbackAdmin') !=
            fields.containsKey('fallbackS3') ||
        certificates.containsKey('cert') != certificates.containsKey('key')) {
      setState(() => error = context.l10n.knowledgePair);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      var id = widget.replica?.id;
      if (id == null) {
        id = await widget.bloc.connect(
          name: fields['name']!,
          admin: fields['admin']!,
          s3: fields['s3']!,
          bundle: fields['bundle']!,
          token: fields['token']!,
          accessKey: fields['access']!,
          secretKey: fields['secret']!,
          fallbackAdmin: fields['fallbackAdmin'],
          fallbackS3: fields['fallbackS3'],
          certificatePem: certificates['cert'],
          privateKeyPem: certificates['key'],
        );
      } else {
        await widget.bloc.updateCredentials(
          id,
          token: fields['token']!,
          accessKey: fields['access']!,
          secretKey: fields['secret']!,
          certificatePem: certificates['cert'],
          privateKeyPem: certificates['key'],
        );
      }
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = _message(context, e);
        });
      }
    }
  }

  Widget _field(
    String key,
    String label, {
    bool secret = false,
    bool optional = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextFormField(
      key: ValueKey('knowledge-$key'),
      enabled: !busy,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) => !optional && (value ?? '').trim().isEmpty
          ? context.l10n.knowledgeRequired
          : null,
      onSaved: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) {
          fields.remove(key);
        } else {
          fields[key] = text;
        }
      },
    ),
  );

  Widget _pem(String key, String label) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    leading: Icon(
      certificates.containsKey(key)
          ? Icons.check_circle
          : Icons.file_open_outlined,
    ),
    onTap: busy ? null : () => _selectPem(key),
    trailing: certificates.containsKey(key)
        ? IconButton(
            onPressed: busy
                ? null
                : () => setState(() => certificates.remove(key)),
            icon: const Icon(Icons.clear),
            tooltip: context.l10n.delete,
          )
        : null,
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final replica = widget.replica;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(replica == null ? l.knowledgeAdd : l.knowledgeCredentials),
        content: SizedBox(
          width: 440,
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (replica == null) ...[
                  _field('name', l.knowledgeName),
                  _field('bundle', l.knowledgeBundle),
                  _field('admin', l.knowledgeAdmin),
                  _field('s3', l.knowledgeS3),
                ] else
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(replica.name),
                    subtitle: Text(
                      '${replica.bundle}\n${replica.admin}\n${replica.s3}',
                    ),
                  ),
                _field('token', l.knowledgeToken, secret: true),
                _field('access', l.knowledgeAccess, secret: true),
                _field('secret', l.knowledgeSecret, secret: true),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  maintainState: true,
                  title: Text(l.knowledgeAdvanced),
                  children: [
                    if (replica == null) ...[
                      _field(
                        'fallbackAdmin',
                        l.knowledgeFallbackAdmin,
                        optional: true,
                      ),
                      _field(
                        'fallbackS3',
                        l.knowledgeFallbackS3,
                        optional: true,
                      ),
                    ],
                    _pem('cert', l.knowledgeCertificate),
                    _pem('key', l.knowledgePrivateKey),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          FilledButton(onPressed: busy ? null : _save, child: Text(l.save)),
        ],
      ),
    );
  }
}
