// Golden vectors captured from the real band (H59_BA06) on 24 Nov 2026 via
// `adb logcat` while the app was connected. These are the actual bytes the
// hardware sent — not synthetic fixtures — so they must keep parsing.
//
// Reference: docs/REALNESS.md, captured on-air frames, and OpenH59 band.py.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:h59/protocol.dart';

Uint8List f(List<int> bytes) => Uint8List.fromList(bytes);

void main() {
  group('real H59 hardware captures', () {
    test('cmd 67 steps history decodes to 2252 steps for the day', () {
      final frames = <Uint8List>[
        f(<int>[67, 38, 17, 36, 4, 0, 8, 84, 0, 29, 0, 20, 0, 0, 0, 47]),
        f(<int>[67, 38, 17, 36, 28, 1, 8, 229, 0, 83, 0, 55, 0, 0, 0, 50]),
        f(<int>[67, 38, 17, 36, 32, 2, 8, 174, 2, 212, 0, 163, 0, 0, 0, 239]),
        f(<int>[67, 38, 17, 36, 36, 3, 8, 90, 5, 163, 1, 70, 1, 0, 0, 23]),
        f(<int>[67, 38, 17, 36, 40, 4, 8, 54, 10, 106, 3, 113, 2, 0, 0, 242]),
        f(<int>[67, 38, 17, 36, 44, 5, 8, 22, 5, 191, 1, 55, 1, 0, 0, 234]),
        f(<int>[67, 38, 17, 36, 48, 6, 8, 168, 1, 149, 0, 102, 0, 0, 0, 128]),
        f(<int>[67, 38, 17, 36, 52, 7, 8, 128, 0, 39, 0, 30, 0, 0, 0, 166]),
      ];
      final samples = parseStepsHistory(frames);
      expect(samples, hasLength(8));
      expect(samples.fold<int>(0, (a, s) => a + s.steps), 2252);
      expect(samples.first.time.year, 2026);
      expect(samples.first.time.month, 11);
      expect(samples.first.time.day, 24);
    });

    test('cmd 67 0xF0/0xFF no-data marker is ignored', () {
      final samples = parseStepsHistory(<Uint8List>[
        f(<int>[67, 240, 8, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 60]),
      ]);
      expect(samples, isEmpty);
    });

    test('cmd 21 heart-rate history decodes real bpm values', () {
      final frames = <Uint8List>[
        f(<int>[21, 1, 128, 211, 4, 107, 0, 0, 0, 0, 0, 0, 75, 0, 0, 35]),
        f(<int>[21, 2, 0, 0, 0, 81, 0, 0, 0, 0, 0, 86, 0, 0, 0, 190]),
        f(<int>[21, 3, 0, 0, 64, 0, 0, 0, 0, 0, 51, 0, 0, 0, 0, 139]),
        f(<int>[21, 4, 0, 64, 0, 0, 0, 0, 0, 69, 0, 0, 0, 0, 0, 158]),
        f(<int>[21, 5, 62, 0, 0, 0, 0, 0, 65, 0, 0, 0, 0, 0, 57, 210]),
      ];
      final samples = parseHrHistory(frames, DateTime(2026, 11, 24));
      final bpm = samples.map((s) => s.bpm).toList();
      expect(bpm, containsAll(<int>[75, 81, 86, 64, 69, 62, 65, 51, 57]));
      expect(bpm.every((v) => v > 20 && v < 220), isTrue);
    });

    test('cmd 55 stress and cmd 57 HRV slot history decode', () {
      final stress = parseSlotHistory(<Uint8List>[
        f(<int>[55, 0, 5, 30, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 90]),
        f(<int>[55, 1, 0, 0, 25, 39, 44, 34, 43, 43, 34, 33, 31, 38, 35, 199]),
        f(<int>[55, 2, 36, 39, 65, 34, 44, 36, 21, 45, 32, 31, 64, 42, 47, 81]),
        f(<int>[55, 3, 40, 39, 49, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 186]),
      ], DateTime(2026, 11, 24));
      expect(
          stress.map((s) => s.value).toList(),
          containsAll(<int>[
            25,
            39,
            44,
            34,
            43,
            33,
            31,
            38,
            35,
            36,
            65,
            21,
            45,
            32,
            64,
            42,
            47,
            40,
            49
          ]));

      final hrv = parseSlotHistory(<Uint8List>[
        f(<int>[57, 0, 5, 30, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 92]),
        f(<int>[57, 1, 0, 0, 0, 47, 0, 31, 0, 47, 0, 37, 0, 39, 0, 3]),
        f(<int>[57, 2, 43, 0, 42, 0, 47, 0, 49, 0, 49, 0, 41, 0, 50, 124]),
        f(<int>[57, 3, 0, 33, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 93]),
      ], DateTime(2026, 11, 24));
      expect(hrv.map((s) => s.value).toList(),
          containsAll(<int>[47, 31, 37, 39, 43, 42, 49, 41, 50, 33]));
    });

    test('steps history aggregates into a DayRecord with distance', () {
      final days = toDayRecords(parseStepsHistory(<Uint8List>[
        f(<int>[67, 38, 17, 36, 40, 4, 8, 54, 10, 106, 3, 113, 2, 0, 0, 242]),
      ]));
      expect(days, hasLength(1));
      expect(days.single.steps, 874);
      expect(days.single.distanceKm, closeTo(0.625, 0.001));
    });

    test('live realtime frames: byte3 when valid, else the band RRI', () {
      // Real capture bytes (unchanged hardware truth): byte3 == 0 but the
      // RRI field p[6..7] = 184 | 3<<8 = 952 ms, which is inside the vendor
      // parseHrRri validity range (200 < rri < 3000). 6 Dec on-wrist captures
      // show byte3 == 0 while a valid RRI streams, so the live value falls
      // back to 60000 / 952 = 63 bpm — derived from the band's own
      // measurement, not invented.
      final rriFrame = parseRealtimeSample(
          f(<int>[105, 1, 0, 0, 0, 0, 184, 3, 0, 0, 0, 0, 0, 0, 0, 37]), 1);
      expect(rriFrame.accepted, isTrue);
      expect(rriFrame.rriMs, 952);
      expect(rriFrame.value, 63); // 60000 / 952 rounded

      // Same frame shape with a locked pulse in byte3: byte3 wins.
      final reading = parseRealtimeSample(
          f(<int>[105, 1, 0, 72, 0, 0, 184, 3, 0, 0, 0, 0, 0, 0, 0, 37]), 1);
      expect(reading.accepted, isTrue);
      expect(reading.value, 72);

      // Genuinely searching: byte3 == 0 AND no valid RRI -> no value.
      final searching = parseRealtimeSample(
          f(<int>[105, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 106]), 1);
      expect(searching.accepted, isTrue);
      expect(searching.rriMs, isNull);
      expect(searching.value, isNull);

      // Out-of-range RRI (too fast/slow) is not a measurement either.
      final badRri = parseRealtimeSample(
          f(<int>[105, 1, 0, 0, 0, 0, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0]), 1);
      expect(badRri.value, isNull);
    });
  });
}
