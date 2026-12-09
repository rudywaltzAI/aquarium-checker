import 'package:aquarium_core/eheim/feeder.dart';
import 'package:material_ui/material_ui.dart';

import 'hub.dart';
import 'widgets.dart';

/// Shows and controls an autofeeder+.
class FeederPage extends StatelessWidget {
  const FeederPage({super.key, required this.hub, required this.macAddress});

  final EheimHub hub;
  final String macAddress;

  @override
  Widget build(BuildContext context) {
    return DevicePageScaffold(
      hub: hub,
      macAddress: macAddress,
      builder: (context, device) => _FeederView(hub, device, device.feeder!),
    );
  }
}

class _FeederView extends StatelessWidget {
  const _FeederView(this.hub, this.device, this.status);

  final EheimHub hub;
  final EheimDevice device;
  final FeederStatus status;

  @override
  Widget build(BuildContext context) {
    final mac = device.macAddress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Column(
            children: [
              ListTile(
                title: Text(device.title),
                subtitle: Text(
                  [
                    device.modelName,
                    if (device.info.aquariumName.isNotEmpty)
                      device.info.aquariumName,
                  ].join(' · '),
                ),
              ),
              InfoTile('Food left', '${formatNumber(status.weightGrams)} g'),
              InfoTile('Drum', status.drum?.label ?? 'Unknown'),
              if (status.isSpinning) const InfoTile('Feeding', 'Now'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: status.isSpinning
                    ? null
                    : () => hub.command(FeederCommands.feed(mac)),
                icon: const Icon(Icons.set_meal),
                label: const Text('Feed now'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => hub.command(FeederCommands.drumFull(mac)),
                child: const Text('Drum refilled'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Overfeeding protection'),
                subtitle: const Text('Skip a feeding if food is left over'),
                value: status.overfeedingProtection,
                onChanged: (on) => hub.command(
                  FeederCommands.setOverfeedingProtection(status, on),
                ),
              ),
              SwitchListTile(
                title: const Text('Feeding break'),
                subtitle: const Text('No food on one day a week'),
                value: status.feedingBreak,
                onChanged: (on) =>
                    hub.command(FeederCommands.setFeedingBreak(status, on)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text('Set the feeding times in the EHEIM app.'),
      ],
    );
  }
}
