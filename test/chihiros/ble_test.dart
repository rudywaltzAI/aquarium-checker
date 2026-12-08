import 'package:aquarium_checker/chihiros/ble.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('explains a refused Bluetooth permission', () {
    final error = bluetoothError(
      PlatformException(
        code: 'startScan',
        message:
            'Permission android.permission.BLUETOOTH_SCAN required to scan '
            'devices',
      ),
      'Bluetooth scan failed',
    );
    expect(error.message, contains('Nearby devices'));
  });

  test('explains that Bluetooth is off', () {
    final error = bluetoothError(
      PlatformException(
        code: 'startScan',
        message: 'Bluetooth must be turned on',
      ),
      'Bluetooth scan failed',
    );
    expect(error.message, startsWith('Bluetooth is off'));
  });

  test('passes other errors on', () {
    final error = bluetoothError(
      PlatformException(code: 'connect', message: 'GATT error 133'),
      'Could not connect',
    );
    expect(error.message, 'Could not connect: GATT error 133');
  });
}
