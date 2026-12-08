import 'dart:async';
import 'dart:convert';

import 'package:aquarium_checker/background.dart';
import 'package:aquarium_checker/eheim/hub.dart';
import 'package:aquarium_checker/eheim/store.dart';

const filterMac = '80:7D:3A:00:11:22';
const heaterMac = '80:7D:3A:00:33:44';
const feederMac = '80:7D:3A:00:55:66';
const varioMac = '80:7D:3A:00:77:88';

Map<String, dynamic> usrdta({
  String mac = filterMac,
  int version = 4,
  String name = 'Living room filter',
  int unit = 0,
}) => {
  'title': 'USRDTA',
  'from': mac,
  'to': 'USER',
  'name': name,
  'aqName': 'Scape 120',
  'version': version,
  'unit': unit,
};

Map<String, dynamic> filterData({
  int pumpMode = 16,
  int filterActive = 1,
  int freqSoll = 5100,
  int turnOffTime = 0,
  int dfsFaktor = 0,
}) => {
  'title': 'FILTER_DATA',
  'from': filterMac,
  'version': 74,
  'filterActive': filterActive,
  'pumpMode': pumpMode,
  'freq': 5050,
  'dfsFaktor': dfsFaktor,
  'freqSoll': freqSoll,
  'sollStep': 4,
  'serviceHour': 1234,
  'runTime': 125,
  'turnOffTime': turnOffTime,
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

Map<String, dynamic> heaterData({int mode = 0, int active = 1}) => {
  'title': 'HEATER_DATA',
  'from': heaterMac,
  'mUnit': 0,
  'sollTemp': 255,
  'isTemp': 248,
  'hystLow': 5,
  'hystHigh': 5,
  'offset': 0,
  'active': active,
  'isHeating': 1,
  'mode': mode,
  'sync': '',
  'partnerName': '',
  'dayStartT': 480,
  'nightStartT': 1290,
  'nReduce': 10,
  'alertState': 0,
  'to': 'USER',
};

Map<String, dynamic> feederData({int isSpinning = 0}) => {
  'title': 'FEEDER_DATA',
  'from': feederMac,
  'weight': 42.5,
  'isSpinning': isSpinning,
  'level': [60, 1],
  'configuration': [
    [480, 1],
    [1080, 1],
  ],
  'overfeeding': 1,
  'sync': '',
  'partnerName': '',
  'sollRegulation': 0,
  'feedingBreak': 0,
  'breakDay': 0,
  'turnTimeFeeding': 0,
};

class FakeConnection implements EheimConnection {
  final incoming = StreamController<dynamic>();
  final sent = <Map<String, dynamic>>[];
  bool closed = false;

  void receive(Object message) => incoming.add(jsonEncode(message));

  Iterable<String> get sentTitles => sent.map((m) => m['title'] as String);

  @override
  Stream<dynamic> get messages => incoming.stream;

  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, dynamic>);

  @override
  Future<void> close() async => closed = true;
}

/// A hub on [connection] that needs no permission and does not poll.
EheimHub fakeHub(
  FakeConnection connection, {
  String host = '192.168.1.50',
  List<Uri>? uris,
  DateTime Function()? clock,
}) => EheimHub(
  host,
  connector: (uri) async {
    uris?.add(uri);
    return connection;
  },
  localNetworkAccess: () async => true,
  pollInterval: const Duration(hours: 1),
  clock: clock,
);

class MemoryEheimStore implements EheimStore {
  MemoryEheimStore([List<String>? hosts, Map<String, String>? names])
    : hosts = [...?hosts],
      names = {...?names};

  List<String> hosts;
  Map<String, String> names;

  @override
  Future<Map<String, String>> loadNames() async => names;

  @override
  Future<void> saveNames(Map<String, String> names) async =>
      this.names = {...names};

  bool keepRunning = false;

  @override
  Future<bool> loadKeepRunning() async => keepRunning;

  @override
  Future<void> saveKeepRunning(bool on) async => keepRunning = on;

  @override
  Future<List<String>> loadHosts() async => hosts;

  @override
  Future<void> saveHosts(List<String> hosts) async => this.hosts = [...hosts];
}

class FakeBackground implements BackgroundRunner {
  final calls = <String>[];

  @override
  Future<void> show(
    String title,
    String detail, {
    bool watching = false,
  }) async => calls.add('show $title');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> requestNotifications() async => calls.add('ask');

  @override
  Future<void> alert(String key, String title, String text) async =>
      calls.add('alert $key $title: $text');

  @override
  Future<void> dismissAlert(String key) async => calls.add('dismiss $key');
}
