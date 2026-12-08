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
                onChanged: (on) => on
                    ? hub.resumeFilter(mac)
                    : hub.command(FilterCommands.setPumpActive(mac, on: false)),
              ),
              InfoTile(
                'Pump speed',
                '${formatNumber(status.currentSpeedHz)} Hz',
              ),
              InfoTile('Next service in', '${status.serviceHours} h'),
              InfoTile('Running time', formatMinutes(status.runTimeMinutes)),
              if (!status.isActive &&
                  status.turnOffTimeSeconds > 0 &&
                  hub.pausedUntil(mac) == null)
                InfoTile('Restarts in', '${status.turnOffTimeSeconds} s'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _PauseCard(hub: hub, macAddress: mac),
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

/// Pauses the filter for a chosen time, for example while feeding or
/// cleaning the tank.
class _PauseCard extends StatelessWidget {
  const _PauseCard({required this.hub, required this.macAddress});

  final EheimHub hub;
  final String macAddress;

  static const _choices = [5, 10, 15, 30, 60, 120];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final until = hub.pausedUntil(macAddress);
    if (until != null) {
      final left = until.difference(DateTime.now());
      final minutesLeft = (left.inSeconds / 60).ceil().clamp(1, 1 << 20);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Paused until ${formatTimeOfDay(until.hour * 60 + until.minute)}',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text('Turns back on in ${formatMinutes(minutesLeft)}.'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => hub.resumeFilter(macAddress),
                child: const Text('Turn on now'),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pause filter', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final minutes in _choices)
                  ActionChip(
                    label: Text(formatMinutes(minutes)),
                    onPressed: () =>
                        hub.pauseFilter(macAddress, Duration(minutes: minutes)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'The filter turns itself back on 10 minutes after being '
              'switched off. For a longer pause, keep Aquarium Checker '
              'open: if it closes, the filter restarts early by itself.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
