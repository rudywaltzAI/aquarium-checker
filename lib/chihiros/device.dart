import 'package:aquarium_core/chihiros/device.dart';
import 'package:flutter/foundation.dart';

export 'package:aquarium_core/chihiros/bluetooth.dart'
    show ChihirosConnector, ChihirosLink;
export 'package:aquarium_core/chihiros/device.dart';

/// A saved Chihiros device in the app: the shared [ChihirosDeviceBase] as a
/// [ChangeNotifier] for the screens.
class ChihirosDevice extends ChihirosDeviceBase with ChangeNotifier {
  ChihirosDevice({
    required super.id,
    required super.advertisedName,
    super.kind,
    super.customName,
    required super.connector,
    super.clock,
  });

  @override
  void changed() => notifyListeners();

  @override
  void dispose() {
    shutdown();
    super.dispose();
  }
}
