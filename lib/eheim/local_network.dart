import 'dart:io';

import 'package:flutter/services.dart';

export 'package:aquarium_core/eheim/finder.dart' show LocalNetworkAccess;

const _channel = MethodChannel('aquarium_checker/local_network');

/// Android 17 blocks apps from the home network until the user allows the
/// "Nearby devices" (local network) permission. This asks for it when needed.
/// Platforms without the check (older Android, tests) are always allowed.
Future<bool> requestLocalNetworkAccess() async {
  if (!Platform.isAndroid) return true;
  try {
    return await _channel.invokeMethod<bool>('request') ?? true;
  } on MissingPluginException {
    return true;
  } on PlatformException {
    return false;
  }
}

/// Shown when the permission is refused.
const localNetworkDeniedMessage =
    'Aquarium Checker is not allowed to reach devices on your Wi-Fi. '
    'Allow it in Settings › Apps › Aquarium Checker › Permissions › '
    'Nearby devices, then try again.';
