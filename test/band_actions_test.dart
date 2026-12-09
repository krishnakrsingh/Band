// Band-side actions: find phone (0x73 type 62), touch gestures (type 40),
// camera realtime (type 38) and the band's camera action frames on cmd 0x02.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/band_taps.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

class _FakeSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  int measureCalls = 0;
  final List<int> measures = <int>[];
  final List<List<int>> sent = <List<int>>[];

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
  Future<void> startLiveHr() async {}
  @override
  Future<void> stopHr() async {}
  @override
  Future<void> sync() async {}
  @override
  Future<bool> sendRaw(List<int> bytes) async {
    sent.add(bytes);
    return true;
  }

  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async {
    measureCalls++;
    measures.add(rtype);
    return const BandReading(heartRate: 72);
  }

  @override
  Future<List<SportSession>> syncSportPlus({
    Duration timeout = const Duration(seconds: 45),
  }) async =>
      const <SportSession>[];
  @override
  Future<void> unbind({List<int>? bandFrame}) async {}
  @override
  void dispose() {
    _status.close();
    _readings.close();
  }

  void push(BandReading reading) => _readings.add(reading);
  void setConnected() => _status.add(const BandStatus(BandLinkState.connected));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('0x73 decode', () {
    test('find-phone request carries its on/off byte', () {
      final on =
          parseDeviceNotify(makeH59Packet(cmdDeviceNotifyH59, <int>[62, 1]))!;
      expect(on.isFindPhone, isTrue);
      expect(on.findPhoneOn, isTrue);
      final off =
          parseDeviceNotify(makeH59Packet(cmdDeviceNotifyH59, <int>[62, 0]))!;
      expect(off.findPhoneOn, isFalse);
    });

    test('touch gesture exposes kind and app state', () {
      final ev = parseDeviceNotify(makeH59Packet(
          cmdDeviceNotifyH59, <int>[40, 1, TouchAppState.camera]))!;
      expect(ev.isTouchGesture, isTrue);
      expect(ev.gestureKind, 1);
      expect(ev.gestureState, TouchAppState.camera);
      expect(ev.isKnown, isTrue);
    });

    test('camera realtime control exposes its action', () {
      final ev =
          parseDeviceNotify(makeH59Packet(cmdDeviceNotifyH59, <int>[38, 0]))!;
      expect(ev.isCameraRealtime, isTrue);
      expect(ev.cameraRealtimeAction, 0);
    });
  });

  group('cmd 0x02 camera events', () {
    test('band actions 1/2/3 are decoded and others are not', () {
      expect(parseCameraNotifyAction(makeH59Packet(2, <int>[1])), 1);
      expect(parseCameraNotifyAction(makeH59Packet(2, <int>[2])), 2);
      expect(parseCameraNotifyAction(makeH59Packet(2, <int>[3])), 3);
      expect(parseCameraNotifyAction(makeH59Packet(5, <int>[2])), isNull);
      expect(parseCameraNotifyAction(makeH59Packet(2)), isNull);
    });

    test('phone-side control frame carries the action byte', () {
      final enter = buildCameraActionPacket(CameraAction.enter);
      expect(enter[0], 0x02);
      expect(enter[1], CameraAction.enter);
    });
  });

  group('store dispatch', () {
    late _FakeSource source;
    late AppStore store;
    late List<String> calls;

    setUp(() {
      source = _FakeSource();
      store = AppStore(
        source: source,
        demo: false,
        tapWindow: const Duration(milliseconds: 60),
      );
      store.setSyncIntervalMinutes(0);
      calls = <String>[];
      const channels = <String>[
        'com.h59.h59/findphone',
        'com.h59.h59/actionbutton',
      ];
      for (final name in channels) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(name), (call) async {
          calls.add('$name:${call.method}');
          return switch (call.method) {
            'quickCall' => 'called',
            'listApps' => const <Map<String, String>>[],
            _ => true,
          };
        });
      }
    });

    tearDown(() {
      store.dispose();
      for (final name in <String>[
        'com.h59.h59/findphone',
        'com.h59.h59/actionbutton',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(name), null);
      }
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    /// Wait for the burst window to close and the action to run.
    Future<void> burst() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await settle();
    }

    test('find phone starts and stops the ringtone', () async {
      source.push(const BandReading(findPhone: true));
      await settle();
      expect(calls, contains('com.h59.h59/findphone:start'));
      source.push(const BandReading(findPhone: false));
      await settle();
      expect(calls, contains('com.h59.h59/findphone:stop'));
    });

    test('camera gesture opens the phone camera app, not an in-app page',
        () async {
      source.setConnected();
      await settle();
      // The press arrives as cmd 0x02 action 1; the 0x73 type-40 frame is the
      // same press mirrored and must not double-count.
      source.push(const BandReading(touchGesture: TouchAppState.camera));
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await burst();
      expect(calls.where((String c) => c.endsWith(':openCamera')).length, 1);
      // No camera handshake is written any more: the system camera app owns
      // preview and shutter, so cmd 0x02 is only decoded from the band.
      expect(source.sent.any((List<int> f) => f[0] == 0x02), isFalse);

      // Shutter/finish frames from the band's old camera mode are ignored.
      final int before = calls.length;
      source.push(const BandReading(cameraAction: CameraAction.takePhoto));
      source.push(const BandReading(cameraAction: CameraAction.finish));
      await settle();
      expect(calls.length, before);
    });

    test('a single camera-action press opens the camera after the burst window',
        () async {
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await burst();
      expect(calls, contains('com.h59.h59/actionbutton:openCamera'));
    });

    test('band camera shutter frames are ignored now', () async {
      source.push(const BandReading(cameraAction: CameraAction.takePhoto));
      await settle();
      expect(calls.where((String c) => c.endsWith(':openCamera')), isEmpty);
    });

    test('manual heart-rate gesture runs one spot measurement', () async {
      source.setConnected();
      await settle();
      source
          .push(const BandReading(touchGesture: TouchAppState.manualHeartRate));
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await burst();
      expect(source.measureCalls, 1);
      expect(source.measures.single, OpenH59Rt.heartRate);
    });

    test('manual heart-rate gesture without the band does not measure',
        () async {
      source
          .push(const BandReading(touchGesture: TouchAppState.manualHeartRate));
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await burst();
      expect(source.measureCalls, 0);
    });

    test('double tap runs the mapped action instead of the band default',
        () async {
      store.setTapAction(TapBurst.double, TapAction.flashlight);
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await burst();
      expect(calls, contains('com.h59.h59/actionbutton:toggleFlashlight'));
      expect(store.toast, 'Double tap → flashlight on');
      // The band default (camera) must not also fire for the burst.
      expect(calls.where((c) => c.endsWith(':open')), isEmpty);
    });

    test('triple tap launches the chosen app', () async {
      store.setTapAction(
        TapBurst.triple,
        const TapAction(TapActionKind.openApp,
            argument: 'com.instagram.android'),
      );
      for (int i = 0; i < 3; i++) {
        source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await burst();
      expect(calls, contains('com.h59.h59/actionbutton:openApp'));
      expect(store.toast, 'Triple tap → opening com.instagram.android');
    });

    test('emergency call action dials the saved number', () async {
      store.setTapAction(
        TapBurst.single,
        const TapAction(TapActionKind.quickCall, argument: '+919999999999'),
      );
      source.push(const BandReading(cameraAction: CameraAction.intoCameraUi));
      await burst();
      expect(calls, contains('com.h59.h59/actionbutton:quickCall'));
      expect(store.toast, 'Single tap → calling +919999999999');
    });

    test('tap window is clamped and replaces the pending boundary', () async {
      expect(store.tapWindowMs, 60); // constructor override used by these tests
      store.setTapWindowMs(300);
      expect(store.tapWindowMs, 400);
      store.setTapWindowMs(5000);
      expect(store.tapWindowMs, 2000);
      expect(store.pendingTapCount, 0);
    });

    test('defaults are band default for one tap and nothing for multi-tap',
        () async {
      expect(store.tapAction(TapBurst.single), TapAction.followBand);
      expect(store.tapAction(TapBurst.double), TapAction.nothing);
      expect(store.tapAction(TapBurst.triple), TapAction.nothing);

      store.setTapAction(TapBurst.double, TapAction.flashlight);
      expect(store.tapAction(TapBurst.double), TapAction.flashlight);
    });
  });
}
