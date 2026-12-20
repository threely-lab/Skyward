import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/update_sheet.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/preferences.dart';
import '../helpers/test_app.dart';

final _release = <String, dynamic>{
  'tag_name': 'v1.0.4.0-rust',
  'body':
      '<!-- flclash:changelog:begin -->\n'
      '- Faster connection setup\n'
      '<!-- flclash:changelog:end -->',
};

class _UpdateAction extends CommonAction {
  int downloads = 0;
  int installs = 0;
  bool? lastAutomatic;
  bool throwsOnDownload = false;
  final finished = Completer<void>();

  @override
  Future<void> downloadUpdate(
    Map<String, dynamic> release, {
    bool wifiOnly = false,
    bool automatic = false,
  }) async {
    downloads++;
    lastAutomatic = automatic;
    if (throwsOnDownload) throw StateError('offline');
    ref.read(updateDownloadStateProvider.notifier).start(release);
    ref.read(loadingProvider(LoadingTag.updateDownload).notifier).start();
    await finished.future;
  }

  @override
  Future<void> installUpdate() async => installs++;
}

void main() {
  late ProviderContainer container;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = Platform.environment['UPDATE_SCREENSHOT_FONT'];
    if (font != null) {
      final loader = FontLoader('UpdatePreview');
      loader.addFont(
        Future.value(ByteData.sublistView(await File(font).readAsBytes())),
      );
      await loader.load();
    }
  });

  setUp(() async {
    await mockPreferences();
    globalState.appEnv = 'stable';
    globalState.packageInfo = PackageInfo(
      appName: 'Skyward',
      packageName: 'com.threely.skyward.rust',
      version: '1.0.3.56',
      buildNumber: '294',
    );
    container = ProviderContainer(
      overrides: [commonActionProvider.overrideWith(_UpdateAction.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> open(
    WidgetTester tester, {
    Future<Map<String, dynamic>?> Function()? check,
    Size size = const Size(390, 844),
    double scale = 1,
    double topInset = 0,
    Brightness brightness = Brightness.light,
    Locale locale = const Locale('en'),
    Color seedColor = const Color(0xff3687ed),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: topInset, bottom: 24);
    tester.view.viewPadding = FakeViewPadding(top: topInset, bottom: 24);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    container.read(viewSizeProvider.notifier).value = size;
    final theme = ThemeData(
      fontFamily: Platform.environment.containsKey('UPDATE_SCREENSHOT_FONT')
          ? 'UpdatePreview'
          : null,
      colorScheme: seededColorScheme(
        seedColor: seedColor,
        brightness: brightness,
      ),
    ).withAppTypography.withAppShapes;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          theme: theme,
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => unawaited(
                    showUpdateSheet(context, check: check ?? () async => null),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['UPDATE_SCREENSHOT_DIR'];
    if (directory == null) return;
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  final baseline = Platform.environment['UPDATE_SCREENSHOT_BASELINE'] == 'true';
  for (final brightness in Brightness.values) {
    for (final size in [const Size(390, 844), const Size(1200, 800)]) {
      for (final found in [false, true]) {
        final phase = found ? 'found' : 'latest';
        final layout = size.width == 390 ? 'phone' : 'desktop';
        final revision = baseline ? 'before' : 'after';
        final name = '$revision-$phase-${brightness.name}-$layout';
        testWidgets('captures $name', (tester) async {
          await open(
            tester,
            check: () async => found ? _release : null,
            size: size,
            brightness: brightness,
            locale: const Locale('zh', 'CN'),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (!baseline) {
            final card = tester.getRect(find.byType(UpdateSheet));
            expect(card.height, lessThanOrEqualTo(360));
            final summary = tester.getRect(
              find.byKey(const ValueKey('update-summary')),
            );
            expect(summary.right, lessThan(card.left + card.width * 0.67));
            final primary = tester.getRect(find.byType(FilledButton));
            expect(primary.left, greaterThanOrEqualTo(card.left));
            expect(primary.right, lessThanOrEqualTo(card.right));
            expect(primary.bottom, closeTo(card.bottom - 12, 1));
            expect(
              tester
                  .getRect(find.byKey(const ValueKey('update-backdrop')))
                  .bottom,
              lessThanOrEqualTo(primary.top),
            );
            if (!found) {
              expect(
                find.byKey(const ValueKey('update-caption')),
                findsNothing,
              );
            }
          }
          await capture(tester, name);
        });
      }
    }
  }
  if (baseline) return;

  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets(
      'the update card is centered with space on every side at $size',
      (tester) async {
        await open(tester, size: size);
        final card = tester.getRect(find.byType(UpdateSheet));
        expect(card.center.dx, closeTo(size.width / 2, 1));
        expect(card.center.dy, closeTo((size.height - 24) / 2, 1));
        expect(card.left, greaterThanOrEqualTo(24));
        expect(card.top, greaterThanOrEqualTo(24));
        expect(card.right, lessThanOrEqualTo(size.width - 24));
        expect(card.bottom, lessThanOrEqualTo(size.height - 24));
        expect(card.height, lessThanOrEqualTo(280));
        expect(find.byType(SheetDragHandle), findsNothing);
        if (!baseline) {
          final backdrop = tester.widget<Image>(
            find.byKey(const ValueKey('update-backdrop')),
          );
          expect(backdrop.alignment, Alignment.center);
          expect(
            (backdrop.image as AssetImage).assetName,
            'assets/images/update_backdrop.jpg',
          );
          final backdropSize = tester.getSize(
            find.byKey(const ValueKey('update-backdrop')),
          );
          expect(backdropSize.width, closeTo(card.width * 0.72, 0.01));
          expect(backdropSize.aspectRatio, closeTo(1.5, 0.01));
          expect(
            tester
                .getBottomRight(find.byKey(const ValueKey('update-backdrop')))
                .dx,
            closeTo(card.right - 72, 0.01),
          );
          expect(
            tester.getRect(find.byKey(const ValueKey('update-backdrop'))).right,
            lessThan(tester.getRect(find.byTooltip('Settings')).left),
          );
          expect(
            tester
                .getBottomRight(find.byKey(const ValueKey('update-backdrop')))
                .dy,
            closeTo(card.bottom - 60, 1),
          );
        }
      },
    );
  }

  testWidgets('header controls keep the same card inset with system padding', (
    tester,
  ) async {
    await open(tester, topInset: 44);
    final card = tester.getRect(find.byType(UpdateSheet));
    expect(card.center.dy, closeTo((844 + 44 - 24) / 2, 1));
    final close = tester.getRect(find.byTooltip('Close'));
    final title = tester.getRect(find.byKey(const ValueKey('update-title')));
    final settings = tester.getRect(find.byTooltip('Settings'));
    final headerButtons = tester.widgetList<IconButton>(
      find.byType(IconButton),
    );
    final closeButton = headerButtons.singleWhere(
      (button) => button.tooltip == 'Close',
    );
    final settingsButton = headerButtons.singleWhere(
      (button) => button.tooltip == 'Settings',
    );
    expect(title.center.dx, closeTo(card.center.dx, 1));
    expect(title.center.dy, closeTo(close.center.dy, 1));
    expect(
      closeButton.style?.backgroundColor?.resolve({}),
      Colors.white.withValues(alpha: 0.72),
    );
    expect(
      settingsButton.style?.backgroundColor?.resolve({}),
      closeButton.style?.backgroundColor?.resolve({}),
    );
    expect(close.left, closeTo(card.left + 20, 1));
    expect(settings.right, closeTo(card.right - 20, 1));
    expect(close.top, closeTo(card.top + 8, 1));
    expect(settings.top, closeTo(card.top + 8, 1));
    expect(settings.top, closeTo(close.top, 1));
    for (final button in [close, settings]) {
      expect(button.left, greaterThanOrEqualTo(card.left + 20));
      expect(button.right, lessThanOrEqualTo(card.right - 20));
      expect(button.size.shortestSide, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap outside closes a pending check safely', (tester) async {
    final result = Completer<Map<String, dynamic>?>();
    await open(tester, check: () => result.future);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
    result.complete(_release);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('checking resolves to latest with no download meter', (
    tester,
  ) async {
    final result = Completer<Map<String, dynamic>?>();
    await open(tester, check: () => result.future);
    expect(find.text('Checking…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    result.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Up to date')).style?.color,
      const Color(0xff188038),
    );
    expect(find.textContaining('No update needed'), findsNothing);
    expect(find.byKey(const ValueKey('update-caption')), findsNothing);
    final version = tester.widget<Text>(
      find.byKey(const ValueKey('update-version')),
    );
    expect(version.data, globalState.packageInfo.labeledVersion);
    expect(version.style?.color, const Color(0xff000000));
    expect(
      tester
          .widget<FilledButton>(find.byType(FilledButton))
          .style
          ?.backgroundColor
          ?.resolve({}),
      const Color(0xff000000),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.getSize(find.byType(FilledButton)).height, closeTo(48, 0.1));
    final card = tester.getRect(find.byType(UpdateSheet));
    final primary = tester.getRect(find.byType(FilledButton));
    expect(primary.left, closeTo(card.left + 20, 1));
    expect(primary.right, closeTo(card.right - 20, 1));
    expect(primary.bottom, closeTo(card.bottom - 12, 1));
    expect(card.height, lessThanOrEqualTo(280));
    expect(
      tester.getTopLeft(find.text('Stable release')).dx,
      closeTo(tester.getTopLeft(find.byTooltip('Close')).dx, 1),
    );
    for (final button in find.byType(IconButton).evaluate()) {
      expect(
        tester.getSize(find.byWidget(button.widget)).shortestSide,
        greaterThanOrEqualTo(48),
      );
    }
    await capture(tester, 'latest-light');
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('failed checks stay honest and retry only once per tap burst', (
    tester,
  ) async {
    var calls = 0;
    final result = Completer<Map<String, dynamic>?>();
    await open(
      tester,
      check: () {
        calls++;
        if (calls == 1) throw StateError('offline');
        return result.future;
      },
    );
    expect(find.text('Check failed'), findsOneWidget);
    expect(find.text('Up to date'), findsNothing);
    await capture(tester, 'check-failed');
    await tester.tap(find.text('Check again'));
    await tester.tap(find.text('Check again'));
    await tester.pump();
    expect(calls, 2);
    result.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsOneWidget);
  });

  testWidgets('an update tap starts one download without a second dialog', (
    tester,
  ) async {
    await open(tester, check: () async => _release);
    expect(find.text('New version available'), findsOneWidget);
    expect(
      find.textContaining('Faster connection setup', findRichText: true),
      findsOneWidget,
    );
    await capture(tester, 'new-version');
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    button.onPressed!();
    button.onPressed!();
    await tester.pump();
    final action =
        container.read(commonActionProvider.notifier) as _UpdateAction;
    expect(action.downloads, 1);
    expect(action.lastAutomatic, isFalse);
    expect(find.text('Continue in background'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    container.read(updateDownloadProgressProvider.notifier).set(0.42);
    await tester.pump();
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.42,
    );
    expect(find.text('42%'), findsOneWidget);
    await capture(tester, 'downloading');
    await tester.tap(find.text('Continue in background'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('42%'), findsOneWidget);
    action.finished.complete();
    await tester.pump();
  });

  testWidgets('unknown totals never invent a download percentage', (
    tester,
  ) async {
    container.read(updateDownloadStateProvider.notifier).start(_release);
    container.read(loadingProvider(LoadingTag.updateDownload).notifier).start();
    await open(tester, check: () => throw StateError('must not check'));
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, isNull);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('download failures restore a usable retry button', (
    tester,
  ) async {
    final action =
        container.read(commonActionProvider.notifier) as _UpdateAction;
    action.throwsOnDownload = true;
    await open(tester, check: () async => _release);
    await tester.tap(find.widgetWithText(FilledButton, 'Update'));
    await tester.pumpAndSettle();
    expect(find.text('Download failed'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    action.throwsOnDownload = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(action.downloads, 2);
    expect(find.text('Continue in background'), findsOneWidget);
    action.finished.complete();
    await tester.pump();
  });

  testWidgets('a finished package replaces progress with the install action', (
    tester,
  ) async {
    container.read(updateDownloadStateProvider.notifier).start(_release);
    container
        .read(preparedUpdateStateProvider.notifier)
        .set(
          const PreparedUpdate(tag: 'v1.0.4.0-rust', path: '/download/update'),
        );
    await open(tester, check: () => throw StateError('must not check'));
    expect(find.text('Download complete'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await capture(tester, 'ready');
    await tester.tap(find.text('Install and restart'));
    await tester.pump();
    expect(
      (container.read(commonActionProvider.notifier) as _UpdateAction).installs,
      1,
    );
  });

  testWidgets('long notes scroll while the footer stays reachable', (
    tester,
  ) async {
    final release = {
      ..._release,
      'body':
          '<!-- flclash:changelog:begin -->\n'
          '${List.generate(35, (i) => '- Change $i').join('\n')}\n'
          '<!-- flclash:changelog:end -->',
    };
    await open(tester, check: () async => release);
    final before = tester.getRect(find.byType(FilledButton));
    for (var i = 0; i < 6; i++) {
      await tester.drag(
        find.byKey(const ValueKey('update-content')),
        const Offset(0, -350),
      );
      await tester.pumpAndSettle();
    }
    expect(
      find.textContaining('Change 34', findRichText: true),
      findsOneWidget,
    );
    final after = tester.getRect(find.byType(FilledButton));
    expect(after.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
    expect(after, before);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('settings open once and return to the update sheet', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdatePreferencesSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(UpdatePreferencesSheet))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    for (final (size, scale) in [
      (const Size(320, 568), 2.0),
      (const Size(640, 360), 1.3),
      (const Size(1200, 800), 1.0),
    ]) {
      testWidgets(
        '${brightness.name} $size with font scale $scale has no overflow',
        (tester) async {
          await open(tester, size: size, scale: scale, brightness: brightness);
          expect(tester.takeException(), isNull);
          expect(
            tester.getRect(find.byType(FilledButton)).bottom,
            lessThanOrEqualTo(size.height),
          );
          if (size.width == 320) {
            await capture(tester, 'large-text-${brightness.name}');
          }
        },
      );
    }
  }

  for (final locale in [
    const Locale('en'),
    const Locale('fr'),
    const Locale('es'),
    const Locale('ja'),
    const Locale('ko'),
    const Locale('ru'),
    const Locale('zh', 'CN'),
  ]) {
    testWidgets('large text keeps install actions reachable in $locale', (
      tester,
    ) async {
      container.read(updateDownloadStateProvider.notifier).start(_release);
      container
          .read(preparedUpdateStateProvider.notifier)
          .set(
            const PreparedUpdate(
              tag: 'v1.0.4.0-rust',
              path: '/download/update',
            ),
          );
      await open(
        tester,
        check: () => throw StateError('must not check'),
        size: const Size(320, 568),
        scale: 2,
        locale: locale,
      );
      await capture(tester, 'ready-large-text-${locale.languageCode}');
      final card = tester.getRect(find.byType(UpdateSheet));
      final install = tester.getRect(find.byType(FilledButton));
      expect(install.left, greaterThanOrEqualTo(card.left));
      expect(install.right, lessThanOrEqualTo(card.right));
      expect(install.bottom, lessThanOrEqualTo(card.bottom));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      expect(
        (container.read(commonActionProvider.notifier) as _UpdateAction)
            .installs,
        1,
      );
    });
  }

  testWidgets('Chinese latest copy and dark mode are rendered', (tester) async {
    await open(
      tester,
      brightness: Brightness.dark,
      locale: const Locale('zh', 'CN'),
    );
    expect(find.text('已是最新版本'), findsOneWidget);
    expect(find.text('当前已是最新版本，无需更新'), findsNothing);
    expect(find.text('知道了'), findsOneWidget);
    await capture(tester, 'latest-dark-zh');
  });

  testWidgets('large text keeps latest status visible without a description', (
    tester,
  ) async {
    await open(
      tester,
      size: const Size(320, 568),
      scale: 2,
      locale: const Locale('zh', 'CN'),
    );
    final status = tester.getRect(find.text('已是最新版本'));
    final action = tester.getRect(find.byType(FilledButton));
    expect(status.bottom, lessThanOrEqualTo(action.top));
    expect(find.text('当前已是最新版本，无需更新'), findsNothing);
    expect(tester.takeException(), isNull);
    await capture(tester, 'latest-large-text-zh');
  });

  testWidgets('update accents ignore the selected theme color', (tester) async {
    await open(
      tester,
      check: () async => _release,
      seedColor: const Color(0xffd62cca),
    );
    const black = Color(0xff000000);
    const foreground = Color(0xffffffff);
    final primary = tester.widget<FilledButton>(find.byType(FilledButton));
    final later = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Not now'),
    );
    final version = tester.widget<Text>(
      find.byKey(const ValueKey('update-version')),
    );
    expect(primary.style?.backgroundColor?.resolve({}), black);
    expect(primary.style?.foregroundColor?.resolve({}), foreground);
    expect(later.style?.foregroundColor?.resolve({}), const Color(0xff3687ed));
    expect(version.style?.color, black);
    expect(tester.getSize(find.byType(FilledButton)).height, 48);
  });

  testWidgets('update card colors stay fixed in a dark custom theme', (
    tester,
  ) async {
    await open(
      tester,
      brightness: Brightness.dark,
      seedColor: const Color(0xffd62cca),
    );
    final surface = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('update-surface')),
    );
    final decoration = surface.decoration as ShapeDecoration;
    final backdrop = tester.widget<Image>(
      find.byKey(const ValueKey('update-backdrop')),
    );
    final heading = tester.widget<Text>(
      find.byKey(const ValueKey('update-title')),
    );
    final channel = tester.widget<Text>(find.text('Stable release'));
    expect(decoration.color, const Color(0xfff4f5f8));
    expect(backdrop.opacity, isNull);
    expect(heading.style?.color, const Color(0xff1c1b1f));
    expect(channel.style?.color, const Color(0xff5f636b));
  });
}
