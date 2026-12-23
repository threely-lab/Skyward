import 'dart:async';
import 'dart:io';

import 'package:skyward/common/doh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseDohAddresses', () {
    test('keeps A and AAAA answers and skips other records', () {
      final addresses = parseDohAddresses(
        '{"Answer":['
        '{"name":"sub.example","type":5,"data":"alias.example."},'
        '{"name":"sub.example","type":1,"data":"203.0.113.7"},'
        '{"name":"sub.example","type":28,"data":"2001:db8::7"},'
        '{"name":"sub.example","type":1,"data":"not-an-address"}'
        ']}',
      );
      expect(addresses.map((address) => address.address), [
        '203.0.113.7',
        '2001:db8::7',
      ]);
    });

    test('returns no addresses when the answer has no address records', () {
      expect(parseDohAddresses('{"Status":3}'), isEmpty);
    });
  });

  group('HostResolver', () {
    test('keeps a working system lookup and skips DoH', () async {
      var askedDoh = false;
      final resolver = HostResolver(
        systemLookup: (_) async => [InternetAddress('203.0.113.7')],
        dohLookup: (_) async {
          askedDoh = true;
          return const [];
        },
      );
      final result = await resolver.resolve('sub.example');
      expect(result.addresses.single.address, '203.0.113.7');
      expect(result.usedDoh, isFalse);
      expect(askedDoh, isFalse);
    });

    test('falls back to DoH when the system lookup fails', () async {
      final resolver = HostResolver(
        systemLookup: (_) async =>
            throw const SocketException("Failed host lookup: 'sub.example'"),
        dohLookup: (_) async => [InternetAddress('198.51.100.9')],
      );
      final result = await resolver.resolve('sub.example');
      expect(result.addresses.single.address, '198.51.100.9');
      expect(result.usedDoh, isTrue);
    });

    test('falls back to DoH when the system lookup returns empty', () async {
      final resolver = HostResolver(
        systemLookup: (_) async => const [],
        dohLookup: (_) async => [InternetAddress('198.51.100.9')],
      );
      final result = await resolver.resolve('sub.example');
      expect(result.addresses.single.address, '198.51.100.9');
      expect(result.usedDoh, isTrue);
    });

    test('falls back to DoH when the system lookup hangs', () async {
      final pending = Completer<List<InternetAddress>>();
      final resolver = HostResolver(
        systemLookup: (_) => pending.future,
        dohLookup: (_) async => [InternetAddress('198.51.100.9')],
        systemTimeout: const Duration(milliseconds: 10),
      );
      final result = await resolver.resolve('sub.example');
      expect(result.addresses.single.address, '198.51.100.9');
      expect(result.usedDoh, isTrue);
    });

    test('reports host lookup failure when both resolvers fail', () async {
      final resolver = HostResolver(
        systemLookup: (_) async =>
            throw const SocketException("Failed host lookup: 'sub.example'"),
        dohLookup: (_) async => throw TimeoutException('DoH timed out'),
      );
      await expectLater(
        resolver.resolve('sub.example'),
        throwsA(
          isA<SocketException>().having(
            (error) => error.message,
            'message',
            startsWith('Failed host lookup'),
          ),
        ),
      );
    });

    test(
      'resolveDoh reports host lookup failure when DoH returns empty',
      () async {
        final resolver = HostResolver(
          systemLookup: (_) async => const [],
          dohLookup: (_) async => const [],
        );
        await expectLater(
          resolver.resolveDoh('sub.example'),
          throwsA(
            isA<SocketException>().having(
              (error) => error.message,
              'message',
              startsWith('Failed host lookup'),
            ),
          ),
        );
      },
    );

    test('passes IP literals through without resolving', () async {
      var askedSystem = false;
      final resolver = HostResolver(
        systemLookup: (_) async {
          askedSystem = true;
          return const [];
        },
        dohLookup: (_) async => const [],
      );
      final result = await resolver.resolve('203.0.113.7');
      expect(result.addresses.single.address, '203.0.113.7');
      expect(result.usedDoh, isFalse);
      expect(askedSystem, isFalse);
    });
  });
}
