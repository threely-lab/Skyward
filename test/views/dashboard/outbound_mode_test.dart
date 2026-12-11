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
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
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

  for (final brightness in Brightness.values) {
    testWidgets(
      'the moving selection lens keeps a solid track in $brightness',
      (tester) async {
        await pump(
          tester,
          const LiquidGlassScope(enabled: true, child: OutboundModeSelector()),
          theme: ThemeData(brightness: brightness),
        );

        expect(find.byType(LiquidGlass), findsOneWidget);
        expect(find.byType(SegmentedControl<Mode?>), findsOneWidget);
        for (final glass in tester.widgetList<LiquidGlass>(
          find.byType(LiquidGlass),
        )) {
          expect(glass.style.tint, 0);
          expect(glass.style.tinted, isNull);
        }
        final track = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(SegmentedControl<Mode?>),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(
          (track.decoration! as ShapeDecoration).color,
          SurfaceLevel.block.colorOf(
            Theme.of(
              tester.element(find.byType(SegmentedControl<Mode?>)),
            ).colorScheme,
          ),
        );
        await tester.tap(buttonOf(Mode.direct));
        await tester.pumpAndSettle();
        expect(container.read(patchClashConfigProvider).mode, Mode.direct);
        expect(tester.takeException(), isNull);
      },
    );
  }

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
