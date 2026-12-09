import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:material_ui/material_ui.dart';

import 'ble.dart';
import 'device_page.dart';
import 'devices.dart';

/// Finds Chihiros devices over Bluetooth and saves the ones the user picks.
class AddChihirosPage extends StatefulWidget {
  const AddChihirosPage({super.key, required this.devices, this.scanner});

  final ChihirosDevices devices;

  /// Injected in tests; scans with the phone's Bluetooth otherwise.
  final ChihirosScanner? scanner;

  @override
  State<AddChihirosPage> createState() => _AddChihirosPageState();
}

class _AddChihirosPageState extends State<AddChihirosPage> {
  late final ChihirosScanner _scanner = widget.scanner ?? BleChihirosScanner();

  bool _scanning = false;
  bool _showAll = false;
  String? _error;
  Map<String, ChihirosAdvert> _found = {};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _error = null;
      _found = {};
    });
    try {
      await _scanner.scan(
        onFound: (found) {
          if (!mounted) return;
          setState(() {
            for (final advert in found) {
              // Keep a name seen earlier if a later packet has none.
              final known = _found[advert.id];
              _found[advert.id] = advert.name.isEmpty && known != null
                  ? ChihirosAdvert(
                      id: advert.id,
                      name: known.name,
                      rssi: advert.rssi,
                    )
                  : advert;
            }
          });
        },
      );
    } on ChihirosBluetoothException catch (e) {
      _error = e.message;
    } on Object catch (e) {
      _error = 'Bluetooth scan failed: $e';
    }
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _pick(ChihirosAdvert advert) async {
    final saved = widget.devices.device(advert.id);
    final choice = await showDialog<(ChihirosKind, String)>(
      context: context,
      builder: (_) => _AddDialog(
        advert: advert,
        kind: saved?.kind ?? ChihirosModel.fromName(advert.name).kind,
        name: saved?.customName ?? '',
      ),
    );
    if (choice == null || !mounted) return;
    await _scanner.stop().catchError((Object _) {});
    await widget.devices.add(
      id: advert.id,
      advertisedName: advert.name,
      kind: choice.$1,
      customName: choice.$2,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    if (_scanning) _scanner.stop().catchError((Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = [
      for (final advert in _found.values)
        if (_showAll ? advert.name.isNotEmpty : advert.looksLikeChihiros)
          advert,
    ]..sort((a, b) => (b.rssi ?? -999).compareTo(a.rssi ?? -999));
    return Scaffold(
      appBar: AppBar(title: const Text('Add Chihiros devices')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Turn on your Chihiros lights, dosing pumps and CO2 '
                    'controllers and keep the phone nearby. Close the '
                    'Chihiros app first: a device accepts only one '
                    'connection at a time.',
                  ),
                  const SizedBox(height: 12),
                  if (_scanning) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 4),
                    const Text('Looking for Bluetooth devices…'),
                  ] else
                    OutlinedButton.icon(
                      onPressed: _scan,
                      icon: const Icon(Icons.bluetooth_searching),
                      label: const Text('Scan again'),
                    ),
                  if (_error case final error?) ...[
                    const SizedBox(height: 8),
                    Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show all Bluetooth devices'),
                    subtitle: const Text(
                      'If your device is not listed under a Chihiros name',
                    ),
                    value: _showAll,
                    onChanged: (v) => setState(() => _showAll = v),
                  ),
                ],
              ),
            ),
          ),
          if (shown.isEmpty && !_scanning && _error == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No Chihiros device found. Check that the device is powered '
                'and not connected to another phone, then scan again.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final advert in shown)
            _foundTile(advert, widget.devices.device(advert.id) != null),
        ],
      ),
    );
  }

  Widget _foundTile(ChihirosAdvert advert, bool saved) {
    final model = ChihirosModel.fromName(advert.name);
    return Card(
      child: ListTile(
        leading: Icon(chihirosIcon(model.kind)),
        title: Text(advert.looksLikeChihiros ? model.name : advert.name),
        subtitle: Text(
          [
            advert.name,
            if (advert.rssi case final rssi?) '$rssi dBm',
            if (saved) 'already added',
          ].join(' · '),
        ),
        trailing: const Icon(Icons.add),
        onTap: () => _pick(advert),
      ),
    );
  }
}

/// Asks what a found device is and what to call it.
class _AddDialog extends StatefulWidget {
  const _AddDialog({
    required this.advert,
    required this.kind,
    required this.name,
  });

  final ChihirosAdvert advert;
  final ChihirosKind kind;
  final String name;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  late ChihirosKind _kind = widget.kind;
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add ${widget.advert.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('What is this device?'),
            const SizedBox(height: 8),
            for (final kind in ChihirosKind.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  kind == _kind
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(kind.label),
                onTap: () => setState(() => _kind = kind),
              ),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Name (optional)',
                hintText: ChihirosModel.fromName(widget.advert.name).name,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((_kind, _name.text)),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
