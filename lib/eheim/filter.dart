/// EHEIM professionel 5e external filters, as seen over the EHEIM digital
/// local Wi-Fi protocol (JSON messages on `ws://<host>/ws`).
library;

/// `version` in a USRDTA message for an EHEIM external filter
/// (professionel 5e).
const int eheimExternalFilterDeviceType = 4;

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

/// Device details from a USRDTA message.
class EheimDeviceInfo {
  const EheimDeviceInfo({
    required this.macAddress,
    required this.deviceType,
    required this.name,
    required this.aquariumName,
    required this.metric,
  });

  factory EheimDeviceInfo.fromJson(Map<String, dynamic> json) {
    return EheimDeviceInfo(
      macAddress: json['from'] as String,
      deviceType: _int(json['version']),
      name: json['name'] as String? ?? '',
      aquariumName: json['aqName'] as String? ?? '',
      metric: _int(json['unit']) == 0,
    );
  }

  final String macAddress;
  final int deviceType;
  final String name;
  final String aquariumName;

  /// Whether the device shows flow in litres (true) or US gallons (false).
  final bool metric;

  bool get isExternalFilter => deviceType == eheimExternalFilterDeviceType;
}

/// The state of a professionel 5e filter from a FILTER_DATA message.
class FilterStatus {
  FilterStatus.fromJson(Map<String, dynamic> json)
    : raw = Map.unmodifiable(json),
      macAddress = json['from'] as String,
      model = EheimFilterModel.fromFilterVersion(_int(json['version'])),
      isActive = _int(json['filterActive']) != 0,
      mode = FilterMode.fromPumpMode(_int(json['pumpMode'])),
      currentSpeedHz = _int(json['freq']) / 100,
      manualSpeedHz = _int(json['freqSoll']) / 100,
      flowStep = _int(json['sollStep']),
      serviceHours = _int(json['serviceHour']),
      runTimeMinutes = _int(json['runTime']),
      turnOffTimeSeconds = _int(json['turnOffTime']);

  /// The message as received; commands echo some of its fields back.
  final Map<String, dynamic> raw;
  final String macAddress;

  /// Null for a filter model this app does not know yet.
  final EheimFilterModel? model;
  final bool isActive;

  /// Null for a mode this app does not know yet.
  final FilterMode? mode;
  final double currentSpeedHz;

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

/// Builds the JSON messages the app sends to an EHEIM digital device.
abstract final class EheimCommands {
  static Map<String, dynamic> getUserData(String mac) => {
    'title': 'GET_USRDTA',
    'to': mac,
    'from': 'USER',
  };

  static Map<String, dynamic> getFilterData(String mac) => {
    'title': 'GET_FILTER_DATA',
    'to': mac,
    'from': 'USER',
  };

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

int _int(Object? value) => switch (value) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v) ?? 0,
  _ => 0,
};
