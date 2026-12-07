@TestOn('windows')
library;

import 'dart:async';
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
        await _verifyTun(rpc, origin.port);
        expect(await rpc.invoke<bool>(method: CoreMethod.stopListener), isTrue);
      }
      await lifecycle.stop();
    },
    skip: core == null ? 'Requires the CI Windows Rust core artifact' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

Future<void> _verifyTun(CoreRpcClient rpc, int originPort) async {
  final upstream = await RawDatagramSocket.bind(
    InternetAddress.loopbackIPv4,
    0,
  );
  final subscription = upstream.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = upstream.receive();
    if (datagram == null) return;
    final query = datagram.data;
    final isA = query[query.length - 3] == 1;
    upstream.send(
      [
        ...query.take(2),
        0x81,
        0x80,
        0,
        1,
        0,
        if (isA) 1 else 0,
        0,
        0,
        0,
        0,
        ...query.skip(12),
        if (isA) ...[0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 1, 0, 4, 127, 0, 0, 1],
      ],
      datagram.address,
      datagram.port,
    );
  });
  try {
    expect(
      await rpc.invoke<String>(
        method: CoreMethod.updateConfig,
        arguments: {
          'tun': {
            'enable': true,
            'device': 'SkywardAppTunTest_$pid',
            'route-address': ['198.18.0.0/16'],
          },
          'dns': {
            'enable': true,
            'nameserver': ['127.0.0.1:${upstream.port}'],
          },
        },
      ),
      isEmpty,
    );
    final dns = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final answer = Completer<InternetAddress>();
    final receive = dns.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = dns.receive();
      if (datagram == null || answer.isCompleted) return;
      answer.complete(
        InternetAddress.fromRawAddress(
          datagram.data.sublist(datagram.data.length - 4),
        ),
      );
    });
    try {
      dns.send(
        [
          0x12,
          0x34,
          1,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          0,
          0,
          7,
          ...utf8.encode('skyward'),
          4,
          ...utf8.encode('test'),
          0,
          0,
          1,
          0,
          1,
        ],
        InternetAddress('198.18.0.2'),
        53,
      );
      final fake = await answer.future.timeout(const Duration(seconds: 10));
      expect(fake.address, startsWith('198.18.'));
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      try {
        final request = await client.getUrl(
          Uri.parse('http://${fake.address}:$originPort/tun'),
        );
        final response = await request.close();
        expect(
          await response.transform(utf8.decoder).join(),
          'windows-rust-app-transport-ok',
        );
      } finally {
        client.close(force: true);
      }
    } finally {
      await receive.cancel();
      dns.close();
    }
    expect(
      await rpc.invoke<String>(
        method: CoreMethod.updateConfig,
        arguments: {
          'tun': {'enable': false},
        },
      ),
      isEmpty,
    );
  } finally {
    await subscription.cancel();
    upstream.close();
  }
}
