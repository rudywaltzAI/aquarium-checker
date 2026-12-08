/// The parts of the EHEIM digital local Wi-Fi protocol shared by all devices.
///
/// Every EHEIM digital device speaks JSON over `ws://<host>/ws`. The devices
/// form one mesh network: connecting to any of them reaches all of them, and
/// each message names its device by MAC address in `to` / `from`.
library;

/// EHEIM digital device types, from the `version` field of a USRDTA message.
///
/// Types with a [dataTitle] can be read and controlled by this app; the others
/// are shown by name only.
enum EheimDeviceType {
  filter(
    4,
    'professionel 5e',
    dataTitle: 'FILTER_DATA',
    getDataTitle: 'GET_FILTER_DATA',
  ),
  heater(
    5,
    'thermocontrol+e',
    dataTitle: 'HEATER_DATA',
    getDataTitle: 'GET_EHEATER_DATA',
  ),
  feeder(
    6,
    'autofeeder+',
    dataTitle: 'FEEDER_DATA',
    getDataTitle: 'GET_FEEDER_DATA',
  ),
  phControl(9, 'pHcontrol+e'),
  reeflex(11, 'reeflexUV+e'),
  ledControl(15, 'LEDcontrol+e'),
  classicLedControl(17, 'classicLEDcontrol+e'),
  classicVario(18, 'classicVARIO+e');

  const EheimDeviceType(
    this.code,
    this.displayName, {
    this.dataTitle,
    this.getDataTitle,
  });

  /// `version` in the USRDTA message.
  final int code;
  final String displayName;

  /// Title of the status message the device sends, if the app supports it.
  final String? dataTitle;

  /// Title of the message that asks the device for its status.
  final String? getDataTitle;

  bool get isSupported => dataTitle != null;

  /// The type for a USRDTA `version`, or null if the app does not know it.
  static EheimDeviceType? fromCode(int code) {
    for (final type in values) {
      if (type.code == code) return type;
    }
    return null;
  }

  /// The type whose status message has [title], if any.
  static EheimDeviceType? fromDataTitle(Object? title) {
    for (final type in values) {
      if (type.dataTitle != null && type.dataTitle == title) return type;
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
      deviceType: eheimInt(json['version']),
      name: json['name'] as String? ?? '',
      aquariumName: json['aqName'] as String? ?? '',
      metric: eheimInt(json['unit']) == 0,
    );
  }

  final String macAddress;

  /// Raw USRDTA `version`; see [type].
  final int deviceType;
  final String name;
  final String aquariumName;

  /// Whether the device shows metric units (litres, °C).
  final bool metric;

  /// Null for a device type the app does not know.
  EheimDeviceType? get type => EheimDeviceType.fromCode(deviceType);

  /// The model name, or a generic name for an unknown type.
  String get modelName =>
      type?.displayName ?? 'EHEIM device (type $deviceType)';
}

/// Messages every EHEIM digital device understands.
abstract final class EheimCommands {
  /// Asks the device the app is connected to which devices are in the mesh.
  static Map<String, dynamic> getMeshNetwork() => {
    'title': 'GET_MESH_NETWORK',
    'to': 'MASTER',
    'from': 'USER',
  };

  static Map<String, dynamic> getUserData(String mac) => {
    'title': 'GET_USRDTA',
    'to': mac,
    'from': 'USER',
  };

  /// Asks a supported device for its status, or null for other types.
  static Map<String, dynamic>? getData(EheimDeviceType type, String mac) {
    final title = type.getDataTitle;
    if (title == null) return null;
    return {'title': title, 'to': mac, 'from': 'USER'};
  }
}

/// Reads a number the device may send as int, double or string.
int eheimInt(Object? value) => switch (value) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v) ?? 0,
  _ => 0,
};

/// Like [eheimInt], keeping fractions.
double eheimDouble(Object? value) => switch (value) {
  final num v => v.toDouble(),
  final String v => double.tryParse(v) ?? 0,
  _ => 0,
};
