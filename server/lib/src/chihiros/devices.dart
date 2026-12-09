import 'dart:async';

import 'package:aquarium_core/chihiros/bluetooth.dart';
import 'package:aquarium_core/chihiros/device.dart';
import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:aquarium_core/chihiros/records.dart';

import '../networks.dart';

/// A saved Chihiros device, for the server.
class ServerChihirosDevice extends ChihirosDeviceBase {
  ServerChihirosDevice({
    required super.id,
    required super.advertisedName,
    super.kind,
    super.customName,
    required super.connector,
    super.clock,
  });

  final _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  @override
  void changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  void shutdown() {
    super.shutdown();
    unawaited(_changes.close());
  }
}

/// The saved Chihiros devices.
///
/// A Bluetooth device takes one connection at a time. As in the app, where a
/// device is connected while its page is open, the server connects the
/// devices while a browser shows the page ([watched]), and leaves them free
/// for the Chihiros app otherwise.
class ServerChihirosDevices {
  ServerChihirosDevices({
    required this.config,
    required this._connector,
    required this.scanner,
    this._clock,
  });

  final ConfigKeeper config;
  final ChihirosConnector _connector;
  final ChihirosScanner scanner;
  final DateTime Function()? _clock;

  final List<ServerChihirosDevice> _devices = [];
  final Map<ServerChihirosDevice, StreamSubscription<void>> _subscriptions = {};
  final _changes = StreamController<void>.broadcast();
  bool _watched = false;

  List<ServerChihirosDevice> get devices => List.unmodifiable(_devices);

  /// An event after every change of a device or of the list.
  Stream<void> get changes => _changes.stream;

  ServerChihirosDevice? device(String id) {
    for (final device in _devices) {
      if (device.id == id) return device;
    }
    return null;
  }

  /// Adds the devices saved in [config], once it is loaded.
  void restore() {
    for (final record in config.current.chihiros) {
      if (device(record.id) == null) _attach(record);
    }
    _changed();
  }

  /// Whether a page shows the devices: they are connected while it is.
  bool get watched => _watched;
  set watched(bool watched) {
    if (watched == _watched) return;
    _watched = watched;
    for (final device in _devices) {
      watched ? device.open() : device.close();
    }
  }

  /// Saves a device found by a scan. If it is saved already, its kind and
  /// name are updated.
  Future<ServerChihirosDevice> add({
    required String id,
    required String advertisedName,
    required ChihirosKind kind,
    String? customName,
  }) async {
    customName = _clean(customName);
    var device = this.device(id);
    if (device != null) {
      device
        ..kind = kind
        ..customName = customName ?? device.customName
        ..changed();
    } else {
      device = _attach(
        ChihirosRecord(
          id: id,
          advertisedName: advertisedName,
          kind: kind,
          customName: customName,
        ),
      );
    }
    _changed();
    await _save();
    return device;
  }

  /// Gives [device] a name in Aquarium Checker; empty or null removes it.
  Future<void> rename(ServerChihirosDevice device, String? name) async {
    device
      ..customName = _clean(name)
      ..changed();
    await _save();
  }

  /// Changes what [device] is treated as.
  Future<void> setKind(ServerChihirosDevice device, ChihirosKind kind) async {
    device
      ..kind = kind
      ..changed();
    await _save();
  }

  Future<void> remove(ServerChihirosDevice device) async {
    if (!_devices.remove(device)) return;
    await _subscriptions.remove(device)?.cancel();
    device.shutdown();
    _changed();
    await _save();
  }

  ServerChihirosDevice _attach(ChihirosRecord record) {
    final device = ServerChihirosDevice(
      id: record.id,
      advertisedName: record.advertisedName,
      kind: record.kind,
      customName: record.customName,
      connector: _connector,
      clock: _clock,
    );
    _devices.add(device);
    _subscriptions[device] = device.changes.listen((_) => _changed());
    if (_watched) device.open();
    return device;
  }

  static String? _clean(String? name) {
    name = name?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  Future<void> _save() => config.update(
    (config) => config.chihiros
      ..clear()
      ..addAll([
        for (final device in _devices)
          ChihirosRecord(
            id: device.id,
            advertisedName: device.advertisedName,
            kind: device.kind,
            customName: device.customName,
          ),
      ]),
  );

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> close() async {
    for (final subscription in _subscriptions.values) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    for (final device in _devices) {
      device.shutdown();
    }
    _devices.clear();
    await _changes.close();
  }
}
