import 'package:skyward/common/core_capabilities.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Rust core capabilities', () {
    test('offers only rule actions and targets the core parses', () {
      expect(
        availableRuleActions(rustCore: true),
        containsAll({
          RuleAction.DOMAIN,
          RuleAction.DOMAIN_SUFFIX,
          RuleAction.DOMAIN_KEYWORD,
          RuleAction.DOMAIN_REGEX,
          RuleAction.DOMAIN_WILDCARD,
          RuleAction.GEOSITE,
          RuleAction.IP_CIDR,
          RuleAction.IP_CIDR6,
          RuleAction.IP_SUFFIX,
          RuleAction.GEOIP,
          RuleAction.DST_PORT,
          RuleAction.RULE_SET,
          RuleAction.MATCH,
        }),
      );
      expect(availableRuleActions(rustCore: true), hasLength(13));
      expect(availableRuleTargets(rustCore: true), [
        'DIRECT',
        'REJECT',
        'GLOBAL',
      ]);
      expect(availableRuleTargets(withGlobal: false, rustCore: true), [
        'DIRECT',
        'REJECT',
      ]);
      expect(availableRuleActions(rustCore: false), RuleAction.values);
      expect(availableRuleTargets(rustCore: false), RuleTarget.ruleTargetNames);
      expect(supportsRuleType('AND', rustCore: true), isFalse);
      expect(supportsRuleType('MATCH', rustCore: true), isTrue);
      expect(supportsRuleType('AND', rustCore: false), isTrue);
    });

    test('reports inbound authentication only for the default core', () {
      expect(supportsInboundAuthentication(rustCore: true), isFalse);
      expect(supportsInboundAuthentication(rustCore: false), isTrue);
      expect(
        const PatchClashConfig()
            .toUpdateParams(
              authentication: ['user:pass'],
              skipCertVerify: false,
            )
            .authentication,
        isRustCore() ? isEmpty : equals(['user:pass']),
      );
    });

    test('limits DNS, TUN, NTP and sniffer overrides to consumed settings', () {
      expect(
        DnsOverrideKey.values
            .where((key) => supportsDnsOverride(key, rustCore: true))
            .toSet(),
        {DnsOverrideKey.nameserver},
      );
      expect(
        TunOverrideKey.values
            .where((key) => supportsTunOverride(key, rustCore: true))
            .toSet(),
        {TunOverrideKey.mtu},
      );
      expect(supportsNtp(rustCore: true), isFalse);
      expect(supportsNtp(rustCore: false), isTrue);
      expect(supportsSniffer(rustCore: true), isFalse);
      expect(supportsSniffer(rustCore: false), isTrue);
      expect(supportsHosts(rustCore: true), isFalse);
      expect(supportsHosts(rustCore: false), isTrue);
      expect(supportsCoreGlobalUserAgent(rustCore: true), isFalse);
      expect(supportsCoreGlobalUserAgent(rustCore: false), isTrue);
      expect(
        DnsOverrideKey.values.every(
          (key) => supportsDnsOverride(key, rustCore: false),
        ),
        isTrue,
      );
      expect(
        TunOverrideKey.values.every(
          (key) => supportsTunOverride(key, rustCore: false),
        ),
        isTrue,
      );
    });

    test('reports provider probes and overrides only for the default core', () {
      expect(supportsExternalProviderMutation(rustCore: true), isFalse);
      expect(supportsExternalProviderMutation(rustCore: false), isTrue);
      expect(supportsProxyProviderHealthCheck(rustCore: true), isFalse);
      expect(supportsProxyProviderHealthCheck(rustCore: false), isTrue);
      expect(supportsProxyProviderOverride(rustCore: true), isFalse);
      expect(supportsProxyProviderOverride(rustCore: false), isTrue);
    });

    test('accepts only numeric plain DNS upstreams for Rust', () {
      for (final server in [
        '1.1.1.1',
        '1.1.1.1:5353',
        '2606:4700:4700::1111',
        '[2606:4700:4700::1111]:53',
        '[::1]:65535',
      ]) {
        expect(
          supportsDnsServer(server, rustCore: true),
          isTrue,
          reason: server,
        );
      }
      for (final server in [
        '',
        'dns.google',
        'dns.google:53',
        'https://dns.google/dns-query',
        'tls://1.1.1.1',
        'quic://1.1.1.1',
        'udp://1.1.1.1',
        'system://',
        'dhcp://eth0',
        '1.1.1.1#DIRECT',
        '1.1.1.1:0',
        '1.1.1.1:65536',
        '[1.1.1.1]:53',
        '[::1]',
        '1.1.1.1:abc',
        '1.1.1.1:53/path',
        ' 1.1.1.1',
      ]) {
        expect(
          supportsDnsServer(server, rustCore: true),
          isFalse,
          reason: server,
        );
        expect(
          supportsDnsServer(server, rustCore: false),
          isTrue,
          reason: server,
        );
      }
    });

    test('reports unsupported actions and targets in saved custom rules', () {
      expect(
        customRuleIssues(
          Rule.parse('AND,((NETWORK,UDP)),DIRECT'),
          const CustomProfileData(),
          rustCore: true,
        ),
        const [CustomIssue.unsupportedRustRule('AND')],
      );
      expect(
        customRuleIssues(
          Rule.parse('DOMAIN,example.org,Some Group'),
          const CustomProfileData(),
          rustCore: true,
        ),
        const [CustomIssue.unsupportedRustRule('Some Group')],
      );
      expect(
        customRuleIssues(
          Rule.parse('AND,((NETWORK,UDP)),DIRECT'),
          const CustomProfileData(),
          rustCore: false,
        ),
        isNot(contains(const CustomIssue.unsupportedRustRule('AND'))),
      );
    });
  });
}
