import 'dart:async';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:app_locale/app_locale.dart';
import 'package:app_logging/app_logging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:terminal_tab_bloc/terminal_tab_bloc.dart';
import 'package:window_manager/window_manager.dart';

import '../screens/toolbox/terminal/close_confirmation.dart';

/// Serializes quit requests and completes every confirmation before shutdown.
///
/// Quit requests (Cmd+Q, the app menu) reach Flutter through the engine's
/// `System.requestAppExit`. When [interceptWindowClose] is set, the window
/// close button is routed into the same request, so closing the last window
/// asks once and then quits.
class AppExitGuard extends StatefulWidget {
  const AppExitGuard({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.interceptWindowClose = false,
    this.window,
    this.onBeforeExit,
  });

  final GlobalKey<NavigatorState> navigatorKey;

  final bool interceptWindowClose;

  /// The window whose close requests are intercepted; defaults to the
  /// app's current window.
  final Window? window;

  final Widget child;
  final Future<bool> Function()? onBeforeExit;

  /// Dialogs may own drafts outside the main editor. Keep their checks scoped
  /// to this navigator and remove them as soon as the dialog is disposed.
  static VoidCallback? register(
    BuildContext context,
    Future<bool> Function() check,
  ) {
    final guard = context.findAncestorStateOfType<_AppExitGuardState>();
    if (guard == null) return null;
    guard._checks.add(check);
    return () => guard._checks.remove(check);
  }

  @override
  State<AppExitGuard> createState() => _AppExitGuardState();
}

class _AppExitGuardState extends State<AppExitGuard> {
  late final AppLifecycleListener _lifecycleListener;
  final _checks = <Future<bool> Function()>{};
  Future<AppExitResponse>? _pendingExit;
  Window? _window;
  ListenerId? _windowListenerId;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _onExitRequested,
    );
    if (widget.interceptWindowClose) _interceptWindowClose();
  }

  @override
  void dispose() {
    final listenerId = _windowListenerId;
    if (listenerId != null) _window?.removeListener(listenerId);
    _lifecycleListener.dispose();
    super.dispose();
  }

  void _interceptWindowClose() {
    try {
      _window = widget.window ?? WindowManager.instance.getCurrent();
      _windowListenerId = _window?.addListener(_onWindowEvent);
    } catch (error, stackTrace) {
      AppLogger().e('Failed to intercept window close', error, stackTrace);
    }
  }

  void _onWindowEvent(WindowEvent event) {
    if (event is! WindowCloseRequestedEvent) return;
    event.request.cancel();
    unawaited(_requestExit());
  }

  Future<void> _requestExit() async {
    try {
      await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
    } catch (error, stackTrace) {
      AppLogger().e('Failed to request app exit', error, stackTrace);
    }
  }

  Future<AppExitResponse> _onExitRequested() {
    return _pendingExit ??= _confirmExit().whenComplete(() {
      _pendingExit = null;
    });
  }

  Future<AppExitResponse> _confirmExit() async {
    try {
      final state = context.read<TerminalTabBloc?>()?.state;
      if (state is TerminalTabLoaded) {
        final busyTabs = await findBusyTabs(state.allTabs);
        if (busyTabs.isNotEmpty) {
          final navigatorContext = widget.navigatorKey.currentContext;
          if (navigatorContext == null || !navigatorContext.mounted) {
            return AppExitResponse.cancel;
          }
          if (!await confirmQuitWithBusyTabs(navigatorContext, busyTabs)) {
            return AppExitResponse.cancel;
          }
        }
      }
      for (final check in _checks.toList().reversed) {
        if (_checks.contains(check) && !await check()) {
          return AppExitResponse.cancel;
        }
      }
      if (!mounted) return AppExitResponse.cancel;
      final confirm = widget.onBeforeExit;
      if (confirm != null && !await confirm()) return AppExitResponse.cancel;
      return AppExitResponse.exit;
    } catch (error, stackTrace) {
      AppLogger().e('Failed to finish app shutdown', error, stackTrace);
      final navigatorContext = widget.navigatorKey.currentContext;
      if (navigatorContext != null && navigatorContext.mounted) {
        ScaffoldMessenger.maybeOf(navigatorContext)?.showSnackBar(
          SnackBar(content: Text(navigatorContext.l10n.errorOccurred)),
        );
      }
      return AppExitResponse.cancel;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
