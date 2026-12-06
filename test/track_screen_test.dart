// Regression tests for the Track-page rebuild: the manual-logging flow
// (add dialogs, recent entries, naps, "saved to Track") is gone and the page
// shows only band-derived data with honest empty states.
import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/features.dart';
import 'package:h59/models.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';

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

Future<void> _pumpTrack(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(CupertinoApp(home: TrackScreen(store: store)));
  // IosPage is a lazy CustomScrollView: give it a tall surface so all
  // slivers are built without a real scroll gesture.
  await tester.binding.setSurfaceSize(const Size(400, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Track shows an honest empty state and no manual logging UI',
      (WidgetTester tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);

    await _pumpTrack(tester, store);

    expect(find.text('No band data yet'), findsOneWidget);
    expect(find.text('No sleep session recorded'), findsOneWidget);
    // The stripped flow must not exist anywhere on the page.
    expect(
        find.textContaining(RegExp('add data', caseSensitive: false)),
        findsNothing);
    expect(
        find.textContaining(RegExp('recent entries', caseSensitive: false)),
        findsNothing);
    expect(find.textContaining(RegExp(r'log (a )?workout', caseSensitive: false)),
        findsNothing);
    // Honesty footnote: everything is band-derived.
    expect(
        find.textContaining(
            RegExp('no manual logging', caseSensitive: false)),
        findsOneWidget);
  });

  testWidgets('Track renders band-derived today/HR/sleep values',
      (WidgetTester tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    store.vitals
      ..steps = 4321
      ..days = <DayRecord>[
        DayRecord(
          date: today,
          steps: 4321,
          activeMinutes: 42,
          distanceKm: 3.12,
          calories: 210,
        ),
      ]
      ..hrSamples = <TimedReading>[
        TimedReading(value: 60, time: today.add(const Duration(hours: 8))),
        TimedReading(value: 90, time: today.add(const Duration(hours: 12))),
        TimedReading(value: 72, time: today.add(const Duration(hours: 18))),
      ]
      ..restingHr = 55
      ..sleep = <SleepSession>[
        SleepSession(
          start: today.subtract(const Duration(hours: 8)),
          end: today.subtract(const Duration(hours: 1)),
          totalMinutes: 411,
          deepMinutes: 80,
          remMinutes: 66,
        ),
      ];

    await _pumpTrack(tester, store);

    expect(find.text('4321'), findsOneWidget);
    expect(find.text('3.12 km'), findsOneWidget);
    expect(find.text('210 kcal'), findsOneWidget);
    expect(find.text('42 min'), findsOneWidget);
    expect(find.text('60–90 bpm'), findsOneWidget);
    expect(find.text('55'), findsOneWidget);
    expect(find.text('6h 51m'), findsOneWidget);
    expect(find.text('72'), findsOneWidget); // latest HR sample
    // Still no manual-entry affordances.
    expect(
        find.textContaining(RegExp('add data', caseSensitive: false)),
        findsNothing);
  });

  testWidgets('Sleep detail has no manual "Add nap" action',
      (WidgetTester tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);

    await tester.pumpWidget(
        CupertinoApp(home: SleepDetailScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    expect(find.textContaining(RegExp('add nap', caseSensitive: false)),
        findsNothing);
    // No "NAPS" section (IosSection uppercases its title).
    expect(find.text('NAPS'), findsNothing);
  });
}
