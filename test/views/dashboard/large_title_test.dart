import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/views/dashboard/large_title.dart';
import 'package:skyward/views/dashboard/style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [suspendProvider.overrideWithValue(false)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: Scaffold(body: DashboardStatusLine()),
        ),
      ),
    );
    await tester.pump();
  }

  Color? dotColor(WidgetTester tester) {
    final dot = tester.widget<Container>(
      find.descendant(
        of: find.byType(DashboardStatusLine),
        matching: find.byType(Container),
      ),
    );
    return (dot.decoration! as BoxDecoration).color;
  }

  for (final status in CoreStatus.values) {
    testWidgets('an idle service with a ${status.name} core is not connected', (
      tester,
    ) async {
      container.read(coreStatusProvider.notifier).value = status;
      await pump(tester);

      expect(find.text('Not running'), findsOneWidget);
      expect(find.text('Connected'), findsNothing);
      expect(find.text('00:00:00'), findsNothing);
      expect(find.text('·'), findsNothing);
      final context = tester.element(find.byType(DashboardStatusLine));
      expect(dotColor(tester), Theme.of(context).colorScheme.onSurfaceVariant);
    });
  }

  for (final runTime in [0, 65000]) {
    testWidgets('a running service shows its elapsed time at $runTime ms', (
      tester,
    ) async {
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      container.read(runTimeProvider.notifier).value = runTime;
      await pump(tester);

      expect(find.text('Connected'), findsOneWidget);
      expect(find.text(getTimeText(runTime)), findsOneWidget);
      final context = tester.element(find.byType(DashboardStatusLine));
      expect(dotColor(tester), DashboardColors.of(context).ok);
    });
  }

  testWidgets('stopping and restarting updates without reconnecting the core', (
    tester,
  ) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(runTimeProvider.notifier).value = 65000;
    await pump(tester);
    expect(find.text('Connected'), findsOneWidget);

    container.read(runTimeProvider.notifier).value = null;
    await tester.pump();

    expect(find.text('Not running'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
    expect(find.text('00:01:05'), findsNothing);
    expect(find.text('·'), findsNothing);

    container.read(runTimeProvider.notifier).value = 0;
    await tester.pump();

    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('00:00:00'), findsOneWidget);
    expect(find.text('Not running'), findsNothing);
  });

  for (final (status, label) in [
    (CoreStatus.connecting, 'Connecting…'),
    (CoreStatus.disconnected, 'Disconnected'),
  ]) {
    testWidgets('a running service with a ${status.name} core shows $label', (
      tester,
    ) async {
      container.read(coreStatusProvider.notifier).value = status;
      container.read(runTimeProvider.notifier).value = 65000;
      await pump(tester);

      expect(find.text(label), findsOneWidget);
      expect(find.text('Connected'), findsNothing);
      expect(find.text('00:01:05'), findsNothing);
    });
  }

  testWidgets('a suspended service stops showing connected until it resumes', (
    tester,
  ) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(runTimeProvider.notifier).value = 65000;
    container.updateOverrides([suspendProvider.overrideWithValue(true)]);
    await pump(tester);

    expect(find.text('Suspended…'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
    expect(find.text('00:01:05'), findsNothing);
    final context = tester.element(find.byType(DashboardStatusLine));
    expect(dotColor(tester), DashboardColors.of(context).warn);

    container.updateOverrides([suspendProvider.overrideWithValue(false)]);
    await tester.pump();

    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('00:01:05'), findsOneWidget);
    expect(find.text('Suspended…'), findsNothing);
  });
}
