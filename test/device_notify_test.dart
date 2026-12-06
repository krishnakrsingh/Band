// DEVICE_NOTIFY (cmd 0x73 / 115): unsolicited band→phone events, decoded per
// QWatch Pro's da/l.java + e9/c.java. Real frames below are verbatim from the
// 6 Dec on-wrist logcat capture (logcat_dec06b.txt); synthetic ones exercise
// the vendor-mapped types we did not see on air.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:h59/models.dart';
import 'package:h59/ble.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

Uint8List f(List<int> b) => Uint8List.fromList(b);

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

  void pushReading(BandReading r) => _readings.add(r);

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

void main() {
  group('parseDeviceNotify rejects non-notify frames', () {
    test('null for other opcodes and too-short frames', () {
      expect(parseDeviceNotify(f(<int>[105, 1, 0, 72])), isNull);
      expect(parseDeviceNotify(f(<int>[67, 1, 2])), isNull);
      expect(parseDeviceNotify(f(<int>[115])), isNull);
      expect(parseDeviceNotify(f(<int>[])), isNull);
    });
  });

  group('real frames from the 6 Dec on-wrist capture', () {
    test('[115, 1, 0, …] = HR data changed (arrives each logging interval)', () {
      final ev = parseDeviceNotify(f(<int>[
        115, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 116
      ]));
      expect(ev, isNotNull);
      expect(ev!.type, 1);
      expect(ev.isHrDataChanged, isTrue);
      expect(ev.isKnown, isTrue);
    });

    test('[115, 12, 49, 0, …] = battery 49%, not charging', () {
      final ev = parseDeviceNotify(f(<int>[
        115, 12, 49, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 17
      ]));
      expect(ev, isNotNull);
      expect(ev!.isBattery, isTrue);
      expect(ev.batteryLevel, 49);
      expect(ev.isCharging, isFalse);
    });

    test('[115, 44, 0, …] (hour-boundary burst) = unknown type, kept raw', () {
      final ev = parseDeviceNotify(f(<int>[
        115, 44, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 159
      ]));
      expect(ev, isNotNull);
      expect(ev!.type, 44);
      expect(ev.isKnown, isFalse); // not silently dropped, not mislabeled
      expect(ev.raw[0], 115);
    });
  });

  group('vendor-mapped types (synthetic frames, layout per da/l.java)', () {
    test('type 55 = live HR report, frame[2] = bpm', () {
      final ev = parseDeviceNotify(f(<int>[115, 55, 72, 0, 0]));
      expect(ev!.isHrReport, isTrue);
      expect(ev.hrBpm, 72);
    });

    test('type 64 = SpO₂ report, frame[2] = %', () {
      final ev = parseDeviceNotify(f(<int>[115, 64, 97, 0, 0]));
      expect(ev!.isSpo2Report, isTrue);
      expect(ev.spo2Value, 97);
    });

    test('type 49 = band-side HIGH HR alert with bpm', () {
      final ev = parseDeviceNotify(f(<int>[115, 49, 130, 0]));
      expect(ev!.isHrAlertHigh, isTrue);
      expect(ev.isHrAlertLow, isFalse);
      expect(ev.hrAlertBpm, 130);
    });

    test('type 58 = heart warning: sub 1 = low, sub 2 = high, frame[3] = bpm', () {
      final low = parseDeviceNotify(f(<int>[115, 58, 1, 45, 0]));
      expect(low!.isHrAlertLow, isTrue);
      expect(low.hrAlertBpm, 45);
      final high = parseDeviceNotify(f(<int>[115, 58, 2, 140, 0]));
      expect(high!.isHrAlertHigh, isTrue);
      expect(high.hrAlertBpm, 140);
    });

    test('types 50/51 = drink / sedentary reminders fired on the band', () {
      expect(parseDeviceNotify(f(<int>[115, 50, 0]))!.isDrinkReminder, isTrue);
      expect(
          parseDeviceNotify(f(<int>[115, 51, 0]))!.isSedentaryReminder, isTrue);
    });

    test('type 12 charging flag: frame[3] != 0', () {
      final ev = parseDeviceNotify(f(<int>[115, 12, 80, 1]));
      expect(ev!.batteryLevel, 80);
      expect(ev.isCharging, isTrue);
    });
  });

  group('BleBandSource routes 0x73 reports into readings', () {
    test('battery, HR and SpO₂ events become BandReadings; not live HR', () async {
      final s = BleBandSource();
      addTearDown(s.dispose);
      final got = <BandReading>[];
      final sub = s.readings.listen(got.add);
      addTearDown(sub.cancel);

      s.feedFrameForTest(f(<int>[115, 12, 49, 0, 0, 0, 0, 0])); // battery
      s.feedFrameForTest(f(<int>[115, 55, 72, 0, 0, 0, 0, 0])); // HR report
      s.feedFrameForTest(f(<int>[115, 64, 97, 0, 0, 0, 0, 0])); // SpO₂ report
      s.feedFrameForTest(f(<int>[115, 50, 0, 0, 0, 0, 0, 0])); // drink reminder
      await Future<void>.delayed(Duration.zero);

      expect(got.length, 4);
      expect(got[0].battery, 49);
      expect(got[0].charging, isFalse);
      expect(got[1].heartRate, 72);
      expect(got[2].spo2, 97);
      expect(got[3].bandEvent, 'Band reminder: drink water');
      // 0x73 never touches the live-HR lock.
      expect(s.liveHrPhaseForTest, LiveHrPhase.idle);
    });

    test('0x73 alert/reminder frames produce bandEvent readings; type 1 does not',
        () async {
      final s = BleBandSource();
      addTearDown(s.dispose);
      final got = <BandReading>[];
      final sub = s.readings.listen(got.add);
      addTearDown(sub.cancel);

      s.feedFrameForTest(f(<int>[115, 49, 130, 0, 0])); // band high-HR alert
      s.feedFrameForTest(f(<int>[115, 51, 0, 0, 0])); // sedentary reminder
      s.feedFrameForTest(f(<int>[115, 1, 0, 0, 0])); // HR data changed
      s.feedFrameForTest(f(<int>[115, 12, 49, 0, 0])); // battery (typed field)
      await Future<void>.delayed(Duration.zero);

      final events = got.where((r) => r.bandEvent != null).toList();
      expect(events.length, 2);
      expect(events[0].bandEvent, 'Band alert: high heart rate 130 bpm');
      expect(events[1].bandEvent, 'Band reminder: get up and move');
      // battery went through its own field, not bandEvent
      expect(got.any((r) => r.battery == 49 && r.bandEvent == null), isTrue);
      // type 1 produced no reading at all
      expect(got.length, 3);
    });
  });

  group('AppStore surfaces band events', () {
    test('bandEvent becomes toast + lastBandEvent; quiet hours suppress toast',
        () async {
      final fake = FakeSource();
      final store = AppStore(source: fake, demo: false);
      addTearDown(store.dispose);

      fake.pushReading(
          BandReading(bandEvent: 'Band alert: low heart rate 45 bpm'));
      await Future<void>.delayed(Duration.zero);
      expect(store.lastBandEvent, 'Band alert: low heart rate 45 bpm');
      expect(store.toast, 'Band alert: low heart rate 45 bpm');

      store.setQuietHours(true);
      fake.pushReading(BandReading(bandEvent: 'Band reminder: drink water'));
      await Future<void>.delayed(Duration.zero);
      // event still recorded, but the toast is suppressed in quiet hours
      expect(store.lastBandEvent, 'Band reminder: drink water');
      expect(store.toast, 'Band alert: low heart rate 45 bpm');
    });
  });
}
