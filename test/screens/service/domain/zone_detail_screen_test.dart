import 'package:app_database/app_database.dart';
import 'package:app_locale/app_locale.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:domain_bloc/domain_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/service/domain/zone_detail_screen.dart';
import 'package:route53/route53.dart' as r53;

class _Vault extends Fake implements VaultRepository {}

class _Zones extends ZoneBloc {
  _Zones(super.database);
  int reads = 0;
  void publish(ZoneState next) => emit(next);

  @override
  void add(ZoneEvent event) {
    if (event is ZoneSync) reads++;
  }
}

class _Records extends RecordBloc {
  _Records() : super(_Vault());
  final events = <RecordEvent>[];
  void publish(RecordState next) => emit(next);

  @override
  void add(RecordEvent event) => events.add(event);
}

DnsZoneTableData _zone(int id) => DnsZoneTableData(
  id: id,
  provider: DnsProvider.route53,
  zoneId: 'Z$id',
  zoneName: 'example$id.invalid.',
  serviceAccountId: id,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

RecordLoaded _loaded(int id, {bool weighted = false}) {
  final set = r53.ResourceRecordSet(
    name: 'www.example$id.invalid.',
    type: r53.RecordType.a,
    ttl: 300,
    setIdentifier: weighted ? 'east' : null,
    weight: weighted ? 5 : null,
    resourceRecords: const [r53.ResourceRecord(value: '192.0.2.1')],
  );
  return RecordLoaded(
    zone: _zone(id),
    records: [
      DnsRecordModel(
        zoneId: id,
        name: set.name,
        content: '192.0.2.1',
        type: 'A',
        route53Set: set,
        originalContent: '192.0.2.1',
      ),
    ],
  );
}

void main() {
  late _Zones zones;
  late _Records records;
  late AppDatabase db;
  setUp(() {
    db = AppDatabase.forTesting();
    zones = _Zones(db);
    records = _Records();
  });
  tearDown(() async {
    await zones.close();
    await records.close();
    await db.close();
  });

  Future<void> show(WidgetTester tester, {int id = 2}) async {
    tester.view.physicalSize = const Size(1380, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<ZoneBloc>.value(value: zones),
          BlocProvider<RecordBloc>.value(value: records),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocale.localizationsDelegates,
          supportedLocales: AppLocale.supportedLocales,
          home: ZoneDetailScreen(zoneId: id),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a direct link loads the missing zone and can retry failures', (
    tester,
  ) async {
    await show(tester);
    expect(zones.reads, 1);
    zones.publish(const ZoneFailure('offline'));
    await tester.pump();
    await tester.pump();
    expect(find.text('offline'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(zones.reads, 2);
    zones.publish(ZoneLoaded([_zone(1)]));
    await tester.pump();
    await tester.pump();
    expect(find.text('Zone not found'), findsOneWidget);
    expect(records.events, isEmpty);
  });

  testWidgets('a zone arriving after the route triggers a single read', (
    tester,
  ) async {
    zones.publish(const ZoneLoading());
    await show(tester);
    expect(records.events, isEmpty);
    zones.publish(ZoneLoaded([_zone(1), _zone(2)]));
    await tester.pump();
    await tester.pump();
    expect(find.text('example2.invalid.'), findsOneWidget);
    zones.publish(ZoneLoaded([_zone(2)]));
    await tester.pump();
    expect((records.events.single as RecordSync).zone.id, 2);
  });

  testWidgets(
    'changing the route hides old records even before the read starts',
    (tester) async {
      zones.publish(ZoneLoaded([_zone(1), _zone(2)]));
      records.publish(_loaded(1));
      await show(tester, id: 1);
      expect(find.byTooltip('Edit'), findsOneWidget);
      await show(tester);
      expect(find.text('www.example1.invalid.'), findsNothing);
      expect(find.byTooltip('Edit'), findsNothing);
      expect(find.byTooltip('Delete'), findsNothing);
      expect(records.events.whereType<RecordSync>().map((e) => e.zone.id), [
        1,
        2,
      ]);
    },
  );

  testWidgets(
    'policy records and refreshing rows have no enabled edit actions',
    (tester) async {
      zones.publish(ZoneLoaded([_zone(2)]));
      records.publish(_loaded(2, weighted: true));
      await show(tester);
      for (final state in [
        _loaded(2, weighted: true),
        RecordLoading(_zone(2), records: _loaded(2).records),
      ]) {
        records.publish(state);
        await tester.pump();
        await tester.pump();
        for (final action in ['Edit', 'Delete']) {
          final button = find.byWidgetPredicate(
            (widget) => widget is IconButton && widget.tooltip == action,
          );
          expect(tester.widget<IconButton>(button).onPressed, isNull);
        }
      }
    },
  );

  for (final stale in [false, true]) {
    testWidgets('submit rechecks the captured record, stale=$stale', (
      tester,
    ) async {
      zones.publish(ZoneLoaded([_zone(2)]));
      final snapshot = _loaded(2);
      records.publish(snapshot);
      await show(tester);
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      if (stale) {
        records.publish(_loaded(1));
        await tester.pump();
      }
      await tester.tap(find.text('Save'));
      await tester.pump();
      final writes = records.events.whereType<RecordUpdate>();
      if (stale) {
        expect(writes, isEmpty);
      } else {
        expect(writes.single.zone.id, 2);
        expect(writes.single.record.name, 'www.example2.invalid.');
        expect(
          writes.single.record.route53Set,
          same(snapshot.records.single.route53Set),
        );
      }
    });
  }
}
