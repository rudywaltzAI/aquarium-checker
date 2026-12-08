import 'dart:async';
import 'dart:convert';

import 'package:aquarium_checker/eheim/filter.dart';
import 'package:aquarium_checker/eheim/filter_controller.dart';
import 'package:aquarium_checker/eheim/filter_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const mac = '80:7D:3A:00:11:22';

Map<String, dynamic> usrdta({int version = 4}) => {
  'title': 'USRDTA',
  'from': mac,
  'to': 'USER',
  'name': 'Living room filter',
  'aqName': 'Scape 120',
  'version': version,
  'unit': 0,
};

Map<String, dynamic> filterData({
  int pumpMode = 16,
  int filterActive = 1,
  int freqSoll = 5100,
}) => {
  'title': 'FILTER_DATA',
  'from': mac,
  'version': 74,
  'filterActive': filterActive,
  'pumpMode': pumpMode,
  'freq': 5050,
  'freqSoll': freqSoll,
  'sollStep': 4,
  'serviceHour': 1234,
  'runTime': 125,
  'turnOffTime': 0,
  'pm_time_high': 10,
  'pm_time_low': 20,
  'pm_dfs_soll_high': 12,
  'pm_dfs_soll_low': 3,
  'nm_dfs_soll_day': 10,
  'nm_dfs_soll_night': 2,
  'end_time_night_mode': 480,
  'start_time_night_mode': 1320,
  'sync': '',
  'partnerName': '',
};

class FakeConnection implements EheimConnection {
  final incoming = StreamController<dynamic>();
  final sent = <Map<String, dynamic>>[];

  void receive(Object message) => incoming.add(jsonEncode(message));

  @override
  Stream<dynamic> get messages => incoming.stream;

  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, dynamic>);

  @override
  Future<void> close() async {}
}

void main() {
  group('protocol', () {
    test('recognises the professionel 5e 350', () {
      final status = FilterStatus.fromJson(filterData());
      expect(status.model, EheimFilterModel.professionel5e350);
      expect(status.model!.displayName, 'professionel 5e 350');
      expect(status.isActive, isTrue);
      expect(status.mode, FilterMode.manual);
      expect(status.currentSpeedHz, 50.5);
      expect(status.manualSpeedHz, 51);
      expect(status.manualSpeedIndex, 6);
      expect(status.serviceHours, 1234);
    });

    test('350 has 15 speed and flow steps', () {
      const model = EheimFilterModel.professionel5e350;
      expect(model.manualSpeedsHz, hasLength(15));
      expect(model.flowSteps(metric: true), hasLength(15));
      expect(model.flowSteps(metric: true).last, 860);
      expect(model.flowSteps(metric: false).last, 230);
    });

    test('reads modes from the low byte of pumpMode', () {
      expect(FilterMode.fromPumpMode(0x0101), FilterMode.constantFlow);
      expect(FilterMode.fromPumpMode(8), FilterMode.pulse);
      expect(FilterMode.fromPumpMode(4), FilterMode.bio);
      expect(FilterMode.fromPumpMode(99), isNull);
    });

    test('builds commands', () {
      expect(EheimCommands.manualMode(mac, 53.5), {
        'title': 'START_FILTER_NORMAL_MODE_WITHOUT_COMP',
        'to': mac,
        'frequency': 5350,
        'from': 'USER',
      });
      expect(EheimCommands.setPumpActive(mac, on: false)['active'], 0);
      final status = FilterStatus.fromJson(filterData());
      final bio = EheimCommands.setMode(status, FilterMode.bio);
      expect(bio['title'], 'START_NOCTURNAL_MODE');
      expect(bio['dfs_soll_day'], 10);
      expect(bio['start_time_night_mode'], 1320);
      final flow = EheimCommands.setMode(status, FilterMode.constantFlow);
      expect(flow['flow_rate'], 4);
    });
  });

  group('controller', () {
    late FakeConnection connection;
    late FilterController controller;

    setUp(() async {
      connection = FakeConnection();
      controller = FilterController(connector: (_) async => connection);
      await controller.connect('192.168.1.50');
    });

    tearDown(() => controller.dispose());

    test('finds the filter in the mesh and reads its data', () async {
      connection.receive({
        'title': 'MESH_NETWORK',
        'from': mac,
        'clientList': [mac],
      });
      await pumpEventQueue();
      expect(connection.sent.last['title'], 'GET_USRDTA');

      connection.receive([usrdta()]);
      await pumpEventQueue();
      expect(controller.device!.name, 'Living room filter');
      expect(connection.sent.last, EheimCommands.getFilterData(mac));

      connection.receive(filterData());
      await pumpEventQueue();
      expect(controller.status!.model, EheimFilterModel.professionel5e350);
    });

    test('ignores devices that are not filters', () async {
      connection.receive(usrdta(version: 5));
      await pumpEventQueue();
      expect(controller.device, isNull);
    });

    test('sends control commands', () async {
      connection.receive(usrdta());
      connection.receive(filterData());
      await pumpEventQueue();

      controller.setActive(false);
      expect(
        connection.sent,
        contains(equals(EheimCommands.setPumpActive(mac, on: false))),
      );
      controller.setFlowStep(9);
      expect(
        connection.sent,
        contains(equals(EheimCommands.constantFlowMode(mac, 9))),
      );
    });
  });

  testWidgets('filter page shows the 350 and switches modes', (tester) async {
    final connection = FakeConnection();
    final controller = FilterController(connector: (_) async => connection);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: FilterPage(controller: controller)),
    );
    expect(find.text('eheimdigital.local'), findsOneWidget);

    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.text('Looking for the filter…'), findsOneWidget);

    connection.receive(usrdta());
    connection.receive(filterData());
    await tester.pump();
    await tester.pump();

    expect(find.text('Living room filter'), findsOneWidget);
    expect(find.text('professionel 5e 350 · Scape 120'), findsOneWidget);
    expect(find.text('Pump speed: 51 Hz'), findsOneWidget);

    await tester.tap(find.text('Constant flow'));
    expect(connection.sent.last['title'], 'GET_FILTER_DATA');
    expect(
      connection.sent[connection.sent.length - 2]['title'],
      'START_FILTER_NORMAL_MODE_WITH_COMP',
    );

    unawaited(controller.disconnect());
    await tester.pump();
  });
}
