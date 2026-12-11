import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:app_locale/app_locale.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/chat/widgets/desktop_host_window_controls.dart';

class _ExitBinding extends AutomatedTestWidgetsFlutterBinding {
  final requests = <AppExitType>[];

  @override
  Future<AppExitResponse> exitApplication(
    AppExitType type, [
    int exitCode = 0,
  ]) async {
    requests.add(type);
    return AppExitResponse.cancel;
  }
}

void main() {
  final binding = _ExitBinding();
  for (final platform in [
    TargetPlatform.linux,
    TargetPlatform.windows,
    TargetPlatform.macOS,
  ]) {
    testWidgets('explicit window controls on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      binding.requests.clear();
      try {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocale.localizationsDelegates,
            home: const DesktopHostShortcuts(
              child: Material(
                child: Focus(autofocus: true, child: DesktopHostQuitButton()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final quit = find.byTooltip('Quit');
        if (platform == TargetPlatform.macOS) {
          expect(quit, findsNothing);
        } else {
          expect(quit, findsOneWidget);
          await tester.tap(quit);
          await tester.pump();
        }
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(
          binding.requests,
          platform == TargetPlatform.macOS
              ? isEmpty
              : orderedEquals([AppExitType.cancelable, AppExitType.cancelable]),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
