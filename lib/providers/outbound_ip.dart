import 'package:skyward/common/outbound_direct.dart';
import 'package:skyward/common/service_probe.dart';
import 'package:skyward/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'core.dart';
import 'route_state.dart';
import 'routed_probe.dart';

part 'generated/outbound_ip.g.dart';

/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.
@Riverpod(keepAlive: true)
class OutboundIpProbe extends _$OutboundIpProbe
    with RoutedProbe<String, IpInfo> {
  @override
  RoutedProbeState<String, IpInfo> build() => buildProbe();

  @override
  Future<Map<String, ProbeAnswer<IpInfo>>> probe(
    String target,
    RouteState route,
  ) async {
    final proxyName = target == routedOutbound && !route.proxied
        ? directOutbound
        : target;
    OutboundIpResult? result;
    try {
      result = await lookupOutboundIp(
        ref.read(coreHandlerProvider),
        proxyName,
      );
    } catch (_) {
      if (proxyName != directOutbound) rethrow;
    }
    // Before the tunnel starts (or when its Core process has just died) the
    // method channel has nothing to route through and hands back null. The
    // upstream client still shows the device's own exit address in that state,
    // so fall back to a direct probe over the host's network stack. Only the
    // DIRECT case is eligible: a routed answer must come from the Core, and
    // showing a local address under a proxy target would be a lie.
    if (proxyName == directOutbound && parseOutboundIp(result) == null) {
      result = await lookupOutboundIpDirect();
    }
    final value = parseOutboundIp(result);
    final chains = result?.chains ?? const <String>[];
    final exit = chains.firstOrNull;
    return {
      target: ProbeAnswer(
        value: value,
        coreEpoch: result?.coreEpoch,
        picksVersion: result?.picksVersion,
        chains: chains,
      ),
      // A node leaves through the same address whatever it is asked for.
      if (value != null && exit != null && exit != target)
        exit: ProbeAnswer(
          value: value,
          coreEpoch: result?.coreEpoch,
          picksVersion: result?.picksVersion,
          chains: [exit],
        ),
    };
  }
}
