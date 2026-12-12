import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/pages/home.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/views/dashboard/dashboard.dart';
import 'package:skyward/views/dashboard/layout.dart';
import 'package:skyward/views/dashboard/widgets/card.dart';
import 'package:skyward/views/dashboard/widgets/network_control.dart';
import 'package:skyward/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_paths.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final home = Directory.systemTemp.createTempSync('home_glass');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);

    final font = Platform.environment['LIQUID_GLASS_SCREENSHOT_FONT'];
    if (font != null) {
      final loader = FontLoader('GlassPreview');
      loader.addFont(
        Future.value(ByteData.sublistView(await File(font).readAsBytes())),
      );
      await loader.load();
    }
    if (ui.ImageFilter.isShaderFilterSupported && !GlassPrograms.ready) {
      final loaded = Completer<void>();
      GlassPrograms.request(loaded.complete);
      await loaded.future;
    }
  });

  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['LIQUID_GLASS_SCREENSHOT_DIR'];
    if (directory == null) return;
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
      try {
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await Directory(directory).create(recursive: true);
        await File(
          '$directory/$name.png',
        ).writeAsBytes(bytes.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  for (final quality in LiquidGlassQuality.values) {
    for (final brightness in Brightness.values) {
      final name = '${quality.name}-${brightness.name}';
      late ProviderContainer container;

      Future<void> pump(WidgetTester tester, Widget child) async {
        const size = Size(412, 892);
        const ratio = 3.0;
        tester.view
          ..physicalSize = size * ratio
          ..devicePixelRatio = ratio
          ..padding = const FakeViewPadding(top: 72, bottom: 72)
          ..viewPadding = const FakeViewPadding(top: 72, bottom: 72);
        addTearDown(tester.view.reset);
        container = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(TestProfiles.new),
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(
                dashboardStacks: [
                  [DashboardWidget.currentOutbound],
                  [DashboardWidget.routingBoard],
                  [DashboardWidget.networkControl],
                  [DashboardWidget.proxyGroups],
                  [DashboardWidget.trafficStats],
                  [DashboardWidget.profiles],
                  [DashboardWidget.memoryInfo],
                ],
              ),
            ),
            navigationItemsStateProvider.overrideWithValue(
              NavigationItemsState(
                value: [
                  NavigationItem(
                    glyph: AppGlyphs.dashboard,
                    label: PageLabel.dashboard,
                    builder: (_) =>
                        const DashboardView(platform: SupportPlatform.Android),
                  ),
                  for (final (glyph, label) in [
                    (AppGlyphs.proxies, PageLabel.proxies),
                    (AppGlyphs.profiles, PageLabel.profiles),
                    (AppGlyphs.account, PageLabel.mine),
                  ])
                    NavigationItem(
                      glyph: glyph,
                      label: label,
                      builder: (_) => const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        container.read(viewSizeProvider.notifier).value = size;
        final theme = ThemeData(
          platform: TargetPlatform.android,
          fontFamily:
              Platform.environment.containsKey('LIQUID_GLASS_SCREENSHOT_FONT')
              ? 'GlassPreview'
              : null,
          colorScheme: seededColorScheme(
            seedColor: const Color(0xff3687ed),
            brightness: brightness,
          ),
        ).withAppTypography.withAppShapes.withAppSurfaces;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: TestApp(
              theme: theme,
              locale: const Locale('zh', 'CN'),
              homeBuilder: (child) => LiquidGlassScope(
                enabled: true,
                quality: quality,
                child: LiquidGlassHost(child: child),
              ),
              child: child,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
      }

      testWidgets('home glass keeps its dock and scroll bounds at $name', (
        tester,
      ) async {
        await pump(tester, const HomePage());
        final segments = find.bySubtype<SegmentedControl>();
        final selectionLenses = find.descendant(
          of: segments,
          matching: find.byType(LiquidGlass),
        );
        expect(segments, findsNWidgets(2));
        expect(find.byType(LiquidGlass), findsNWidgets(2));
        expect(selectionLenses, findsNWidgets(2));
        final dock = find.byType(CapsuleNavigationDock);
        expect(dock, findsOneWidget);
        await capture(tester, 'home-$name-rest');

        final scroll = find.descendant(
          of: find.byType(DashboardView),
          matching: find.byType(CustomScrollView),
        );
        final position = tester
            .state<ScrollableState>(
              find.descendant(of: scroll, matching: find.byType(Scrollable)),
            )
            .position;
        final end = position.maxScrollExtent;
        expect(end, greaterThan(300));
        position.jumpTo(220);
        await tester.pump();
        await capture(tester, 'home-$name-scrolled');
        expect(position.maxScrollExtent, end);
        expect(tester.takeException(), isNull);

        final edit = find.text('编辑仪表盘');
        position.jumpTo(end);
        await tester.pump();
        await capture(tester, 'home-$name-bottom');
        expect(edit.hitTestable(), findsOneWidget);
        final context = tester.element(edit);
        final clearance = CapsuleNavigationDock.insetOf(context);
        expect(tester.getRect(edit).bottom, lessThanOrEqualTo(892 - clearance));
        expect(tester.takeException(), isNull);

        position.jumpTo(0);
        await tester.pump();
        await capture(tester, 'home-$name-returned');
        expect(position.maxScrollExtent, end);
        expect(dock, findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('Android status tiles stay opaque and keep labels at $name', (
        tester,
      ) async {
        await pump(
          tester,
          const Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: DashboardDensityScope(
                  density: DashboardDensity.mobile,
                  scale: 1,
                  child: NetworkControlCard(platform: SupportPlatform.Android),
                ),
              ),
            ),
          ),
        );
        expect(find.text('VPN'), findsOneWidget);
        expect(find.byType(DashboardSwitch), findsNothing);
        final segments = find.descendant(
          of: find.byType(NetworkControlCard),
          matching: find.bySubtype<SegmentedControl>(),
        );
        expect(segments, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(NetworkControlCard),
            matching: find.byType(LiquidGlass),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: segments, matching: find.byType(LiquidGlass)),
          findsOneWidget,
        );
        await capture(tester, 'android-controls-$name');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      });
    }
  }
}
