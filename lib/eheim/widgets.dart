import 'package:material_ui/material_ui.dart';

import 'hub.dart';

/// Scaffold for the page of one device in [hub]: shows the connection state,
/// and [builder] once the device has sent its status.
class DevicePageScaffold extends StatelessWidget {
  const DevicePageScaffold({
    super.key,
    required this.hub,
    required this.macAddress,
    required this.builder,
    this.needsStatus = true,
  });

  final EheimHub hub;
  final String macAddress;
  final Widget Function(BuildContext context, EheimDevice device) builder;

  /// Whether to wait for the device's status before calling [builder].
  final bool needsStatus;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final device = hub.device(macAddress);
        return Scaffold(
          appBar: AppBar(
            title: Text(device?.title ?? 'EHEIM device'),
            actions: [
              if (device != null)
                IconButton(
                  tooltip: 'Rename',
                  icon: const Icon(Icons.edit),
                  onPressed: () => showRenameDialog(context, hub, device),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (hub.state != HubState.connected)
                HubStateCard(hub: hub)
              else if (device == null || (needsStatus && device.data == null))
                const Waiting('Waiting for the device…')
              else
                builder(context, device),
            ],
          ),
        );
      },
    );
  }
}

/// Asks for a new name for [device] and keeps it in this app.
Future<void> showRenameDialog(
  BuildContext context,
  EheimHub hub,
  EheimDevice device,
) async {
  final original = device.info.name.isNotEmpty
      ? device.info.name
      : device.modelName;
  final name = await askForName(
    context,
    current: device.title,
    helper: 'Shown only in this app. EHEIM app name: $original',
    canReset: device.customName != null,
  );
  if (name != null) hub.rename(device.macAddress, name);
}

/// Asks for a device name. Returns null if cancelled and an empty name if
/// the user chose Reset (offered when [canReset]).
Future<String?> askForName(
  BuildContext context, {
  required String current,
  required String helper,
  required bool canReset,
}) => showDialog<String>(
  context: context,
  builder: (_) => _RenameDialog(current, helper, canReset),
);

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.current, this.helper, this.canReset);

  final String current;
  final String helper;
  final bool canReset;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _field = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename device'),
      content: TextField(
        controller: _field,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: 'Name',
          helperText: widget.helper,
          helperMaxLines: 2,
        ),
        onSubmitted: (name) => Navigator.of(context).pop(name),
      ),
      actions: [
        if (widget.canReset)
          TextButton(
            // An empty name goes back to the device's own name.
            onPressed: () => Navigator.of(context).pop(''),
            child: const Text('Reset'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_field.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Shows that [hub] is connecting or has lost its connection.
class HubStateCard extends StatelessWidget {
  const HubStateCard({super.key, required this.hub});

  final EheimHub hub;

  @override
  Widget build(BuildContext context) {
    if (hub.state == HubState.connecting) {
      return Waiting('Connecting to ${hub.host}…');
    }
    if (hub.reconnecting) {
      return Column(
        children: [
          Waiting('Connection lost. Reconnecting to ${hub.host}…'),
          if (hub.error case final error?)
            Text(
              error,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          TextButton(onPressed: hub.connect, child: const Text('Try now')),
        ],
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              hub.error ?? 'Not connected to ${hub.host}.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: hub.connect,
              child: const Text('Reconnect'),
            ),
          ],
        ),
      ),
    );
  }
}

class Waiting extends StatelessWidget {
  const Waiting(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(message),
        ],
      ),
    );
  }
}

/// A label and its value in a status card.
class InfoTile extends StatelessWidget {
  const InfoTile(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) =>
      ListTile(dense: true, title: Text(label), trailing: Text(value));
}

/// A slider over a fixed list of steps that sends only the final value.
class StepSlider extends StatefulWidget {
  const StepSlider({
    super.key,
    required this.label,
    required this.values,
    required this.index,
    required this.onChanged,
  });

  final String label;
  final List<String> values;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<StepSlider> createState() => _StepSliderState();
}

class _StepSliderState extends State<StepSlider> {
  int? _dragging;

  @override
  Widget build(BuildContext context) {
    final last = widget.values.length - 1;
    final index = (_dragging ?? widget.index).clamp(0, last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.label}: ${widget.values[index]}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Slider(
          value: index.toDouble(),
          max: last.toDouble(),
          divisions: last,
          label: widget.values[index],
          onChanged: (v) => setState(() => _dragging = v.round()),
          onChangeEnd: (v) {
            setState(() => _dragging = null);
            widget.onChanged(v.round());
          },
        ),
      ],
    );
  }
}

/// [value] without a trailing `.0`.
String formatNumber(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

/// Minutes as `2 h 5 min`.
String formatMinutes(int minutes) {
  final hours = minutes ~/ 60;
  return hours > 0 ? '$hours h ${minutes % 60} min' : '$minutes min';
}

/// A long time as `1 y 2345 h 12 min` (a year counted as 365 days).
String formatRunningTime(int minutes) {
  const minutesPerYear = 365 * 24 * 60;
  final years = minutes ~/ minutesPerYear;
  final rest = minutes % minutesPerYear;
  return [
    if (years > 0) '$years y',
    if (years > 0 || rest >= 60) '${rest ~/ 60} h',
    '${rest % 60} min',
  ].join(' ');
}

/// A date as `14 Jan 2027`.
String formatDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

/// Minutes after midnight as `08:30`.
String formatTimeOfDay(int minutes) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(minutes ~/ 60 % 24)}:${two(minutes % 60)}';
}
