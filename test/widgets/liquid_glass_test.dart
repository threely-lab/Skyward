import 'package:skyward/ui/ui.dart';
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
      );
      final u = frame.uniforms;
      expect(u, hasLength(102));
      const unit = 60 / glassDesignHeight;
      expect(u[12], closeTo(unit * 2, 1e-6));
      expect(u[8], closeTo(100 / unit, 1e-3));
      expect(u[9], closeTo(30 / unit, 1e-3));
      expect(u[17], closeTo((30 - 0.5) / unit, 1e-3));
      expect(u[54], 1);
      expect(u[101], 1);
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

  group('styles', () {
    test('lerp keeps its ends and scale fades the glass in', () {
      final a = LiquidGlassStyle.regular(light);
      final b = LiquidGlassStyle.menu(light);
      expect(LiquidGlassStyle.lerp(a, b, 0), a);
      expect(LiquidGlassStyle.lerp(a, b, 1), b);
      expect(LiquidGlassStyle.lerp(a, b, 0.5).blur, closeTo(5.125, 1e-9));
      expect(b.scale(0).tint, 0);
      expect(b.scale(0).blur, 0);
      expect(LiquidGlassStyle.card(dark).tint, 0.62);
      expect(LiquidGlassStyle.input(light).blur, 3.5);
      expect(LiquidGlassStyle.pill(light).bend, LiquidGlassBend.radial);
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
        surface: Colors.white,
        dark: false,
        light: 1,
      );
      expect(u, hasLength(49));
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
                enabled: true,
                child: Scaffold(body: Center(child: child)),
              ),
            ),
          ),
        );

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

    testWidgets('a glass checkbox flips on a tap', (tester) async {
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
      expect(find.byType(GlassCheckbox), findsOneWidget);
      await tester.tap(find.byType(GlassCheckbox));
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
