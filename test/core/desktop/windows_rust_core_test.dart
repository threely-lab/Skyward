@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyward/core/desktop/launcher.dart';
import 'package:skyward/core/desktop/lifecycle.dart';
import 'package:skyward/core/desktop/rpc_client.dart';
import 'package:skyward/core/desktop/transport.dart';
import 'package:skyward/core/method.dart';

import '../../plugins/code_forge/support.dart' show initEditorNative;

class _DirectResolver implements DesktopCoreLauncherResolver {
  final CoreProcessLauncher launcher;

  const _DirectResolver(this.launcher);

  @override
  Future<CoreProcessLauncher> resolve() async => launcher;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final core = Platform.environment['SKYWARD_RUST_CORE'];

  test(
    'Windows Rust core uses the production transport, RPC and lifecycle',
    () async {
      final bindingOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = bindingOverrides);
      await initEditorNative();
      final directory = await Directory.systemTemp.createTemp('windows_rust');
      addTearDown(() => directory.delete(recursive: true));
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      origin.listen((request) async {
        request.response.write('windows-rust-app-transport-ok');
        await request.response.close();
      });
      addTearDown(() => origin.close(force: true));
      final reservation = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = reservation.port;
      await reservation.close();
      final profile = File('${directory.path}/profile.yaml');
      await profile.writeAsString(
        jsonEncode({
          'mixed-port': port,
          'mode': 'rule',
          'rules': ['MATCH,DIRECT'],
        }),
      );
      final address =
          '\\\\.\\pipe\\SkywardRustTest_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      final lifecycle = DesktopCoreLifecycle(
        transportFactory: () => IpcCoreTransport(address: address),
        launcherResolver: _DirectResolver(DirectCoreLauncher(corePath: core)),
        verifyPeerPid: true,
      );
      final rpc = CoreRpcClient(lifecycle.transport);
      addTearDown(rpc.close);
      addTearDown(lifecycle.close);

      for (var run = 0; run < 2; run++) {
        if (run == 0) {
          await lifecycle.start();
        } else {
          await lifecycle.restart();
        }
        expect(
          await rpc.invoke<String>(method: CoreMethod.coreVersion),
          contains('Rust'),
        );
        expect(
          await rpc.invoke<bool>(
            method: CoreMethod.initClash,
            arguments: {'home-dir': directory.path},
          ),
          isTrue,
        );
        expect(
          await rpc.invoke<String>(
            method: CoreMethod.setupConfig,
            arguments: {
              'base': {
                'path': profile.path,
                'overlay': jsonEncode({'mixed-port': port, 'mode': 'rule'}),
              },
              'selected-map': <String, String>{},
            },
          ),
          isEmpty,
        );
        expect(
          await rpc.invoke<bool>(method: CoreMethod.startListener),
          isTrue,
        );
        final client = HttpClient()..findProxy = (_) => 'PROXY 127.0.0.1:$port';
        try {
          final request = await client.getUrl(
            Uri.parse('http://127.0.0.1:${origin.port}/smoke'),
          );
          final response = await request.close();
          expect(response.statusCode, HttpStatus.ok);
          expect(
            await response.transform(utf8.decoder).join(),
            'windows-rust-app-transport-ok',
          );
        } finally {
          client.close(force: true);
        }
        expect(await rpc.invoke<bool>(method: CoreMethod.stopListener), isTrue);
      }
      await lifecycle.stop();
    },
    skip: core == null ? 'Requires the CI Windows Rust core artifact' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
