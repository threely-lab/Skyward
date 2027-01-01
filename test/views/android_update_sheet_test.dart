import 'dart:async';

import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/android_update_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/preferences.dart';
import '../helpers/test_app.dart';

final _release = <String, dynamic>{
  'tag_name': 'v1.2.1.12',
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

  setUp(() async {
    await mockPreferences();
    globalState.appEnv = 'stable';
    globalState.packageInfo = PackageInfo(
      appName: 'Skyward',
      packageName: 'com.threely.skyward',
      version: '1.2.1.11',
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
                    showAndroidUpdateSheet(
                      context,
                      check: check ?? () async => null,
                    ),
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

  testWidgets('update dialog keeps the Rust layout without backdrop artwork', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const ValueKey('update-surface')), findsOneWidget);
    expect(find.byKey(const ValueKey('update-backdrop')), findsNothing);
    expect(find.byType(Image), findsNothing);
    final version = find.byKey(const ValueKey('update-version'));
    expect(
      find.ancestor(of: version, matching: find.byType(FittedBox)),
      findsOneWidget,
    );
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('labels a stable offer as Stable even on a dev build', (
    tester,
  ) async {
    globalState.appEnv = 'dev';
    await open(
      tester,
      check: () async => {..._release, 'prerelease': false},
    );
    expect(find.text('Stable release'), findsOneWidget);
    expect(find.text('Pre-release'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text keeps the update version readable without artwork', (
    tester,
  ) async {
    await open(tester, scale: 2);
    final version = find.byKey(const ValueKey('update-version'));
    expect(version, findsOneWidget);
    expect(
      find.ancestor(of: version, matching: find.byType(FittedBox)),
      findsNothing,
    );
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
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
        .set(const PreparedUpdate(tag: 'v1.2.1.12', path: '/download/update'));
    await open(tester, check: () => throw StateError('must not check'));
    expect(find.text('Download complete'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('Install'));
    await tester.pump();
    expect(
      (container.read(commonActionProvider.notifier) as _UpdateAction).installs,
      1,
    );
  });
}
