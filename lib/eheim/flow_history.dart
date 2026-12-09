import 'package:aquarium_core/eheim/flow_history.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:aquarium_core/eheim/flow_history.dart';

/// [FlowHistoryStore] on the phone's app preferences: one string per
/// filter, in the [encodeFlowSamples] format.
class SharedPreferencesFlowHistoryStore implements FlowHistoryStore {
  SharedPreferencesFlowHistoryStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  static String _key(String mac) => 'eheim_flow_history_$mac';

  @override
  Future<List<FlowSample>> load(String mac) async =>
      decode(await _preferences.getString(_key(mac)) ?? '');

  @override
  Future<void> save(String mac, List<FlowSample> samples) =>
      _preferences.setString(_key(mac), encode(samples));

  @visibleForTesting
  static String encode(List<FlowSample> samples) => encodeFlowSamples(samples);

  @visibleForTesting
  static List<FlowSample> decode(String text) => decodeFlowSamples(text);
}

/// The hourly flow record of the filters, kept on the phone, as a
/// [ChangeNotifier] for the chart.
class FlowHistory extends FlowHistoryBase with ChangeNotifier {
  FlowHistory({super.store, super.clock});

  @override
  void changed() => notifyListeners();

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
