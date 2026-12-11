import 'dart:ui' show AppExitType;

import 'package:app_locale/app_locale.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

bool get _closeMinimizesWindow =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows);

void _requestQuit() {
  ServicesBinding.instance.exitApplication(AppExitType.cancelable);
}

/// Explicit Quit shares the app's editor confirmation and host shutdown path.
class DesktopHostQuitButton extends StatelessWidget {
  const DesktopHostQuitButton({super.key});

  @override
  Widget build(BuildContext context) => _closeMinimizesWindow
      ? IconButton(
          icon: const Icon(Icons.exit_to_app),
          tooltip: context.l10n.quit,
          onPressed: _requestQuit,
        )
      : const SizedBox.shrink();
}

class DesktopHostShortcuts extends StatelessWidget {
  const DesktopHostShortcuts({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => _closeMinimizesWindow
      ? CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyQ, control: true):
                _requestQuit,
          },
          child: child,
        )
      : child;
}
