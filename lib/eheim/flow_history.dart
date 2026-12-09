/// An hourly record of how well each filter flows, kept on the phone.
library;

import 'dart:async';

import 'package:aquarium_core/eheim/filter.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One hourly reading of a filter.
@immutable
class FlowSample {
  const FlowSample(this.time, this.percent, this.litresPerHour);

  final DateTime time;

  /// [FilterStatus.flowEfficiencyPercent]: measured flow as a share of the
  /// flow clean media would give at that pump speed.
  final int percent;

  /// The measured flow.
  final int litresPerHour;

  @override
  bool operator ==(Object other) =>
      other is FlowSample &&
      other.time == time &&
      other.percent == percent &&
      other.litresPerHour == litresPerHour;

  @override
  int get hashCode => Object.hash(time, percent, litresPerHour);

  @override
  String toString() => 'FlowSample($time, $percent %, $litresPerHour l/h)';
}

/// Keeps the samples of each filter between app launches.
abstract interface class FlowHistoryStore {
  Future<List<FlowSample>> load(String mac);
  Future<void> save(String mac, List<FlowSample> samples);
}

/// [FlowHistoryStore] on the phone's app preferences: one string per
/// filter, `minutes,percent,litres` per sample, samples separated by `;`.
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
  static String encode(List<FlowSample> samples) => [
    for (final s in samples)
      '${s.time.millisecondsSinceEpoch ~/ 60000},${s.percent},${s.litresPerHour}',
  ].join(';');

  @visibleForTesting
  static List<FlowSample> decode(String text) {
    final samples = <FlowSample>[];
    for (final entry in text.split(';')) {
      final parts = entry.split(',');
      if (parts.length != 3) continue;
      final [minutes, percent, litres] = [
        for (final part in parts) int.tryParse(part),
      ];
      if (minutes == null || percent == null || litres == null) continue;
      samples.add(
        FlowSample(
          DateTime.fromMillisecondsSinceEpoch(minutes * 60000),
          percent,
          litres,
        ),
      );
    }
    return samples;
  }
}

/// Records [FilterStatus.flowEfficiencyPercent] of each filter once an hour,
/// while the app is connected and the filter measures its flow.
class FlowHistory extends ChangeNotifier {
  FlowHistory({this.store, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final FlowHistoryStore? store;
  final DateTime Function() _clock;

  /// Time between two samples of a filter.
  static const interval = Duration(hours: 1);

  /// How long samples are kept.
  static const keep = Duration(days: 2 * 365);

  final Map<String, List<FlowSample>> _samples = {};
  final Map<String, Future<void>> _loading = {};
  bool _disposed = false;

  /// The samples of [mac], oldest first. Empty until loaded; listeners are
  /// told when they are.
  List<FlowSample> samples(String mac) {
    final samples = _samples[mac];
    if (samples == null) {
      unawaited(load(mac));
      return const [];
    }
    return List.unmodifiable(samples);
  }

  /// Loads the saved samples of [mac], once.
  Future<void> load(String mac) => _loading[mac] ??= () async {
    List<FlowSample> saved;
    try {
      saved = await store?.load(mac) ?? [];
    } on Object {
      saved = [];
    }
    _samples[mac] = saved;
    if (!_disposed) notifyListeners();
  }();

  /// Adds a sample from [status] if the last one is an hour old.
  void record(FilterStatus status) {
    final percent = status.flowEfficiencyPercent;
    final litres = status.actualFlowLitresPerHour;
    if (percent == null || litres == null) return;
    final mac = status.macAddress;
    final samples = _samples[mac];
    if (samples == null) {
      // Recorded on a later status, once loaded.
      unawaited(load(mac));
      return;
    }
    final now = _clock();
    if (samples.isNotEmpty &&
        now.difference(samples.last.time) < interval - _slack) {
      return;
    }
    samples.add(FlowSample(now, percent, litres));
    final oldest = now.subtract(keep);
    samples.removeWhere((s) => s.time.isBefore(oldest));
    unawaited(_save(mac, samples));
    if (!_disposed) notifyListeners();
  }

  /// Statuses arrive every few seconds: allow a sample a little early so the
  /// hours do not drift later and later.
  static const _slack = Duration(seconds: 30);

  Future<void> _save(String mac, List<FlowSample> samples) async {
    try {
      await store?.save(mac, List.of(samples));
    } on Object {
      // Not saved: kept until the app closes.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
