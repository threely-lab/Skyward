import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef HostLookup = Future<List<InternetAddress>> Function(String host);

const _systemLookupTimeout = Duration(seconds: 3);
const _dohQueryTimeout = Duration(seconds: 3);

class _DohEndpoint {
  const _DohEndpoint(this.host, this.address, this.path);

  final String host;
  final String address;
  final String path;
}

/// Domestic resolvers, pinned to their addresses so the fallback does not
/// depend on the system resolver that just failed.
const _dohEndpoints = [
  _DohEndpoint('doh.pub', '1.12.12.12', '/dns-query'),
  _DohEndpoint('dns.alidns.com', '223.5.5.5', '/resolve'),
];

class _DirectOverrides extends HttpOverrides {}

class ResolvedHost {
  const ResolvedHost(this.addresses, {required this.usedDoh});

  final List<InternetAddress> addresses;
  final bool usedDoh;
}

/// Resolves [host] through the system resolver first, then falls back to DoH.
/// Direct requests made before the app's proxy is running can hit an ISP DNS
/// that refuses, drops or poisons the lookup; DoH gets the address out anyway.
class HostResolver {
  HostResolver({
    HostLookup? systemLookup,
    HostLookup? dohLookup,
    Duration systemTimeout = _systemLookupTimeout,
  }) : _systemLookup = systemLookup ?? _systemLookupDefault,
       _dohLookup = dohLookup ?? lookupDoh,
       _systemTimeout = systemTimeout;

  final HostLookup _systemLookup;
  final HostLookup _dohLookup;
  final Duration _systemTimeout;

  Future<ResolvedHost> resolve(String host) async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return ResolvedHost([literal], usedDoh: false);
    try {
      final addresses = await _systemLookup(host).timeout(_systemTimeout);
      if (addresses.isNotEmpty) {
        return ResolvedHost(addresses, usedDoh: false);
      }
    } on SocketException {
      // The system resolver could not answer; try DoH below.
    } on TimeoutException {
      // A blocked resolver can hang; try DoH below.
    }
    return ResolvedHost(await resolveDoh(host), usedDoh: true);
  }

  Future<List<InternetAddress>> resolveDoh(String host) async {
    try {
      final addresses = await _dohLookup(host);
      if (addresses.isNotEmpty) return addresses;
    } catch (_) {
      // Report the host-lookup failure callers already understand.
    }
    throw SocketException("Failed host lookup: '$host'");
  }
}

Future<List<InternetAddress>> _systemLookupDefault(String host) =>
    InternetAddress.lookup(host);

/// Resolves [host] over DoH using fixed bootstrap addresses for the resolvers.
Future<List<InternetAddress>> lookupDoh(String host) async {
  for (final endpoint in _dohEndpoints) {
    try {
      for (final type in const ['A', 'AAAA']) {
        final addresses = await _queryDoh(endpoint, host, type);
        if (addresses.isNotEmpty) return addresses;
      }
    } catch (_) {
      // Try the next resolver, then report the host-lookup failure.
    }
  }
  throw SocketException("Failed host lookup: '$host'");
}

Future<List<InternetAddress>> _queryDoh(
  _DohEndpoint endpoint,
  String host,
  String type,
) async {
  final client = HttpOverrides.runWithHttpOverrides(
    () => HttpClient()..connectionTimeout = _dohQueryTimeout,
    _DirectOverrides(),
  );
  try {
    final address = InternetAddress(endpoint.address);
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      final socket = await Socket.connect(
        address,
        443,
        timeout: _dohQueryTimeout,
      );
      try {
        final secure = await SecureSocket.secure(socket, host: endpoint.host);
        return ConnectionTask.fromSocket(Future.value(secure), () {});
      } catch (_) {
        socket.destroy();
        rethrow;
      }
    };
    final uri = Uri.https(endpoint.host, endpoint.path, {
      'name': host,
      'type': type,
    });
    return await _sendDohQuery(client, uri).timeout(_dohQueryTimeout);
  } finally {
    client.close(force: true);
  }
}

Future<List<InternetAddress>> _sendDohQuery(HttpClient client, Uri uri) async {
  final request = await client.getUrl(uri);
  request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
  final response = await request.close();
  final body = await response.transform(utf8.decoder).join();
  if (response.statusCode != HttpStatus.ok) {
    throw HttpException(
      'DoH query failed with HTTP ${response.statusCode}',
      uri: uri,
    );
  }
  return parseDohAddresses(body);
}

/// Extracts the address records from a DNS-over-HTTPS JSON answer.
List<InternetAddress> parseDohAddresses(String body) {
  final json = jsonDecode(body);
  if (json is! Map) return const [];
  final answers = json['Answer'];
  if (answers is! List) return const [];
  final addresses = <InternetAddress>[];
  final seen = <String>{};
  for (final answer in answers) {
    if (answer is! Map) continue;
    final type = answer['type'];
    if (type != 1 && type != 28) continue;
    final data = answer['data'];
    if (data is! String) continue;
    final address = InternetAddress.tryParse(data);
    if (address == null || !seen.add(address.address)) continue;
    addresses.add(address);
  }
  return addresses;
}
