import 'package:aquarium_core/eheim/protocol.dart';
import 'package:material_ui/material_ui.dart';

import 'feeder_page.dart';
import 'filter_page.dart';
import 'heater_page.dart';
import 'hub.dart';
import 'widgets.dart';

/// The page for [device], chosen by its type.
Widget devicePage(EheimHub hub, EheimDevice device) {
  final mac = device.macAddress;
  return switch (device.type) {
    EheimDeviceType.filter => FilterPage(hub: hub, macAddress: mac),
    EheimDeviceType.heater => HeaterPage(hub: hub, macAddress: mac),
    EheimDeviceType.feeder => FeederPage(hub: hub, macAddress: mac),
    _ => UnsupportedDevicePage(hub: hub, macAddress: mac),
  };
}

/// Icon for a device type.
IconData deviceIcon(EheimDeviceType? type) => switch (type) {
  EheimDeviceType.filter || EheimDeviceType.classicVario => Icons.filter_alt,
  EheimDeviceType.heater => Icons.thermostat,
  EheimDeviceType.feeder => Icons.set_meal,
  EheimDeviceType.phControl => Icons.science,
  EheimDeviceType.reeflex => Icons.light_mode,
  EheimDeviceType.ledControl ||
  EheimDeviceType.classicLedControl => Icons.lightbulb,
  null => Icons.device_unknown,
};

/// A short status line for the device list.
String deviceSummary(EheimHub hub, EheimDevice device) {
  if (device.filter case final filter?) {
    if (filter.error case final error?) return '⚠ ${error.label}';
    if (hub.pausedUntil(device.macAddress) case final until?) {
      return 'Paused until ${formatTimeOfDay(until.hour * 60 + until.minute)}';
    }
    if (!filter.isActive) return 'Off';
    return [
      filter.mode?.label ?? 'Unknown mode',
      '${formatNumber(filter.currentSpeedHz)} Hz',
    ].join(' · ');
  }
  if (device.heater case final heater?) {
    final temperature =
        '${formatNumber(heater.currentTemperature)} ${heater.unit}';
    if (!heater.isActive) return '$temperature · Off';
    return '$temperature · target '
        '${formatNumber(heater.targetTemperature)} ${heater.unit}'
        '${heater.isHeating ? ' · heating' : ''}';
  }
  if (device.feeder case final feeder?) {
    return '${formatNumber(feeder.weightGrams)} g food left'
        '${feeder.drum != null ? ' · drum ${feeder.drum!.label.toLowerCase()}' : ''}';
  }
  if (device.type?.isSupported ?? false) return 'Waiting for status…';
  return 'Not supported yet';
}

/// A device the app can see but not control yet.
class UnsupportedDevicePage extends StatelessWidget {
  const UnsupportedDevicePage({
    super.key,
    required this.hub,
    required this.macAddress,
  });

  final EheimHub hub;
  final String macAddress;

  @override
  Widget build(BuildContext context) {
    return DevicePageScaffold(
      hub: hub,
      macAddress: macAddress,
      needsStatus: false,
      builder: (context, device) => Card(
        child: Column(
          children: [
            ListTile(
              title: Text(device.title),
              subtitle: Text(device.modelName),
            ),
            InfoTile('MAC address', device.macAddress),
            if (device.info.aquariumName.isNotEmpty)
              InfoTile('Aquarium', device.info.aquariumName),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Aquarium Checker cannot show or control this device yet. '
                'Use the EHEIM app for it.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
