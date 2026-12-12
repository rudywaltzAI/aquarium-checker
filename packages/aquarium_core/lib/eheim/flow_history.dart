/// An hourly record of how well each filter flows. Shared by the app and the
/// server; each keeps the samples in its own [FlowHistoryStore].
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'filter.dart';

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

/// The samples as text: `minutes,percent,litres` per sample (minutes since
/// 1970), samples separated by `;`.
String encodeFlowSamples(List<FlowSample> samples) => [
  for (final s in samples)
    '${s.time.millisecondsSinceEpoch ~/ 60000},${s.percent},${s.litresPerHour}',
].join(';');

/// Reads [encodeFlowSamples] text, skipping anything unreadable.
List<FlowSample> decodeFlowSamples(String text) {
  final samples = <FlowSample>[];
  for (final entry in text.split(';')) {
    final parts = entry.split(',');
    if (parts.length != 3) continue;
    final [minutes, percent, litres] = [
      for (final part in parts) int.tryParse(part.trim()),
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

/// Records [FilterStatus.flowEfficiencyPercent] of each filter once an hour,
/// while the app is connected and the filter measures its flow. The first
/// status after the app starts is recorded right away when the last sample
/// is an hour old or more.
///
/// A subclass says how changes are announced ([changed]) and calls [close]
/// when it is done.
abstract class FlowHistoryBase {
  FlowHistoryBase({this.store, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final FlowHistoryStore? store;
  final DateTime Function() _clock;

  /// Time between two samples of a filter.
  static const interval = Duration(hours: 1);

  /// How long samples are kept.
  static const keep = Duration(days: 2 * 365);

  final Map<String, List<FlowSample>> _samples = {};
  final Map<String, Future<void>> _loading = {};
  final Map<String, FilterStatus> _waiting = {};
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
    if (!_disposed) changed();
    if (_waiting.remove(mac) case final status?) record(status);
  }();

  /// Why [status] gives no sample to record, as a sentence for the flow
  /// chart, or null if it does.
  static String? notRecordingReason(FilterStatus status) {
    if (status.flowEfficiencyPercent != null &&
        status.actualFlowLitresPerHour != null) {
      return null;
    }
    if (!status.isActive) return 'Not recording: the filter is off.';
    if (status.actualFlowLitresPerHour == null) {
      final mode = status.mode;
      return mode == null
          ? 'Not recording: the filter does not measure its flow in this '
                'mode. Switch to Constant flow to record it.'
          : 'Not recording: the filter does not measure its flow in '
                '${mode.label} mode. Switch to Constant flow to record it.';
    }
    return 'Not recording: the flow of a clean filter is not known for this '
        'model.';
  }

  /// Adds a sample from [status] if the last one is an hour old or more.
  /// Before the saved samples are loaded, [status] waits for them and is
  /// then checked against the last saved sample.
  void record(FilterStatus status) {
    final percent = status.flowEfficiencyPercent;
    final litres = status.actualFlowLitresPerHour;
    if (percent == null || litres == null) return;
    final mac = status.macAddress;
    final samples = _samples[mac];
    if (samples == null) {
      _waiting[mac] = status;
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
    if (!_disposed) changed();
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

  /// Called when samples are loaded or recorded.
  @protected
  void changed();

  /// Stops announcing changes.
  @mustCallSuper
  void close() => _disposed = true;
}
