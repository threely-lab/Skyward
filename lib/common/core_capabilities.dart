import 'package:skyward/common/constant.dart';
import 'package:skyward/enum/enum.dart';

bool isRustCore({bool? rustCore}) => rustCore ?? buildChannel == 'rust';

const _rustRuleActions = {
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
};

const _rustRuleTargets = {'DIRECT', 'REJECT', 'GLOBAL'};

bool supportsRuleAction(RuleAction action, {bool? rustCore}) =>
    !isRustCore(rustCore: rustCore) || _rustRuleActions.contains(action);

bool supportsRuleType(String value, {bool? rustCore}) => RuleAction.values.any(
  (action) =>
      action.value == value && supportsRuleAction(action, rustCore: rustCore),
);

List<RuleAction> availableRuleActions({bool? rustCore}) =>
    RuleAction.values.where((action) {
      return supportsRuleAction(action, rustCore: rustCore);
    }).toList();

List<RuleAction> availableAddedRuleActions({bool? rustCore}) =>
    RuleAction.addedRuleActions.where((action) {
      return supportsRuleAction(action, rustCore: rustCore);
    }).toList();

List<String> availableRuleTargets({bool withGlobal = true, bool? rustCore}) {
  if (!isRustCore(rustCore: rustCore)) {
    return withGlobal ? RuleTarget.ruleTargetNames : RuleTarget.baseTargetNames;
  }
  return ['DIRECT', 'REJECT', if (withGlobal) 'GLOBAL'];
}

bool supportsRuleTarget(String target, {bool? rustCore}) =>
    !isRustCore(rustCore: rustCore) || _rustRuleTargets.contains(target);

bool supportsDnsOverride(DnsOverrideKey key, {bool? rustCore}) =>
    !isRustCore(rustCore: rustCore) ||
    const {
      DnsOverrideKey.enable,
      DnsOverrideKey.enhancedMode,
      DnsOverrideKey.defaultNameserver,
      DnsOverrideKey.nameserver,
      DnsOverrideKey.fallback,
      DnsOverrideKey.fakeIpRange,
    }.contains(key);

bool supportsTunOverride(TunOverrideKey key, {bool? rustCore}) =>
    !isRustCore(rustCore: rustCore) ||
    const {
      TunOverrideKey.mtu,
      TunOverrideKey.gso,
      TunOverrideKey.congestionController,
    }.contains(key);

bool supportsSniffer({bool? rustCore}) => !isRustCore(rustCore: rustCore);
