import 'dart:convert';

import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ble.dart';
import 'device.dart';

/// A saved Chihiros device as kept between app launches.
class ChihirosRecord {
  const ChihirosRecord({
    required this.id,
    required this.advertisedName,
    required this.kind,
    this.customName,
  });

  final String id;
  final String advertisedName;
  final ChihirosKind kind;
  final String? customName;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': advertisedName,
    'kind': kind.name,
    if (customName != null) 'customName': customName,
  };

  static ChihirosRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    final customName = json['customName'];
    return ChihirosRecord(
      id: id,
      advertisedName: name,
      kind:
          ChihirosKind.fromName(json['kind'] as String?) ??
          ChihirosModel.fromName(name).kind,
      customName: customName is String ? customName : null,
    );
  }
}

/// Keeps the user's Chihiros devices between app launches.
abstract interface class ChihirosStore {
  Future<List<ChihirosRecord>> load();
  Future<void> save(List<ChihirosRecord> devices);
}

/// [ChihirosStore] on the phone's app preferences.
class SharedPreferencesChihirosStore implements ChihirosStore {
  SharedPreferencesChihirosStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _key = 'chihiros_devices';

  final SharedPreferencesAsync _preferences;

  @override
  Future<List<ChihirosRecord>> load() async {
    final json = await _preferences.getString(_key);
    if (json == null) return [];
    try {
      final list = jsonDecode(json);
      if (list is! List) return [];
      return [for (final item in list) ?ChihirosRecord.fromJson(item)];
    } on FormatException {
      return [];
    }
  }

  @override
  Future<void> save(List<ChihirosRecord> devices) => _preferences.setString(
    _key,
    jsonEncode([for (final device in devices) device.toJson()]),
  );
}

/// The user's saved Chihiros devices.
class ChihirosDevices extends ChangeNotifier {
  ChihirosDevices({this.store, ChihirosConnector? connector})
    : _connector = connector ?? connectChihiros;

  final ChihirosStore? store;
  final ChihirosConnector _connector;
  final List<ChihirosDevice> _devices = [];

  List<ChihirosDevice> get devices => List.unmodifiable(_devices);

  ChihirosDevice? device(String id) {
    for (final device in _devices) {
      if (device.id == id) return device;
    }
    return null;
  }

  Future<void> restore() async {
    List<ChihirosRecord> records;
    try {
      records = await store?.load() ?? const [];
    } on Object {
      records = const [];
    }
    var added = false;
    for (final record in records) {
      if (device(record.id) != null) continue;
      _attach(
        ChihirosDevice(
          id: record.id,
          advertisedName: record.advertisedName,
          kind: record.kind,
          customName: record.customName,
          connector: _connector,
        ),
      );
      added = true;
    }
    if (added) notifyListeners();
  }

  /// Saves a device found by a scan. If it is saved already, its kind and
  /// name are updated.
  Future<ChihirosDevice> add({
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
        ..customName = customName ?? device.customName;
    } else {
      device = _attach(
        ChihirosDevice(
          id: id,
          advertisedName: advertisedName,
          kind: kind,
          customName: customName,
          connector: _connector,
        ),
      );
    }
    notifyListeners();
    await _save();
    return device;
  }

  /// Gives [device] a name in this app; an empty name removes it.
  Future<void> rename(ChihirosDevice device, String name) async {
    device
      ..customName = _clean(name)
      ..changed();
    await _save();
  }

  /// Changes what [device] is treated as.
  Future<void> setKind(ChihirosDevice device, ChihirosKind kind) async {
    device
      ..kind = kind
      ..changed();
    await _save();
  }

  Future<void> remove(ChihirosDevice device) async {
    if (!_devices.remove(device)) return;
    device.removeListener(notifyListeners);
    device.dispose();
    notifyListeners();
    await _save();
  }

  ChihirosDevice _attach(ChihirosDevice device) {
    _devices.add(device);
    device.addListener(notifyListeners);
    return device;
  }

  static String? _clean(String? name) {
    name = name?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  Future<void> _save() async {
    try {
      await store?.save([
        for (final device in _devices)
          ChihirosRecord(
            id: device.id,
            advertisedName: device.advertisedName,
            kind: device.kind,
            customName: device.customName,
          ),
      ]);
    } on Object {
      // Not saved: the device is still listed until the app closes.
    }
  }

  @override
  void dispose() {
    for (final device in _devices) {
      device.removeListener(notifyListeners);
      device.dispose();
    }
    _devices.clear();
    super.dispose();
  }
}
