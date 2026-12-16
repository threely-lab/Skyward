import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

Future<YamlMap> _config({
  Map<String, dynamic> raw = const {},
  ProfileOverrides overrides = const ProfileOverrides(),
  PatchClashConfig patch = const PatchClashConfig(),
  List<String> authentication = const [],
  Map<String, dynamic> injectedProxyProviders = const {},
}) async {
  final result = await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: '/profiles',
      profileId: 1,
      rawConfig: raw,
      realPatchConfig: patch,
      overrides: overrides,
      appendSystemDns: true,
      authentication: authentication,
      keepEmptyDnsOverrides: true,
      proxyGroups: const [],
      rules: const [],
      addedRules: const [],
      defaultUA: 'Skyward-Test',
      injectedProxyProviders: injectedProxyProviders,
    ),
  );
  return loadYaml(result.yaml) as YamlMap;
}

void main() {
  test('generates hosts and core UA only for the default core', () async {
    final config = await _config(
      patch: const PatchClashConfig(
        globalUa: 'app-agent',
        hosts: {'app.example': '192.0.2.2'},
      ),
      raw: {
        'hosts': <String, dynamic>{
          'profile.example': ['192.0.2.1'],
        },
        'global-ua': 'profile-agent',
      },
    );
    if (isRustCore()) {
      expect(config.containsKey('hosts'), isFalse);
      expect(config.containsKey('global-ua'), isFalse);
    } else {
      expect(config['hosts'], {
        'profile.example': ['192.0.2.1'],
        'app.example': '192.0.2.2',
      });
      expect(config['global-ua'], 'app-agent');
    }
  });

  test(
    'provider options follow core support for imported and injected data',
    () async {
      const healthCheck = {
        'enable': true,
        'url': 'https://probe.example',
        'interval': 300,
      };
      const proxyOverride = {'additional-prefix': 'test-', 'udp': false};
      Map<String, dynamic> provider(String type) => {
        'type': type,
        'url': 'https://subscription.example',
        'path': '/cache/sub',
        'interval': 3600,
        'filter': 'HK',
        'exclude-filter': 'expired',
        'exclude-type': 'http',
        'payload': [
          {'name': 'HK', 'type': 'direct'},
        ],
        'health-check': {...healthCheck},
        'override': {...proxyOverride},
      };
      final config = await _config(
        raw: {
          'proxy-providers': {
            'remote': provider('http'),
            'local': provider('file'),
            'inline': provider('inline'),
          },
          'rule-providers': {
            'rules': {
              'type': 'inline',
              'interval': 600,
              'payload': ['example.org'],
            },
          },
        },
        injectedProxyProviders: {'injected': provider('file')},
      );
      final providers = config['proxy-providers'] as YamlMap;
      expect(
        providers.keys,
        unorderedEquals(['remote', 'local', 'inline', 'injected']),
      );
      for (final value in providers.values) {
        final item = value as YamlMap;
        expect(item['filter'], 'HK');
        expect(item['exclude-filter'], 'expired');
        expect(item['exclude-type'], 'http');
        expect(item['interval'], 3600);
        expect(item['payload'], [
          {'name': 'HK', 'type': 'direct'},
        ]);
        if (isRustCore()) {
          expect(item.containsKey('health-check'), isFalse);
          expect(item.containsKey('override'), isFalse);
        } else {
          expect(item['health-check'], healthCheck);
          expect(item['override'], proxyOverride);
        }
      }
      expect(providers['injected']['path'], '/cache/sub');
      expect(config['rule-providers']['rules']['interval'], 600);
    },
  );

  group('Rust generated profiles', () {
    test(
      'uses effective plain DNS defaults without mihomo-only baseline',
      () async {
        final config = await _config();
        expect(config['dns'], {'nameserver': defaultRustNameservers});
        expect(config.containsKey('ntp'), isFalse);
        expect(config.containsKey('sniffer'), isFalse);
        expect(config.containsKey('global-ua'), isFalse);
      },
    );

    test('does not add unsupported inbound authentication', () async {
      final config = await _config(authentication: const ['user:pass']);
      expect(config['authentication'], isEmpty);
    });

    test(
      'keeps a profile nameserver even when its DNS enable is false',
      () async {
        final config = await _config(
          raw: {
            'dns': {
              'enable': false,
              'nameserver': ['9.9.9.9'],
            },
          },
        );
        expect(config['dns']['nameserver'], ['9.9.9.9']);
      },
    );

    test(
      'filters saved unsupported DNS keys and encrypted upstreams',
      () async {
        final config = await _config(
          overrides: ProfileOverrides(
            dns: const Dns(
              nameserver: ['https://dns.google/dns-query', '1.1.1.1:5353'],
            ),
            dnsOverrideKeys: DnsOverrideKey.values.toSet(),
          ),
        );
        expect(config['dns'], {
          'nameserver': ['1.1.1.1:5353'],
        });
      },
    );

    test('an unusable saved override keeps the profile nameserver', () async {
      for (final servers in [
        <String>[],
        ['https://dns.google/dns-query'],
      ]) {
        final config = await _config(
          raw: {
            'dns': {
              'nameserver': ['9.9.9.9'],
            },
          },
          overrides: ProfileOverrides(
            dns: Dns(nameserver: servers),
            dnsOverrideKeys: const {DnsOverrideKey.nameserver},
          ),
        );
        expect(config['dns']['nameserver'], ['9.9.9.9']);
      }
    });

    test('writes MTU without ignored GSO and congestion overrides', () async {
      final config = await _config(
        overrides: const ProfileOverrides(
          tun: ProfileTun(mtu: 1400, gso: true, congestionController: 'bbr'),
          tunOverrideKeys: {
            TunOverrideKey.mtu,
            TunOverrideKey.gso,
            TunOverrideKey.congestionController,
          },
          ntp: Ntp(enable: true),
          ntpOverrideKeys: {NtpOverrideKey.enable},
          sniffer: Sniffer(enable: true),
          snifferOverrideKeys: {SnifferOverrideKey.enable},
        ),
      );
      expect(config['tun']['mtu'], 1400);
      expect(config['tun'].containsKey('gso'), isFalse);
      expect(config['tun'].containsKey('congestion-controller'), isFalse);
      expect(config.containsKey('ntp'), isFalse);
      expect(config.containsKey('sniffer'), isFalse);
    });

    test('does not rewrite imported NTP or ignored TUN fields', () async {
      const ntp = {'enable': true, 'server': 'time.example.org'};
      final config = await _config(
        raw: {
          'ntp': ntp,
          'tun': {'gso': false, 'congestion-controller': 'cubic'},
        },
        overrides: const ProfileOverrides(
          ntp: Ntp(server: 'other.example.org'),
          ntpOverrideKeys: {NtpOverrideKey.server},
          tun: ProfileTun(gso: true, congestionController: 'bbr'),
          tunOverrideKeys: {
            TunOverrideKey.gso,
            TunOverrideKey.congestionController,
          },
        ),
      );
      expect(config['ntp'], ntp);
      expect(config['tun']['gso'], false);
      expect(config['tun']['congestion-controller'], 'cubic');
    });
  }, skip: !isRustCore());
}
