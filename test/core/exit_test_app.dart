import 'package:app_editor/app_editor.dart';
import 'package:app_knowledge/app_knowledge.dart';
import 'package:editor_bloc/editor_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/app.dart';
import 'package:gsmlg/router.dart';
import 'package:gsmlg/screens/toolbox/terminal/services/session_controller.dart';
import 'package:knowledge_bloc/knowledge_bloc.dart';
import 'package:navigation_bloc/navigation_bloc.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_tab_bloc/terminal_tab_bloc.dart';
import 'package:theme_bloc/theme_bloc.dart';

/// Use the same navigator and quit listener as the running app.
Future<void> pumpExitApp(
  WidgetTester tester, {
  Widget page = const Scaffold(body: Text('Page')),
  KnowledgeRepository? knowledge,
  TerminalTabBloc? tabs,
  SessionController? sessions,
  Future<void> Function()? onExit,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final files = EditorFileService(nativeDocuments: false);
  final previous = AppRouter.router;
  final routes = GoRouter(
    navigatorKey: AppRouter.key,
    routes: [GoRoute(path: '/', builder: (_, _) => page)],
  );
  AppRouter.router = routes;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    AppRouter.router = previous;
    routes.dispose();
    files.dispose();
  });
  await tester.pumpWidget(
    RepositoryProvider<EditorFileService>.value(
      value: files,
      child: ChangeNotifierProvider<SessionController?>.value(
        value: sessions,
        child: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => DmThemeBloc(prefs: prefs)),
            BlocProvider(create: (_) => NavigationBloc()),
            BlocProvider(create: (_) => EditorCubit(files)),
            if (tabs != null) BlocProvider.value(value: tabs),
            if (knowledge != null)
              BlocProvider(create: (_) => KnowledgeBloc(repository: knowledge)),
          ],
          child: App(onExit: onExit),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
