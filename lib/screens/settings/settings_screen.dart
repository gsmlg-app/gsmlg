// ignore_for_file: depend_on_referenced_packages

import 'package:accounts_bloc/accounts_bloc.dart';
import 'package:app_adaptive_widgets/app_adaptive_widgets.dart';
import 'package:app_audio/audio.dart';
import 'package:app_agent/app_agent.dart';
import 'package:app_locale/app_locale.dart';
import 'package:audio_bloc/audio_bloc.dart';
import 'package:chat_bloc/chat_bloc.dart';
import 'package:duskmoon_theme/duskmoon_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:gsmlg/core/usage/menu_navigation.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/destination.dart';
import 'package:gsmlg/screens/sign/auth_screen.dart';
import 'package:gsmlg/screens/agents/agents_screen.dart';
import 'package:gsmlg/screens/settings/secrethub_agent/secrethub_agent_settings_screen.dart';
import 'package:gsmlg/screens/settings/accent_color_settings_screen.dart';
import 'package:gsmlg/screens/settings/account_screen.dart';
import 'package:gsmlg/screens/settings/app_settings_screen.dart';
import 'package:gsmlg/screens/settings/appearance_settings_screen.dart';
import 'package:gsmlg/screens/settings/audio_settings_screen.dart';
import 'package:gsmlg/screens/settings/backplane_settings_screen.dart';
import 'package:gsmlg/screens/settings/device/activity_monitor_screen.dart';
import 'package:gsmlg/screens/settings/device/device_info_screen.dart';
import 'package:gsmlg/screens/settings/device/wifi_info_screen.dart';
import 'package:gsmlg/screens/settings/gao_knowledge_settings_screen.dart';
import 'package:gsmlg/screens/settings/local_tools_settings_screen.dart';
import 'package:gsmlg/screens/settings/log_center_screen.dart';
import 'package:gsmlg/screens/settings/model_management_screen.dart';
import 'package:gsmlg/screens/settings/remote_model_settings_screen.dart';
import 'package:gsmlg/screens/settings/remote_tools_settings_screen.dart';
import 'package:gsmlg/screens/settings/terminal/host_management.dart';
import 'package:gsmlg/screens/settings/terminal/shell_profile_screen.dart';
import 'package:gsmlg/screens/settings/terminal/ssh_key_management.dart';
import 'package:gsmlg/screens/settings/terminal/terminal_env_screen.dart';
import 'package:gsmlg/screens/settings/terminal/terminal_preferences_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:duskmoon_settings/duskmoon_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theme_bloc/theme_bloc.dart';

class SettingsScreen extends StatefulWidget {
  static const name = 'Settings';
  static const path = '/settings';

  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<ChatSettingsBloc>().add(const ChatSettingsLoad());
  }

  @override
  Widget build(BuildContext context) {
    return AppAdaptiveScaffold(
      navigationRestoreInHeader: true,
      selectedIndex: Destinations.indexOf(
        const Key(SettingsScreen.name),
        context,
      ),
      onSelectedIndexChange: (idx) => Destinations.changeHandler(idx, context),
      destinations: Destinations.navs(context),
      body: (context) {
        final themeBloc = context.read<DmThemeBloc>();

        return SafeArea(
          child: CustomScrollView(
            slivers: <Widget>[
              DmNavigationHeader(
                builder: (context, header) => SliverAppBar(
                  leading: header.leading,
                  leadingWidth: header.leadingWidth,
                  automaticallyImplyLeading: header.automaticallyImplyLeading,
                  title: Text(context.l10n.settingsTitle),
                ),
              ),
              SliverFillRemaining(
                child: BlocBuilder<DmThemeBloc, DmThemeState>(
                  bloc: themeBloc,
                  builder: (context, state) {
                    return SettingsList(
                      sections: [
                        SettingsSection(
                          title: Text(context.l10n.account),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.cloud_outlined),
                              title: const Text('GSMLG Backend'),
                              onPressed: (context) =>
                                  context.pushNamed(AuthScreen.name),
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.manage_accounts),
                              title: const Text('Service Accounts'),
                              value: BlocBuilder<AccountsBloc, AccountsState>(
                                builder: (context, accountsState) {
                                  if (accountsState is AccountsLoaded) {
                                    final count = accountsState.accounts.length;
                                    return Text(
                                      '$count account${count == 1 ? '' : 's'} configured',
                                    );
                                  }
                                  return const Text('Manage API accounts');
                                },
                              ),
                              onPressed: (context) {
                                context.menuGoNamed(AccountScreen.name);
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.hub_outlined),
                              title: Text(context.l10n.backplaneTitle),
                              onPressed: (context) {
                                context.menuGoNamed(
                                  BackplaneSettingsScreen.name,
                                );
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.library_books_outlined),
                              title: Text(context.l10n.knowledgeTitle),
                              onPressed: (context) => context.menuGoNamed(
                                GaoKnowledgeSettingsScreen.name,
                              ),
                            ),
                          ],
                        ),
                        SettingsSection(
                          title: const Text('AI Models'),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.smart_toy),
                              title: const Text('Local Models'),
                              value: BlocBuilder<GemmaModelBloc, GemmaModelState>(
                                builder: (context, modelState) {
                                  final selectedId = modelState.selectedModelId;
                                  if (selectedId != null) {
                                    final info = GemmaModelInfo.findById(
                                      selectedId,
                                    );
                                    if (info != null) {
                                      return Text(info.displayName);
                                    }
                                    return Text(selectedId);
                                  }
                                  final count =
                                      modelState.installedModels.length;
                                  return Text(
                                    '$count model${count == 1 ? '' : 's'} installed',
                                  );
                                },
                              ),
                              onPressed: (context) {
                                context.menuGoNamed(ModelManagementScreen.name);
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.cloud_queue),
                              title: const Text('Remote Models'),
                              value:
                                  BlocBuilder<
                                    ChatSettingsBloc,
                                    ChatSettingsState
                                  >(
                                    builder: (context, settingsState) {
                                      final config = settingsState.config;
                                      if (!config.isRemoteConfigured) {
                                        return const Text('Not configured');
                                      }
                                      return Text(config.remoteModel);
                                    },
                                  ),
                              onPressed: (context) {
                                context.menuGoNamed(
                                  RemoteModelSettingsScreen.name,
                                );
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.build_circle_outlined),
                              title: const Text('Local Tools'),
                              value: Builder(
                                builder: (context) {
                                  final count =
                                      context
                                          .read<ToolExecutor>()
                                          .toolDefinitions
                                          .length +
                                      ShellExecutionService
                                          .defaultToolDefinitions
                                          .length;
                                  return Text(
                                    '$count tool${count == 1 ? '' : 's'} available',
                                  );
                                },
                              ),
                              onPressed: (context) {
                                context.menuGoNamed(
                                  LocalToolsSettingsScreen.name,
                                );
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.hub_outlined),
                              title: const Text('Remote Tools'),
                              value: Builder(
                                builder: (context) {
                                  final count =
                                      context
                                          .read<SharedPreferences>()
                                          .getStringList('remote_mcp_profiles')
                                          ?.length ??
                                      0;
                                  return Text(
                                    '$count service${count == 1 ? '' : 's'} configured',
                                  );
                                },
                              ),
                              onPressed: (context) {
                                context.menuGoNamed(
                                  RemoteToolsSettingsScreen.name,
                                );
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.graphic_eq),
                              title: Text(context.l10n.audioSettingsTitle),
                              value:
                                  BlocBuilder<
                                    AudioSettingsBloc,
                                    AudioSettingsState
                                  >(
                                    builder: (context, audioState) {
                                      return Text(
                                        audioState.settings.providerType ==
                                                AudioProviderType.backplane
                                            ? 'Backplane'
                                            : 'OpenAI-Compatible',
                                      );
                                    },
                                  ),
                              onPressed: (context) {
                                context.menuGoNamed(AudioSettingsScreen.name);
                              },
                            ),
                          ],
                        ),
                        SettingsSection(
                          title: Text(context.l10n.settingsChatGroup),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.people_alt_outlined),
                              title: Text(context.l10n.settingsAgentMenu),
                              value:
                                  BlocBuilder<
                                    ChatSettingsBloc,
                                    ChatSettingsState
                                  >(
                                    builder: (context, settingsState) {
                                      final count = settingsState.agents.length;
                                      return Text(
                                        '$count agent${count == 1 ? '' : 's'} configured',
                                      );
                                    },
                                  ),
                              onPressed: (context) {
                                context.menuGoNamed(AgentsScreen.name);
                              },
                            ),
                          ],
                        ),
                        if (!kIsWeb)
                          SettingsSection(
                            title: Text(
                              context.l10n.terminalConfigurationTitle,
                            ),
                            tiles: <SettingsTile>[
                              SettingsTile.navigation(
                                leading: const Icon(Icons.terminal),
                                title: Text(
                                  context.l10n.terminalPreferencesTitle,
                                ),
                                onPressed: (context) => context.menuGoNamed(
                                  TerminalPreferencesScreen.name,
                                ),
                              ),
                              SettingsTile.navigation(
                                leading: const Icon(
                                  Icons.settings_applications,
                                ),
                                title: Text(
                                  context.l10n.terminalEnvironmentTitle,
                                ),
                                onPressed: (context) =>
                                    context.menuGoNamed(TerminalEnvScreen.name),
                              ),
                              SettingsTile.navigation(
                                leading: const Icon(Icons.person_outline),
                                title: Text(context.l10n.shellProfilesTitle),
                                onPressed: (context) => context.menuGoNamed(
                                  ShellProfileScreen.name,
                                ),
                              ),
                              SettingsTile.navigation(
                                leading: const Icon(Icons.dns_outlined),
                                title: Text(context.l10n.titleSSHHost),
                                onPressed: (context) =>
                                    context.menuGoNamed(SettingsHost.name),
                              ),
                              SettingsTile.navigation(
                                leading: const Icon(Icons.vpn_key_outlined),
                                title: Text(context.l10n.titleSSHKey),
                                onPressed: (context) =>
                                    context.menuGoNamed(SettingsSSHKey.name),
                              ),
                            ],
                          ),
                        SettingsSection(
                          title: Text('App Setting'),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.api),
                              title: Text('App Setting'),
                              onPressed: (context) {
                                context.menuGoNamed(AppSettingsScreen.name);
                              },
                            ),
                          ],
                        ),
                        SettingsSection(
                          title: Text(context.l10n.smenuTheme),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.brightness_medium),
                              title: Text(context.l10n.appearance),
                              value: state.themeMode.icon,
                              onPressed: (context) {
                                context.menuGoNamed(
                                  AppearanceSettingsScreen.name,
                                );
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.palette),
                              title: Text(context.l10n.accentColor),
                              value: Text(state.themeName),
                              onPressed: (context) {
                                context.menuGoNamed(
                                  AccentColorSettingsScreen.name,
                                );
                              },
                            ),
                          ],
                        ),
                        SettingsSection(
                          title: Text(context.l10n.secrethubAgentTitle),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.vpn_lock_outlined),
                              title: Text(context.l10n.secrethubAgentTitle),
                              description: Text(
                                context.l10n.secrethubAgentSubtitle,
                              ),
                              onPressed: (context) {
                                context.menuGoNamed(
                                  SecretHubAgentSettingsScreen.name,
                                );
                              },
                            ),
                          ],
                        ),
                        SettingsSection(
                          title: Text('Device'),
                          tiles: <SettingsTile>[
                            SettingsTile.navigation(
                              leading: const Icon(Icons.devices_rounded),
                              title: Text(context.l10n.deviceInfo),
                              onPressed: (context) {
                                context.menuGoNamed(DeviceInfoScreen.name);
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.wifi_sharp),
                              title: Text(context.l10n.wifiInfo),
                              onPressed: (context) {
                                context.menuGoNamed(WifiInfoScreen.name);
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.monitor_heart_outlined),
                              title: Text(context.l10n.activityMonitorTitle),
                              onPressed: (context) {
                                context.menuGoNamed(ActivityMonitorScreen.name);
                              },
                            ),
                            SettingsTile.navigation(
                              leading: const Icon(Icons.analytics_outlined),
                              title: Text(context.l10n.logCenterTitle),
                              value: const Text('DuckDB'),
                              onPressed: (context) {
                                context.menuGoNamed(LogCenterScreen.name);
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
      smallSecondaryBody: DmAdaptiveScaffold.emptyBuilder,
    );
  }
}
