import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'filter.dart';
import 'filter_store.dart';
import 'local_network.dart';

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

enum FilterConnectionState { disconnected, connecting, connected }

/// Connects to an EHEIM digital network over Wi-Fi, finds the professionel 5e
/// filter in it and keeps its [status] up to date.
///
/// With a [store], the address of the last filter found is saved, so the app
/// can reconnect to it with [restore].
class FilterController extends ChangeNotifier {
  FilterController({
    EheimConnector? connector,
    this.store,
    this.pollInterval = const Duration(seconds: 5),
    LocalNetworkAccess? localNetworkAccess,
  }) : _connector = connector ?? _webSocketConnector,
       _localNetworkAccess = localNetworkAccess ?? requestLocalNetworkAccess;

  final LocalNetworkAccess _localNetworkAccess;

  final EheimConnector _connector;
  final FilterStore? store;
  final Duration pollInterval;

  /// The address of the saved filter, if there is one.
  String? savedHost;

  String? _host;

  EheimConnection? _connection;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pollTimer;

  FilterConnectionState connectionState = FilterConnectionState.disconnected;
  String? error;

  /// The filter's device details, once it has been found.
  EheimDeviceInfo? device;

  /// The latest filter state, once received.
  FilterStatus? status;

  final Set<String> _requestedMacs = {};

  /// Loads the saved filter address and connects to it. Returns the address,
  /// or null if no filter is saved.
  Future<String?> restore() async {
    final String? host;
    try {
      host = await store?.loadHost();
    } on Object {
      return null;
    }
    if (host == null || host.isEmpty) return null;
    savedHost = host;
    notifyListeners();
    await connect(host);
    return host;
  }

  /// Removes the saved filter address.
  Future<void> forget() async {
    savedHost = null;
    notifyListeners();
    await store?.clear();
  }

  Future<void> connect(String host) async {
    await disconnect();
    host = host.trim();
    _host = host;
    connectionState = FilterConnectionState.connecting;
    error = null;
    notifyListeners();
    if (!await _localNetworkAccess()) {
      _fail(localNetworkDeniedMessage);
      return;
    }
    try {
      final connection = await _connector(
        Uri(scheme: 'ws', host: host, path: '/ws'),
      );
      _connection = connection;
      _subscription = connection.messages.listen(
        _onFrame,
        onError: (Object e) => _fail('Connection error: $e'),
        onDone: () {
          if (_connection == connection) _fail('Connection closed');
        },
      );
      connectionState = FilterConnectionState.connected;
      notifyListeners();
      // The device announces itself (MESH_NETWORK, USRDTA) once connected.
      _pollTimer = Timer.periodic(pollInterval, (_) => refresh());
    } on Object catch (e) {
      final hint = host.endsWith('.local')
          ? ' Your phone or Wi-Fi extender may not pass on .local names: '
                'tap Search network or enter the IP address of the filter.'
          : '';
      _fail('Could not connect to $host: $e$hint');
    }
  }

  Future<void> disconnect() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    final connection = _connection;
    final subscription = _subscription;
    _connection = null;
    _subscription = null;
    _requestedMacs.clear();
    device = null;
    status = null;
    if (connectionState != FilterConnectionState.disconnected) {
      connectionState = FilterConnectionState.disconnected;
      notifyListeners();
    }
    await subscription?.cancel();
    await connection?.close();
  }

  /// Asks the filter for its current state.
  void refresh() {
    final mac = device?.macAddress;
    if (mac != null) _send(EheimCommands.getFilterData(mac));
  }

  void setActive(bool on) {
    final mac = device?.macAddress;
    if (mac == null) return;
    _send(EheimCommands.setPumpActive(mac, on: on));
    refresh();
  }

  void setMode(FilterMode mode) {
    final current = status;
    if (current == null) return;
    _send(EheimCommands.setMode(current, mode));
    refresh();
  }

  void setManualSpeed(double speedHz) {
    final mac = device?.macAddress;
    if (mac == null) return;
    _send(EheimCommands.manualMode(mac, speedHz));
    refresh();
  }

  void setFlowStep(int step) {
    final mac = device?.macAddress;
    if (mac == null) return;
    _send(EheimCommands.constantFlowMode(mac, step));
    refresh();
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
    if (changed) notifyListeners();
  }

  bool _onMessage(Map<String, dynamic> message) {
    final from = message['from'];
    if (from is! String || from.contains('USER')) return false;
    switch (message['title']) {
      case 'MESH_NETWORK':
        final clients = message['clientList'];
        if (clients is List && device == null) {
          for (final mac in clients.whereType<String>()) {
            if (_requestedMacs.add(mac)) {
              _send(EheimCommands.getUserData(mac));
            }
          }
        }
        return false;
      case 'USRDTA':
        if (device != null) return false;
        final info = EheimDeviceInfo.fromJson(message);
        if (!info.isExternalFilter) return false;
        device = info;
        refresh();
        _saveHost();
        return true;
      case 'FILTER_DATA':
        if (device == null) {
          // Filter data before its USRDTA: ask who it is.
          if (_requestedMacs.add(from)) {
            _send(EheimCommands.getUserData(from));
          }
          return false;
        }
        if (from != device!.macAddress) return false;
        status = FilterStatus.fromJson(message);
        return true;
    }
    return false;
  }

  /// Remembers the address once a filter has really been found there.
  void _saveHost() {
    final host = _host;
    if (host == null || host == savedHost || store == null) return;
    savedHost = host;
    store!.saveHost(host).catchError((Object _) {});
  }

  void _send(Map<String, dynamic> message) {
    _connection?.send(jsonEncode(message));
  }

  void _fail(String message) {
    _pollTimer?.cancel();
    _pollTimer = null;
    final connection = _connection;
    _connection = null;
    _subscription?.cancel();
    _subscription = null;
    connection?.close();
    connectionState = FilterConnectionState.disconnected;
    error = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _subscription?.cancel();
    _connection?.close();
    super.dispose();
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
