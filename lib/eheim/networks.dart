import 'dart:async';

import 'package:aquarium_core/eheim/filter.dart';
import 'package:flutter/foundation.dart';

import '../background.dart';
import 'flow_history.dart';
import 'hub.dart';
import 'store.dart';

typedef HubFactory = EheimHub Function(String host);

/// The user's saved EHEIM networks and the devices in them.
///
/// Usually there is one network: every EHEIM digital device in a home joins
/// the same mesh. Separate meshes (another room, another router) are added
/// as more networks.
class EheimNetworks extends ChangeNotifier {
  EheimNetworks({
    this.store,
    HubFactory? hubFactory,
    this.background = const AndroidBackgroundRunner(),
    FlowHistory? flowHistory,
  }) : _hubFactory = hubFactory ?? EheimHub.new,
       flowHistory = flowHistory ?? FlowHistory();

  final EheimStore? store;
  final HubFactory _hubFactory;

  /// Keeps the app running while a filter is paused, and shows alerts.
  final BackgroundRunner background;

  /// The hourly flow record of the filters.
  final FlowHistory flowHistory;

  /// Whether the app keeps running in the background, with an ongoing
  /// notification, to watch the filters: fault alerts and the hourly flow
  /// record then keep working when the app is closed. (Saved networks
  /// reconnect by themselves either way: see [EheimHub.autoReconnect].)
  bool get keepRunning => _keepRunning;
  bool _keepRunning = false;

  /// Renews the background locks while running in the background.
  Timer? _watchTimer;

  /// The fault each filter was last alerted for.
  final Map<String, FilterError> _alerted = {};
  bool _askedForNotifications = false;

  /// The notification text while running in the background, if it is.
  String? _backgroundText;
  final List<EheimHub> _hubs = [];
  final Map<String, String> _names = {};

  List<EheimHub> get hubs => List.unmodifiable(_hubs);

  /// Every device in every network, each listed once even if two saved
  /// addresses reach the same mesh.
  List<(EheimHub, EheimDevice)> get devices {
    final seen = <String>{};
    return [
      for (final hub in _hubs)
        for (final device in hub.devices)
          if (seen.add(device.macAddress)) (hub, device),
    ];
  }

  /// A hub that is not saved yet, for finding devices at [host].
  EheimHub createHub(String host) => _withNames(_hubFactory(host));

  EheimHub? hubFor(String host) {
    host = host.trim();
    for (final hub in _hubs) {
      if (hub.host == host) return hub;
    }
    return null;
  }

  /// Loads the saved networks and connects to them.
  Future<void> restore() async {
    List<String> hosts;
    try {
      hosts = await store?.loadHosts() ?? const [];
      _names.addAll(await store?.loadNames() ?? const {});
      _keepRunning = await store?.loadKeepRunning() ?? false;
    } on Object {
      hosts = const [];
    }
    _updateBackground();
    final added = [
      for (final host in hosts)
        if (hubFor(host) == null) _attach(_hubFactory(host)),
    ];
    if (added.isEmpty) return;
    notifyListeners();
    await Future.wait([for (final hub in added) hub.connect()]);
  }

  /// Saves [hub], made with [createHub], and takes ownership of it. If its
  /// address is already saved, [hub] is disposed and the saved one is used.
  Future<EheimHub> adopt(EheimHub hub) async {
    final existing = hubFor(hub.host);
    if (existing != null) {
      if (existing != hub) hub.dispose();
      if (existing.state == HubState.disconnected) {
        unawaited(existing.connect());
      }
      return existing;
    }
    _attach(hub);
    notifyListeners();
    _updateBackground();
    await _save();
    return hub;
  }

  /// Forgets a saved network and closes its connection.
  Future<void> remove(EheimHub hub) async {
    if (!_hubs.remove(hub)) return;
    hub.removeListener(_onHubChanged);
    hub.dispose();
    notifyListeners();
    _updateBackground();
    await _save();
  }

  /// Reconnects every saved network that lost its connection, for example
  /// when the app comes back to the screen.
  void reconnectLost() {
    for (final hub in _hubs) {
      hub.reconnectIfLost();
    }
  }

  /// Turns [keepRunning] on or off, and keeps the choice.
  Future<void> setKeepRunning(bool on) async {
    if (on == _keepRunning) return;
    _keepRunning = on;
    notifyListeners();
    _updateBackground();
    try {
      await store?.saveKeepRunning(on);
    } on Object {
      // Not saved: applies until the app closes.
    }
  }

  void _onHubChanged() {
    notifyListeners();
    _updateBackground();
    _updateAlerts();
    for (final (_, device) in devices) {
      if (device.filter case final status?) flowHistory.record(status);
    }
  }

  /// Shows a notification when a filter reports a fault, and removes it
  /// once the filter runs normally again. Works while the app runs, in the
  /// foreground or in the background.
  void _updateAlerts() {
    for (final (_, device) in devices) {
      final status = device.filter;
      if (status == null) continue;
      final mac = device.macAddress;
      if (!_askedForNotifications) {
        _askedForNotifications = true;
        unawaited(background.requestNotifications());
      }
      final error = status.error;
      if (error == null) {
        if (_alerted.remove(mac) != null) {
          unawaited(background.dismissAlert(mac));
        }
      } else if (_alerted[mac] != error) {
        _alerted[mac] = error;
        unawaited(
          background.alert(
            mac,
            '${device.title}: ${error.label}',
            error.advice,
          ),
        );
      }
    }
  }

  /// Keeps the app running in the background while a filter is paused, so
  /// the pause outlasts the filter's own restart, or always if
  /// [keepRunning].
  void _updateBackground() {
    final paused = [
      for (final hub in _hubs)
        for (final MapEntry(key: mac, value: until) in hub.pauses.entries)
          (hub.device(mac)?.title ?? 'Filter', until),
    ];
    final String? text;
    if (paused.isEmpty) {
      text = _keepRunning && _hubs.isNotEmpty ? watchingTitle : null;
    } else if (paused.length == 1) {
      text = '${paused.single.$1} paused until ${_time(paused.single.$2)}';
    } else {
      final last = paused
          .map((p) => p.$2)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      text = '${paused.length} filters paused, until ${_time(last)}';
    }
    _updateWatchTimer(text != null);
    if (text == _backgroundText) return;
    final starting = _backgroundText == null;
    _backgroundText = text;
    if (text == null) {
      unawaited(background.stop());
    } else {
      if (starting) unawaited(background.requestNotifications());
      unawaited(
        background.show(text, _detail(text), watching: text == watchingTitle),
      );
    }
  }

  /// The notification title while the app only watches the filters.
  static const watchingTitle = 'Watching your filters';

  static String _detail(String title) => title == watchingTitle
      ? 'Fault alerts and the hourly flow record keep working.'
      : 'Aquarium Checker keeps it off until then.';

  void _updateWatchTimer(bool running) {
    if (!running) {
      _watchTimer?.cancel();
      _watchTimer = null;
      return;
    }
    // The wake and Wi-Fi locks lapse after a day: renew them twice a day.
    _watchTimer ??= Timer.periodic(const Duration(hours: 12), (_) {
      if (_backgroundText case final text?) {
        unawaited(
          background.show(text, _detail(text), watching: text == watchingTitle),
        );
      }
    });
  }

  static String _time(DateTime time) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}';
  }

  EheimHub _withNames(EheimHub hub) => hub
    ..customNameFor = ((mac) => _names[mac])
    ..onRenamed = _renamed
    ..flowHistory = flowHistory;

  /// Keeps a name given on [EheimHub.rename] and shows it in every network
  /// the device is reached through.
  void _renamed(String mac, String? name) {
    if (name == null) {
      _names.remove(mac);
    } else {
      _names[mac] = name;
    }
    for (final hub in _hubs) {
      hub.applyCustomName(mac, name);
    }
    store?.saveNames(Map.of(_names)).catchError((Object _) {});
  }

  EheimHub _attach(EheimHub hub) {
    _withNames(hub).autoReconnect = true;
    _hubs.add(hub);
    hub.addListener(_onHubChanged);
    return hub;
  }

  Future<void> _save() async {
    try {
      await store?.saveHosts([for (final hub in _hubs) hub.host]);
    } on Object {
      // Not saved: the network is still used until the app closes.
    }
  }

  @override
  void dispose() {
    if (_backgroundText != null) unawaited(background.stop());
    _watchTimer?.cancel();
    for (final hub in _hubs) {
      hub.removeListener(_onHubChanged);
      hub.dispose();
    }
    _hubs.clear();
    flowHistory.dispose();
    super.dispose();
  }
}
