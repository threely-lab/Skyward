import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/page_large_title.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  final light = ColorScheme.fromSeed(seedColor: Colors.blue);
  final dark = ColorScheme.fromSeed(
    seedColor: Colors.blue,
    brightness: Brightness.dark,
  );

  group('springs', () {
    test('a bouncy spring overshoots and comes to rest on its target', () {
      final spring = GlassSpring();
      var peak = 0.0;
      var steps = 0;
      while (spring.step(1, GlassSprings.press, 1 / 60)) {
        peak = spring.x > peak ? spring.x : peak;
        steps++;
      }
      expect(peak, greaterThan(1));
      expect(spring.x, 1);
      expect(spring.v, 0);
      expect(steps, lessThan(120));
    });

    test('a critically damped spring never passes its target', () {
      final spring = GlassSpring();
      while (spring.step(1, GlassSprings.drag, 1 / 120)) {
        expect(spring.x, lessThanOrEqualTo(1));
      }
      expect(spring.x, 1);
    });

    test('small controls take GLOW_SMALL and a brief light GLOW_BRIEF', () {
      expect(GlassGlowTune.of(0).reach, GlassGlowTune.wide.reach);
      expect(GlassGlowTune.of(1).reach, GlassGlowTune.small.reach);
      expect(GlassGlowTune.of(0.5).reach, closeTo(1.175, 1e-9));
      expect(GlassGlowTune.of(0, brief: true).hold, 0.05);
    });

    test('a press lights a button until it fades after release', () {
      final state = GlassPressState();
      const size = Size(120, 44);
      state.press(const Offset(60, 22), size, button: true);
      for (var i = 0; i < 10; i++) {
        state.step(1 / 60, still: false);
      }
      expect(state.flash(size)!.strength, greaterThan(0));
      expect(state.shine(size, Colors.white)!.$3, greaterThan(0));
      state.release();
      var frames = 0;
      while (state.step(1 / 60, still: false)) {
        frames++;
      }
      expect(frames, greaterThan(0));
      expect(state.flash(size), isNull);
      expect(state.shine(size, Colors.white), isNull);
    });

    test('with reduced motion a press snaps', () {
      final state = GlassPressState()
        ..press(Offset.zero, const Size(44, 44), button: false);
      expect(state.step(1 / 60, still: true), isTrue);
      expect(state.light.x, 1);
      state.release();
      state.step(1 / 60, still: true);
      expect(state.isLit, isFalse);
    });
  });

  group('lens uniforms', () {
    test('lay out the shader\'s uniforms in its order', () {
      final frame = GlassLensFrame(
        size: const Size(200, 60),
        corners: null,
        style: LiquidGlassStyle.regular(light),
        devicePixelRatio: 2,
        global: const Offset(10, 20),
        viewport: const Size(400, 600),
      );
      final u = frame.uniforms;
      expect(u, hasLength(158));
      const unit = 60 / glassDesignHeight;
      expect(u[12], closeTo(unit * 2, 1e-6));
      expect(u[8], closeTo(100 / unit, 1e-3));
      expect(u[9], closeTo(30 / unit, 1e-3));
      expect(u[17], closeTo((30 - 0.5) / unit, 1e-3));
      expect(u[54], 1);
      expect(u[101], 1);
      expect(u[156], 800);
      expect(u[157], 1200);
      expect(frame.canvas.contains(Offset.zero), isTrue);
      expect(frame.canvas.bottom, greaterThan(60 + 10));
      expect(u[2], closeTo((10 - (-frame.canvas.left)) * 2, 1e-3));
      expect(frame.preBlur, 0);
    });

    test('tinted glass reads no backdrop, frosted glass blurs it first', () {
      final tinted = GlassLensFrame(
        size: const Size(44, 44),
        corners: BorderRadius.circular(8),
        style: LiquidGlassStyle.tinted(light, Colors.red),
      );
      expect(tinted.uniforms[54], 0);
      expect(tinted.uniforms[41], closeTo(Colors.red.r, 1e-6));

      final menu = GlassLensFrame(
        size: const Size(240, 300),
        corners: BorderRadius.circular(24),
        style: LiquidGlassStyle.menu(dark),
      );
      expect(menu.preBlur, 10.25);
      expect(menu.uniforms[100], 1);
      expect(menu.uniforms[48], closeTo(0.79, 1e-6));
    });

    test('standard quality drops the colour split and the mirror', () {
      final style = LiquidGlassStyle.regular(light);
      final ultra = GlassLensFrame(
        size: const Size(100, 40),
        corners: null,
        style: style,
      );
      final standard = GlassLensFrame(
        size: const Size(100, 40),
        corners: null,
        style: style,
        quality: LiquidGlassQuality.standard,
      );
      expect(ultra.uniforms[57], closeTo(0.12, 1e-6));
      expect(standard.uniforms[57], 0);
      expect(ultra.uniforms[85], greaterThan(0));
      expect(standard.uniforms[85], 0);
    });

    test('a glow and a press light land relative to the lens centre', () {
      final frame = GlassLensFrame(
        size: const Size(120, 120),
        corners: null,
        style: LiquidGlassStyle.regular(light),
        glow: const LiquidGlassGlow(
          center: Offset(60, 60),
          reach: 120,
          strength: 1,
        ),
        shine: (const Offset(12, 0), 90, 0.3),
      );
      expect(frame.uniforms[75], 0);
      expect(frame.uniforms[78], closeTo(3.55, 1e-6));
      expect(frame.uniforms[81], closeTo(12, 1e-6));
      expect(frame.uniforms[84], closeTo(0.3, 1e-6));
    });
  });

  group('merging and droplets', () {
    test('nears, droplets and a cookie reach their uniforms', () {
      final frame = GlassLensFrame(
        size: const Size(120, 60),
        corners: BorderRadius.circular(30),
        style: LiquidGlassStyle.regular(light),
        nears: const [
          LiquidGlassNear(
            rect: Rect.fromLTWH(124, 0, 60, 60),
            radius: 30,
            softness: 6,
            bridge: LiquidGlassBridge.over,
          ),
        ],
        drops: const [
          LiquidGlassDrop(center: Offset(-40, 30), radius: 18, softness: 15),
        ],
        cookie: const LiquidGlassCookie(lobes: 9, depth: 5),
        lightAim: 0,
        lightMix: 0.5,
      );
      final u = frame.uniforms;
      const unit = 60 / glassDesignHeight;
      expect(u[102], 1);
      expect(u[103], closeTo((154 - 60) / unit, 1e-3));
      expect(u[105], closeTo(30 / unit, 1e-3));
      expect(u[109], closeTo(6 / unit, 1e-3));
      expect(u[110], LiquidGlassBridge.over.index);
      expect(u[111], 0);
      expect(u[135], 1);
      expect(u[136], closeTo(-100 / unit, 1e-3));
      expect(u[138], closeTo(18 / unit, 1e-3));
      expect(u[152], 9);
      expect(u[153], closeTo(5 / unit, 1e-3));
      expect(u[10], closeTo(1, 1e-6));
      expect(u[36], closeTo(0.5, 1e-6));
      // The canvas holds the droplet and the neighbour.
      expect(frame.canvas.left, lessThanOrEqualTo(-58));
      expect(frame.canvas.right, greaterThanOrEqualTo(184));
      // uCenter moves with the canvas's left edge.
      expect(u[6], closeTo((60 - frame.canvas.left) / unit, 1e-3));
    });

    test('a frame written into a buffer allocates no other', () {
      final buffer = Float32List(158);
      final frame = GlassLensFrame(
        size: const Size(80, 40),
        corners: null,
        style: LiquidGlassStyle.regular(light),
        into: buffer,
      );
      expect(identical(frame.uniforms, buffer), isTrue);
      expect(buffer[102], 0);
      expect(buffer[135], 0);
      expect(buffer[153], 0);
      expect(buffer[156], 0);
      expect(buffer[157], 0);
    });

    test('cohesion is soft by the shorter glass, within its bounds', () {
      expect(GlassCohesion.softness(1), GlassCohesion.reachMin);
      expect(GlassCohesion.softness(4), closeTo(4.8, 1e-9));
      expect(GlassCohesion.softness(44), GlassCohesion.reachMax);
    });

    test("a popup's neck holds until it is a tenth open, then lets go", () {
      expect(GlassGooey.neck(0), 1);
      expect(GlassGooey.neck(GlassGooey.detachAt), 1);
      expect(GlassGooey.neck(0.2), inExclusiveRange(0, 1));
      expect(GlassGooey.neck(0.5), 0);
    });

    test('a trailing droplet falls behind and melts back in', () {
      final trail = GlassTrail();
      var gap = 0.0;
      for (var i = 0; i < 12; i++) {
        trail.step(1, 1 / 60, still: false);
        gap = 1 - trail.at;
      }
      expect(gap, greaterThan(0.2));
      var frames = 0;
      while (trail.step(1, 1 / 60, still: false)) {
        frames++;
      }
      expect(trail.at, 1);
      expect(frames, lessThan(600));
      expect(trail.step(0, 1 / 60, still: true), isFalse);
      expect(trail.at, 0);
    });
  });

  group('touch', () {
    test('rubberBand follows a short pull and never reaches its limit', () {
      expect(glassRubberBand(0, 10), 0);
      expect(glassRubberBand(1, 10), closeTo(0.5213, 1e-3));
      expect(glassRubberBand(-1000, 10), greaterThan(-10));
      expect(glassRubberBand(5, 0), 0);
    });

    test('the light follows a held finger and eases back when let go', () {
      final light = GlassTouchLight();
      const size = Size(100, 40);
      light.down(const Offset(10, 20), size);
      light.move(const Offset(90, 20));
      for (var i = 0; i < 30; i++) {
        light.step(1 / 60, still: false);
      }
      expect(light.point.dx, greaterThan(80));
      expect(light.mix, greaterThan(0.9));
      expect(light.aim, closeTo(0, 1e-9));
      light.up();
      while (light.step(1 / 60, still: false)) {}
      expect(light.point, const Offset(50, 20));
      expect(light.mix, 0);
      expect(light.aim, -math.pi / 2);
    });

    test('a small glass is pulled, stretches along and swings back', () {
      final pull = GlassPullState();
      const size = Size(44, 44);
      const rest = Offset(100, 100);
      pull.down(rest, rest, size);
      pull.move(const Offset(160, 100));
      for (var i = 0; i < 30; i++) {
        pull.step(1 / 60, rest, size, still: false);
      }
      expect(pull.offset.dx, greaterThan(5));
      expect(
        pull.offset.dx,
        lessThan(GlassPull.smallReach + GlassPull.smallReachPerPx * 44),
      );
      expect(pull.sx, greaterThan(1));
      expect(pull.sy, lessThan(1));
      pull.up();
      var overshot = false;
      while (pull.step(1 / 60, rest, size, still: false)) {
        overshot = overshot || pull.offset.dx < 0;
      }
      expect(overshot, isTrue);
      expect(pull.moved, isFalse);
    });

    test('with reduced motion nothing is pulled', () {
      final pull = GlassPullState()
        ..down(Offset.zero, Offset.zero, const Size(44, 44))
        ..move(const Offset(50, 0));
      expect(
        pull.step(1 / 60, Offset.zero, const Size(44, 44), still: true),
        isFalse,
      );
      expect(pull.moved, isFalse);
    });
  });

  group('styles', () {
    test('lerp keeps its ends and scale fades the glass in', () {
      final a = LiquidGlassStyle.regular(light);
      final b = LiquidGlassStyle.menu(light);
      expect(LiquidGlassStyle.lerp(a, b, 0), a);
      expect(LiquidGlassStyle.lerp(a, b, 1), b);
      expect(LiquidGlassStyle.lerp(a, b, 0.5).blur, closeTo(5.125, 1e-9));
      expect(b.scale(0).tint, 0);
      expect(b.scale(0).blur, 0);
      expect(LiquidGlassStyle.card(light).tint, 0.3);
      expect(LiquidGlassStyle.card(light).blur, 1.5);
      expect(LiquidGlassStyle.card(dark).tint, 0.4);
      expect(LiquidGlassStyle.input(light).blur, 3.5);
      expect(LiquidGlassStyle.pill(light).bend, LiquidGlassBend.radial);
      expect(LiquidGlassStyle.pill(light).tint, 0.28);
      expect(LiquidGlassStyle.pill(light).blur, 1.5);
      expect(LiquidGlassStyle.lens(light).tint, 0);
      expect(LiquidGlassRim.menu(dark).scale(0.5).side, closeTo(0.085, 1e-9));
    });

    test('snapshots run without panes and restore them after', () {
      expect(LiquidGlass.withoutPanes(() => 7), 7);
      expect(
        () => LiquidGlass.withoutPanes<void>(() => throw StateError('x')),
        throwsStateError,
      );
    });
  });

  group('controls', () {
    test('a resting thumb is frosted and a pressed one a clear lens', () {
      const o = GlassControlOptics.slider;
      final rest = GlassControlLens.pressed(
        0,
        const Size(132, 68),
        const Size(245, 120),
        1,
        o,
      );
      final held = GlassControlLens.pressed(
        1,
        const Size(132, 68),
        const Size(245, 120),
        1,
        o,
      );
      expect(rest.frost, 1);
      expect(rest.hx, 66);
      expect(held.frost, 0);
      expect(held.hx, 122.5);
      expect(held.refract, closeTo(37, 1e-9));
      final u = held.uniforms(
        canvas: const Size(400, 300),
        unit: 0.4,
        devicePixelRatio: 3,
        global: Offset.zero,
        viewport: const Size(400, 600),
        surface: Colors.white,
        dark: false,
        light: 1,
      );
      expect(u, hasLength(55));
      expect(u.sublist(49), [0, 0, 0, 0, 1200, 1800]);
      expect(u[6], closeTo(1.2, 1e-6));
      expect(u[45], 1);
      expect(u[44], closeTo(GlassLight.strength, 1e-6));
      expect(o.scaled(0.5).bevelWidth, 31);
    });
  });

  group('widgets', () {
    Future<void> pumpGlass(WidgetTester tester, Widget child) =>
        tester.pumpWidget(
          TestApp(
            child: LiquidGlassScope(
              enabled: true,
              child: LiquidGlassHost(
                child: Scaffold(body: Center(child: child)),
              ),
            ),
          ),
        );

    GlassControlPainter painterOf(WidgetTester tester, Finder control) => tester
        .widget<GlassControlView>(
          find.descendant(of: control, matching: find.byType(GlassControlView)),
        )
        .painter;

    BorderSide focusSideOf(WidgetTester tester, Finder control) {
      final decoration =
          tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: control,
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as ShapeDecoration;
      return (decoration.shape as OutlinedBorder).side;
    }

    testWidgets('tonal buttons keep their ordinary fills with glass enabled', (
      tester,
    ) async {
      var enabled = false;
      late StateSetter set;
      await tester.pumpWidget(
        TestApp(
          child: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return LiquidGlassScope(
                enabled: enabled,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TonalButton(label: 'Action', onPressed: () {}),
                      TonalButtonTheme(
                        child: TonalButtonGroup(
                          children: [
                            IconButton(
                              onPressed: () {},
                              icon: const Text('First'),
                            ),
                            IconButton(
                              onPressed: () {},
                              icon: const Text('Second'),
                            ),
                          ],
                        ),
                      ),
                      TonalButtonTheme(
                        child: TonalButton(
                          label: 'Solid action',
                          onPressed: () {},
                        ),
                      ),
                      LiquidGlassScope(
                        enabled: false,
                        child: TonalButton(
                          label: 'Covered action',
                          onPressed: () {},
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
      expect(find.byType(LiquidGlass), findsNothing);

      set(() => enabled = true);
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlass), findsNothing);

      set(() => enabled = false);
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlass), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tonal button keeps its action without becoming glass', (
      tester,
    ) async {
      var taps = 0;
      await pumpGlass(
        tester,
        TonalButton(label: 'Action', onPressed: () => taps++),
      );
      expect(find.byType(LiquidGlass), findsNothing);

      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('large page headings keep actions and menus opaque', (
      tester,
    ) async {
      await pumpGlass(
        tester,
        PageLargeTitle(
          title: 'Proxies',
          statusBarTop: 0,
          actions: [
            IconButtonData(
              glyph: AppGlyphs.refresh,
              tooltip: 'Refresh',
              onPressed: () {},
            ),
          ],
          menuItems: [CommonPopupMenuItem(label: 'Sort', onPressed: () {})],
          body: const SizedBox.shrink(),
        ),
      );
      expect(find.byType(LiquidGlass), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a filled search stays opaque and edits and clears text', (
      tester,
    ) async {
      String? query;
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: SearchField(
            fill: Colors.white,
            onChanged: (value) => query = value,
          ),
        ),
      );
      expect(find.byType(LiquidGlass), findsNothing);
      expect(
        tester.widget<GooSurface>(find.byType(GooSurface)).color,
        Colors.white,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.filled,
        isFalse,
      );

      await tester.enterText(find.byType(TextField), 'proxy');
      await tester.pump();
      expect(query, 'proxy');
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(query, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('searches on a shared surface keep just that surface', (
      tester,
    ) async {
      await pumpGlass(
        tester,
        const SizedBox(
          width: 300,
          child: GooSurface(
            color: Colors.white,
            child: GooPane(child: SearchField(fill: Colors.white)),
          ),
        ),
      );
      expect(find.byType(GooSurface), findsOneWidget);
      expect(find.byType(GooPane), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.filled,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });

    for (final brightness in Brightness.values) {
      testWidgets('pane shadows stay outside $brightness glass', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(400, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          if (ui.ImageFilter.isShaderFilterSupported && !GlassPrograms.ready) {
            final loaded = Completer<void>();
            GlassPrograms.request(loaded.complete);
            await loaded.future;
          }
        });
        final isDark = brightness == Brightness.dark;
        final background = isDark ? const Color(0xFF404040) : Colors.white;
        final style = LiquidGlassStyle.card(
          isDark ? dark : light,
        ).copyWith(refraction: 0);
        await pumpGlass(
          tester,
          SizedBox(
            width: 320,
            height: 260,
            child: ColoredBox(
              color: background,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 32,
                children: [
                  for (final shadowed in [false, true])
                    SizedBox(
                      width: 128,
                      height: 120,
                      child: RepaintBoundary(
                        child: LiquidGlass(
                          key: ValueKey(shadowed),
                          borderRadius: AppRadius.lg,
                          style: style,
                          shadows: shadowed
                              ? const [
                                  BoxShadow(
                                    color: Color(0x99000000),
                                    blurRadius: 16,
                                    offset: Offset(0, 8),
                                  ),
                                ]
                              : const [],
                          child: const Center(
                            child: SizedBox.square(
                              dimension: 12,
                              child: ColoredBox(color: Colors.orange),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        final clear = tester.getRect(find.byKey(const ValueKey(false)));
        final shadowed = tester.getRect(find.byKey(const ValueKey(true)));
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & tester.view.physicalSize,
          );
          try {
            final directory =
                Platform.environment['LIQUID_GLASS_SCREENSHOT_DIR'];
            if (directory != null) {
              await Directory(directory).create(recursive: true);
              final png = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File(
                '$directory/shadows-${brightness.name}.png',
              ).writeAsBytes(png.buffer.asUint8List());
            }
            final bytes = (await image.toByteData())!;
            Color colorAt(Offset point) {
              final index =
                  (point.dy.floor() * image.width + point.dx.floor()) * 4;
              return Color.fromARGB(
                bytes.getUint8(index + 3),
                bytes.getUint8(index),
                bytes.getUint8(index + 1),
                bytes.getUint8(index + 2),
              );
            }

            for (final point in [
              const Offset(32, 32),
              const Offset(80, 60),
              const Offset(96, 90),
            ]) {
              final expected = colorAt(clear.topLeft + point);
              final actual = colorAt(shadowed.topLeft + point);
              expect(actual.r, closeTo(expected.r, 1 / 255));
              expect(actual.g, closeTo(expected.g, 1 / 255));
              expect(actual.b, closeTo(expected.b, 1 / 255));
            }
            expect(
              colorAt(shadowed.center).toARGB32(),
              Colors.orange.toARGB32(),
            );
            expect(
              colorAt(shadowed.bottomCenter + const Offset(0, 4)).r,
              lessThan(
                colorAt(clear.bottomCenter + const Offset(0, 4)).r - 0.02,
              ),
            );
          } finally {
            image.dispose();
          }
        });
        expect(tester.takeException(), isNull);
      });
    }

    for (final blur in [0.0, 3.0]) {
      testWidgets(
        'cached panes keep their shape while scrolling with blur $blur',
        (tester) async {
          tester.view.physicalSize = const Size(400, 600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final scroll = ScrollController();
          addTearDown(scroll.dispose);
          final scale = ValueNotifier(1.0);
          addTearDown(scale.dispose);
          await tester.runAsync(() async {
            if (!GlassPrograms.ready) {
              final loaded = Completer<void>();
              GlassPrograms.request(loaded.complete);
              await loaded.future;
            }
          });
          expect(GlassPrograms.ready, isTrue);
          await pumpGlass(
            tester,
            SizedBox(
              key: const ValueKey('glass-viewport'),
              width: 320,
              height: 260,
              child: ColoredBox(
                color: Colors.white,
                child: ValueListenableBuilder<double>(
                  valueListenable: scale,
                  builder: (context, value, child) => Transform.scale(
                    scale: value,
                    alignment: Alignment.topLeft,
                    child: child,
                  ),
                  child: SingleChildScrollView(
                    controller: scroll,
                    child: SizedBox(
                      height: 520,
                      child: Stack(
                        children: [
                          Positioned(
                            left: 32,
                            top: 80,
                            width: 180,
                            height: 120,
                            child: RepaintBoundary(
                              child: LiquidGlass(
                                key: const ValueKey('red-pane'),
                                borderRadius: AppRadius.all(AppCorner.lg),
                                style: LiquidGlassStyle(
                                  surface: Colors.white,
                                  dark: false,
                                  tintColor: Colors.red,
                                  tint: 1,
                                  light: 0,
                                  shadow: 0,
                                  blur: blur,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 80,
                            top: 148,
                            width: 180,
                            height: 120,
                            child: RepaintBoundary(
                              child: LiquidGlass(
                                key: const ValueKey('blue-pane'),
                                borderRadius: AppRadius.all(AppCorner.lg),
                                style: LiquidGlassStyle(
                                  surface: Colors.white,
                                  dark: false,
                                  tintColor: Colors.blue,
                                  tint: 1,
                                  light: 0,
                                  shadow: 0,
                                  blur: blur,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          Future<void> verify(String name) async {
            final red = tester.getRect(find.byKey(const ValueKey('red-pane')));
            final blue = tester.getRect(
              find.byKey(const ValueKey('blue-pane')),
            );
            final layer =
                tester.binding.renderViews.first.debugLayer! as OffsetLayer;
            await tester.runAsync(() async {
              final image = await layer.toImage(
                Offset.zero & tester.view.physicalSize,
              );
              try {
                final bytes = (await image.toByteData())!;
                Color colorAt(Offset point) {
                  final index =
                      (point.dy.floor() * image.width + point.dx.floor()) * 4;
                  return Color.fromARGB(
                    bytes.getUint8(index + 3),
                    bytes.getUint8(index),
                    bytes.getUint8(index + 1),
                    bytes.getUint8(index + 2),
                  );
                }

                final directory =
                    Platform.environment['LIQUID_GLASS_SCREENSHOT_DIR'];
                if (directory != null) {
                  await Directory(directory).create(recursive: true);
                  final png = (await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  ))!;
                  await File(
                    '$directory/overlapping-${blur == 0 ? '' : 'blurred-'}$name.png',
                  ).writeAsBytes(png.buffer.asUint8List());
                }
                final first = colorAt(red.topLeft + const Offset(24, 24));
                final overlap = colorAt(red.intersect(blue).center);
                final blueOnly = colorAt(
                  Offset(blue.right - 24, blue.center.dy),
                );
                expect(first.r, greaterThan(first.b + 0.4));
                expect(overlap.b, greaterThan(overlap.r + 0.4));
                expect(blueOnly.b, greaterThan(blueOnly.r + 0.4));
                final top = colorAt(red.topCenter + const Offset(0, 5));
                expect(top.r, greaterThan(top.b + 0.4));
              } finally {
                image.dispose();
              }
            });
          }

          await verify('rest');
          scroll.jumpTo(64);
          await tester.pumpAndSettle();
          await verify('scrolled');
          scale.value = 0.94;
          await tester.pumpAndSettle();
          await verify('scaled');
          expect(tester.takeException(), isNull);
        },
        skip: !ui.ImageFilter.isShaderFilterSupported,
      );
    }

    for (final blur in [0.0, 3.0]) {
      testWidgets('backdrop sampling follows scroll and scale with blur $blur', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(400, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        final scale = ValueNotifier(1.0);
        addTearDown(scale.dispose);
        const stripes = [
          Colors.red,
          Colors.green,
          Colors.blue,
          Colors.yellow,
          Colors.purple,
          Colors.cyan,
          Colors.orange,
          Colors.pink,
        ];
        await tester.runAsync(() async {
          if (!GlassPrograms.ready) {
            final loaded = Completer<void>();
            GlassPrograms.request(loaded.complete);
            await loaded.future;
          }
        });
        await pumpGlass(
          tester,
          SizedBox(
            key: const ValueKey('sampling-viewport'),
            width: 320,
            height: 260,
            child: ColoredBox(
              color: Colors.white,
              child: ValueListenableBuilder<double>(
                valueListenable: scale,
                builder: (context, value, child) => Transform.scale(
                  scale: value,
                  alignment: Alignment.topLeft,
                  child: child,
                ),
                child: SingleChildScrollView(
                  controller: scroll,
                  child: SizedBox(
                    height: 512,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Column(
                            children: [
                              for (final color in stripes)
                                SizedBox(
                                  width: double.infinity,
                                  height: 64,
                                  child: ColoredBox(color: color),
                                ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 32,
                          top: 132,
                          width: 180,
                          height: 80,
                          child: RepaintBoundary(
                            child: LiquidGlass(
                              key: const ValueKey('sampling-pane'),
                              style: LiquidGlassStyle(
                                surface: Colors.white,
                                dark: false,
                                tint: 0,
                                clearBlur: 0,
                                clearBlurEdge: 0,
                                refraction: 0,
                                dispersion: 0,
                                light: 0,
                                rim: 0,
                                fresnel: 0,
                                inner: 0,
                                reflection: 0,
                                caustic: 0,
                                shadow: 0,
                                blur: blur,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        Future<void> verify(String state) async {
          final viewport = tester.getRect(
            find.byKey(const ValueKey('sampling-viewport')),
          );
          final pane = tester.getRect(
            find.byKey(const ValueKey('sampling-pane')),
          );
          final layer =
              tester.binding.renderViews.first.debugLayer! as OffsetLayer;
          await tester.runAsync(() async {
            final image = await layer.toImage(
              Offset.zero & tester.view.physicalSize,
            );
            try {
              final bytes = (await image.toByteData())!;
              Color colorAt(Offset point) {
                final index =
                    (point.dy.floor() * image.width + point.dx.floor()) * 4;
                return Color.fromARGB(
                  bytes.getUint8(index + 3),
                  bytes.getUint8(index),
                  bytes.getUint8(index + 1),
                  bytes.getUint8(index + 2),
                );
              }

              Color expectedAt(Offset point) {
                final contentY =
                    scroll.position.pixels +
                    (point.dy - viewport.top) / scale.value;
                return stripes[(contentY / 64).floor() % stripes.length];
              }

              void expectColor(Color actual, Color expected, double tolerance) {
                expect(actual.r, closeTo(expected.r, tolerance));
                expect(actual.g, closeTo(expected.g, tolerance));
                expect(actual.b, closeTo(expected.b, tolerance));
              }

              expectColor(colorAt(pane.center), expectedAt(pane.center), 0.08);
              for (final outside in [
                Offset(pane.left - 4, pane.center.dy),
                Offset(pane.right + 4, pane.center.dy),
              ]) {
                expectColor(colorAt(outside), expectedAt(outside), 0.025);
              }

              final directory =
                  Platform.environment['LIQUID_GLASS_SCREENSHOT_DIR'];
              if (directory != null) {
                await Directory(directory).create(recursive: true);
                final png = (await image.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                await File(
                  '$directory/backdrop-${blur == 0 ? '' : 'blurred-'}$state.png',
                ).writeAsBytes(png.buffer.asUint8List());
              }
            } finally {
              image.dispose();
            }
          });
        }

        await verify('rest');
        scroll.jumpTo(48);
        await tester.pumpAndSettle();
        await verify('scrolled');
        scale.value = 0.94;
        await tester.pumpAndSettle();
        await verify('scaled');
        final viewport = tester.getRect(
          find.byKey(const ValueKey('sampling-viewport')),
        );
        final gesture = await tester.startGesture(
          Offset(viewport.right - 20, viewport.center.dy),
        );
        for (var frame = 0; frame < 5; frame++) {
          await gesture.moveBy(const Offset(0, -8));
          await tester.pump(const Duration(milliseconds: 16));
          await verify('drag-$frame');
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }, skip: !ui.ImageFilter.isShaderFilterSupported);
    }

    testWidgets('a held switch refracts the background through its lens', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpGlass(
        tester,
        ColoredBox(
          color: Colors.orange,
          child: Padding(
            padding: const EdgeInsets.all(64),
            child: GlassSwitch(
              value: false,
              color: light.primary,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      final control = find.byType(GlassSwitch);
      final gesture = await tester.startGesture(tester.getCenter(control));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final painter = painterOf(tester, control);
      final center =
          tester.getTopLeft(find.byType(GlassControlView)) +
          (painter.lens().center - painter.origin) * painter.unit;
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      await tester.runAsync(() async {
        final image = await layer.toImage(
          Offset.zero & tester.view.physicalSize,
        );
        try {
          final bytes = (await image.toByteData())!;
          final index =
              (center.dy.floor() * image.width + center.dx.floor()) * 4;
          expect(bytes.getUint8(index), greaterThan(180));
          expect(bytes.getUint8(index + 1), inInclusiveRange(70, 210));
          expect(bytes.getUint8(index + 2), lessThan(100));
        } finally {
          image.dispose();
        }
      });
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, skip: !ui.ImageFilter.isShaderFilterSupported);

    testWidgets('a held switch follows a scrolling and scaled backdrop', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final scale = ValueNotifier(1.0);
      addTearDown(scale.dispose);
      const stripes = [
        Colors.red,
        Colors.green,
        Colors.blue,
        Colors.yellow,
        Colors.purple,
        Colors.cyan,
        Colors.orange,
        Colors.pink,
      ];
      await tester.runAsync(() async {
        if (!GlassPrograms.ready) {
          final loaded = Completer<void>();
          GlassPrograms.request(loaded.complete);
          await loaded.future;
        }
      });
      await pumpGlass(
        tester,
        SizedBox(
          key: const ValueKey('control-sampling-viewport'),
          width: 320,
          height: 260,
          child: Stack(
            children: [
              Positioned.fill(
                child: ValueListenableBuilder<double>(
                  valueListenable: scale,
                  builder: (context, value, child) => Transform.scale(
                    scale: value,
                    alignment: Alignment.topLeft,
                    child: child,
                  ),
                  child: SingleChildScrollView(
                    controller: scroll,
                    child: Column(
                      children: [
                        for (final color in stripes)
                          SizedBox(
                            width: 320,
                            height: 64,
                            child: ColoredBox(color: color),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 48,
                top: 120,
                child: GlassSwitch(
                  value: false,
                  color: Colors.blue,
                  onChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      );

      Future<void> verifyBackdrop() async {
        final control = find.byType(GlassSwitch);
        final gesture = await tester.startGesture(tester.getCenter(control));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final painter = painterOf(tester, control);
        final center =
            tester.getTopLeft(find.byType(GlassControlView)) +
            (painter.lens().center - painter.origin) * painter.unit;
        final viewport = tester.getRect(
          find.byKey(const ValueKey('control-sampling-viewport')),
        );
        final sourceY =
            scroll.position.pixels + (center.dy - viewport.top) / scale.value;
        final expected = stripes[(sourceY / 64).floor() % stripes.length];
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & tester.view.physicalSize,
          );
          try {
            final bytes = (await image.toByteData())!;
            final index =
                (center.dy.floor() * image.width + center.dx.floor()) * 4;
            final actual = Color.fromARGB(
              bytes.getUint8(index + 3),
              bytes.getUint8(index),
              bytes.getUint8(index + 1),
              bytes.getUint8(index + 2),
            );
            if (expected == Colors.blue) {
              expect(actual.b, greaterThan(actual.r));
            } else {
              expect(expected, Colors.yellow);
              expect(actual.r, greaterThan(actual.b));
              expect(actual.g, greaterThan(actual.b));
            }
          } finally {
            image.dispose();
          }
        });
        await gesture.cancel();
        await tester.pumpAndSettle();
      }

      await verifyBackdrop();
      scroll.jumpTo(80);
      await tester.pumpAndSettle();
      await verifyBackdrop();
      scale.value = 0.94;
      await tester.pumpAndSettle();
      await verifyBackdrop();
      expect(tester.takeException(), isNull);
    }, skip: !ui.ImageFilter.isShaderFilterSupported);

    testWidgets('a glass switch keeps its lens visible as it scrolls', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const stripes = [
        Colors.red,
        Colors.green,
        Colors.blue,
        Colors.yellow,
        Colors.purple,
        Colors.cyan,
        Colors.orange,
        Colors.pink,
      ];
      await tester.runAsync(() async {
        if (!GlassPrograms.ready) {
          final loaded = Completer<void>();
          GlassPrograms.request(loaded.complete);
          await loaded.future;
        }
      });
      await pumpGlass(
        tester,
        SizedBox(
          width: 320,
          height: 260,
          child: SingleChildScrollView(
            controller: scroll,
            child: SizedBox(
              width: 320,
              height: 640,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Column(
                      children: [
                        for (final color in stripes)
                          SizedBox(
                            width: 320,
                            height: 64,
                            child: ColoredBox(color: color),
                          ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 48,
                    top: 320,
                    child: GlassSwitch(
                      value: false,
                      color: Colors.blue,
                      onChanged: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      for (final offset in [240.0, 280.0, 320.0]) {
        scroll.jumpTo(offset);
        await tester.pump();
        await tester.pumpAndSettle();

        final control = find.byType(GlassSwitch);
        final painter = painterOf(tester, control);
        final view = tester.renderObject<RenderBox>(
          find.byType(GlassControlView),
        );
        expect(
          view.paintBounds,
          Rect.fromLTWH(
            -painter.origin.dx * painter.unit,
            -painter.origin.dy * painter.unit,
            painter.canvas.width * painter.unit,
            painter.canvas.height * painter.unit,
          ),
        );

        final center =
            tester.getTopLeft(find.byType(GlassControlView)) +
            (painter.lens().center - painter.origin) * painter.unit;
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & tester.view.physicalSize,
          );
          try {
            final bytes = (await image.toByteData())!;
            final index =
                (center.dy.floor() * image.width + center.dx.floor()) * 4;
            final actual = Color.fromARGB(
              bytes.getUint8(index + 3),
              bytes.getUint8(index),
              bytes.getUint8(index + 1),
              bytes.getUint8(index + 2),
            );
            expect(actual.r, greaterThan(0.75));
            expect(actual.g, greaterThan(0.75));
            expect(actual.b, greaterThan(0.75));
          } finally {
            image.dispose();
          }
        });
      }
      expect(tester.takeException(), isNull);
    }, skip: !ui.ImageFilter.isShaderFilterSupported);

    testWidgets('glass controls repaint while their scroll position changes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const stripes = [
        Colors.red,
        Colors.green,
        Colors.blue,
        Colors.yellow,
        Colors.purple,
        Colors.cyan,
        Colors.orange,
        Colors.pink,
      ];
      await tester.runAsync(() async {
        if (!GlassPrograms.ready) {
          final loaded = Completer<void>();
          GlassPrograms.request(loaded.complete);
          await loaded.future;
        }
      });
      await pumpGlass(
        tester,
        SizedBox(
          width: 320,
          height: 260,
          child: SingleChildScrollView(
            controller: scroll,
            child: SizedBox(
              width: 320,
              height: 640,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Column(
                      children: [
                        for (final color in stripes)
                          SizedBox(
                            width: 320,
                            height: 64,
                            child: ColoredBox(color: color),
                          ),
                      ],
                    ),
                  ),
                  const Positioned(
                    left: 48,
                    top: 320,
                    child: GlassSwitch(
                      value: false,
                      color: Colors.blue,
                      onChanged: _ignoreSwitchChange,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      scroll.jumpTo(240);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(const Offset(280, 180));
      for (var frame = 0; frame < 5; frame++) {
        await gesture.moveBy(const Offset(0, -8));
        await tester.pump(const Duration(milliseconds: 16));
        final control = find.byType(GlassSwitch);
        final painter = painterOf(tester, control);
        final center =
            tester.getTopLeft(find.byType(GlassControlView)) +
            (painter.lens().center - painter.origin) * painter.unit;
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & tester.view.physicalSize,
          );
          try {
            final bytes = (await image.toByteData())!;
            final index =
                (center.dy.floor() * image.width + center.dx.floor()) * 4;
            expect(bytes.getUint8(index), greaterThan(190));
            expect(bytes.getUint8(index + 1), greaterThan(190));
            expect(bytes.getUint8(index + 2), greaterThan(190));
          } finally {
            image.dispose();
          }
        });
      }
      expect(scroll.offset, greaterThan(240));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, skip: !ui.ImageFilter.isShaderFilterSupported);

    testWidgets('a pressed pane animates and then leaves the frame idle', (
      tester,
    ) async {
      var pressed = false;
      late StateSetter set;
      await pumpGlass(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return LiquidGlass(
              style: LiquidGlassStyle.regular(light),
              pressed: pressed,
              child: const SizedBox(width: 120, height: 44),
            );
          },
        ),
      );
      set(() => pressed = true);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      set(() => pressed = false);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(LiquidGlassPane.debugLastGlobalRect!.size, const Size(120, 44));
    });

    testWidgets('a held glass button is pulled and comes back to rest', (
      tester,
    ) async {
      await pumpGlass(
        tester,
        const LiquidGlass(
          style: LiquidGlassStyle(surface: Colors.white, dark: false),
          pull: true,
          merge: true,
          child: SizedBox(
            width: 44,
            height: 44,
            child: ColoredBox(color: Colors.transparent),
          ),
        ),
      );
      final glass = find.byType(LiquidGlass);
      final center = tester.getCenter(glass);
      final gesture = await tester.startGesture(center);
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final pulled = LiquidGlassPane.debugLastGlobalRect!;
      expect(pulled.center.dx, greaterThan(center.dx + 3));
      expect(pulled.width, greaterThan(44));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(LiquidGlassPane.debugLastGlobalRect!.center, center);
    });

    testWidgets('a checkbox stays ordinary and flips on a tap with glass on', (
      tester,
    ) async {
      var value = false;
      await pumpGlass(
        tester,
        StatefulBuilder(
          builder: (context, setState) => CommonCheckBox(
            value: value,
            onChanged: (next) => setState(() => value = next!),
          ),
        ),
      );
      expect(find.byType(Checkbox), findsOneWidget);
      expect(find.byType(LiquidGlass), findsNothing);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(value, isTrue);
    });

    testWidgets('a glass slider follows a drag and reports its end', (
      tester,
    ) async {
      var value = 0.0;
      double? ended;
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (context, setState) => CommonSlider(
              value: value,
              min: 0,
              max: 10,
              divisions: 10,
              onChanged: (next) => setState(() => value = next),
              onChangeEnd: (next) => ended = next,
            ),
          ),
        ),
      );
      expect(find.byType(GlassSlider), findsOneWidget);
      final slider = find.byType(GlassSlider);
      await tester.tapAt(
        tester.getRect(slider).centerRight - const Offset(2, 0),
      );
      await tester.pumpAndSettle();
      expect(value, 10);
      expect(ended, 10);

      await tester.drag(slider, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(value, lessThan(10));
    });

    for (final onThumb in [false, true]) {
      testWidgets('scrolling from a held slider ${onThumb ? 'thumb' : 'track'} '
          'leaves its value and releases the lens', (tester) async {
        final changes = <double>[];
        final ends = <double>[];
        await pumpGlass(
          tester,
          SizedBox(
            width: 300,
            height: 240,
            child: ListView(
              children: [
                GlassSlider(
                  value: 0.2,
                  color: light.primary,
                  onChanged: changes.add,
                  onChangeEnd: ends.add,
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        );
        final slider = find.byType(GlassSlider);
        final rect = tester.getRect(slider);
        final painter = painterOf(tester, slider);
        final rest = painter.lens().hy;
        final gesture = await tester.startGesture(
          Offset(
            rect.left + rect.width * (onThumb ? 0.2 : 0.8),
            rect.center.dy,
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        expect(painter.lens().hy, greaterThan(rest));
        expect(changes, isEmpty);
        for (var i = 0; i < 5; i++) {
          await gesture.moveBy(const Offset(0, -32));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.pixels, greaterThan(0));
        expect(changes, isEmpty);
        expect(ends, isEmpty);
        expect(painter.lens().hy, rest);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });
    }

    testWidgets('cancelling a slider press leaves no value or completion', (
      tester,
    ) async {
      final changes = <double>[];
      final ends = <double>[];
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: GlassSlider(
            value: 0.2,
            color: light.primary,
            onChanged: changes.add,
            onChangeEnd: ends.add,
          ),
        ),
      );
      final slider = find.byType(GlassSlider);
      final painter = painterOf(tester, slider);
      final rest = painter.lens().hy;
      final point = tester.getRect(slider).centerRight - const Offset(30, 0);
      final gesture = await tester.startGesture(point);
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      expect(ends, isEmpty);
      expect(painter.lens().hy, rest);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(changes.single, closeTo(0.9, 1e-9));
      expect(ends, changes);
    });

    testWidgets('cancelling an accepted slider drag does not commit', (
      tester,
    ) async {
      var value = 0.2;
      final changes = <double>[];
      final ends = <double>[];
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (context, setState) => GlassSlider(
              value: value,
              color: light.primary,
              onChanged: (next) {
                changes.add(next);
                setState(() => value = next);
              },
              onChangeEnd: ends.add,
            ),
          ),
        ),
      );
      final slider = find.byType(GlassSlider);
      final painter = painterOf(tester, slider);
      final rest = painter.lens().hy;
      final rect = tester.getRect(slider);
      final gesture = await tester.startGesture(
        Offset(rect.left + 60, rect.center.dy),
      );
      await gesture.moveBy(const Offset(90, 0));
      await tester.pump();
      expect(changes, isNotEmpty);
      final count = changes.length;
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(changes, hasLength(count));
      expect(ends, isEmpty);
      expect(painter.lens().hy, rest);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.tapAt(rect.centerRight - const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(ends.single, closeTo(0.9, 1e-9));
    });

    testWidgets('a slider drag commits once and does not repeat a division', (
      tester,
    ) async {
      var value = 2.0;
      final changes = <double>[];
      final ends = <double>[];
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (context, setState) => GlassSlider(
              value: value,
              max: 10,
              divisions: 10,
              color: light.primary,
              onChanged: (next) {
                changes.add(next);
                setState(() => value = next);
              },
              onChangeEnd: ends.add,
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byType(GlassSlider));
      final gesture = await tester.startGesture(
        Offset(rect.left + 240, rect.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(changes, isEmpty);
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump();
      final count = changes.length;
      await gesture.moveBy(const Offset(-1, 0));
      await tester.pump();
      expect(changes, hasLength(count));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(value, 6);
      expect(ends, [6]);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    for (final checkbox in [true, false]) {
      testWidgets(
        'a ${checkbox ? 'checkbox' : 'glass switch'} shows keyboard focus '
        'and toggles with space and enter',
        (tester) async {
          var value = false;
          await pumpGlass(
            tester,
            StatefulBuilder(
              builder: (context, setState) => checkbox
                  ? CommonCheckBox(
                      value: value,
                      onChanged: (next) => setState(() => value = next!),
                    )
                  : CommonSwitch(
                      value: value,
                      onChanged: (next) => setState(() => value = next),
                    ),
            ),
          );
          final control = find.byType(checkbox ? Checkbox : GlassSwitch);
          if (checkbox) {
            expect(
              tester
                  .getSemantics(control)
                  .getSemanticsData()
                  .flagsCollection
                  .isFocused,
              ui.Tristate.isFalse,
            );
          } else {
            expect(focusSideOf(tester, control), BorderSide.none);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          if (checkbox) {
            expect(
              tester
                  .getSemantics(control)
                  .getSemanticsData()
                  .flagsCollection
                  .isFocused,
              ui.Tristate.isTrue,
            );
          } else {
            expect(focusSideOf(tester, control).width, 2);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pumpAndSettle();
          expect(value, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(value, isFalse);
        },
      );
    }

    testWidgets('slider keys respect divisions, bounds and completion', (
      tester,
    ) async {
      var value = 15.0;
      final ends = <double>[];
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (context, setState) => GlassSlider(
              value: value,
              min: 10,
              max: 20,
              divisions: 4,
              color: light.primary,
              onChanged: (next) => setState(() => value = next),
              onChangeEnd: ends.add,
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focusSideOf(tester, find.byType(GlassSlider)).width, 2);
      for (final (key, expected) in [
        (LogicalKeyboardKey.arrowRight, 17.5),
        (LogicalKeyboardKey.arrowLeft, 15.0),
        (LogicalKeyboardKey.arrowUp, 17.5),
        (LogicalKeyboardKey.home, 10.0),
        (LogicalKeyboardKey.end, 20.0),
        (LogicalKeyboardKey.pageDown, 17.5),
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(value, expected);
      }
      expect(ends, [17.5, 15, 17.5, 10, 20, 17.5]);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final count = ends.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(ends, hasLength(count));
    });

    testWidgets('slider arrow keys follow the text direction', (tester) async {
      var value = 0.5;
      await pumpGlass(
        tester,
        Directionality(
          textDirection: TextDirection.rtl,
          child: SizedBox(
            width: 300,
            child: StatefulBuilder(
              builder: (context, setState) => GlassSlider(
                value: value,
                color: light.primary,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(value, greaterThan(0.5));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(value, closeTo(0.5, 1e-9));
    });

    testWidgets('a screen reader adjusts a slider and commits the setting', (
      tester,
    ) async {
      var value = 15.0;
      final ends = <double>[];
      await pumpGlass(
        tester,
        SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (context, setState) => GlassSlider(
              value: value,
              min: 10,
              max: 20,
              divisions: 4,
              semanticLabel: 'Text scaling',
              color: light.primary,
              onChanged: (next) => setState(() => value = next),
              onChangeEnd: ends.add,
            ),
          ),
        ),
      );
      final slider = find.byType(GlassSlider);
      final node = tester.getSemantics(slider);
      final data = node.getSemanticsData();
      expect(data.label, 'Text scaling');
      expect(data.value, '15.00');
      expect(data.increasedValue, '17.50');
      expect(data.decreasedValue, '12.50');
      node.owner!.performAction(node.id, ui.SemanticsAction.increase);
      await tester.pumpAndSettle();
      expect(value, 17.5);
      final updated = tester.getSemantics(slider);
      updated.owner!.performAction(updated.id, ui.SemanticsAction.decrease);
      await tester.pumpAndSettle();
      expect(value, 15);
      expect(ends, [17.5, 15]);
    });

    for (final checkbox in [true, false]) {
      testWidgets(
        'a screen reader toggles a glass ${checkbox ? 'checkbox' : 'switch'}',
        (tester) async {
          var value = false;
          await pumpGlass(
            tester,
            StatefulBuilder(
              builder: (context, setState) => checkbox
                  ? CommonCheckBox(
                      value: value,
                      onChanged: (next) => setState(() => value = next!),
                    )
                  : CommonSwitch(
                      value: value,
                      onChanged: (next) => setState(() => value = next),
                    ),
            ),
          );
          final control = find.byType(checkbox ? Checkbox : GlassSwitch);
          final data = tester.getSemantics(control).getSemanticsData();
          expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
          final node = tester.getSemantics(control);
          node.owner!.performAction(node.id, ui.SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(value, isTrue);
        },
      );
    }

    testWidgets(
      'disabled glass controls expose no change actions or tab stops',
      (tester) async {
        final changes = <double>[];
        await pumpGlass(
          tester,
          SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassCheckbox(
                  value: false,
                  onChanged: null,
                  color: light.primary,
                ),
                GlassSwitch(
                  value: false,
                  onChanged: null,
                  color: light.primary,
                ),
                GlassSlider(value: 0.5, onChanged: null, color: light.primary),
                GlassSlider(
                  value: 1,
                  min: 1,
                  max: 1,
                  divisions: 4,
                  onChanged: changes.add,
                  color: light.primary,
                ),
                TextButton(onPressed: () {}, child: const Text('Next')),
              ],
            ),
          ),
        );
        for (final control in [
          find.byType(GlassCheckbox),
          find.byType(GlassSwitch),
          find.byType(GlassSlider).first,
          find.byType(GlassSlider).last,
        ]) {
          final data = tester.getSemantics(control).getSemanticsData();
          expect(data.hasAction(ui.SemanticsAction.tap), isFalse);
          expect(data.hasAction(ui.SemanticsAction.increase), isFalse);
          expect(data.hasAction(ui.SemanticsAction.decrease), isFalse);
          await tester.tap(control);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(Focus.of(tester.element(find.text('Next'))).hasFocus, isTrue);
        expect(changes, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('reduced motion settles a switch in one frame', (tester) async {
      var value = false;
      await tester.pumpWidget(
        TestApp(
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: LiquidGlassScope(
              enabled: true,
              child: Scaffold(
                body: Center(
                  child: StatefulBuilder(
                    builder: (context, setState) => CommonSwitch(
                      value: value,
                      onChanged: (next) => setState(() => value = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(GlassSwitch));
      await tester.pump();
      await tester.pump();
      expect(value, isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}

void _ignoreSwitchChange(bool _) {}
