/// What the shared Chihiros code needs from a Bluetooth LE stack. The app
/// implements it with `flutter_blue_plus`, the server with a native helper.
library;

import 'protocol.dart';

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

/// Thrown when Bluetooth cannot be used; the message is for the user.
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

/// An open Bluetooth connection to a Chihiros device.
abstract interface class ChihirosLink {
  Future<void> write(List<int> bytes);

  /// Completes when the device drops the connection.
  Future<void> get done;

  Future<void> close();
}

/// Opens a connection to the Bluetooth device with [id].
typedef ChihirosConnector = Future<ChihirosLink> Function(String id);
