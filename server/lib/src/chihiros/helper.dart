import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aquarium_core/chihiros/bluetooth.dart';

import 'macos_helper.dart';

/// A running Bluetooth helper process: lines in, lines out.
abstract interface class HelperProcess {
  /// One JSON message per line from the helper.
  Stream<String> get lines;

  void send(String line);

  /// Completes when the helper stops.
  Future<void> get done;

  void kill();
}

/// Starts the helper, building it first if needed. Throws a
/// [ChihirosBluetoothException] if Bluetooth cannot be used here.
typedef HelperStarter = Future<HelperProcess> Function();

/// The state of Bluetooth on this computer, as the page shows it.
enum BluetoothStatus {
  /// Not used yet: the helper starts on the first scan or connection.
  idle,

  /// Building or starting the helper.
  starting,
  on,
  off,
  unauthorized,
  unsupported,

  /// No helper for this computer, or it could not be built or started.
  unavailable,
}

/// Messages for the user, as in the app where they match.
const bluetoothOffMessage = 'Bluetooth is off. Turn it on and try again.';
const bluetoothDeniedMessage =
    'Aquarium Checker is not allowed to use Bluetooth. Allow the app you '
    'start the server from (for example Terminal) in System Settings › '
    'Privacy & Security › Bluetooth, then restart the server.';
const bluetoothUnsupportedMessage =
    'This computer does not support Bluetooth LE.';
const deviceNotFoundMessage =
    'The device was not found. Check that it is on and nearby, and scan for '
    'it again.';
const notChihirosMessage = 'This device does not speak the Chihiros protocol.';

/// Talks to the Bluetooth helper: starts it when first needed, sends
/// requests and passes on its events. Restarts it after it stops.
class BluetoothHelper {
  BluetoothHelper({HelperStarter? starter})
    : _starter = starter ?? startMacosHelper;

  final HelperStarter _starter;

  BluetoothStatus status = BluetoothStatus.idle;

  /// Why Bluetooth cannot be used, if it cannot.
  String? message;

  HelperProcess? _process;
  Future<HelperProcess>? _starting;
  int _nextId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _changes = StreamController<void>.broadcast();
  bool _closed = false;

  /// Whether the helper is running.
  bool get running => _process != null;

  /// `found` and `disconnected` events from the helper.
  Stream<Map<String, dynamic>> get events => _events.stream;

  /// An event whenever [status] changes.
  Stream<void> get changes => _changes.stream;

  /// Sends a request and waits for its reply. Throws a
  /// [ChihirosBluetoothException] with a message for the user on failure.
  Future<Map<String, dynamic>> request(
    String op, [
    Map<String, Object?> arguments = const {},
    Duration timeout = const Duration(seconds: 30),
  ]) async {
    final process = await _start();
    final id = _nextId++;
    final reply = Completer<Map<String, dynamic>>();
    _pending[id] = reply;
    process.send(jsonEncode({'id': id, 'op': op, ...arguments}));
    try {
      final message = await reply.future.timeout(timeout);
      if (message['ok'] == true) return message;
      throw ChihirosBluetoothException(_describe(message));
    } on TimeoutException {
      throw const ChihirosBluetoothException('Bluetooth did not answer.');
    } finally {
      _pending.remove(id);
    }
  }

  Future<HelperProcess> _start() {
    if (_closed) {
      throw const ChihirosBluetoothException('The server is stopping.');
    }
    if (_process case final process?) return Future.value(process);
    return _starting ??= () async {
      _setStatus(BluetoothStatus.starting, null);
      try {
        final process = await _starter();
        _process = process;
        process.lines.listen(_onLine);
        unawaited(process.done.whenComplete(() => _stopped(process)));
        return process;
      } on ChihirosBluetoothException catch (e) {
        _setStatus(BluetoothStatus.unavailable, e.message);
        rethrow;
      } on Object catch (e) {
        final text = 'Could not start Bluetooth: $e';
        _setStatus(BluetoothStatus.unavailable, text);
        throw ChihirosBluetoothException(text);
      } finally {
        _starting = null;
      }
    }();
  }

  void _onLine(String line) {
    final Object? json;
    try {
      json = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (json is! Map<String, dynamic>) return;
    if (json['reply'] case final int id) {
      final reply = _pending[id];
      if (reply != null && !reply.isCompleted) reply.complete(json);
      return;
    }
    switch (json['event']) {
      case 'state':
        final state = switch (json['state']) {
          'on' => BluetoothStatus.on,
          'off' => BluetoothStatus.off,
          'unauthorized' => BluetoothStatus.unauthorized,
          'unsupported' => BluetoothStatus.unsupported,
          _ => BluetoothStatus.starting,
        };
        _setStatus(state, switch (state) {
          BluetoothStatus.off => bluetoothOffMessage,
          BluetoothStatus.unauthorized => bluetoothDeniedMessage,
          BluetoothStatus.unsupported => bluetoothUnsupportedMessage,
          _ => null,
        });
      case 'found' || 'disconnected':
        if (!_events.isClosed) _events.add(json);
    }
  }

  void _stopped(HelperProcess process) {
    if (_process != process) return;
    _process = null;
    for (final reply in _pending.values) {
      if (!reply.isCompleted) {
        reply.complete({
          'ok': false,
          'error': 'failed',
          'message': 'Bluetooth stopped.',
        });
      }
    }
    // Every connection ended with it.
    if (!_events.isClosed) _events.add({'event': 'stopped'});
    if (!_closed) {
      _setStatus(
        BluetoothStatus.idle,
        'Bluetooth stopped; it restarts when '
        'needed.',
      );
    }
  }

  void _setStatus(BluetoothStatus status, String? message) {
    if (this.status == status && this.message == message) return;
    this.status = status;
    this.message = message;
    if (!_changes.isClosed) _changes.add(null);
  }

  static String _describe(Map<String, dynamic> reply) =>
      switch (reply['error']) {
        'off' => bluetoothOffMessage,
        'unauthorized' => bluetoothDeniedMessage,
        'unsupported' => bluetoothUnsupportedMessage,
        'notFound' => deviceNotFoundMessage,
        'notChihiros' => notChihirosMessage,
        'notConnected' => 'Not connected.',
        _ => '${reply['message'] ?? 'Bluetooth failed.'}',
      };

  Future<void> close() async {
    _closed = true;
    _process?.kill();
    _process = null;
    await _events.close();
    await _changes.close();
  }
}

/// [ChihirosScanner] through the helper.
class HelperChihirosScanner implements ChihirosScanner {
  HelperChihirosScanner(this.helper);

  final BluetoothHelper helper;

  @override
  Future<void> scan({
    required void Function(List<ChihirosAdvert> found) onFound,
    Duration duration = const Duration(seconds: 10),
  }) async {
    final found = <String, ChihirosAdvert>{};
    final subscription = helper.events.listen((event) {
      if (event['event'] != 'found') return;
      final id = event['device'];
      if (id is! String) return;
      final name = event['name'] as String? ?? '';
      final known = found[id];
      found[id] = ChihirosAdvert(
        id: id,
        // The name may come in a later packet than the first one.
        name: name.isNotEmpty ? name : known?.name ?? '',
        rssi: (event['rssi'] as num?)?.toInt() ?? known?.rssi,
      );
      onFound(found.values.toList());
    });
    try {
      await helper.request('scan', {
        'seconds': duration.inMilliseconds / 1000,
      }, duration + const Duration(seconds: 15));
    } finally {
      await subscription.cancel();
    }
  }

  @override
  Future<void> stop() async {
    try {
      await helper.request('stopScan');
    } on ChihirosBluetoothException {
      // Not scanning.
    }
  }
}

/// A [ChihirosConnector] through the helper.
ChihirosConnector helperConnector(BluetoothHelper helper) => (id) async {
  // Before ChihirosDeviceBase gives up waiting, so a late connection does
  // not stay open unused.
  const timeout = Duration(seconds: 18);
  try {
    await helper.request('connect', {'device': id}, timeout);
  } on ChihirosBluetoothException {
    if (helper.running) {
      unawaited(_quietly(helper.request('disconnect', {'device': id})));
    }
    rethrow;
  }
  return _HelperLink(helper, id);
};

Future<void> _quietly(Future<void> future) async {
  try {
    await future;
  } on Object {
    // Best effort.
  }
}

class _HelperLink implements ChihirosLink {
  _HelperLink(this._helper, this._id) {
    _subscription = _helper.events.listen((event) {
      final ended =
          event['event'] == 'stopped' ||
          (event['event'] == 'disconnected' && event['device'] == _id);
      if (ended) _end();
    });
  }

  final BluetoothHelper _helper;
  final String _id;
  final _done = Completer<void>();
  late final StreamSubscription<Map<String, dynamic>> _subscription;

  void _end() {
    if (!_done.isCompleted) _done.complete();
    unawaited(_subscription.cancel());
  }

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> write(List<int> bytes) =>
      _helper.request('write', {'device': _id, 'data': bytes});

  @override
  Future<void> close() async {
    _end();
    await _quietly(_helper.request('disconnect', {'device': _id}));
  }
}

/// Builds the macOS helper into `~/.aquarium-checker/bluetooth/` if it is
/// missing or out of date, and starts it.
Future<HelperProcess> startMacosHelper() async {
  final binary = await buildMacosHelper();
  return _IoHelperProcess(await Process.start(binary, const []));
}

/// Builds the macOS helper if it is missing or out of date ([force]: in any
/// case) and returns its path.
Future<String> buildMacosHelper({bool force = false}) async {
  if (!Platform.isMacOS) {
    throw const ChihirosBluetoothException(
      'Bluetooth (Chihiros) works only on a Mac for now.',
    );
  }
  final home = Platform.environment['HOME'] ?? '.';
  final dir = Directory('$home/.aquarium-checker/bluetooth');
  final binary = File('${dir.path}/aquarium-bluetooth');
  final stamp = File('${dir.path}/version');
  final wanted = '$macosHelperVersion';
  if (force ||
      !await binary.exists() ||
      !await stamp.exists() ||
      (await stamp.readAsString()).trim() != wanted) {
    await dir.create(recursive: true);
    final source = File('${dir.path}/main.swift');
    final plist = File('${dir.path}/Info.plist');
    await source.writeAsString(macosHelperSource);
    await plist.writeAsString(macosHelperInfoPlist);
    stdout.writeln('Building the Bluetooth helper (once)…');
    final ProcessResult result;
    try {
      result = await Process.run('xcrun', [
        'swiftc',
        '-O',
        '-swift-version',
        '5',
        '-o',
        '${binary.path}.new',
        source.path,
        '-Xlinker',
        '-sectcreate',
        '-Xlinker',
        '__TEXT',
        '-Xlinker',
        '__info_plist',
        '-Xlinker',
        plist.path,
      ]);
    } on ProcessException {
      throw const ChihirosBluetoothException(_noCompilerMessage);
    }
    if (result.exitCode != 0) {
      final output = '${result.stderr}'.trim();
      stderr.writeln('Could not build the Bluetooth helper:\n$output');
      if (output.contains('xcode-select') ||
          output.contains('invalid developer directory')) {
        throw const ChihirosBluetoothException(_noCompilerMessage);
      }
      throw const ChihirosBluetoothException(
        'Could not build the Bluetooth helper; see the Terminal for details.',
      );
    }
    await File('${binary.path}.new').rename(binary.path);
    await stamp.writeAsString(wanted);
  }
  return binary.path;
}

const _noCompilerMessage =
    'Bluetooth needs Apple’s command line tools. Install them with '
    '"xcode-select --install" in Terminal, then try again.';

class _IoHelperProcess implements HelperProcess {
  _IoHelperProcess(this._process) {
    // Writing after the helper stopped fails here; [done] reports the stop.
    _process.stdin.done.catchError((Object _) {});
    _process.stderr
        .transform(utf8.decoder)
        .listen((text) => stderr.write('[bluetooth] $text'));
  }

  final Process _process;

  @override
  late final Stream<String> lines = _process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .asBroadcastStream();

  @override
  void send(String line) => _process.stdin.writeln(line);

  @override
  Future<void> get done => _process.exitCode;

  @override
  void kill() => _process.kill();
}
