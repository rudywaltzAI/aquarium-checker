import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps the app running in the background, with an ongoing notification,
/// while it has work to finish (a paused filter to keep off), and shows
/// alerts.
abstract interface class BackgroundRunner {
  /// Starts running in the background, or changes the notification [text].
  Future<void> show(String text);
  Future<void> stop();

  /// Asks for permission to show the notification, where needed.
  Future<void> requestNotifications();

  /// Shows an alert notification, replacing an earlier one with the same
  /// [key].
  Future<void> alert(String key, String title, String text);

  /// Removes the alert with [key], if shown.
  Future<void> dismissAlert(String key);
}

/// [BackgroundRunner] on an Android foreground service (`PauseService`).
/// Does nothing on other platforms.
class AndroidBackgroundRunner implements BackgroundRunner {
  const AndroidBackgroundRunner();

  static const _channel = MethodChannel('aquarium_checker/background');

  @override
  Future<void> show(String text) => _call('show', text);

  @override
  Future<void> stop() => _call('stop');

  @override
  Future<void> requestNotifications() => _call('requestNotifications');

  @override
  Future<void> alert(String key, String title, String text) =>
      _call('alert', {'key': key, 'title': title, 'text': text});

  @override
  Future<void> dismissAlert(String key) => _call('dismissAlert', key);

  Future<void> _call(String method, [Object? argument]) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on MissingPluginException {
      // No service: the filters restart by themselves.
    } on PlatformException {
      // Not allowed to start now: the filters restart by themselves.
    }
  }
}
