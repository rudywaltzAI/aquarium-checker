import 'package:aquarium_checker/eheim/filter.dart';
import 'package:aquarium_checker/eheim/hub.dart';
import 'package:aquarium_checker/eheim/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeConnection connection;
  late EheimHub hub;

  setUp(() async {
    connection = FakeConnection();
    hub = fakeHub(connection);
    await hub.connect();
  });

  tearDown(() => hub.dispose());

  test('asks for the mesh once connected', () {
    expect(hub.state, HubState.connected);
    expect(connection.sent.single, EheimCommands.getMeshNetwork());
  });

  test('finds every device in the mesh and reads their status', () async {
    connection.receive({
      'title': 'MESH_NETWORK',
      'from': filterMac,
      'clientList': [filterMac, heaterMac, feederMac, varioMac],
    });
    await pumpEventQueue();
    expect(
      connection.sent
          .where((m) => m['title'] == 'GET_USRDTA')
          .map((m) => m['to']),
      [filterMac, heaterMac, feederMac, varioMac],
    );

    connection.receive([
      usrdta(),
      usrdta(mac: heaterMac, version: 5, name: ''),
      usrdta(mac: feederMac, version: 6, name: 'Feeder'),
      usrdta(mac: varioMac, version: 18, name: ''),
    ]);
    await pumpEventQueue();
    expect(hub.devices.map((d) => d.title), [
      'Living room filter',
      'thermocontrol+e',
      'Feeder',
      'classicVARIO+e',
    ]);
    expect(
      connection.sentTitles,
      containsAll(['GET_FILTER_DATA', 'GET_EHEATER_DATA', 'GET_FEEDER_DATA']),
    );
    expect(
      connection.sent.where(
        (m) => m['to'] == varioMac && m['title'] != 'GET_USRDTA',
      ),
      isEmpty,
    );

    connection.receive([filterData(), heaterData(), feederData()]);
    await pumpEventQueue();
    expect(
      hub.device(filterMac)!.filter!.model,
      EheimFilterModel.professionel5e350,
    );
    expect(hub.device(filterMac)!.modelName, 'professionel 5e 350');
    expect(hub.device(heaterMac)!.heater!.targetTemperature, 25.5);
    expect(hub.device(feederMac)!.feeder!.weightGrams, 42.5);
    expect(hub.device(feederMac)!.filter, isNull);
  });

  test('asks who a device is when its status comes first', () async {
    connection.receive(heaterData());
    await pumpEventQueue();
    expect(hub.devices, isEmpty);
    expect(connection.sent.last, EheimCommands.getUserData(heaterMac));
  });

  test('ignores status of the wrong type', () async {
    connection.receive(usrdta(mac: heaterMac, version: 5));
    connection.receive({...filterData(), 'from': heaterMac});
    await pumpEventQueue();
    expect(hub.device(heaterMac)!.data, isNull);
  });

  test('refreshes a device after a command', () async {
    connection.receive(usrdta());
    await pumpEventQueue();
    hub.command(FilterCommands.setPumpActive(filterMac, on: false));
    expect(connection.sent.reversed.take(2).map((m) => m['title']), [
      'GET_FILTER_DATA',
      'SET_FILTER_PUMP',
    ]);
  });

  test('keeps the devices but drops their status when disconnected', () async {
    connection.receive([usrdta(), filterData()]);
    await pumpEventQueue();
    await hub.disconnect();
    expect(hub.state, HubState.disconnected);
    expect(connection.closed, isTrue);
    expect(hub.devices, hasLength(1));
    expect(hub.devices.single.data, isNull);
  });

  test('renames a device in the app only', () async {
    final renamed = <(String, String?)>[];
    hub.onRenamed = (mac, name) => renamed.add((mac, name));
    connection.receive(usrdta());
    await pumpEventQueue();
    connection.sent.clear();

    hub.rename(filterMac, '  Big tank filter ');
    expect(hub.device(filterMac)!.title, 'Big tank filter');
    expect(renamed.single, (filterMac, 'Big tank filter'));
    expect(connection.sent, isEmpty, reason: 'nothing is sent to the device');

    connection.receive(usrdta(name: 'New EHEIM name'));
    await pumpEventQueue();
    expect(hub.device(filterMac)!.title, 'Big tank filter');

    hub.rename(filterMac, ' ');
    expect(hub.device(filterMac)!.title, 'New EHEIM name');
    expect(renamed.last, (filterMac, null));
  });

  group('pause', () {
    late DateTime now;
    late FakeConnection connection;
    late EheimHub hub;

    Future<void> status({required bool on, int turnOffTime = 0}) async {
      connection.sent.clear();
      connection.receive(
        filterData(filterActive: on ? 1 : 0, turnOffTime: turnOffTime),
      );
      await pumpEventQueue();
    }

    Iterable<Object?> pumpCommands() => connection.sent
        .where((m) => m['title'] == 'SET_FILTER_PUMP')
        .map((m) => m['active']);

    setUp(() async {
      now = DateTime(2026, 12, 8, 14);
      connection = FakeConnection();
      hub = fakeHub(connection, clock: () => now);
      await hub.connect();
      connection.receive(usrdta());
      await pumpEventQueue();
    });

    tearDown(() => hub.dispose());

    test('turns the filter off, then on when the time is up', () async {
      hub.pauseFilter(filterMac, const Duration(minutes: 5));
      expect(pumpCommands(), [0]);
      expect(hub.pausedUntil(filterMac), DateTime(2026, 12, 8, 14, 5));

      await status(on: false, turnOffTime: 600);
      expect(pumpCommands(), isEmpty);

      now = now.add(const Duration(minutes: 5));
      await status(on: false, turnOffTime: 300);
      expect(pumpCommands(), [1]);
      expect(hub.pausedUntil(filterMac), isNull);
    });

    test('keeps a long pause going past the filter restart', () async {
      hub.pauseFilter(filterMac, const Duration(minutes: 30));
      // The status from before the command still shows the filter on.
      await status(on: true);
      expect(pumpCommands(), [0]);

      await status(on: false, turnOffTime: 600);
      expect(pumpCommands(), isEmpty);

      now = now.add(const Duration(minutes: 9, seconds: 50));
      await status(on: false, turnOffTime: 10);
      expect(pumpCommands(), [0], reason: 'switched off again in time');

      // Had it restarted anyway, it is switched off again.
      await status(on: true);
      expect(pumpCommands(), [0]);
      expect(hub.pausedUntil(filterMac), isNotNull);
    });

    test('ends when the filter is turned on elsewhere', () async {
      hub.pauseFilter(filterMac, const Duration(minutes: 30));
      await status(on: false, turnOffTime: 500);
      await status(on: true);
      expect(pumpCommands(), isEmpty);
      expect(hub.pausedUntil(filterMac), isNull);
    });

    test('turn on now ends the pause', () async {
      hub.pauseFilter(filterMac, const Duration(minutes: 30));
      connection.sent.clear();
      hub.resumeFilter(filterMac);
      expect(pumpCommands(), [1]);
      expect(hub.pausedUntil(filterMac), isNull);
    });

    test('ends on disconnect, leaving the restart to the filter', () async {
      hub.pauseFilter(filterMac, const Duration(minutes: 30));
      await hub.disconnect();
      expect(hub.pausedUntil(filterMac), isNull);
    });
  });

  test('does not connect without local network access', () async {
    var connected = false;
    final hub = EheimHub(
      '192.168.0.87',
      connector: (_) async {
        connected = true;
        return FakeConnection();
      },
      localNetworkAccess: () async => false,
    );
    addTearDown(hub.dispose);
    await hub.connect();
    expect(connected, isFalse);
    expect(hub.state, HubState.disconnected);
    expect(hub.error, contains('Nearby devices'));
  });

  test('reports a lost connection', () async {
    await connection.incoming.close();
    await pumpEventQueue();
    expect(hub.state, HubState.disconnected);
    expect(hub.error, 'Connection closed');
  });
}
