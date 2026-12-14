import 'package:app_database/app_database.dart';
import 'package:app_duckdb/app_duckdb.dart' show LogStoreClient;
import 'package:app_knowledge/app_knowledge.dart';
import 'package:app_provider/app_provider.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isolate_orchestrator/isolate_orchestrator.dart' show IsolateHub;
import 'package:knowledge_bloc/knowledge_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'MainProvider restores paused libraries and disposes sync services',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(closeStreamsSynchronously: true);
      addTearDown(db.close);
      await db
          .into(db.knowledgeReplicas)
          .insert(
            const ReplicaRow(
              id: 'paused',
              name: 'Offline',
              bundle: 'team',
              admin: 'https://admin.invalid',
              s3: 'https://objects.invalid',
              pages: 0,
              rebuilding: true,
              paused: true,
              connected: true,
              caughtUp: false,
              s3Ready: false,
            ),
          );
      final hub = IsolateHub();
      final vault = _UnusedVault();
      late KnowledgeBloc bloc;
      late KnowledgeRepository repository;
      await tester.pumpWidget(
        MainProvider(
          sharedPrefs: prefs,
          database: db,
          vault: vault,
          hub: hub,
          logStore: LogStoreClient(hub),
          child: Builder(
            builder: (context) {
              bloc = context.read<KnowledgeBloc>();
              repository = context.read<KnowledgeRepository>();
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(bloc.state.status, KnowledgeStatus.ready);
      expect(bloc.state.replicas.single.id, 'paused');
      expect(bloc.state.replicas.single.paused, isTrue);
      expect(bloc.isClosed, isFalse);
      await bloc.sync('paused');
      await tester.pump();
      expect(vault.accessed, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      // Drift stream cancellation and Bloc.close complete asynchronously.
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      expect(bloc.isClosed, isTrue);
      await expectLater(() => repository.sync('paused'), throwsStateError);
      expect(vault.accessed, isFalse);
    },
  );
}

class _UnusedVault implements VaultRepository {
  bool accessed = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    accessed = true;
    throw StateError('Paused replicas must not access credentials');
  }
}
