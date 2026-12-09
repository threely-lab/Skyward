import 'package:skyward/plugins/download.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.follow.clash/download');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'automatic completion keeps the native installer duplicate guard',
    () async {
      await SystemDownloader.instance.install(42);
      expect(calls.single.method, 'install');
      expect(calls.single.arguments, {'downloadId': 42, 'reopen': false});
    },
  );

  test('an explicit install tap can reopen a dismissed installer', () async {
    await SystemDownloader.instance.install(42, reopen: true);
    expect(calls.single.arguments, {'downloadId': 42, 'reopen': true});
  });

  test('unknown totals and partial downloads keep their real progress', () {
    expect(
      DownloadStatus.fromMap({
        'status': 'running',
        'downloadedBytes': 25,
        'totalBytes': -1,
      }).progress,
      isNull,
    );
    expect(
      DownloadStatus.fromMap({
        'status': 'running',
        'downloadedBytes': 25,
        'totalBytes': 100,
      }).progress,
      0.25,
    );
    expect(
      DownloadStatus.fromMap({
        'status': 'successful',
        'downloadedBytes': 100,
        'totalBytes': 100,
      }).isSuccessful,
      isTrue,
    );
  });
}
