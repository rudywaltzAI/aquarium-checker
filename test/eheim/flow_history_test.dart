import 'package:aquarium_checker/eheim/flow_chart.dart';
import 'package:aquarium_checker/eheim/flow_history.dart';
import 'package:aquarium_checker/eheim/networks.dart';
import 'package:aquarium_core/eheim/filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class MemoryFlowHistoryStore implements FlowHistoryStore {
  final saved = <String, List<FlowSample>>{};

  @override
  Future<List<FlowSample>> load(String mac) async => [...?saved[mac]];

  @override
  Future<void> save(String mac, List<FlowSample> samples) async =>
      saved[mac] = [...samples];
}

void main() {
  test('stores samples compactly', () {
    final samples = [
      FlowSample(DateTime(2026, 12, 8, 14), 99, 606),
      FlowSample(DateTime(2026, 12, 8, 15), 97, 598),
    ];
    final text = SharedPreferencesFlowHistoryStore.encode(samples);
    expect(SharedPreferencesFlowHistoryStore.decode(text), samples);
    expect(SharedPreferencesFlowHistoryStore.decode(''), isEmpty);
    expect(SharedPreferencesFlowHistoryStore.decode('x;1,2'), isEmpty);
  });

  test('records once an hour and keeps two years', () async {
    var now = DateTime(2026, 12, 8, 14);
    final store = MemoryFlowHistoryStore()
      ..saved[filterMac] = [FlowSample(DateTime(2024, 12, 1), 100, 620)];
    final history = FlowHistory(store: store, clock: () => now);
    final status = FilterStatus.fromJson(filterData(dfsFaktor: 2000));

    // Recorded as soon as the saved samples are loaded.
    history.record(status);
    await pumpEventQueue();
    expect(history.samples(filterMac), [FlowSample(now, 99, 606)]);

    now = now.add(const Duration(minutes: 30));
    history.record(status);
    expect(history.samples(filterMac), hasLength(1));

    now = now.add(const Duration(minutes: 30));
    history.record(status);
    expect(history.samples(filterMac), hasLength(2));
    await pumpEventQueue();
    expect(store.saved[filterMac], history.samples(filterMac));

    // No measured flow, nothing to record.
    now = now.add(const Duration(hours: 2));
    history.record(FilterStatus.fromJson(filterData()));
    expect(history.samples(filterMac), hasLength(2));
  });

  test('networks record the filters they hear from', () async {
    final connection = FakeConnection();
    final history = FlowHistory(store: MemoryFlowHistoryStore());
    final networks = EheimNetworks(
      store: MemoryEheimStore(['10.0.0.7']),
      hubFactory: (host) => fakeHub(connection, host: host),
      background: FakeBackground(),
      flowHistory: history,
    );
    addTearDown(networks.dispose);
    await networks.restore();
    connection.receive(usrdta());
    connection.receive(filterData(pumpMode: 1, dfsFaktor: 2000));
    await pumpEventQueue();
    expect(history.samples(filterMac).single.percent, 99);
    expect(networks.hubs.single.flowHistory, same(history));
  });

  test(
    'on start, records at once only if the last sample is an hour old',
    () async {
      final now = DateTime(2026, 12, 8, 14);
      final status = FilterStatus.fromJson(filterData(dfsFaktor: 2000));

      final recent = MemoryFlowHistoryStore()
        ..saved[filterMac] = [
          FlowSample(now.subtract(const Duration(minutes: 40)), 100, 620),
        ];
      final fresh = FlowHistory(store: recent, clock: () => now);
      fresh.record(status);
      await pumpEventQueue();
      expect(fresh.samples(filterMac), hasLength(1));

      final old = MemoryFlowHistoryStore()
        ..saved[filterMac] = [
          FlowSample(now.subtract(const Duration(hours: 3)), 100, 620),
        ];
      final stale = FlowHistory(store: old, clock: () => now);
      stale.record(status);
      await pumpEventQueue();
      expect(stale.samples(filterMac), hasLength(2));
      expect(stale.samples(filterMac).last, FlowSample(now, 99, 606));
      expect(old.saved[filterMac], hasLength(2));
    },
  );

  test('says why a status gives nothing to record', () {
    String? reason(Map<String, dynamic> data) =>
        FlowHistoryBase.notRecordingReason(FilterStatus.fromJson(data));
    expect(reason(filterData(pumpMode: 1, dfsFaktor: 2000)), isNull);
    expect(
      reason(filterData()),
      'Not recording: the filter does not measure its flow in Manual mode. '
      'Switch to Constant flow to record it.',
    );
    expect(
      reason(filterData(pumpMode: 1, dfsFaktor: 2000, filterActive: 0)),
      'Not recording: the filter is off.',
    );
  });

  testWidgets('chart says it is not recording in manual mode', (tester) async {
    final history = FlowHistory(store: MemoryFlowHistoryStore());
    await history.load(filterMac);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FlowHistoryCard(
              history: history,
              macAddress: filterMac,
              metric: true,
              status: FilterStatus.fromJson(filterData()),
            ),
          ),
        ),
      ),
    );
    expect(
      find.textContaining('does not measure its flow in Manual mode'),
      findsOneWidget,
    );
  });

  testWidgets('chart shows the latest reading and the one dragged to', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 8, 14);
    final samples = [
      for (var h = 48; h >= 0; h--)
        FlowSample(
          now.subtract(Duration(hours: h)),
          h >= 24 ? 100 : 90,
          h >= 24 ? 620 : 560,
        ),
      // Older than a week: only under All.
      FlowSample(now.subtract(const Duration(days: 20)), 70, 400),
    ];

    samples.sort((a, b) => a.time.compareTo(b.time));
    final store = MemoryFlowHistoryStore()..saved[filterMac] = samples;

    final history = FlowHistory(store: store, clock: () => now);
    await history.load(filterMac);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              FlowHistoryCard(
                history: history,
                macAddress: filterMac,
                metric: true,
                clock: () => now,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('90 %'), findsOneWidget);
    expect(find.text('560 l/h · 8 Dec 2026 14:00'), findsOneWidget);

    // The left edge of the week view is a week ago: the oldest reading in it.
    final chart = find.byType(CustomPaint).last;
    final box = tester.getRect(chart);
    await tester.dragFrom(
      box.centerLeft + const Offset(41, 0),
      const Offset(5, 0),
    );
    await tester.pump();
    expect(find.text('100 %'), findsOneWidget);
    expect(find.text('620 l/h · 6 Dec 2026 14:00'), findsOneWidget);

    await tester.tap(find.text('All'));
    await tester.pump();
    expect(find.text('90 %'), findsOneWidget);
    await tester.tapAt(box.centerLeft + const Offset(41, 0));
    await tester.pump();
    expect(find.text('70 %'), findsOneWidget);
  });

  testWidgets('chart explains when there are no readings', (tester) async {
    final history = FlowHistory();
    await history.load(filterMac);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlowHistoryCard(
            history: history,
            macAddress: filterMac,
            metric: true,
          ),
        ),
      ),
    );
    expect(find.textContaining('No readings yet'), findsOneWidget);
  });
}
