import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aquarium_core/chihiros/bluetooth.dart';
import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:aquarium_core/chihiros/records.dart';
import 'package:aquarium_server/aquarium_server.dart';
import 'package:test/test.dart';

const lightId = '2F1E0B8C-0000-4000-8000-00000000A001';
const doserId = '2F1E0B8C-0000-4000-8000-00000000A002';

/// A pretend helper process: answers requests like the macOS helper.
class FakeHelper implements HelperProcess {
  final _lines = StreamController<String>.broadcast();
  final _done = Completer<void>();
  final requests = <Map<String, dynamic>>[];

  /// Error code to answer `connect` with, if any.
  String? connectError;

  void emit(Map<String, Object?> message) => _lines.add(jsonEncode(message));

  @override
  Stream<String> get lines => _lines.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void kill() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void send(String line) {
    final request = jsonDecode(line) as Map<String, dynamic>;
    requests.add(request);
    final id = request['id'];
    scheduleMicrotask(() {
      switch (request['op']) {
        case 'scan':
          emit({'event': 'found', 'device': lightId, 'name': '', 'rssi': -70});
          emit({'event': 'found', 'device': lightId, 'name': 'DYNWRGB1A2B3C'});
          emit({'event': 'found', 'device': doserId, 'name': 'Phone'});
          emit({'reply': id, 'ok': true});
        case 'connect' when connectError != null:
          emit({
            'reply': id,
            'ok': false,
            'error': connectError,
            'message': 'x',
          });
        default:
          emit({'reply': id, 'ok': true});
      }
    });
  }
}

/// A link that records what is written.
class FakeLink implements ChihirosLink {
  final written = <List<int>>[];
  final _done = Completer<void>();

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> write(List<int> bytes) async => written.add(bytes);

  @override
  Future<void> close() async {
    if (!_done.isCompleted) _done.complete();
  }
}

class FakeScanner implements ChihirosScanner {
  @override
  Future<void> scan({
    required void Function(List<ChihirosAdvert> found) onFound,
    Duration duration = Duration.zero,
  }) async => onFound(const [
    ChihirosAdvert(id: doserId, name: 'DYDOS123', rssi: -80),
    ChihirosAdvert(id: lightId, name: 'DYNWRGB1A2B3C', rssi: -50),
  ]);

  @override
  Future<void> stop() async {}
}

void main() {
  group('Bluetooth helper', () {
    late FakeHelper process;
    late BluetoothHelper helper;
    var starts = 0;

    setUp(() {
      process = FakeHelper();
      starts = 0;
      helper = BluetoothHelper(
        starter: () async {
          starts++;
          return process;
        },
      );
    });

    tearDown(() => helper.close());

    test('starts on first use and tracks the Bluetooth state', () async {
      expect(helper.status, BluetoothStatus.idle);
      final scanner = HelperChihirosScanner(helper);
      final seen = <List<ChihirosAdvert>>[];
      await scanner.scan(onFound: seen.add);
      expect(starts, 1);
      final last = {for (final a in seen.last) a.id: a};
      // A name from a later packet, and the strength from an earlier one.
      expect(last[lightId]!.name, 'DYNWRGB1A2B3C');
      expect(last[lightId]!.rssi, -70);
      expect(last[doserId]!.name, 'Phone');

      process.emit({'event': 'state', 'state': 'unauthorized'});
      await pumpEventQueue();
      expect(helper.status, BluetoothStatus.unauthorized);
      expect(helper.message, contains('Privacy & Security'));
    });

    test('connects, writes and notices a lost connection', () async {
      final link = await helperConnector(helper)(lightId);
      expect(process.requests.last, {
        'id': 1,
        'op': 'connect',
        'device': lightId,
      });
      await link.write([90, 1, 2]);
      expect(process.requests.last['data'], [90, 1, 2]);
      var ended = false;
      unawaited(link.done.then((_) => ended = true));
      process.emit({'event': 'disconnected', 'device': lightId});
      await pumpEventQueue();
      expect(ended, isTrue);
    });

    test('explains a failed connection', () async {
      process.connectError = 'off';
      await expectLater(
        helperConnector(helper)(lightId),
        throwsA(
          isA<ChihirosBluetoothException>().having(
            (e) => e.message,
            'message',
            bluetoothOffMessage,
          ),
        ),
      );
      // It also cancels the attempt.
      await pumpEventQueue();
      expect(process.requests.last['op'], 'disconnect');
    });

    test('ends links and restarts when the helper stops', () async {
      final link = await helperConnector(helper)(lightId);
      process.kill();
      await link.done;
      expect(helper.status, BluetoothStatus.idle);
      process = FakeHelper();
      await helperConnector(helper)(lightId);
      expect(starts, 2);
    });

    test('reports a computer without Bluetooth support', () async {
      final helper = BluetoothHelper(
        starter: () async => throw const ChihirosBluetoothException(
          'Bluetooth (Chihiros) works only on a Mac for now.',
        ),
      );
      addTearDown(helper.close);
      await expectLater(
        helperConnector(helper)(lightId),
        throwsA(isA<ChihirosBluetoothException>()),
      );
      expect(helper.status, BluetoothStatus.unavailable);
      expect(helper.message, contains('only on a Mac'));
    });
  });

  group('server', () {
    late MemoryConfigStore store;
    late ServerNetworks networks;
    late ServerChihirosDevices chihiros;
    late AquariumServer server;
    late FakeLink link;
    late List<String> connected;
    late Uri base;
    late HttpClient client;

    setUp(() async {
      store = MemoryConfigStore(
        SavedConfig(
          hosts: [],
          chihiros: [
            const ChihirosRecord(
              id: doserId,
              advertisedName: 'DYDOS123',
              kind: ChihirosKind.doser,
            ),
          ],
        ),
      );
      networks = ServerNetworks(store: store);
      link = FakeLink();
      connected = [];
      chihiros = ServerChihirosDevices(
        config: networks.config,
        connector: (id) async {
          connected.add(id);
          return link;
        },
        scanner: FakeScanner(),
        clock: () => DateTime(2026, 12, 9, 10),
      );
      await networks.restore();
      chihiros.restore();
      server = AquariumServer(
        networks,
        chihiros: chihiros,
        bluetooth: BluetoothHelper(starter: () async => FakeHelper()),
      );
      final http = await server.start(port: 0);
      base = Uri.parse('http://localhost:${http.port}');
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await server.close();
      await chihiros.close();
      await networks.close();
    });

    Future<(int, dynamic)> call(
      String method,
      String path, [
      Object? body,
    ]) async {
      final request = await client.openUrl(method, base.resolve(path));
      request.headers.contentType = ContentType.json;
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close();
      final text = await utf8.decoder.bind(response).join();
      return (response.statusCode, jsonDecode(text));
    }

    Future<Map<String, dynamic>> device(String id) async {
      final (_, state) = await call('GET', '/api/state');
      return (state['chihiros']['devices'] as List).firstWhere(
        (d) => d['id'] == id,
      );
    }

    test('lists the saved devices and the Bluetooth state', () async {
      final (status, state) = await call('GET', '/api/state');
      expect(status, 200);
      final c = state['chihiros'];
      expect(c['bluetooth']['status'], 'idle');
      final doser = c['devices'].single;
      expect(doser['title'], 'Dosing pump');
      expect(doser['kind'], 'doser');
      expect(doser['state'], 'disconnected');
    });

    test('scans and marks devices already added', () async {
      final (status, json) = await call('POST', '/api/chihiros/scan', {
        'seconds': 2,
      });
      expect(status, 200);
      final [light, doser] = json['devices'] as List;
      expect(light['id'], lightId);
      expect(light['model'], 'WRGB II');
      expect(light['kind'], 'light');
      expect(light['saved'], isFalse);
      expect(doser['saved'], isTrue);
    });

    test(
      'adds a light, saves it and controls it while a page is open',
      () async {
        var (status, _) = await call('POST', '/api/chihiros/devices', {
          'id': lightId,
          'name': 'DYNWRGB1A2B3C',
          'kind': 'light',
          'customName': 'Scape light',
        });
        expect(status, 200);
        expect(store.config.chihiros.map((r) => r.id), [doserId, lightId]);
        expect(store.config.chihiros.last.customName, 'Scape light');

        // Not connected without a page.
        expect(connected, isEmpty);
        (status, _) = await call('POST', '/api/chihiros/devices/$lightId', {
          'action': 'all',
          'value': 100,
        });
        expect(status, 400);

        final socket = await WebSocket.connect(
          'ws://localhost:${base.port}/api/events',
        );
        await pumpEventQueue(times: 50);
        expect(connected, unorderedEquals([doserId, lightId]));
        expect((await device(lightId))['state'], 'connected');
        // A light's clock is set on connecting.
        expect(link.written, isNotEmpty);
        link.written.clear();

        (status, _) = await call('POST', '/api/chihiros/devices/$lightId', {
          'action': 'brightness',
          'value': {'channel': 2, 'level': 40},
        });
        expect(status, 200);
        expect(
          link.written.single,
          ChihirosCommands(link.written.single[4] - 1).brightness(2, 40),
        );
        expect((await device(lightId))['brightness'], [null, null, 40, null]);

        (status, _) = await call('POST', '/api/chihiros/devices/$lightId', {
          'action': 'brightness',
          'value': {'channel': 9, 'level': 40},
        });
        expect(status, 400);

        await socket.close();
        await pumpEventQueue(times: 50);
        expect((await device(lightId))['state'], 'disconnected');
      },
    );

    test('renames, changes the type and removes a device', () async {
      await call('POST', '/api/chihiros/devices/$doserId', {
        'action': 'rename',
        'value': 'Ferts',
      });
      await call('POST', '/api/chihiros/devices/$doserId', {
        'action': 'kind',
        'value': 'co2',
      });
      final doser = await device(doserId);
      expect(doser['title'], 'Ferts');
      expect(doser['kindLabel'], 'CO2 controller');
      await pumpEventQueue();
      expect(store.config.chihiros.single.customName, 'Ferts');
      expect(store.config.chihiros.single.kind, ChihirosKind.co2);

      final (status, _) = await call(
        'DELETE',
        '/api/chihiros/devices/$doserId',
      );
      expect(status, 200);
      await pumpEventQueue();
      expect(store.config.chihiros, isEmpty);
    });

    test('keeps EHEIM networks and Chihiros devices in one file', () async {
      final dir = await Directory.systemTemp.createTemp('aquarium');
      addTearDown(() => dir.delete(recursive: true));
      final file = FileConfigStore('${dir.path}/server.json');
      final keeper = ConfigKeeper(file);
      await keeper.update((c) => c.hosts.add('192.168.1.50'));
      await keeper.update(
        (c) => c.chihiros.add(
          const ChihirosRecord(
            id: lightId,
            advertisedName: 'DYNWRGB1A2B3C',
            kind: ChihirosKind.light,
          ),
        ),
      );
      final loaded = await file.load();
      expect(loaded.hosts, ['192.168.1.50']);
      expect(loaded.chihiros.single.kind, ChihirosKind.light);
    });
  });
}
