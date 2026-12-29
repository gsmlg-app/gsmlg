import 'package:app_locale/app_locale.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:auth_bloc/auth_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gsmlg/screens/sign/auth_screen.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Vault extends Mock implements VaultRepository {}

class _Session extends Mock implements BackendSession {}

void main() {
  testWidgets('account form rejects insecure hosts before sign-in', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final vault = _Vault();
    final session = BackendSession(
      await SharedPreferences.getInstance(),
      vault,
    );
    addTearDown(session.close);
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => AuthBloc(session),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocale.localizationsDelegates,
          supportedLocales: AppLocale.supportedLocales,
          home: const AuthScreen(agentsRoute: 'Agents'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'http://untrusted.example');
    await tester.enterText(fields.at(1), 'user@example.com');
    await tester.enterText(fields.at(2), 'example-password');
    final submit = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      find.text('Enter the server HTTPS URL without a path.'),
      findsOneWidget,
    );
    expect(session.profile, isNull);
    verifyZeroInteractions(vault);
  });

  testWidgets('devices load on demand and revocation needs confirmation', (
    tester,
  ) async {
    final session = _Session();
    const BackendOverview overview = (
      profile: BackendProfile(
        origin: 'https://backend.example',
        accountId: 'alice',
        models: ['test-llm'],
      ),
      email: 'alice@example.com',
      deviceId: 'this-device',
      services: ['models', 'devices', 'whois'],
      usage: null,
      incomplete: false,
    );
    when(session.refresh).thenAnswer((_) async => overview);
    when(() => session.devices(overview)).thenAnswer(
      (_) async => [
        {'id': 'this-device', 'name': 'Phone'},
        {'id': 'elsewhere', 'name': 'Desktop'},
      ],
    );
    when(
      () => session.revokeDevice(overview, 'elsewhere'),
    ).thenAnswer((_) async {});
    await tester.pumpWidget(
      RepositoryProvider<BackendSession>.value(
        value: session,
        child: BlocProvider(
          create: (_) => AuthBloc(session),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocale.localizationsDelegates,
            supportedLocales: AppLocale.supportedLocales,
            home: const AuthScreen(agentsRoute: 'Agents'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(find.text('test-llm'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    verifyNever(() => session.devices(overview));
    await tester.tap(find.text('Signed-in devices'));
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Desktop'), findsOneWidget);
    expect(find.byIcon(Icons.link_off), findsOneWidget);
    await tester.tap(find.byIcon(Icons.link_off));
    await tester.pumpAndSettle();
    verifyNever(() => session.revokeDevice(overview, 'elsewhere'));
    await tester.tap(find.widgetWithText(FilledButton, 'Revoke device'));
    await tester.pumpAndSettle();
    verify(() => session.revokeDevice(overview, 'elsewhere')).called(1);
  });
  testWidgets(
    'cloud requests require an explicit submission for the displayed account',
    (tester) async {
      final session = _Session();
      const BackendOverview overview = (
        profile: BackendProfile(
          origin: 'https://backend.example',
          accountId: 'alice',
        ),
        email: 'alice@example.org',
        deviceId: 'test-phone',
        services: ['dns', 'ip_location', 'ocr'],
        usage: null,
        incomplete: false,
      );
      when(session.refresh).thenAnswer((_) async => overview);
      when(
        () => session.dns(overview, 'example.org', 'A'),
      ).thenAnswer((_) async => ['192.0.2.1']);
      when(() => session.ipLocation(overview, '1.1.1.1')).thenAnswer(
        (_) async => {
          'country': {
            'names': {'en': 'Australia'},
          },
        },
      );
      await tester.pumpWidget(
        RepositoryProvider<BackendSession>.value(
          value: session,
          child: BlocProvider(
            create: (_) => AuthBloc(session),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocale.localizationsDelegates,
              supportedLocales: AppLocale.supportedLocales,
              home: const AuthScreen(agentsRoute: 'Agents'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final (title, query, result) in [
        ('DNS records', 'example.org', '192.0.2.1'),
        ('IP location', '1.1.1.1', 'Australia'),
      ]) {
        await tester.ensureVisible(find.text(title));
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), query);
        await tester.pumpAndSettle();
        if (title == 'DNS records') {
          verifyNever(() => session.dns(overview, 'example.org', 'A'));
        }
        expect(find.text('https://backend.example'), findsWidgets);
        await tester.tap(find.text('Send to server'));
        await tester.pumpAndSettle();
        expect(find.text(result), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Extract image text'));
      await tester.tap(find.text('Extract image text'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send to server'),
            )
            .onPressed,
        isNull,
      );
      verifyNever(() => session.ocr(overview, any()));
    },
  );
}
