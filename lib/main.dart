import 'package:material_ui/material_ui.dart';

import 'chihiros/add_device_page.dart';
import 'chihiros/device.dart';
import 'chihiros/device_page.dart';
import 'chihiros/devices.dart';
import 'eheim/add_device_page.dart';
import 'eheim/device_page.dart';
import 'eheim/flow_history.dart';
import 'eheim/hub.dart';
import 'eheim/networks.dart';
import 'eheim/store.dart';
import 'eheim/widgets.dart';
import 'settings_page.dart';

void main() {
  runApp(const AquariumCheckerApp());
}

class AquariumCheckerApp extends StatelessWidget {
  const AquariumCheckerApp({super.key, this.networks, this.chihiros});

  /// Injected in tests; the home page makes and owns them otherwise.
  final EheimNetworks? networks;
  final ChihirosDevices? chihiros;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aquarium Checker',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: HomePage(networks: networks, chihiros: chihiros),
    );
  }
}

/// Lists the user's devices.
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.networks, this.chihiros});

  final EheimNetworks? networks;
  final ChihirosDevices? chihiros;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final EheimNetworks _networks =
      widget.networks ??
      EheimNetworks(
        store: SharedPreferencesEheimStore(),
        flowHistory: FlowHistory(store: SharedPreferencesFlowHistoryStore()),
      );
  late final ChihirosDevices _chihiros =
      widget.chihiros ??
      ChihirosDevices(store: SharedPreferencesChihirosStore());
  late final Listenable _everything = Listenable.merge([_networks, _chihiros]);

  /// Reconnects lost networks when the app comes back to the screen.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: _networks.reconnectLost,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _networks.restore();
    _chihiros.restore();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (widget.networks == null) _networks.dispose();
    if (widget.chihiros == null) _chihiros.dispose();
    super.dispose();
  }

  Future<void> _addDevices() async {
    final brand = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.wifi),
              title: const Text('EHEIM'),
              subtitle: const Text('Filters, heaters, feeders · Wi-Fi'),
              onTap: () => Navigator.of(context).pop('eheim'),
            ),
            ListTile(
              leading: const Icon(Icons.bluetooth),
              title: const Text('Chihiros'),
              subtitle: const Text(
                'Lights, dosing pumps, CO2 controllers · Bluetooth',
              ),
              onTap: () => Navigator.of(context).pop('chihiros'),
            ),
          ],
        ),
      ),
    );
    if (brand == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => brand == 'eheim'
            ? AddDevicePage(networks: _networks)
            : AddChihirosPage(devices: _chihiros),
      ),
    );
  }

  void _openChihiros(ChihirosDevice device) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChihirosDevicePage(devices: _chihiros, device: device),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aquarium Checker'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(networks: _networks),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addDevices,
        icon: const Icon(Icons.add),
        label: const Text('Add devices'),
      ),
      body: ListenableBuilder(
        listenable: _everything,
        builder: (context, _) {
          final hubs = _networks.hubs;
          final chihiros = _chihiros.devices;
          if (hubs.isEmpty && chihiros.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No devices yet. Tap Add devices to find your EHEIM '
                  'devices on this Wi-Fi network or your Chihiros devices '
                  'over Bluetooth.',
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
              if (chihiros.isNotEmpty) ...[
                const _SectionHeader('Chihiros · Bluetooth'),
                for (final device in chihiros)
                  ListTile(
                    leading: Icon(chihirosIcon(device.kind)),
                    title: Text(device.title),
                    subtitle: Text(
                      device.customName == null
                          ? device.kind.label
                          : '${device.modelName} · ${device.kind.label}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onLongPress: () =>
                        showChihirosRenameDialog(context, _chihiros, device),
                    onTap: () => _openChihiros(device),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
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
      HubState.disconnected when hub.reconnecting =>
        'Connection lost · '
            'reconnecting…',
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
              style:
                  hub.error != null &&
                      hub.state == HubState.disconnected &&
                      !hub.reconnecting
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
