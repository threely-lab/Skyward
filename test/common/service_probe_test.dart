import 'dart:convert';

import 'package:skyward/common/constant.dart';
import 'package:skyward/common/service_probe.dart';
import 'package:skyward/core/controller.dart';
import 'package:skyward/core/interface.dart';
import 'package:skyward/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCore extends Mock implements CoreHandlerInterface {}

void main() {
  setUpAll(() {
    registerFallbackValue(const ServiceCheckParams(timeout: 0));
    registerFallbackValue(const OutboundIpParams(timeout: 0));
    registerFallbackValue(const ProbeParams(url: '', timeout: 0));
  });

  late _MockCore core;
  late CoreController controller;

  setUp(() {
    core = _MockCore();
    controller = CoreController.scoped(core);
  });

  group('ServiceProbeStatus', () {
    test('maps every status the Core can report', () {
      for (final status in ServiceProbeStatus.values) {
        expect(ServiceProbeStatus.byId(status.id), status);
      }
    });

    test('an unknown status reads as a failure rather than throwing', () {
      expect(ServiceProbeStatus.byId('brand-new'), ServiceProbeStatus.failed);
    });
  });

  group('ServiceTarget', () {
    test('ids are unique', () {
      final ids = ServiceTarget.values.map((target) => target.id).toSet();
      expect(ids, hasLength(ServiceTarget.values.length));
    });

    test('resolves an id back to its target', () {
      expect(ServiceTarget.byId('disney-plus'), ServiceTarget.disneyPlus);
      expect(ServiceTarget.byId('nope'), isNull);
    });
  });

  group('orderServiceTargets', () {
    test('an empty order keeps the declared one', () {
      expect(orderServiceTargets(const []), ServiceTarget.values);
    });

    test('drops unknown and repeated ids and appends the missing', () {
      final ordered = orderServiceTargets(const [
        'netflix',
        'retired',
        'google',
        'netflix',
      ]);

      expect(ordered.take(2), [ServiceTarget.netflix, ServiceTarget.google]);
      expect(ordered.skip(2), [
        for (final target in ServiceTarget.values)
          if (target != ServiceTarget.netflix && target != ServiceTarget.google)
            target,
      ]);
    });
  });

  group('ServiceCheck.of', () {
    test('carries the region, node and check time across', () {
      final check = ServiceCheck.of(
        const ServiceCheckItem(
          name: 'netflix',
          status: 'originals-only',
          region: 'JP',
          delay: 87,
          chains: ['JP-02', 'auto'],
          checkedAt: 1700000000000,
          coreEpoch: 7,
          picksVersion: 42,
        ),
      );

      expect(check.status, ServiceProbeStatus.originalsOnly);
      expect(check.region, 'JP');
      expect(check.delay, 87);
      expect(check.node, 'JP-02');
      expect(check.chains, ['JP-02', 'auto']);
      expect(check.coreEpoch, 7);
      expect(check.picksVersion, 42);
      expect(
        check.checkedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );
    });

    test('drops the placeholders the Core sends for absent values', () {
      final check = ServiceCheck.of(
        const ServiceCheckItem(name: 'google', status: 'failed'),
      );

      expect(check.status, ServiceProbeStatus.failed);
      expect(check.delay, isNull);
      expect(check.region, isNull);
      expect(check.node, isNull);
      expect(check.checkedAt, isNull);
    });
  });

  group('checkServices', () {
    test(
      'asks the Core for the named targets and keys the answers back',
      () async {
        late ServiceCheckParams sent;
        when(() => core.serviceCheck(any())).thenAnswer((invocation) async {
          sent = invocation.positionalArguments.single as ServiceCheckParams;
          return const [
            ServiceCheckItem(name: 'claude', status: 'available', delay: 40),
            ServiceCheckItem(name: 'gemini', status: 'unsupported-region'),
          ];
        });

        final checks = await checkServices(
          controller,
          proxyName: 'HK-01',
          targets: const [ServiceTarget.claude, ServiceTarget.gemini],
        );

        expect(sent.proxyName, 'HK-01');
        expect(sent.names, ['claude', 'gemini']);
        expect(sent.timeout, probeTimeoutDuration.inMilliseconds);
        expect(
          checks[ServiceTarget.claude]?.status,
          ServiceProbeStatus.available,
        );
        expect(
          checks[ServiceTarget.gemini]?.status,
          ServiceProbeStatus.unsupportedRegion,
        );
      },
    );

    test('an empty target list asks for every service', () async {
      late ServiceCheckParams sent;
      when(() => core.serviceCheck(any())).thenAnswer((invocation) async {
        sent = invocation.positionalArguments.single as ServiceCheckParams;
        return const [];
      });

      await checkServices(controller);

      expect(sent.names, isEmpty);
      expect(sent.proxyName, isEmpty);
    });

    test('skips a name this build does not know', () async {
      when(() => core.serviceCheck(any())).thenAnswer(
        (_) async => const [
          ServiceCheckItem(name: 'someday-tv', status: 'available'),
          ServiceCheckItem(name: 'spotify', status: 'available'),
        ],
      );

      final checks = await checkServices(controller);

      expect(checks.keys, [ServiceTarget.spotify]);
    });
  });

  group('lookupOutboundIp', () {
    test('DIRECT starts with IPIP and keeps every fallback source', () async {
      when(() => core.outboundIp(any())).thenAnswer((_) async => null);

      await lookupOutboundIp(controller, directOutbound);

      final sent =
          verify(() => core.outboundIp(captureAny())).captured.single
              as OutboundIpParams;
      expect(sent.urls.first, 'https://myip.ipip.net/json');
      expect(sent.urls, unorderedEquals(ipInfoSources.keys));
      expect(sent.urls.toSet(), hasLength(sent.urls.length));
    });

    test('hands the Core every source and parses the one that won', () async {
      late OutboundIpParams sent;
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        sent = invocation.positionalArguments.single as OutboundIpParams;
        return const OutboundIpResult(
          url: 'https://www.cloudflare.com/cdn-cgi/trace',
          body: 'fl=1\nip=203.0.113.7\nloc=US\n',
        );
      });

      final ipInfo = parseOutboundIp(
        await lookupOutboundIp(controller, 'HK-01'),
      );

      expect(sent.urls, ipInfoSources.keys.toList());
      expect(sent.proxyName, 'HK-01');
      expect(sent.timeout, outboundIpTimeoutDuration.inMilliseconds);
      expect(ipInfo, const IpInfo(ip: '203.0.113.7', countryCode: 'US'));
    });

    test('parses whichever source answered, not just the first', () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => OutboundIpResult(
          url: 'https://api.country.is',
          body: jsonEncode({'ip': '198.51.100.4', 'country': 'DE'}),
        ),
      );

      final ipInfo = parseOutboundIp(
        await lookupOutboundIp(controller, 'DE-01'),
      );

      expect(ipInfo, const IpInfo(ip: '198.51.100.4', countryCode: 'DE'));
    });

    test('gives up on an error, an empty body or an unparseable one', () async {
      final answers = <OutboundIpResult?>[
        const OutboundIpResult(error: 'timeout'),
        const OutboundIpResult(url: 'https://api.country.is'),
        const OutboundIpResult(url: 'https://api.country.is', body: 'garbage'),
        const OutboundIpResult(
          url: 'https://unknown.example',
          body: 'ip=1.2.3.4',
        ),
        null,
      ];
      when(
        () => core.outboundIp(any()),
      ).thenAnswer((_) async => answers.removeAt(0));

      for (var attempt = 0; attempt < 5; attempt++) {
        expect(
          parseOutboundIp(await lookupOutboundIp(controller, 'HK-01')),
          isNull,
        );
      }
    });

    test('combines the returned IP with matching local country and ASN', () {
      final info = parseOutboundIp(
        OutboundIpResult.fromJson({
          'url': 'https://www.cloudflare.com/cdn-cgi/trace',
          'body': 'ip=8.8.8.8\n',
          'geo': {
            'ip': '8.8.8.8',
            'country-code': 'US',
            'organization': 'GOOGLE',
            'asn': 15169,
          },
        }),
      );

      expect(
        info,
        const IpInfo(
          ip: '8.8.8.8',
          countryCode: 'US',
          organization: 'GOOGLE',
          asn: 15169,
        ),
      );
    });

    test('preserves the online country when adding local ASN data', () {
      final info = parseOutboundIp(
        const OutboundIpResult(
          url: 'https://api.country.is',
          body: '{"ip":"1.1.1.1","country":"HK"}',
          geo: {
            'ip': '1.1.1.1',
            'country-code': 'AU',
            'organization': 'CLOUDFLARENET',
            'asn': 13335,
          },
        ),
      );

      expect(info?.countryCode, 'HK');
      expect(info?.asn, 13335);
    });

    test('a local result can recover an unsupported or malformed body', () {
      for (final url in ['https://unknown.example', 'https://api.country.is']) {
        final info = parseOutboundIp(
          OutboundIpResult(
            url: url,
            body: 'address=2001:4860:4860::8888',
            geo: const {
              'ip': '2001:4860:4860::8888',
              'country-code': 'US',
              'organization': 'GOOGLE',
              'asn': 15169,
            },
          ),
        );

        expect(info?.ip, '2001:4860:4860::8888');
        expect(info?.asn, 15169);
      }
    });

    test('never adds local metadata for a different address', () {
      final info = parseOutboundIp(
        const OutboundIpResult(
          url: 'https://api.country.is',
          body: '{"ip":"1.1.1.1","country":"AU"}',
          geo: {
            'ip': '8.8.8.8',
            'country-code': 'US',
            'organization': 'GOOGLE',
            'asn': 15169,
          },
        ),
      );

      expect(info, const IpInfo(ip: '1.1.1.1', countryCode: 'AU'));
    });
  });

  group('lookupIpLocation', () {
    test(
      'address fallbacks participate before location sources time out',
      () async {
        when(() => core.outboundIp(any())).thenAnswer((invocation) async {
          final params =
              invocation.positionalArguments.single as OutboundIpParams;
          expect(params.urls, containsAll(ipInfoSources.keys));
          expect(params.urls, containsAll(ipLocationSources.keys));
          return const OutboundIpResult(
            url: 'https://www.cloudflare.com/cdn-cgi/trace',
            body: 'ip=8.8.8.8\nloc=US\n',
            geo: {
              'ip': '8.8.8.8',
              'country-code': 'US',
              'organization': 'GOOGLE',
              'asn': 15169,
            },
          );
        });

        final location = await lookupIpLocation(controller, directOutbound);

        expect(location?.ip, '8.8.8.8');
        expect(location?.countryCode, 'US');
        expect(location?.org, 'GOOGLE');
        verify(() => core.outboundIp(any())).called(1);
      },
    );

    test('local City metadata fills an incomplete location response', () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => const OutboundIpResult(
          url: 'https://ipinfo.io/json',
          body: '{"ip":"81.2.69.142"}',
          geo: {
            'ip': '81.2.69.142',
            'country-code': 'GB',
            'region': '英格兰',
            'city': '伦敦',
            'organization': 'Example Network',
            'latitude': 51.5142,
            'longitude': -0.0931,
          },
        ),
      );

      final location = await lookupIpLocation(controller, directOutbound);

      expect(location?.countryCode, 'GB');
      expect(location?.region, '英格兰');
      expect(location?.city, '伦敦');
      expect(location?.org, 'Example Network');
      expect(location?.latitude, 51.5142);
    });

    test('online carrier and region take precedence over local fields', () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => const OutboundIpResult(
          url: 'https://ipinfo.io/json',
          body:
              '{"ip":"8.8.8.8","country":"US","region":"California","org":"Online Network"}',
          geo: {
            'ip': '8.8.8.8',
            'country-code': 'US',
            'region': 'Local Region',
            'organization': 'GOOGLE',
          },
        ),
      );

      final location = await lookupIpLocation(controller, directOutbound);

      expect(location?.region, 'California');
      expect(location?.org, 'Online Network');
    });

    test('reads the local carrier and place from IPIP', () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => OutboundIpResult(
          url: 'https://myip.ipip.net/json',
          body: jsonEncode({
            'ret': 'ok',
            'data': {
              'ip': '203.0.113.7',
              'location': ['中国', '广东', '深圳', '', '电信'],
            },
          }),
        ),
      );

      final location = await lookupIpLocation(controller, directOutbound);

      expect(location?.ip, '203.0.113.7');
      expect(location?.countryCode, 'CN');
      expect(location?.region, '广东');
      expect(location?.city, '深圳');
      expect(location?.org, '电信');
      final sent =
          verify(() => core.outboundIp(captureAny())).captured.single
              as OutboundIpParams;
      expect(sent.proxyName, directOutbound);
    });

    test('continues after malformed and incomplete winners', () async {
      final asked = <List<String>>[];
      final answers = [
        const OutboundIpResult(url: 'https://myip.ipip.net/json', body: 'bad'),
        const OutboundIpResult(
          url: 'https://ipinfo.io/json',
          body: '{"ip":"203.0.113.7","country":"CN"}',
        ),
        const OutboundIpResult(
          url: 'https://api.ip.sb/geoip',
          body: '{"ip":"203.0.113.7","country_code":"CN","isp":"电信"}',
        ),
      ];
      when(() => core.outboundIp(any())).thenAnswer((invocation) async {
        final params =
            invocation.positionalArguments.single as OutboundIpParams;
        asked.add(params.urls);
        return answers.removeAt(0);
      });

      final location = await lookupIpLocation(controller, directOutbound);

      expect(location?.org, '电信');
      expect(asked, hasLength(3));
      expect(asked[1], isNot(contains('https://myip.ipip.net/json')));
      expect(asked[2], isNot(contains('https://ipinfo.io/json')));
    });

    test('keeps a country-only fallback when carrier lookups fail', () async {
      final answers = [
        const OutboundIpResult(
          url: 'https://ipinfo.io/json',
          body: '{"ip":"203.0.113.7","country":"CN"}',
        ),
        const OutboundIpResult(error: 'timeout'),
      ];
      when(
        () => core.outboundIp(any()),
      ).thenAnswer((_) async => answers.removeAt(0));

      final location = await lookupIpLocation(controller, directOutbound);

      expect(location?.countryCode, 'CN');
      expect(location?.org, isNull);
    });

    test('rejects error documents without an address', () async {
      when(() => core.outboundIp(any())).thenAnswer(
        (_) async => const OutboundIpResult(
          url: 'https://ipinfo.io/json',
          body: '{"error":"rate limit"}',
        ),
      );

      expect(await lookupIpLocation(controller, directOutbound), isNull);
    });
  });

  group('lookupTargetLocation', () {
    test('puts an address to every provider at once', () async {
      final asked = <String>[];
      when(() => core.probe(any())).thenAnswer((invocation) async {
        final params = invocation.positionalArguments.single as ProbeParams;
        asked.add(params.url);
        // The plain-HTTP provider is the one that hangs on a network that
        // filters it. The answer has to come from the others without waiting
        // out its timeout first.
        if (params.url.contains('ip-api.com')) {
          return const ProbeResult(error: 'timeout');
        }
        return ProbeResult(
          statusCode: 200,
          body: jsonEncode({
            'ip': '198.51.100.4',
            'country_code': 'JP',
            'region': 'Tokyo',
            'city': 'Shinjuku',
          }),
        );
      });

      final location = await lookupTargetLocation(controller, '198.51.100.4');

      expect(location?.countryCode, 'JP');
      expect(location?.region, 'Tokyo');
      expect(
        asked.where((url) => url.contains('ipwho.is')),
        isNotEmpty,
        reason: 'the address takers are interchangeable and asked together',
      );
      expect(asked.where((url) => url.contains('api.ip.sb')), isNotEmpty);
    });

    test('puts a name to the one provider that reads one', () async {
      final asked = <String>[];
      when(() => core.probe(any())).thenAnswer((invocation) async {
        final params = invocation.positionalArguments.single as ProbeParams;
        asked.add(params.url);
        return const ProbeResult(
          statusCode: 200,
          body:
              '{"countryCode":"US","regionName":"California","city":"San Jose"}',
        );
      });

      final location = await lookupTargetLocation(controller, 'example.com');

      expect(location?.countryCode, 'US');
      expect(asked, hasLength(1));
      expect(asked.single, startsWith('http://ip-api.com/json/example.com'));
    });

    test('gives up when no provider names a place', () async {
      when(
        () => core.probe(any()),
      ).thenAnswer((_) async => const ProbeResult(statusCode: 500));

      expect(await lookupTargetLocation(controller, '203.0.113.9'), isNull);
    });
  });
}
