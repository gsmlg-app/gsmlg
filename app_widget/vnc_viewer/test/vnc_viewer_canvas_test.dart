import 'dart:async';
import 'dart:ui' as ui;

import 'package:app_vnc/app_vnc.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vnc_viewer_widgets/vnc_viewer_widgets.dart';

VncFrameData _makeSolidFrame(
  int frameId,
  int width,
  int height,
  int r,
  int g,
  int b, {
  int sessionGeneration = 0,
  int surfaceEpoch = 0,
  int consumerId = 0,
}) {
  final pixels = Uint8List(width * height * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    pixels[i] = r;
    pixels[i + 1] = g;
    pixels[i + 2] = b;
    pixels[i + 3] = 255;
  }
  return VncFrameData(
    frameId: frameId,
    width: width,
    height: height,
    rgbaPixels: pixels,
    sessionGeneration: sessionGeneration,
    surfaceEpoch: surfaceEpoch,
    consumerId: consumerId,
  );
}

Future<ui.Image> _createTestImage(int width, int height) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF112233),
  );
  final picture = recorder.endRecording();
  final future = picture.toImage(width, height);
  picture.dispose();
  return future;
}

void main() {
  group('VncCoordinateMapper', () {
    test('computeFittedRect computes letterboxed rect in fit mode', () {
      final rect = VncCoordinateMapper.computeFittedRect(
        viewportSize: const Size(800, 600),
        framebufferWidth: 1600,
        framebufferHeight: 800,
        scaleMode: VncScaleMode.fit,
      );
      expect(rect, const Rect.fromLTWH(0, 100, 800, 400));
    });

    test('computeFittedRect computes pillarboxed rect in fit mode', () {
      final rect = VncCoordinateMapper.computeFittedRect(
        viewportSize: const Size(800, 600),
        framebufferWidth: 300,
        framebufferHeight: 600,
        scaleMode: VncScaleMode.fit,
      );
      expect(rect, const Rect.fromLTWH(250, 0, 300, 600));
    });

    test('computeFittedRect returns 1:1 rect in actualSize mode', () {
      final rect = VncCoordinateMapper.computeFittedRect(
        viewportSize: const Size(800, 600),
        framebufferWidth: 1920,
        framebufferHeight: 1080,
        scaleMode: VncScaleMode.actualSize,
      );
      expect(rect, const Rect.fromLTWH(0, 0, 1920, 1080));
    });

    test('computeFittedRect returns Rect.zero for zero dimensions', () {
      expect(
        VncCoordinateMapper.computeFittedRect(
          viewportSize: const Size(800, 600),
          framebufferWidth: 0,
          framebufferHeight: 600,
          scaleMode: VncScaleMode.fit,
        ),
        Rect.zero,
      );
      expect(
        VncCoordinateMapper.computeFittedRect(
          viewportSize: Size.zero,
          framebufferWidth: 800,
          framebufferHeight: 600,
          scaleMode: VncScaleMode.fit,
        ),
        Rect.zero,
      );
    });

    test(
      'viewportToRemote maps letterboxed fit coordinates and clamps margins',
      () {
        const contentRect = Rect.fromLTWH(0, 100, 800, 400);
        final identity = Matrix4.identity();

        final center = VncCoordinateMapper.viewportToRemote(
          viewportPoint: const Offset(400, 300),
          transformMatrix: identity,
          contentRect: contentRect,
          framebufferWidth: 1600,
          framebufferHeight: 800,
        );
        expect(center, const Offset(800, 400));

        // Click inside top letterbox margin clamps Y to 0.
        final topMargin = VncCoordinateMapper.viewportToRemote(
          viewportPoint: const Offset(100, 20),
          transformMatrix: identity,
          contentRect: contentRect,
          framebufferWidth: 1600,
          framebufferHeight: 800,
        );
        expect(topMargin, const Offset(200, 0));

        // Click past bottom-right corner clamps to (width - 1, height - 1).
        final bottomRight = VncCoordinateMapper.viewportToRemote(
          viewportPoint: const Offset(900, 700),
          transformMatrix: identity,
          contentRect: contentRect,
          framebufferWidth: 1600,
          framebufferHeight: 800,
        );
        expect(bottomRight, const Offset(1599, 799));
      },
    );

    test('viewportToRemote maps actualSize 1:1 coordinates', () {
      const contentRect = Rect.fromLTWH(0, 0, 1920, 1080);
      final remote = VncCoordinateMapper.viewportToRemote(
        viewportPoint: const Offset(123, 456),
        transformMatrix: Matrix4.identity(),
        contentRect: contentRect,
        framebufferWidth: 1920,
        framebufferHeight: 1080,
      );
      expect(remote, const Offset(123, 456));
    });

    test('viewportToRemote accounts for 2x zoom and pan translation', () {
      const contentRect = Rect.fromLTWH(0, 0, 800, 600);
      // Transform: viewport = scale(2) * content + translate(-100, -50)
      final transform = Matrix4.translationValues(-100, -50, 0)
        ..multiply(Matrix4.diagonal3Values(2, 2, 1));

      // Content point (200, 150) appears at viewport (2*200 - 100, 2*150 - 50) = (300, 250)
      final remote = VncCoordinateMapper.viewportToRemote(
        viewportPoint: const Offset(300, 250),
        transformMatrix: transform,
        contentRect: contentRect,
        framebufferWidth: 1600,
        framebufferHeight: 1200,
      );
      expect(remote, isNotNull);
      expect(remote!.dx, closeTo(400, 1e-6));
      expect(remote.dy, closeTo(300, 1e-6));
    });

    test(
      'viewportToRemote returns null for invalid dimensions or singular matrix',
      () {
        expect(
          VncCoordinateMapper.viewportToRemote(
            viewportPoint: const Offset(10, 10),
            transformMatrix: Matrix4.identity(),
            contentRect: const Rect.fromLTWH(0, 0, 100, 100),
            framebufferWidth: 0,
            framebufferHeight: 100,
          ),
          isNull,
        );
        expect(
          VncCoordinateMapper.viewportToRemote(
            viewportPoint: const Offset(10, 10),
            transformMatrix: Matrix4.zero(),
            contentRect: const Rect.fromLTWH(0, 0, 100, 100),
            framebufferWidth: 100,
            framebufferHeight: 100,
          ),
          isNull,
        );
      },
    );

    test(
      'resolveSourceRect handles null, valid, clamped, and invalid regions',
      () {
        expect(
          VncCoordinateMapper.resolveSourceRect(
            framebufferWidth: 0,
            framebufferHeight: 1080,
          ),
          Rect.zero,
        );

        expect(
          VncCoordinateMapper.resolveSourceRect(
            framebufferWidth: 3840,
            framebufferHeight: 1080,
          ),
          const Rect.fromLTWH(0, 0, 3840, 1080),
        );

        expect(
          VncCoordinateMapper.resolveSourceRect(
            framebufferWidth: 3840,
            framebufferHeight: 1080,
            activeRegion: const VncScreenInfo(
              id: 2,
              x: 1920,
              y: 0,
              width: 1920,
              height: 1080,
            ),
          ),
          const Rect.fromLTWH(1920, 0, 1920, 1080),
        );

        // Region extending past framebuffer bounds is clamped.
        expect(
          VncCoordinateMapper.resolveSourceRect(
            framebufferWidth: 3840,
            framebufferHeight: 1080,
            activeRegion: const VncScreenInfo(
              id: 2,
              x: 3000,
              y: 500,
              width: 2000,
              height: 1000,
            ),
          ),
          const Rect.fromLTRB(3000, 500, 3840, 1080),
        );

        // Invalid / out-of-bounds regions fall back to the full framebuffer rect.
        expect(
          VncCoordinateMapper.resolveSourceRect(
            framebufferWidth: 3840,
            framebufferHeight: 1080,
            activeRegion: const VncScreenInfo(
              id: 3,
              x: 4000,
              y: 0,
              width: 1920,
              height: 1080,
            ),
          ),
          const Rect.fromLTWH(0, 0, 3840, 1080),
        );
        expect(
          VncCoordinateMapper.resolveSourceRect(
            framebufferWidth: 3840,
            framebufferHeight: 1080,
            activeRegion: const VncScreenInfo(
              id: 4,
              x: 0,
              y: 0,
              width: 0,
              height: 1080,
            ),
          ),
          const Rect.fromLTWH(0, 0, 3840, 1080),
        );
      },
    );

    test('viewportToRemote maps coordinates within a cropped sourceRect', () {
      const sourceRect = Rect.fromLTWH(1920, 0, 1920, 1080);
      const contentRect = Rect.fromLTWH(0, 0, 960, 540);
      final identity = Matrix4.identity();

      // Left edge maps to x=1920.
      final leftEdge = VncCoordinateMapper.viewportToRemote(
        viewportPoint: const Offset(0, 270),
        transformMatrix: identity,
        contentRect: contentRect,
        framebufferWidth: 3840,
        framebufferHeight: 1080,
        sourceRect: sourceRect,
      );
      expect(leftEdge, const Offset(1920, 540));

      // Center maps to x=2880.
      final center = VncCoordinateMapper.viewportToRemote(
        viewportPoint: const Offset(480, 270),
        transformMatrix: identity,
        contentRect: contentRect,
        framebufferWidth: 3840,
        framebufferHeight: 1080,
        sourceRect: sourceRect,
      );
      expect(center, const Offset(2880, 540));

      // Right edge clamps to x=3839, y=1079.
      final rightEdge = VncCoordinateMapper.viewportToRemote(
        viewportPoint: const Offset(960, 540),
        transformMatrix: identity,
        contentRect: contentRect,
        framebufferWidth: 3840,
        framebufferHeight: 1080,
        sourceRect: sourceRect,
      );
      expect(rightEdge, const Offset(3839, 1079));
    });
  });

  group('VncViewerCanvas', () {
    testWidgets(
      'renders streamed frames, forwards tap and key events, and disposes cleanly',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        final pointerEvents = <(int, int, int)>[];
        final keyEvents = <(int, bool)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 400,
                  height: 400,
                  child: VncViewerCanvas(
                    frames: controller.stream,
                    framebufferWidth: 400,
                    framebufferHeight: 400,
                    onPointerEvent: (x, y, mask) =>
                        pointerEvents.add((x, y, mask)),
                    onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
                  ),
                ),
              ),
            ),
          ),
        );

        // Feed two 4x4 RGBA frames via stream.
        await tester.runAsync(() async {
          controller.add(_makeSolidFrame(1, 4, 4, 255, 0, 0));
          await Future<void>.delayed(const Duration(milliseconds: 20));
          controller.add(_makeSolidFrame(2, 4, 4, 0, 255, 0));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        expect(find.byType(CustomPaint), findsWidgets);

        // Tap center of 400x400 canvas -> (200, 200) left press + release.
        await tester.tap(find.byType(VncViewerCanvas));
        await tester.pump();

        expect(pointerEvents, [(200, 200, 1), (200, 200, 0)]);

        // Send a hardware KeyEvent.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pump();

        expect(keyEvents, [
          (X11Keysym.escape, true),
          (X11Keysym.escape, false),
        ]);

        // Dispose cleanly without throwing.
        await tester.pumpWidget(const SizedBox.shrink());
        await controller.close();
      },
    );

    testWidgets('maps mouse buttons and wheel scroll events', (tester) async {
      final controller = StreamController<VncFrameData>.broadcast();
      final pointerEvents = <(int, int, int)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                height: 200,
                child: VncViewerCanvas(
                  frames: controller.stream,
                  framebufferWidth: 200,
                  framebufferHeight: 200,
                  onPointerEvent: (x, y, mask) =>
                      pointerEvents.add((x, y, mask)),
                ),
              ),
            ),
          ),
        ),
      );

      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.down(const Offset(50, 60));
      await tester.pump();
      await mouse.up();
      await tester.pump();

      // Secondary mouse button maps to RFB bit 2 (mask 4).
      expect(pointerEvents, [(50, 60, 4), (50, 60, 0)]);

      pointerEvents.clear();
      // Wheel scroll down sends bit 4 (16) then 0.
      tester.binding.handlePointerEvent(
        const PointerScrollEvent(
          position: Offset(50, 60),
          scrollDelta: Offset(0, 20),
        ),
      );
      await tester.pump();

      expect(pointerEvents, [(50, 60, 16), (50, 60, 0)]);

      await controller.close();
    });

    testWidgets('viewOnly suppresses pointer and key callbacks', (
      tester,
    ) async {
      final controller = StreamController<VncFrameData>.broadcast();
      final pointerEvents = <(int, int, int)>[];
      final keyEvents = <(int, bool)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: VncViewerCanvas(
                frames: controller.stream,
                framebufferWidth: 200,
                framebufferHeight: 200,
                viewOnly: true,
                onPointerEvent: (x, y, mask) => pointerEvents.add((x, y, mask)),
                onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(VncViewerCanvas));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(pointerEvents, isEmpty);
      expect(keyEvents, isEmpty);

      await controller.close();
    });

    testWidgets(
      'trackpad mode moves virtual cursor and supports 1-finger and 2-finger taps',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        final pointerEvents = <(int, int, int)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: VncViewerCanvas(
                    frames: controller.stream,
                    framebufferWidth: 200,
                    framebufferHeight: 200,
                    touchMode: VncTouchMode.trackpad,
                    onPointerEvent: (x, y, mask) =>
                        pointerEvents.add((x, y, mask)),
                  ),
                ),
              ),
            ),
          ),
        );

        // 1-finger drag by (+20, -10) moves virtual cursor from center (100, 100) to (120, 90).
        final drag = await tester.startGesture(const Offset(50, 50));
        await drag.moveBy(const Offset(20, -10));
        await tester.pump();
        await drag.up();
        await tester.pump();

        expect(pointerEvents, [(120, 90, 0)]);

        // 1-finger tap sends left click at virtual cursor (120, 90).
        pointerEvents.clear();
        final tap1 = await tester.startGesture(const Offset(60, 60));
        await tap1.up();
        await tester.pump();
        expect(pointerEvents, [(120, 90, 1), (120, 90, 0)]);

        // 2-finger tap sends right click at virtual cursor (120, 90).
        pointerEvents.clear();
        final f1 = await tester.startGesture(const Offset(60, 60), pointer: 10);
        final f2 = await tester.startGesture(const Offset(90, 60), pointer: 11);
        await f1.up();
        await f2.up();
        await tester.pump();
        expect(pointerEvents, [(120, 90, 4), (120, 90, 0)]);

        // Small jitter within tap slop does not move cursor before clicking.
        pointerEvents.clear();
        final jitterTap = await tester.startGesture(const Offset(70, 70));
        await jitterTap.moveBy(const Offset(3, 2));
        await tester.pump();
        await jitterTap.up();
        await tester.pump();
        expect(pointerEvents, [(120, 90, 1), (120, 90, 0)]);

        await controller.close();
      },
    );

    testWidgets(
      'desktop mouse drag and wheel forward remote events without altering InteractiveViewer transform',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        final pointerEvents = <(int, int, int)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: VncViewerCanvas(
                    frames: controller.stream,
                    framebufferWidth: 1000,
                    framebufferHeight: 1000,
                    scaleMode: VncScaleMode.actualSize,
                    onPointerEvent: (x, y, mask) =>
                        pointerEvents.add((x, y, mask)),
                  ),
                ),
              ),
            ),
          ),
        );

        final viewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        final transformController = viewer.transformationController!;
        expect(transformController.value, Matrix4.identity());

        // Mouse drag across actualSize canvas (would pan InteractiveViewer if not claimed).
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await mouse.down(const Offset(40, 40));
        await mouse.moveBy(const Offset(60, 50));
        await mouse.up();
        await tester.pump();

        expect(pointerEvents, [(40, 40, 1), (100, 90, 1), (100, 90, 0)]);
        expect(transformController.value, Matrix4.identity());

        // Mouse wheel scroll (would zoom InteractiveViewer if not claimed via pointerSignalResolver).
        pointerEvents.clear();
        tester.binding.handlePointerEvent(
          const PointerScrollEvent(
            position: Offset(80, 70),
            scrollDelta: Offset(0, -30),
          ),
        );
        await tester.pump();

        expect(pointerEvents, [(80, 70, 8), (80, 70, 0)]);
        expect(transformController.value, Matrix4.identity());

        await controller.close();
      },
    );

    testWidgets(
      'forwards mouse wheel and hardware trackpad pan/zoom scroll via onScrollEvent without moving InteractiveViewer',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);
        final scrollEvents =
            <
              ({
                int x,
                int y,
                double deltaX,
                double deltaY,
                bool isContinuous,
                int scrollPhase,
                int baseButtons,
              })
            >[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: VncViewerCanvas(
                    frames: controller.stream,
                    framebufferWidth: 200,
                    framebufferHeight: 200,
                    onScrollEvent:
                        ({
                          required int x,
                          required int y,
                          required double deltaX,
                          required double deltaY,
                          bool isContinuous = true,
                          int scrollPhase = AppleRfbScrollPhase.none,
                          int baseButtons = 0,
                        }) {
                          scrollEvents.add((
                            x: x,
                            y: y,
                            deltaX: deltaX,
                            deltaY: deltaY,
                            isContinuous: isContinuous,
                            scrollPhase: scrollPhase,
                            baseButtons: baseButtons,
                          ));
                        },
                  ),
                ),
              ),
            ),
          ),
        );

        final viewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        final transformController = viewer.transformationController!;

        // 1. Mouse wheel scroll: Flutter scrollDelta.dy = +60 (scroll down) -> cgDeltaY = -60.
        tester.binding.handlePointerEvent(
          const PointerScrollEvent(
            position: Offset(80, 70),
            scrollDelta: Offset(10, 60),
          ),
        );
        await tester.pump();
        expect(scrollEvents, hasLength(1));
        expect(scrollEvents.single.x, 80);
        expect(scrollEvents.single.y, 70);
        expect(scrollEvents.single.deltaX, -10.0);
        expect(scrollEvents.single.deltaY, -60.0);
        expect(scrollEvents.single.isContinuous, isFalse);
        expect(scrollEvents.single.scrollPhase, AppleRfbScrollPhase.none);
        expect(transformController.value, Matrix4.identity());

        // 2. Hardware trackpad two-finger pan-zoom scroll (macOS / iPadOS trackpad).
        scrollEvents.clear();
        tester.binding.handlePointerEvent(
          const PointerPanZoomStartEvent(
            pointer: 9,
            position: Offset(100, 120),
          ),
        );
        tester.binding.handlePointerEvent(
          const PointerPanZoomUpdateEvent(
            pointer: 9,
            position: Offset(100, 120),
            pan: Offset(6, -24),
            panDelta: Offset(6, -24),
          ),
        );
        tester.binding.handlePointerEvent(
          const PointerPanZoomEndEvent(pointer: 9, position: Offset(100, 120)),
        );
        await tester.pump();

        expect(scrollEvents, hasLength(3));
        expect(scrollEvents[0].scrollPhase, AppleRfbScrollPhase.began);
        expect(scrollEvents[1].scrollPhase, AppleRfbScrollPhase.changed);
        expect(scrollEvents[1].deltaX, 6.0);
        expect(scrollEvents[1].deltaY, -24.0);
        expect(scrollEvents[1].isContinuous, isTrue);
        expect(scrollEvents[2].scrollPhase, AppleRfbScrollPhase.ended);
        expect(transformController.value, Matrix4.identity());
      },
    );

    testWidgets(
      'touch trackpad mode supports two-finger drag scrolling via onScrollEvent',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);
        final scrollEvents =
            <({double deltaX, double deltaY, int scrollPhase})>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: VncViewerCanvas(
                    frames: controller.stream,
                    framebufferWidth: 200,
                    framebufferHeight: 200,
                    touchMode: VncTouchMode.trackpad,
                    onScrollEvent:
                        ({
                          required int x,
                          required int y,
                          required double deltaX,
                          required double deltaY,
                          bool isContinuous = true,
                          int scrollPhase = AppleRfbScrollPhase.none,
                          int baseButtons = 0,
                        }) {
                          scrollEvents.add((
                            deltaX: deltaX,
                            deltaY: deltaY,
                            scrollPhase: scrollPhase,
                          ));
                        },
                  ),
                ),
              ),
            ),
          ),
        );

        final finger1 = await tester.startGesture(
          const Offset(80, 100),
          pointer: 1,
        );
        final finger2 = await tester.startGesture(
          const Offset(120, 100),
          pointer: 2,
        );
        await finger1.moveBy(const Offset(0, -30));
        await finger2.moveBy(const Offset(0, -30));
        await finger1.up();
        await finger2.up();
        await tester.pump();

        expect(scrollEvents.first.scrollPhase, AppleRfbScrollPhase.began);
        expect(scrollEvents.last.scrollPhase, AppleRfbScrollPhase.ended);
        final totalDy = scrollEvents.fold<double>(
          0,
          (sum, e) => sum + e.deltaY,
        );
        expect(totalDy, closeTo(-30.0, 0.01));
      },
    );

    testWidgets('held hardware keys release on blur and on dispose', (
      tester,
    ) async {
      final controller = StreamController<VncFrameData>.broadcast();
      final focusNode = FocusNode();
      final keyEvents = <(int, bool)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 200,
              child: VncViewerCanvas(
                frames: controller.stream,
                framebufferWidth: 200,
                framebufferHeight: 200,
                focusNode: focusNode,
                onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
              ),
            ),
          ),
        ),
      );

      // Hold Shift then unfocus -> Shift must be released on blur.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(keyEvents, [(X11Keysym.shiftL, true)]);

      focusNode.unfocus();
      await tester.pump();
      expect(keyEvents, [(X11Keysym.shiftL, true), (X11Keysym.shiftL, false)]);

      // Refocus, hold Control, then dispose -> Control must be released on dispose.
      keyEvents.clear();
      focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(keyEvents, [(X11Keysym.controlL, true)]);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(keyEvents, [
        (X11Keysym.controlL, true),
        (X11Keysym.controlL, false),
      ]);

      // Release simulated keyboard state cleanly for subsequent tests.
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      focusNode.dispose();
      await controller.close();
    });

    testWidgets(
      'didUpdateWidget handles stream swap, cursor clear, viewOnly release, and touchMode switch',
      (tester) async {
        final stream1 = StreamController<VncFrameData>.broadcast();
        final stream2 = StreamController<VncFrameData>.broadcast();
        final pointerEvents = <(int, int, int)>[];
        final keyEvents = <(int, bool)>[];

        Widget buildCanvas({
          required Stream<VncFrameData> frames,
          VncCursorData? cursor,
          bool viewOnly = false,
          VncTouchMode touchMode = VncTouchMode.trackpad,
        }) {
          return MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: VncViewerCanvas(
                    frames: frames,
                    framebufferWidth: 200,
                    framebufferHeight: 200,
                    cursor: cursor,
                    viewOnly: viewOnly,
                    touchMode: touchMode,
                    onPointerEvent: (x, y, mask) =>
                        pointerEvents.add((x, y, mask)),
                    onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
                  ),
                ),
              ),
            ),
          );
        }

        final cursor = VncCursorData(
          width: 2,
          height: 2,
          hotspotX: 0,
          hotspotY: 0,
          rgbaPixels: Uint8List(16)..fillRange(0, 16, 255),
        );

        await tester.pumpWidget(
          buildCanvas(frames: stream1.stream, cursor: cursor),
        );
        await tester.runAsync(() async {
          stream1.add(_makeSolidFrame(5, 4, 4, 255, 0, 0));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        // Swap to stream2 and clear cursor.
        await tester.pumpWidget(
          buildCanvas(frames: stream2.stream, cursor: null),
        );
        await tester.runAsync(() async {
          stream2.add(_makeSolidFrame(1, 4, 4, 0, 0, 255));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        // Start a trackpad gesture, then switch touchMode to direct mid-gesture.
        final gesture = await tester.startGesture(const Offset(50, 50));
        await tester.pumpWidget(
          buildCanvas(frames: stream2.stream, touchMode: VncTouchMode.direct),
        );
        await gesture.up();
        await tester.pump();
        expect(pointerEvents, isEmpty);

        // Press mouse button + hardware key, then switch viewOnly -> true.
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await mouse.down(const Offset(30, 40));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(pointerEvents, [(30, 40, 1)]);
        expect(keyEvents, [(X11Keysym.altL, true)]);

        await tester.pumpWidget(
          buildCanvas(
            frames: stream2.stream,
            touchMode: VncTouchMode.direct,
            viewOnly: true,
          ),
        );
        await tester.pump();

        expect(pointerEvents, [(30, 40, 1), (30, 40, 0)]);
        expect(keyEvents, [(X11Keysym.altL, true), (X11Keysym.altL, false)]);

        await mouse.up();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await stream1.close();
        await stream2.close();
      },
    );

    testWidgets(
      'crops activeRegion and translates tap coordinates into remote display offsets',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        final pointerEvents = <(int, int, int)>[];

        const display2 = VncScreenInfo(
          id: 2,
          x: 1920,
          y: 0,
          width: 1920,
          height: 1080,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 640,
                  height: 360,
                  child: VncViewerCanvas(
                    frames: controller.stream,
                    framebufferWidth: 3840,
                    framebufferHeight: 1080,
                    activeRegion: display2,
                    onPointerEvent: (x, y, mask) =>
                        pointerEvents.add((x, y, mask)),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.runAsync(() async {
          controller.add(_makeSolidFrame(1, 3840, 1080, 10, 20, 30));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        // Tap center of canvas -> should map to center of Display 2 (2880, 540), NOT (1920, 540).
        await tester.tap(find.byType(VncViewerCanvas));
        await tester.pump();

        expect(pointerEvents, hasLength(2));
        expect(pointerEvents[0].$1, closeTo(2880, 2));
        expect(pointerEvents[0].$2, closeTo(540, 2));
        expect(pointerEvents[0].$3, 1);
        expect(pointerEvents[1].$1, closeTo(2880, 2));
        expect(pointerEvents[1].$2, closeTo(540, 2));
        expect(pointerEvents[1].$3, 0);

        await controller.close();
      },
    );

    testWidgets(
      'holds ACK until image conversion finishes, recovers from conversion errors and invalid frames, and bounds pending/active conversions',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);

        final decodeQueue =
            <({VncFrameData frame, Completer<ui.Image> completer})>[];
        final consumed =
            <({VncFrameToken token, VncFrameConsumptionOutcome outcome})>[];
        final paintNewImageFlags = <bool>[];
        final metrics = <VncUiFrameMetric>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 200,
                child: VncViewerCanvas(
                  frames: controller.stream,
                  framebufferWidth: 4,
                  framebufferHeight: 4,
                  sessionGeneration: 1,
                  surfaceEpoch: 1,
                  imageDecoder: (frame) {
                    final c = Completer<ui.Image>();
                    decodeQueue.add((frame: frame, completer: c));
                    return c.future;
                  },
                  onFrameConsumed: (token, outcome) =>
                      consumed.add((token: token, outcome: outcome)),
                  onUiFrameMetric: metrics.add,
                  onPaintCommitted: paintNewImageFlags.add,
                ),
              ),
            ),
          ),
        );

        final f1 = _makeSolidFrame(
          1,
          4,
          4,
          10,
          20,
          30,
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: 1,
        );
        final f2 = _makeSolidFrame(
          2,
          4,
          4,
          40,
          50,
          60,
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: 1,
        );
        final f3 = _makeSolidFrame(
          3,
          4,
          4,
          70,
          80,
          90,
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: 1,
        );

        // Stream delivery alone must NOT acknowledge f1 while conversion is in flight.
        controller.add(f1);
        await tester.pump();
        expect(decodeQueue, hasLength(1));
        expect(consumed, isEmpty);

        // Slow consumer: f2 becomes pending; f3 replaces f2 (terminating f2 as discarded).
        controller.add(f2);
        controller.add(f3);
        await tester.pump();
        expect(decodeQueue, hasLength(1));
        expect(consumed, hasLength(1));
        expect(consumed.single.token, f2.token);
        expect(consumed.single.outcome, VncFrameConsumptionOutcome.discarded);

        // Fail f1 conversion -> emits failed ACK and automatically starts pending f3!
        decodeQueue[0].completer.completeError(StateError('codec failure'));
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pump();
        expect(consumed, hasLength(2));
        expect(consumed[1].token, f1.token);
        expect(consumed[1].outcome, VncFrameConsumptionOutcome.failed);
        expect(decodeQueue, hasLength(2));
        expect(decodeQueue[1].frame.frameId, 3);

        // Succeed f3 conversion -> emits accepted ACK and paints unique remote image once.
        final img3 = await tester.runAsync(() => _createTestImage(4, 4));
        decodeQueue[1].completer.complete(img3!);
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pump();
        expect(consumed, hasLength(3));
        expect(consumed[2].token, f3.token);
        expect(consumed[2].outcome, VncFrameConsumptionOutcome.accepted);
        expect(paintNewImageFlags.where((isNew) => isNew), hasLength(1));

        // Repainting the same image (e.g. rebuild) does not increment unique remote image paints.
        final prevUnique = paintNewImageFlags.where((v) => v).length;
        await tester.pump();
        expect(paintNewImageFlags.where((v) => v).length, prevUnique);

        // Invalid short buffer & mismatched dimensions terminate immediately with ACK.
        final badShort = VncFrameData(
          frameId: 4,
          width: 4,
          height: 4,
          rgbaPixels: Uint8List(4),
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: 1,
        );
        final badSize = _makeSolidFrame(
          5,
          8,
          8,
          1,
          2,
          3,
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: 1,
        );
        controller.add(badShort);
        controller.add(badSize);
        await tester.pump();

        expect(consumed, hasLength(5));
        expect(consumed[3].token, badShort.token);
        expect(consumed[3].outcome, VncFrameConsumptionOutcome.failed);
        expect(consumed[4].token, badSize.token);
        expect(consumed[4].outcome, VncFrameConsumptionOutcome.discarded);
        expect(metrics.every((m) => m.activeConversions <= 1), isTrue);
      },
    );

    testWidgets(
      'deduplicates initialFrame against stream delivery and never ACKs cached initialFrame replay',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);

        var decodeCalls = 0;
        final consumed =
            <({VncFrameToken token, VncFrameConsumptionOutcome outcome})>[];
        final frame1 = _makeSolidFrame(
          1,
          4,
          4,
          10,
          20,
          30,
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: 1,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 200,
                child: VncViewerCanvas(
                  frames: controller.stream,
                  initialFrame: frame1,
                  framebufferWidth: 4,
                  framebufferHeight: 4,
                  sessionGeneration: 1,
                  surfaceEpoch: 1,
                  imageDecoder: (frame) {
                    decodeCalls++;
                    return _createTestImage(frame.width, frame.height);
                  },
                  onFrameConsumed: (token, outcome) =>
                      consumed.add((token: token, outcome: outcome)),
                ),
              ),
            ),
          ),
        );

        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        // initialFrame decoded once and emitted ZERO ACKs.
        expect(decodeCalls, 1);
        expect(consumed, isEmpty);

        // Same frame arriving on live stream is NOT decoded a second time,
        // and its live token is finalized once.
        controller.add(frame1);
        await tester.pump();
        expect(decodeCalls, 1);
        expect(consumed, hasLength(1));
        expect(consumed.single.token, frame1.token);
      },
    );

    testWidgets(
      'handles same-size display switch (surfaceEpoch), reconnect on same stream (sessionGeneration), dispose mid-decode, and background/hidden pause-resume',
      (tester) async {
        final sharedStream = StreamController<VncFrameData>.broadcast();
        addTearDown(sharedStream.close);

        final decodeQueue =
            <({VncFrameData frame, Completer<ui.Image> completer})>[];
        final consumerStates = <VncFrameConsumerState>[];
        final consumed =
            <({VncFrameToken token, VncFrameConsumptionOutcome outcome})>[];

        Widget build({
          required int sessionGeneration,
          required int surfaceEpoch,
          bool tickerEnabled = true,
        }) {
          return MaterialApp(
            home: Scaffold(
              body: TickerMode(
                enabled: tickerEnabled,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: VncViewerCanvas(
                    frames: sharedStream.stream,
                    framebufferWidth: 4,
                    framebufferHeight: 4,
                    sessionGeneration: sessionGeneration,
                    surfaceEpoch: surfaceEpoch,
                    imageDecoder: (frame) {
                      final c = Completer<ui.Image>();
                      decodeQueue.add((frame: frame, completer: c));
                      return c.future;
                    },
                    onConsumerStateChanged: consumerStates.add,
                    onFrameConsumed: (token, outcome) =>
                        consumed.add((token: token, outcome: outcome)),
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(build(sessionGeneration: 1, surfaceEpoch: 1));
        expect(consumerStates.last.active, isTrue);

        // Start converting epoch-1 frame.
        final epoch1Frame = _makeSolidFrame(
          1,
          4,
          4,
          1,
          2,
          3,
          sessionGeneration: 1,
          surfaceEpoch: 1,
          consumerId: consumerStates.last.consumerId,
        );
        sharedStream.add(epoch1Frame);
        await tester.pump();
        expect(decodeQueue, hasLength(1));
        expect(consumed, isEmpty);

        // Same-size 4x4 display switch increments surfaceEpoch -> 2 while
        // epoch-1 conversion is still running. Must NOT prematurely ACK!
        await tester.pumpWidget(build(sessionGeneration: 1, surfaceEpoch: 2));
        expect(consumed, isEmpty);

        // Physical conversion of epoch-1 finishes -> discarded & retired cleanly.
        final staleImg = await tester.runAsync(() => _createTestImage(4, 4));
        decodeQueue[0].completer.complete(staleImg!);
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pump();
        expect(consumed, hasLength(1));
        expect(consumed.single.token, epoch1Frame.token);
        expect(consumed.single.outcome, VncFrameConsumptionOutcome.discarded);

        // Reconnect on the SAME broadcast stream increments sessionGeneration -> 2.
        await tester.pumpWidget(build(sessionGeneration: 2, surfaceEpoch: 1));
        expect(consumerStates.last.active, isTrue);
        expect(consumerStates.last.needsInitialFrame, isTrue);

        // Frame with lower frameId (1) on session 2 is accepted cleanly.
        final session2Frame = _makeSolidFrame(
          1,
          4,
          4,
          9,
          8,
          7,
          sessionGeneration: 2,
          surfaceEpoch: 1,
          consumerId: consumerStates.last.consumerId,
        );
        sharedStream.add(session2Frame);
        await tester.pump();
        final s2Img = await tester.runAsync(() => _createTestImage(4, 4));
        decodeQueue[1].completer.complete(s2Img!);
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pump();
        expect(consumed.last.token, session2Frame.token);
        expect(consumed.last.outcome, VncFrameConsumptionOutcome.accepted);

        // Hide via TickerMode(enabled: false) -> consumer becomes inactive.
        await tester.pumpWidget(
          build(sessionGeneration: 2, surfaceEpoch: 1, tickerEnabled: false),
        );
        expect(consumerStates.last.active, isFalse);

        // Resume via TickerMode(enabled: true) -> consumer becomes active again.
        await tester.pumpWidget(
          build(sessionGeneration: 2, surfaceEpoch: 1, tickerEnabled: true),
        );
        expect(consumerStates.last.active, isTrue);

        // AppLifecycleState.paused -> inactive; resumed -> active.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(consumerStates.last.active, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(consumerStates.last.active, isTrue);

        // Start a conversion and dispose the widget mid-conversion:
        // ACK must NOT fire prematurely on dispose, and MUST fire as discarded
        // once the conversion Future completes!
        final midDisposeFrame = _makeSolidFrame(
          2,
          4,
          4,
          5,
          5,
          5,
          sessionGeneration: 2,
          surfaceEpoch: 1,
          consumerId: consumerStates.last.consumerId,
        );
        sharedStream.add(midDisposeFrame);
        await tester.pump();
        final consumedCountBeforeDispose = consumed.length;

        await tester.pumpWidget(const SizedBox.shrink());
        expect(consumerStates.last.active, isFalse);
        expect(consumed, hasLength(consumedCountBeforeDispose));

        final disposedImg = await tester.runAsync(() => _createTestImage(4, 4));
        decodeQueue.last.completer.complete(disposedImg!);
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        expect(consumed, hasLength(consumedCountBeforeDispose + 1));
        expect(consumed.last.token, midDisposeFrame.token);
        expect(consumed.last.outcome, VncFrameConsumptionOutcome.discarded);
      },
    );
  });

  group('VncShortcutBar', () {
    testWidgets(
      'toggling Command + tapping Tab sends superL down, tab down/up, superL up',
      (tester) async {
        final keyEvents = <(int, bool)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VncShortcutBar(
                onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
              ),
            ),
          ),
        );

        await tester.tap(find.text('⌘'));
        await tester.pump();
        await tester.tap(find.text('Tab'));
        await tester.pump();

        expect(keyEvents, [
          (X11Keysym.superL, true),
          (X11Keysym.tab, true),
          (X11Keysym.tab, false),
          (X11Keysym.superL, false),
        ]);
      },
    );

    testWidgets('Ctrl+Alt+Del sends all 3 keys down then up', (tester) async {
      final keyEvents = <(int, bool)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VncShortcutBar(
              onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ctrl+Alt+Del'));
      await tester.pump();

      expect(keyEvents, [
        (X11Keysym.controlL, true),
        (X11Keysym.altL, true),
        (X11Keysym.delete, true),
        (X11Keysym.delete, false),
        (X11Keysym.altL, false),
        (X11Keysym.controlL, false),
      ]);
    });

    testWidgets('releases active sticky modifiers on dispose', (tester) async {
      final keyEvents = <(int, bool)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VncShortcutBar(
              onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
            ),
          ),
        ),
      );

      await tester.tap(find.text('⌃'));
      await tester.pump();
      expect(keyEvents, [(X11Keysym.controlL, true)]);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(keyEvents, [
        (X11Keysym.controlL, true),
        (X11Keysym.controlL, false),
      ]);
    });

    testWidgets('soft keyboard input sends characters, backspace, and enter', (
      tester,
    ) async {
      final keyEvents = <(int, bool)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VncShortcutBar(
              onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pump();

      expect(find.byType(TextField), findsOneWidget);

      // Type 'a' (keeps sentinel '\u200B' + 'a')
      await tester.enterText(find.byType(TextField), '\u200Ba');
      await tester.pump();
      expect(keyEvents, [
        ('a'.codeUnitAt(0), true),
        ('a'.codeUnitAt(0), false),
      ]);

      // Clear text to simulate backspace deleting the sentinel
      keyEvents.clear();
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(keyEvents, [
        (X11Keysym.backSpace, true),
        (X11Keysym.backSpace, false),
      ]);

      // Submit sends Return
      keyEvents.clear();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(keyEvents, [
        (X11Keysym.returnKey, true),
        (X11Keysym.returnKey, false),
      ]);
    });

    testWidgets(
      'switching enabled to false releases active modifiers and closes soft keyboard',
      (tester) async {
        final keyEvents = <(int, bool)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VncShortcutBar(
                enabled: true,
                onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
              ),
            ),
          ),
        );

        await tester.tap(find.text('⌘'));
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await tester.pump();
        expect(keyEvents, [(X11Keysym.superL, true)]);
        expect(find.byType(TextField), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VncShortcutBar(
                enabled: false,
                onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(keyEvents, [
          (X11Keysym.superL, true),
          (X11Keysym.superL, false),
        ]);
        expect(find.byType(TextField), findsNothing);
      },
    );

    testWidgets(
      'tapping shortcut chips does not steal focus from VncViewerCanvas and closing soft keyboard invokes onTextInputClosed',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);
        final canvasFocusNode = FocusNode(debugLabel: 'TestCanvas');
        addTearDown(canvasFocusNode.dispose);
        final keyEvents = <(int, bool)>[];
        var closedCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: VncViewerCanvas(
                      focusNode: canvasFocusNode,
                      frames: controller.stream,
                      framebufferWidth: 100,
                      framebufferHeight: 100,
                      onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
                    ),
                  ),
                  VncShortcutBar(
                    onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
                    onTextInputClosed: () {
                      closedCalls++;
                      canvasFocusNode.requestFocus();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(canvasFocusNode.hasFocus, isTrue);

        // Tapping a modifier chip must not steal focus from the canvas.
        await tester.tap(find.text('⌘'));
        await tester.pump();
        expect(canvasFocusNode.hasFocus, isTrue);

        // Hardware keystrokes still reach VncViewerCanvas immediately.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyC, character: 'c');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyC);
        await tester.pump();
        expect(keyEvents, [
          (X11Keysym.superL, true),
          ('c'.codeUnitAt(0), true),
          ('c'.codeUnitAt(0), false),
        ]);

        // Opening and closing soft keyboard restores focus via onTextInputClosed.
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await tester.pump();
        expect(find.byType(TextField), findsOneWidget);

        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        expect(closedCalls, 1);
        expect(canvasFocusNode.hasFocus, isTrue);
      },
    );

    testWidgets(
      'showAppleShortcuts renders Launchpad, Mission Control, and Show Desktop chips sending single down:true vendor keysyms without stealing focus',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);
        final canvasFocusNode = FocusNode(debugLabel: 'TestCanvasApple');
        addTearDown(canvasFocusNode.dispose);
        final keyEvents = <(int, bool)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: VncViewerCanvas(
                      focusNode: canvasFocusNode,
                      frames: controller.stream,
                      framebufferWidth: 100,
                      framebufferHeight: 100,
                      onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
                    ),
                  ),
                  VncShortcutBar(
                    showAppleShortcuts: true,
                    onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(canvasFocusNode.hasFocus, isTrue);
        expect(find.byTooltip('Launchpad'), findsOneWidget);
        expect(find.byTooltip('Mission Control'), findsOneWidget);
        expect(find.byTooltip('Show Desktop'), findsOneWidget);

        // Latch ⌘ then tap Launchpad -> releases ⌘ first and sends single down:true.
        await tester.tap(find.text('⌘'));
        await tester.tap(find.byTooltip('Launchpad'));
        await tester.tap(find.byTooltip('Mission Control'));
        await tester.tap(find.byTooltip('Show Desktop'));
        await tester.pump();

        expect(keyEvents, [
          (X11Keysym.superL, true),
          (X11Keysym.superL, false),
          (AppleRfbKeysym.launchpad, true),
          (AppleRfbKeysym.missionControl, true),
          (AppleRfbKeysym.showDesktop, true),
        ]);
        expect(canvasFocusNode.hasFocus, isTrue);

        // When showAppleShortcuts is false, Apple chips are hidden.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VncShortcutBar(
                showAppleShortcuts: false,
                onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byTooltip('Launchpad'), findsNothing);
        expect(find.byTooltip('Mission Control'), findsNothing);
        expect(find.byTooltip('Show Desktop'), findsNothing);
      },
    );

    testWidgets(
      'VncAppleShortcutsPill triggers all three macOS actions in order and respects enabled',
      (tester) async {
        final triggered = <VncAppleShortcutAction>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VncAppleShortcutsPill(onTrigger: triggered.add),
            ),
          ),
        );

        await tester.tap(find.byTooltip('Launchpad'));
        await tester.tap(find.byTooltip('Mission Control'));
        await tester.tap(find.byTooltip('Show Desktop'));
        await tester.pump();

        expect(triggered, [
          VncAppleShortcutAction.launchpad,
          VncAppleShortcutAction.missionControl,
          VncAppleShortcutAction.showDesktop,
        ]);

        // Disabled pill ignores taps.
        triggered.clear();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VncAppleShortcutsPill(
                enabled: false,
                onTrigger: triggered.add,
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Launchpad'));
        await tester.pump();
        expect(triggered, isEmpty);
      },
    );

    testWidgets(
      'autoOpenTextInput immediately shows and focuses TextField, notifies visibility, re-focuses if blurred, and honors softKeyboardRequestId',
      (tester) async {
        final keyEvents = <(int, bool)>[];
        final visibilityLog = <bool>[];
        var requestId = 0;

        Widget buildBar() => MaterialApp(
          home: Scaffold(
            body: VncShortcutBar(
              autoOpenTextInput: true,
              softKeyboardRequestId: requestId,
              onTextInputVisibilityChanged: visibilityLog.add,
              onKeyEvent: (ks, down) => keyEvents.add((ks, down)),
            ),
          ),
        );

        await tester.pumpWidget(buildBar());
        await tester.pump();

        expect(find.byType(TextField), findsOneWidget);
        expect(visibilityLog, [true]);
        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.focusNode!.hasFocus, isTrue);

        // Simulate system dismissing keyboard (unfocusing) while bar stays open.
        textField.focusNode!.unfocus();
        await tester.pump();
        expect(textField.focusNode!.hasFocus, isFalse);

        // Tapping the pinned keyboard chip re-focuses instead of closing the bar.
        await tester.tap(find.byIcon(Icons.keyboard_hide_outlined));
        await tester.pump();
        expect(find.byType(TextField), findsOneWidget);
        expect(textField.focusNode!.hasFocus, isTrue);

        // Closing via the close button hides the TextField and notifies false.
        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        expect(find.byType(TextField), findsNothing);
        expect(visibilityLog.last, isFalse);

        // Incrementing softKeyboardRequestId re-opens and focuses TextField.
        requestId++;
        await tester.pumpWidget(buildBar());
        await tester.pump();
        expect(find.byType(TextField), findsOneWidget);
        expect(visibilityLog.last, isTrue);
        final reopened = tester.widget<TextField>(find.byType(TextField));
        expect(reopened.focusNode!.hasFocus, isTrue);
      },
    );

    testWidgets(
      'VncViewerCanvas preserves soft-keyboard focus when requestFocusOnTouch is false and triggers onThreeFingerTap cleanly',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);
        final canvasFocusNode = FocusNode(debugLabel: 'CanvasTouchFocus');
        addTearDown(canvasFocusNode.dispose);
        final inputFocusNode = FocusNode(debugLabel: 'SoftKeyboardFocus');
        addTearDown(inputFocusNode.dispose);
        final pointerEvents = <(int, int, int)>[];
        var threeFingerTaps = 0;

        Widget build({required VncTouchMode touchMode}) => MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: VncViewerCanvas(
                    focusNode: canvasFocusNode,
                    frames: controller.stream,
                    framebufferWidth: 200,
                    framebufferHeight: 200,
                    touchMode: touchMode,
                    requestFocusOnTouch: false,
                    onThreeFingerTap: () => threeFingerTaps++,
                    onPointerEvent: (x, y, mask) =>
                        pointerEvents.add((x, y, mask)),
                  ),
                ),
                TextField(focusNode: inputFocusNode),
              ],
            ),
          ),
        );

        await tester.pumpWidget(build(touchMode: VncTouchMode.direct));
        inputFocusNode.requestFocus();
        await tester.pump();
        expect(inputFocusNode.hasFocus, isTrue);
        expect(canvasFocusNode.hasFocus, isFalse);

        // Touch tap on canvas sends remote click WITHOUT stealing focus from TextField.
        await tester.tap(find.byType(VncViewerCanvas));
        await tester.pump();
        expect(pointerEvents, isNotEmpty);
        expect(inputFocusNode.hasFocus, isTrue);
        expect(canvasFocusNode.hasFocus, isFalse);

        // 3-finger touch tap in direct mode invokes onThreeFingerTap.
        final d1 = await tester.startGesture(
          const Offset(60, 60),
          pointer: 101,
        );
        final d2 = await tester.startGesture(
          const Offset(90, 60),
          pointer: 102,
        );
        final d3 = await tester.startGesture(
          const Offset(120, 60),
          pointer: 103,
        );
        await d1.up();
        await d2.up();
        await d3.up();
        await tester.pump();
        expect(threeFingerTaps, 1);

        // 3-finger touch tap in trackpad mode invokes onThreeFingerTap without right-click.
        pointerEvents.clear();
        await tester.pumpWidget(build(touchMode: VncTouchMode.trackpad));
        await tester.pump();
        final t1 = await tester.startGesture(
          const Offset(60, 80),
          pointer: 201,
        );
        final t2 = await tester.startGesture(
          const Offset(90, 80),
          pointer: 202,
        );
        final t3 = await tester.startGesture(
          const Offset(120, 80),
          pointer: 203,
        );
        await t1.up();
        await t2.up();
        await t3.up();
        await tester.pump();
        expect(threeFingerTaps, 2);
        expect(pointerEvents, isEmpty);
      },
    );

    testWidgets(
      'two-finger parallel drag scrolls without zooming InteractiveViewer in both direct and trackpad modes, while pinch-spread zooms without scrolling',
      (tester) async {
        final controller = StreamController<VncFrameData>.broadcast();
        addTearDown(controller.close);
        final pointerEvents = <(int, int, int)>[];
        final scrollEvents =
            <({int x, int y, double deltaX, double deltaY, int scrollPhase})>[];

        Widget build({required VncTouchMode touchMode}) => MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 240,
                height: 240,
                child: VncViewerCanvas(
                  frames: controller.stream,
                  framebufferWidth: 240,
                  framebufferHeight: 240,
                  touchMode: touchMode,
                  onPointerEvent: (x, y, mask) =>
                      pointerEvents.add((x, y, mask)),
                  onScrollEvent:
                      ({
                        required int x,
                        required int y,
                        required double deltaX,
                        required double deltaY,
                        bool isContinuous = true,
                        int scrollPhase = AppleRfbScrollPhase.none,
                        int baseButtons = 0,
                      }) {
                        scrollEvents.add((
                          x: x,
                          y: y,
                          deltaX: deltaX,
                          deltaY: deltaY,
                          scrollPhase: scrollPhase,
                        ));
                      },
                ),
              ),
            ),
          ),
        );

        // 1. Direct touch mode: 2-finger parallel drag scrolls under midpoint with ZERO zoom.
        await tester.pumpWidget(build(touchMode: VncTouchMode.direct));
        await tester.pump();
        final directViewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        final directTransform = directViewer.transformationController!;
        expect(directTransform.value, Matrix4.identity());

        final d1 = await tester.startGesture(
          const Offset(90, 140),
          pointer: 401,
        );
        final d2 = await tester.startGesture(
          const Offset(130, 140),
          pointer: 402,
        );
        // Slightly imperfect real-world finger spacing drift (±2px) while dragging up 40px.
        await d1.moveBy(const Offset(-1, -20));
        await d2.moveBy(const Offset(1, -20));
        await d1.moveBy(const Offset(-1, -20));
        await d2.moveBy(const Offset(1, -20));
        await d1.up();
        await d2.up();
        await tester.pump();

        expect(pointerEvents, contains((110, 140, 0)));
        expect(scrollEvents.first.scrollPhase, AppleRfbScrollPhase.began);
        expect(scrollEvents.first.x, 110);
        expect(scrollEvents.first.y, 140);
        expect(scrollEvents.last.scrollPhase, AppleRfbScrollPhase.ended);
        final directDy = scrollEvents.fold<double>(
          0,
          (sum, e) => sum + e.deltaY,
        );
        expect(directDy, closeTo(-40.0, 0.01));
        expect(directTransform.value.getMaxScaleOnAxis(), closeTo(1.0, 0.001));

        // 2. Direct touch mode: 2-finger pinch-spread zooms InteractiveViewer with ZERO scroll.
        scrollEvents.clear();
        pointerEvents.clear();
        final p1 = await tester.startGesture(
          const Offset(100, 120),
          pointer: 403,
        );
        final p2 = await tester.startGesture(
          const Offset(140, 120),
          pointer: 404,
        );
        await p1.moveBy(const Offset(-30, 0));
        await p2.moveBy(const Offset(30, 0));
        await p1.moveBy(const Offset(-30, 0));
        await p2.moveBy(const Offset(30, 0));
        await p1.up();
        await p2.up();
        await tester.pump();

        expect(scrollEvents, isEmpty);
        expect(directTransform.value.getMaxScaleOnAxis(), greaterThan(1.2));

        // 3. Trackpad mode: 2-finger parallel drag scrolls at virtual cursor with ZERO zoom change.
        directTransform.value = Matrix4.identity();
        await tester.pumpWidget(build(touchMode: VncTouchMode.trackpad));
        await tester.pump();
        scrollEvents.clear();
        pointerEvents.clear();

        final t1 = await tester.startGesture(
          const Offset(80, 150),
          pointer: 405,
        );
        final t2 = await tester.startGesture(
          const Offset(120, 150),
          pointer: 406,
        );
        await t1.moveBy(const Offset(-1, -18));
        await t2.moveBy(const Offset(1, -18));
        await t1.moveBy(const Offset(-1, -18));
        await t2.moveBy(const Offset(1, -18));
        await t1.up();
        await t2.moveBy(const Offset(12, -7));
        await t2.up();
        await tester.pump();

        expect(scrollEvents.first.scrollPhase, AppleRfbScrollPhase.began);
        expect(scrollEvents.last.scrollPhase, AppleRfbScrollPhase.ended);
        final trackpadDy = scrollEvents.fold<double>(
          0,
          (sum, e) => sum + e.deltaY,
        );
        expect(trackpadDy, closeTo(-36.0, 0.01));
        expect(directTransform.value.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
        // No click or cursor movement while the remaining finger lifts.
        expect(pointerEvents, isEmpty);
      },
    );
  });
}
