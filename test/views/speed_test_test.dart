import 'package:skyward/common/common.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/speed_test/speed_test.dart';
import 'package:skyward/views/dashboard/style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  const viewports = [
    (size: Size(390, 844), top: 47.0, bottom: 34.0, locale: Locale('zh', 'CN')),
    (size: Size(390, 844), top: 24.0, bottom: 0.0, locale: Locale('zh', 'CN')),
    (size: Size(360, 740), top: 24.0, bottom: 24.0, locale: Locale('en')),
    (size: Size(412, 915), top: 32.0, bottom: 24.0, locale: Locale('zh', 'CN')),
  ];

  for (final viewport in viewports) {
    testWidgets('${viewport.size} with ${viewport.bottom} dp bottom inset '
        'keeps the gauge below the bar and the '
        'scenario card beside the action in every run state', (tester) async {
      tester.view
        ..physicalSize = viewport.size
        ..devicePixelRatio = 1
        ..padding = FakeViewPadding(top: viewport.top, bottom: viewport.bottom);
      addTearDown(tester.view.reset);
      container.read(viewSizeProvider.notifier).value = viewport.size;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            themeMode: viewport.bottom == 0 ? ThemeMode.dark : ThemeMode.light,
            darkTheme: ThemeData.dark(),
            locale: viewport.locale,
            child: const FloatingBarScope(inset: 0, child: SpeedTestView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final strings = tester
          .element(find.byType(SpeedTestView))
          .appLocalizations;

      void checkLayout({bool running = false, bool failed = false}) {
        expect(tester.takeException(), isNull);
        final context = tester.element(find.byType(SpeedTestView));
        final colors = DashboardColors.of(context);
        final scheme = context.colorScheme;
        final action = tester.widget<FilledButton>(
          find.byWidgetPredicate((widget) => widget is FilledButton),
        );
        expect(
          action.style?.backgroundColor?.resolve({}),
          running ? scheme.error : scheme.primary,
        );
        final cards = find.descendant(
          of: find.byType(SpeedTestView),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is ShapeDecoration &&
                (widget.decoration as ShapeDecoration).color == colors.card &&
                (widget.decoration as ShapeDecoration).shape == AppShape.xl,
          ),
        );
        expect(cards, findsNWidgets(2));
        final gauge = tester.getRect(cards.at(0));
        final scenarios = tester.getRect(cards.at(1));
        final bar = tester.getRect(find.byType(AppBar));
        final button = tester.getRect(
          find
              .ancestor(
                of: find.text(
                  running ? strings.speedTestStop : strings.speedTestStart,
                ),
                matching: find.byWidgetPredicate(
                  (widget) => widget is FilledButton,
                ),
              )
              .first,
        );

        expect(gauge.top, closeTo(bar.bottom + 12, 0.01));
        expect(scenarios.top - gauge.bottom, closeTo(12, 0.01));
        expect(button.height, closeTo(56, 0.01));
        expect(
          button.bottom,
          closeTo(viewport.size.height - viewport.bottom - 24, 0.01),
        );
        expect(
          button.top - scenarios.bottom,
          failed ? lessThan(80) : closeTo(12, 0.01),
        );
        expect(find.byType(Scrollable), findsNothing);
      }

      checkLayout();
      final run = container.read(speedRunProvider.notifier);
      run.start();
      container.read(speedPhaseProvider.notifier).set(SpeedPhase.upload);
      container.read(liveSpeedsProvider.notifier).up(52.6);
      await tester.pumpAndSettle();
      checkLayout(running: true);

      run.finish(
        const SpeedResult(
          service: 'Cloudflare',
          downloadMbps: 120.3,
          uploadMbps: 52.6,
          latencyMs: 28,
          jitterMs: 4,
          downloadBytes: 25000000,
          uploadBytes: 8000000,
          elapsedMs: 12000,
        ),
      );
      await tester.pumpAndSettle();
      checkLayout();
      expect(find.text('52.6'), findsOneWidget);
      expect(find.text('28 ms'), findsOneWidget);

      run.fail('The connection timed out while measuring the upload speed.');
      await tester.pumpAndSettle();
      checkLayout(failed: true);
    });
  }
}
