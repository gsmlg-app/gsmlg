import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:editor_bloc/editor_bloc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/app.dart';
import 'package:gsmlg/core/usage/usage_tracker.dart';
import 'package:gsmlg/screens/toolbox/terminal/services/session_controller.dart';
import 'package:gsmlg/screens/toolbox/terminal/services/session_store.dart';
import 'package:terminal_tab_bloc/terminal_tab_bloc.dart';

import 'exit_test_app.dart';

void main() {
  test(
    'closing the journal without a confirmed exit keeps crash recovery',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'terminal-unclean-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final session = await SessionStore.open(directory);
      await session.record({
        'tabs': [
          {'type': 'local', 'customTitle': 'interrupted'},
        ],
      });
      await session.close();
      final reopened = await SessionStore.open(directory);
      addTearDown(reopened.close);
      expect(reopened.history, isEmpty);
      expect(
        reopened.recovery!.layout['tabs'].single['customTitle'],
        'interrupted',
      );
    },
  );

  for (final dirty in [false, true]) {
    testWidgets(
      'shutdown failure allows retry on the same route, dirty=$dirty',
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
      (tester) async {
        var calls = 0;
        await pumpExitApp(
          tester,
          onExit: () async {
            if (++calls == 1) throw StateError('shutdown failed');
          },
        );
        final editor = tester.element(find.byType(App)).read<EditorCubit>();
        if (dirty) editor.updateText('preserve this draft');
        Future<AppExitResponse> quit() async {
          final result = tester.binding.handleRequestAppExit();
          await tester.pumpAndSettle();
          if (dirty) {
            await tester.tap(find.text('Discard'));
            await tester.pumpAndSettle();
          }
          return result;
        }

        expect(await quit(), AppExitResponse.cancel);
        expect(UsageTracker.current, isNotNull);
        expect(editor.state.isDirty, dirty);
        if (dirty) expect(editor.state.text, 'preserve this draft');
        expect(await quit(), AppExitResponse.exit);
        expect(calls, 2);
      },
    );
  }

  testWidgets(
    'two confirmed app exits archive both terminal layouts before closing',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('terminal-app-exit-'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      for (final title in ['first', 'second']) {
        final tabs = TerminalTabBloc();
        addTearDown(tabs.close);
        final store = (await tester.runAsync(() async {
          final store = await SessionStore.open(directory);
          await store.record({
            'tabs': [
              {'type': 'local', 'customTitle': title},
            ],
          });
          return store;
        }))!;
        final sessions = SessionController(store: store, tabs: tabs);
        addTearDown(sessions.dispose);
        var failOnce = title == 'first';
        await pumpExitApp(
          tester,
          tabs: tabs,
          sessions: sessions,
          onExit: () async {
            if (failOnce) {
              failOnce = false;
              throw StateError('host still busy');
            }
            await store.close();
          },
        );
        if (failOnce) {
          final canceled = await tester.runAsync(
            tester.binding.handleRequestAppExit,
          );
          expect(canceled, AppExitResponse.cancel);
          expect(store.history, isEmpty);
          expect(store.current!.layout['tabs'].single['customTitle'], title);
          await tester.pumpAndSettle();
        }
        final response = await tester.runAsync(
          tester.binding.handleRequestAppExit,
        );
        expect(response, AppExitResponse.exit);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      await tester.runAsync(() async {
        final next = await SessionStore.open(directory);
        try {
          expect(
            next.history.map((s) => s.layout['tabs'].single['customTitle']),
            ['second', 'first'],
          );
          expect(next.recovery, isNull);
        } finally {
          await next.close();
        }
      });
    },
  );
}
