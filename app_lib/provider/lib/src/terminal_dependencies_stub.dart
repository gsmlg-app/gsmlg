import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_bloc/flutter_bloc.dart';

List<RepositoryProvider<dynamic>> terminalRepositories(AppDatabase database) =>
    [];

List<BlocProvider<dynamic>> terminalBlocs(AppDatabase database) => [];

ShellExecutionService? createShellExecutionService(
  BuildContext context,
  AppDatabase database,
) => null;
