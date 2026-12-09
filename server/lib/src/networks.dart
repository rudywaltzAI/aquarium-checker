import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aquarium_core/eheim/flow_history.dart';
import 'package:aquarium_core/eheim/hub.dart';

/// A connection to one EHEIM digital network, for the server.
class ServerHub extends EheimHubBase {
  ServerHub(super.host, {super.connector, super.pollInterval, super.clock});

  final _changes = StreamController<void>.broadcast();

  /// An event after every change of the connection, devices or status.
  Stream<void> get changes => _changes.stream;

  @override
  void changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  String connectFailedHint() => host.endsWith('.local')
      ? ' If the name does not resolve on your network, use Scan network or '
            'enter the IP address of the device.'
      : '';

  @override
  void shutdown() {
    super.shutdown();
    unawaited(_changes.close());
  }
}

/// The hourly flow record of the filters, for the server.
class ServerFlowHistory extends FlowHistoryBase {
  ServerFlowHistory({super.store, super.clock});

  final _changes = StreamController<void>.broadcast();

  /// An event when samples are loaded or recorded.
  Stream<void> get changes => _changes.stream;

  @override
  void changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  void close() {
    super.close();
    unawaited(_changes.close());
  }
}

/// Keeps each filter's flow samples in a text file in [directory], in the
/// same format as the app ([encodeFlowSamples]).
class FileFlowHistoryStore implements FlowHistoryStore {
  FileFlowHistoryStore(this.directory);

  final String directory;

  File _file(String mac) =>
      File('$directory/${mac.replaceAll(RegExp('[^0-9A-Za-z]'), '-')}.txt');

  @override
  Future<List<FlowSample>> load(String mac) async {
    final file = _file(mac);
    if (!await file.exists()) return [];
    return decodeFlowSamples(await file.readAsString());
  }

  @override
  Future<void> save(String mac, List<FlowSample> samples) async {
    final file = _file(mac);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(encodeFlowSamples(samples));
    await temp.rename(file.path);
  }
}

/// What the server remembers between runs.
class SavedConfig {
  SavedConfig({List<String>? hosts, Map<String, String>? names})
    : hosts = [...?hosts],
      names = {...?names};

  factory SavedConfig.fromJson(Map<String, dynamic> json) => SavedConfig(
    hosts: [...?(json['hosts'] as List?)?.whereType<String>()],
    names: {
      for (final MapEntry(:key, :value)
          in ((json['names'] as Map?) ?? const {}).entries)
        if (key is String && value is String) key: value,
    },
  );

  /// Addresses of the saved EHEIM networks.
  final List<String> hosts;

  /// Names given to devices in Aquarium Checker, by MAC address.
  final Map<String, String> names;

  Map<String, dynamic> toJson() => {'hosts': hosts, 'names': names};
}

abstract interface class ConfigStore {
  Future<SavedConfig> load();
  Future<void> save(SavedConfig config);
}

/// Keeps the configuration in a JSON file.
class FileConfigStore implements ConfigStore {
  FileConfigStore(this.path);

  /// `~/.aquarium-checker/server.json`.
  factory FileConfigStore.inHome() {
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return FileConfigStore('$home/.aquarium-checker/server.json');
  }

  final String path;

  /// Where the flow history goes: a folder next to the configuration file.
  String get flowHistoryDirectory => '${File(path).parent.path}/flow-history';

  @override
  Future<SavedConfig> load() async {
    final file = File(path);
    if (!await file.exists()) return SavedConfig();
    final json = jsonDecode(await file.readAsString());
    return json is Map<String, dynamic>
        ? SavedConfig.fromJson(json)
        : SavedConfig();
  }

  @override
  Future<void> save(SavedConfig config) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    // Write a copy first so a crash cannot leave half a file.
    final temp = File('$path.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(config.toJson()),
    );
    await temp.rename(path);
  }
}

class MemoryConfigStore implements ConfigStore {
  MemoryConfigStore([SavedConfig? config]) : config = config ?? SavedConfig();

  SavedConfig config;

  @override
  Future<SavedConfig> load() async =>
      SavedConfig(hosts: config.hosts, names: config.names);

  @override
  Future<void> save(SavedConfig config) async =>
      this.config = SavedConfig(hosts: config.hosts, names: config.names);
}

typedef ServerHubFactory = ServerHub Function(String host);

/// The saved EHEIM networks, each kept connected, and the names given to
/// their devices.
class ServerNetworks {
  ServerNetworks({
    required this.store,
    ServerHubFactory? hubFactory,
    ServerFlowHistory? flowHistory,
  }) : _hubFactory = hubFactory ?? ServerHub.new,
       flowHistory = flowHistory ?? ServerFlowHistory() {
    _historyChanges = this.flowHistory.changes.listen((_) => _changed());
  }

  final ConfigStore store;
  final ServerHubFactory _hubFactory;

  /// The hourly flow record of the filters, taken while the server runs.
  final ServerFlowHistory flowHistory;
  late final StreamSubscription<void> _historyChanges;

  final List<ServerHub> _hubs = [];
  final Map<ServerHub, StreamSubscription<void>> _subscriptions = {};
  final Map<String, String> _names = {};
  final _changes = StreamController<void>.broadcast();

  List<ServerHub> get hubs => List.unmodifiable(_hubs);

  /// An event after every change in any network.
  Stream<void> get changes => _changes.stream;

  ServerHub? hubFor(String host) {
    host = host.trim();
    for (final hub in _hubs) {
      if (hub.host == host) return hub;
    }
    return null;
  }

  /// Loads the saved networks and connects to them.
  Future<void> restore() async {
    final config = await store.load();
    _names.addAll(config.names);
    final added = [
      for (final host in config.hosts)
        if (hubFor(host) == null) _attach(host),
    ];
    _changed();
    await Future.wait([for (final hub in added) hub.connect()]);
  }

  /// Saves the network at [host] and connects to it. A host already saved
  /// is reconnected if it lost its connection.
  Future<ServerHub> add(String host) async {
    host = host.trim();
    if (host.isEmpty) throw ArgumentError('Enter an address');
    final existing = hubFor(host);
    if (existing != null) {
      existing.reconnectIfLost();
      return existing;
    }
    final hub = _attach(host);
    _changed();
    await _save();
    unawaited(hub.connect());
    return hub;
  }

  /// Forgets the network at [host]. Returns whether it was saved.
  Future<bool> remove(String host) async {
    final hub = hubFor(host);
    if (hub == null) return false;
    _hubs.remove(hub);
    await _subscriptions.remove(hub)?.cancel();
    hub.shutdown();
    _changed();
    await _save();
    return true;
  }

  ServerHub _attach(String host) {
    final hub = _hubFactory(host)
      ..autoReconnect = true
      ..customNameFor = ((mac) => _names[mac])
      ..onRenamed = _renamed;
    _hubs.add(hub);
    _subscriptions[hub] = hub.changes.listen((_) {
      for (final device in hub.devices) {
        if (device.filter case final status?) flowHistory.record(status);
      }
      _changed();
    });
    return hub;
  }

  void _renamed(String mac, String? name) {
    if (name == null) {
      _names.remove(mac);
    } else {
      _names[mac] = name;
    }
    for (final hub in _hubs) {
      hub.applyCustomName(mac, name);
    }
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      await store.save(
        SavedConfig(hosts: [for (final hub in _hubs) hub.host], names: _names),
      );
    } on Object catch (e) {
      stderr.writeln('Could not save the configuration: $e');
    }
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> close() async {
    for (final subscription in _subscriptions.values) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    for (final hub in _hubs) {
      hub.shutdown();
    }
    _hubs.clear();
    await _historyChanges.cancel();
    flowHistory.close();
    await _changes.close();
  }
}
