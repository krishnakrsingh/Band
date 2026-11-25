import 'package:flutter_test/flutter_test.dart';

import 'package:h59/health_connect.dart';
import 'package:h59/models.dart';

void main() {
  // Fixed reference time so every window is deterministic and no platform
  // channel is touched.
  final DateTime now = DateTime(2026, 3, 10, 12);

  group('buildHealthConnectRecords (pure mapping)', () {
    test('client record ids are stable so re-export cannot double count', () {
      final vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 8000,
            activeMinutes: 40,
            distanceKm: 5.6,
          ),
        ],
      );
      final first = buildHealthConnectRecords(vitals, now: now);
      final second = buildHealthConnectRecords(vitals, now: now);
      expect(first, isNotEmpty);
      expect(
        first.map((r) => r.toMap()['clientRecordId']).toList(),
        second.map((r) => r.toMap()['clientRecordId']).toList(),
      );
      expect(first.first.toMap()['clientRecordId'], startsWith('h59-'));
    });

    test('empty vitals produce no rows', () {
      expect(buildHealthConnectRecords(Vitals(), now: now), isEmpty);
    });

    test('zero readings are skipped, never written as real data', () {
      final Vitals vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 0,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
        sleep: <SleepSession>[
          SleepSession(
            start: DateTime(2026, 3, 9, 23),
            end: DateTime(2026, 3, 10, 7),
            totalMinutes: 0,
            deepMinutes: 0,
            remMinutes: 0,
          ),
        ],
      );

      expect(buildHealthConnectRecords(vitals, now: now), isEmpty);
    });

    test('steps-only day writes exactly one steps row for the reporting day', () {
      final Vitals vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 8000,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
      );

      final List<HcRecord> rows = buildHealthConnectRecords(vitals, now: now);
      expect(rows, hasLength(1));
      expect(rows.single, isA<HcStepsRecord>());
      expect((rows.single as HcStepsRecord).count, 8000);
      expect(rows.single.start, DateTime(2026, 3, 9));
      expect(rows.single.end, DateTime(2026, 3, 10));
      expect(rows.single.toMap()['count'], 8000);
      expect(rows.single.toMap().containsKey('distanceMeters'), isFalse);
      expect(rows.single.toMap().containsKey('bpm'), isFalse);
    });

    test('distance and active minutes map to their own rows', () {
      final Vitals vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 100,
            activeMinutes: 45,
            distanceKm: 2.5,
          ),
        ],
      );

      final List<HcRecord> rows = buildHealthConnectRecords(vitals, now: now);
      expect(rows.map((HcRecord r) => r.type), <String>[
        'steps',
        'distance',
        'exercise',
      ]);
      final HcDistanceRecord distance = rows[1] as HcDistanceRecord;
      expect(distance.distanceMeters, 2500.0);
      expect(distance.toMap()['distanceMeters'], 2500.0);
      final HcRecord exercise = rows[2];
      expect(exercise.end.difference(exercise.start), const Duration(minutes: 45));
    });

    test('day window is capped at the real sync time', () {
      final DateTime synced = DateTime(2026, 3, 9, 18, 30);
      final Vitals vitals = Vitals(
        lastSyncAt: synced,
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 100,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
      );

      final List<HcRecord> rows = buildHealthConnectRecords(vitals, now: now);
      expect(rows.single.end, synced);
    });

    test('a future reporting day is skipped instead of claiming a window', () {
      final Vitals vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 11),
            steps: 100,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
      );
      expect(buildHealthConnectRecords(vitals, now: now), isEmpty);
    });

    test('duplicate day dates are not summed', () {
      final Vitals vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 100,
            activeMinutes: 0,
            distanceKm: 0,
          ),
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 200,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
      );

      final List<HcRecord> rows = buildHealthConnectRecords(vitals, now: now);
      expect(rows, hasLength(1));
      expect((rows.single as HcStepsRecord).count, 100);
    });

    test('aggregate steps are only used when no day reports steps', () {
      final DateTime synced = DateTime(2026, 3, 9, 18);
      final Vitals withoutDays = Vitals(steps: 5000, lastSyncAt: synced);
      final List<HcRecord> rows =
          buildHealthConnectRecords(withoutDays, now: now);
      expect(rows, hasLength(1));
      expect((rows.single as HcStepsRecord).count, 5000);
      expect(rows.single.start, DateTime(2026, 3, 9));
      expect(rows.single.end, synced);

      final Vitals withDays = Vitals(
        steps: 5000,
        lastSyncAt: synced,
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 100,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
      );
      expect(buildHealthConnectRecords(withDays, now: now), hasLength(1));
      expect(
        (buildHealthConnectRecords(withDays, now: now).single as HcStepsRecord)
            .count,
        100,
      );
    });

    test('heart rate needs both a value and a real timestamp', () {
      expect(
        buildHealthConnectRecords(Vitals(heartRate: 72), now: now),
        isEmpty,
      );
      expect(
        buildHealthConnectRecords(Vitals(heartRate: 0), now: now),
        isEmpty,
      );

      final DateTime synced = DateTime(2026, 3, 9, 18);
      final List<HcRecord> rows = buildHealthConnectRecords(
        Vitals(heartRate: 72.4, lastSyncAt: synced),
        now: now,
      );
      expect(rows, hasLength(1));
      final HcHeartRateRecord hr = rows.single as HcHeartRateRecord;
      expect(hr.bpm, 72);
      expect(hr.end, synced);
      expect(hr.start, synced.subtract(const Duration(seconds: 1)));
      expect(hr.toMap()['bpm'], 72);
    });

    test('hrHistory is never written because it has no timestamps', () {
      final List<HcRecord> rows = buildHealthConnectRecords(
        Vitals(hrHistory: <int>[60, 61, 62]),
        now: now,
      );
      expect(rows, isEmpty);
    });

    test('sleep stages are laid out from reported minutes only', () {
      final DateTime start = DateTime(2026, 3, 9, 23);
      final DateTime end = start.add(const Duration(minutes: 400));
      final Vitals vitals = Vitals(
        sleep: <SleepSession>[
          SleepSession(
            start: start,
            end: end,
            totalMinutes: 400,
            deepMinutes: 80,
            remMinutes: 90,
          ),
        ],
      );

      final List<HcRecord> rows = buildHealthConnectRecords(vitals, now: now);
      expect(rows, hasLength(1));
      final HcSleepRecord sleep = rows.single as HcSleepRecord;
      expect(sleep.start, start);
      expect(sleep.end, end);
      expect(sleep.stages.map((HcSleepStage s) => s.stage), <String>[
        'deep',
        'rem',
        'light',
      ]);
      expect(sleep.stages[0].start, start);
      expect(sleep.stages[0].end, start.add(const Duration(minutes: 80)));
      expect(sleep.stages[1].start, start.add(const Duration(minutes: 80)));
      expect(sleep.stages[1].end, start.add(const Duration(minutes: 170)));
      expect(sleep.stages[2].end, end);
      final Map<String, Object?> map = sleep.toMap();
      final List<dynamic> stages = map['stages']! as List<dynamic>;
      expect(stages, hasLength(3));
      expect(
        (stages.first as Map<Object?, Object?>)['stage'],
        'deep',
      );
    });

    test('sleep with no deep/rem reports a single light stage', () {
      final DateTime start = DateTime(2026, 3, 9, 23);
      final List<HcRecord> rows = buildHealthConnectRecords(
        Vitals(
          sleep: <SleepSession>[
            SleepSession(
              start: start,
              end: start.add(const Duration(minutes: 300)),
              totalMinutes: 300,
              deepMinutes: 0,
              remMinutes: 0,
            ),
          ],
        ),
        now: now,
      );
      final HcSleepRecord sleep = rows.single as HcSleepRecord;
      expect(sleep.stages, hasLength(1));
      expect(sleep.stages.single.stage, 'light');
      expect(sleep.stages.single.end, start.add(const Duration(minutes: 300)));
    });

    test('inverted or empty sleep intervals are skipped', () {
      final DateTime start = DateTime(2026, 3, 9, 23);
      final Vitals vitals = Vitals(
        sleep: <SleepSession>[
          SleepSession(
            start: start,
            end: start.subtract(const Duration(minutes: 10)),
            totalMinutes: 100,
            deepMinutes: 20,
            remMinutes: 20,
          ),
        ],
      );
      expect(buildHealthConnectRecords(vitals, now: now), isEmpty);
    });

    test('channel maps carry offset seconds and no fabricated zeros', () {
      final Vitals vitals = Vitals(
        days: <DayRecord>[
          DayRecord(
            date: DateTime(2026, 3, 9),
            steps: 10,
            activeMinutes: 0,
            distanceKm: 0,
          ),
        ],
      );
      final Map<String, Object?> map =
          buildHealthConnectRecords(vitals, now: now).single.toMap();
      expect(map['type'], 'steps');
      expect(map.containsKey('startMs'), isTrue);
      expect(map.containsKey('endMs'), isTrue);
      expect(map.containsKey('startOffsetSeconds'), isTrue);
      expect(map.containsKey('endOffsetSeconds'), isTrue);
      expect(map.containsKey('bpm'), isFalse);
      expect(map.containsKey('distanceMeters'), isFalse);
    });
  });
}
