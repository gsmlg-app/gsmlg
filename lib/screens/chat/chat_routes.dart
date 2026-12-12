import 'package:app_locale/app_locale.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/screens/agents/agent_editor_screen.dart';
import 'package:gsmlg/screens/agents/agent_sessions_screen.dart';
import 'package:gsmlg/screens/agents/agents_screen.dart';
import 'package:gsmlg/screens/agents/memory_inspector_screen.dart';
import 'package:gsmlg/screens/chat/chat_history_screen.dart';
import 'package:gsmlg/screens/chat/chat_screen.dart';

import 'goal_screen.dart';
import 'workspace_screen.dart';

GoRoute chatRoutes() => GoRoute(
  name: AgentsScreen.name,
  path: AgentsScreen.path,
  pageBuilder: (context, state) {
    return NoTransitionPage<void>(
      key: state.pageKey,
      restorationId: state.pageKey.value,
      child: const AgentsScreen(),
    );
  },
  routes: [
    GoRoute(
      name: ChatScreen.name,
      path: ChatScreen.path,
      pageBuilder: (context, state) {
        return NoTransitionPage<void>(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          child: ChatScreen(conversationId: state.uri.queryParameters['id']),
        );
      },
    ),
    for (final workspace in [false, true])
      GoRoute(
        name: workspace ? ChatWorkspaceScreen.name : GoalScreen.name,
        path: workspace ? ChatWorkspaceScreen.path : GoalScreen.path,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          child: _ConversationTaskPage(
            sessionId: state.pathParameters['sessionId']!,
            workspace: workspace,
          ),
        ),
      ),
    GoRoute(
      name: ChatHistoryScreen.name,
      path: ChatHistoryScreen.path,
      pageBuilder: (context, state) {
        return NoTransitionPage<void>(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          child: const ChatHistoryScreen(),
        );
      },
    ),
    // Must precede the `agents/:agentId` route so "new" is not an id.
    GoRoute(
      name: AgentEditorScreen.createName,
      path: AgentEditorScreen.createPath,
      pageBuilder: (context, state) {
        return NoTransitionPage<void>(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          child: const AgentEditorScreen(),
        );
      },
    ),
    GoRoute(
      name: AgentSessionsScreen.name,
      path: AgentSessionsScreen.path,
      pageBuilder: (context, state) {
        return NoTransitionPage<void>(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          child: AgentSessionsScreen(agentId: state.pathParameters['agentId']!),
        );
      },
      routes: [
        GoRoute(
          name: MemoryInspectorScreen.name,
          path: MemoryInspectorScreen.path,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            restorationId: state.pageKey.value,
            child: MemoryInspectorScreen(
              agentId: state.pathParameters['agentId']!,
            ),
          ),
        ),
        GoRoute(
          name: AgentEditorScreen.name,
          path: AgentEditorScreen.path,
          pageBuilder: (context, state) {
            return NoTransitionPage<void>(
              key: state.pageKey,
              restorationId: state.pageKey.value,
              child: AgentEditorScreen(
                agentId: state.pathParameters['agentId'],
              ),
            );
          },
        ),
      ],
    ),
  ],
);

/// Restored locations resolve their session and permissions from the same
/// application state as a tap in Chat; route extras need not survive relaunch.
class _ConversationTaskPage extends StatefulWidget {
  const _ConversationTaskPage({
    required this.sessionId,
    required this.workspace,
  });
  final String sessionId;
  final bool workspace;

  @override
  State<_ConversationTaskPage> createState() => _ConversationTaskPageState();
}

class _ConversationTaskPageState extends State<_ConversationTaskPage> {
  void _load() {
    final settings = context.read<ChatSettingsBloc>();
    if (!widget.workspace &&
        settings.state.status == ChatSettingsStatus.initial) {
      settings.add(const ChatSettingsLoad());
    }
    final chat = context.read<ChatBloc>();
    if (chat.state.sessionFor(widget.sessionId) == null) {
      chat.add(ChatLoadConversation(id: widget.sessionId));
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_ConversationTaskPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId) _load();
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatBloc>().state;
    final session = chat.sessionFor(widget.sessionId);
    final settings = context.watch<ChatSettingsBloc>().state;
    if (session == null || !widget.workspace && !settings.isLoaded) {
      final error = chat.errorMessage ?? settings.errorMessage;
      return Center(
        child: error == null ? const CircularProgressIndicator() : Text(error),
      );
    }
    final agentId = session.conversation.agentId;
    if (widget.workspace) {
      return ChatWorkspaceScreen(
        agentId: agentId ?? ChatBloc.unownedAgentId,
        sessionId: widget.sessionId,
      );
    }
    final agent = settings.agents.where((a) => a.id == agentId).firstOrNull;
    if (agentId != null && agent == null) {
      return Center(child: Text(context.l10n.agentsNotFound));
    }
    return GoalScreen(
      sessionId: widget.sessionId,
      agentId: agentId ?? ChatBloc.unownedAgentId,
      config: session.config ?? agent?.config ?? settings.config,
      allowedTools:
          (agent ?? (session.config == null ? settings.activeAgent : null))
              ?.allowedTools
              ?.toSet(),
    );
  }
}
