import 'dart:async';

import 'package:aquarium_core/chihiros/bluetooth.dart';
import 'package:aquarium_core/chihiros/device.dart';
import 'package:aquarium_core/chihiros/protocol.dart';

import '../api.dart' show CommandException;
import 'devices.dart';
import 'helper.dart';

/// The Chihiros part of the state the page shows.
Map<String, dynamic> chihirosJson(
  ServerChihirosDevices devices,
  BluetoothHelper? bluetooth,
) => {
  'bluetooth': {
    'status': bluetooth?.status.name ?? BluetoothStatus.unavailable.name,
    'message': bluetooth == null
        ? 'Bluetooth is turned off for this server.'
        : bluetooth.message,
  },
  'kinds': [
    for (final kind in ChihirosKind.values)
      {'id': kind.name, 'label': kind.label},
  ],
  'devices': [for (final device in devices.devices) chihirosDeviceJson(device)],
};

Map<String, dynamic> chihirosDeviceJson(ChihirosDeviceBase device) => {
  'id': device.id,
  'advertisedName': device.advertisedName,
  'title': device.title,
  'customName': device.customName,
  'model': device.modelName,
  'kind': device.kind.name,
  'kindLabel': device.kind.label,
  'state': device.state.name,
  'error': device.error,
  'channels': device.channels,
  // Lights do not report their brightness: what was last set here.
  'brightness': [
    for (var i = 0; i < device.channels.length; i++) device.brightness[i],
  ],
};

/// A device seen by a scan, as the page lists it.
Map<String, dynamic> advertJson(
  ChihirosAdvert advert,
  ServerChihirosDevices devices,
) {
  final model = ChihirosModel.fromName(advert.name);
  return {
    'id': advert.id,
    'name': advert.name,
    'rssi': advert.rssi,
    'looksLikeChihiros': advert.looksLikeChihiros,
    'model': model.name,
    'kind': model.kind.name,
    'saved': devices.device(advert.id) != null,
  };
}

/// Scans for [duration] and returns what was found, strongest first.
Future<List<ChihirosAdvert>> scanChihiros(
  ChihirosScanner scanner, {
  Duration duration = const Duration(seconds: 10),
}) async {
  var found = <ChihirosAdvert>[];
  await scanner.scan(onFound: (list) => found = list, duration: duration);
  return [...found]..sort((a, b) => (b.rssi ?? -999).compareTo(a.rssi ?? -999));
}

/// Carries out [action] with [value] on a saved Chihiros device.
Future<void> runChihirosCommand(
  ServerChihirosDevices devices,
  ServerChihirosDevice device,
  String action,
  Object? value,
) async {
  switch (action) {
    case 'rename':
      if (value != null && value is! String) {
        throw CommandException('rename needs a name or null');
      }
      return devices.rename(device, value as String?);
    case 'kind':
      final kind = ChihirosKind.fromName(value is String ? value : null);
      if (kind == null) throw CommandException('Unknown device type $value');
      return devices.setKind(device, kind);
    case 'connect':
      // The page follows the attempt through the state.
      unawaited(device.connect());
      return;
  }
  if (device.state != ChihirosState.connected) {
    throw CommandException('${device.title} is not connected');
  }
  switch (action) {
    case 'syncTime':
      return device.syncTime();
  }
  if (device.kind != ChihirosKind.light) {
    throw CommandException('Only lights have this control');
  }
  switch (action) {
    case 'brightness':
      if (value case {'channel': final int channel, 'level': final int level}
          when channel >= 0 &&
              channel < device.channels.length &&
              level >= 0 &&
              level <= 100) {
        return device.setBrightness(channel, level);
      }
      throw CommandException('brightness needs a channel and a level 0–100');
    case 'all':
      if (value case final int level when level >= 0 && level <= 100) {
        return device.setAll(level);
      }
      throw CommandException('all needs a level 0–100');
    case 'auto':
      return device.autoMode();
  }
  throw CommandException('Unknown action $action for this device');
}
