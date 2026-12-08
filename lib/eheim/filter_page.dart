import 'package:material_ui/material_ui.dart';

import 'filter.dart';
import 'hub.dart';
import 'widgets.dart';

/// Shows and controls a professionel 5e filter.
class FilterPage extends StatelessWidget {
  const FilterPage({super.key, required this.hub, required this.macAddress});

  final EheimHub hub;
  final String macAddress;

  @override
  Widget build(BuildContext context) {
    return DevicePageScaffold(
      hub: hub,
      macAddress: macAddress,
      builder: (context, device) => _FilterView(hub, device, device.filter!),
    );
  }
}

class _FilterView extends StatelessWidget {
  const _FilterView(this.hub, this.device, this.status);

  final EheimHub hub;
  final EheimDevice device;
  final FilterStatus status;

  @override
  Widget build(BuildContext context) {
    final model = status.model;
    final mode = status.mode;
    final mac = device.macAddress;
    final metric = device.info.metric;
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
                    model?.displayName ?? 'Unknown professionel 5e model',
                    if (device.info.aquariumName.isNotEmpty)
                      device.info.aquariumName,
                  ].join(' · '),
                ),
                value: status.isActive,
                onChanged: (on) =>
                    hub.command(FilterCommands.setPumpActive(mac, on: on)),
              ),
              InfoTile(
                'Pump speed',
                '${formatNumber(status.currentSpeedHz)} Hz',
              ),
              InfoTile('Next service in', '${status.serviceHours} h'),
              InfoTile('Running time', formatMinutes(status.runTimeMinutes)),
              if (!status.isActive && status.turnOffTimeSeconds > 0)
                InfoTile('Restarts in', '${status.turnOffTimeSeconds} s'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Mode', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<FilterMode>(
          segments: [
            for (final m in FilterMode.values)
              ButtonSegment(value: m, label: Text(m.label)),
          ],
          selected: {?mode},
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              hub.command(FilterCommands.setMode(status, selection.first));
            }
          },
        ),
        const SizedBox(height: 16),
        if (model != null && mode == FilterMode.manual)
          StepSlider(
            label: 'Pump speed',
            values: [
              for (final hz in model.manualSpeedsHz) '${formatNumber(hz)} Hz',
            ],
            index: status.manualSpeedIndex,
            onChanged: (i) => hub.command(
              FilterCommands.manualMode(mac, model.manualSpeedsHz[i]),
            ),
          ),
        if (model != null && mode == FilterMode.constantFlow)
          StepSlider(
            label: 'Flow rate',
            values: [
              for (final flow in model.flowSteps(metric: metric))
                '$flow ${metric ? 'l/h' : 'gal/h'}',
            ],
            index: status.flowStep,
            onChanged: (i) =>
                hub.command(FilterCommands.constantFlowMode(mac, i)),
          ),
        if (mode == FilterMode.pulse || mode == FilterMode.bio)
          Text(
            '${mode!.label} mode runs with the settings stored on the filter.',
          ),
      ],
    );
  }
}
