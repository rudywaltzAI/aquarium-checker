import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';

import 'feeder.dart';
import 'filter.dart';
import 'finder.dart';
import 'heater.dart';
import 'protocol.dart';

/// An open connection to an EHEIM digital device.
abstract interface class EheimConnection {
  /// Raw text frames from the device.
  Stream<dynamic> get messages;
  void send(String text);
  Future<void> close();
}

typedef EheimConnector = Future<EheimConnection> Function(Uri uri);

/// Default host of an EHEIM digital device on the local network.
const String eheimDefaultHost = 'eheimdigital.local';

enum HubState { disconnected, connecting, connected }

/// One device in an EHEIM digital network.
class EheimDevice {
  EheimDevice(this.info);

  EheimDeviceInfo info;

  /// The name the user gave the device in this app, if any.
  String? customName;

  /// The latest status message, once received. Only for supported types.
  Map<String, dynamic>? data;

  String get macAddress => info.macAddress;
  EheimDeviceType? get type => info.type;

  /// The name given in this app, else the name set in the EHEIM app, else
  /// the model.
  String get title =>
      customName ?? (info.name.isNotEmpty ? info.name : modelName);

  String get modelName {
    if (filter?.model case final model?) return model.displayName;
    return info.modelName;
  }

  FilterStatus? get filter =>
      _status(EheimDeviceType.filter, FilterStatus.fromJson);
  HeaterStatus? get heater =>
      _status(EheimDeviceType.heater, HeaterStatus.fromJson);
  FeederStatus? get feeder =>
      _status(EheimDeviceType.feeder, FeederStatus.fromJson);

  T? _status<T>(
    EheimDeviceType wanted,
    T Function(Map<String, dynamic>) parse,
  ) {
    final data = this.data;
    return type == wanted && data != null ? parse(data) : null;
  }
}

/// A connection to one EHEIM digital network over Wi-Fi.
///
/// All EHEIM digital devices in a home join one mesh network; the device at
/// [host] passes messages on to the others. The hub finds every device in
/// the mesh and keeps the status of the supported ones up to date.
///
/// Pure Dart, shared by the app and the server: a subclass says how changes
/// are announced ([changed]) and calls [shutdown] when it is done.
abstract class EheimHubBase {
  EheimHubBase(
    String host, {
    EheimConnector? connector,
    this.pollInterval = const Duration(seconds: 5),
    LocalNetworkAccess? localNetworkAccess,
    DateTime Function()? clock,
    this.deniedMessage = 'Not allowed to reach devices on the local network.',
  }) : host = host.trim(),
       _connector = connector ?? _webSocketConnector,
       _localNetworkAccess = localNetworkAccess ?? _alwaysAllowed,
       _clock = clock ?? DateTime.now;

  static Future<bool> _alwaysAllowed() async => true;

  final String host;
  final EheimConnector _connector;
  final LocalNetworkAccess _localNetworkAccess;
  final Duration pollInterval;
  final DateTime Function() _clock;

  /// The error shown when [LocalNetworkAccess] is refused.
  final String deniedMessage;

  EheimConnection? _connection;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pollTimer;
  bool _disposed = false;

  HubState state = HubState.disconnected;
  String? error;

  /// Looks up the name the user gave a device in this app.
  String? Function(String mac)? customNameFor;

  /// Called after [rename], to keep the name.
  void Function(String mac, String? name)? onRenamed;

  /// Whether to connect again by itself after the connection is lost or
  /// cannot be made: soon at first, then every minute.
  bool autoReconnect = false;

  /// Waits between reconnection attempts; the last one repeats.
  static const reconnectDelays = [
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(minutes: 1),
  ];

  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;

  /// Whether a reconnection attempt is waiting to start.
  bool get reconnecting => _reconnectTimer != null;

  final Map<String, EheimDevice> _devices = {};
  final Set<String> _requestedMacs = {};

  final Map<String, DateTime> _pausedUntil = {};
  final Map<String, Timer> _pauseTimers = {};
  final Map<String, int> _lastTurnOffTime = {};

  /// The devices found in the network, in the order they were found.
  List<EheimDevice> get devices => List.unmodifiable(_devices.values);

  EheimDevice? device(String mac) => _devices[mac];

  Future<void> connect() async {
    _cancelReconnect();
    await _close();
    state = HubState.connecting;
    error = null;
    _notify();
    if (!await _localNetworkAccess()) {
      _fail(deniedMessage);
      return;
    }
    try {
      final connection = await _connector(
        Uri(scheme: 'ws', host: host, path: '/ws'),
      );
      if (_disposed) {
        unawaited(connection.close());
        return;
      }
      _connection = connection;
      _subscription = connection.messages.listen(
        _onFrame,
        onError: (Object e) => _fail('Connection error: $e'),
        onDone: () {
          if (_connection == connection) _fail('Connection closed');
        },
      );
      state = HubState.connected;
      _reconnectAttempts = 0;
      _notify();
      // The device also announces the mesh by itself once connected.
      _send(EheimCommands.getMeshNetwork());
      _pollTimer = Timer.periodic(pollInterval, (_) => refresh());
    } on Object catch (e) {
      _fail('Could not connect to $host: $e${connectFailedHint()}');
    }
  }

  /// Closes the connection. The devices found stay listed, without status.
  Future<void> disconnect() async {
    _cancelReconnect();
    await _close();
    if (state != HubState.disconnected) {
      state = HubState.disconnected;
      _notify();
    }
  }

  /// Asks every supported device for its status.
  void refresh() {
    if (_devices.isEmpty) _send(EheimCommands.getMeshNetwork());
    for (final device in _devices.values) {
      _requestData(device);
    }
  }

  /// Names a device in this app. An empty or null [name] goes back to the
  /// name set in the EHEIM app.
  void rename(String mac, String? name) {
    final device = _devices[mac];
    if (device == null) return;
    name = name?.trim();
    if (name != null && name.isEmpty) name = null;
    device.customName = name;
    _notify();
    onRenamed?.call(mac, name);
  }

  /// Sets the name of [mac] kept elsewhere, without calling [onRenamed].
  void applyCustomName(String mac, String? name) {
    final device = _devices[mac];
    if (device == null || device.customName == name) return;
    device.customName = name;
    _notify();
  }

  /// The paused filters and when they will be turned back on.
  Map<String, DateTime> get pauses => Map.unmodifiable(_pausedUntil);

  /// When a paused filter will be turned back on, if it is paused.
  DateTime? pausedUntil(String mac) => _pausedUntil[mac];

  /// Turns a filter off for [duration], then on again.
  ///
  /// The filter turns itself back on a few minutes after any switch-off
  /// ([FilterStatus.turnOffTimeSeconds] counts down to it). For a longer
  /// pause the hub switches it off again just before that, as long as the
  /// app is running: if the app stops, the filter restarts by itself.
  void pauseFilter(String mac, Duration duration) {
    _pauseTimers.remove(mac)?.cancel();
    _lastTurnOffTime.remove(mac);
    _pausedUntil[mac] = _clock().add(duration);
    _pauseTimers[mac] = Timer(duration, () => _endPause(mac));
    command(FilterCommands.setPumpActive(mac, on: false));
    _notify();
  }

  /// Ends a pause, if any, and turns the filter on.
  void resumeFilter(String mac) {
    _stopPause(mac);
    command(FilterCommands.setPumpActive(mac, on: true));
  }

  void _endPause(String mac) {
    if (_pausedUntil.containsKey(mac)) resumeFilter(mac);
  }

  void _stopPause(String mac) {
    _pauseTimers.remove(mac)?.cancel();
    _lastTurnOffTime.remove(mac);
    if (_pausedUntil.remove(mac) != null) _notify();
  }

  /// Keeps a paused filter off until its pause ends.
  void _keepPaused(EheimDevice device) {
    final mac = device.macAddress;
    final until = _pausedUntil[mac];
    final status = device.filter;
    if (until == null || status == null) return;
    final left = until.difference(_clock());
    if (left <= Duration.zero) {
      _endPause(mac);
      return;
    }
    final lastTurnOff = _lastTurnOffTime[mac];
    _lastTurnOffTime[mac] = status.turnOffTimeSeconds;
    if (status.isActive) {
      if (lastTurnOff != null && lastTurnOff > _restartMarginSeconds) {
        // On long before its own restart: someone turned it on by hand.
        _stopPause(mac);
      } else {
        // The pause command is not through yet, or the filter restarted.
        _send(FilterCommands.setPumpActive(mac, on: false));
      }
    } else if (status.turnOffTimeSeconds > 0 &&
        status.turnOffTimeSeconds <= _restartMarginSeconds &&
        left.inSeconds > status.turnOffTimeSeconds) {
      // About to restart by itself: switch off again to restart its timer.
      _send(FilterCommands.setPumpActive(mac, on: false));
    }
  }

  /// Seconds before a filter's own restart in which the hub switches it
  /// off again: a few status polls.
  static const _restartMarginSeconds = 20;

  /// Sends a command to a device, then asks it for its new status.
  void command(Map<String, dynamic> message) {
    _send(message);
    final target = _devices[message['to']];
    if (target != null) _requestData(target);
  }

  /// Handles one text frame from the device. Public for tests.
  @visibleForTesting
  void handleFrame(dynamic frame) => _onFrame(frame);

  void _onFrame(dynamic frame) {
    final Object? decoded;
    try {
      decoded = jsonDecode(frame is String ? frame : utf8.decode(frame));
    } on Object {
      return;
    }
    final messages = decoded is List ? decoded : [decoded];
    var changed = false;
    for (final message in messages) {
      if (message is Map<String, dynamic>) changed |= _onMessage(message);
    }
    if (changed) _notify();
  }

  bool _onMessage(Map<String, dynamic> message) {
    final from = message['from'];
    if (from is! String || from.contains('USER')) return false;
    final title = message['title'];
    switch (title) {
      case 'MESH_NETWORK':
        final clients = message['clientList'];
        if (clients is List) {
          for (final mac in clients.whereType<String>()) {
            _identify(mac);
          }
        }
        return false;
      case 'USRDTA':
        final info = EheimDeviceInfo.fromJson(message);
        final known = _devices[from];
        if (known != null) {
          known.info = info;
        } else {
          final device = EheimDevice(info)
            ..customName = customNameFor?.call(from);
          _devices[from] = device;
          _requestData(device);
        }
        return true;
    }
    final type = EheimDeviceType.fromDataTitle(title);
    if (type == null) return false;
    final device = _devices[from];
    if (device == null) {
      // Status before the device's USRDTA: ask who it is.
      _identify(from);
      return false;
    }
    if (device.type != type) return false;
    device.data = message;
    if (type == EheimDeviceType.filter) _keepPaused(device);
    return true;
  }

  void _identify(String mac) {
    if (!_devices.containsKey(mac) && _requestedMacs.add(mac)) {
      _send(EheimCommands.getUserData(mac));
    }
  }

  void _requestData(EheimDevice device) {
    final type = device.type;
    if (type == null) return;
    final message = EheimCommands.getData(type, device.macAddress);
    if (message != null) _send(message);
  }

  void _send(Map<String, dynamic> message) {
    _connection?.send(jsonEncode(message));
  }

  Future<void> _close() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    final connection = _connection;
    final subscription = _subscription;
    _connection = null;
    _subscription = null;
    _requestedMacs.clear();
    // Without the app watching, the filters restart by themselves.
    for (final timer in _pauseTimers.values) {
      timer.cancel();
    }
    _pauseTimers.clear();
    _pausedUntil.clear();
    _lastTurnOffTime.clear();
    for (final device in _devices.values) {
      device.data = null;
    }
    await subscription?.cancel();
    await connection?.close();
  }

  /// Added to the error when the connection cannot be made.
  @protected
  String connectFailedHint() => host.endsWith('.local')
      ? ' The .local name may not resolve on this network: '
            'enter the IP address of the device.'
      : '';

  /// Connects now if the connection is lost and [autoReconnect] is on, for
  /// example when the app comes back to the screen.
  void reconnectIfLost() {
    if (autoReconnect && state == HubState.disconnected && !_disposed) {
      unawaited(connect());
    }
  }

  void _fail(String message) {
    unawaited(_close());
    state = HubState.disconnected;
    error = message;
    // Without the permission, retrying cannot help.
    if (autoReconnect && !_disposed && message != deniedMessage) {
      final delays = reconnectDelays;
      final delay = delays[_reconnectAttempts.clamp(0, delays.length - 1)];
      _reconnectAttempts++;
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(delay, () {
        _reconnectTimer = null;
        unawaited(connect());
      });
    }
    _notify();
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _notify() {
    if (!_disposed) changed();
  }

  /// Called whenever the connection, the devices or their status change.
  @protected
  void changed();

  /// Closes the connection for good and stops reconnecting.
  @mustCallSuper
  void shutdown() {
    _disposed = true;
    _cancelReconnect();
    unawaited(_close());
  }
}

Future<EheimConnection> _webSocketConnector(Uri uri) async {
  final socket = await WebSocket.connect(uri.toString())
      .timeout(const Duration(seconds: 10));
  return _WebSocketConnection(socket);
}

class _WebSocketConnection implements EheimConnection {
  _WebSocketConnection(this._socket);

  final WebSocket _socket;

  @override
  Stream<dynamic> get messages => _socket;

  @override
  void send(String text) => _socket.add(text);

  @override
  Future<void> close() => _socket.close();
}
