import 'package:app_adaptive_widgets/app_adaptive_widgets.dart';
import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gsmlg/destination.dart';
import 'package:gsmlg/screens/service/gao_knowledge/gao_knowledge_screen.dart';
import 'package:gsmlg/screens/settings/settings_screen.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';

class GaoKnowledgeSettingsScreen extends StatelessWidget {
  static const name = 'GaoKnowledgeSettings';
  static const path = 'gao-knowledge';

  const GaoKnowledgeSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppAdaptiveScaffold(
      navigationRestoreInHeader: true,
      selectedIndex: Destinations.indexOf(
        const Key(SettingsScreen.name),
        context,
      ),
      onSelectedIndexChange: (idx) => Destinations.changeHandler(idx, context),
      destinations: Destinations.navs(context),
      body: (context) => SafeArea(
        child: Column(
          children: [
            DmNavigationHeader(
              builder: (context, header) => AppBar(
                leading: header.leading,
                leadingWidth: header.leadingWidth,
                automaticallyImplyLeading: header.automaticallyImplyLeading,
                title: Text(context.l10n.knowledgeTitle),
              ),
            ),
            Expanded(
              child: BlocBuilder<KnowledgeBloc, KnowledgeState>(
                buildWhen: (previous, next) =>
                    previous.status != next.status ||
                    previous.replicas != next.replicas,
                builder: (context, state) => switch (state.status) {
                  KnowledgeStatus.loading => const Center(
                    child: CircularProgressIndicator(),
                  ),
                  KnowledgeStatus.failed => Center(
                    child: FilledButton.icon(
                      onPressed: () => context.read<KnowledgeBloc>().add(
                        KnowledgeBrowse(state.replicaId),
                      ),
                      icon: const Icon(Icons.refresh),
                      label: Text(context.l10n.retry),
                    ),
                  ),
                  KnowledgeStatus.ready => ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      ListTile(
                        leading: const Icon(Icons.add),
                        title: Text(context.l10n.knowledgeAdd),
                        onTap: () => showKnowledgeConnectionDialog(context),
                      ),
                      for (final replica in state.replicas)
                        KnowledgeConnectionTile(replica: replica),
                    ],
                  ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
