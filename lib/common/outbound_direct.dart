import 'dart:convert';

import 'package:skyward/common/constant.dart';
import 'package:skyward/common/secure_client.dart';
import 'package:skyward/common/service_probe.dart';
import 'package:skyward/models/models.dart';

/// Looks the device's public address up with the host's own network stack,
/// bypassing the Core entirely.
///
/// The Core-backed [lookupOutboundIp] cannot answer before the tunnel is up:
/// the method channel has no live Core to route the request through, so it
/// returns null and the status card reads "Check failed". The upstream client
/// still shows the local exit address in that state because it probes directly.
/// This is that direct probe. It reuses [ipInfoSources] and [parseOutboundIp]
/// so the answer is byte-for-byte the shape the Core path would have produced,
/// and it never inherits the app proxy (there is nothing listening yet).
///
/// Returns null when every source fails, leaving the caller to show its own
/// failure state. Kept separate from [lookupOutboundIp] so Core-path tests and
/// callers are unaffected.
Future<OutboundIpResult?> lookupOutboundIpDirect({
  List<String>? urls,
  Duration timeout = outboundIpTimeoutDuration,
}) async {
  final sources = urls ?? [
    'https://myip.ipip.net/json',
    ...ipInfoSources.keys,
  ];
  final watch = Stopwatch()..start();
  final client = createSecureDirectClient();
  try {
    for (final url in sources) {
      final left = timeout - watch.elapsed;
      if (left <= Duration.zero) break;
      try {
        final request = await client.getUrl(Uri.parse(url)).timeout(left);
        request.headers.set('User-Agent', browserUa);
        final response = await request.close().timeout(left);
        if (response.statusCode != 200) {
          await response.drain<void>();
          continue;
        }
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(left);
        // Only accept an answer the shared parser can turn into an address;
        // a 200 with an unrelated body is not an exit IP.
        final candidate = OutboundIpResult(url: url, body: body);
        if (parseOutboundIp(candidate) != null) {
          return candidate;
        }
      } catch (_) {
        // A dead source simply yields to the next one.
      }
    }
  } finally {
    client.close();
  }
  return null;
}
