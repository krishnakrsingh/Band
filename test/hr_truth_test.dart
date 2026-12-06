// Heart-rate truth regressions found on the REAL band (H59_BA06, SM S931B,
// capture 2026-12-05 13:51 local, `adb logcat -s flutter:V`).
//
// 1. The cmd 21 UTC-anchor frame (index 1) was decoded as a LIVE heart rate:
//    p[1] == 1 == OpenH59Rt.heartRate and p[2] == 0 (low byte of the echoed
//    day-start timestamp), so the timestamp's second byte was shown as bpm.
//    Real day-start timestamp: 1796428800 -> bytes [0, 84, 19, 107] ->
//    the anchor decoded as "84 bpm".
// 2. HR history spacing was hardcoded to 5 minutes while the band reports the
//    interval it used in the history header (p[3] = 5 in this capture).
// 3. History samples were placed by ARRIVAL order, so one dropped frame
//    shifted every later sample's time.
//
// The 23 cmd 21 frames below are copied verbatim from the real capture. The
// anchor frame (index 1) was swallowed by bug 1 (it never reached the log),
// so it is reconstructed here with the REAL timestamp bytes and placeholder
// sample bytes.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ai.dart';
import 'package:h59/ble.dart';
import 'package:h59/data_features.dart';
import 'package:h59/device_features.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';

Uint8List f(List<int> bytes) => Uint8List.fromList(bytes);

/// Real capture, 2026-12-05 13:51 local. Header + continuations 2..23.
final List<Uint8List> realCmd21Frames = <Uint8List>[
  f(<int>[21, 0, 24, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 50]),
  f(<int>[21, 2, 67, 72, 75, 68, 91, 70, 70, 83, 73, 71, 65, 63, 60, 183]),
  f(<int>[21, 3, 61, 50, 61, 66, 62, 64, 67, 64, 68, 68, 59, 63, 59, 68]),
  f(<int>[21, 4, 62, 61, 62, 61, 59, 61, 59, 60, 60, 60, 61, 61, 63, 47]),
  f(<int>[21, 5, 62, 59, 54, 62, 56, 68, 53, 53, 54, 59, 60, 56, 55, 9]),
  f(<int>[21, 6, 53, 55, 61, 63, 63, 62, 62, 58, 58, 58, 56, 60, 62, 30]),
  f(<int>[21, 7, 55, 64, 65, 63, 60, 59, 55, 55, 50, 59, 53, 56, 56, 10]),
  f(<int>[21, 8, 55, 81, 63, 63, 63, 65, 57, 59, 63, 63, 98, 90, 110, 191]),
  f(<int>[21, 9, 83, 76, 77, 90, 80, 74, 70, 80, 70, 78, 73, 83, 73, 13]),
  f(<int>[21, 10, 81, 74, 68, 67, 64, 71, 56, 72, 74, 67, 74, 80, 63, 174]),
  f(<int>[21, 11, 71, 76, 72, 69, 86, 76, 71, 77, 99, 89, 95, 96, 105, 90]),
  f(<int>[21, 12, 91, 83, 75, 114, 111, 87, 73, 93, 78, 77, 75, 72, 99, 137]),
  f(<int>[21, 13, 90, 106, 98, 91, 71, 88, 80, 105, 107, 100, 82, 93, 80, 201]),
  f(<int>[21, 14, 65, 80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 180]),
  f(<int>[21, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 36]),
  f(<int>[21, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 37]),
  f(<int>[21, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 38]),
  f(<int>[21, 18, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 39]),
  f(<int>[21, 19, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 40]),
  f(<int>[21, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 41]),
  f(<int>[21, 21, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 42]),
  f(<int>[21, 22, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 43]),
  f(<int>[21, 23, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 44]),
];

/// Reconstructed cmd 21 index-1 anchor. p[2..5] are the REAL echoed
/// day-start timestamp bytes (1796428800 = 2026-12-05T00:00:00Z); the nine
/// sample bytes are placeholders because the real frame was swallowed by the
/// live-HR bug before it was logged.
final Uint8List reconstructedAnchor =
    f(<int>[21, 1, 0, 84, 19, 107, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 20));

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

  @override
  Stream<BandStatus> get status => _status.stream;

  @override
  Stream<BandReading> get readings => _readings.stream;

  @override
  String? preferredDeviceId;
  @override
  String? get lastSyncDetail => null;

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

/// Keeps the linter honest about the accidental typo guard above.
BandReading ratingSafe(BandReading reading) => reading;

void main() {
  group('cmd 21 frames are never live heart rate', () {
    test('the UTC-anchor frame is rejected as a realtime sample', () {
      final sample =
          parseRealtimeSample(reconstructedAnchor, OpenH59Rt.heartRate);
      expect(sample.accepted, isFalse);
      expect(sample.value, isNull);
      expect(sample.error, isFalse);
    });

    test('a real cmd 105 frame still decodes as live heart rate', () {
      // Verbatim from the real capture (H59_BA06).
      final live = parseRealtimeSample(
          f(<int>[105, 1, 0, 72, 0, 0, 184, 3, 0, 0, 0, 0, 0, 0, 0, 37]),
          OpenH59Rt.heartRate);
      expect(live.accepted, isTrue);
      expect(live.value, 72);
    });

    test('no cmd 21 frame can produce a bpm value', () {
      for (final frame in <Uint8List>[
        reconstructedAnchor,
        ...realCmd21Frames
      ]) {
        final sample = parseRealtimeSample(frame, OpenH59Rt.heartRate);
        expect(sample.accepted, isFalse);
        expect(sample.value, isNull);
      }
    });
  });

  group('LiveHrSmoother: byte3 wins, median of real RRIs smooths', () {
    test('band byte3 in 30..220 is used directly and resets the window', () {
      final s = LiveHrSmoother();
      expect(s.observe(byte3: 0, rriMs: 800), isNull); // 1 beat < minBeats
      expect(s.observe(byte3: 0, rriMs: 800), isNull); // 2 beats
      expect(s.observe(byte3: 72, rriMs: 800), 72); // byte3 wins
      expect(s.observe(byte3: 0, rriMs: 800), isNull); // window was reset
    });

    test('median of the last 8 real RRIs; one wild beat barely moves it', () {
      final s = LiveHrSmoother();
      expect(s.observe(byte3: 0, rriMs: 800), isNull);
      expect(s.observe(byte3: 0, rriMs: 820), isNull);
      // beats 780/800/820 -> median 800 -> 75 bpm
      expect(s.observe(byte3: 0, rriMs: 780), 75);
      // a wild short beat (400 ms) enters the window but the median of
      // [400,780,800,820] is 790 -> 76 bpm, not a 150 bpm spike
      expect(s.observe(byte3: 0, rriMs: 400), 76);
      // window caps at 8: after many 900 ms beats the median is 900 -> 67
      for (var i = 0; i < 20; i++) {
        s.observe(byte3: 0, rriMs: 900);
      }
      expect(s.observe(byte3: 0, rriMs: 900), 67);
    });

    test('no valid RRI and byte3 == 0 stays searching; reset clears', () {
      final s = LiveHrSmoother();
      expect(s.observe(byte3: 0, rriMs: null), isNull);
      expect(s.observe(byte3: 0, rriMs: 100), isNull); // out of vendor range
      expect(s.observe(byte3: 0, rriMs: 4000), isNull); // out of vendor range
      s.observe(byte3: 0, rriMs: 800);
      s.observe(byte3: 0, rriMs: 800);
      s.reset();
      expect(s.observe(byte3: 0, rriMs: 800), isNull); // warm-up again
    });
  });

  group('cmd 21 history uses the interval the band reported', () {
    final base = DateTime(2026, 12, 5);

    test('the header reports the interval (5 min in the real capture)', () {
      expect(parseHrHistoryInterval(realCmd21Frames), 5);
    });

    test('real samples land on real 5-minute slots', () {
      final samples = parseHrHistory(<Uint8List>[
        reconstructedAnchor,
        ...realCmd21Frames,
      ], base);
      expect(samples, isNotEmpty);
      // First logged sample of the day: slot 9 -> 00:45 (the anchor frame
      // carries the first nine samples of the day).
      expect(samples.first.time, base.add(const Duration(minutes: 45)));
      expect(samples.first.bpm, 67);
      // The last logged sample of the capture: slot 166 -> 13:50, one minute
      // before the 13:51 capture. Nothing invented.
      final last = samples.last;
      expect(last.time, base.add(const Duration(minutes: 830)));
      expect(last.bpm, 80);
      // Every sample sits on the band's 5-minute grid.
      expect(samples.every((s) => s.time.difference(base).inMinutes % 5 == 0),
          isTrue);
    });

    test('a different reported interval moves the time axis', () {
      final tenMinuteHeader = <Uint8List>[
        f(<int>[21, 0, 24, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 50]),
        ...realCmd21Frames.skip(1),
      ];
      expect(parseHrHistoryInterval(tenMinuteHeader), 10);
      final samples = parseHrHistory(tenMinuteHeader, base);
      // Slot 9 at a 10-minute interval -> 01:30, not 00:45.
      expect(samples.first.time, base.add(const Duration(minutes: 90)));
      // One day holds 1440/10 = 144 samples; nothing past the day is mapped.
      expect(samples.length, lessThanOrEqualTo(144));
      expect(samples.every((s) => s.time.difference(base).inMinutes % 10 == 0),
          isTrue);
    });

    test('a dropped continuation frame does not shift later samples', () {
      final withGap = <Uint8List>[
        reconstructedAnchor,
        ...realCmd21Frames.where((fr) => fr[1] != 8),
      ];
      final samples = parseHrHistory(withGap, base);
      // idx 9 keeps its own slot (9 + (9-2)*13 = 100 -> 08:20) even though
      // idx 8 never arrived.
      final at0820 = samples
          .firstWhere((s) => s.time == base.add(const Duration(minutes: 500)));
      expect(at0820.bpm, 83);
    });
  });

  group('store keeps live samples out of the logged history', () {
    test('live HR does not pollute hrHistory and keeps a real timestamp',
        () async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      source.pushReading(const BandReading(hrBatch: <int>[70, 72, 74]));
      await _pump();
      expect(store.vitals.hrHistory, <int>[70, 72, 74]);

      source.pushReading(const BandReading(heartRate: 81));
      await _pump();
      // The live reading is live: it is not appended to the logged history.
      expect(store.vitals.hrHistory, <int>[70, 72, 74]);
      expect(store.vitals.liveHr, hasLength(1));
      expect(store.vitals.liveHr.single.value, 81);
      expect(store.vitals.heartRate, 81);
    });

    test('the band-reported interval is published for read-back', () async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      expect(store.bandHrIntervalMin, isNull);
      source.pushReading(const BandReading(hrIntervalMin: 10));
      await _pump();
      expect(store.bandHrIntervalMin, 10);
    });

    test('the canonical timeline merges history and live samples in order',
        () async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      final now = DateTime.now();
      source.pushReading(BandReading(
        hrSamples: <TimedReading>[
          TimedReading(
              value: 70, time: now.subtract(const Duration(minutes: 10))),
        ],
      ));
      source.pushReading(const BandReading(heartRate: 90));
      await _pump();

      final timeline = store.vitals.hrTimeline;
      expect(timeline.map((e) => e.value).toList(), <int>[70, 90]);
      expect(timeline.first.time.isBefore(timeline.last.time), isTrue);
    });

    test('the sync time follows the history the band actually sent', () async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      expect(store.vitals.lastSyncAt, isNull);
      final before = DateTime.now();
      source.pushReading(const BandReading(hrBatch: <int>[70, 72]));
      await _pump();
      expect(store.vitals.lastSyncAt, isNotNull);
      expect(
          store.vitals.lastSyncAt!
              .isBefore(before.subtract(const Duration(seconds: 1))),
          isFalse);
    });
  });

  group('insights heart-rate range is a real time window', () {
    testWidgets('3h and 24h windows show different real record counts',
        (WidgetTester tester) async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      final now = DateTime.now();
      // 2 samples inside the last hour, 4 older ones (2-6 h ago).
      store.vitals.hrSamples = <TimedReading>[
        TimedReading(value: 60, time: now.subtract(const Duration(hours: 6))),
        TimedReading(value: 61, time: now.subtract(const Duration(hours: 5))),
        TimedReading(value: 62, time: now.subtract(const Duration(hours: 4))),
        TimedReading(value: 63, time: now.subtract(const Duration(hours: 3))),
        TimedReading(
            value: 70, time: now.subtract(const Duration(minutes: 30))),
        TimedReading(
            value: 71, time: now.subtract(const Duration(minutes: 10))),
      ];

      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(CupertinoApp(
        home: InsightsScreen(
          store: store,
          aiConfig: AiConfig(apiKey: '', enabled: false),
          reportStore: AiReportStore(),
        ),
      ));
      await tester.pumpAndSettle();

      // Heart rate is the first metric tab; the range labels are explicit.
      await tester.tap(find.text('Heart'));
      await tester.pumpAndSettle();
      expect(find.text('3h'), findsOneWidget);
      expect(find.text('24h'), findsOneWidget);

      // 3h window -> the two recent samples only.
      await tester.tap(find.text('3h'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('based on'), 300);
      expect(find.textContaining('based on 2 records'), findsOneWidget);

      // 24h window -> every sample.
      await tester.scrollUntilVisible(find.text('24h'), -300);
      await tester.tap(find.text('24h'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('based on'), 300);
      expect(find.textContaining('based on 6 records'), findsOneWidget);
    });
  });

  group('reading-frequency control is honest and readable', () {
    testWidgets('the device screen shows the band-reported interval',
        (WidgetTester tester) async {
      final source = _FakeSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // The app shell rebuilds on every store change; mirror that here.
      await tester.pumpWidget(CupertinoApp(
        home: AnimatedBuilder(
          animation: store,
          builder: (context, _) => DeviceControlScreen(store: store),
        ),
      ));
      await tester.pumpAndSettle();

      // Before any history sync the band has not told us its interval.
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Band reports'), 200,
          scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(find.text('Band sampling interval'), findsWidgets);
      expect(find.text('unknown'), findsOneWidget);

      source.pushReading(const BandReading(hrIntervalMin: 5));
      await tester.pumpAndSettle();
      expect(find.text('5 min'), findsWidgets);
      expect(find.text('unknown'), findsNothing);
    });
  });
}
