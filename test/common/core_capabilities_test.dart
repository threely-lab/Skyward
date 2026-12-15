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

    test('limits DNS, TUN and sniffer overrides to consumed settings', () {
      expect(
        DnsOverrideKey.values
            .where((key) => supportsDnsOverride(key, rustCore: true))
            .toSet(),
        {
          DnsOverrideKey.enable,
          DnsOverrideKey.enhancedMode,
          DnsOverrideKey.defaultNameserver,
          DnsOverrideKey.nameserver,
          DnsOverrideKey.fallback,
          DnsOverrideKey.fakeIpRange,
        },
      );
      expect(
        TunOverrideKey.values
            .where((key) => supportsTunOverride(key, rustCore: true))
            .toSet(),
        {
          TunOverrideKey.mtu,
          TunOverrideKey.gso,
          TunOverrideKey.congestionController,
        },
      );
      expect(supportsSniffer(rustCore: true), isFalse);
      expect(supportsSniffer(rustCore: false), isTrue);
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
