import 'dart:io';

import 'package:aquarium_checker/eheim/hub.dart';
import 'package:aquarium_checker/eheim/networks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  test(
    'keeps running in the background when asked, and remembers it',
    () async {
      final background = FakeBackground();
      final store = MemoryEheimStore(['10.0.0.7']);
      final connection = FakeConnection();
      final networks = EheimNetworks(
        store: store,
        hubFactory: (host) => fakeHub(connection, host: host),
        background: background,
      );
      addTearDown(networks.dispose);
      await networks.restore();
      expect(background.calls, isEmpty);

      await networks.setKeepRunning(true);
      expect(store.keepRunning, isTrue);
      expect(background.calls, ['ask', 'show Watching your filters']);

      // A pause takes over the notification, and gives it back.
      connection.receive(usrdta());
      await pumpEventQueue();
      networks.hubs.single.pauseFilter(filterMac, const Duration(minutes: 30));
      expect(
        background.calls.last,
        startsWith('show Living room filter paused'),
      );
      networks.hubs.single.resumeFilter(filterMac);
      expect(background.calls.last, 'show Watching your filters');

      await networks.setKeepRunning(false);
      expect(store.keepRunning, isFalse);
      expect(background.calls.last, 'stop');
    },
  );

  test('starts watching on launch if it was on', () async {
    final background = FakeBackground();
    final networks = EheimNetworks(
      store: MemoryEheimStore(['10.0.0.7'])..keepRunning = true,
      hubFactory: (host) => fakeHub(FakeConnection(), host: host),
      background: background,
    );
    addTearDown(networks.dispose);
    await networks.restore();
    expect(networks.keepRunning, isTrue);
    expect(background.calls, ['ask', 'show Watching your filters']);
  });

  testWidgets('reconnects a lost saved network by itself', (tester) async {
    final connections = <FakeConnection>[];
    final networks = EheimNetworks(
      store: MemoryEheimStore(['10.0.0.7']),
      hubFactory: (host) => EheimHub(
        host,
        connector: (uri) async => connections.last,
        localNetworkAccess: () async => true,
        pollInterval: const Duration(hours: 1),
      ),
      background: FakeBackground(),
    );
    connections.add(FakeConnection());
    await networks.restore();
    final hub = networks.hubs.single;
    expect(hub.state, HubState.connected);

    connections.add(FakeConnection());
    await connections.first.incoming.close();
    await tester.pump();
    expect(hub.state, HubState.disconnected);

    await tester.pump(EheimHubBase.reconnectDelays.first);
    await tester.pump();
    expect(hub.state, HubState.connected);
    networks.dispose();
  });

  testWidgets('retries a failing network, slower and slower', (tester) async {
    var attempts = 0;
    final hub = EheimHub(
      '10.0.0.7',
      connector: (uri) async {
        attempts++;
        throw const SocketException('unreachable');
      },
      localNetworkAccess: () async => true,
    )..autoReconnect = true;
    await hub.connect();
    expect(attempts, 1);
    expect(hub.reconnecting, isTrue);

    for (final delay in EheimHubBase.reconnectDelays) {
      await tester.pump(delay);
      await tester.pump();
    }
    expect(attempts, 1 + EheimHubBase.reconnectDelays.length);
    await tester.pump(EheimHubBase.reconnectDelays.last);
    await tester.pump();
    expect(attempts, 2 + EheimHubBase.reconnectDelays.length);

    await hub.disconnect();
    expect(hub.reconnecting, isFalse);
    await tester.pump(const Duration(minutes: 5));
    expect(attempts, 2 + EheimHubBase.reconnectDelays.length);
    hub.dispose();
  });

  testWidgets('does not retry a network that is not saved', (tester) async {
    var attempts = 0;
    final hub = EheimHub(
      '10.0.0.7',
      connector: (uri) async {
        attempts++;
        throw const SocketException('unreachable');
      },
      localNetworkAccess: () async => true,
    );
    await hub.connect();
    await tester.pump(const Duration(minutes: 5));
    expect(attempts, 1);
    expect(hub.reconnecting, isFalse);
    hub.dispose();
  });
}
