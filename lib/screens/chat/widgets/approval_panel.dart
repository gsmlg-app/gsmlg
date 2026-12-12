import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ApprovalPanel extends StatelessWidget {
  const ApprovalPanel({
    super.key,
    this.sessionId,
    this.includeDescendants = false,
  });
  final String? sessionId;
  final bool includeDescendants;

  @override
  Widget build(BuildContext context) {
    final journal = context.watch<InvocationJournal?>();
    final sessionId =
        this.sessionId ??
        context.select((ChatBloc bloc) => bloc.state.conversation?.id);
    if (journal == null || sessionId == null) return const SizedBox.shrink();
    return StreamBuilder(
      stream: journal.pending(sessionId),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text(snapshot.error.toString());
        final request = snapshot.data
            ?.where((r) => includeDescendants || r.sessionId == sessionId)
            .firstOrNull;
        if (request == null) {
          return const SizedBox.shrink();
        }
        Future<void> decide(bool allow) async {
          try {
            await journal.resolve(
              request.id,
              sessionId: request.sessionId,
              allow: allow,
            );
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(error.toString())));
            }
          }
        }

        return Card(
          child: ExpansionTile(
            initiallyExpanded: true,
            title: Text(context.l10n.agentApprovalRequested),
            subtitle: Text(request.tool),
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 120),
                child: SingleChildScrollView(
                  child: SelectableText(request.arguments),
                ),
              ),
              OverflowBar(
                children: [
                  TextButton(
                    onPressed: () => decide(false),
                    child: Text(context.l10n.agentDeny),
                  ),
                  FilledButton(
                    onPressed: () => decide(true),
                    child: Text(context.l10n.agentApprove),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
