import 'package:aquarium_core/eheim/filter.dart';
import 'package:material_ui/material_ui.dart';

import 'flow_chart.dart';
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
    final flow = status.flow(metric: metric);
    final unit = metric ? 'l/h' : 'gal/h';
    final efficiency = status.flowEfficiencyPercent;
    final error = status.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[
          FilterErrorCard(error),
          const SizedBox(height: 16),
        ],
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
              if (flow != null)
                InfoTile(
                  flow.estimated ? 'Flow (estimated)' : 'Flow',
                  '${flow.estimated ? '≈ ' : ''}${flow.value} $unit',
                ),
              if (efficiency != null)
                ListTile(
                  dense: true,
                  title: const Text('Flow vs. clean filter'),
                  trailing: Text('$efficiency %'),
                  subtitle: const Text(
                    'Measured flow as a share of EHEIM\'s figure for this '
                    'pump speed. If it keeps falling over the weeks, the '
                    'filter media need cleaning.',
                  ),
                ),
              InfoTile(
                'Next service',
                status.serviceHours > 0
                    ? '${formatDate(DateTime.now().add(Duration(hours: status.serviceHours)))}'
                          ' · in ${status.serviceHours} h'
                    : 'Due now',
              ),
              InfoTile(
                'Running time',
                formatRunningTime(status.runTimeMinutes),
              ),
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
        if (hub.flowHistory case final history?) ...[
          const SizedBox(height: 16),
          FlowHistoryCard(
            history: history,
            macAddress: mac,
            metric: metric,
            status: status,
          ),
        ],
      ],
    );
  }
}

/// Shows a fault the filter reports, with what to check.
class FilterErrorCard extends StatelessWidget {
  const FilterErrorCard(this.error, {super.key});

  final FilterError error;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.errorContainer,
      child: ListTile(
        leading: Icon(Icons.warning_amber, color: colors.onErrorContainer),
        title: Text(error.label),
        subtitle: Text(error.advice),
        textColor: colors.onErrorContainer,
      ),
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
                ActionChip(
                  avatar: const Icon(Icons.timer_outlined),
                  label: const Text('Custom…'),
                  onPressed: () async {
                    final duration = await showDialog<Duration>(
                      context: context,
                      builder: (_) => const _CustomPauseDialog(),
                    );
                    if (duration != null) {
                      hub.pauseFilter(macAddress, duration);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'While paused, Aquarium Checker keeps running in the '
              'background and shows a notification. If Android stops it '
              'anyway, the filter turns itself back on within 10 minutes.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a pause length in hours and minutes.
class _CustomPauseDialog extends StatefulWidget {
  const _CustomPauseDialog();

  /// The longest pause offered.
  static const maxDuration = Duration(hours: 24);

  @override
  State<_CustomPauseDialog> createState() => _CustomPauseDialogState();
}

class _CustomPauseDialogState extends State<_CustomPauseDialog> {
  final _hours = TextEditingController(text: '0');
  final _minutes = TextEditingController(text: '20');

  Duration? get _duration {
    final hours = int.tryParse(_hours.text.trim().isEmpty ? '0' : _hours.text);
    final minutes = int.tryParse(
      _minutes.text.trim().isEmpty ? '0' : _minutes.text,
    );
    if (hours == null || minutes == null || hours < 0 || minutes < 0) {
      return null;
    }
    final duration = Duration(hours: hours, minutes: minutes);
    if (duration <= Duration.zero ||
        duration > _CustomPauseDialog.maxDuration) {
      return null;
    }
    return duration;
  }

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController controller, String label) => Expanded(
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final duration = _duration;
    return AlertDialog(
      title: const Text('Pause filter for'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _field(_hours, 'Hours'),
              const SizedBox(width: 16),
              _field(_minutes, 'Minutes'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            duration == null
                ? 'Enter a time from 1 minute to 24 hours.'
                : 'Turns back on after ${formatMinutes(duration.inMinutes)}.',
            style: duration == null
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: duration == null
              ? null
              : () => Navigator.of(context).pop(duration),
          child: const Text('Pause'),
        ),
      ],
    );
  }
}
