import 'package:material_ui/material_ui.dart';

import 'eheim/add_device_page.dart';
import 'eheim/device_page.dart';
import 'eheim/hub.dart';
import 'eheim/networks.dart';
import 'eheim/store.dart';
import 'eheim/widgets.dart';

void main() {
  runApp(const AquariumCheckerApp());
}

class AquariumCheckerApp extends StatelessWidget {
  const AquariumCheckerApp({super.key, this.networks});

  /// Injected in tests; the home page makes and owns one otherwise.
  final EheimNetworks? networks;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aquarium Checker',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: HomePage(networks: networks),
    );
  }
}

/// Lists the user's devices.
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.networks});

  final EheimNetworks? networks;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final EheimNetworks _networks =
      widget.networks ?? EheimNetworks(store: SharedPreferencesEheimStore());

  @override
  void initState() {
    super.initState();
    _networks.restore();
  }

  @override
  void dispose() {
    if (widget.networks == null) _networks.dispose();
    super.dispose();
  }

  void _addDevices() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddDevicePage(networks: _networks),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aquarium Checker')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addDevices,
        icon: const Icon(Icons.add),
        label: const Text('Add devices'),
      ),
      body: ListenableBuilder(
        listenable: _networks,
        builder: (context, _) {
          final hubs = _networks.hubs;
          if (hubs.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No devices yet. Tap Add devices to find your EHEIM '
                  'devices on this Wi-Fi network.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final devices = _networks.devices;
          return ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              for (final hub in hubs) ...[
                _NetworkHeader(hub: hub, onRemove: () => _networks.remove(hub)),
                for (final (deviceHub, device) in devices)
                  if (deviceHub == hub)
                    ListTile(
                      leading: Icon(deviceIcon(device.type)),
                      title: Text(device.title),
                      subtitle: Text(
                        hub.state == HubState.connected
                            ? '${device.modelName} · ${deviceSummary(hub, device)}'
                            : device.modelName,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onLongPress: () => showRenameDialog(context, hub, device),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => devicePage(hub, device),
                        ),
                      ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The address and connection state of one saved EHEIM network.
class _NetworkHeader extends StatelessWidget {
  const _NetworkHeader({required this.hub, required this.onRemove});

  final EheimHub hub;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = switch (hub.state) {
      HubState.connected => null,
      HubState.connecting => 'Connecting…',
      HubState.disconnected => hub.error ?? 'Not connected',
    };
    return ListTile(
      title: Text(
        'EHEIM network · ${hub.host}',
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
      subtitle: status == null
          ? null
          : Text(
              status,
              style: hub.error != null && hub.state == HubState.disconnected
                  ? TextStyle(color: theme.colorScheme.error)
                  : null,
            ),
      trailing: PopupMenuButton<String>(
        onSelected: (action) {
          if (action == 'reconnect') {
            hub.connect();
          } else {
            onRemove();
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'reconnect', child: Text('Reconnect')),
          PopupMenuItem(value: 'remove', child: Text('Remove')),
        ],
      ),
    );
  }
}
