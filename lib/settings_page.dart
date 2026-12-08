import 'package:material_ui/material_ui.dart';

import 'eheim/networks.dart';

/// App-wide settings.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.networks});

  final EheimNetworks networks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: networks,
        builder: (context, _) => ListView(
          children: [
            SwitchListTile(
              title: const Text('Keep running in the background'),
              subtitle: const Text(
                'Watches your EHEIM filters while the app is closed: fault '
                'alerts and the hourly flow record keep working.',
              ),
              value: networks.keepRunning,
              onChanged: networks.setKeepRunning,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'Shows an ongoing notification and keeps the phone\'s Wi-Fi '
                'awake, which uses more battery. Lost connections are '
                'retried every minute. If Android still stops the app, open '
                'it again; allowing it to run without battery restrictions '
                '(app info › Battery › Unrestricted) helps.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
