// Regression tests for the two data gaps closed in WORK_SPO2_HR.md:
//  1. bc 0x2A carries an hourly SpO2 series (not just one max), and it never
//     contaminates HR history or the spot-measurement value.
//  2. cmd 105 HR frames with byte3 == 0 are an honest "searching" state, not
//     a bpm value. The two realtime frames below are copied verbatim from
//     test/hardware_golden_test.dart (real H59_BA06 captures, 24 Nov 2026).
//
// The SpO2 body is the byte-for-byte verified example from the authoritative
// docs/APPUNTI-TECNICI.md §"Canale ricco bc": hours 07..16 max values. No
// hardware SpO2 capture exists yet — see docs/HARDWARE_GATE.md case 10.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:h59/models.dart';
import 'package:h59/ble.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

Uint8List _bytes(List<int> data) => Uint8List.fromList(data);

class _FakeSource implements BandSource {
  @override
  Future<List<SportSession>> syncSportPlus({
    Duration timeout = const Duration(seconds: 45),
  }) async =>
      const <SportSession>[];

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
  bool get lastSyncHadData => false;

  void pushReading(BandReading reading) => _readings.add(reading);
  void pushStatus(BandStatus status) => _status.add(status);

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
  Future<void> unbind({List<int>? bandFrame}) async {
    preferredDeviceId = null;
  }

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

/// Verified APPUNTI-TECNICI.md hourly SpO2 body: `[day] + 24 (min,max)` pairs.
Uint8List verifiedSpo2Body({bool empty = false}) {
  const verified = <int>[99, 97, 97, 97, 96, 99, 99, 98, 99, 98];
  final body = <int>[0]; // day 0 (today)
  for (var h = 0; h < 24; h++) {
    final hi = empty || h < 7 || h > 16 ? 0 : verified[h - 7];
    body.add(hi == 0 ? 0 : hi - 1);
    body.add(hi);
  }
  return _bytes(body);
}

void main() {
  group('bc 0x2A hourly SpO2 series', () {
    test('a framed bc reply yields ten hourly maxima and the single max', () {
      BcFrame? decoded;
      final decoder = BcFrameDecoder(
        verifyCrc: true,
        onFrame: (frame) => decoded = frame,
      );
      decoder.add(bcFrame(bcSpo2, verifiedSpo2Body()));
      expect(decoded, isNotNull);
      expect(decoded!.type, bcSpo2);

      final reading = spo2ReadingFromBcBody(
        decoded!.body,
        OpenH59Protocol(account: 'h59'),
      );
      expect(reading, isNotNull);
      expect(
          reading!.spo2Series, <int>[99, 97, 97, 97, 96, 99, 99, 98, 99, 98]);
      expect(reading.spo2, 99);
      // SpO2 must never be routed into the HR series.
      expect(reading.hrBatch, isNull);
    });

    test('an all-zero hour map produces no reading at all', () {
      expect(
        spo2ReadingFromBcBody(
          verifiedSpo2Body(empty: true),
          OpenH59Protocol(account: 'h59'),
        ),
        isNull,
      );
    });
  });

  group('store keeps spot SpO2 and the hourly series separate', () {
    test('series reaches Vitals without touching hrHistory', () async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      source.pushReading(const BandReading(spo2Series: <int>[98, 97, 99]));
      await _pump();
      expect(store.vitals.spo2Series, <int>[98, 97, 99]);
      expect(store.vitals.hrHistory, isEmpty);
      expect(store.vitals.spo2, 0); // no invented spot value

      // The spot path is unchanged: a spot result updates only the scalar.
      source.pushReading(const BandReading(spo2: 96));
      await _pump();
      expect(store.vitals.spo2, 96);
      expect(store.vitals.spo2Series, <int>[98, 97, 99]);

      // HR history stays HR history.
      source.pushReading(const BandReading(hrBatch: <int>[75, 81]));
      await _pump();
      expect(store.vitals.hrHistory, <int>[75, 81]);
      expect(store.vitals.spo2Series, <int>[98, 97, 99]);
    });
  });

  group('honest live-HR lock state from real cmd 105 captures', () {
    // Copied verbatim from test/hardware_golden_test.dart.
    // Genuinely searching: byte3 == 0 AND RRI bytes zero (no pulse).
    final notLocked = _bytes(<int>[
      105,
      1,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      106,
    ]);
    // Real 5 Dec capture shape: byte3 == 0 but a valid RRI (952 ms) — the
    // 6 Dec on-wrist capture shows exactly this while worn.
    final rriOnly = _bytes(<int>[
      105,
      1,
      0,
      0,
      0,
      0,
      184,
      3,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      37,
    ]);
    final locked = _bytes(<int>[
      105,
      1,
      0,
      72,
      0,
      0,
      184,
      3,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      37,
    ]);

    test('byte3 == 0 with no valid RRI stays searching; no bpm is invented',
        () {
      final sample = parseRealtimeSample(notLocked, OpenH59Rt.heartRate);
      expect(sample.accepted, isTrue);
      expect(sample.value, isNull);

      final tracker = LiveHrLockTracker();
      expect(tracker.observeHrFrame(hasValue: sample.value != null), isTrue);
      expect(tracker.phase, LiveHrPhase.searching);
      // The band sends these every ~0.5 s: no repeated status churn.
      expect(tracker.observeHrFrame(hasValue: false), isFalse);
      expect(tracker.phase, LiveHrPhase.searching);
    });

    test('byte3 == 0 with a valid band RRI locks via 60000/rri', () {
      final sample = parseRealtimeSample(rriOnly, OpenH59Rt.heartRate);
      expect(sample.accepted, isTrue);
      expect(sample.rriMs, 952);
      expect(sample.value, 63); // derived from the band's own RRI, 6 Dec

      final tracker = LiveHrLockTracker()..observeHrFrame(hasValue: false);
      expect(tracker.observeHrFrame(hasValue: sample.value != null), isTrue);
      expect(tracker.phase, LiveHrPhase.locked);
    });

    test('a real value locks once, and stopping clears the state', () {
      final tracker = LiveHrLockTracker()..observeHrFrame(hasValue: false);
      final sample = parseRealtimeSample(locked, OpenH59Rt.heartRate);
      expect(sample.accepted, isTrue);
      expect(sample.value, 72);

      expect(tracker.observeHrFrame(hasValue: sample.value != null), isTrue);
      expect(tracker.phase, LiveHrPhase.locked);
      expect(tracker.observeHrFrame(hasValue: true), isFalse);
      tracker.reset();
      expect(tracker.phase, LiveHrPhase.idle);
    });
  });

  group('store publishes live-HR state without fake toasts', () {
    test('phase detail is a state, not a toast; ordinary details still are',
        () async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      source.pushStatus(BandStatus(
        BandLinkState.connected,
        'Searching for pulse',
        LiveHrPhase.searching,
      ));
      await _pump();
      expect(store.liveHrPhase, LiveHrPhase.searching);
      expect(store.liveHrStatus, 'Searching for pulse');
      expect(store.toast, isNull);

      source.pushStatus(BandStatus(
        BandLinkState.connected,
        'Live HR locked',
        LiveHrPhase.locked,
      ));
      await _pump();
      expect(store.liveHrPhase, LiveHrPhase.locked);
      expect(store.liveHrStatus, 'Live HR locked');
      expect(store.toast, isNull);

      source.pushStatus(
          const BandStatus(BandLinkState.connected, 'Sync complete'));
      await _pump();
      expect(store.liveHrPhase, LiveHrPhase.idle);
      expect(store.liveHrStatus, 'Live HR not running');
      expect(store.toast, 'Sync complete');
    });
  });
}
