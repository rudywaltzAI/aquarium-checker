import 'dart:convert';

import 'package:aquarium_checker/eheim/finder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recognises private IPv4 addresses', () {
    expect(isPrivateIPv4('192.168.1.20'), isTrue);
    expect(isPrivateIPv4('10.0.0.5'), isTrue);
    expect(isPrivateIPv4('172.20.1.1'), isTrue);
    expect(isPrivateIPv4('172.32.1.1'), isFalse);
    expect(isPrivateIPv4('100.64.0.1'), isFalse);
    expect(isPrivateIPv4('fe80::1'), isFalse);
  });

  test('recognises EHEIM frames', () {
    expect(isEheimFrame(jsonEncode({'title': 'MESH_NETWORK'})), isTrue);
    expect(
      isEheimFrame(
        jsonEncode([
          {'title': 'USRDTA'},
        ]),
      ),
      isTrue,
    );
    expect(isEheimFrame(jsonEncode({'title': 'FEEDER_DATA'})), isTrue);
    expect(isEheimFrame(jsonEncode({'title': 'OTHER'})), isFalse);
    expect(isEheimFrame('<html>'), isFalse);
  });

  test('scans the phone subnet, skipping the phone itself', () async {
    final finder = EheimFinder(
      localAddresses: () async => ['192.168.18.7', '100.70.1.2'],
      probe: (_) async => false,
    );
    final hosts = await finder.candidates();
    expect(hosts, hasLength(253));
    expect(hosts, contains('192.168.18.1'));
    expect(hosts, contains('192.168.18.254'));
    expect(hosts, isNot(contains('192.168.18.7')));
    expect(hosts.any((h) => h.startsWith('100.')), isFalse);
  });

  test('returns the hosts that answer as EHEIM devices', () async {
    final progress = <int>[];
    final finder = EheimFinder(
      localAddresses: () async => ['192.168.1.2'],
      probe: (host) async {
        if (host == '192.168.1.50') throw Exception('reset');
        return host == '192.168.1.143' || host == '192.168.1.9';
      },
    );
    final found = await finder.find(
      onProgress: (done, _) => progress.add(done),
    );
    expect(found, ['192.168.1.9', '192.168.1.143']);
    expect(progress.last, 253);
  });

  test('stops when the local network is not allowed', () async {
    var probed = false;
    final finder = EheimFinder(
      localAddresses: () async => ['192.168.0.10'],
      localNetworkAccess: () async => false,
      probe: (_) async => probed = true,
    );
    await expectLater(
      finder.find(),
      throwsA(isA<LocalNetworkDeniedException>()),
    );
    expect(probed, isFalse);
  });
}
