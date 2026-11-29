import 'package:app_vnc/app_vnc.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// macOS Screen Sharing (`RFB 003.889`) external quick-action buttons backed by
/// Apple vendor keysyms (`0x453`).
enum VncAppleShortcutAction {
  launchpad(AppleRfbKeysym.launchpad),
  missionControl(AppleRfbKeysym.missionControl),
  showDesktop(AppleRfbKeysym.showDesktop);

  const VncAppleShortcutAction(this.keysym);

  /// Apple RFB `003.889` vendor keysym for this action.
  final int keysym;
}

/// Crisp vector glyph matching macOS Screen Sharing's Launchpad, Mission
/// Control, and Show Desktop toolbar icons.
class VncAppleShortcutIcon extends StatelessWidget {
  const VncAppleShortcutIcon({
    super.key,
    required this.action,
    this.size = 18,
    this.color,
  });

  final VncAppleShortcutAction action;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AppleShortcutIconPainter(
          action: action,
          color: effectiveColor,
        ),
      ),
    );
  }
}

class _AppleShortcutIconPainter extends CustomPainter {
  const _AppleShortcutIconPainter({required this.action, required this.color});

  final VncAppleShortcutAction action;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final strokeWidth = (s * 0.085).clamp(1.1, 2.2);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (action) {
      case VncAppleShortcutAction.launchpad:
        final pad = s * 0.11;
        final gap = s * 0.11;
        final cell = (s - 2 * pad - 2 * gap) / 3;
        final radius = Radius.circular(cell * 0.28);
        for (var row = 0; row < 3; row++) {
          for (var col = 0; col < 3; col++) {
            final rect = Rect.fromLTWH(
              pad + col * (cell + gap),
              pad + row * (cell + gap),
              cell,
              cell,
            );
            canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), stroke);
          }
        }
      case VncAppleShortcutAction.missionControl:
        final radius = Radius.circular(s * 0.08);
        final topLeft = Rect.fromLTWH(s * 0.08, s * 0.16, s * 0.40, s * 0.28);
        final bottomLeft = Rect.fromLTWH(
          s * 0.14,
          s * 0.56,
          s * 0.34,
          s * 0.26,
        );
        final right = Rect.fromLTWH(s * 0.59, s * 0.20, s * 0.33, s * 0.62);
        canvas.drawRRect(RRect.fromRectAndRadius(topLeft, radius), stroke);
        canvas.drawRRect(RRect.fromRectAndRadius(bottomLeft, radius), stroke);
        canvas.drawRRect(RRect.fromRectAndRadius(right, radius), stroke);
      case VncAppleShortcutAction.showDesktop:
        final screenRect = Rect.fromLTWH(
          s * 0.09,
          s * 0.17,
          s * 0.82,
          s * 0.66,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(screenRect, Radius.circular(s * 0.14)),
          stroke,
        );
        final dockPaint = Paint()
          ..color = color
          ..style = PaintingStyle.fill;
        final dockRect = Rect.fromLTWH(s * 0.21, s * 0.61, s * 0.58, s * 0.12);
        canvas.drawRRect(
          RRect.fromRectAndRadius(dockRect, Radius.circular(s * 0.06)),
          dockPaint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _AppleShortcutIconPainter oldDelegate) =>
      oldDelegate.action != action || oldDelegate.color != color;
}

/// Grouped 3-button pill matching macOS Screen Sharing's Launchpad, Mission
/// Control, and Show Desktop toolbar controls.
class VncAppleShortcutsPill extends StatelessWidget {
  const VncAppleShortcutsPill({
    super.key,
    required this.onTrigger,
    this.enabled = true,
    this.launchpadTooltip = 'Launchpad',
    this.missionControlTooltip = 'Mission Control',
    this.showDesktopTooltip = 'Show Desktop',
  });

  final ValueChanged<VncAppleShortcutAction> onTrigger;
  final bool enabled;
  final String launchpadTooltip;
  final String missionControlTooltip;
  final String showDesktopTooltip;

  String _tooltipFor(VncAppleShortcutAction action) => switch (action) {
    VncAppleShortcutAction.launchpad => launchpadTooltip,
    VncAppleShortcutAction.missionControl => missionControlTooltip,
    VncAppleShortcutAction.showDesktop => showDesktopTooltip,
  };

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = enabled
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: 0.38);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final action in VncAppleShortcutAction.values)
            Tooltip(
              message: _tooltipFor(action),
              child: Semantics(
                button: true,
                enabled: enabled,
                label: _tooltipFor(action),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(14),
                    onTap: enabled ? () => onTrigger(action) : null,
                    child: SizedBox(
                      width: 32,
                      height: 28,
                      child: Center(
                        child: VncAppleShortcutIcon(
                          action: action,
                          size: 18,
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
