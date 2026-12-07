// Band-side actions: find phone (0x73 type 62), touch gestures (type 40),
// camera realtime (type 38) and the camera page events on cmd 0x02.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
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
  void setConnected() =>
      _status.add(const BandStatus(BandLinkState.connected));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('0x73 decode', () {
    test('find-phone request carries its on/off byte', () {
      final on = parseDeviceNotify(makeH59Packet(cmdDeviceNotifyH59, <int>[62, 1]))!;
      expect(on.isFindPhone, isTrue);
      expect(on.findPhoneOn, isTrue);
      final off = parseDeviceNotify(makeH59Packet(cmdDeviceNotifyH59, <int>[62, 0]))!;
      expect(off.findPhoneOn, isFalse);
    });

    test('touch gesture exposes kind and app state', () {
      final ev = parseDeviceNotify(
          makeH59Packet(cmdDeviceNotifyH59, <int>[40, 1, TouchAppState.camera]))!;
      expect(ev.isTouchGesture, isTrue);
      expect(ev.gestureKind, 1);
      expect(ev.gestureState, TouchAppState.camera);
      expect(ev.isKnown, isTrue);
    });

    test('camera realtime control exposes its action', () {
      final ev = parseDeviceNotify(makeH59Packet(cmdDeviceNotifyH59, <int>[38, 0]))!;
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
      store = AppStore(source: source, demo: false);
      store.setSyncIntervalMinutes(0);
      calls = <String>[];
      const channels = <String>[
        'com.h59.h59/findphone',
        'com.h59.h59/camera',
      ];
      for (final name in channels) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(name), (call) async {
          calls.add('$name:${call.method}');
          return true;
        });
      }
    });

    tearDown(() {
      store.dispose();
      for (final name in <String>[
        'com.h59.h59/findphone',
        'com.h59.h59/camera',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(name), null);
      }
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('find phone starts and stops the ringtone', () async {
      source.push(const BandReading(findPhone: true));
      await settle();
      expect(calls, contains('com.h59.h59/findphone:start'));
      source.push(const BandReading(findPhone: false));
      await settle();
      expect(calls, contains('com.h59.h59/findphone:stop'));
    });

    test('camera gesture opens the page and band events shoot and close',
        () async {
      source.setConnected();
      await settle();
      source.push(const BandReading(touchGesture: TouchAppState.camera));
      await settle();
      expect(calls, contains('com.h59.h59/camera:open'));
      // The band is told we entered camera mode (cmd 0x02 action 4).
      expect(source.sent.any((f) => f[0] == 0x02 && f[1] == CameraAction.enter),
          isTrue);

      source.push(const BandReading(cameraAction: CameraAction.takePhoto));
      await settle();
      expect(calls, contains('com.h59.h59/camera:capture'));

      source.push(const BandReading(cameraAction: CameraAction.finish));
      await settle();
      expect(calls, contains('com.h59.h59/camera:finish'));
      // The band is told we left camera mode (cmd 0x02 action 6).
      expect(source.sent.any((f) => f[0] == 0x02 && f[1] == CameraAction.exit),
          isTrue);
    });

    test('take-photo without an open camera does nothing', () async {
      source.push(const BandReading(cameraAction: CameraAction.takePhoto));
      await settle();
      expect(calls.where((c) => c.endsWith(':capture')), isEmpty);
    });

    test('manual heart-rate gesture runs one spot measurement', () async {
      source.setConnected();
      await settle();
      source.push(const BandReading(touchGesture: TouchAppState.manualHeartRate));
      await settle();
      expect(source.measureCalls, 1);
      expect(source.measures.single, OpenH59Rt.heartRate);
    });

    test('manual heart-rate gesture without the band does not measure',
        () async {
      source.push(const BandReading(touchGesture: TouchAppState.manualHeartRate));
      await settle();
      expect(source.measureCalls, 0);
    });
  });
}
