import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the address of the user's filter between app launches.
abstract interface class FilterStore {
  Future<String?> loadHost();
  Future<void> saveHost(String host);
  Future<void> clear();
}

/// [FilterStore] on the phone's app preferences.
class SharedPreferencesFilterStore implements FilterStore {
  SharedPreferencesFilterStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _hostKey = 'eheim_filter_host';

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> loadHost() => _preferences.getString(_hostKey);

  @override
  Future<void> saveHost(String host) => _preferences.setString(_hostKey, host);

  @override
  Future<void> clear() => _preferences.remove(_hostKey);
}
