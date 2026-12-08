/// How the app talks to a device.
enum ConnectionType {
  bluetoothLe('Bluetooth LE'),
  wifi('Wi-Fi');

  const ConnectionType(this.label);

  final String label;
}

/// Aquarium device makers the app supports.
enum DeviceBrand {
  chihiros('Chihiros', ConnectionType.bluetoothLe),
  eheim('EHEIM', ConnectionType.wifi);

  const DeviceBrand(this.displayName, this.connection);

  final String displayName;
  final ConnectionType connection;
}
