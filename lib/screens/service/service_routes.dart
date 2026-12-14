import 'package:go_router/go_router.dart';
import 'package:gsmlg/screens/service/audio/audio_screen.dart';
import 'package:gsmlg/screens/service/domain/add_zone_screen.dart';
import 'package:gsmlg/screens/service/domain/domain_screen.dart';
import 'package:gsmlg/screens/service/domain/zone_detail_screen.dart';
import 'package:gsmlg/screens/service/gao_knowledge/gao_knowledge_screen.dart';
import 'package:gsmlg/screens/service/github/github_repo_screen.dart';
import 'package:gsmlg/screens/service/github/github_screen.dart';
import 'package:gsmlg/screens/service/service_screen.dart';
import 'package:gsmlg/screens/service/vultr/vultr_detail_screen.dart';
import 'package:gsmlg/screens/service/vultr/vultr_screen.dart';

GoRoute serviceRoutes() {
  return GoRoute(
    name: ServiceScreen.name,
    path: ServiceScreen.path,
    pageBuilder: (context, state) {
      return NoTransitionPage<void>(
        key: state.pageKey,
        restorationId: state.pageKey.value,
        child: const ServiceScreen(),
      );
    },
    routes: [
      GoRoute(
        name: GaoKnowledgeScreen.name,
        path: GaoKnowledgeScreen.path,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          child: const GaoKnowledgeScreen(),
        ),
        routes: [
          GoRoute(
            name: GaoKnowledgeScreen.bundleName,
            path: ':replicaId',
            pageBuilder: (context, state) => NoTransitionPage<void>(
              key: state.pageKey,
              restorationId: state.pageKey.value,
              child: GaoKnowledgeScreen(
                replicaId: state.pathParameters['replicaId']!,
              ),
            ),
          ),
        ],
      ),
      GoRoute(
        name: DomainScreen.name,
        path: DomainScreen.path,
        pageBuilder: (context, state) {
          return NoTransitionPage<void>(
            key: state.pageKey,
            restorationId: state.pageKey.value,
            child: const DomainScreen(),
          );
        },
        routes: [
          GoRoute(
            name: AddZoneScreen.name,
            path: AddZoneScreen.path,
            pageBuilder: (context, state) {
              return NoTransitionPage<void>(
                key: state.pageKey,
                restorationId: state.pageKey.value,
                child: const AddZoneScreen(),
              );
            },
          ),
          GoRoute(
            name: ZoneDetailScreen.name,
            path: ZoneDetailScreen.path,
            pageBuilder: (context, state) {
              final zoneId =
                  int.tryParse(state.pathParameters['zoneId'] ?? '') ?? 0;
              return NoTransitionPage<void>(
                key: state.pageKey,
                restorationId: state.pageKey.value,
                child: ZoneDetailScreen(zoneId: zoneId),
              );
            },
          ),
        ],
      ),
      GoRoute(
        name: VultrScreen.name,
        path: VultrScreen.path,
        pageBuilder: (context, state) {
          return NoTransitionPage<void>(
            key: state.pageKey,
            restorationId: state.pageKey.value,
            child: const VultrScreen(),
          );
        },
        routes: [
          GoRoute(
            name: VultrDetailScreen.name,
            path: VultrDetailScreen.path,
            pageBuilder: (context, state) {
              final instanceId = state.pathParameters['instanceId'] ?? '';
              return NoTransitionPage<void>(
                key: state.pageKey,
                restorationId: state.pageKey.value,
                child: VultrDetailScreen(instanceId: instanceId),
              );
            },
          ),
        ],
      ),
      GoRoute(
        name: GitHubServiceScreen.name,
        path: GitHubServiceScreen.path,
        pageBuilder: (context, state) {
          return NoTransitionPage<void>(
            key: state.pageKey,
            restorationId: state.pageKey.value,
            child: const GitHubServiceScreen(),
          );
        },
        routes: [
          GoRoute(
            name: GitHubRepoScreen.name,
            path: GitHubRepoScreen.path,
            pageBuilder: (context, state) {
              final owner = state.pathParameters['owner'] ?? '';
              final repo = state.pathParameters['repo'] ?? '';
              return NoTransitionPage<void>(
                key: state.pageKey,
                restorationId: state.pageKey.value,
                child: GitHubRepoScreen(owner: owner, repo: repo),
              );
            },
          ),
        ],
      ),
      GoRoute(
        name: AudioScreen.name,
        path: AudioScreen.path,
        pageBuilder: (context, state) {
          return NoTransitionPage<void>(
            key: state.pageKey,
            restorationId: state.pageKey.value,
            child: const AudioScreen(),
          );
        },
      ),
    ],
  );
}
