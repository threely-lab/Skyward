import 'package:skyward/models/update.dart';
import 'package:skyward/providers/update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

void main() {
  test(
    'download errors retain the release so a reopened sheet can retry',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final release = <String, dynamic>{'tag_name': 'v1.0.4.0-rust'};
      final subscription = container.listen(
        updateDownloadStateProvider,
        (_, _) {},
      );
      final notifier = container.read(updateDownloadStateProvider.notifier);
      notifier.start(release);
      notifier.fail(StateError('offline'));
      subscription.close();
      await container.pump();
      expect(container.read(updateDownloadStateProvider).release, release);
      expect(
        container.read(updateDownloadStateProvider).error,
        contains('offline'),
      );
      notifier.start(release);
      expect(container.read(updateDownloadStateProvider).error, isNull);
    },
  );

  test('a prepared update survives the sheet closing', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final subscription = container.listen(
      preparedUpdateStateProvider,
      (_, _) {},
    );
    const prepared = PreparedUpdate(
      tag: 'v1.0.4.0-rust',
      path: '/download/update',
    );
    container.read(preparedUpdateStateProvider.notifier).set(prepared);
    subscription.close();
    await container.pump();
    expect(container.read(preparedUpdateStateProvider), same(prepared));
  });
}
