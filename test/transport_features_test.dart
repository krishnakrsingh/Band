import 'dart:typed_data';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:h59/ble.dart';
import 'package:h59/models.dart';
import 'package:h59/persistence.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

class FakeSource implements BandSource {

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

  bool unbound = false;
  final List<int> measuredTypes = <int>[];
  BandReading Function(int rtype)? resultFor;

  void push(BandReading reading) => _readings.add(reading);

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
  Future<BandReading> measure(int rtype, {int count = 10}) async {
    measuredTypes.add(rtype);
    return resultFor?.call(rtype) ?? const BandReading();
  }

  @override
  Future<void> unbind({List<int>? bandFrame}) async {
    unbound = true;
    preferredDeviceId = null;
  }

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('capability negotiation', () {
    test('action gate refuses unknown and unsupported features', () {
      final sub = List<int>.filled(14, 0);
      sub[0] = 1; // temperature
      sub[3] = 0x06; // spo2 + blood pressure
      sub[8] = 1; // sleep
      sub[13] = 0x10; // stress only
      final caps = parseCapabilities(makeH59Packet(cmdSetTimeH59, sub));

      expect(caps.supports('hr'), isTrue);
      expect(caps.supports('battery'), isTrue);
      expect(caps.supports('spo2'), isTrue);
      expect(caps.supports('blood-pressure'), isTrue);
      expect(caps.supports('stress'), isTrue);
      expect(caps.supports('sleep'), isTrue);
      expect(caps.supports('temperature'), isTrue);
      expect(caps.supports('hrv'), isFalse);
      expect(caps.supports('temperature'), isTrue);
      expect(caps.supports('made-up-feature'), isFalse);
      expect(deviceSupportsAction(null, 'spo2'), isFalse);
      expect(deviceSupportsAction(null, 'hr'), isTrue);
    });

    test('explicit capability request and safe unbind teardown frames', () {
      expect(buildReadCapabilitiesPacket().length, h59FrameLength);
      expect(buildReadCapabilitiesPacket()[0], cmdCapabilitiesH59);
      final frames = buildUnbindFrames();
      expect(frames, hasLength(kAllRealtimeTypes.length));
      expect(
        frames.map((f) => f[0]).toSet(),
        <int>{cmdRealtimeStopH59},
      );
    });

    test('store gates until the band reports capabilities', () async {
      final source = FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      expect(store.capabilities, isNull);
      expect(store.supports('spo2'), isFalse);
      expect(store.supports('hr'), isTrue);

      final sub = List<int>.filled(14, 0);
      sub[3] = 0x02;
      source.push(BandReading(
          capabilities: parseCapabilities(makeH59Packet(cmdSetTimeH59, sub))));
      await _pump();

      expect(store.capabilities, isNotNull);
      expect(store.supports('spo2'), isTrue);
      expect(store.supports('bp'), isFalse);
    });
  });

  group('binding and unbind', () {
    test('device id is persisted and unbind clears it', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final persistence = AppPersistence();
      await persistence.init();
      final source = FakeSource();
      final store = AppStore(
        source: source,
        demo: false,
        persistence: persistence,
      );
      addTearDown(store.dispose);

      source.push(const BandReading(deviceId: 'AA:BB:CC:DD:EE:FF'));
      await _pump();

      expect(store.boundDeviceId, 'AA:BB:CC:DD:EE:FF');
      expect(persistence.selectedDeviceId, 'AA:BB:CC:DD:EE:FF');

      await store.unbind();

      expect(source.unbound, isTrue);
      expect(store.boundDeviceId, isNull);
      expect(persistence.selectedDeviceId, isEmpty);
    });

    test('saved id becomes the preferred device for auto-reconnect', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final persistence = AppPersistence();
      await persistence.init();
      await persistence.saveSelectedDeviceId('11:22:33:44:55:66');

      final source = FakeSource();
      final store = AppStore(
        source: source,
        demo: false,
        persistence: persistence,
      );
      addTearDown(store.dispose);

      expect(source.preferredDeviceId, '11:22:33:44:55:66');
      expect(store.boundDeviceId, '11:22:33:44:55:66');
      await _pump();
    });
  });

  group('HR alerts', () {
    test('thresholds persist and live HR emits typed in-app alerts', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final persistence = AppPersistence();
      await persistence.init();
      await persistence.saveHrLow(50);
      await persistence.saveHrHigh(90);
      await persistence.saveHrAlerts(true);

      final source = FakeSource();
      final store = AppStore(
        source: source,
        demo: false,
        persistence: persistence,
      );
      addTearDown(store.dispose);
      final events = <HrAlertEvent>[];
      store.onHrAlert = events.add;

      expect(store.hrLow, 50);
      expect(store.hrHigh, 90);

      source.push(const BandReading(heartRate: 45));
      await _pump();
      expect(events, hasLength(1));
      expect(events.single.level, HrAlertLevel.low);
      expect(events.single.bpm, 45);
      expect(events.single.threshold, 50);
      expect(store.activeHrAlert?.level, HrAlertLevel.low);
      expect(store.toast, contains('Low heart rate'));

      source.push(const BandReading(heartRate: 95));
      await _pump();
      expect(events, hasLength(2));
      expect(events.last.level, HrAlertLevel.high);

      source.push(const BandReading(heartRate: 70));
      await _pump();
      expect(store.activeHrAlert, isNull);
      expect(events, hasLength(2)); // no fabricated "normal" notification

      store.setHrLow(60);
      expect(persistence.hrLow, 60);
      store.setHrHigh(100);
      expect(persistence.hrHigh, 100);
    });
  });

  group('spot measurements and history', () {
    test('measure is capability-gated and maps typed results', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final persistence = AppPersistence();
      await persistence.init();
      final source = FakeSource();
      final store = AppStore(
        source: source,
        demo: false,
        persistence: persistence,
      );
      addTearDown(store.dispose);

      // Capabilities unknown: nothing is sent.
      final blocked = await store.measure(OpenH59Rt.spo2);
      expect(blocked, const BandReading());
      expect(source.measuredTypes, isEmpty);

      final sub = List<int>.filled(14, 0);
      sub[3] = 0x02; // spo2 only
      source.push(BandReading(
          capabilities: parseCapabilities(makeH59Packet(cmdSetTimeH59, sub))));
      await _pump();

      source.resultFor = (rtype) => const BandReading(spo2: 97);
      final spo2 = await store.measure(OpenH59Rt.spo2, count: 3);
      expect(spo2.spo2, 97);
      expect(store.vitals.spo2, 97);
      expect(source.measuredTypes, <int>[OpenH59Rt.spo2]);

      // BP is not reported by this band: no frame, no invented numbers.
      source.resultFor = (rtype) => const BandReading(
            bpSystolic: 120,
            bpDiastolic: 80,
          );
      final bp = await store.measure(OpenH59Rt.bloodPressure);
      expect(bp, const BandReading());
      expect(source.measuredTypes, <int>[OpenH59Rt.spo2]);
      expect(store.vitals.bpSystolic, 0);
    });

    test('stress and HRV history frames map to typed series', () async {
      final source = FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      source.push(const BandReading(
        hrv: <int>[44, 45],
        stressSamples: <int>[30, 45],
      ));
      await _pump();

      expect(store.vitals.hrvSamples, <int>[44, 45]);
      expect(store.vitals.stressSamples, <int>[30, 45]);
    });

    test('HealthSnapshot round-trips the new cached fields', () {
      final original = HealthSnapshot(
        hrvSamples: const <int>[40, 42],
        stressSamples: const <int>[10, 20],
        spo2Series: const <int>[97, 96, 98],
        hrvSpot: 55,
        bpSystolic: 118,
        bpDiastolic: 76,
        bpHeartRate: 68,
      );
      final restored = HealthSnapshot.fromJson(original.toJson());
      expect(restored.hrvSamples, original.hrvSamples);
      expect(restored.stressSamples, original.stressSamples);
      expect(restored.spo2Series, <int>[97, 96, 98]);
      expect(restored.hrvSpot, 55);
      expect(restored.bpSystolic, 118);
      expect(restored.bpDiastolic, 76);
      expect(restored.bpHeartRate, 68);
    });

    test('connect-time history reading lands in vitals', () async {
      final source = FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      final day = DayRecord(
        date: DateTime(2026, 11, 24),
        steps: 2252,
        activeMinutes: 21,
        distanceKm: 1.6,
        calories: 900,
      );
      final night = SleepSession(
        start: DateTime(2026, 11, 23, 23),
        end: DateTime(2026, 11, 24, 7),
        totalMinutes: 480,
        deepMinutes: 90,
        remMinutes: 100,
      );

      source.push(BandReading(
        steps: 2252,
        hrBatch: const <int>[75, 81],
        days: <DayRecord>[day],
        sleep: <SleepSession>[night],
      ));
      await _pump();

      expect(store.vitals.steps, 2252);
      expect(store.vitals.hrHistory, <int>[75, 81]);
      expect(store.vitals.days.single.calories, 900);
      expect(store.vitals.lastSleep!.totalMinutes, 480);
    });
  });
}
