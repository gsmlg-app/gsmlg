import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;

import 'widgets/workspace_jobs_panel.dart';
import 'agent_gateway_screen.dart';

/// Files shown here and model tool calls use the same session grant and writes.
class ChatWorkspaceScreen extends StatefulWidget {
  static const name = 'ChatWorkspace';
  static const path = 'sessions/:sessionId/workspace';

  const ChatWorkspaceScreen({
    super.key,
    required this.agentId,
    required this.sessionId,
  });

  final String agentId;
  final String sessionId;

  @override
  State<ChatWorkspaceScreen> createState() => _ChatWorkspaceScreenState();
}

class _ChatWorkspaceScreenState extends State<ChatWorkspaceScreen> {
  late final repository = context.read<AgentWorkspaceRepository>();
  AgentWorkspaceTableData? workspace;
  AgentWorkspaceBindingTableData? binding;
  List<Map> entries = [];
  List<AgentArtifactTableData> artifacts = [];
  List<String> projectInstructions = [];
  bool limited = false;
  bool busy = true;
  String path = '.';
  String? error;
  bool needsReauthorization = false;

  @override
  void initState() {
    super.initState();
    _act(_refresh);
  }

  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on WorkspaceReauthorizationRequired {
      needsReauthorization = true;
      path = '.';
      limited = false;
      entries = [];
      artifacts = [];
      projectInstructions = [];
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> args) =>
      repository.execute(
        agentId: widget.agentId,
        sessionId: widget.sessionId,
        runId: 'editor',
        invocationId: 'editor-${DateTime.now().microsecondsSinceEpoch}',
        workspaceId: workspace!.id,
        revision: workspace!.revision,
        name: name,
        arguments: args,
      );

  Future<void> _refresh() async {
    workspace = await repository.current(widget.agentId, widget.sessionId);
    binding = await repository.binding(widget.agentId, widget.sessionId);
    if (workspace == null) {
      needsReauthorization = false;
      entries = [];
      artifacts = await repository.artifacts.list(
        agentId: widget.agentId,
        sessionId: widget.sessionId,
        workspaceId: 'session',
      );
      projectInstructions = [];
      path = '.';
      limited = false;
      return;
    }
    final listing = await _call('list_files', {'path': path, 'limit': 200});
    needsReauthorization = false;
    entries = (listing['entries'] as List).cast<Map>();
    limited = listing['truncated'] == true;
    artifacts = await repository.artifacts.list(
      agentId: widget.agentId,
      sessionId: widget.sessionId,
      workspaceId: workspace!.id,
    );
    final info = await repository.context(widget.agentId, widget.sessionId);
    projectInstructions = [
      for (final source in (info['instructions'] as List).cast<Map>())
        source['source'] as String,
    ];
  }

  Future<void> _select({bool reauthorize = false}) async {
    final access = repository.bookmarks;
    final picked = await access?.pick();
    final root = access != null
        ? picked?.path
        : Platform.isAndroid || Platform.isIOS
        ? (await repository.applicationWorkspace(widget.agentId)).path
        : await getDirectoryPath();
    if (root == null) return;
    final previous = reauthorize ? workspace : null;
    await repository.bind(
      agentId: widget.agentId,
      sessionId: widget.sessionId,
      root: root,
      securityBookmark: picked?.bookmark,
      reauthorizeGrant: reauthorize ? binding!.grantVersion : null,
      cwd: previous?.cwd,
      additionalRoots: previous == null
          ? const []
          : (jsonDecode(previous.allowedRootsJson) as List).cast<String>(),
    );
    path = '.';
    await _refresh();
  }

  Future<void> _open(String file) async {
    final result = await _call('read_file', {'path': file, 'lines': 2000});
    if (!mounted) return;
    if (result['artifact'] != null) {
      await _refresh();
      return;
    }
    final editor = TextEditingController(text: result['content'] as String);
    final readOnly = result['truncated'] == true;
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(file),
        content: SizedBox(
          width: 640,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (readOnly) Text(context.l10n.agentWorkspaceClipped),
              Flexible(
                child: TextField(
                  controller: editor,
                  readOnly: readOnly,
                  minLines: 4,
                  maxLines: 20,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.close),
          ),
          if (!readOnly)
            FilledButton(
              onPressed: () => Navigator.pop(context, editor.text),
              child: Text(context.l10n.save),
            ),
        ],
      ),
    );
    if (value != null && value != result['content']) {
      final saved = await _call('write_file', {
        'path': file,
        'expectedRevision': result['revision'],
        'content': value,
      });
      if (saved['code'] == 'conflict' && mounted) {
        throw StateError(context.l10n.agentWorkspaceConflict);
      }
    }
    await _refresh();
  }

  Future<void> _git(bool patch) async {
    final grant = binding;
    if (grant == null) return;
    final value = await repository.gitView(
      widget.agentId,
      widget.sessionId,
      grant.grantVersion,
      patch: patch,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(patch ? 'git diff' : 'git status'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: SelectableText(
              value.isEmpty ? context.l10n.agentNoGitChanges : value,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.close),
          ),
        ],
      ),
    );
  }

  Future<void> _previewArtifact(AgentArtifactTableData artifact) async {
    final stream = await repository.artifacts.open(
      id: artifact.id,
      agentId: widget.agentId,
      sessionId: widget.sessionId,
      workspaceId: artifact.workspaceId,
    );
    final data = BytesBuilder(copy: false);
    final image = artifact.mediaType.startsWith('image/');
    final limit = image ? 4 * 1024 * 1024 : WorkspaceService.previewBytes;
    await for (final chunk in stream) {
      if (chunk.length > limit - data.length) {
        data.add(chunk.sublist(0, limit - data.length));
        break;
      }
      data.add(chunk);
      if (data.length == limit) break;
    }
    if (!mounted) return;
    final bytes = data.takeBytes();
    final isImage = image && artifact.sizeBytes <= limit;
    final binary = bytes.contains(0);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(artifact.name),
        content: SingleChildScrollView(
          child: isImage
              ? Image.memory(bytes)
              : SelectableText(
                  binary
                      ? '${artifact.mediaType} · ${artifact.sizeBytes} B'
                      : utf8.decode(bytes, allowMalformed: true),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.close),
          ),
        ],
      ),
    );
  }

  Future<void> _download(AgentArtifactTableData artifact) async {
    final location = await getSaveLocation(
      suggestedName: p.basename(artifact.name),
    );
    if (location == null) return;
    final stream = await repository.artifacts.open(
      id: artifact.id,
      agentId: widget.agentId,
      sessionId: widget.sessionId,
      workspaceId: artifact.workspaceId,
    );
    await repository.exportArtifact(stream, location.path);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mobile = Platform.isAndroid || Platform.isIOS;
    final item = workspace;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.agentWorkspace),
        actions: [
          IconButton(
            icon: const Icon(Icons.devices),
            tooltip: l10n.agentGateway,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AgentGatewayScreen(
                  agentId: widget.agentId,
                  sessionId: widget.sessionId,
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (mobile)
            ListTile(
              leading: const Icon(Icons.phone_android),
              title: Text(l10n.activityMonitorThisDevice),
              subtitle: Text(l10n.agentMobileHostLimits),
            ),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            ListTile(
              title: SelectableText(error!),
              trailing: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: l10n.retry,
                onPressed: busy ? null : () => _act(_refresh),
              ),
            ),
          ListTile(
            leading: Icon(
              needsReauthorization
                  ? Icons.folder_off_outlined
                  : Icons.folder_open,
            ),
            title: Text(
              needsReauthorization
                  ? l10n.agentWorkspaceReauthorize
                  : mobile
                  ? l10n.agentAppWorkspace
                  : l10n.agentChooseWorkspace,
            ),
            onTap: busy
                ? null
                : () => _act(() => _select(reauthorize: needsReauthorization)),
          ),
          if (item != null) ...[
            ListTile(
              title: Text(l10n.agentWorkspaceRoot),
              subtitle: SelectableText('${item.hostId} · ${item.rootPath}'),
              trailing: IconButton(
                icon: const Icon(Icons.link_off),
                tooltip: l10n.agentDisconnectWorkspace,
                onPressed: busy
                    ? null
                    : () => _act(() async {
                        await repository.unbind(
                          widget.agentId,
                          widget.sessionId,
                        );
                        await _refresh();
                      }),
              ),
            ),
            if ((mobile || needsReauthorization ? null : binding)
                case final grant?) ...[
              OverflowBar(
                children: [
                  TextButton(
                    onPressed: busy ? null : () => _act(() => _git(false)),
                    child: const Text('git status'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => _act(() => _git(true)),
                    child: const Text('git diff'),
                  ),
                ],
              ),
              SwitchListTile(
                title: Text(l10n.agentKeepSessionJobs),
                value: grant.retainSessionJobs,
                onChanged: busy
                    ? null
                    : (enabled) => _act(() async {
                        await repository.setRetainSessionJobs(
                          agentId: widget.agentId,
                          sessionId: widget.sessionId,
                          grantVersion: grant.grantVersion,
                          enabled: enabled,
                        );
                        await _refresh();
                      }),
              ),
              WorkspaceJobsPanel(
                key: ValueKey(grant.grantVersion),
                repository: repository,
                agentId: widget.agentId,
                sessionId: widget.sessionId,
                workspaceId: item.id,
              ),
            ],
            if (projectInstructions.isNotEmpty)
              ListTile(
                title: Text(l10n.agentProjectInstructions),
                subtitle: Text(projectInstructions.join('\n')),
              ),
            const Divider(),
            if (path != '.')
              ListTile(
                leading: const Icon(Icons.arrow_upward),
                title: Text(path),
                onTap: busy
                    ? null
                    : () => _act(() async {
                        path = p.dirname(path);
                        await _refresh();
                      }),
              ),
            for (final entry in entries)
              ListTile(
                leading: Icon(
                  entry['type'] == 'directory'
                      ? Icons.folder
                      : entry['type'] == 'link'
                      ? Icons.link
                      : Icons.description_outlined,
                ),
                title: Text(entry['name'] as String),
                onTap: busy || entry['type'] == 'link'
                    ? null
                    : () => _act(() async {
                        final child = p.normalize(
                          p.join(path, entry['name'] as String),
                        );
                        if (entry['type'] == 'directory') {
                          path = child;
                          await _refresh();
                        } else {
                          await _open(child);
                        }
                      }),
              ),
            if (limited) ListTile(title: Text(l10n.agentWorkspaceClipped)),
          ],
          if (artifacts.isNotEmpty) ...[
            const Divider(),
            ListTile(title: Text(l10n.agentWorkspaceArtifacts)),
            for (final artifact in artifacts)
              ListTile(
                title: Text(artifact.name),
                onTap: busy
                    ? null
                    : () => _act(() => _previewArtifact(artifact)),
                subtitle: SelectableText(
                  '${artifact.sizeBytes} B · ${artifact.runId}\n${artifact.contentHash}',
                ),
                trailing: mobile
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.download),
                        tooltip: l10n.save,
                        onPressed: busy
                            ? null
                            : () => _act(() => _download(artifact)),
                      ),
              ),
          ],
        ],
      ),
    );
  }
}
