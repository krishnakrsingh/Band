// Call answer/reject from the band: cmd 0x11 PHONE_NOTIFY (vendor AAR
// BeanFactory: cmd 17 -> PhoneNotifyRsp, action byte; isReject()==1;
// Mmi: 3=answer, 4=reject, 5=end active) and 0x73 touch-gesture type 6
// (DeviceNotifyRsp.TOUCH_GESTURE_STATE_ANSWER_CALL). On-air observation of a
// real band button press is still pending; wire format is pinned here.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/call_control.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

Uint8List f(List<int> b) => Uint8List.fromList(b);

void main() {
  group('parsePhoneNotifyAction / phoneCallAction', () {
    test('cmd 0x11 action byte decodes; other cmds return null', () {
      expect(parsePhoneNotifyAction(f(<int>[17, 1, 0])), 1);
      expect(parsePhoneNotifyAction(f(<int>[17, 3])), 3);
      expect(parsePhoneNotifyAction(f(<int>[17])), isNull); // too short
      expect(parsePhoneNotifyAction(f(<int>[115, 1])), isNull); // 0x73
      expect(parsePhoneNotifyAction(f(<int>[0])), isNull);
    });

    test('action mapping: 1/4 reject, 3 answer, 5 endActive, rest unknown', () {
      expect(phoneCallAction(1), PhoneCallAction.reject); // vendor isReject
      expect(phoneCallAction(4), PhoneCallAction.reject); // Mmi REJECT_CALL
      expect(phoneCallAction(3), PhoneCallAction.answer); // Mmi ANSWER_CALL
      expect(phoneCallAction(5), PhoneCallAction.endActive);
      expect(phoneCallAction(0), PhoneCallAction.unknown);
      expect(phoneCallAction(200), PhoneCallAction.unknown);
    });
  });

  group('0x73 type 6 is the answer-call gesture', () {
    test('isAnswerCallGesture + isKnown', () {
      final ev = parseDeviceNotify(f(<int>[115, 6, 0, 0]));
      expect(ev!.isAnswerCallGesture, isTrue);
      expect(ev.isKnown, isTrue);
      expect(parseDeviceNotify(f(<int>[115, 7, 0]))!.isAnswerCallGesture,
          isFalse);
    });
  });

  group('BleBandSource routes call events into readings', () {
    test('cmd 0x11 action 1 -> reject; action 3 -> answer; 0x73 type 6 -> answer',
        () async {
      final s = BleBandSource();
      addTearDown(s.dispose);
      final got = <BandReading>[];
      final sub = s.readings.listen(got.add);
      addTearDown(sub.cancel);

      s.feedFrameForTest(f(<int>[17, 1, 0, 0]));
      s.feedFrameForTest(f(<int>[17, 3, 0, 0]));
      s.feedFrameForTest(f(<int>[115, 6, 0, 0, 0, 0, 0, 0]));
      await Future<void>.delayed(Duration.zero);

      final actions = got
          .where((r) => r.callAction != null)
          .map((r) => r.callAction!)
          .toList();
      expect(actions,
          [PhoneCallAction.reject, PhoneCallAction.answer, PhoneCallAction.answer]);
    });
  });

  group('AppStore acts on band call actions honestly', () {
    test('reject action calls api.reject and toasts the real result', () async {
      final fake = _FakeSource();
      final calls = _FakeCallControl(rejectResult: true);
      final store =
          AppStore(source: fake, demo: false, callControl: calls);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      fake.pushReading(
          BandReading(callAction: PhoneCallAction.reject));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls.rejectCount, 1);
      expect(calls.answerCount, 0);
      expect(store.toast, 'Band button: rejected/ended the call');
    });

    test('answer action with no permission toasts the honest failure',
        () async {
      final fake = _FakeSource();
      final calls = _FakeCallControl(answerResult: false);
      final store =
          AppStore(source: fake, demo: false, callControl: calls);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      fake.pushReading(BandReading(callAction: PhoneCallAction.answer));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls.answerCount, 1);
      expect(store.toast,
          contains('answer failed'));
    });

    test('unknown action is reported, not acted on', () async {
      final fake = _FakeSource();
      final calls = _FakeCallControl();
      final store =
          AppStore(source: fake, demo: false, callControl: calls);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      fake.pushReading(BandReading(callAction: PhoneCallAction.unknown));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls.answerCount, 0);
      expect(calls.rejectCount, 0);
      expect(store.toast, contains('unknown call action'));
    });
  });
}

class _FakeCallControl implements CallControlApi {
  _FakeCallControl({this.answerResult = false, this.rejectResult = false});
  final bool answerResult;
  final bool rejectResult;
  int answerCount = 0;
  int rejectCount = 0;

  @override
  Future<bool> hasPermission() async => answerResult && rejectResult;

  @override
  Future<int> callState() async => 0;

  @override
  Future<bool> answer() async {
    answerCount++;
    return answerResult;
  }

  @override
  Future<bool> reject() async {
    rejectCount++;
    return rejectResult;
  }

  @override
  Future<bool> openAppSettings() async => true;
}

class _FakeSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();

  void pushReading(BandReading r) => _readings.add(r);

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
