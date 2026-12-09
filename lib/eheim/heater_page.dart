import 'package:aquarium_core/eheim/heater.dart';
import 'package:material_ui/material_ui.dart';

import 'hub.dart';
import 'widgets.dart';

/// Shows and controls a thermocontrol+e heater.
class HeaterPage extends StatelessWidget {
  const HeaterPage({super.key, required this.hub, required this.macAddress});

  final EheimHub hub;
  final String macAddress;

  @override
  Widget build(BuildContext context) {
    return DevicePageScaffold(
      hub: hub,
      macAddress: macAddress,
      builder: (context, device) => _HeaterView(hub, device, device.heater!),
    );
  }
}

class _HeaterView extends StatelessWidget {
  const _HeaterView(this.hub, this.device, this.status);

  final EheimHub hub;
  final EheimDevice device;
  final HeaterStatus status;

  @override
  Widget build(BuildContext context) {
    final mode = status.mode;
    final unit = status.unit;
    final steps = status.targetSteps;
    var targetIndex = 0;
    for (var i = 1; i < steps.length; i++) {
      if ((steps[i] - status.targetTemperature).abs() <
          (steps[targetIndex] - status.targetTemperature).abs()) {
        targetIndex = i;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: Text(device.title),
                subtitle: Text(
                  [
                    device.modelName,
                    if (device.info.aquariumName.isNotEmpty)
                      device.info.aquariumName,
                  ].join(' · '),
                ),
                value: status.isActive,
                onChanged: (on) =>
                    hub.command(HeaterCommands.setActive(status, on)),
              ),
              InfoTile(
                'Water temperature',
                '${formatNumber(status.currentTemperature)} $unit',
              ),
              InfoTile(
                'Target',
                '${formatNumber(status.targetTemperature)} $unit',
              ),
              InfoTile('Heating', status.isHeating ? 'Yes' : 'No'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Mode', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<HeaterMode>(
          segments: [
            for (final m in HeaterMode.values)
              ButtonSegment(value: m, label: Text(m.label)),
          ],
          selected: {?mode},
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              hub.command(HeaterCommands.setMode(status, selection.first));
            }
          },
        ),
        const SizedBox(height: 16),
        StepSlider(
          label: 'Target temperature',
          values: [for (final t in steps) '${formatNumber(t)} $unit'],
          index: targetIndex,
          onChanged: (i) =>
              hub.command(HeaterCommands.setTarget(status, steps[i])),
        ),
        if (mode == HeaterMode.bio)
          Text(
            '${formatNumber(status.nightReduction)} $unit lower at night, '
            'from ${formatTimeOfDay(status.nightStartMinutes)} to '
            '${formatTimeOfDay(status.dayStartMinutes)}.',
          ),
      ],
    );
  }
}
