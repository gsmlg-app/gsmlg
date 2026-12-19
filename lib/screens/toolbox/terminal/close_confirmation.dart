import 'package:app_locale/app_locale.dart';
import 'package:flex_tabs/flex_tabs.dart';
import 'package:flutter/material.dart';
import 'package:terminal_plugin/terminal_plugin.dart';
import 'package:terminal_tabs/terminal_tabs.dart';

/// Whether closing [tab] would kill a program running in it.
Future<bool> isTabBusy(TabItem tab) async {
  if (tab is! PluginTab) return false;
  final plugin = tab.plugin;
  if (plugin is! TerminalPlugin) return false;
  return plugin.isBusy();
}

/// Returns the tabs in [tabs] that have a program running.
Future<List<TabItem>> findBusyTabs(Iterable<TabItem> tabs) async {
  final busyTabs = <TabItem>[];
  for (final tab in tabs) {
    if (await isTabBusy(tab)) busyTabs.add(tab);
  }
  return busyTabs;
}

String _tabTitle(TabItem tab) => tab is PluginTab ? tab.displayTitle : '';

/// Asks before closing [tab] when it has a running program.
///
/// Returns true when the tab may be closed.
Future<bool> confirmCloseTab(BuildContext context, TabItem tab) async {
  if (!await isTabBusy(tab)) return true;
  if (!context.mounted) return false;
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(l10n.closeTabConfirmTitle),
      content: Text(l10n.closeTabConfirmMessage(_tabTitle(tab))),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.close),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Asks once before closing a tab group when any of its [tabs] is busy.
///
/// Returns true when every tab in the group may close.
Future<bool> confirmCloseGroup(BuildContext context, List<TabItem> tabs) async {
  final busyTabs = await findBusyTabs(tabs);
  if (busyTabs.isEmpty || !context.mounted) return busyTabs.isEmpty;
  final l10n = context.l10n;
  final titles = busyTabs
      .map((TabItem tab) => '• ${_tabTitle(tab)}')
      .join('\n');
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(l10n.tabGroupCloseConfirmTitle),
      content: Text(l10n.tabGroupCloseConfirmMessage(busyTabs.length, titles)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.close),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Asks before quitting while [busyTabs] have running programs.
///
/// Returns true when the app may quit.
Future<bool> confirmQuitWithBusyTabs(
  BuildContext context,
  List<TabItem> busyTabs,
) async {
  if (busyTabs.isEmpty) return true;
  final l10n = context.l10n;
  final titles = busyTabs
      .map((TabItem tab) => '• ${_tabTitle(tab)}')
      .join('\n');
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(l10n.quitConfirmTitle),
      content: Text(l10n.quitConfirmMessage(busyTabs.length, titles)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.quit),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
