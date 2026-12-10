import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h59/ble.dart';
import 'package:h59/call_control.dart';
import 'package:h59/data_features.dart';
import 'package:h59/models.dart';
import 'package:h59/persistence.dart';
import 'package:h59/protocol.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';
import 'package:h59/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parseSportSummaryBody handles truncated TLV without RangeError', () {
    // 1 record of length 3: [len=3, sportType=4, entryLen=2] (missing key byte)
    final body = Uint8List.fromList(<int>[1, 3, 4, 2]);
    final sessions = parseSportSummaryBody(body);
    expect(sessions, hasLength(1));
    expect(sessions.first.sportType, 4);
  });

  test('NapSession and SleepSession clamp negative durations safely', () {
    final now = DateTime(2026, 12, 10, 12, 0);
    final nap = NapSession(
      dayIndex: 0,
      start: now,
      end: now.subtract(const Duration(minutes: 20)),
      stages: const <NapStage>[NapStage(type: 1, minutes: 15)],
    );
    expect(nap.totalMinutes, 0);

    final sleep = SleepSession(
      start: now,
      end: now,
      totalMinutes: -10,
      deepMinutes: 0,
      remMinutes: 0,
    );
    expect(sleep.lightMinutes, 0);
    expect(sleep.asleepMinutes, 0);
  });

  test('BcFrameDecoder resyncs past spurious 0xBC before a valid frame', () {
    final decoded = <BcFrame>[];
    final decoder = BcFrameDecoder(onFrame: decoded.add, verifyCrc: true);
    final valid = bcFrame(0x27, <int>[1, 2, 3]);
    // Corrupt huge-length header + noise 0xBC byte + valid frame.
    decoder.add(<int>[bcMagic, 0x01, 0xFF, 0xFF, 0x00, 0x00, bcMagic, ...valid]);
    expect(decoded, hasLength(1));
    expect(decoded.first.type, 0x27);
    expect(decoded.first.body, <int>[1, 2, 3]);
  });

  test('h59MidnightForOffset returns exact local midnight', () {
    final now = DateTime(2026, 3, 30, 14, 30);
    final d1 = h59MidnightForOffset(1, now: now);
    expect(d1, DateTime(2026, 3, 29));
    expect(d1.hour, 0);
    expect(d1.minute, 0);
  });

  test('wipeAllData cancels pending persist timer and clears data', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final p = AppPersistence();
    await p.init();
    final source = _FakeReadingSource();
    final store = AppStore(source: source, persistence: p);
    source.emitReading(const BandReading(steps: 1234, heartRate: 72));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await store.wipeAllData();
    await Future<void>.delayed(const Duration(milliseconds: 950));
    expect(p.loadHealthData(), isNull);
    store.dispose();
  });

  test('AppStore clamps out-of-range HR thresholds and handles dispose safely',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings': '{"hrLow":250,"hrHigh":10}',
    });
    final p = AppPersistence();
    await p.init();
    final store = AppStore(persistence: p);
    expect(store.hrLow, inInclusiveRange(30, 219));
    expect(store.hrHigh, greaterThan(store.hrLow));
    store.dispose();
    // Should not throw FlutterError after dispose.
    store.setStepGoal(9000);
  });

  test('AiSummaryBuilder keeps spo2SeriesWithGaps on today and merges sleep',
      () {
    final anchor = DateTime(2026, 12, 10, 18, 0);
    final today = DateTime(2026, 12, 10);
    final vitals = Vitals(
      spo2SeriesWithGaps: List<int>.generate(24, (i) => i == 10 ? 98 : 0),
      sleep: <SleepSession>[
        SleepSession(
          start: DateTime(2026, 12, 10, 1, 0),
          end: DateTime(2026, 12, 10, 3, 0),
          totalMinutes: 120,
          deepMinutes: 60,
          remMinutes: 30,
        ),
        SleepSession(
          start: DateTime(2026, 12, 10, 4, 0),
          end: DateTime(2026, 12, 10, 6, 0),
          totalMinutes: 120,
          deepMinutes: 40,
          remMinutes: 20,
        ),
      ],
    );
    final samples = AiSummaryBuilder.samplesFromVitals(vitals, now: anchor);
    expect(samples.spo2.keys, <DateTime>[today]);
    expect(samples.spo2[today], <int>[98]);
    expect(samples.sleep[today], hasLength(greaterThanOrEqualTo(4)));
  });

  test('MethodChannelCallControl returns safe defaults on MissingPluginException',
      () async {
    const channel = MethodChannel('com.h59.h59/test_missing_callctrl');
    const api = MethodChannelCallControl;
    expect(api, isNotNull);
    final ctrl = MethodChannelCallControl(channel);
    expect(await ctrl.hasPermission(), isFalse);
    expect(await ctrl.callState(), 0);
    expect(await ctrl.answer(), isFalse);
    expect(await ctrl.reject(), isFalse);
    expect(await ctrl.openAppSettings(), isFalse);
  });

  testWidgets('SparkBars handles >100 samples without RenderFlex overflow',
      (tester) async {
    final values = List<double>.generate(150, (i) => 60.0 + (i % 30));
    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 240,
          child: SparkBars(values: values, color: CupertinoColors.systemRed),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsScreen HR sliders do not crash when hrHigh == hrLow + 1',
      (tester) async {
    final store = AppStore();
    store.setHrLow(60);
    store.setHrHigh(61);
    store.setHrAlerts(true);
    await tester.pumpWidget(
      CupertinoApp(
        home: SettingsScreen(store: store, onFeature: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    store.dispose();
  });
}

class _FakeReadingSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();

  void emitReading(BandReading r) => _readings.add(r);

  @override
  Stream<BandStatus> get status => _status.stream;
  @override
  Stream<BandReading> get readings => _readings.stream;
  @override
  String? preferredDeviceId;
  @override
  String? get lastSyncDetail => null;
  @override
  bool get lastSyncHadData => false;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> sync() async {}
  @override
  Future<List<SportSession>> syncSportPlus(
          {Duration timeout = const Duration(seconds: 45)}) async =>
      const <SportSession>[];
  @override
  Future<void> startLiveHr() async {}
  @override
  Future<void> stopHr() async {}
  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();
  @override
  Future<bool> sendRaw(List<int> bytes) async => true;
  @override
  Future<void> unbind({List<int>? bandFrame}) async {}
  Future<void> requestHrDay(int day,
      {Duration settle = const Duration(milliseconds: 2500)}) async {}
  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}
