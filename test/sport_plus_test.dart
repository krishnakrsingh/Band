// Sport-plus workout history (bc 0x41/0x42/0x43/0x44/0x45) — protocol
// recovered from the vendor QRing SDK (qring_sdk_1.0.0.60.aar →
// SportPlusHandle). Tests pin the vendor byte layout; on-air support on the
// H59 is still unverified (phone off adb at write time).
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/features.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

/// Builds a summary record body for one workout (vendor parseSummary layout:
/// [count][recLen][sportType][entryLen,key,value]* ...).
Uint8List summaryBody({
  required int sportType,
  required int start,
  int duration = 0,
  int distance = 0,
  int calories = 0,
  int rateAvg = 0,
  int steps = 0,
}) {
  List<int> tlv(int key, List<int> value) => <int>[2 + value.length, key, ...value];
  List<int> le32(int v) => <int>[v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];
  List<int> le16(int v) => <int>[v & 0xFF, (v >> 8) & 0xFF];
  final entries = <int>[
    ...tlv(1, le32(start)),
    if (duration > 0) ...tlv(2, le32(duration)),
    if (distance > 0) ...tlv(3, le32(distance)),
    if (calories > 0) ...tlv(4, le32(calories)),
    if (rateAvg > 0) ...tlv(7, le16(rateAvg)),
    if (steps > 0) ...tlv(19, le16(steps)),
  ];
  final recLen = 2 + entries.length;
  return Uint8List.fromList(<int>[1, recLen, sportType, ...entries]);
}

void main() {
  test('summary request is bcFrame(0x41, le32(0)) — vendor always sends 0', () {
    final f = buildSportSummaryRequest();
    expect(f[0], 0xBC);
    expect(f[1], 0x41);
    expect(f[2], 4); // len lo
    expect(f[3], 0); // len hi
    expect(f[4] | (f[5] << 8), crc16Modbus(const <int>[0, 0, 0, 0]));
    expect(f.sublist(6), <int>[0, 0, 0, 0]);
  });

  test('detail request is bcFrame(0x43, [sportType, start le32])', () {
    final f = buildSportDetailRequest(7, 0x01020304);
    expect(f[0], 0xBC);
    expect(f[1], 0x43);
    expect(f[2], 5);
    expect(f.sublist(6), <int>[7, 4, 3, 2, 1]); // type + LE start
    expect(f[4] | (f[5] << 8), crc16Modbus(const <int>[7, 4, 3, 2, 1]));
  });

  test('parseSportSummaryBody decodes the vendor record/TLV layout', () {
    final body = summaryBody(
        sportType: 7, start: 1765000000, duration: 1800, distance: 5230, calories: 412, rateAvg: 141, steps: 6100);
    final sessions = parseSportSummaryBody(body);
    expect(sessions.length, 1);
    final s = sessions.single;
    expect(s.sportType, 7);
    expect(s.startTimeUnix, 1765000000);
    expect(s.durationSec, 1800);
    expect(s.distanceM, 5230);
    expect(s.calories, 412);
    expect(s.rateAvg, 141);
    expect(s.steps, 6100);
  });

  test('parseSportSummaryBody handles count=0 and garbage safely', () {
    expect(parseSportSummaryBody(Uint8List.fromList(<int>[0])), isEmpty);
    expect(parseSportSummaryBody(Uint8List(0)), isEmpty);
    // truncated record must not throw or invent a session
    expect(parseSportSummaryBody(Uint8List.fromList(<int>[1, 40, 7])), isEmpty);
  });

  test('layout + details parse per SportPlusHandle.parseRequest/parseDetails', () {
    // layout body: [0][pkgCount le16][x][sampleSec][len,key]*
    // keys 15=lon(4) 16=lat(4) 17=rate_real(1) → recordLength 9
    final layoutBody = Uint8List.fromList(<int>[0, 2, 0, 1, 4, 15, 4, 16, 1, 17]);
    final layout = parseSportLayoutBody(layoutBody);
    expect(layout, isNotNull);
    expect(layout!.packageCount, 2);
    expect(layout.sampleSecond, 1);
    expect(layout.recordLength, 9);
    // "no data" shapes → null (vendor: length==4 or pkgCount==0)
    expect(parseSportLayoutBody(Uint8List.fromList(<int>[0, 0, 0, 0])), isNull);
    expect(parseSportLayoutBody(Uint8List.fromList(<int>[0, 2, 0, 1])), isNull);

    // details body: [pkgId le16][records of 9B each]; pkgId 2 >= pkgCount 2 → done
    final rec = <int>[0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 120];
    final detailsBody = Uint8List.fromList(<int>[2, 0, ...rec, ...rec.map((b) => b == 120 ? 125 : b)]);
    final samples = parseSportDetailsBody(detailsBody, layout);
    expect(samples.length, 2);
    expect(samples.first.packageId, 2);
    expect(samples.first.values[17], 120); // rate_real
    expect(samples.last.values[17], 125);
    expect(samples.first.values[15], 0x44332211); // lon consumed as le32
  });

  test('SportPlusSync collector: summary → per-workout details flow', () async {
    final c = SportPlusSync();
    final sumFut = c.waitSummary(const Duration(seconds: 1));
    c.feed(BcFrame(bcSportSummaryRsp,
        summaryBody(sportType: 7, start: 1765000000, duration: 1800), true));
    final sessions = await sumFut;
    expect(sessions.length, 1);
    expect(c.summaryDone, isTrue);

    final detFut = c.beginDetails();
    c.feed(BcFrame(bcSportLayoutRsp,
        Uint8List.fromList(<int>[0, 1, 0, 1, 1, 17]), true));
    c.feed(BcFrame(bcSportDetailsRsp,
        Uint8List.fromList(<int>[1, 0, 130]), true)); // pkgId 1 >= count 1
    final hr = await detFut.timeout(const Duration(seconds: 1));
    expect(hr, <int>[130]);
  });

  test('SportPlusSync: layout with no data completes details empty', () async {
    final c = SportPlusSync();
    final detFut = c.beginDetails();
    c.feed(BcFrame(bcSportLayoutRsp, Uint8List.fromList(<int>[0, 0, 0, 0]), true));
    final hr = await detFut.timeout(const Duration(seconds: 1));
    expect(hr, isEmpty);
  });

  test('SportPlusSync ignores non-sport bc frames', () {
    final c = SportPlusSync();
    expect(c.feed(BcFrame(0x27, Uint8List(0), true)), isFalse);
    expect(c.summaryDone, isFalse);
  });

  testWidgets('Sport screen lists band workouts after a sport-plus reading',
      (tester) async {
    final fake = _FakeSource();
    final store = AppStore(source: fake, demo: false);
    fake.emitStatus(const BandStatus(BandLinkState.connected));

    await tester.pumpWidget(CupertinoApp(
      home: AnimatedBuilder(
        animation: store,
        builder: (context, _) => SportScreen(store: store),
      ),
    ));
    await tester.binding.setSurfaceSize(const Size(800, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();
    expect(find.text('No workouts on the band'), findsOneWidget);

    fake.emitReading(BandReading(workouts: <SportSession>[
      SportSession(
        sportType: 7,
        startTimeUnix: 1765000000,
        durationSec: 1800,
        distanceM: 5230,
        calories: 412,
        rateAvg: 141,
        steps: 6100,
      ),
    ]));
    await tester.pump();
    expect(find.textContaining('1 workout on the band'), findsOneWidget);
    expect(find.textContaining('Run'), findsWidgets);
    expect(find.textContaining('5.23 km'), findsOneWidget);
    expect(find.textContaining('avg 141 bpm'), findsOneWidget);

    store.dispose();
  });
}

class _FakeSource implements BandSource {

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

  void emitStatus(BandStatus s) => _status.add(s);
  void emitReading(BandReading r) => _readings.add(r);

  @override
  Stream<BandStatus> get status => _status.stream;

  @override
  Stream<BandReading> get readings => _readings.stream;

  @override
  String? get lastSyncDetail => null;

  @override
  String? preferredDeviceId;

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
