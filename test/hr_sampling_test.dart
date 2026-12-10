// HR sampling logic: the band's own interval logger (cmd 0x16/22) is the
// background system — preset intervals on the Heart rate page persist and
// send the verified frame; realtime streaming is tied to the HR page being
// open (start on open, stop on dispose) and never runs just from connecting.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/metric_detail.dart';
import 'package:h59/models.dart';
import 'package:h59/store.dart';

class _FakeSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  int startLiveCalls = 0;
  int stopHrCalls = 0;
  final sentRaw = <List<int>>[];

  void pushConnected() =>
      _status.add(const BandStatus(BandLinkState.connected));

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
  Future<void> startLiveHr() async => startLiveCalls++;
  @override
  Future<void> stopHr() async => stopHrCalls++;
  @override
  Future<void> sync() async {}
  @override
  Future<bool> sendRaw(List<int> bytes) async {
    sentRaw.add(List<int>.from(bytes));
    return true;
  }

  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();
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
}

void main() {
  test('default interval is 10 min; presets clamp and send cmd22 [2,1,N]',
      () async {
    final source = _FakeSource();
    final store = AppStore(source: source)..setSyncIntervalMinutes(0);
    addTearDown(store.dispose);
    expect(store.hrIntervalMin, 10);
    expect(AppStore.hrIntervalPresets, <int>[5, 10, 15, 30, 60]);

    store.setHrIntervalMin(30);
    await Future<void>.delayed(Duration.zero);
    expect(store.hrIntervalMin, 30);
    expect(source.sentRaw, isNotEmpty);
    final frame = source.sentRaw.last;
    // makeH59Packet(0x16, [2,1,30]) -> command byte 0x16 payload [2,1,30].
    expect(frame, containsAllInOrder(<int>[0x16, 2, 1, 30]));
  });

  testWidgets('HR page: live on open, stop on dispose, sampling presets',
      (tester) async {
    final source = _FakeSource();
    final store = AppStore(source: source)..setSyncIntervalMinutes(0);
    addTearDown(store.dispose);
    await tester.binding.setSurfaceSize(const Size(400, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Disconnected: opening the page must not start streaming.
    await tester.pumpWidget(CupertinoApp(
      home: MetricDetailScreen(metricId: 'heartRate', store: store),
    ));
    await tester.pump();
    expect(source.startLiveCalls, 0);

    source.pushConnected();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.connected, isTrue);

    // Reopen while connected -> streaming starts exactly once.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(CupertinoApp(
      home: MetricDetailScreen(metricId: 'heartRate', store: store),
    ));
    await tester.pump();
    expect(source.startLiveCalls, 1);

    // Sampling presets are on the page; picking 30 min applies + persists.
    expect(find.text('BAND SAMPLING'), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    await tester.tap(find.text('30 min'));
    await tester.pump();
    expect(store.hrIntervalMin, 30);

    // Leaving the page stops realtime (but never band logging).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(source.stopHrCalls, greaterThanOrEqualTo(1));
  });
}
