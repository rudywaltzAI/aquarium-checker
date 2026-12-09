/// EHEIM autofeeder+ over the EHEIM digital Wi-Fi protocol.
library;

import 'protocol.dart';

/// How full the feeder drum is (second value of `level` in FEEDER_DATA).
enum FeederDrumState {
  full(0, 'Full'),
  low(1, 'Low'),
  empty(2, 'Empty'),
  measuring(5, 'Measuring…');

  const FeederDrumState(this.code, this.label);

  final int code;
  final String label;

  static FeederDrumState? fromCode(int code) {
    for (final state in values) {
      if (state.code == code) return state;
    }
    return null;
  }
}

/// The state of an autofeeder+ from a FEEDER_DATA message.
class FeederStatus {
  factory FeederStatus.fromJson(Map<String, dynamic> json) {
    final level = json['level'];
    return FeederStatus._(
      raw: Map.unmodifiable(json),
      macAddress: json['from'] as String,
      weightGrams: eheimDouble(json['weight']),
      isSpinning: eheimInt(json['isSpinning']) != 0,
      drum: level is List && level.length > 1
          ? FeederDrumState.fromCode(eheimInt(level[1]))
          : null,
      overfeedingProtection: eheimInt(json['overfeeding']) != 0,
      feedingBreak: eheimInt(json['feedingBreak']) != 0,
    );
  }

  const FeederStatus._({
    required this.raw,
    required this.macAddress,
    required this.weightGrams,
    required this.isSpinning,
    required this.drum,
    required this.overfeedingProtection,
    required this.feedingBreak,
  });

  /// The message as received; commands send some of it back.
  final Map<String, dynamic> raw;
  final String macAddress;

  /// Weight of the food in the drum.
  final double weightGrams;

  /// Whether the drum is turning (feeding) right now.
  final bool isSpinning;

  /// Null for a drum state this app does not know yet.
  final FeederDrumState? drum;

  /// Skips a feeding when the last one was not eaten up.
  final bool overfeedingProtection;

  /// Skips feeding on one random day a week.
  final bool feedingBreak;
}

/// Builds the JSON messages the app sends to an autofeeder+.
abstract final class FeederCommands {
  /// Feeds one portion now.
  static Map<String, dynamic> feed(String mac) => {
    'title': 'SET_MANUAL_FEED',
    'to': mac,
    'from': 'USER',
  };

  /// Tells the feeder the drum has just been refilled.
  static Map<String, dynamic> drumFull(String mac) => {
    'title': 'SET_FEEDER_FULL',
    'to': mac,
    'from': 'USER',
  };

  /// SET_FEEDER_DATA always carries every setting, the feeding schedule
  /// included: the feeder's current ones, with [changes] applied.
  static Map<String, dynamic> setData(
    FeederStatus status,
    Map<String, dynamic> changes,
  ) {
    final raw = status.raw;
    return {
      'title': 'SET_FEEDER_DATA',
      'to': status.macAddress,
      for (final key in const [
        'configuration',
        'overfeeding',
        'sync',
        'partnerName',
        'sollRegulation',
        'feedingBreak',
        'breakDay',
      ])
        key: raw[key],
      ...changes,
      'from': 'USER',
    };
  }

  static Map<String, dynamic> setOverfeedingProtection(
    FeederStatus status,
    bool on,
  ) => setData(status, {'overfeeding': on ? 1 : 0});

  static Map<String, dynamic> setFeedingBreak(FeederStatus status, bool on) =>
      setData(status, {'feedingBreak': on ? 1 : 0});
}
