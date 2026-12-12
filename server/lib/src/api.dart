import 'package:aquarium_core/eheim/feeder.dart';
import 'package:aquarium_core/eheim/flow_history.dart';
import 'package:aquarium_core/eheim/filter.dart';
import 'package:aquarium_core/eheim/heater.dart';
import 'package:aquarium_core/eheim/hub.dart';

import 'networks.dart';

/// The state the web page shows, as JSON.
Map<String, dynamic> stateJson(ServerNetworks networks) => {
  'networks': [
    for (final hub in networks.hubs) networkJson(hub, networks.flowHistory),
  ],
};

Map<String, dynamic> networkJson(
  EheimHubBase hub, [
  FlowHistoryBase? flowHistory,
]) => {
  'host': hub.host,
  'state': hub.state.name,
  'error': hub.error,
  'reconnecting': hub.reconnecting,
  'devices': [
    for (final device in hub.devices) deviceJson(hub, device, flowHistory),
  ],
};

/// The flow record of one filter: `samples` are `[minutes since 1970,
/// percent, litres per hour]`, oldest first.
Map<String, dynamic> flowHistoryJson(List<FlowSample> samples) => {
  'samples': [
    for (final s in samples)
      [s.time.millisecondsSinceEpoch ~/ 60000, s.percent, s.litresPerHour],
  ],
};

Map<String, dynamic> deviceJson(
  EheimHubBase hub,
  EheimDevice device, [
  FlowHistoryBase? flowHistory,
]) {
  final info = device.info;
  return {
    'mac': device.macAddress,
    'title': device.title,
    'model': device.modelName,
    'name': info.name,
    'customName': device.customName,
    'aquarium': info.aquariumName,
    'metric': info.metric,
    'type': device.type?.name,
    'supported': device.type?.isSupported ?? false,
    'hasStatus': device.data != null,
    if (device.filter case final status?)
      'filter': {
        ...filterJson(status, info.metric, hub.pausedUntil(status.macAddress)),
        // Changes when a sample is added: the page then fetches the record.
        'historySamples': flowHistory?.samples(status.macAddress).length ?? 0,
      },
    if (device.heater case final status?) 'heater': heaterJson(status),
    if (device.feeder case final status?) 'feeder': feederJson(status),
  };
}

Map<String, dynamic> filterJson(
  FilterStatus status,
  bool metric,
  DateTime? pausedUntil,
) {
  final model = status.model;
  final flow = status.flow(metric: metric);
  final error = status.error;
  return {
    'active': status.isActive,
    'mode': status.mode?.name,
    'modes': [
      for (final mode in FilterMode.values)
        {'id': mode.name, 'label': mode.label},
    ],
    'error': error == null
        ? null
        : {'label': error.label, 'advice': error.advice},
    'speedHz': status.currentSpeedHz,
    'manualSpeedHz': status.manualSpeedHz,
    'manualSpeedIndex': status.manualSpeedIndex,
    'manualSpeeds': model?.manualSpeedsHz,
    'flowStep': status.flowStep,
    'flowSteps': model?.flowSteps(metric: metric),
    'flowUnit': metric ? 'l/h' : 'gal/h',
    'flow': flow == null
        ? null
        : {'value': flow.value, 'estimated': flow.estimated},
    'efficiencyPercent': status.flowEfficiencyPercent,
    'notRecording': FlowHistoryBase.notRecordingReason(status),
    'serviceHours': status.serviceHours,
    'runTimeMinutes': status.runTimeMinutes,
    'turnOffTimeSeconds': status.turnOffTimeSeconds,
    'pausedUntil': pausedUntil?.toUtc().toIso8601String(),
  };
}

Map<String, dynamic> heaterJson(HeaterStatus status) => {
  'active': status.isActive,
  'heating': status.isHeating,
  'unit': status.unit,
  'current': status.currentTemperature,
  'target': status.targetTemperature,
  'targetSteps': status.targetSteps,
  'mode': status.mode?.name,
  'modes': [
    for (final mode in HeaterMode.values)
      {'id': mode.name, 'label': mode.label},
  ],
  'nightReduction': status.nightReduction,
  'dayStartMinutes': status.dayStartMinutes,
  'nightStartMinutes': status.nightStartMinutes,
};

Map<String, dynamic> feederJson(FeederStatus status) => {
  'weightGrams': status.weightGrams,
  'spinning': status.isSpinning,
  'drum': status.drum?.label,
  'overfeedingProtection': status.overfeedingProtection,
  'feedingBreak': status.feedingBreak,
};

/// A command the server cannot carry out; the message is for the user.
class CommandException implements Exception {
  CommandException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The longest filter pause offered, as in the app.
const maxPause = Duration(hours: 24);

/// Carries out [action] with [value] on the device [mac] of [hub].
void runCommand(EheimHubBase hub, String mac, String action, Object? value) {
  final device = hub.device(mac);
  if (device == null) throw CommandException('No device $mac in ${hub.host}');
  if (action == 'rename') {
    if (value != null && value is! String) {
      throw CommandException('rename needs a name or null');
    }
    hub.rename(mac, value as String?);
    return;
  }
  if (hub.state != HubState.connected) {
    throw CommandException('${hub.host} is not connected');
  }
  if (device.filter case final status?) {
    return _filterCommand(hub, status, action, value);
  }
  if (device.heater case final status?) {
    return hub.command(switch (action) {
      'power' => HeaterCommands.setActive(status, _bool(value)),
      'target' => HeaterCommands.setTarget(
        status,
        _choice(value, status.targetSteps, 'target'),
      ),
      'mode' => HeaterCommands.setMode(
        status,
        _byName(HeaterMode.values, value),
      ),
      _ => throw _unknown(action),
    });
  }
  if (device.feeder case final status?) {
    return hub.command(switch (action) {
      'feed' => FeederCommands.feed(mac),
      'drumFull' => FeederCommands.drumFull(mac),
      'overfeedingProtection' => FeederCommands.setOverfeedingProtection(
        status,
        _bool(value),
      ),
      'feedingBreak' => FeederCommands.setFeedingBreak(status, _bool(value)),
      _ => throw _unknown(action),
    });
  }
  throw CommandException('${device.title} has no status yet');
}

void _filterCommand(
  EheimHubBase hub,
  FilterStatus status,
  String action,
  Object? value,
) {
  final mac = status.macAddress;
  switch (action) {
    case 'power':
      if (_bool(value)) {
        hub.resumeFilter(mac);
      } else {
        hub.command(FilterCommands.setPumpActive(mac, on: false));
      }
    case 'pause':
      final minutes = _int(value);
      if (minutes < 1 || minutes > maxPause.inMinutes) {
        throw CommandException(
          'A pause lasts 1 to ${maxPause.inMinutes} minutes',
        );
      }
      hub.pauseFilter(mac, Duration(minutes: minutes));
    case 'resume':
      hub.resumeFilter(mac);
    case 'mode':
      hub.command(
        FilterCommands.setMode(status, _byName(FilterMode.values, value)),
      );
    case 'manualSpeed':
      final speeds = status.model?.manualSpeedsHz ?? const [];
      hub.command(
        FilterCommands.manualMode(mac, speeds[_index(value, speeds.length)]),
      );
    case 'flowStep':
      final steps = status.model?.flowStepsLitresPerHour ?? const [];
      hub.command(
        FilterCommands.constantFlowMode(mac, _index(value, steps.length)),
      );
    default:
      throw _unknown(action);
  }
}

CommandException _unknown(String action) =>
    CommandException('Unknown action $action for this device');

bool _bool(Object? value) => value is bool
    ? value
    : throw CommandException('Expected true or false, got $value');

int _int(Object? value) => value is num && value == value.roundToDouble()
    ? value.toInt()
    : throw CommandException('Expected a whole number, got $value');

int _index(Object? value, int length) {
  final index = _int(value);
  if (index < 0 || index >= length) {
    throw CommandException('Step $index is out of range');
  }
  return index;
}

double _choice(Object? value, List<double> choices, String what) {
  if (value is num && choices.contains(value.toDouble())) {
    return value.toDouble();
  }
  throw CommandException('$value is not an allowed $what');
}

T _byName<T extends Enum>(List<T> values, Object? name) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  throw CommandException('Unknown mode $name');
}
