import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the addresses of the user's EHEIM networks between app launches.
abstract interface class EheimStore {
  Future<List<String>> loadHosts();
  Future<void> saveHosts(List<String> hosts);

  /// Names the user gave devices in this app, by MAC address.
  Future<Map<String, String>> loadNames();
  Future<void> saveNames(Map<String, String> names);

  /// Whether the app keeps running in the background to watch the filters.
  Future<bool> loadKeepRunning();
  Future<void> saveKeepRunning(bool on);
}

/// [EheimStore] on the phone's app preferences.
class SharedPreferencesEheimStore implements EheimStore {
  SharedPreferencesEheimStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _hostsKey = 'eheim_hosts';
  static const _namesKey = 'eheim_device_names';
  static const _keepRunningKey = 'eheim_keep_running';

  /// Where earlier versions kept the address of their single filter.
  static const _legacyHostKey = 'eheim_filter_host';

  final SharedPreferencesAsync _preferences;

  @override
  Future<List<String>> loadHosts() async {
    final hosts = await _preferences.getStringList(_hostsKey);
    if (hosts != null) return hosts;
    final legacy = await _preferences.getString(_legacyHostKey);
    return [if (legacy != null && legacy.isNotEmpty) legacy];
  }

  @override
  Future<void> saveHosts(List<String> hosts) async {
    await _preferences.setStringList(_hostsKey, hosts);
    await _preferences.remove(_legacyHostKey);
  }

  @override
  Future<Map<String, String>> loadNames() async {
    final json = await _preferences.getString(_namesKey);
    if (json == null) return {};
    try {
      final names = jsonDecode(json);
      if (names is! Map) return {};
      return {
        for (final MapEntry(:key, :value) in names.entries)
          if (key is String && value is String) key: value,
      };
    } on FormatException {
      return {};
    }
  }

  @override
  Future<void> saveNames(Map<String, String> names) =>
      _preferences.setString(_namesKey, jsonEncode(names));

  @override
  Future<bool> loadKeepRunning() async =>
      await _preferences.getBool(_keepRunningKey) ?? false;

  @override
  Future<void> saveKeepRunning(bool on) =>
      _preferences.setBool(_keepRunningKey, on);
}
