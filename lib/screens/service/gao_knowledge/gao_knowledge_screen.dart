import 'dart:convert';

import 'package:app_adaptive_widgets/app_adaptive_widgets.dart';
import 'package:app_editor/app_editor.dart';
import 'package:app_knowledge/app_knowledge.dart';
import 'package:app_locale/app_locale.dart';
import 'package:duskmoon_ui/duskmoon_ui.dart' as dm;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/destination.dart';
import 'package:gsmlg/screens/service/service_screen.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';

part 'connection.dart';
part 'files.dart';
part 'editor.dart';

class GaoKnowledgeScreen extends StatefulWidget {
  static const name = 'GaoKnowledge';
  static const path = 'gao-knowledge';
  static const bundleName = 'GaoKnowledgeBundle';

  const GaoKnowledgeScreen({super.key, this.replicaId});
  final String? replicaId;

  @override
  State<GaoKnowledgeScreen> createState() => _GaoKnowledgeScreenState();
}

class _GaoKnowledgeScreenState extends State<GaoKnowledgeScreen> {
  late final KnowledgeBloc bloc;

  @override
  void initState() {
    super.initState();
    bloc = context.read<KnowledgeBloc>();
    if (widget.replicaId != null) bloc.add(KnowledgeBrowse(widget.replicaId));
  }

  @override
  void didUpdateWidget(GaoKnowledgeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.replicaId != oldWidget.replicaId) {
      bloc.add(KnowledgeBrowse(widget.replicaId));
    }
  }

  @override
  void dispose() {
    if (!bloc.isClosed &&
        widget.replicaId != null &&
        widget.replicaId == bloc.state.replicaId) {
      bloc.add(const KnowledgeBrowse(null));
    }
    super.dispose();
  }

  Future<void> _connect([KnowledgeReplica? replica]) async {
    final id = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ConnectionDialog(bloc: bloc, replica: replica),
    );
    if (mounted && id != null && widget.replicaId == null) {
      context.goNamed(
        GaoKnowledgeScreen.bundleName,
        pathParameters: {'replicaId': id},
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppAdaptiveScaffold(
      navigationRestoreInHeader: true,
      selectedIndex: Destinations.indexOf(
        const Key(ServiceScreen.name),
        context,
      ),
      destinations: Destinations.navs(context),
      onSelectedIndexChange: (idx) => Destinations.changeHandler(idx, context),
      body: (_) => SafeArea(
        child: BlocBuilder<KnowledgeBloc, KnowledgeState>(
          builder: (context, state) {
            final id = widget.replicaId;
            final replica = state.replicas.where((r) => r.id == id).firstOrNull;
            final showRetry =
                state.status == KnowledgeStatus.failed ||
                (id != null && state.filesStatus == KnowledgeStatus.failed);
            return Column(
              children: [
                DmNavigationHeader(
                  builder: (context, header) => AppBar(
                    leading: header.leading,
                    leadingWidth: header.leadingWidth,
                    automaticallyImplyLeading: header.automaticallyImplyLeading,
                    title: Text(replica?.name ?? l.knowledgeTitle),
                    actions: [
                      if (id == null && state.replicas.isNotEmpty)
                        IconButton(
                          tooltip: l.knowledgeAdd,
                          onPressed: _connect,
                          icon: const Icon(Icons.add),
                        ),
                      if (replica != null)
                        PopupMenuButton<String>(
                          onSelected: (action) async {
                            if (action == 'credentials') {
                              await _connect(replica);
                            } else if (await _confirm(
                                  context,
                                  l.knowledgeDisconnect,
                                  l.knowledgeDisconnectHint,
                                ) &&
                                context.mounted) {
                              await _run(
                                context,
                                () => bloc.disconnect(replica.id),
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
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      if (showRetry) {
                        return Center(
                          child: FilledButton.icon(
                            onPressed: () => bloc.add(KnowledgeBrowse(id)),
                            icon: const Icon(Icons.refresh),
                            label: Text(l.retry),
                          ),
                        );
                      }
                      if (state.status == KnowledgeStatus.loading) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (id == null) {
                        if (state.replicas.isEmpty) {
                          return Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(24),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 360,
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.library_books_outlined,
                                      size: 64,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      l.knowledgeIntro,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyLarge,
                                    ),
                                    const SizedBox(height: 24),
                                    FilledButton.icon(
                                      onPressed: _connect,
                                      icon: const Icon(Icons.add),
                                      label: Text(l.knowledgeAdd),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }
                        return ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: state.replicas.length,
                          itemBuilder: (context, i) {
                            final r = state.replicas[i];
                            return Card(
                              child: ListTile(
                                leading: const Icon(
                                  Icons.library_books_outlined,
                                ),
                                title: Text(r.name),
                                subtitle: Text(
                                  '${r.bundle} · ${Uri.tryParse(r.admin)?.host ?? ''}\n${_status(context, r)}',
                                ),
                                isThreeLine: true,
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => context.goNamed(
                                  GaoKnowledgeScreen.bundleName,
                                  pathParameters: {'replicaId': r.id},
                                ),
                              ),
                            );
                          },
                        );
                      }
                      if (replica == null ||
                          state.replicaId != id ||
                          state.filesStatus == KnowledgeStatus.loading) {
                        if (replica == null &&
                            state.replicaId == id &&
                            state.filesStatus == KnowledgeStatus.ready) {
                          return Center(child: Text(l.knowledgeError));
                        }
                        return const Center(child: CircularProgressIndicator());
                      }
                      return _FileBrowser(
                        key: ValueKey(id),
                        replica: replica,
                        entries: state.entries,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _status(BuildContext context, KnowledgeReplica r) {
  final l = context.l10n;
  if (!r.connected) return l.knowledgeDisconnected;
  if (r.syncing) return l.knowledgeSyncing;
  if (r.error case final code?) return _message(context, code);
  if (r.paused) return l.knowledgePaused;
  if (r.conflicts > 0) return l.knowledgeConflicts;
  if (r.uncertain > 0) return l.knowledgeUncertain;
  if (r.pending > 0) return l.knowledgePending;
  return r.complete && r.lastSync != null
      ? l.knowledgeSynced
      : l.knowledgeWaiting;
}

String _message(BuildContext context, Object error) {
  final l = context.l10n;
  final code = error is KnowledgeException
      ? error.code
      : error is String
      ? error
      : null;
  return switch (code) {
    'revision_conflict' => l.knowledgeStale,
    'invalid_path' || 'namespace_conflict' => l.knowledgeInvalidPath,
    'invalid_configuration' => l.knowledgeInvalidConnection,
    'scope_changed' => l.knowledgeScopeChanged,
    'timeout' || 'network_error' => l.knowledgeOffline,
    final String value when RegExp(r'^[a-z0-9_]{1,48}$').hasMatch(value) =>
      l.knowledgeErrorCode(value),
    _ => l.knowledgeError,
  };
}

Future<void> _run(BuildContext context, Future<void> Function() task) async {
  try {
    await task();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_message(context, error))));
    }
  }
}

Future<bool> _confirm(BuildContext context, String action, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(action),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
}
