import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'protocol.dart';

/// Asks for access to the local network. Returns whether it is allowed.
typedef LocalNetworkAccess = Future<bool> Function();

Future<bool> _alwaysAllowed() async => true;

/// Checks whether an EHEIM digital device answers at [host].
typedef EheimProbe = Future<bool> Function(String host);

/// Lists the IPv4 addresses of this phone or computer on the local network.
typedef LocalAddresses = Future<List<String>> Function();

/// Finds EHEIM digital devices on the local network without mDNS.
///
/// `eheimdigital.local` is resolved over multicast, which many Android phones
/// and Wi-Fi extenders or mesh systems (for example when the phone is on
/// 5 GHz and the devices on 2.4 GHz) do not pass on. This scans the device's
/// own /24 subnet instead and asks every address that answers on port 80
/// whether it speaks the EHEIM protocol.
class EheimFinder {
  EheimFinder({
    EheimProbe? probe,
    LocalAddresses? localAddresses,
    this.parallel = 32,
    LocalNetworkAccess? localNetworkAccess,
  }) : _probe = probe ?? probeEheim,
       _localAddresses = localAddresses ?? _ownAddresses,
       _localNetworkAccess = localNetworkAccess ?? _alwaysAllowed;

  final LocalNetworkAccess _localNetworkAccess;

  final EheimProbe _probe;
  final LocalAddresses _localAddresses;
  final int parallel;

  /// The addresses that would be scanned: every host of each private /24
  /// subnet this machine is on, except the machine itself.
  Future<List<String>> candidates() async {
    final own = (await _localAddresses()).where(isPrivateIPv4).toList();
    final hosts = <String>{};
    for (final address in own) {
      final prefix = address.substring(0, address.lastIndexOf('.'));
      for (var i = 1; i < 255; i++) {
        final host = '$prefix.$i';
        if (!own.contains(host)) hosts.add(host);
      }
    }
    return hosts.toList();
  }

  /// Returns the addresses of the EHEIM devices found. [onProgress] gets the
  /// number of addresses checked and the total. Throws
  /// [LocalNetworkDeniedException] if the app may not use the local network.
  Future<List<String>> find({
    void Function(int done, int total)? onProgress,
  }) async {
    if (!await _localNetworkAccess()) throw const LocalNetworkDeniedException();
    final hosts = await candidates();
    final found = <String>[];
    var next = 0;
    var done = 0;
    onProgress?.call(0, hosts.length);
    Future<void> worker() async {
      while (next < hosts.length) {
        final host = hosts[next++];
        bool ok;
        try {
          ok = await _probe(host);
        } on Object {
          ok = false;
        }
        if (ok) found.add(host);
        onProgress?.call(++done, hosts.length);
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    found.sort((a, b) => _lastOctet(a).compareTo(_lastOctet(b)));
    return found;
  }
}

/// The user has not allowed the app to use the local network.
class LocalNetworkDeniedException implements Exception {
  const LocalNetworkDeniedException();

  @override
  String toString() => 'Not allowed to reach devices on the local network.';
}

int _lastOctet(String ip) => int.tryParse(ip.split('.').last) ?? 0;

/// Whether [address] is an IPv4 address of a private (home) network.
bool isPrivateIPv4(String address) {
  final parts = address.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
    return false;
  }
  final a = parts[0]!, b = parts[1]!;
  return a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
}

/// Whether [message] is a frame an EHEIM digital device sends.
bool isEheimFrame(Object? message) {
  final Object? decoded;
  try {
    decoded = jsonDecode(
      message is String ? message : utf8.decode(message as List<int>),
    );
  } on Object {
    return false;
  }
  final messages = decoded is List ? decoded : [decoded];
  return messages.any(
    (m) =>
        m is Map &&
        (const {'MESH_NETWORK', 'USRDTA'}.contains(m['title']) ||
            EheimDeviceType.fromDataTitle(m['title']) != null),
  );
}

Future<List<String>> _ownAddresses() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  return [
    for (final interface in interfaces)
      for (final address in interface.addresses)
        if (!address.isLoopback) address.address,
  ];
}

/// Checks [host] for an EHEIM digital device: a quick TCP check of port 80,
/// then a WebSocket on `/ws` that must send an EHEIM message.
Future<bool> probeEheim(String host) async {
  try {
    final socket = await Socket.connect(
      host,
      80,
      timeout: const Duration(milliseconds: 800),
    );
    socket.destroy();
  } on Object {
    return false;
  }
  WebSocket? ws;
  try {
    ws = await WebSocket.connect('ws://$host/ws')
        .timeout(const Duration(seconds: 3));
    ws.add(
      jsonEncode({'title': 'GET_MESH_NETWORK', 'to': 'MASTER', 'from': 'USER'}),
    );
    await ws.firstWhere(isEheimFrame).timeout(const Duration(seconds: 4));
    return true;
  } on Object {
    return false;
  } finally {
    unawaited(ws?.close());
  }
}
