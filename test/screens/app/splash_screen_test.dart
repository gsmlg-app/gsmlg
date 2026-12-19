import 'package:app_artwork/logo/gsmlg_dev.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/app/splash_screen.dart';

void main() {
  Future<void> showSplash(WidgetTester tester, {ThemeData? theme}) async {
    await tester.pumpWidget(
      MaterialApp(home: const SplashScreen(), theme: theme),
    );
    // Unmount before the production timer asks GoRouter to open Home.
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
  }

  testWidgets('SplashScreen centers the app logo', (tester) async {
    await showSplash(tester);
    expect(find.byType(SplashScreen), findsOneWidget);
    final logo = find.byType(LogoGSMLGDEV);
    expect(logo, findsOneWidget);
    expect(
      tester.getCenter(logo),
      offsetMoreOrLessEquals(tester.getCenter(find.byType(Scaffold))),
    );
  });

  for (final size in [const Size(600, 800), const Size(1200, 800)]) {
    testWidgets('logo box uses the shortest screen dimension at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await showSplash(tester);
      final box = find
          .ancestor(
            of: find.byType(LogoGSMLGDEV),
            matching: find.byType(SizedBox),
          )
          .first;
      expect(tester.getSize(box), Size.square(size.shortestSide * 0.618));
    });
  }

  testWidgets('SplashScreen uses the theme surface color', (tester) async {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.blue,
        surface: Colors.grey,
      ),
    );
    await showSplash(tester, theme: theme);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, theme.colorScheme.surface);
  });
}
