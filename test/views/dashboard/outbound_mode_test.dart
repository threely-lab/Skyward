import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/views/dashboard/layout.dart';
import 'package:skyward/views/dashboard/widgets/outbound_mode.dart';
import 'package:skyward/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double width = 360,
    double textScale = 1,
    ThemeData? theme,
    Locale? locale,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          theme: theme,
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: MediaQuery.withClampedTextScaling(
                  minScaleFactor: textScale,
                  maxScaleFactor: textScale,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('mode labels follow app locale changes on the mounted selector', (
    tester,
  ) async {
    const selector = OutboundModeSelector();
    const english = Locale('en');
    await pump(tester, selector, locale: english);
    final original = tester.element(find.byType(OutboundModeSelector));
    await pump(tester, selector, locale: const Locale('zh', 'CN'));
    await tester.pumpAndSettle();
    for (final label in ['规则', '全局', '直连']) {
      expect(find.text(label), findsOneWidget);
    }
    await pump(tester, selector, locale: english);
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(OutboundModeSelector)), same(original));
    for (final label in ['Rule', 'Global', 'Direct']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  Finder buttonOf(Mode mode) => find
      .ancestor(of: find.text(mode.label), matching: find.byType(InkWell))
      .first;

  for (final brightness in Brightness.values) {
    for (final width in [360.0, 600.0]) {
      testWidgets('the selector keeps a distinct capsule track in '
          '$brightness at $width dp', (tester) async {
        await pump(
          tester,
          const OutboundModeSelector(),
          width: width,
          theme: ThemeData(brightness: brightness),
        );

        final selector = find.byType(SegmentedControl<Mode?>);
        final colorScheme = Theme.of(tester.element(selector)).colorScheme;
        final track = tester.widget<Container>(
          find.descendant(of: selector, matching: find.byType(Container)).first,
        );
        final decoration = track.decoration! as ShapeDecoration;
        expect(decoration.shape, AppShape.full);
        expect(decoration.color, SurfaceLevel.block.colorOf(colorScheme));
        expect(decoration.color, isNot(SurfaceLevel.card.colorOf(colorScheme)));
        for (final mode in Mode.values) {
          expect(find.text(mode.label), findsOneWidget);
        }
        expect(find.byGlyph(AppGlyphs.check), findsNothing);
        for (final glyph in [
          AppGlyphs.rules,
          AppGlyphs.proxies,
          AppGlyphs.target,
        ]) {
          expect(find.byGlyph(glyph), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('tapping a mode selects it in the shared pill', (tester) async {
    await pump(tester, const OutboundModeSelector());
    expect(find.byType(SegmentedControl<Mode?>), findsOneWidget);

    await tester.tap(buttonOf(Mode.direct));
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).mode, Mode.direct);
    expect(find.byGlyph(AppGlyphs.check), findsNothing);
  });

  testWidgets('the modes keep their fills with glass on', (tester) async {
    await pump(
      tester,
      const LiquidGlassScope(enabled: true, child: OutboundModeSelector()),
    );

    expect(find.byType(LiquidGlass), findsNothing);
    expect(find.byType(SegmentedControl<Mode?>), findsOneWidget);
  });

  testWidgets('a pressed mode stays flat, without a swell', (tester) async {
    await pump(tester, const OutboundModeSelector());
    double swellOf(Mode mode) {
      final box = tester.renderObject<RenderBox>(buttonOf(mode));
      return ElasticPress.paintBoundsOf(box).width / box.size.width;
    }

    final gesture = await tester.startGesture(
      tester.getCenter(buttonOf(Mode.rule)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // The one-container selector uses a plain InkWell, not ElasticPress.
    for (final mode in Mode.values) {
      expect(swellOf(mode), moreOrLessEquals(1));
    }

    await gesture.up();
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).mode, Mode.rule);
  });

  testWidgets('the desktop bar fills its height and switches the mode', (
    tester,
  ) async {
    await pump(
      tester,
      const DashboardDensityScope(
        density: DashboardDensity.standard,
        scale: 1,
        child: SizedBox(height: 64, child: OutboundModeBar()),
      ),
      width: 600,
    );
    expect(tester.getSize(buttonOf(Mode.rule)).height, 64 - 8 * 2);

    await tester.tap(buttonOf(Mode.global));
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).mode, Mode.global);
  });

  testWidgets('large text on a narrow phone still fits', (tester) async {
    await pump(
      tester,
      const OutboundModeSelector(),
      width: 300,
      textScale: 1.4,
    );

    expect(tester.takeException(), isNull);
  });
}
