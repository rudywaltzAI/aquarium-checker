import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the addresses of the user's EHEIM networks between app launches.
abstract interface class EheimStore {
  Future<List<String>> loadHosts();
  Future<void> saveHosts(List<String> hosts);
}

/// [EheimStore] on the phone's app preferences.
class SharedPreferencesEheimStore implements EheimStore {
  SharedPreferencesEheimStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _hostsKey = 'eheim_hosts';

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
}
