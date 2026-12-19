import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:app_knowledge/app_knowledge.dart';
import 'package:app_locale/app_locale.dart';
import 'package:duskmoon_ui/duskmoon_ui.dart' as dm;
import 'package:editor_bloc/editor_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/service/gao_knowledge/gao_knowledge_screen.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';
import 'package:mocktail/mocktail.dart';

import '../../core/exit_test_app.dart';

class _Repository extends Mock implements KnowledgeRepository {}

const _replica = KnowledgeReplica(
  id: '1',
  name: 'Team library',
  admin: 'https://admin.invalid',
  s3: 'https://objects.invalid',
  bundle: 'team',
  connected: true,
  ready: true,
  complete: true,
  adminReady: true,
  s3Ready: true,
  total: 2,
  downloaded: 2,
  bytes: 128,
  totalBytes: 128,
  pending: 1,
  conflicts: 1,
);
const _text = KnowledgeEntry(
  path: 'docs/a.md',
  seq: 9,
  size: 12,
  available: true,
);
const _conflict = KnowledgeEntry(
  path: 'draft.md',
  seq: 11,
  size: 5,
  available: true,
  pending: true,
  conflict: true,
  remoteRevision: 'remote',
  remoteAvailable: true,
  remoteSize: 6,
);

void main() {
  late _Repository repo;
  setUp(() {
    repo = _Repository();
  });
  setUpAll(() {
    registerFallbackValue(Uint8List(0));
  });

  Future<void> mount(
    WidgetTester tester, {
    bool empty = false,
    List<KnowledgeEntry> entries = const [_text, _conflict],
  }) async {
    when(
      repo.watchReplicas,
    ).thenAnswer((_) => Stream.value(empty ? [] : [_replica]));
    when(() => repo.watchEntries('1')).thenAnswer((_) => Stream.value(entries));
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => KnowledgeBloc(repository: repo),
        child: MaterialApp(
          localizationsDelegates: AppLocale.localizationsDelegates,
          supportedLocales: AppLocale.supportedLocales,
          locale: const Locale('en'),
          home: GaoKnowledgeScreen(replicaId: empty ? null : '1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final choice in ['Discard', 'Save']) {
    testWidgets('app quit preserves a canceled draft, then accepts $choice', (
      tester,
    ) async {
      var shutdowns = 0;
      var reject = true;
      final writes = <String>[];
      when(repo.watchReplicas).thenAnswer((_) => Stream.value([_replica]));
      when(
        () => repo.watchEntries('1'),
      ).thenAnswer((_) => Stream.value([_text]));
      when(
        () => repo.read('1', 'docs/a.md', expectedSeq: 9),
      ).thenAnswer((_) async => Uint8List.fromList(utf8.encode('before')));
      when(() => repo.save('1', 'docs/a.md', any(), expectedSeq: 9)).thenAnswer(
        (call) async {
          if (reject) throw const KnowledgeException('revision_conflict');
          writes.add(utf8.decode(call.positionalArguments[2] as Uint8List));
        },
      );
      await pumpExitApp(
        tester,
        knowledge: repo,
        page: const GaoKnowledgeScreen(replicaId: '1'),
        onExit: () async {
          shutdowns++;
        },
      );
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('a.md'));
      await tester.pumpAndSettle();
      final controller = tester
          .widget<dm.DmCodeEditor>(find.byKey(const Key('knowledge-editor')))
          .controller!;
      controller.text = 'unsaved';
      await tester.pump();

      Future<AppExitResponse> choose(String answer) async {
        final request = tester.binding.handleRequestAppExit();
        await tester.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        await tester.tap(
          find.descendant(of: dialog, matching: find.text(answer)),
        );
        await tester.pumpAndSettle();
        return request;
      }

      expect(await choose('Cancel'), AppExitResponse.cancel);
      expect(controller.text, 'unsaved');
      expect(shutdowns, 0);
      if (choice == 'Discard') {
        // A later check can still veto the quit. Neither draft may be lost.
        final mainEditor = tester
            .element(find.byType(GaoKnowledgeScreen))
            .read<EditorCubit>();
        mainEditor.updateText('other unsaved text');
        final first = tester.binding.handleRequestAppExit();
        final repeated = tester.binding.handleRequestAppExit();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await first, AppExitResponse.cancel);
        expect(await repeated, AppExitResponse.cancel);
        expect(shutdowns, 0);
        expect(mainEditor.state.text, 'other unsaved text');
        expect(controller.text, 'unsaved');
        mainEditor.discardChanges();
      }
      if (choice == 'Save') {
        expect(await choose('Save'), AppExitResponse.cancel);
        expect(find.textContaining('The file changed.'), findsOneWidget);
        expect(controller.text, 'unsaved');
        expect(shutdowns, 0);
        reject = false;
      }
      expect(await choose(choice), AppExitResponse.exit);
      expect(shutdowns, 1);
      expect(writes, choice == 'Save' ? ['unsaved'] : isEmpty);
    });
  }

  testWidgets('credentials are obscured and required before saving', (
    tester,
  ) async {
    await mount(tester, empty: true);
    await tester.tap(find.text('Add connection'));
    await tester.pumpAndSettle();
    for (final key in ['token', 'access', 'secret']) {
      final field = find.descendant(
        of: find.byKey(Key('knowledge-$key')),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field).obscureText, isTrue);
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('This field is required.'), findsWidgets);
  });

  testWidgets(
    'browse a folder and save a stale edit as a new file without losing the draft',
    (tester) async {
      when(
        () => repo.read('1', 'docs/a.md', expectedSeq: 9),
      ).thenAnswer((_) async => Uint8List.fromList(utf8.encode('before\r\n')));
      when(
        () => repo.save('1', 'docs/a.md', any(), expectedSeq: 9),
      ).thenThrow(const KnowledgeException('revision_conflict'));
      when(
        () => repo.save('1', 'docs/copy.md', any(), expectedSeq: 0),
      ).thenAnswer((_) async {});
      await mount(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('a.md'));
      await tester.pumpAndSettle();
      final editor = tester.widget<dm.DmCodeEditor>(
        find.byKey(const Key('knowledge-editor')),
      );
      expect(editor.controller!.text, 'before\n');
      editor.controller!.text = 'draft\n';
      await tester.pump();
      await tester.tap(find.byKey(const Key('knowledge-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('The file changed.'), findsOneWidget);
      expect(editor.controller!.text, 'draft\n');
      await tester.tap(find.byTooltip('Save As'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('knowledge-path')),
        'docs/copy.md',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      final saved = verify(
        () => repo.save('1', 'docs/copy.md', captureAny(), expectedSeq: 0),
      ).captured.single;
      expect(saved, utf8.encode('draft\r\n'));
      expect(find.byType(dm.DmCodeEditor), findsNothing);
    },
  );

  testWidgets('narrow view compares both versions before preserving a copy', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final remote in [false, true]) {
      when(
        () => repo.read('1', 'draft.md', remote: remote, expectedSeq: 11),
      ).thenAnswer(
        (_) async =>
            Uint8List.fromList(utf8.encode(remote ? 'remote' : 'local')),
      );
    }
    when(
      () => repo.resolve(
        '1',
        _conflict,
        KnowledgeResolution.both,
        newPath: 'other.md',
      ),
    ).thenAnswer((_) async {});
    await mount(tester);
    await tester.tap(find.text('Conflicts · 1'));
    await tester.pumpAndSettle();
    expect(find.text('docs'), findsNothing);
    await tester.tap(find.text('draft.md'));
    await tester.pumpAndSettle();
    expect(find.text('local'), findsOneWidget);
    expect(find.text('remote'), findsOneWidget);
    await tester.tap(find.text('Keep both'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('knowledge-path')), 'other.md');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    verify(
      () => repo.resolve(
        '1',
        _conflict,
        KnowledgeResolution.both,
        newPath: 'other.md',
      ),
    ).called(1);
  });

  testWidgets('manual sync and pause target the displayed replica', (
    tester,
  ) async {
    when(() => repo.sync('1')).thenAnswer((_) async {});
    when(() => repo.setPaused('1', true)).thenAnswer((_) async {});
    await mount(tester);
    await tester.tap(find.byTooltip('Sync now'));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pumpAndSettle();
    verify(() => repo.sync('1')).called(1);
    verify(() => repo.setPaused('1', true)).called(1);
  });

  testWidgets('unknown remote versions cannot be mistaken for deletions', (
    tester,
  ) async {
    const awaiting = KnowledgeEntry(
      path: 'missing.md',
      seq: 12,
      deleted: true,
      pending: true,
      conflict: true,
    );
    await mount(tester, entries: const [awaiting]);
    await tester.tap(find.text('missing.md'));
    await tester.pumpAndSettle();
    expect(find.text('Deleted'), findsOneWidget);
    expect(find.text('Waiting for download'), findsOneWidget);
    expect(find.text('Keep both'), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Keep local'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Use remote'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('new files use sequence zero and deletion needs confirmation', (
    tester,
  ) async {
    when(
      () => repo.save('1', 'new.md', any(), expectedSeq: 0),
    ).thenAnswer((_) async {});
    when(
      () => repo.delete('1', 'docs/a.md', expectedSeq: 9),
    ).thenAnswer((_) async {});
    await mount(tester, entries: const [_text]);
    await tester.tap(find.byTooltip('New text file'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('knowledge-path')), 'new.md');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('knowledge-save')));
    await tester.pumpAndSettle();
    verify(() => repo.save('1', 'new.md', any(), expectedSeq: 0)).called(1);
    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'a.md'),
        matching: find.byTooltip('Show menu'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    verifyNever(() => repo.delete('1', 'docs/a.md', expectedSeq: 9));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    verify(() => repo.delete('1', 'docs/a.md', expectedSeq: 9)).called(1);
  });
}
