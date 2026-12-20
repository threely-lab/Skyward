import 'package:skyward/common/common.dart';
import 'package:skyward/common/outbound_direct.dart';
import 'package:skyward/common/service_probe.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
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
  bool canProbeWithoutLiveRoute(String target, RouteState route) =>
      System().isAndroid &&
      ref.read(initProvider) &&
      (target == routedOutbound || target == directOutbound);

  @override
  Future<Map<String, ProbeAnswer<IpInfo>>> probe(
    String target,
    RouteState route,
  ) async {
    final proxyName = target == routedOutbound && (!route.live || !route.proxied)
        ? directOutbound
        : target;
    OutboundIpResult? result;
    var hostOnly = false;
    var hostProbeAttempted = false;
    final canUseHostFallback =
        System().isAndroid &&
        (target == routedOutbound || proxyName == directOutbound);
    if (System().isAndroid &&
        proxyName == directOutbound &&
        (!route.live || !route.proxied)) {
      hostProbeAttempted = true;
      result = await lookupOutboundIpDirect();
      hostOnly = true;
    } else {
      try {
        result = await lookupOutboundIp(
          ref.read(coreHandlerProvider),
          proxyName,
        );
      } catch (error) {
        if (!canUseHostFallback) rethrow;
        commonPrint.log(
          'outbound IP Core probe exception: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
      if (canUseHostFallback &&
          (result == null ||
              (target == routedOutbound && result?.error != null))) {
        hostProbeAttempted = true;
        result = await lookupOutboundIpDirect();
        hostOnly = !route.live;
      }
    }
    if (hostProbeAttempted) {
      commonPrint.log(
        'outbound IP host probe ${hostOnly ? 'succeeded via ${result!.url}' : 'failed'}',
        logLevel: hostOnly ? LogLevel.info : LogLevel.warning,
      );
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
        hostOnly: hostOnly,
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
