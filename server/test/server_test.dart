import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aquarium_core/eheim/flow_history.dart';
import 'package:aquarium_core/eheim/hub.dart';
import 'package:aquarium_server/aquarium_server.dart';
import 'package:test/test.dart';

const filterMac = '80:7D:3A:00:11:22';
const heaterMac = '80:7D:3A:00:33:44';

class MemoryFlowHistoryStore implements FlowHistoryStore {
  final saved = <String, List<FlowSample>>{};

  @override
  Future<List<FlowSample>> load(String mac) async => [...?saved[mac]];

  @override
  Future<void> save(String mac, List<FlowSample> samples) async =>
      saved[mac] = [...samples];
}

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

Map<String, dynamic> usrdta(String mac, int version, String name) => {
  'title': 'USRDTA',
  'from': mac,
  'to': 'USER',
  'name': name,
  'aqName': 'Scape 120',
  'version': version,
  'unit': 0,
};

Map<String, dynamic> filterData({
  int filterActive = 1,
  int pumpMode = 16,
  int dfsFaktor = 0,
}) => {
  'title': 'FILTER_DATA',
  'from': filterMac,
  'version': 74,
  'filterActive': filterActive,
  'pumpMode': pumpMode,
  'freq': 5100,
  'dfsFaktor': dfsFaktor,
  'freqSoll': 5100,
  'sollStep': 4,
  'serviceHour': 1234,
  'runTime': 125,
  'turnOffTime': 0,
};

Map<String, dynamic> heaterData() => {
  'title': 'HEATER_DATA',
  'from': heaterMac,
  'mUnit': 0,
  'sollTemp': 255,
  'isTemp': 248,
  'hystLow': 5,
  'hystHigh': 5,
  'offset': 0,
  'active': 1,
  'isHeating': 1,
  'mode': 0,
  'sync': '',
  'partnerName': '',
  'dayStartT': 480,
  'nightStartT': 1290,
  'nReduce': 10,
};

void main() {
  late FakeConnection connection;
  late MemoryConfigStore store;
  late ServerNetworks networks;
  late AquariumServer server;
  late Uri base;
  late HttpClient client;
  late MemoryFlowHistoryStore flowStore;
  late DateTime now;

  setUp(() async {
    connection = FakeConnection();
    store = MemoryConfigStore(SavedConfig(names: {heaterMac: 'Main heater'}));
    flowStore = MemoryFlowHistoryStore();
    now = DateTime(2026, 12, 9, 10);
    networks = ServerNetworks(
      store: store,
      flowHistory: ServerFlowHistory(store: flowStore, clock: () => now),
      hubFactory: (host) => ServerHub(
        host,
        connector: (_) async => connection,
        pollInterval: const Duration(hours: 1),
      ),
    );
    await networks.restore();
    server = AquariumServer(networks, scanner: () async => ['192.168.1.50']);
    final http = await server.start(port: 0);
    base = Uri.parse('http://localhost:${http.port}');
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close();
    await networks.close();
  });

  Future<(int, dynamic)> call(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    String contentType = 'application/json',
  }) async {
    final request = await client.openUrl(method, base.resolve(path));
    request.headers.set(HttpHeaders.contentTypeHeader, contentType);
    headers.forEach(request.headers.set);
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    final json = response.headers.contentType?.mimeType == 'application/json'
        ? jsonDecode(text)
        : text;
    return (response.statusCode, json);
  }

  /// Adds a network with a filter and a heater, and their status.
  Future<void> addNetwork() async {
    final (status, _) = await call(
      'POST',
      '/api/networks',
      body: {'host': '192.168.1.50'},
    );
    expect(status, 200);
    await pumpEventQueue();
    connection.receive([
      usrdta(filterMac, 4, 'Filter'),
      usrdta(heaterMac, 5, 'Heater'),
    ]);
    await pumpEventQueue();
    connection.receive([filterData(), heaterData()]);
    await pumpEventQueue();
    connection.sent.clear();
  }

  test('serves the page', () async {
    final (status, body) = await call('GET', '/');
    expect(status, 200);
    expect(body, contains('<title>Aquarium Checker</title>'));
  });

  test('adds a network, saves it and lists its devices', () async {
    await addNetwork();
    expect(store.config.hosts, ['192.168.1.50']);

    final (status, state) = await call('GET', '/api/state');
    expect(status, 200);
    final network = state['networks'].single;
    expect(network['host'], '192.168.1.50');
    expect(network['state'], 'connected');
    final [filter, heater] = network['devices'] as List;
    expect(filter['title'], 'Filter');
    expect(filter['model'], 'professionel 5e 350');
    expect(filter['filter']['active'], isTrue);
    expect(filter['filter']['mode'], 'manual');
    expect(filter['filter']['flow'], {'value': 620, 'estimated': true});
    expect(
      filter['filter']['notRecording'],
      'Not recording: the filter does not measure its flow in Manual mode. '
      'Switch to Constant flow to record it.',
    );
    expect(heater['title'], 'Main heater');
    expect(heater['heater']['current'], 24.8);
    expect(heater['heater']['target'], 25.5);
  });

  test('sends commands to the devices', () async {
    await addNetwork();
    const filterPath = '/api/networks/192.168.1.50/devices/$filterMac';

    var (status, _) = await call(
      'POST',
      filterPath,
      body: {'action': 'power', 'value': false},
    );
    expect(status, 200);
    expect(connection.sent.first, {
      'title': 'SET_FILTER_PUMP',
      'to': filterMac,
      'active': 0,
      'from': 'USER',
    });

    connection.sent.clear();
    (status, _) = await call(
      'POST',
      filterPath,
      body: {'action': 'manualSpeed', 'value': 0},
    );
    expect(status, 200);
    expect(connection.sent.first['frequency'], 3500);

    connection.sent.clear();
    (status, _) = await call(
      'POST',
      '/api/networks/192.168.1.50/devices/$heaterMac',
      body: {'action': 'target', 'value': 26},
    );
    expect(status, 200);
    expect(connection.sent.first['title'], 'SET_EHEATER_PARAM');
    expect(connection.sent.first['sollTemp'], 260);
  });

  test('pauses a filter', () async {
    await addNetwork();
    final (status, _) = await call(
      'POST',
      '/api/networks/192.168.1.50/devices/$filterMac',
      body: {'action': 'pause', 'value': 30},
    );
    expect(status, 200);
    expect(connection.sent.first['active'], 0);
    final hub = networks.hubFor('192.168.1.50')!;
    expect(hub.pausedUntil(filterMac), isNotNull);
  });

  test('refuses bad commands', () async {
    await addNetwork();
    const filterPath = '/api/networks/192.168.1.50/devices/$filterMac';
    for (final body in [
      {'action': 'manualSpeed', 'value': 99},
      {'action': 'pause', 'value': 0},
      {'action': 'mode', 'value': 'turbo'},
      {'action': 'feed'},
      {'value': 1},
    ]) {
      final (status, json) = await call('POST', filterPath, body: body);
      expect(status, 400, reason: '$body');
      expect(json['error'], isA<String>());
    }
    expect(connection.sent, isEmpty);
    final (status, _) = await call(
      'POST',
      '/api/networks/10.0.0.1/devices/$filterMac',
      body: {'action': 'power', 'value': true},
    );
    expect(status, 404);
  });

  test('renames a device and keeps the name', () async {
    await addNetwork();
    await call(
      'POST',
      '/api/networks/192.168.1.50/devices/$filterMac',
      body: {'action': 'rename', 'value': 'Big filter'},
    );
    await pumpEventQueue();
    expect(store.config.names[filterMac], 'Big filter');
    final (_, state) = await call('GET', '/api/state');
    expect(state['networks'][0]['devices'][0]['title'], 'Big filter');
  });

  test('forgets a network', () async {
    await addNetwork();
    final (status, _) = await call('DELETE', '/api/networks/192.168.1.50');
    expect(status, 200);
    expect(store.config.hosts, isEmpty);
    expect(networks.hubs, isEmpty);
  });

  test('scans the local network', () async {
    final (status, json) = await call('POST', '/api/scan');
    expect(status, 200);
    expect(json, {
      'hosts': ['192.168.1.50'],
    });
  });

  test('pushes the state over a WebSocket', () async {
    final socket = await WebSocket.connect(
      'ws://localhost:${base.port}/api/events',
    );
    final states = socket
        .map((m) => jsonDecode(m as String))
        .asBroadcastStream();
    expect((await states.first)['networks'], isEmpty);
    await call('POST', '/api/networks', body: {'host': '192.168.1.50'});
    final next = await states.firstWhere(
      (s) => (s['networks'] as List).isNotEmpty,
    );
    expect(next['networks'][0]['host'], '192.168.1.50');
    await socket.close();
  });

  test('refuses requests from other sites', () async {
    var (status, _) = await call(
      'POST',
      '/api/networks',
      body: {'host': 'evil'},
      headers: {'Origin': 'http://evil.example'},
    );
    expect(status, 403);
    // A form post without JSON.
    (status, _) = await call(
      'POST',
      '/api/networks',
      body: {'host': 'evil'},
      contentType: 'text/plain',
    );
    expect(status, 415);
    // Another host name pointing at this computer (DNS rebinding).
    (status, _) = await call(
      'GET',
      '/api/state',
      headers: {'Host': 'evil.example:${base.port}'},
    );
    expect(status, 403);
    expect(networks.hubs, isEmpty);
  });

  test('records the flow every hour and serves the record', () async {
    flowStore.saved[filterMac] = [
      FlowSample(DateTime(2026, 12, 9, 8), 100, 650),
    ];
    await addNetwork();
    // Constant flow mode, where the filter measures its flow.
    Future<void> status() async {
      connection.receive(filterData(pumpMode: 1, dfsFaktor: 2000));
      await pumpEventQueue();
    }

    await status(); // recorded once the saved record is loaded
    now = now.add(const Duration(minutes: 20));
    await status(); // too soon for another
    now = now.add(const Duration(hours: 1));
    await status();

    expect(flowStore.saved[filterMac], hasLength(3));
    final (code, json) = await call('GET', '/api/flow-history/$filterMac');
    expect(code, 200);
    final samples = json['samples'] as List;
    expect(samples, hasLength(3));
    expect(samples.first, [
      DateTime(2026, 12, 9, 8).millisecondsSinceEpoch ~/ 60000,
      100,
      650,
    ]);
    // 51 Hz at factor 2000 measures 612 l/h of a nominal 620 l/h.
    expect(samples.last.sublist(1), [99, 612]);

    final (_, state) = await call('GET', '/api/state');
    expect(state['networks'][0]['devices'][0]['filter']['historySamples'], 3);
    expect(
      state['networks'][0]['devices'][0]['filter']['notRecording'],
      isNull,
    );
  });

  test('keeps the flow record in files', () async {
    final dir = await Directory.systemTemp.createTemp('aquarium');
    addTearDown(() => dir.delete(recursive: true));
    final files = FileFlowHistoryStore('${dir.path}/flow-history');
    expect(await files.load(filterMac), isEmpty);
    final samples = [
      FlowSample(DateTime(2026, 12, 8, 14), 99, 606),
      FlowSample(DateTime(2026, 12, 8, 15), 97, 598),
    ];
    await files.save(filterMac, samples);
    expect(await files.load(filterMac), samples);
    expect(
      File('${dir.path}/flow-history/80-7D-3A-00-11-22.txt').existsSync(),
      isTrue,
    );
    expect(
      FileConfigStore('${dir.path}/server.json').flowHistoryDirectory,
      '${dir.path}/flow-history',
    );
  });

  test('reads and writes the configuration file', () async {
    final dir = await Directory.systemTemp.createTemp('aquarium');
    addTearDown(() => dir.delete(recursive: true));
    final file = FileConfigStore('${dir.path}/sub/server.json');
    expect((await file.load()).hosts, isEmpty);
    await file.save(SavedConfig(hosts: ['a'], names: {'m': 'n'}));
    final loaded = await file.load();
    expect(loaded.hosts, ['a']);
    expect(loaded.names, {'m': 'n'});
  });
}
