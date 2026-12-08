import 'package:aquarium_checker/devices.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('supports Chihiros over Bluetooth LE', () {
    expect(DeviceBrand.chihiros.displayName, 'Chihiros');
    expect(DeviceBrand.chihiros.connection, ConnectionType.bluetoothLe);
  });

  test('supports EHEIM over Wi-Fi', () {
    expect(DeviceBrand.eheim.displayName, 'EHEIM');
    expect(DeviceBrand.eheim.connection, ConnectionType.wifi);
  });
}
