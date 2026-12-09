import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:h59/ai.dart';
import 'package:h59/data_features.dart';
import 'package:h59/models.dart';

/// Fixed clock so recent-day / older-day splits are deterministic.
final DateTime fixedNow = DateTime(2026, 11, 23, 12, 30);

Vitals buildFixture() {
  final days = <DayRecord>[];
  for (var i = 8; i >= 0; i--) {
    final steps = 7000 + i * 100;
    days.add(DayRecord(
      date: DateTime(2026, 11, 23 - i),
      steps: steps,
      activeMinutes: 60 + i,
      distanceKm: steps * 0.00072,
    ));
  }
  final sleep = <SleepSession>[];
  for (var i = 2; i >= 0; i--) {
    final start = DateTime(2026, 11, 21 - i, 22, 30);
    sleep.add(SleepSession(
      start: start,
      end: start.add(const Duration(minutes: 432)),
      totalMinutes: 432,
      deepMinutes: 82,
      remMinutes: 99,
    ));
  }
  return Vitals(
    heartRate: 72.5,
    steps: 8421,
    battery: 78,
    charging: false,
    lastSyncAt: DateTime(2026, 11, 23, 12, 0),
    hrHistory: const <int>[66, 68, 70, 72, 74],
    days: days,
    sleep: sleep,
    spo2: 98,
    restingHr: 62,
    deviceName: 'Test Band',
    firmware: '1.2.3',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const exporter = HealthExporter();
  const importer = HealthImporter();

  test('samplesFromVitals includes every family the AI prompt claims to send',
      () {
    final vitals = Vitals(
      heartRate: 72,
      days: <DayRecord>[
        DayRecord(
          date: DateTime(2026, 11, 23),
          steps: 8000,
          activeMinutes: 40,
          distanceKm: 5.6,
          calories: 420,
        ),
      ],
      spo2Series: const <int>[97, 96],
      stressSamples: const <int>[22, 31],
      hrvSamples: const <int>[45, 51],
      bpSystolic: 118,
      bpDiastolic: 76,
      sleep: <SleepSession>[
        SleepSession(
          start: DateTime(2026, 11, 22, 23),
          end: DateTime(2026, 11, 23, 7),
          totalMinutes: 480,
          deepMinutes: 90,
          remMinutes: 100,
        ),
      ],
    );
    final samples = AiSummaryBuilder.samplesFromVitals(vitals, now: fixedNow);
    expect(samples.spo2.values.expand((x) => x), isNotEmpty);
    expect(samples.stress.values.expand((x) => x), isNotEmpty);
    expect(samples.hrvMs.values.expand((x) => x), isNotEmpty);
    expect(samples.bp.values.expand((x) => x), isNotEmpty);
    final prompt = AiSummaryBuilder(enabled: true, now: () => fixedNow)
        .buildPrompt(vitals);
    expect(prompt, contains('SpO2'));
    expect(prompt, contains('Stress'));
    expect(prompt, contains('HRV'));
  });

  group('HealthExporter', () {
    test('JSON carries schema, marker and UTC timestamps', () {
      final raw = exporter.exportJson(buildFixture(), now: fixedNow);
      final map = jsonDecode(raw) as Map<String, dynamic>;

      expect(map['schemaVersion'], healthExportSchemaVersion);
      expect(map['kind'], healthExportKind);
      expect((map['exportedAt'] as String).endsWith('Z'), isTrue);
      expect((map['lastSyncAt'] as String).endsWith('Z'), isTrue);
      for (final item in map['days'] as List<dynamic>) {
        expect((item as Map<String, dynamic>)['date'] as String,
            matches(r'^\d{4}-\d{2}-\d{2}T.*Z$'));
      }
      for (final item in map['sleep'] as List<dynamic>) {
        final s = item as Map<String, dynamic>;
        expect(s['start'] as String, matches(r'^\d{4}-\d{2}-\d{2}T.*Z$'));
        expect(s['end'] as String, matches(r'^\d{4}-\d{2}-\d{2}T.*Z$'));
      }
    });

    test('byte exports are UTF-8 encodings of the string exports', () {
      final v = buildFixture();
      expect(utf8.decode(exporter.exportJsonBytes(v, now: fixedNow)),
          exporter.exportJson(v, now: fixedNow));
      expect(utf8.decode(exporter.exportCsvBytes(v, now: fixedNow)),
          exporter.exportCsv(v, now: fixedNow));
    });

    test('CSV has steps, HR and sleep sections with UTC day/sleep stamps', () {
      final csv = exporter.exportCsv(buildFixture(), now: fixedNow);
      expect(csv, contains('# $healthExportKind v$healthExportSchemaVersion'));
      expect(csv, contains('section,a,b,c,d,e,f,g'));
      expect(csv,
          contains(RegExp(r'^steps,\d{4}-\d{2}-\d{2}T.*Z,', multiLine: true)));
      expect(csv, contains('hr,0,66'));
      expect(csv,
          contains(RegExp(r'^sleep,\d{4}-\d{2}-\d{2}T.*Z,', multiLine: true)));
    });

    test('buildExportFilename is stamped and sanitised', () {
      final utc = fixedNow.toUtc();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${utc.year}${two(utc.month)}${two(utc.day)}T'
          '${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
      expect(
        buildExportFilename(extension: 'csv', now: fixedNow),
        'h59-health-$stamp.csv',
      );
      expect(
        buildExportFilename(extension: 'JSON', now: fixedNow),
        endsWith('.json'),
      );
    });
  });

  group('HealthImporter JSON roundtrip', () {
    test('rebuilds every field without warnings', () {
      final v = buildFixture();
      final result = importer.importJson(exporter.exportJson(v, now: fixedNow));
      expect(result, isA<ImportSuccess>());
      final success = result as ImportSuccess;

      expect(success.warnings, isEmpty);
      final r = success.vitals;
      expect(r.heartRate, v.heartRate);
      expect(r.steps, v.steps);
      expect(r.battery, v.battery);
      expect(r.charging, v.charging);
      expect(r.lastSyncAt!.toUtc().millisecondsSinceEpoch,
          v.lastSyncAt!.toUtc().millisecondsSinceEpoch);
      expect(r.hrHistory, v.hrHistory);
      expect(r.spo2, v.spo2);
      expect(r.restingHr, v.restingHr);
      expect(r.deviceName, v.deviceName);
      expect(r.firmware, v.firmware);

      expect(r.days.length, v.days.length);
      for (var i = 0; i < v.days.length; i++) {
        expect(r.days[i].date.toUtc().millisecondsSinceEpoch,
            v.days[i].date.toUtc().millisecondsSinceEpoch);
        expect(r.days[i].steps, v.days[i].steps);
        expect(r.days[i].activeMinutes, v.days[i].activeMinutes);
        expect(r.days[i].distanceKm, v.days[i].distanceKm);
      }
      expect(r.sleep.length, v.sleep.length);
      for (var i = 0; i < v.sleep.length; i++) {
        expect(r.sleep[i].start.toUtc().millisecondsSinceEpoch,
            v.sleep[i].start.toUtc().millisecondsSinceEpoch);
        expect(r.sleep[i].end.toUtc().millisecondsSinceEpoch,
            v.sleep[i].end.toUtc().millisecondsSinceEpoch);
        expect(r.sleep[i].totalMinutes, v.sleep[i].totalMinutes);
        expect(r.sleep[i].deepMinutes, v.sleep[i].deepMinutes);
        expect(r.sleep[i].remMinutes, v.sleep[i].remMinutes);
      }
    });

    test('accepts bytes from exportJsonBytes', () {
      final raw = exporter.exportJsonBytes(buildFixture(), now: fixedNow);
      final result = importer.importBytes(raw);
      expect(result, isA<ImportSuccess>());
      expect((result as ImportSuccess).vitals.days.length, 9);
    });
  });

  group('HealthImporter strict validation', () {
    Map<String, dynamic> decodedFixture() =>
        jsonDecode(exporter.exportJson(buildFixture())) as Map<String, dynamic>;

    test('malformed JSON and wrong version fail', () {
      expect(importer.importJson('not json'), isA<ImportFailure>());
      final wrongVersion = decodedFixture()..['schemaVersion'] = 3;
      expect(
          importer.importJson(jsonEncode(wrongVersion)), isA<ImportFailure>());
      final wrongKind = decodedFixture()..['kind'] = 'something.else';
      expect(importer.importJson(jsonEncode(wrongKind)), isA<ImportFailure>());
      final wrongList = decodedFixture()..['days'] = 'nope';
      expect(importer.importJson(jsonEncode(wrongList)), isA<ImportFailure>());
    });

    test('bad individual records are skipped and warned, never fabricated', () {
      final map = decodedFixture();
      final days = (map['days'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map<String, dynamic>))
          .toList();
      days[1]['steps'] = -5;
      map['days'] = days;
      map['hrHistory'] = <dynamic>[70, 'bad', 0];

      final result = importer.importJson(jsonEncode(map));
      expect(result, isA<ImportSuccess>());
      final success = result as ImportSuccess;
      expect(success.vitals.days.length, 8);
      expect(success.vitals.hrHistory, <int>[70]);
      expect(success.warnings, contains(contains('Skipped day #1')));
      expect(
          success.warnings, contains(contains('Skipped heart-rate sample #1')));
    });

    test('inconsistent sleep stages are skipped', () {
      final map = decodedFixture();
      final sleep = (map['sleep'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map<String, dynamic>))
          .toList();
      sleep[0]['deepMinutes'] = 999;
      map['sleep'] = sleep;
      final result = importer.importJson(jsonEncode(map)) as ImportSuccess;
      expect(result.vitals.sleep.length, 2);
      expect(
          result.warnings, contains(contains('inconsistent stage durations')));
    });
  });

  group('AiSummaryBuilder', () {
    test('blocked until the user opts in', () {
      final builder = AiSummaryBuilder(enabled: false, now: () => fixedNow);
      expect(builder.build(buildFixture()), isA<AiPromptBlocked>());
      expect(() => builder.buildPrompt(buildFixture()), throwsStateError);
    });

    test('builds a 7-day-detail + older-rollup Gemini prompt', () {
      final builder = AiSummaryBuilder(enabled: true, now: () => fixedNow);
      final result = builder.build(buildFixture());
      expect(result, isA<AiPromptReady>());
      final ready = result as AiPromptReady;

      expect(ready.summary.dayCount, 9);
      expect(ready.summary.recentDays, 7);
      expect(ready.summary.olderDays, 2);
      expect(ready.prompt, ready.summary.prompt);
      // AI output contract is single-sourced in ai.dart GeminiHealthAi; the
      // hardcoded `_aiHeader` no longer claims to be a doctor or adds a
      // competing output-format/language contract.
      expect(ready.prompt, isNot(contains('SEI UN MEDICO')));
      expect(ready.prompt, isNot(contains('analisi_veloce')));
      expect(ready.prompt, isNot(contains('FORMATO DELLA RISPOSTA')));
      expect(ready.prompt, isNot(contains('Rispondi in italiano')));
      expect(ready.prompt, contains('== RIEPILOGO PERIODO =='));
      expect(
        ready.prompt,
        contains('== ULTIMI 7 GIORNI (dettaglio, CSV) =='),
      );
      expect(
        ready.prompt,
        contains('data,hr_med,hr_min,hr_max,spo2_med,spo2_min,stress_med,'
            'stress_max,hrv_med,passi,kcal,dist_m,sonno_tot_min,'
            'sonno_leggero,sonno_profondo,sonno_rem,sonno_sveglio,pa_sist,pa_diast'),
      );
      expect(
        ready.prompt,
        contains('== MESI PRECEDENTI (recap giornaliero, CSV) =='),
      );
      expect(
          ready.prompt,
          contains('data,hr_med,hr_min,hr_max,spo2_med,'
              'spo2_min,stress_med,hrv_med,passi,sonno_tot_min'));
      expect(ready.prompt, contains('2026-11-23'));
      // Honest data-quality note; no false "awake not reported" claim
      // (the band does report stage-5 awake; app no longer drops it).
      expect(ready.prompt, contains('not provided'));
      expect(ready.prompt.contains('not reported by this band'), isFalse);
      expect(ready.prompt, contains('== FINE DATI =='));
    });

    test('the prompt is non-empty and safe to hand to GeminiHealthAi', () {
      final prompt = AiSummaryBuilder(enabled: true, now: () => fixedNow)
          .buildPrompt(buildFixture());
      expect(prompt.trim().isNotEmpty, isTrue);
      final wrapped = GeminiHealthAi().buildHealthPrompt(prompt);
      expect(wrapped, contains('--- BEGIN SUMMARY ---'));
      expect(wrapped, contains(prompt));
      expect(wrapped, contains('--- END SUMMARY ---'));
    });
  });

  group('AiReportStore', () {
    HealthReport report(String tag) => HealthReport(
          quickSummary: 'quick-$tag',
          fullAnalysis: 'full-$tag',
          recommendations: <String>['rest', 'walk'],
          generatedAt: DateTime(2026, 11, 20, 9),
        );

    test('latest, history and memory-backed restart survival', () async {
      final storage = MemoryAiReportStorage();
      final store = AiReportStore(storage: storage);
      await store.init();
      expect(store.history, isEmpty);
      expect(store.latest, isNull);

      await store.save(report('one'), savedAt: DateTime(2026, 11, 21, 10));
      await store.save(report('two'), savedAt: DateTime(2026, 11, 22, 10));
      expect(store.history.length, 2);
      expect(store.latest!.report.quickSummary, 'quick-two');
      expect(store.history[1].report.quickSummary, 'quick-one');

      final restarted = AiReportStore(storage: storage);
      await restarted.init();
      expect(restarted.history.length, 2);
      expect(restarted.latest!.report.fullAnalysis, 'full-two');
      expect(
          restarted.latest!.report.recommendations, <String>['rest', 'walk']);

      await restarted.clear();
      expect(restarted.history, isEmpty);
      expect(restarted.latest, isNull);
    });

    test('corrupt blobs and storage failures degrade gracefully', () async {
      final storage = MemoryAiReportStorage();
      await storage.save('{not json');
      final store = AiReportStore(storage: storage);
      await store.init();
      expect(store.history, isEmpty);

      await store.save(report('x'), savedAt: DateTime(2026, 11, 22));
      expect(store.latest!.report.quickSummary, 'quick-x');
    });

    test('SharedPreferences backing survives a second store instance',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = AiReportStore(
        storage: SharedPreferencesAiReportStorage(prefs),
      );
      await store.save(report('prefs'), savedAt: DateTime(2026, 11, 23, 8));

      final prefs2 = await SharedPreferences.getInstance();
      final restarted = AiReportStore(
        storage: SharedPreferencesAiReportStorage(prefs2),
      );
      await restarted.init();
      expect(restarted.history.length, 1);
      expect(restarted.latest!.report.quickSummary, 'quick-prefs');
      expect(restarted.latest!.report.generatedAt, DateTime(2026, 11, 20, 9));
    });
  });
}
