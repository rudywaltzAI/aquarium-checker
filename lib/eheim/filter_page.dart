import 'package:material_ui/material_ui.dart';

import 'filter.dart';
import 'filter_controller.dart';
import 'filter_finder.dart';
import 'filter_store.dart';

/// Connects to an EHEIM professionel 5e filter over Wi-Fi and controls it.
class FilterPage extends StatefulWidget {
  const FilterPage({super.key, this.controller, this.finder});

  /// Injected in tests; the page makes and owns one otherwise.
  final FilterController? controller;

  /// Injected in tests; scans the phone's Wi-Fi network otherwise.
  final FilterFinder? finder;

  @override
  State<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<FilterPage> {
  late final FilterController _controller =
      widget.controller ??
      FilterController(store: SharedPreferencesFilterStore());
  final _hostField = TextEditingController(text: eheimDefaultHost);
  late final FilterFinder _finder = widget.finder ?? FilterFinder();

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
    } on LocalNetworkDeniedException catch (e) {
      _searchError = e.toString();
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
    _hostField.text = host;
    _controller.connect(host);
  }

  @override
  void initState() {
    super.initState();
    _controller.restore().then((host) {
      if (host != null && mounted) _hostField.text = host;
    });
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    _hostField.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('EHEIM professionel 5e')),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _connectionCard(context),
            if (_controller.connectionState ==
                FilterConnectionState.connected) ...[
              const SizedBox(height: 16),
              if (_controller.status case final status?)
                _FilterStatusView(
                  controller: _controller,
                  device: _controller.device!,
                  status: status,
                )
              else
                const _Waiting(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _connectionCard(BuildContext context) {
    final state = _controller.connectionState;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _hostField,
              enabled: state == FilterConnectionState.disconnected,
              decoration: const InputDecoration(
                labelText: 'Filter address',
                helperText:
                    'eheimdigital.local or the IP address of the filter',
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
            ),
            const SizedBox(height: 12),
            if (_controller.error case final error?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            switch (state) {
              FilterConnectionState.disconnected => Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _searching
                          ? null
                          : () => _controller.connect(_hostField.text),
                      child: const Text('Connect'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _searching ? null : _search,
                      icon: const Icon(Icons.search),
                      label: const Text('Search network'),
                    ),
                  ),
                ],
              ),
              FilterConnectionState.connecting => const FilledButton(
                onPressed: null,
                child: Text('Connecting…'),
              ),
              FilterConnectionState.connected => OutlinedButton(
                onPressed: _controller.disconnect,
                child: const Text('Disconnect'),
              ),
            },
            if (_searching) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _searchProgress),
              const SizedBox(height: 4),
              const Text('Looking for EHEIM devices on this Wi-Fi network…'),
            ],
            if (!_searching && state == FilterConnectionState.disconnected)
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
                    'phone is on the same Wi-Fi as the filter and that the '
                    'extender is not set up as a separate network (router '
                    'mode or guest network). You can also enter the IP '
                    'address shown for the filter in your router app.',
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
            if (_controller.savedHost case final saved?) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.bookmark, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Saved filter: $saved')),
                  TextButton(
                    onPressed: () async {
                      _hostField.text = eheimDefaultHost;
                      await _controller.forget();
                      await _controller.disconnect();
                    },
                    child: const Text('Forget'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 12),
        Text('Looking for the filter…'),
      ],
    );
  }
}

class _FilterStatusView extends StatelessWidget {
  const _FilterStatusView({
    required this.controller,
    required this.device,
    required this.status,
  });

  final FilterController controller;
  final EheimDeviceInfo device;
  final FilterStatus status;

  @override
  Widget build(BuildContext context) {
    final model = status.model;
    final mode = status.mode;
    final title = device.name.isNotEmpty
        ? device.name
        : (model?.displayName ?? 'professionel 5e');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: Text(title),
                subtitle: Text(
                  [
                    model?.displayName ?? 'Unknown professionel 5e model',
                    if (device.aquariumName.isNotEmpty) device.aquariumName,
                  ].join(' · '),
                ),
                value: status.isActive,
                onChanged: controller.setActive,
              ),
              _info('Pump speed', '${_hz(status.currentSpeedHz)} Hz'),
              _info('Next service in', '${status.serviceHours} h'),
              _info('Running time', _duration(status.runTimeMinutes)),
              if (!status.isActive && status.turnOffTimeSeconds > 0)
                _info('Restarts in', '${status.turnOffTimeSeconds} s'),
            ],
          ),
        ),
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
            if (selection.isNotEmpty) controller.setMode(selection.first);
          },
        ),
        const SizedBox(height: 16),
        if (model != null && mode == FilterMode.manual)
          _StepSlider(
            label: 'Pump speed',
            values: [for (final hz in model.manualSpeedsHz) '${_hz(hz)} Hz'],
            index: status.manualSpeedIndex,
            onChanged: (i) =>
                controller.setManualSpeed(model.manualSpeedsHz[i]),
          ),
        if (model != null && mode == FilterMode.constantFlow)
          _StepSlider(
            label: 'Flow rate',
            values: [
              for (final flow in model.flowSteps(metric: device.metric))
                '$flow ${device.metric ? 'l/h' : 'gal/h'}',
            ],
            index: status.flowStep,
            onChanged: controller.setFlowStep,
          ),
        if (mode == FilterMode.pulse || mode == FilterMode.bio)
          Text(
            '${mode!.label} mode runs with the settings stored on the filter.',
          ),
      ],
    );
  }

  Widget _info(String label, String value) =>
      ListTile(dense: true, title: Text(label), trailing: Text(value));
}

/// A slider over a fixed list of steps that sends only the final value.
class _StepSlider extends StatefulWidget {
  const _StepSlider({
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
  State<_StepSlider> createState() => _StepSliderState();
}

class _StepSliderState extends State<_StepSlider> {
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

String _hz(double hz) =>
    hz == hz.roundToDouble() ? hz.toStringAsFixed(0) : hz.toStringAsFixed(1);

String _duration(int minutes) {
  final hours = minutes ~/ 60;
  return hours > 0 ? '$hours h ${minutes % 60} min' : '$minutes min';
}
