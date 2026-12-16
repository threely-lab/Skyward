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
