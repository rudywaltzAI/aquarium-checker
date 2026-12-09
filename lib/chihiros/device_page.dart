import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:material_ui/material_ui.dart';

import '../eheim/widgets.dart';
import 'device.dart';
import 'devices.dart';

/// Icon for a kind of Chihiros device.
IconData chihirosIcon(ChihirosKind kind) => switch (kind) {
  ChihirosKind.light => Icons.lightbulb,
  ChihirosKind.doser => Icons.water_drop,
  ChihirosKind.co2 => Icons.bubble_chart,
  ChihirosKind.other => Icons.bluetooth,
};

/// Asks for a new name for [device] and keeps it in this app.
Future<void> showChihirosRenameDialog(
  BuildContext context,
  ChihirosDevices devices,
  ChihirosDevice device,
) async {
  final name = await askForName(
    context,
    current: device.title,
    helper: 'Shown only in this app. Bluetooth name: ${device.advertisedName}',
    canReset: device.customName != null,
  );
  if (name != null) await devices.rename(device, name);
}

/// The page of a Chihiros device. Connects while it is open.
class ChihirosDevicePage extends StatefulWidget {
  const ChihirosDevicePage({
    super.key,
    required this.devices,
    required this.device,
  });

  final ChihirosDevices devices;
  final ChihirosDevice device;

  @override
  State<ChihirosDevicePage> createState() => _ChihirosDevicePageState();
}

class _ChihirosDevicePageState extends State<ChihirosDevicePage> {
  @override
  void initState() {
    super.initState();
    widget.device.open();
  }

  @override
  void dispose() {
    widget.device.close();
    super.dispose();
  }

  Future<void> _menu(String action) async {
    final device = widget.device;
    switch (action) {
      case 'rename':
        await showChihirosRenameDialog(context, widget.devices, device);
      case 'kind':
        final kind = await showDialog<ChihirosKind>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Device type'),
            children: [
              for (final kind in ChihirosKind.values)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(kind),
                  child: Text(kind.label),
                ),
            ],
          ),
        );
        if (kind != null) await widget.devices.setKind(device, kind);
      case 'remove':
        final navigator = Navigator.of(context);
        await widget.devices.remove(device);
        navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    return ListenableBuilder(
      listenable: device,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(device.title),
          actions: [
            IconButton(
              tooltip: 'Rename',
              icon: const Icon(Icons.edit),
              onPressed: () => _menu('rename'),
            ),
            PopupMenuButton<String>(
              onSelected: _menu,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'kind', child: Text('Change type')),
                PopupMenuItem(value: 'remove', child: Text('Remove')),
              ],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(chihirosIcon(device.kind)),
                    title: Text(device.title),
                    subtitle: Text(
                      '${device.modelName} · ${device.kind.label}',
                    ),
                  ),
                  InfoTile('Bluetooth name', device.advertisedName),
                  InfoTile('Address', device.id),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (device.state != ChihirosState.connected)
              _ConnectionCard(device)
            else ...[
              if (device.error case final error?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (device.kind == ChihirosKind.light)
                _LightControls(device)
              else
                _BasicControls(device),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard(this.device);

  final ChihirosDevice device;

  @override
  Widget build(BuildContext context) {
    if (device.state == ChihirosState.connecting) {
      return const Waiting('Connecting over Bluetooth…');
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              device.error ?? 'Not connected.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: device.connect,
              child: const Text('Reconnect'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Brightness per channel, on/off and schedule for a light.
class _LightControls extends StatelessWidget {
  const _LightControls(this.device);

  final ChihirosDevice device;

  @override
  Widget build(BuildContext context) {
    final channels = device.channels;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => device.setAll(100),
                icon: const Icon(Icons.light_mode),
                label: const Text('On'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => device.setAll(0),
                icon: const Icon(Icons.dark_mode),
                label: const Text('Off'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: device.autoMode,
          icon: const Icon(Icons.schedule),
          label: const Text('Follow schedule'),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < channels.length; i++)
                  _LevelSlider(
                    label: channels[i],
                    level: device.brightness[i],
                    onChanged: (level) => device.setBrightness(i, level),
                  ),
                Text(
                  'The light does not report its brightness: the sliders '
                  'show what was last set here. On, Off and the sliders '
                  'switch the light to manual mode until you choose Follow '
                  'schedule.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: device.syncTime,
          icon: const Icon(Icons.access_time),
          label: const Text('Set the light’s clock to the phone’s'),
        ),
      ],
    );
  }
}

/// What the app can do with a dosing pump, CO2 controller or other device.
class _BasicControls extends StatelessWidget {
  const _BasicControls(this.device);

  final ChihirosDevice device;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.bluetooth_connected),
                SizedBox(width: 8),
                Text('Connected'),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: device.syncTime,
              icon: const Icon(Icons.access_time),
              label: const Text('Set the clock to the phone’s'),
            ),
            const SizedBox(height: 12),
            Text(
              'Aquarium Checker cannot show or change the '
              '${device.kind.label.toLowerCase()} settings yet. Use the '
              'Chihiros app for them. If this is a light, change its type '
              'from the menu.',
            ),
          ],
        ),
      ),
    );
  }
}

/// A 0–100 % slider that sends only the final value.
class _LevelSlider extends StatefulWidget {
  const _LevelSlider({
    required this.label,
    required this.level,
    required this.onChanged,
  });

  final String label;

  /// The level last set, if known.
  final int? level;
  final ValueChanged<int> onChanged;

  @override
  State<_LevelSlider> createState() => _LevelSliderState();
}

class _LevelSliderState extends State<_LevelSlider> {
  int? _dragging;

  @override
  Widget build(BuildContext context) {
    final level = _dragging ?? widget.level;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.label}: ${level == null ? '–' : '$level %'}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Slider(
          value: (level ?? 0).toDouble(),
          max: 100,
          divisions: 20,
          label: '${level ?? 0} %',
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
