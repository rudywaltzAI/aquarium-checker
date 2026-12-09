/// EHEIM professionel 5e external filters, as seen over the EHEIM digital
/// local Wi-Fi protocol (JSON messages on `ws://<host>/ws`).
library;

import 'protocol.dart';

/// The professionel 5e filter models, told apart by the `version` field of
/// their FILTER_DATA messages.
enum EheimFilterModel {
  professionel5e350(
    filterVersion: 74,
    displayName: 'professionel 5e 350',
    manualSpeedsHz: [
      35,
      37.5,
      40.5,
      43,
      45.5,
      48,
      51,
      53.5,
      56,
      59,
      61.5,
      64,
      66.5,
      69.5,
      72,
    ],
    flowStepsLitresPerHour: [
      400,
      440,
      480,
      515,
      550,
      585,
      620,
      650,
      680,
      710,
      740,
      770,
      800,
      830,
      860,
    ],
    flowStepsGallonsPerHour: [
      110,
      120,
      130,
      140,
      145,
      155,
      165,
      175,
      180,
      190,
      195,
      205,
      215,
      220,
      230,
    ],
  );

  const EheimFilterModel({
    required this.filterVersion,
    required this.displayName,
    required this.manualSpeedsHz,
    required this.flowStepsLitresPerHour,
    required this.flowStepsGallonsPerHour,
  });

  /// `version` in the FILTER_DATA message.
  final int filterVersion;
  final String displayName;

  /// Pump speeds selectable in manual mode, in Hz.
  final List<double> manualSpeedsHz;

  /// Flow rates of the constant flow steps (`sollStep`), metric units.
  final List<int> flowStepsLitresPerHour;

  /// Flow rates of the constant flow steps (`sollStep`), US units.
  final List<int> flowStepsGallonsPerHour;

  /// The model for a FILTER_DATA `version`, or null if it is not supported.
  static EheimFilterModel? fromFilterVersion(int version) {
    for (final model in values) {
      if (model.filterVersion == version) return model;
    }
    return null;
  }

  /// Flow rates of the constant flow steps in the unit the device is set to.
  List<int> flowSteps({required bool metric}) =>
      metric ? flowStepsLitresPerHour : flowStepsGallonsPerHour;
}

/// Pump operating modes of a professionel 5e filter (`pumpMode & 0xFF`).
enum FilterMode {
  manual(16, 'Manual'),
  constantFlow(1, 'Constant flow'),
  pulse(8, 'Pulse'),
  bio(4, 'Bio');

  const FilterMode(this.code, this.label);

  final int code;
  final String label;

  /// The mode for a FILTER_DATA `pumpMode`, or null if it is unknown.
  static FilterMode? fromPumpMode(int pumpMode) {
    final code = pumpMode & 0xFF;
    for (final mode in values) {
      if (mode.code == code) return mode;
    }
    return null;
  }
}

/// Faults a professionel 5e filter reports in `pumpMode & 0x0F00`.
enum FilterError {
  rotorStuck(
    0x0200,
    'Rotor stuck',
    'The pump cannot turn. Unplug the filter and check the rotor and the '
        'pump chamber for dirt or snails.',
  ),
  airInFilter(
    0x0300,
    'Air in the filter',
    'The pump is drawing air. Check the water level, hoses and seals, then '
        'prime the filter.',
  ),
  temperature(
    0x0500,
    'Temperature fault',
    'The pump is too hot. Check that water is flowing through the filter.',
  ),
  unknown(-1, 'Filter fault', 'Check the filter and the EHEIM app.');

  const FilterError(this.code, this.label, this.advice);

  final int code;
  final String label;
  final String advice;

  /// The fault in a FILTER_DATA `pumpMode`, or null if there is none.
  static FilterError? fromPumpMode(int pumpMode) {
    final code = pumpMode & 0x0F00;
    if (code == 0) return null;
    for (final error in values) {
      if (error.code == code) return error;
    }
    return unknown;
  }
}

/// The state of a professionel 5e filter from a FILTER_DATA message.
class FilterStatus {
  FilterStatus.fromJson(Map<String, dynamic> json)
    : raw = Map.unmodifiable(json),
      macAddress = json['from'] as String,
      model = EheimFilterModel.fromFilterVersion(eheimInt(json['version'])),
      isActive = eheimInt(json['filterActive']) != 0,
      mode = FilterMode.fromPumpMode(eheimInt(json['pumpMode'])),
      error = FilterError.fromPumpMode(eheimInt(json['pumpMode'])),
      currentSpeedHz = eheimInt(json['freq']) / 100,
      _flowFactor = eheimInt(json['dfsFaktor']),
      manualSpeedHz = eheimInt(json['freqSoll']) / 100,
      flowStep = eheimInt(json['sollStep']),
      serviceHours = eheimInt(json['serviceHour']),
      runTimeMinutes = eheimInt(json['runTime']),
      turnOffTimeSeconds = eheimInt(json['turnOffTime']);

  /// The message as received; commands echo some of its fields back.
  final Map<String, dynamic> raw;
  final String macAddress;

  /// Null for a filter model this app does not know yet.
  final EheimFilterModel? model;
  final bool isActive;

  /// Null for a mode this app does not know yet.
  final FilterMode? mode;

  /// The fault the filter reports, or null if it runs normally.
  final FilterError? error;
  final double currentSpeedHz;

  /// `dfsFaktor`: turns the pump speed into a flow rate. The filter reports 0
  /// when it does not measure the flow, for example in manual mode.
  final int _flowFactor;

  /// The flow the filter measures, in litres per hour, or null if it reports
  /// none. As in EHEIM's own app this can be below the set constant flow, for
  /// example when the filter media are clogged.
  int? get actualFlowLitresPerHour {
    if (!isActive) return 0;
    if (_flowFactor <= 0) return null;
    final flow = (currentSpeedHz * 100 * _flowFactor * 60 / 1000000).floor();
    return flow > 0 ? flow : null;
  }

  /// [actualFlowLitresPerHour] in the unit the device is set to.
  int? actualFlow({required bool metric}) =>
      _inUnit(actualFlowLitresPerHour, metric: metric);

  /// The flow EHEIM's tables give for the current pump speed, in litres per
  /// hour, or null for an unknown model. It assumes clean filter media, so
  /// the real flow can be lower.
  ///
  /// The tables pair each manual speed step with a constant flow step;
  /// speeds between steps are interpolated, from 0 l/h at 0 Hz.
  int? get nominalFlowLitresPerHour {
    final model = this.model;
    if (model == null) return null;
    if (!isActive) return 0;
    final speeds = [0.0, ...model.manualSpeedsHz];
    final flows = [0, ...model.flowStepsLitresPerHour];
    final speed = currentSpeedHz;
    if (speed >= speeds.last) return flows.last;
    if (speed <= 0) return 0;
    var upper = 1;
    while (speeds[upper] < speed) {
      upper++;
    }
    final lower = upper - 1;
    final share = (speed - speeds[lower]) / (speeds[upper] - speeds[lower]);
    return (flows[lower] + share * (flows[upper] - flows[lower])).floor();
  }

  /// The flow to show, in the device's unit: the measured flow if the filter
  /// reports one, else the [nominalFlowLitresPerHour] estimate. The flag
  /// tells which.
  ({int value, bool estimated})? flow({required bool metric}) {
    if (actualFlow(metric: metric) case final measured?) {
      return (value: measured, estimated: false);
    }
    if (_inUnit(nominalFlowLitresPerHour, metric: metric) case final nominal?) {
      return (value: nominal, estimated: true);
    }
    return null;
  }

  /// The measured flow as a share of what clean media would give at the
  /// current speed, in percent, or null if either is unknown. A share that
  /// falls over weeks hints that the media need cleaning.
  int? get flowEfficiencyPercent {
    final measured = actualFlowLitresPerHour;
    final nominal = nominalFlowLitresPerHour;
    if (measured == null || nominal == null || nominal <= 0) return null;
    return (measured * 100 / nominal).round();
  }

  static int? _inUnit(int? litres, {required bool metric}) {
    if (litres == null || metric) return litres;
    return (litres / 3.785411784).round();
  }

  /// Target speed in manual mode.
  final double manualSpeedHz;

  /// Selected step (index into the model's flow steps) in constant flow mode.
  final int flowStep;

  /// Hours until the next filter service is due.
  final int serviceHours;
  final int runTimeMinutes;

  /// Seconds until a paused filter restarts.
  final int turnOffTimeSeconds;

  int get manualSpeedIndex {
    final speeds = model?.manualSpeedsHz;
    if (speeds == null || speeds.isEmpty) return 0;
    var best = 0;
    for (var i = 1; i < speeds.length; i++) {
      if ((speeds[i] - manualSpeedHz).abs() <
          (speeds[best] - manualSpeedHz).abs()) {
        best = i;
      }
    }
    return best;
  }
}

/// Builds the JSON messages the app sends to a professionel 5e filter.
abstract final class FilterCommands {
  /// Switches the filter pump on or off.
  static Map<String, dynamic> setPumpActive(String mac, {required bool on}) => {
    'title': 'SET_FILTER_PUMP',
    'to': mac,
    'active': on ? 1 : 0,
    'from': 'USER',
  };

  /// Manual mode at [speedHz].
  static Map<String, dynamic> manualMode(String mac, double speedHz) => {
    'title': 'START_FILTER_NORMAL_MODE_WITHOUT_COMP',
    'to': mac,
    'frequency': (speedHz * 100).round(),
    'from': 'USER',
  };

  /// Constant flow mode at [step] (index into the model's flow steps).
  static Map<String, dynamic> constantFlowMode(String mac, int step) => {
    'title': 'START_FILTER_NORMAL_MODE_WITH_COMP',
    'to': mac,
    'flow_rate': step,
    'from': 'USER',
  };

  /// Pulse mode with the pulse settings the filter already has.
  static Map<String, dynamic> pulseMode(FilterStatus status) => {
    'title': 'START_FILTER_PULSE_MODE',
    'to': status.macAddress,
    'time_high': status.raw['pm_time_high'],
    'time_low': status.raw['pm_time_low'],
    'dfs_soll_high': status.raw['pm_dfs_soll_high'],
    'dfs_soll_low': status.raw['pm_dfs_soll_low'],
    'from': 'USER',
  };

  /// Bio (day/night) mode with the settings the filter already has.
  static Map<String, dynamic> bioMode(FilterStatus status) => {
    'title': 'START_NOCTURNAL_MODE',
    'to': status.macAddress,
    'dfs_soll_day': status.raw['nm_dfs_soll_day'],
    'dfs_soll_night': status.raw['nm_dfs_soll_night'],
    'end_time_night_mode': status.raw['end_time_night_mode'],
    'start_time_night_mode': status.raw['start_time_night_mode'],
    'sync': status.raw['sync'],
    'partnerName': status.raw['partnerName'],
    'from': 'USER',
  };

  /// Switches to [mode], keeping the filter's current settings for it.
  static Map<String, dynamic> setMode(FilterStatus status, FilterMode mode) {
    return switch (mode) {
      FilterMode.manual => manualMode(status.macAddress, status.manualSpeedHz),
      FilterMode.constantFlow => constantFlowMode(
        status.macAddress,
        status.flowStep,
      ),
      FilterMode.pulse => pulseMode(status),
      FilterMode.bio => bioMode(status),
    };
  }
}
