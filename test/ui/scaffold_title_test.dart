import 'package:skyward/providers/app.dart';
import 'package:skyward/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

const _mobile = Size(400, 900);

Future<void> _pumpPage(WidgetTester tester, Widget body) async {
  tester.view.physicalSize = _mobile;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    TestApp(
      overrides: [viewSizeProvider.overrideWithBuild((_, _) => _mobile)],
      child: CommonScaffold(title: 'Reports', body: body),
    ),
  );
  await tester.pumpAndSettle();
}

double _titleOpacity(WidgetTester tester) {
  final fades = find.ancestor(
    of: find.text('Reports'),
    matching: find.byType(FadeTransition),
  );
  return tester
      .widgetList<FadeTransition>(fades)
      .fold(1.0, (opacity, fade) => opacity * fade.opacity.value);
}

void _expectTitleVisible(WidgetTester tester, Rect rect) {
  expect(_titleOpacity(tester), 1.0);
  expect(find.text('Reports').hitTestable(), findsOneWidget);
  expect(tester.getRect(find.text('Reports')), rect);
}

Widget _rows({bool reverse = false}) => ListView.builder(
  reverse: reverse,
  itemCount: 40,
  itemBuilder: (_, index) => SizedBox(height: 48, child: Text('row $index')),
);

void main() {
  for (final reverse in [false, true]) {
    testWidgets('the title stays visible while scrolling (reverse: $reverse)', (
      tester,
    ) async {
      await _pumpPage(tester, _rows(reverse: reverse));
      final rect = tester.getRect(find.text('Reports'));
      _expectTitleVisible(tester, rect);

      final direction = reverse ? 1.0 : -1.0;
      await tester.drag(find.byType(ListView), Offset(0, direction * 200));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.pixels, greaterThan(0));
      _expectTitleVisible(tester, rect);

      await tester.drag(find.byType(ListView), Offset(0, -direction * 120));
      await tester.pumpAndSettle();
      _expectTitleVisible(tester, rect);
    });
  }

  testWidgets('the title stays visible when a list is inside a tab', (
    tester,
  ) async {
    await _pumpPage(tester, PageView(children: [_rows()]));
    final rect = tester.getRect(find.text('Reports'));

    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    _expectTitleVisible(tester, rect);
  });

  testWidgets('paging between tabs leaves the title where it is', (
    tester,
  ) async {
    await _pumpPage(tester, PageView(children: [_rows(), _rows()]));

    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(_titleOpacity(tester), 1.0);
  });

  testWidgets('a pushed page keeps its title while flinging a reverse list', (
    tester,
  ) async {
    await _pumpPage(tester, const SizedBox.expand());
    final context = tester.element(find.byType(CommonScaffold));
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CommonScaffold(
          title: 'Reports',
          searchState: AppBarSearchState(onSearch: (_) {}),
          body: _rows(reverse: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.text('Reports'));

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1200);
    await tester.pumpAndSettle();

    _expectTitleVisible(tester, rect);
    expect(find.byType(BackButton).hitTestable(), findsOneWidget);
  });

  testWidgets('automatic list scrolling keeps the title visible', (
    tester,
  ) async {
    await _pumpPage(tester, _rows(reverse: true));
    final rect = tester.getRect(find.text('Reports'));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;

    position.jumpTo(240);
    await tester.pumpAndSettle();
    _expectTitleVisible(tester, rect);

    position.jumpTo(0);
    await tester.pumpAndSettle();
    _expectTitleVisible(tester, rect);
  });
}
