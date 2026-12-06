// Regression tests for the Today (home) Highlights section: when the band
// reported a sleep session the header says "Last night" and the graph under
// it is the real sleep stage bar — never the steps week chart.
import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/models.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';
import 'package:h59/ui.dart';

class _FakeSource implements BandSource {

  @override
  Future<List<SportSession>> syncSportPlus({
    Duration timeout = const Duration(seconds: 45),
  }) async =>
      const <SportSession>[];

  @override
  Future<FileTransferResult> sendFile(String name, Uint8List bytes,
      {void Function(int sent, int total)? onProgress}) async {
    onProgress?.call(0, bytes.length);
    return FileTransferResult(0, bytes.length, false, 'no file transport');
  }
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  @override
  Stream<BandStatus> get status => _status.stream;
  @override
  Stream<BandReading> get readings => _readings.stream;
  @override
  String? preferredDeviceId;
  @override
  String? get lastSyncDetail => null;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> startLiveHr() async {}
  @override
  Future<void> stopHr() async {}
  @override
  Future<void> sync() async {}
  @override
  Future<bool> sendRaw(List<int> bytes) async => true;
  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();
  @override
  Future<void> unbind({List<int>? bandFrame}) async {}
  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

Future<void> _pumpToday(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(CupertinoApp(
    home: TodayScreen(
      store: store,
      onInsights: () {},
      onReminders: () {},
      onFocus: () {},
      onWorkout: () {},
      onMetric: (_) {},
    ),
  ));
  await tester.binding.setSurfaceSize(const Size(400, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('with a band sleep session, Highlights shows the stage graph',
      (WidgetTester tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    store.vitals
      ..days = <DayRecord>[
        DayRecord(date: today, steps: 1234, activeMinutes: 10, distanceKm: 0.9),
      ]
      ..sleep = <SleepSession>[
        SleepSession(
          start: today.subtract(const Duration(hours: 8)),
          end: today.subtract(const Duration(hours: 1)),
          totalMinutes: 411,
          deepMinutes: 80,
          remMinutes: 66,
          stages: const <SleepStageSlice>[
            SleepStageSlice(stage: 'light', startMinute: 0, minutes: 200),
            SleepStageSlice(stage: 'deep', startMinute: 200, minutes: 80),
            SleepStageSlice(stage: 'rem', startMinute: 280, minutes: 66),
          ],
        ),
      ];

    await _pumpToday(tester, store);

    expect(find.text('Last night'), findsOneWidget);
    expect(find.byType(SleepStageBar), findsOneWidget);
    expect(find.byType(StepsChart), findsNothing);
    expect(find.text('Sleep stages through the night'), findsOneWidget);
  });

  testWidgets('without sleep, Highlights keeps the steps week chart',
      (WidgetTester tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    store.vitals.days = <DayRecord>[
      DayRecord(date: today, steps: 1234, activeMinutes: 10, distanceKm: 0.9),
    ];

    await _pumpToday(tester, store);

    expect(find.text('Your week at a glance'), findsOneWidget);
    expect(find.byType(StepsChart), findsOneWidget);
    expect(find.byType(SleepStageBar), findsNothing);
  });
}
