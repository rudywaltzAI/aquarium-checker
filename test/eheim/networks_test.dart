import 'package:aquarium_checker/eheim/hub.dart';
import 'package:aquarium_checker/eheim/networks.dart';
import 'package:aquarium_checker/eheim/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fakes.dart';

void main() {
  test('restore connects to every saved network', () async {
    final connections = <String, FakeConnection>{};
    final networks = EheimNetworks(
      store: MemoryEheimStore(['10.0.0.7', '10.0.0.8']),
      hubFactory: (host) =>
          fakeHub(connections[host] = FakeConnection(), host: host),
    );
    addTearDown(networks.dispose);

    await networks.restore();
    expect(networks.hubs.map((h) => h.host), ['10.0.0.7', '10.0.0.8']);
    expect(networks.hubs.every((h) => h.state == HubState.connected), isTrue);

    connections['10.0.0.7']!.receive(usrdta());
    connections['10.0.0.8']!.receive([
      usrdta(mac: feederMac, version: 6),
      // The same filter reached through the second address.
      usrdta(),
    ]);
    await pumpEventQueue();
    expect(networks.devices.map((e) => (e.$1.host, e.$2.macAddress)), [
      ('10.0.0.7', filterMac),
      ('10.0.0.8', feederMac),
    ]);
  });

  test('adopt saves a new network; remove forgets it', () async {
    final store = MemoryEheimStore(['10.0.0.7']);
    final networks = EheimNetworks(
      store: store,
      hubFactory: (host) => fakeHub(FakeConnection(), host: host),
    );
    addTearDown(networks.dispose);
    await networks.restore();

    final hub = networks.createHub(' 192.168.1.50 ');
    await hub.connect();
    expect(store.hosts, ['10.0.0.7'], reason: 'not saved before adopt');

    expect(await networks.adopt(hub), hub);
    expect(store.hosts, ['10.0.0.7', '192.168.1.50']);

    final again = networks.createHub('192.168.1.50');
    expect(await networks.adopt(again), hub);
    expect(networks.hubs, hasLength(2));

    await networks.remove(networks.hubs.first);
    expect(store.hosts, ['192.168.1.50']);
  });

  test('restore does nothing without saved networks', () async {
    var created = 0;
    final networks = EheimNetworks(
      store: MemoryEheimStore(),
      hubFactory: (host) {
        created++;
        return fakeHub(FakeConnection(), host: host);
      },
    );
    addTearDown(networks.dispose);
    await networks.restore();
    expect(networks.hubs, isEmpty);
    expect(created, 0);
  });

  group('preferences store', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('keeps the addresses', () async {
      final store = SharedPreferencesEheimStore();
      expect(await store.loadHosts(), isEmpty);
      await store.saveHosts(['eheimdigital.local', '10.0.0.7']);
      expect(await SharedPreferencesEheimStore().loadHosts(), [
        'eheimdigital.local',
        '10.0.0.7',
      ]);
    });

    test('picks up the filter saved by earlier versions', () async {
      await SharedPreferencesAsync().setString(
        'eheim_filter_host',
        '192.168.1.50',
      );
      final store = SharedPreferencesEheimStore();
      expect(await store.loadHosts(), ['192.168.1.50']);
      await store.saveHosts([]);
      expect(await store.loadHosts(), isEmpty);
      expect(
        await SharedPreferencesAsync().getString('eheim_filter_host'),
        isNull,
      );
    });
  });
}
