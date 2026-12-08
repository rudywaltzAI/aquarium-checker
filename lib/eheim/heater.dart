/// EHEIM thermocontrol+e heaters over the EHEIM digital Wi-Fi protocol.
library;

import 'protocol.dart';

/// Heater operating modes (`mode` in HEATER_DATA).
enum HeaterMode {
  manual(0, 'Manual'),
  smart(1, 'Smart'),
  bio(2, 'Bio');

  const HeaterMode(this.code, this.label);

  final int code;
  final String label;

  static HeaterMode? fromCode(int code) {
    for (final mode in values) {
      if (mode.code == code) return mode;
    }
    return null;
  }
}

/// The state of a thermocontrol+e heater from a HEATER_DATA message.
class HeaterStatus {
  HeaterStatus.fromJson(Map<String, dynamic> json)
    : raw = Map.unmodifiable(json),
      macAddress = json['from'] as String,
      celsius = eheimInt(json['mUnit']) == 0,
      currentTemperature = eheimInt(json['isTemp']) / 10,
      targetTemperature = eheimInt(json['sollTemp']) / 10,
      isActive = eheimInt(json['active']) != 0,
      isHeating = eheimInt(json['isHeating']) != 0,
      mode = HeaterMode.fromCode(eheimInt(json['mode'])),
      nightReduction = eheimInt(json['nReduce']) / 10,
      dayStartMinutes = eheimInt(json['dayStartT']),
      nightStartMinutes = eheimInt(json['nightStartT']);

  /// The message as received; commands send most of it back.
  final Map<String, dynamic> raw;
  final String macAddress;

  /// Whether temperatures are in °C (true) or °F (false).
  final bool celsius;
  final double currentTemperature;
  final double targetTemperature;
  final bool isActive;

  /// Whether the heater is heating right now.
  final bool isHeating;

  /// Null for a mode this app does not know yet.
  final HeaterMode? mode;

  /// How much lower the target is at night in bio mode.
  final double nightReduction;

  /// Day and night start in bio mode, in minutes after midnight.
  final int dayStartMinutes;
  final int nightStartMinutes;

  String get unit => celsius ? '°C' : '°F';

  /// The target temperatures the app offers, in the heater's unit.
  List<double> get targetSteps => celsius
      ? [for (var t = 18.0; t <= 32; t += 0.5) t]
      : [for (var t = 64.0; t <= 90; t += 1) t];
}

/// Builds the JSON messages the app sends to a thermocontrol+e heater.
abstract final class HeaterCommands {
  /// SET_EHEATER_PARAM always carries every setting: the heater's current
  /// ones, with [changes] applied.
  static Map<String, dynamic> setParams(
    HeaterStatus status,
    Map<String, dynamic> changes,
  ) {
    final raw = status.raw;
    return {
      'title': 'SET_EHEATER_PARAM',
      'to': status.macAddress,
      for (final key in const [
        'mUnit',
        'sollTemp',
        'active',
        'hystLow',
        'hystHigh',
        'offset',
        'mode',
        'sync',
        'partnerName',
        'dayStartT',
        'nightStartT',
        'nReduce',
      ])
        key: raw[key],
      ...changes,
      'from': 'USER',
    };
  }

  static Map<String, dynamic> setActive(HeaterStatus status, bool on) =>
      setParams(status, {'active': on ? 1 : 0});

  /// Sets the target temperature, in the heater's unit.
  static Map<String, dynamic> setTarget(HeaterStatus status, double value) =>
      setParams(status, {'sollTemp': (value * 10).round()});

  static Map<String, dynamic> setMode(HeaterStatus status, HeaterMode mode) =>
      setParams(status, {'mode': mode.code});
}
