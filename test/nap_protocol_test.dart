// Nap / lunch-sleep protocol (bc 0x3E, ACTION_New_Sleep_Protocol_Lunch = 62)
// — recovered from the vendor AAR's LargeDataHandler.parseDaySleepLunch
// (qring_sdk_1.0.0.60.aar). The band sends bc-0x3E frames together with the
// normal bc-0x27 sleep response; no separate request exists. On-air support on
// the H59 is unverified (phone off adb at write time) — parsers pin the
// vendor byte layout.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';

/// Builds a bc-0x3E lunch body: [totalDay][day records...], each wire record
/// [dayIndex][dayLength][startMin u16 LE][endMin u16 LE][(stageType, min)…]
/// with wire record length = dayLength + 2. [records] entries are
/// [dayIndex, startLo, startHi, endLo, endHi, ...stagePairs].
Uint8List lunchBody(List<List<int>> records) {
  final body = <int>[records.length];
  for (final rec in records) {
    final payload = rec.sublist(1); // start/end/pairs
    body.add(rec[0]); // dayIndex
    body.add(payload.length); // dayLength: wire recLen = 2 + payload = dayLength + 2
    body.addAll(payload);
  }
  return Uint8List.fromList(body);
}

void main() {
  final now = DateTime(2026, 12, 6, 15, 0, 0); // "today" = 2026-12-06
  final midnight = DateTime(2026, 12, 6);

  test('parseSleepLunchBody decodes day records per the vendor layout', () {
    // day 0 (today): nap 13:30–13:50, stages (type 2, 20 min), (type 3, 0)
    final startMin = 13 * 60 + 30;
    final endMin = 13 * 60 + 50;
    final rec = <int>[
      0, // dayIndex
      startMin & 0xFF, (startMin >> 8) & 0xFF,
      endMin & 0xFF, (endMin >> 8) & 0xFF,
      2, 20, // stage pair
      3, 0,
    ];
    final body = lunchBody(<List<int>>[rec]);
    expect(body[0], 1); // totalDay

    final naps = parseSleepLunchBody(body, now: now);
    expect(naps.length, 1);
    final n = naps.single;
    expect(n.dayIndex, 0);
    expect(n.start, midnight.add(const Duration(minutes: 13 * 60 + 30)));
    expect(n.end, midnight.add(const Duration(minutes: 13 * 60 + 50)));
    expect(n.stages.map((s) => (s.type, s.minutes)), [(2, 20), (3, 0)]);
    expect(n.totalMinutes, 20);
  });

  test('parseSleepLunchBody walks multiple day records', () {
    final r0 = <int>[0, 12 * 60 & 0xFF, (12 * 60) >> 8, (12 * 60 + 45) & 0xFF, (12 * 60 + 45) >> 8, 2, 45];
    final r1 = <int>[1, 14 * 60 & 0xFF, (14 * 60) >> 8, 15 * 60 & 0xFF, (15 * 60) >> 8, 2, 30, 4, 30];
    final naps = parseSleepLunchBody(lunchBody(<List<int>>[r0, r1]), now: now);
    expect(naps.length, 2);
    expect(naps[0].dayIndex, 0);
    expect(naps[1].dayIndex, 1);
    expect(naps[1].start, midnight.subtract(const Duration(days: 1)).add(const Duration(hours: 14)));
    expect(naps[1].totalMinutes, 60);
  });

  test('parseSleepLunchBody: totalDay=0 → empty; truncated record is safe', () {
    expect(parseSleepLunchBody(Uint8List.fromList(<int>[0]), now: now), isEmpty);
    expect(parseSleepLunchBody(Uint8List(0), now: now), isEmpty);
    // claims 1 day but the record is cut off — must not throw or invent
    expect(
        parseSleepLunchBody(Uint8List.fromList(<int>[1, 0, 40, 1, 2]), now: now),
        isEmpty);
  });

  testWidgets('Track shows band naps (bc 0x3E) with honest labels',
      (tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    store.vitals.naps = <NapSession>[
      NapSession(
        dayIndex: 0,
        start: today.add(const Duration(hours: 13, minutes: 30)),
        end: today.add(const Duration(hours: 13, minutes: 50)),
        stages: const <NapStage>[NapStage(type: 2, minutes: 20)],
      ),
    ];

    await tester.pumpWidget(CupertinoApp(home: TrackScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    expect(find.textContaining('Nap · today 13:30–13:50'), findsOneWidget);
    expect(find.text('20m'), findsOneWidget);
    expect(find.text('1 nap on the band'), findsOneWidget);
    expect(find.text('Reported by the band'), findsWidgets);
  });

  testWidgets('Track with no naps shows the honest empty state', (tester) async {
    final store = AppStore(source: _FakeSource(), demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);

    await tester.pumpWidget(CupertinoApp(home: TrackScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    expect(find.text('No sleep session recorded'), findsOneWidget);
    expect(find.text('No naps recorded'), findsOneWidget);
  });
}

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
