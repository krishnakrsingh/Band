import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:h59/protocol.dart';

/// Build a Uint8List from the exact 16-byte NUS frames quoted in
/// docs/RE_H59_PROTOCOL.md / computed with band.py `make_packet`.
Uint8List frame(int cmd, [List<int> sub = const <int>[]]) =>
    Uint8List.fromList(makeH59Packet(cmd, sub));

Uint8List bytes(List<int> xs) => Uint8List.fromList(xs);

void main() {
  group('CRC and checksum', () {
    test('checksum is sum of first 15 bytes & 0xFF', () {
      expect(openH59Checksum(List<int>.filled(15, 0)), 0);
      expect(openH59Checksum(<int>[1, 2, 3]), 6);
      expect(openH59Checksum(<int>[0xFF, 0x02]), 0x01);
    });

    test('crc16Modbus matches Python crc16_modbus vectors', () {
      // Verified with: python -c "..." against openh59/band.py:82-88.
      expect(crc16Modbus(const <int>[]), 0xFFFF);
      expect(crc16Modbus(<int>[0xFF]), 0x00FF);
      expect(crc16Modbus(<int>[0x00]), 0x40BF);
      expect(crc16Modbus(<int>[0xFF, 0x01]), 0x8081);
    });

    test('BCD helpers', () {
      expect(byteToBcd(26), 0x26);
      expect(byteToBcd(5), 0x05);
      expect(bcdToDec(0x26), 26);
      expect(bcdToDec(0x05), 5);
    });

    test('uint32Le', () {
      expect(h59Hex(uint32Le(0)), '00 00 00 00');
      expect(h59Hex(uint32Le(0x01020304)), '04 03 02 01');
    });
  });

  group('NUS frames', () {
    test('exact command bytes from band.py / docs', () {
      // Start HR: make_packet(105, [1, 1]) -> 69 01 01 ... 6B.
      expect(
        h59Hex(makeH59Packet(cmdRealtimeH59, <int>[
          OpenH59Rt.heartRate,
          1,
        ])),
        '69 01 01 00 00 00 00 00 00 00 00 00 00 00 00 6B',
      );
      // Stop HR: make_packet(106, [1, 0, 0]) -> 6A 01 00 ... 6B.
      expect(
        h59Hex(makeH59Packet(cmdRealtimeStopH59, <int>[1, 0, 0])),
        '6A 01 00 00 00 00 00 00 00 00 00 00 00 00 00 6B',
      );
      // Battery: make_packet(3).
      expect(
        h59Hex(makeH59Packet(cmdBatteryH59)),
        '03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 03',
      );
      // Set time 2026-11-22 12:34:56 (RE_H59_PROTOCOL.md §4).
      expect(
        h59Hex(buildSetTimePacket(DateTime(2026, 11, 22, 12, 34, 56))),
        '01 26 11 22 12 34 56 01 00 00 00 00 00 00 00 F7',
      );
      // HR history with band timestamp 0.
      expect(
        h59Hex(makeH59Packet(cmdHrHistoryH59, uint32Le(0))),
        '15 00 00 00 00 00 00 00 00 00 00 00 00 00 00 15',
      );
      // Stress / HRV day 0 (APPUNTI-TECNICI.md examples 37 00 / 39 00).
      expect(
        h59Hex(buildSlotHistoryPacket(cmdStressHistoryH59, 0)),
        '37 00 00 00 00 00 00 00 00 00 00 00 00 00 00 37',
      );
      expect(
        h59Hex(buildSlotHistoryPacket(cmdHrvHistoryH59, 0)),
        '39 00 00 00 00 00 00 00 00 00 00 00 00 00 00 39',
      );
      // Steps: [day, 0x0f, 0x00, 0x5f, 0x01].
      expect(
        h59Hex(buildStepsPacket(0)),
        '43 00 0F 00 5F 01 00 00 00 00 00 00 00 00 00 B2',
      );
      // Sleep history (cmd 13).
      expect(
        h59Hex(buildSleepHistoryPacket()),
        '0D 00 00 00 00 00 00 00 00 00 00 00 00 00 00 0D',
      );
    });

    test('set hr logging and measure start/stop', () {
      expect(
        h59Hex(makeH59Packet(cmdHrLogH59, <int>[2, 1, 5])),
        '16 02 01 05 00 00 00 00 00 00 00 00 00 00 00 1E',
      );
      expect(
        h59Hex(makeH59Packet(cmdHrLogH59, <int>[2, 2, 5])),
        '16 02 02 05 00 00 00 00 00 00 00 00 00 00 00 1F',
      );
      expect(
        h59Hex(buildStartMeasurePacket(OpenH59Rt.bloodPressure)),
        '69 02 01 00 00 00 00 00 00 00 00 00 00 00 00 6C',
      );
    });

    test('FrameDecoder reassembles split notifications', () {
      final received = <Uint8List>[];
      final decoder = H59FrameDecoder(onFrame: received.add);
      final f = makeH59Packet(cmdBatteryH59, <int>[78, 1]);
      decoder.add(f.sublist(0, 5));
      decoder.add(f.sublist(5, 9));
      decoder.add(f.sublist(9));
      expect(received.length, 1);
      expect(h59Hex(received.single), h59Hex(f));
    });
  });

  group('bc / SPP frames', () {
    test('bcFrame exact bytes', () {
      expect(
        h59Hex(bcFrame(bcSpo2, <int>[0xFF])),
        'BC 2A 01 00 FF 00 FF',
      );
      expect(
        h59Hex(bcFrame(bcSpo2, <int>[0x00])),
        'BC 2A 01 00 BF 40 00',
      );
      expect(
        h59Hex(bcFrame(bcSleep, <int>[0xFF, 0x01])),
        'BC 27 02 00 81 80 FF 01',
      );
      expect(h59Hex(bcFrame(bcInit)), 'BC 30 00 00 FF FF');
    });

    test('bcLoginBody uses UTF-16 with FF FE BOM', () {
      final body = bcLoginBody('AB');
      expect(h59Hex(body), '01 01 00 FF FE 41 00 42 00');
      expect(buildBcLoginFrames('AB').length, 2);
    });

    test('BcFrameDecoder handles fragmentation and leading garbage', () {
      final received = <BcFrame>[];
      final decoder = BcFrameDecoder(onFrame: received.add, verifyCrc: true);
      final f = bcFrame(bcSpo2, <int>[0xFF]);
      decoder.add(<int>[0x00, 0x12]); // junk before the 0xBC magic
      decoder.add(f.sublist(0, 2));
      decoder.add(f.sublist(2, 4));
      decoder.add(f.sublist(4));
      expect(received.length, 1);
      expect(received.single.type, bcSpo2);
      expect(h59Hex(received.single.body), 'FF');
      expect(received.single.crcOk, isTrue);
    });
  });

  group('setup and realtime parsers', () {
    test('capability bitmap from set_time response', () {
      final sub = List<int>.filled(14, 0);
      sub[0] = 1; // temperature = true (b[0] == 1)
      sub[3] = 0x06; // spo2 (2) + blood pressure (4)
      sub[8] = 1; // new sleep protocol (b[8] == 1)
      sub[13] = 0x30; // stress (16) + hrv (32)
      final caps = parseCapabilities(frame(cmdSetTimeH59, sub));
      expect(caps.temperature, isTrue);
      expect(caps.spo2, isTrue);
      expect(caps.bloodPressure, isTrue);
      expect(caps.stress, isTrue);
      expect(caps.hrv, isTrue);
      expect(caps.sleep, isTrue);
    });

    test('battery response', () {
      final b = parseBattery(frame(cmdBatteryH59, <int>[78, 1]));
      expect(b, isNotNull);
      expect(b!.level, 78);
      expect(b.charging, isTrue);
    });

    test('realtime HR / SpO2 / stress and BP frames', () {
      final hr = parseRealtimeSample(
          frame(cmdRealtimeH59, <int>[1, 0, 72, 0, 0]), OpenH59Rt.heartRate);
      expect(hr.accepted, isTrue);
      expect(hr.value, 72);

      final bp = parseRealtimeSample(
          frame(cmdRealtimeH59, <int>[2, 0, 75, 120, 80]),
          OpenH59Rt.bloodPressure);
      expect(bp.accepted, isTrue);
      expect(bp.bp, const BpResult(120, 80, 75));

      final err = parseRealtimeSample(
          frame(cmdRealtimeH59, <int>[3, 9, 0, 0, 0]), OpenH59Rt.spo2);
      expect(err.accepted, isFalse);
      expect(err.error, isTrue);
    });

    test('median matches Python statistics.median + int()', () {
      expect(medianInt(<int>[70, 72, 74]), 72);
      expect(medianInt(<int>[70, 74]), 72); // int(72.5) == 72
      final samples = <RealtimeSample>[
        RealtimeSample(
            rtype: OpenH59Rt.heartRate,
            accepted: true,
            error: false,
            value: 70),
        RealtimeSample(
            rtype: OpenH59Rt.heartRate,
            accepted: true,
            error: false,
            value: 74),
        RealtimeSample(
            rtype: OpenH59Rt.heartRate,
            accepted: true,
            error: false,
            value: 72),
      ];
      expect(summarizeScalarMeasure(samples), 72);
      expect(
        summarizeBpMeasure(<RealtimeSample>[
          RealtimeSample(
              rtype: OpenH59Rt.bloodPressure,
              accepted: true,
              error: false,
              bp: const BpResult(120, 80, 70)),
          RealtimeSample(
              rtype: OpenH59Rt.bloodPressure,
              accepted: true,
              error: false,
              bp: const BpResult(126, 84, 76)),
          RealtimeSample(
              rtype: OpenH59Rt.bloodPressure,
              accepted: true,
              error: false,
              bp: const BpResult(123, 82, 73)),
        ]),
        const BpResult(123, 82, 73),
      );
    });
  });

  group('history parsers', () {
    test('HR history 5-minute curve (cmd 21)', () {
      final packets = <Uint8List>[
        frame(cmdHrHistoryH59, <int>[0, 1]), // size = 1 -> 13 slots
        frame(cmdHrHistoryH59, <int>[
          1,
          0,
          0,
          0,
          0,
          72,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
        ]), // sub=1: raw[0..8] = p[6..14]
        frame(cmdHrHistoryH59, <int>[
          2,
          75,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
        ]), // sub=2: raw[9..] = p[2..14]
      ];
      final base = DateTime(2026, 11, 22);
      final out = parseHrHistory(packets, base);
      expect(out.length, 2);
      expect(out[0].time, base);
      expect(out[0].bpm, 72);
      expect(out[1].time, base.add(const Duration(minutes: 45)));
      expect(out[1].bpm, 75);
      expect(
        parseHrHistory(<Uint8List>[
          frame(cmdHrHistoryH59, <int>[0xFF])
        ], base),
        isEmpty,
      );
    });

    test('stress/HRV slots from APPUNTI-TECNICI.md (45 @ 21:30, HRV 44ms)', () {
      final base = DateTime(2026, 11, 22);
      final packets = <Uint8List>[
        frame(cmdStressHistoryH59, <int>[0, 0, 30]), // header, interval 30
        frame(cmdStressHistoryH59, <int>[
          4,
          0,
          0,
          0,
          0,
          45,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
        ]), // sub=4 -> slot (4-1)*13 + 4 = 43
      ];
      final stress = parseSlotHistory(packets, base);
      expect(stress.length, 1);
      expect(stress.single.slot, 43);
      expect(stress.single.value, 45);
      expect(stress.single.time, DateTime(2026, 11, 22, 21, 30));

      final hrv = parseSlotHistory(<Uint8List>[
        frame(cmdHrvHistoryH59, <int>[0, 0, 30]),
        frame(cmdHrvHistoryH59, <int>[
          4,
          0,
          0,
          0,
          0,
          44,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
        ]),
      ], base);
      expect(hrv.single.value, 44);
      expect(hrv.single.time, stress.single.time);
    });

    test('steps 15-minute record (cmd 67)', () {
      // 2026-11-22 01:00, cal=250, steps=1234, distance=900 m.
      final p = frame(cmdStepsH59, <int>[
        0x26,
        0x11,
        0x22,
        4,
        0,
        0,
        0xFA,
        0x00,
        0xD2,
        0x04,
        0x84,
        0x03,
      ]);
      final out = parseStepsHistory(<Uint8List>[p]);
      expect(out.length, 1);
      expect(out.single.time, DateTime(2026, 11, 22, 1, 0));
      expect(out.single.steps, 1234);
      expect(out.single.calories, 250);
      expect(out.single.distanceMeters, 900);
      expect(
        parseStepsHistory(<Uint8List>[
          frame(cmdStepsH59, <int>[0xFF])
        ]),
        isEmpty,
      );
    });

    test('raw sleep history from cmd 13', () {
      final out = parseSleepHistory(<Uint8List>[
        frame(cmdSleepHistoryH59, <int>[0, 26, 11, 22, 0x3C]),
        frame(cmdSleepHistoryH59, <int>[1, 0x35, 0x47]),
        frame(cmdSleepHistoryH59, <int>[0xFF]),
      ]);
      expect(out.length, 1);
      expect(out.single.date, DateTime(2026, 11, 22));
      expect(out.single.segments, <int>[0x35, 0x47]);
    });
  });

  group('bc history parsers', () {
    test('hourly SpO2 min/max from APPUNTI-TECNICI.md', () {
      const verified = <int>[99, 97, 97, 97, 96, 99, 99, 98, 99, 98];
      final body = <int>[0]; // day byte
      for (var h = 0; h < 24; h++) {
        final hi = h >= 7 && h <= 16 ? verified[h - 7] : 0;
        body.add(hi == 0 ? 0 : hi - 1);
        body.add(hi);
      }
      final out = parseSpo2History(bytes(body), DateTime(2026, 11, 22));
      expect(out.length, 10);
      expect(out.map((s) => s.max).toList(), verified);
      expect(out.first.hour, 7);
      expect(out.first.min, 98);
      expect(out.first.time, DateTime(2026, 11, 22, 7));
    });

    test('staged sleep blob (light 352, deep 90, REM 63, awake 2, 00:41)', () {
      // Verified byte-per-byte against the official app in
      // docs/APPUNTI-TECNICI.md. Durations are single bytes, so the 352 light
      // minutes are stored as two segments (255 + 97); store.py sums stages.
      final blob = bytes(<int>[
        1, // one night
        0,
        0,
        41,
        0,
        36,
        2, // idx=0 (today), start=41min, end=548min -> 507min
        2,
        255,
        2,
        97, // light 352
        3,
        90, // deep 90
        4,
        63, // REM 63
        5,
        2, // awake 2
      ]);
      final base = DateTime(2026, 11, 22);
      final nights = parseSleepBlob(blob, midnight: (day) => base);
      expect(nights.length, 1);
      final t = nights.single.totals();
      expect(t['light'], 352);
      expect(t['deep'], 90);
      expect(t['rem'], 63);
      expect(t['awake'], 2);
      expect(t['total'], 507);
      expect(nights.single.start, base.add(const Duration(minutes: 41)));
    });
  });

  group('models.dart conversions', () {
    test('toDayRecords aggregates 15-minute samples', () {
      final steps = <StepSample>[
        StepSample(DateTime(2026, 11, 22, 8), 5000, 300, 3600),
        StepSample(DateTime(2026, 11, 22, 12), 4000, 200, 2800),
      ];
      final days = toDayRecords(steps);
      expect(days.length, 1);
      expect(days.single.date, DateTime(2026, 11, 22));
      expect(days.single.steps, 9000);
      expect(days.single.distanceKm, 6.4);
    });

    test('toSleepSession maps stages', () {
      final night = SleepDetail(
        DateTime(2026, 11, 22),
        Uint8List(0),
        const <SleepSegment>[
          SleepSegment('light', 352),
          SleepSegment('deep', 90),
          SleepSegment('rem', 63),
        ],
        DateTime(2026, 11, 22, 0, 41),
      );
      final session = toSleepSession(night);
      expect(session.start, DateTime(2026, 11, 22, 0, 41));
      expect(session.totalMinutes, 505);
      expect(session.deepMinutes, 90);
      expect(session.remMinutes, 63);
      expect(session.lightMinutes, 352);
    });
  });

  group('buildAiSummary', () {
    test('6-month summary with 7-day detail and older recap', () {
      final now = DateTime(2026, 11, 22, 12);
      final recent = DateTime(2026, 11, 20);
      final older = DateTime(2026, 10, 1);

      final input = AiSamples.fromProtocol(
        hr: <HrSample>[
          HrSample(recent, 70),
          HrSample(recent, 72),
          HrSample(recent, 74),
          HrSample(older, 80),
        ],
        spo2: <Spo2Hour>[
          Spo2Hour(recent, 9, 96, 98),
          Spo2Hour(recent, 10, 97, 99),
        ],
        stress: <SlotSample>[
          SlotSample(recent, 30, 0),
          SlotSample(recent, 40, 1),
        ],
        hrvMs: <SlotSample>[SlotSample(recent, 50, 0)],
        steps: <StepSample>[
          StepSample(recent, 5000, 300, 3600),
          StepSample(recent, 4000, 200, 2800),
        ],
        bp: <AiBpSample>[
          AiBpSample(recent, 120, 80),
        ],
        sleep: <SleepDetail>[
          SleepDetail(
            recent,
            Uint8List(0),
            const <SleepSegment>[
              SleepSegment('light', 300),
              SleepSegment('deep', 60),
              SleepSegment('rem', 40),
              SleepSegment('awake', 5),
            ],
            recent,
          ),
        ],
        notes: <DateTime, String>{recent: '  corsa   10 km  '},
      );

      final summary = buildAiSummary(input, now: now);
      expect(summary.dayCount, 2);
      expect(summary.recentDays, 1);
      expect(summary.olderDays, 1);
      expect(summary.firstDay, '2026-10-01');
      expect(summary.lastDay, '2026-11-20');

      final p = summary.prompt;
      expect(p, contains('== RIEPILOGO PERIODO =='));
      expect(
        p,
        contains(
            'Intervallo: dal 2026-10-01 al 2026-11-20 — 2 giorni con dati.'),
      );
      // Daily averages are averaged across days: (72 + 80) / 2 = 76.
      expect(
          p, contains('Battito: media 76 bpm (min giornaliero 70, picco 80).'));
      // The store keeps only the hourly max, exactly like Python's AI prompt.
      expect(p, contains('SpO2: media 98.5% (minimo 98%).'));
      expect(p, contains('Pressione: media 120/80 mmHg.'));
      expect(p, contains('Passi: totale 9000, media 9000/giorno.'));

      expect(p, contains('== ULTIMI 7 GIORNI (dettaglio, CSV) =='));
      expect(
        p,
        contains('data,hr_med,hr_min,hr_max,spo2_med,spo2_min,stress_med,'
            'stress_max,hrv_med,passi,kcal,dist_m,sonno_tot_min,sonno_leggero,'
            'sonno_profondo,sonno_rem,sonno_sveglio,pa_sist,pa_diast'),
      );
      expect(
        p,
        contains(
            '2026-11-20,72,70,74,98.5,98,35,40,50,9000,500,6400,405,300,60,40,5,120,80'),
      );
      expect(p, contains('== MESI PRECEDENTI (recap giornaliero, CSV) =='));
      expect(p, contains('2026-10-01,80'));
      expect(p, contains('2026-11-20: corsa 10 km'));
      expect(p, contains('== FINE DATI =='));
      // AI output contract is single-sourced in ai.dart GeminiHealthAi
      // (quick_summary / full_analysis / recommendations, plain text). The
      // hardcoded `_aiHeader` no longer issues a competing Italian + HTML
      // output contract or claims to be a doctor.
      expect(p, isNot(contains('analisi_veloce')));
      expect(p, isNot(contains('consigli_alimentari')));
      expect(p, isNot(contains('FORMATO DELLA RISPOSTA')));
      expect(p, isNot(contains('SEI UN MEDICO')));
      expect(p, isNot(contains('Rispondi in italiano')));
    });

    test('robust 5th/95th percentile with >=12 samples', () {
      // A single sensor glitch (40 bpm) must not define the daily minimum.
      final vals = <int>[
        40,
        60,
        61,
        62,
        63,
        64,
        65,
        66,
        67,
        68,
        69,
        70,
        71,
        72,
      ];
      final input = AiSamples(
        hrBpm: <DateTime, List<int>>{DateTime(2026, 11, 21): vals},
      );
      final p = buildAiSummary(input, now: DateTime(2026, 11, 22)).prompt;
      // PERCENT_RANK >= 0.05 excludes the single lowest sample.
      expect(p, contains('Battito: media'));
      expect(p, isNot(contains('min giornaliero 40')));
    });
  });
}
