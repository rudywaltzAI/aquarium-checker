import 'package:aquarium_checker/chihiros/device.dart';
import 'package:aquarium_checker/chihiros/devices.dart';
import 'package:aquarium_checker/chihiros/protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fakes.dart';

void main() {
  test('adds, renames and removes devices and saves them', () async {
    final store = MemoryChihirosStore();
    final devices = ChihirosDevices(
      store: store,
      connector: FakeBluetooth().connect,
    );
    addTearDown(devices.dispose);

    final light = await devices.add(
      id: lightId,
      advertisedName: 'DYNWRGB1A2B3C',
      kind: ChihirosKind.light,
      customName: '  ',
    );
    expect(light.title, 'WRGB II');
    await devices.add(
      id: doserId,
      advertisedName: 'DYDOSED2',
      kind: ChihirosKind.doser,
      customName: 'Ferts',
    );
    expect(store.records.map((r) => r.id), [lightId, doserId]);

    await devices.rename(light, 'Scape light');
    expect(store.records.first.customName, 'Scape light');
    await devices.setKind(light, ChihirosKind.co2);
    expect(store.records.first.kind, ChihirosKind.co2);

    await devices.remove(light);
    expect(store.records.single.customName, 'Ferts');

    final restored = ChihirosDevices(
      store: store,
      connector: FakeBluetooth().connect,
    );
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.devices.single.title, 'Ferts');
    expect(restored.devices.single.kind, ChihirosKind.doser);
  });

  test('keeps devices in app preferences', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final store = SharedPreferencesChihirosStore(SharedPreferencesAsync());
    await store.save([
      const ChihirosRecord(
        id: lightId,
        advertisedName: 'DYNC2N1',
        kind: ChihirosKind.light,
        customName: 'Nano',
      ),
    ]);
    final loaded = (await store.load()).single;
    expect(loaded.advertisedName, 'DYNC2N1');
    expect(loaded.kind, ChihirosKind.light);
    expect(loaded.customName, 'Nano');
  });

  test('connects while open, syncs a light and sends brightness', () async {
    final bluetooth = FakeBluetooth();
    final device = ChihirosDevice(
      id: lightId,
      advertisedName: 'DYNC2N1',
      connector: bluetooth.connect,
      clock: () => DateTime(2026, 12, 8, 20, 15),
    );
    addTearDown(device.dispose);

    device.open();
    await Future<void>.microtask(() {});
    expect(device.state, ChihirosState.connecting);
    await pumpEventQueue();
    expect(device.state, ChihirosState.connected);
    expect(bluetooth.link.written.single[5], 9, reason: 'set time');

    await device.setAll(40);
    expect(device.brightness, {0: 40});
    expect(bluetooth.link.written.last.sublist(5, 8), [7, 0, 40]);

    device.close();
    await pumpEventQueue();
    expect(device.state, ChihirosState.disconnected);
    expect(bluetooth.link.closed, isTrue);
  });

  test('reports a failed or lost connection', () async {
    final bluetooth = FakeBluetooth()..error = Exception('Bluetooth is off.');
    final device = ChihirosDevice(
      id: doserId,
      advertisedName: 'DYDOSED2',
      connector: bluetooth.connect,
    );
    addTearDown(device.dispose);

    device.open();
    await pumpEventQueue();
    expect(device.state, ChihirosState.disconnected);
    expect(device.error, 'Bluetooth is off.');

    bluetooth.error = null;
    await device.connect();
    expect(device.state, ChihirosState.connected);
    expect(bluetooth.link.written, isEmpty, reason: 'only lights sync');

    bluetooth.link.drop();
    await pumpEventQueue();
    expect(device.state, ChihirosState.disconnected);
    expect(device.error, 'The connection was lost.');
  });
}
