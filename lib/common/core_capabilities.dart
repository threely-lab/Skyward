import 'dart:io';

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
    !isRustCore(rustCore: rustCore) || key == DnsOverrideKey.nameserver;

bool supportsTunOverride(TunOverrideKey key, {bool? rustCore}) =>
    !isRustCore(rustCore: rustCore) || key == TunOverrideKey.mtu;

bool supportsNtp({bool? rustCore}) => !isRustCore(rustCore: rustCore);

bool supportsSniffer({bool? rustCore}) => !isRustCore(rustCore: rustCore);

bool supportsInboundAuthentication({bool? rustCore}) =>
    !isRustCore(rustCore: rustCore);

bool supportsHosts({bool? rustCore}) => !isRustCore(rustCore: rustCore);

bool supportsCoreGlobalUserAgent({bool? rustCore}) =>
    !isRustCore(rustCore: rustCore);

bool supportsProxyProviderHealthCheck({bool? rustCore}) =>
    !isRustCore(rustCore: rustCore);

bool supportsProxyProviderOverride({bool? rustCore}) =>
    !isRustCore(rustCore: rustCore);

bool supportsExternalProviderMutation({bool? rustCore}) =>
    !isRustCore(rustCore: rustCore);

const defaultRustNameservers = ['223.5.5.5', '8.8.8.8'];

final _dnsSocketAddress = RegExp(r'^(?:\[([^\]]+)\]|([^:]+)):([0-9]+)$');

bool supportsDnsServer(String server, {bool? rustCore}) {
  if (!isRustCore(rustCore: rustCore)) return true;
  if (server.contains('%')) return false;
  if (InternetAddress.tryParse(server) != null) return true;
  final match = _dnsSocketAddress.firstMatch(server);
  if (match == null) return false;
  final address = InternetAddress.tryParse(match[1] ?? match[2]!);
  final port = int.tryParse(match[3]!);
  return address != null &&
      address.type ==
          (match[1] == null
              ? InternetAddressType.IPv4
              : InternetAddressType.IPv6) &&
      port != null &&
      port > 0 &&
      port <= 65535;
}
