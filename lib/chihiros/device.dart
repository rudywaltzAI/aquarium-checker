import 'dart:async';

import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:flutter/foundation.dart';

/// An open Bluetooth connection to a Chihiros device.
abstract interface class ChihirosLink {
  Future<void> write(List<int> bytes);

  /// Completes when the device drops the connection.
  Future<void> get done;

  Future<void> close();
}

/// Opens a connection to the Bluetooth device with [id].
typedef ChihirosConnector = Future<ChihirosLink> Function(String id);

enum ChihirosState { disconnected, connecting, connected }

/// A saved Chihiros device.
///
/// A Bluetooth device takes one connection at a time, so the app connects
/// only while the device's page is open (see [open] and [close]) and leaves
/// it free for the Chihiros app otherwise.
class ChihirosDevice extends ChangeNotifier {
  ChihirosDevice({
    required this.id,
    required this.advertisedName,
    ChihirosKind? kind,
    this.customName,
    required this._connector,
    DateTime Function()? clock,
  }) : kind = kind ?? ChihirosModel.fromName(advertisedName).kind,
       _clock = clock ?? DateTime.now;

  /// The Bluetooth address (Android) or identifier (iOS).
  final String id;

  /// The name the device advertises, like `DYNWRGB1A2B3C`.
  final String advertisedName;

  /// What the device is; recognised from its name or chosen by the user.
  ChihirosKind kind;

  /// The name the user gave the device in this app, if any.
  String? customName;

  final ChihirosConnector _connector;
  final DateTime Function() _clock;
  final _commands = ChihirosCommands();

  ChihirosLink? _link;
  int _users = 0;
  bool _disposed = false;

  ChihirosState state = ChihirosState.disconnected;
  String? error;

  /// Brightness last set from this app, by channel. Lights do not report
  /// their brightness, so this is all the app knows.
  final Map<int, int> brightness = {};

  ChihirosModel get model => ChihirosModel.fromName(advertisedName);

  String get modelName => model.name;

  String get title => customName ?? modelName;

  List<String> get channels => lightChannels(model);

  /// Tells listeners that [kind] or [customName] changed.
  void changed() => notifyListeners();

  /// Starts using the device: connects unless already connected.
  ///
  /// Safe to call while widgets build: the connection starts afterwards.
  void open() {
    _users++;
    scheduleMicrotask(() {
      if (_users > 0 && !_disposed && state == ChihirosState.disconnected) {
        connect();
      }
    });
  }

  /// Stops using the device: disconnects when nothing else uses it.
  ///
  /// Safe to call while widgets are disposed: it disconnects afterwards.
  void close() {
    if (_users > 0) _users--;
    scheduleMicrotask(() {
      if (_users == 0 && !_disposed) disconnect();
    });
  }

  Future<void> connect() async {
    if (state != ChihirosState.disconnected) return;
    _set(ChihirosState.connecting, null);
    ChihirosLink link;
    try {
      link = await _connector(id).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      _set(ChihirosState.disconnected, _notFound);
      return;
    } on Object catch (e) {
      _set(ChihirosState.disconnected, _describe(e));
      return;
    }
    if (_disposed || state != ChihirosState.connecting || _users == 0) {
      unawaited(link.close().catchError((Object _) {}));
      if (state == ChihirosState.connecting) _set(ChihirosState.disconnected);
      return;
    }
    _link = link;
    _set(ChihirosState.connected, null);
    unawaited(
      link.done.whenComplete(() {
        if (_link != link) return;
        _link = null;
        _set(ChihirosState.disconnected, 'The connection was lost.');
      }),
    );
    // Lights run their schedule on their own clock.
    if (kind == ChihirosKind.light) await syncTime();
  }

  Future<void> disconnect() async {
    final link = _link;
    _link = null;
    if (state != ChihirosState.disconnected) {
      _set(ChihirosState.disconnected, null);
    }
    await link?.close().catchError((Object _) {});
  }

  /// Sets [channel] of a light to [level] percent.
  Future<void> setBrightness(int channel, int level) async {
    brightness[channel] = level;
    notifyListeners();
    await _send(_commands.brightness(channel, level));
  }

  /// Sets every channel of a light to [level] percent.
  Future<void> setAll(int level) async {
    for (var channel = 0; channel < channels.length; channel++) {
      await setBrightness(channel, level);
    }
  }

  /// Lets a light follow the schedule saved in it.
  Future<void> autoMode() async {
    brightness.clear();
    notifyListeners();
    await _send(_commands.autoMode());
  }

  /// Sets the device's clock to the phone's.
  Future<void> syncTime() => _send(_commands.setTime(_clock()));

  Future<void> _send(List<int> bytes) async {
    final link = _link;
    if (link == null) return;
    try {
      await link.write(bytes);
    } on Object catch (e) {
      if (_link == link) error = _describe(e);
      notifyListeners();
    }
  }

  void _set(ChihirosState state, [String? error]) {
    this.state = state;
    this.error = error;
    if (!_disposed) notifyListeners();
  }

  static const _notFound =
      'The device did not answer. Check that it is on and nearby, and that '
      'the Chihiros app is not connected to it.';

  static String _describe(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  @override
  void dispose() {
    _disposed = true;
    _users = 0;
    final link = _link;
    _link = null;
    link?.close().catchError((Object _) {});
    super.dispose();
  }
}
