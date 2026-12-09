import 'package:aquarium_core/eheim/finder.dart';
import 'package:material_ui/material_ui.dart';

import 'device_page.dart';
import 'hub.dart';
import 'local_network.dart';
import 'networks.dart';

/// Finds EHEIM digital devices on the Wi-Fi network and saves them.
///
/// Connecting to one device reaches every device in its mesh, so all of them
/// are added at once.
class AddDevicePage extends StatefulWidget {
  const AddDevicePage({super.key, required this.networks, this.finder});

  final EheimNetworks networks;

  /// Injected in tests; scans the phone's Wi-Fi network otherwise.
  final EheimFinder? finder;

  @override
  State<AddDevicePage> createState() => _AddDevicePageState();
}

class _AddDevicePageState extends State<AddDevicePage> {
  final _hostField = TextEditingController(text: eheimDefaultHost);
  late final EheimFinder _finder =
      widget.finder ??
      EheimFinder(localNetworkAccess: requestLocalNetworkAccess);

  /// The hub being tried; not saved until the user adds its devices.
  EheimHub? _hub;

  bool _searching = false;
  double? _searchProgress;
  List<String>? _found;
  String? _searchError;

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _searchProgress = null;
      _found = null;
      _searchError = null;
    });
    List<String>? found;
    try {
      found = await _finder.find(
        onProgress: (done, total) {
          if (mounted && total > 0) {
            setState(() => _searchProgress = done / total);
          }
        },
      );
    } on LocalNetworkDeniedException {
      _searchError = localNetworkDeniedMessage;
    } on Object {
      found = const [];
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      _found = found;
    });
    if (found != null && found.length == 1) _connectTo(found.single);
  }

  void _connectTo(String host) {
    host = host.trim();
    _hostField.text = host;
    _hub?.dispose();
    final hub = widget.networks.createHub(host);
    setState(() => _hub = hub);
    hub.connect();
  }

  Future<void> _add() async {
    final hub = _hub!;
    _hub = null;
    await widget.networks.adopt(hub);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _hub?.dispose();
    _hostField.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hub = _hub;
    return Scaffold(
      appBar: AppBar(title: const Text('Add EHEIM devices')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (hub == null)
            _addressCard(context, HubState.disconnected, null)
          else
            ListenableBuilder(
              listenable: hub,
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _addressCard(context, hub.state, hub.error),
                  if (hub.state == HubState.connected) _foundCard(hub),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _addressCard(BuildContext context, HubState state, String? error) {
    final idle = state == HubState.disconnected && !_searching;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter the address of any of your EHEIM digital devices: all '
              'devices in the same EHEIM network are found through it.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _hostField,
              enabled: state == HubState.disconnected,
              decoration: const InputDecoration(
                labelText: 'Device address',
                helperText: 'eheimdigital.local or the IP address of a device',
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
            ),
            const SizedBox(height: 12),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            switch (state) {
              HubState.disconnected => Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: idle
                          ? () => _connectTo(_hostField.text)
                          : null,
                      child: const Text('Connect'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: idle ? _search : null,
                      icon: const Icon(Icons.search),
                      label: const Text('Search network'),
                    ),
                  ),
                ],
              ),
              HubState.connecting => const FilledButton(
                onPressed: null,
                child: Text('Connecting…'),
              ),
              HubState.connected => OutlinedButton(
                onPressed: () => _hub?.disconnect(),
                child: const Text('Try another address'),
              ),
            },
            if (_searching) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _searchProgress),
              const SizedBox(height: 4),
              const Text('Looking for EHEIM devices on this Wi-Fi network…'),
            ],
            if (!_searching && state == HubState.disconnected)
              if (_searchError case final searchError?) ...[
                const SizedBox(height: 8),
                Text(
                  searchError,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ] else if (_found case final found?) ...[
                const SizedBox(height: 8),
                if (found.isEmpty)
                  const Text(
                    'No EHEIM device found on this network. Check that the '
                    'phone is on the same Wi-Fi as the devices and that the '
                    'extender is not set up as a separate network (router '
                    'mode or guest network). You can also enter the IP '
                    'address shown for a device in your router app.',
                  )
                else
                  for (final host in found)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.wifi),
                      title: Text(host),
                      subtitle: const Text('EHEIM digital device'),
                      onTap: () => _connectTo(host),
                    ),
              ],
          ],
        ),
      ),
    );
  }

  Widget _foundCard(EheimHub hub) {
    final devices = hub.devices;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (devices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Expanded(child: Text('Looking for devices…')),
                  ],
                ),
              )
            else ...[
              Text(
                'Found ${devices.length} '
                '${devices.length == 1 ? 'device' : 'devices'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final device in devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(deviceIcon(device.type)),
                  title: Text(device.title),
                  subtitle: Text(
                    device.type?.isSupported ?? false
                        ? device.modelName
                        : '${device.modelName} · not supported yet',
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: _add, child: const Text('Add devices')),
            ],
          ],
        ),
      ),
    );
  }
}
