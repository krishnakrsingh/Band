// The Vitals selector must follow the band's capability bitmap: only metrics
// the band reports are offered, and the rest are named as hidden.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/features.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

class _FakeSource implements BandSource {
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
}

void main() {
  testWidgets('vitals offers only metrics the band reports', (tester) async {
    final source = _FakeSource();
    final store = AppStore(
      source: source,
    );
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);

    await tester.pumpWidget(CupertinoApp(
      home: AnimatedBuilder(
        animation: store,
        builder: (context, _) => VitalsDetailScreen(store: store),
      ),
    ));
    await tester.pump();

    // Before the band reports anything only the verified core metric shows.
    expect(find.text('Heart rate'), findsWidgets);
    expect(find.text('SpO₂'), findsNothing);
    expect(find.textContaining('Hidden until the band reports support'),
        findsOneWidget);

    final sub = List<int>.filled(14, 0);
    sub[3] = 0x02; // spo2
    sub[13] = 0x10; // stress
    source.push(BandReading(
        capabilities: parseCapabilities(makeH59Packet(cmdSetTimeH59, sub))));
    await tester.pump();
    await tester.pump();

    expect(store.capabilities, isNotNull);
    expect(find.text('SpO₂'), findsOneWidget);
    expect(find.text('Stress'), findsOneWidget);
    expect(find.text('Blood pressure'), findsNothing);
  });
}
