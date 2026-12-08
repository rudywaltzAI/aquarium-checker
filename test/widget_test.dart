import 'package:aquarium_checker/chihiros/add_device_page.dart';
import 'package:aquarium_checker/chihiros/ble.dart';
import 'package:aquarium_checker/chihiros/devices.dart';
import 'package:aquarium_checker/chihiros/protocol.dart';
import 'package:aquarium_checker/eheim/add_device_page.dart';
import 'package:aquarium_checker/eheim/finder.dart';
import 'package:aquarium_checker/eheim/networks.dart';
import 'package:aquarium_checker/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'chihiros/fakes.dart';
import 'eheim/fakes.dart';

void main() {
  testWidgets('home page asks to add devices when there are none', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await tester.pumpWidget(const AquariumCheckerApp());
    await tester.pump();

    expect(find.text('Aquarium Checker'), findsOneWidget);
    expect(find.textContaining('No devices yet'), findsOneWidget);

    await tester.tap(find.text('Add devices'));
    await tester.pumpAndSettle();
    expect(find.text('Chihiros'), findsOneWidget);
    await tester.tap(find.text('EHEIM'));
    await tester.pumpAndSettle();
    expect(find.text('Add EHEIM devices'), findsOneWidget);
    expect(find.text('eheimdigital.local'), findsOneWidget);
  });

  testWidgets('home page lists every device of the saved network', (
    tester,
  ) async {
    final connection = FakeConnection();
    final networks = EheimNetworks(
      store: MemoryEheimStore(['192.168.1.50']),
      hubFactory: (host) => fakeHub(connection, host: host),
    );
    addTearDown(networks.dispose);

    await tester.pumpWidget(AquariumCheckerApp(networks: networks));
    await tester.pump();
    connection.receive([
      usrdta(),
      usrdta(mac: heaterMac, version: 5, name: 'Heater'),
      usrdta(mac: feederMac, version: 6, name: 'Feeder'),
      usrdta(mac: varioMac, version: 18, name: ''),
      filterData(),
      heaterData(),
      feederData(),
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text('EHEIM network · 192.168.1.50'), findsOneWidget);
    expect(find.text('Living room filter'), findsOneWidget);
    expect(find.text('professionel 5e 350 · Manual · 50.5 Hz'), findsOneWidget);
    expect(
      find.text('thermocontrol+e · 24.8 °C · target 25.5 °C · heating'),
      findsOneWidget,
    );
    expect(
      find.text('autofeeder+ · 42.5 g food left · drum low'),
      findsOneWidget,
    );
    expect(find.text('classicVARIO+e · Not supported yet'), findsOneWidget);

    await tester.tap(find.text('classicVARIO+e'));
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot show or control'), findsOneWidget);
  });

  testWidgets('filter page shows the 350 and switches modes', (tester) async {
    final connection = await _showDevice(tester, 'Living room filter', [
      usrdta(),
      filterData(),
    ]);

    expect(find.text('professionel 5e 350 · Scape 120'), findsOneWidget);
    expect(find.text('Pump speed: 51 Hz'), findsOneWidget);

    await tester.tap(find.text('Constant flow'));
    expect(connection.sent.last['title'], 'GET_FILTER_DATA');
    expect(
      connection.sent[connection.sent.length - 2]['title'],
      'START_FILTER_NORMAL_MODE_WITH_COMP',
    );
  });

  testWidgets('filter page shows a fault and the estimated flow', (
    tester,
  ) async {
    await _showDevice(tester, 'Living room filter', [
      usrdta(),
      filterData(pumpMode: 0x0300 | 16),
    ]);

    expect(find.text('Air in the filter'), findsOneWidget);
    expect(find.text('Flow (estimated)'), findsOneWidget);
    expect(find.text('≈ 614 l/h'), findsOneWidget);
  });

  testWidgets('filter page pauses the filter', (tester) async {
    final connection = await _showDevice(tester, 'Living room filter', [
      usrdta(),
      filterData(),
    ]);

    await tester.tap(find.text('30 min'));
    await tester.pump();
    expect(connection.sent.lastWhere((m) => m['title'] == 'SET_FILTER_PUMP'), {
      'title': 'SET_FILTER_PUMP',
      'to': filterMac,
      'active': 0,
      'from': 'USER',
    });
    expect(find.textContaining('Paused until'), findsOneWidget);
    expect(find.text('Turns back on in 30 min.'), findsOneWidget);

    await tester.tap(find.text('Turn on now'));
    await tester.pump();
    expect(
      connection.sent.lastWhere(
        (m) => m['title'] == 'SET_FILTER_PUMP',
      )['active'],
      1,
    );
    expect(find.text('Pause filter'), findsOneWidget);
  });

  testWidgets('filter page pauses for a custom time', (tester) async {
    final connection = await _showDevice(tester, 'Living room filter', [
      usrdta(),
      filterData(),
    ]);

    await tester.tap(find.text('Custom…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Minutes'), '0');
    await tester.pump();
    expect(
      find.text('Enter a time from 1 minute to 24 hours.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Pause'))
          .onPressed,
      isNull,
    );

    await tester.enterText(find.widgetWithText(TextField, 'Hours'), '3');
    await tester.enterText(find.widgetWithText(TextField, 'Minutes'), '45');
    await tester.pump();
    expect(find.text('Turns back on after 3 h 45 min.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Pause'));
    await tester.pumpAndSettle();

    expect(
      connection.sent.lastWhere(
        (m) => m['title'] == 'SET_FILTER_PUMP',
      )['active'],
      0,
    );
    expect(find.text('Turns back on in 3 h 45 min.'), findsOneWidget);
  });

  testWidgets('heater page shows the temperature and switches modes', (
    tester,
  ) async {
    final connection = await _showDevice(tester, 'Heater', [
      usrdta(mac: heaterMac, version: 5, name: 'Heater'),
      heaterData(),
    ]);

    expect(find.text('24.8 °C'), findsOneWidget);
    expect(find.text('Target temperature: 25.5 °C'), findsOneWidget);

    await tester.tap(find.text('Bio'));
    final set = connection.sent.lastWhere(
      (m) => m['title'] == 'SET_EHEATER_PARAM',
    );
    expect(set['mode'], 2);
    expect(set['sollTemp'], 255);
  });

  testWidgets('feeder page feeds', (tester) async {
    final connection = await _showDevice(tester, 'Feeder', [
      usrdta(mac: feederMac, version: 6, name: 'Feeder'),
      feederData(),
    ]);

    expect(find.text('42.5 g'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget);

    await tester.tap(find.text('Feed now'));
    expect(connection.sentTitles, contains('SET_MANUAL_FEED'));
  });

  testWidgets('renames a device', (tester) async {
    final connection = await _showDevice(tester, 'Feeder', [
      usrdta(mac: feederMac, version: 6, name: 'Feeder'),
      feederData(),
    ]);

    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    expect(find.textContaining('EHEIM app name: Feeder'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Shrimp tank feeder');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Shrimp tank feeder'), findsNWidgets(2));
    expect(connection.sentTitles, isNot(contains('SET_USRDTA')));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Shrimp tank feeder'), findsOneWidget);

    await tester.longPress(find.text('Shrimp tank feeder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Feeder'), findsOneWidget);
  });

  testWidgets('add page finds a network and saves it', (tester) async {
    final connection = FakeConnection();
    final uris = <Uri>[];
    final store = MemoryEheimStore();
    final networks = EheimNetworks(
      store: store,
      hubFactory: (host) => fakeHub(connection, host: host, uris: uris),
    );
    addTearDown(networks.dispose);
    final finder = EheimFinder(
      localAddresses: () async => ['192.168.18.7'],
      probe: (host) async => host == '192.168.18.143',
      localNetworkAccess: () async => true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    AddDevicePage(networks: networks, finder: finder),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search network'));
    await tester.pump();
    await tester.pump();
    expect(uris.single.toString(), 'ws://192.168.18.143/ws');
    expect(find.text('Looking for devices…'), findsOneWidget);

    connection.receive([
      usrdta(),
      usrdta(mac: feederMac, version: 6, name: 'Feeder'),
    ]);
    await tester.pump();
    expect(find.text('Found 2 devices'), findsOneWidget);
    expect(store.hosts, isEmpty);

    await tester.tap(find.text('Add devices'));
    await tester.pumpAndSettle();
    expect(store.hosts, ['192.168.18.143']);
    expect(networks.devices, hasLength(2));
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('adds a Chihiros light and controls it', (tester) async {
    final bluetooth = FakeBluetooth();
    final store = MemoryChihirosStore();
    final chihiros = ChihirosDevices(
      store: store,
      connector: bluetooth.connect,
    );
    addTearDown(chihiros.dispose);
    final scanner = FakeScanner(const [
      ChihirosAdvert(id: lightId, name: 'DYNWRGB1A2B3C', rssi: -60),
      ChihirosAdvert(id: 'AA:BB', name: 'Pixel Buds', rssi: -40),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    AddChihirosPage(devices: chihiros, scanner: scanner),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('WRGB II'), findsOneWidget);
    expect(find.text('Pixel Buds'), findsNothing);
    await tester.tap(find.text('Show all Bluetooth devices'));
    await tester.pump();
    expect(find.text('Pixel Buds'), findsOneWidget);

    await tester.tap(find.text('WRGB II'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Scape light');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(store.records.single.customName, 'Scape light');
    expect(store.records.single.kind, ChihirosKind.light);
    expect(find.text('open'), findsOneWidget);

    await tester.pumpWidget(
      AquariumCheckerApp(
        networks: EheimNetworks(store: MemoryEheimStore()),
        chihiros: chihiros,
      ),
    );
    await tester.pump();
    expect(find.text('Chihiros · Bluetooth'), findsOneWidget);
    await tester.tap(find.text('Scape light'));
    await tester.pumpAndSettle();
    expect(bluetooth.connected, [lightId]);
    expect(find.text('Red: –'), findsOneWidget);
    expect(find.text('White: –'), findsOneWidget);

    await tester.tap(find.text('Off'));
    await tester.pump();
    expect(find.text('Blue: 0 %'), findsOneWidget);
    expect(
      [for (final bytes in bluetooth.link.written.skip(1)) bytes.sublist(5, 8)],
      [
        [7, 0, 0],
        [7, 1, 0],
        [7, 2, 0],
        [7, 3, 0],
      ],
    );

    await tester.tap(find.text('Follow schedule'));
    await tester.pump();
    expect(bluetooth.link.written.last.sublist(5, 7), [5, 18]);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(bluetooth.link.closed, isTrue);
  });
}

/// Shows the home page with one saved network that sends [messages], then
/// opens the device called [title].
Future<FakeConnection> _showDevice(
  WidgetTester tester,
  String title,
  List<Map<String, dynamic>> messages,
) async {
  // A phone-sized screen, tall enough to show a whole device page.
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final connection = FakeConnection();
  final networks = EheimNetworks(
    store: MemoryEheimStore(['192.168.1.50']),
    hubFactory: (host) => fakeHub(connection, host: host),
  );
  addTearDown(networks.dispose);
  await tester.pumpWidget(AquariumCheckerApp(networks: networks));
  await tester.pump();
  connection.receive(messages);
  await tester.pump();
  await tester.pump();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
  return connection;
}
