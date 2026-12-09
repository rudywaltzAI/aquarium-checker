import 'dart:async';
import 'dart:io';

import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'device.dart';

/// A Bluetooth device seen by a scan.
class ChihirosAdvert {
  const ChihirosAdvert({required this.id, required this.name, this.rssi});

  final String id;

  /// The advertised name; may be empty.
  final String name;

  /// Signal strength in dBm, if known.
  final int? rssi;

  bool get looksLikeChihiros => ChihirosModel.looksLikeChihiros(name);
}

/// Thrown when Bluetooth cannot be used for a scan.
class ChihirosBluetoothException implements Exception {
  const ChihirosBluetoothException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Looks for Bluetooth LE devices nearby.
abstract interface class ChihirosScanner {
  /// Scans for [duration], calling [onFound] with everything seen so far.
  Future<void> scan({
    required void Function(List<ChihirosAdvert> found) onFound,
    Duration duration,
  });

  Future<void> stop();
}

const _bluetoothDenied =
    'Aquarium Checker is not allowed to use Bluetooth. Allow it in '
    'Settings › Apps › Aquarium Checker › Permissions › Nearby devices, '
    'then try again.';

/// A message for an error from the Bluetooth plugin. On Android a refused
/// permission arrives as a [PlatformException] such as `Permission
/// android.permission.BLUETOOTH_SCAN required to scan devices`.
ChihirosBluetoothException bluetoothError(Object e, String action) {
  if (e is ChihirosBluetoothException) return e;
  final detail = switch (e) {
    PlatformException(:final message) => message ?? e.code,
    FlutterBluePlusException(:final description) => description ?? '${e.code}',
    _ => '$e',
  };
  final lower = detail.toLowerCase();
  if (lower.contains('permission')) {
    return const ChihirosBluetoothException(_bluetoothDenied);
  }
  if (lower.contains('turned on') || lower.contains('adapter is off')) {
    return const ChihirosBluetoothException(
      'Bluetooth is off. Turn it on and try again.',
    );
  }
  return ChihirosBluetoothException('$action: $detail');
}

/// [ChihirosScanner] on the phone's Bluetooth.
class BleChihirosScanner implements ChihirosScanner {
  @override
  Future<void> scan({
    required void Function(List<ChihirosAdvert> found) onFound,
    Duration duration = const Duration(seconds: 12),
  }) async {
    await _ensureBluetoothOn();
    final subscription = FlutterBluePlus.onScanResults.listen((results) {
      onFound([
        for (final result in results)
          ChihirosAdvert(
            id: result.device.remoteId.str,
            name: result.advertisementData.advName.isNotEmpty
                ? result.advertisementData.advName
                : result.device.platformName,
            rssi: result.rssi,
          ),
      ]);
    });
    try {
      await FlutterBluePlus.startScan(timeout: duration);
      await FlutterBluePlus.isScanning.where((scanning) => !scanning).first;
    } on Object catch (e) {
      throw bluetoothError(e, 'Bluetooth scan failed');
    } finally {
      await subscription.cancel();
    }
  }

  @override
  Future<void> stop() => FlutterBluePlus.stopScan();
}

Future<void> _ensureBluetoothOn() async {
  if (!await FlutterBluePlus.isSupported) {
    throw const ChihirosBluetoothException(
      'This phone does not support Bluetooth LE.',
    );
  }
  var state = await FlutterBluePlus.adapterState
      .where((s) => s != BluetoothAdapterState.unknown)
      .first
      .timeout(
        const Duration(seconds: 3),
        onTimeout: () => BluetoothAdapterState.unknown,
      );
  if (state == BluetoothAdapterState.unauthorized) {
    throw const ChihirosBluetoothException(_bluetoothDenied);
  }
  if (state != BluetoothAdapterState.on && Platform.isAndroid) {
    try {
      await FlutterBluePlus.turnOn();
      state = await FlutterBluePlus.adapterState
          .where((s) => s == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 10));
    } on Object {
      // Handled below.
    }
  }
  if (state != BluetoothAdapterState.on &&
      state != BluetoothAdapterState.unknown) {
    throw const ChihirosBluetoothException(
      'Bluetooth is off. Turn it on and try again.',
    );
  }
}

/// [ChihirosConnector] on the phone's Bluetooth: connects to the device's
/// UART service.
Future<ChihirosLink> connectChihiros(String id) async {
  await _ensureBluetoothOn();
  final device = BluetoothDevice.fromId(id);
  try {
    await device.connect(
      // Aquarium Checker is a personal, non-commercial app.
      license: License.nonprofit,
      timeout: const Duration(seconds: 15),
    );
    final services = await device.discoverServices();
    BluetoothCharacteristic? rx;
    BluetoothCharacteristic? tx;
    for (final service in services) {
      if (service.uuid.str128.toLowerCase() != chihirosUartService) continue;
      for (final c in service.characteristics) {
        final uuid = c.uuid.str128.toLowerCase();
        if (uuid == chihirosUartRx) rx = c;
        if (uuid == chihirosUartTx) tx = c;
      }
    }
    if (rx == null) {
      throw const ChihirosBluetoothException(
        'This device does not speak the Chihiros protocol.',
      );
    }
    if (tx != null && (tx.properties.notify || tx.properties.indicate)) {
      // Some devices only accept commands once answers are subscribed to.
      await tx.setNotifyValue(true).catchError((Object _) => false);
    }
    return _BleLink(device, rx);
  } on Object catch (e) {
    await device.disconnect().catchError((Object _) {});
    throw bluetoothError(e, 'Could not connect');
  }
}

class _BleLink implements ChihirosLink {
  _BleLink(this._device, this._rx) {
    _done = _device.connectionState
        .where((s) => s == BluetoothConnectionState.disconnected)
        .first;
  }

  final BluetoothDevice _device;
  final BluetoothCharacteristic _rx;
  late final Future<void> _done;

  @override
  Future<void> get done => _done;

  @override
  Future<void> write(List<int> bytes) => _rx.write(
    bytes,
    withoutResponse:
        _rx.properties.writeWithoutResponse && !_rx.properties.write,
  );

  @override
  Future<void> close() => _device.disconnect();
}
