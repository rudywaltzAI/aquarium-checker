import 'package:aquarium_checker/eheim/feeder.dart';
import 'package:aquarium_checker/eheim/filter.dart';
import 'package:aquarium_checker/eheim/heater.dart';
import 'package:aquarium_checker/eheim/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  group('device types', () {
    test('are read from the USRDTA version', () {
      expect(EheimDeviceInfo.fromJson(usrdta()).type, EheimDeviceType.filter);
      expect(
        EheimDeviceInfo.fromJson(usrdta(version: 5)).type,
        EheimDeviceType.heater,
      );
      expect(
        EheimDeviceInfo.fromJson(usrdta(version: 6)).type,
        EheimDeviceType.feeder,
      );
      final unknown = EheimDeviceInfo.fromJson(usrdta(version: 99));
      expect(unknown.type, isNull);
      expect(unknown.modelName, 'EHEIM device (type 99)');
    });

    test('know which are supported', () {
      expect(EheimDeviceType.filter.isSupported, isTrue);
      expect(EheimDeviceType.heater.isSupported, isTrue);
      expect(EheimDeviceType.feeder.isSupported, isTrue);
      expect(EheimDeviceType.classicVario.isSupported, isFalse);
      expect(
        EheimDeviceType.fromDataTitle('HEATER_DATA'),
        EheimDeviceType.heater,
      );
      expect(EheimDeviceType.fromDataTitle('USRDTA'), isNull);
      expect(EheimCommands.getData(EheimDeviceType.feeder, feederMac), {
        'title': 'GET_FEEDER_DATA',
        'to': feederMac,
        'from': 'USER',
      });
      expect(EheimCommands.getData(EheimDeviceType.phControl, 'x'), isNull);
    });
  });

  group('filter', () {
    test('recognises the professionel 5e 350', () {
      final status = FilterStatus.fromJson(filterData());
      expect(status.model, EheimFilterModel.professionel5e350);
      expect(status.model!.displayName, 'professionel 5e 350');
      expect(status.isActive, isTrue);
      expect(status.mode, FilterMode.manual);
      expect(status.currentSpeedHz, 50.5);
      expect(status.manualSpeedHz, 51);
      expect(status.manualSpeedIndex, 6);
      expect(status.serviceHours, 1234);
    });

    test('reads the measured flow', () {
      // 5050 (50.5 Hz) * 2000 * 60 / 1e6 = 606 l/h.
      final status = FilterStatus.fromJson(
        filterData(pumpMode: 1, dfsFaktor: 2000),
      );
      expect(status.actualFlowLitresPerHour, 606);
      expect(status.actualFlow(metric: false), 160);
    });

    test('has no measured flow without a flow factor', () {
      expect(FilterStatus.fromJson(filterData()).actualFlowLitresPerHour, null);
      expect(
        FilterStatus.fromJson(filterData(filterActive: 0, dfsFaktor: 2000))
            .actualFlowLitresPerHour,
        0,
      );
    });

    test('estimates the flow from the pump speed when none is measured', () {
      final status = FilterStatus.fromJson(filterData());
      // 50.5 Hz lies between 48 Hz (585 l/h) and 51 Hz (620 l/h).
      expect(status.nominalFlowLitresPerHour, 614);
      expect(status.flow(metric: true), (value: 614, estimated: true));
      expect(status.flowEfficiencyPercent, isNull);
    });

    test('prefers the measured flow and compares it with the table', () {
      final status = FilterStatus.fromJson(filterData(dfsFaktor: 2000));
      expect(status.flow(metric: true), (value: 606, estimated: false));
      expect(status.flowEfficiencyPercent, 99);
    });

    test('reads faults from the pump mode', () {
      expect(FilterStatus.fromJson(filterData()).error, isNull);
      final stuck = FilterStatus.fromJson(filterData(pumpMode: 0x0200 | 1));
      expect(stuck.error, FilterError.rotorStuck);
      expect(stuck.mode, FilterMode.constantFlow);
      expect(
        FilterStatus.fromJson(filterData(pumpMode: 0x0300 | 16)).error,
        FilterError.airInFilter,
      );
      expect(
        FilterStatus.fromJson(filterData(pumpMode: 0x0700 | 16)).error,
        FilterError.unknown,
      );
      // Calibration bits are not a fault.
      expect(
        FilterStatus.fromJson(filterData(pumpMode: 0x1000 | 16)).error,
        isNull,
      );
    });

    test('350 has 15 speed and flow steps', () {
      const model = EheimFilterModel.professionel5e350;
      expect(model.manualSpeedsHz, hasLength(15));
      expect(model.flowSteps(metric: true), hasLength(15));
      expect(model.flowSteps(metric: true).last, 860);
      expect(model.flowSteps(metric: false).last, 230);
    });

    test('reads modes from the low byte of pumpMode', () {
      expect(FilterMode.fromPumpMode(0x0101), FilterMode.constantFlow);
      expect(FilterMode.fromPumpMode(8), FilterMode.pulse);
      expect(FilterMode.fromPumpMode(4), FilterMode.bio);
      expect(FilterMode.fromPumpMode(99), isNull);
    });

    test('builds commands', () {
      expect(FilterCommands.manualMode(filterMac, 53.5), {
        'title': 'START_FILTER_NORMAL_MODE_WITHOUT_COMP',
        'to': filterMac,
        'frequency': 5350,
        'from': 'USER',
      });
      expect(FilterCommands.setPumpActive(filterMac, on: false)['active'], 0);
      final status = FilterStatus.fromJson(filterData());
      final bio = FilterCommands.setMode(status, FilterMode.bio);
      expect(bio['title'], 'START_NOCTURNAL_MODE');
      expect(bio['dfs_soll_day'], 10);
      expect(bio['start_time_night_mode'], 1320);
      final flow = FilterCommands.setMode(status, FilterMode.constantFlow);
      expect(flow['flow_rate'], 4);
    });
  });

  group('heater', () {
    test('reads its status', () {
      final status = HeaterStatus.fromJson(heaterData(mode: 2));
      expect(status.celsius, isTrue);
      expect(status.unit, '°C');
      expect(status.currentTemperature, 24.8);
      expect(status.targetTemperature, 25.5);
      expect(status.isActive, isTrue);
      expect(status.isHeating, isTrue);
      expect(status.mode, HeaterMode.bio);
      expect(status.nightReduction, 1);
      expect(status.nightStartMinutes, 1290);
      expect(status.targetSteps.first, 18);
      expect(status.targetSteps.last, 32);
    });

    test('sends every setting with the change applied', () {
      final status = HeaterStatus.fromJson(heaterData());
      final target = HeaterCommands.setTarget(status, 26.5);
      expect(target, {
        'title': 'SET_EHEATER_PARAM',
        'to': heaterMac,
        'mUnit': 0,
        'sollTemp': 265,
        'active': 1,
        'hystLow': 5,
        'hystHigh': 5,
        'offset': 0,
        'mode': 0,
        'sync': '',
        'partnerName': '',
        'dayStartT': 480,
        'nightStartT': 1290,
        'nReduce': 10,
        'from': 'USER',
      });
      expect(HeaterCommands.setActive(status, false)['active'], 0);
      expect(HeaterCommands.setMode(status, HeaterMode.smart)['mode'], 1);
    });
  });

  group('feeder', () {
    test('reads its status', () {
      final status = FeederStatus.fromJson(feederData(isSpinning: 1));
      expect(status.weightGrams, 42.5);
      expect(status.isSpinning, isTrue);
      expect(status.drum, FeederDrumState.low);
      expect(status.overfeedingProtection, isTrue);
      expect(status.feedingBreak, isFalse);
    });

    test('keeps the feeding schedule when changing a setting', () {
      final status = FeederStatus.fromJson(feederData());
      final message = FeederCommands.setFeedingBreak(status, true);
      expect(message['title'], 'SET_FEEDER_DATA');
      expect(message['to'], feederMac);
      expect(message['feedingBreak'], 1);
      expect(message['overfeeding'], 1);
      expect(message['configuration'], feederData()['configuration']);
      expect(FeederCommands.feed(feederMac), {
        'title': 'SET_MANUAL_FEED',
        'to': feederMac,
        'from': 'USER',
      });
    });
  });
}
