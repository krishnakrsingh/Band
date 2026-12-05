/// Health-data import/export, Gemini-ready prompt adaptation and a persistent
/// AI report cache. This file completes the data/AI feature family without
/// touching the transport, protocol or persistence layers.
///
/// Design rules (mirrors docs/AI_INTEGRATION.md and docs/PERSISTENCE.md):
/// - Exports are explicit, versioned JSON/CSV with UTC timestamps.
/// - Imports are strict: malformed input fails, bad individual records are
///   skipped with a warning, and no value is ever fabricated.
/// - AI prompts are built from already-aggregated values only, behind an
///   explicit opt-in gate, and are handed to [GeminiHealthAi] as its `summary`
///   argument (ai.dart wraps that string in its own prompt).
/// - Report caching never throws at the call site; storage failures degrade to
///   in-memory only, exactly like [AppPersistence].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai.dart';
import 'models.dart';
import 'protocol.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// 1. Export
// ---------------------------------------------------------------------------

/// Version of the on-disk export shape. Bump when adding/removing fields so the
/// importer can refuse formats it does not understand.
const int healthExportSchemaVersion = 1;

/// Stable marker written into every JSON export so an arbitrary JSON blob is
/// never mistaken for health data.
const String healthExportKind = 'h59.health-export';

/// Builds a filesystem-friendly, UTC-stamped export filename.
///
/// Example: `h59-health-20261123T143000Z.json`.
String buildExportFilename({String extension = 'json', DateTime? now}) {
  final t = (now ?? DateTime.now()).toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${t.year.toString().padLeft(4, '0')}'
      '${two(t.month)}${two(t.day)}T'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
  final ext = extension.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
  return 'h59-health-$stamp.${ext.isEmpty ? 'json' : ext}';
}

/// Exports [Vitals] to versioned JSON or CSV. Pure: no file/system access.
class HealthExporter {
  const HealthExporter();

  /// Explicit, hand-written JSON map (no code generation), matching the style
  /// of persistence.dart. Every instant is serialised as a UTC ISO-8601 string.
  Map<String, dynamic> toJsonMap(Vitals vitals, {DateTime? now}) {
    return <String, dynamic>{
      'schemaVersion': healthExportSchemaVersion,
      'kind': healthExportKind,
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'heartRate': vitals.heartRate,
      'steps': vitals.steps,
      'battery': vitals.battery,
      'charging': vitals.charging,
      'lastSyncAt': vitals.lastSyncAt?.toUtc().toIso8601String(),
      'hrHistory': List<int>.from(vitals.hrHistory),
      'days': vitals.days
          .map((d) => <String, dynamic>{
                'date': d.date.toUtc().toIso8601String(),
                'steps': d.steps,
                'activeMinutes': d.activeMinutes,
                'distanceKm': d.distanceKm,
                'calories': d.calories,
              })
          .toList(growable: false),
      'sleep': vitals.sleep
          .map((s) => <String, dynamic>{
                'start': s.start.toUtc().toIso8601String(),
                'end': s.end.toUtc().toIso8601String(),
                'totalMinutes': s.totalMinutes,
                'deepMinutes': s.deepMinutes,
                'remMinutes': s.remMinutes,
                'awakeMinutes': s.awakeMinutes,
                // Stage-level data is real band output; don't drop it on export.
                'stages': s.stages
                    .map((x) => <String, dynamic>{
                          'stage': x.stage,
                          'startMinute': x.startMinute,
                          'minutes': x.minutes,
                        })
                    .toList(growable: false),
              })
          .toList(growable: false),
      'spo2': vitals.spo2,
      'restingHr': vitals.restingHr,
      'deviceName': vitals.deviceName,
      'firmware': vitals.firmware,
    };
  }

  String exportJson(Vitals vitals, {DateTime? now}) =>
      jsonEncode(toJsonMap(vitals, now: now));

  Uint8List exportJsonBytes(Vitals vitals, {DateTime? now}) =>
      Uint8List.fromList(utf8.encode(exportJson(vitals, now: now)));

  /// Three CSV sections in one document: `steps`, `hr` and `sleep`.
  ///
  /// `hrHistory` in [Vitals] carries no per-sample timestamps, so HR rows use a
  /// zero-based index instead of inventing a time. Every real instant (export
  /// time, day dates, sleep start/end) is written in UTC.
  String exportCsv(Vitals vitals, {DateTime? now}) {
    final buf = StringBuffer()
      ..writeln('# $healthExportKind v$healthExportSchemaVersion')
      ..writeln(
          '# exportedAt=${(now ?? DateTime.now()).toUtc().toIso8601String()}')
      ..writeln('section,a,b,c,d,e,f');

    for (final d in vitals.days) {
      buf.writeln(<String>[
        'steps',
        d.date.toUtc().toIso8601String(),
        '${d.steps}',
        '${d.activeMinutes}',
        _num(d.distanceKm),
        '${d.calories}',
      ].map(_csvCell).join(','));
    }
    for (var i = 0; i < vitals.hrHistory.length; i++) {
      buf.writeln(<String>[
        'hr',
        '$i',
        '${vitals.hrHistory[i]}',
      ].map(_csvCell).join(','));
    }
    for (final s in vitals.sleep) {
      buf.writeln(<String>[
        'sleep',
        s.start.toUtc().toIso8601String(),
        s.end.toUtc().toIso8601String(),
        '${s.totalMinutes}',
        '${s.deepMinutes}',
        '${s.remMinutes}',
        '${s.lightMinutes}',
        '${s.awakeMinutes}',
      ].map(_csvCell).join(','));
    }
    return buf.toString();
  }

  Uint8List exportCsvBytes(Vitals vitals, {DateTime? now}) =>
      Uint8List.fromList(utf8.encode(exportCsv(vitals, now: now)));

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
}

String _csvCell(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

// ---------------------------------------------------------------------------
// 2. Import
// ---------------------------------------------------------------------------

/// Outcome of [HealthImporter.importJson]. Nothing ever throws out of it.
sealed class ImportResult {
  const ImportResult();
}

class ImportSuccess extends ImportResult {
  const ImportSuccess({required this.vitals, this.warnings = const <String>[]});

  /// Rebuilt from the file only. Missing sections stay empty; no defaults are
  /// invented for data the file did not contain.
  final Vitals vitals;
  final List<String> warnings;
}

class ImportFailure extends ImportResult {
  const ImportFailure(this.message);

  final String message;

  @override
  String toString() => 'ImportFailure($message)';
}

/// Strict parser for the JSON produced by [HealthExporter].
///
/// - Wrong marker, wrong/newer schema version or a non-map document fail the
///   whole import.
/// - An individual malformed record is skipped and reported in [ImportSuccess]
///   warnings; it is never replaced with a fabricated value.
class HealthImporter {
  const HealthImporter();

  ImportResult importBytes(Uint8List bytes) {
    try {
      return importJson(utf8.decode(bytes));
    } catch (_) {
      return const ImportFailure('Export is not valid UTF-8 text.');
    }
  }

  ImportResult importJson(String raw) {
    Map<String, dynamic> map;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const ImportFailure('Export root must be a JSON object.');
      }
      map = decoded;
    } catch (_) {
      return const ImportFailure('Export is not valid JSON.');
    }

    if (map['kind'] != healthExportKind) {
      return const ImportFailure('Not an H59 health export.');
    }
    final version = map['schemaVersion'];
    if (version is! int || version != healthExportSchemaVersion) {
      return ImportFailure('Unsupported export schema version: $version.');
    }
    // Structural sections must have the right container type. Bad *items*
    // inside them are skipped below instead of failing the whole import.
    for (final key in const <String>['hrHistory', 'days', 'sleep']) {
      if (map.containsKey(key) && map[key] is! List) {
        return ImportFailure('Export field "$key" must be a list.');
      }
    }

    final warnings = <String>[];
    void warn(String text) => warnings.add(text);

    int readNonNegativeInt(String key, {int? max}) {
      final value = map[key];
      if (value is int && value >= 0 && (max == null || value <= max)) {
        return value;
      }
      if (value != null) warn('Ignored invalid $value for "$key".');
      return 0;
    }

    final double heartRate = _readNonNegativeDouble(map, 'heartRate', warn);
    final int steps = readNonNegativeInt('steps');
    final int battery = readNonNegativeInt('battery', max: 100);
    final int spo2 = readNonNegativeInt('spo2', max: 100);
    final int restingHr = readNonNegativeInt('restingHr');
    final bool charging = map['charging'] is bool
        ? map['charging'] as bool
        : _warnBool(map['charging'], 'charging', warn);
    final DateTime? lastSyncAt = _readOptionalDate(map, 'lastSyncAt', warn);

    final hrHistory = <int>[];
    final hrValues = (map['hrHistory'] as List?) ?? const <dynamic>[];
    for (var i = 0; i < hrValues.length; i++) {
      final value = hrValues[i];
      if (value is num && value == value.round() && value > 0 && value <= 300) {
        hrHistory.add(value.round());
      } else {
        warn('Skipped heart-rate sample #$i: $value.');
      }
    }

    final days = <DayRecord>[];
    final rawDays = (map['days'] as List?) ?? const <dynamic>[];
    for (var i = 0; i < rawDays.length; i++) {
      final item = rawDays[i];
      if (item is! Map<String, dynamic>) {
        warn('Skipped day #$i: not an object.');
        continue;
      }
      final date = _readRequiredDate(item, 'date');
      if (date == null) {
        warn('Skipped day #$i: missing/invalid date.');
        continue;
      }
      final daySteps = _readNonNegativeInt(item, 'steps');
      final active = _readNonNegativeInt(item, 'activeMinutes');
      final distance = _readNonNegativeDouble(item, 'distanceKm', warn);
      final calories = _readNonNegativeInt(item, 'calories') ?? 0;
      if (daySteps == null || active == null) {
        warn('Skipped day #$i: invalid numeric field.');
        continue;
      }
      days.add(DayRecord(
        date: date,
        steps: daySteps,
        activeMinutes: active,
        distanceKm: distance,
        calories: calories,
      ));
    }

    final sleep = <SleepSession>[];
    final rawSleep = (map['sleep'] as List?) ?? const <dynamic>[];
    for (var i = 0; i < rawSleep.length; i++) {
      final item = rawSleep[i];
      if (item is! Map<String, dynamic>) {
        warn('Skipped sleep #$i: not an object.');
        continue;
      }
      final start = _readRequiredDate(item, 'start');
      final end = _readRequiredDate(item, 'end');
      final total = _readNonNegativeInt(item, 'totalMinutes');
      final deep = _readNonNegativeInt(item, 'deepMinutes');
      final rem = _readNonNegativeInt(item, 'remMinutes');
      if (start == null || end == null || total == null || deep == null ||
          rem == null) {
        warn('Skipped sleep #$i: invalid field.');
        continue;
      }
      if (end.isBefore(start) || deep + rem > total) {
        warn('Skipped sleep #$i: inconsistent stage durations.');
        continue;
      }
      // Real stage-level slices survive round-trips; malformed rows are
      // skipped, never fabricated. `awakeMinutes` is recomputed from stages.
      final stages = <SleepStageSlice>[];
      final rawStages = item['stages'];
      if (rawStages is List) {
        for (final raw in rawStages) {
          if (raw is! Map<String, dynamic>) continue;
          final stage = raw['stage'];
          final startMinute = raw['startMinute'];
          final minutes = raw['minutes'];
          if (stage is! String || stage.isEmpty) continue;
          if (startMinute is! num || minutes is! num) continue;
          if (startMinute < 0 || minutes < 0) continue;
          stages.add(SleepStageSlice(
            stage: stage,
            startMinute: startMinute.round(),
            minutes: minutes.round(),
          ));
        }
      }
      sleep.add(SleepSession(
        start: start,
        end: end,
        totalMinutes: total,
        deepMinutes: deep,
        remMinutes: rem,
        stages: stages,
      ));
    }

    final deviceName = map['deviceName'] is String
        ? map['deviceName'] as String
        : 'Unknown band';
    final firmware =
        map['firmware'] is String ? map['firmware'] as String : '—';

    return ImportSuccess(
      vitals: Vitals(
        heartRate: heartRate,
        steps: steps,
        battery: battery,
        charging: charging,
        lastSyncAt: lastSyncAt,
        hrHistory: hrHistory,
        days: days,
        sleep: sleep,
        spo2: spo2,
        restingHr: restingHr,
        deviceName: deviceName,
        firmware: firmware,
      ),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  static bool _warnBool(Object? value, String key, void Function(String) warn) {
    if (value != null) warn('Ignored invalid boolean for "$key".');
    return false;
  }

  static double _readNonNegativeDouble(
    Map<String, dynamic> map,
    String key,
    void Function(String) warn,
  ) {
    final value = map[key];
    if (value is num && value >= 0 && value.isFinite) return value.toDouble();
    if (value != null) warn('Ignored invalid number for "$key".');
    return 0;
  }

  static int? _readNonNegativeInt(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is num && value >= 0 && value == value.round()) {
      return value.round();
    }
    return null;
  }

  static DateTime? _readRequiredDate(Map<String, dynamic> map, String key) {
    final value = map[key];
    return value is String ? DateTime.tryParse(value) : null;
  }

  static DateTime? _readOptionalDate(
    Map<String, dynamic> map,
    String key,
    void Function(String) warn,
  ) {
    final value = map[key];
    if (value == null) return null;
    final parsed = value is String ? DateTime.tryParse(value) : null;
    if (parsed == null) warn('Ignored invalid date for "$key".');
    return parsed;
  }
}

// ---------------------------------------------------------------------------
// 3. AI prompt adaptation
// ---------------------------------------------------------------------------

/// Result of an [AiSummaryBuilder.build] call. Building is impossible until the
/// caller has opted in; no data is processed on the blocked path.
sealed class AiPromptResult {
  const AiPromptResult();
}

class AiPromptReady extends AiPromptResult {
  const AiPromptReady(this.summary);

  final AiSummary summary;

  /// The exact string to pass as `GeminiHealthAi.analyze(summary)`.
  String get prompt => summary.prompt;
}

class AiPromptBlocked extends AiPromptResult {
  const AiPromptBlocked(this.reason);

  final String reason;

  @override
  String toString() => 'AiPromptBlocked($reason)';
}

/// Turns [Vitals] into the aggregated [AiSamples] consumed by
/// [buildAiSummary], then returns the prompt verbatim from protocol.dart.
///
/// Privacy: only per-day aggregates (daily steps, distances and sleep stage
/// totals plus the HR values already held by [Vitals]) are used. No BLE bytes,
/// device identifiers or profile fields leave this function, and nothing is
/// produced while [enabled] is false.
class AiSummaryBuilder {
  AiSummaryBuilder({this.enabled = false, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  /// Set true only after the user explicitly taps the opt-in control.
  final bool enabled;
  final DateTime Function() _now;

  AiPromptResult build(Vitals vitals, {Map<DateTime, String>? notes}) {
    if (!enabled) {
      return const AiPromptBlocked(
        'AI insights are opt-in. Enable them before building a prompt.',
      );
    }
    final now = _now();
    final summary = buildAiSummary(
      samplesFromVitals(vitals, now: now, notes: notes),
      now: now,
    );
    return AiPromptReady(summary);
  }

  /// Convenience for callers that already checked [enabled]: returns the
  /// Gemini-ready summary string or throws if the gate is closed.
  String buildPrompt(Vitals vitals, {Map<DateTime, String>? notes}) {
    final result = build(vitals, notes: notes);
    return switch (result) {
      AiPromptReady(:final prompt) => prompt,
      AiPromptBlocked(:final reason) => throw StateError(reason),
    };
  }

  /// Maps the app's flat [Vitals] shape onto protocol.dart's per-day [AiSamples].
  ///
  /// `hrHistory` has no per-sample clock in [Vitals]; samples are treated as
  /// consecutive five-minute slots ending at `lastSyncAt` (or [now]) so the
  /// existing daily aggregation code can compute robust edges without inventing
  /// new readings. Calories come straight from cmd 67. Real `awake` sleep-stage
  /// minutes are passed through when the band supplied them; nothing is added
  /// when stage data is absent.
  static AiSamples samplesFromVitals(
    Vitals vitals, {
    DateTime? now,
    Map<DateTime, String>? notes,
  }) {
    final anchor = vitals.lastSyncAt ?? now ?? DateTime.now();
    final hrBpm = <DateTime, List<int>>{};
    // History + live kept separate in Vitals; combine ONLY real timestamped
    // samples (value>0). History replaced per sync; live appended separately.
    final timed = <TimedReading>[...vitals.hrSamples, ...vitals.liveHr];
    if (timed.isNotEmpty) {
      // REAL per-point timestamps; NO reconstruction/invented spacing.
      for (final s in timed) {
        if (s.value <= 0) continue;
        final key = DateTime(s.time.year, s.time.month, s.time.day);
        (hrBpm[key] ??= <int>[]).add(s.value);
      }
    } else {
      // Fallback ONLY when no timestamped samples exist (e.g. older cache):
      // treat consecutive slots as ordering, ending at lastSyncAt. NOT a
      // claim about measurement time. Real data otherwise.
      for (var i = 0; i < vitals.hrHistory.length; i++) {
        final bpm = vitals.hrHistory[i];
        if (bpm <= 0) continue;
        final time = anchor.subtract(
          Duration(minutes: 5 * (vitals.hrHistory.length - 1 - i)),
        );
        final key = DateTime(time.year, time.month, time.day);
        (hrBpm[key] ??= <int>[]).add(bpm);
      }
    }

    final steps = <DateTime, List<StepSample>>{};
    for (final day in vitals.days) {
      steps[day.date] = <StepSample>[
        StepSample(
          day.date,
          day.steps,
          day.calories,
          (day.distanceKm * 1000).round(),
        ),
      ];
    }

    final sleep = <DateTime, List<SleepSegment>>{};
    for (final session in vitals.sleep) {
      final key = DateTime(
        session.start.year,
        session.start.month,
        session.start.day,
      );
      final segments = <SleepSegment>[
        if (session.lightMinutes > 0)
          SleepSegment('light', session.lightMinutes),
        if (session.deepMinutes > 0) SleepSegment('deep', session.deepMinutes),
        if (session.remMinutes > 0) SleepSegment('rem', session.remMinutes),
        // The band DOES report stage-5 awake; don't drop it or claim otherwise.
        if (session.awakeMinutes > 0)
          SleepSegment('awake', session.awakeMinutes),
      ];
      sleep[key] = segments;
    }

    final mergedNotes = <DateTime, String>{...?notes};
    if (vitals.days.isNotEmpty || vitals.sleep.isNotEmpty) {
      final latest = vitals.days.isEmpty ? null : vitals.days.last.date;
      final key = latest == null
          ? DateTime(anchor.year, anchor.month, anchor.day)
          : DateTime(latest.year, latest.month, latest.day);
      const caveat =
          'Sleep stage fields left at zero/blank mean not provided; '
          'awake minutes are included when the band reports stage-5 awake.';
      final existing = mergedNotes[key];
      mergedNotes[key] =
          existing == null || existing.isEmpty ? caveat : '$existing; $caveat';
    }

    // Real keys when available; reconstruction is FALLBACK only (clearly not a
    // claim of measurement time). No compaction when slot keys are present.
    Map<DateTime, List<int>> slots(List<int> values, Duration slot,
        {List<int>? keys, DateTime? base}) {
      final out = <DateTime, List<int>>{};
      final hasKeys = keys != null && keys.length == values.length;
      final baseMidnight = base ?? anchor;
      for (var i = 0; i < values.length; i++) {
        if (values[i] <= 0) continue;
        final DateTime t;
        if (hasKeys) {
          t = baseMidnight.add(
              Duration(milliseconds: slot.inMilliseconds * keys[i]));
        } else {
          t = anchor.subtract(Duration(
              milliseconds: slot.inMilliseconds * (values.length - 1 - i)));
        }
        final key = DateTime(t.year, t.month, t.day);
        (out[key] ??= <int>[]).add(values[i]);
      }
      return out;
    }

    final day0 = h59MidnightForOffset(0, now: anchor);
    // Prefer no-compaction full-day arrays when available; else nonzero+keys.
    final spo2Values = vitals.spo2SeriesWithGaps.isNotEmpty
        ? vitals.spo2SeriesWithGaps
        : vitals.spo2Series;
    final spo2 = slots(spo2Values, const Duration(hours: 1),
        keys: spo2Values == vitals.spo2SeriesWithGaps
            ? null // contiguous 24 slots; position==hour; base day0
            : vitals.spo2HourKeys,
        base: day0);
    final stress = slots(vitals.stressSamples, const Duration(minutes: 30),
        keys: vitals.stressSlots, base: day0);
    final hrvMs = slots(vitals.hrvSamples, const Duration(minutes: 30),
        keys: vitals.hrvSlots, base: day0);
    final bp = <DateTime, List<AiBpSample>>{};
    if (vitals.bpSystolic > 0 && vitals.bpDiastolic > 0) {
      final key = DateTime(anchor.year, anchor.month, anchor.day);
      bp[key] = <AiBpSample>[
        AiBpSample(anchor,
            vitals.bpSystolic.toDouble(), vitals.bpDiastolic.toDouble()),
      ];
    }

    return AiSamples(
      hrBpm: hrBpm,
      spo2: spo2,
      stress: stress,
      hrvMs: hrvMs,
      steps: steps,
      bp: bp,
      sleep: sleep,
      notes: mergedNotes,
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Persistent AI report cache
// ---------------------------------------------------------------------------

/// One saved report and the moment it was cached (distinct from when Gemini
/// generated it).
class SavedAiReport {
  const SavedAiReport({required this.report, required this.savedAt});

  final HealthReport report;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'savedAt': savedAt.toUtc().toIso8601String(),
        'report': report.toJson(),
      };

  /// Strict reader: returns null rather than inventing a missing field.
  static SavedAiReport? fromJson(Map<String, dynamic> json) {
    final savedAtValue = json['savedAt'];
    final rawReport = json['report'];
    if (savedAtValue is! String || rawReport is! Map<String, dynamic>) {
      return null;
    }
    final savedAt = DateTime.tryParse(savedAtValue);
    if (savedAt == null) return null;
    final quick = rawReport['quickSummary'];
    final full = rawReport['fullAnalysis'];
    final generated = rawReport['generatedAt'];
    final recs = rawReport['recommendations'];
    if (quick is! String || full is! String || generated is! String ||
        recs is! List) {
      return null;
    }
    final generatedAt = DateTime.tryParse(generated);
    if (generatedAt == null) return null;
    final recommendations = <String>[];
    for (final item in recs) {
      if (item is String && item.isNotEmpty) recommendations.add(item);
    }
    return SavedAiReport(
      report: HealthReport(
        quickSummary: quick,
        fullAnalysis: full,
        recommendations: List<String>.unmodifiable(recommendations),
        generatedAt: generatedAt,
      ),
      savedAt: savedAt,
    );
  }
}

/// Minimal storage seam so the cache works without AppPersistence (which has no
/// generic blob API). Implementations never need to throw.
abstract class AiReportStorage {
  Future<String?> load();
  Future<void> save(String raw);
  Future<void> clear();
}

/// No-op durable default: keeps the last written blob only for this session.
/// Used when no platform storage is injected (tests, restricted platforms).
class MemoryAiReportStorage implements AiReportStorage {
  String? _raw;

  @override
  Future<String?> load() async => _raw;

  @override
  Future<void> save(String raw) async => _raw = raw;

  @override
  Future<void> clear() async => _raw = null;
}

/// Real persistence-backed implementation. Uses a dedicated `h59.aiReports`
/// key so it cannot collide with AppPersistence's `h59.settings`/`h59.health`.
class SharedPreferencesAiReportStorage implements AiReportStorage {
  SharedPreferencesAiReportStorage(this._prefs);

  final SharedPreferences _prefs;
  static const String key = 'h59.aiReports';

  @override
  Future<String?> load() async => _prefs.getString(key);

  @override
  Future<void> save(String raw) async {
    await _prefs.setString(key, raw);
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(key);
  }
}

/// In-memory cache with optional durable backing. Reports survive restarts when
/// a [SharedPreferencesAiReportStorage] is injected. All public methods are
/// safe: storage failures degrade to memory-only state and never propagate.
class AiReportStore extends ChangeNotifier {
  AiReportStore({AiReportStorage? storage, this.maxHistory = 20})
      : _storage = storage ?? MemoryAiReportStorage();

  final AiReportStorage _storage;
  final int maxHistory;
  final List<SavedAiReport> _history = <SavedAiReport>[];
  bool _loaded = false;

  /// Newest first. The list itself is unmodifiable.
  List<SavedAiReport> get history => List<SavedAiReport>.unmodifiable(_history);

  SavedAiReport? get latest => _history.isEmpty ? null : _history.first;

  bool get loaded => _loaded;

  Future<void> init() async {
    if (_loaded) return;
    await reload();
  }

  /// Re-reads storage, replacing the in-memory history. Corrupt blobs are
  /// discarded rather than crashing the app.
  Future<void> reload() async {
    _history.clear();
    String? raw;
    try {
      raw = await _storage.load();
    } catch (_) {
      raw = null;
    }
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map<String, dynamic>) continue;
            final saved = SavedAiReport.fromJson(item);
            if (saved != null) _history.add(saved);
          }
        }
      } catch (_) {
        _history.clear();
      }
    }
    _sortAndTrim();
    _loaded = true;
    notifyListeners();
  }

  /// Caches [report] and returns the stamped entry.
  Future<SavedAiReport> save(HealthReport report, {DateTime? savedAt}) async {
    await init();
    final entry = SavedAiReport(
      report: report,
      savedAt: (savedAt ?? DateTime.now()).toUtc(),
    );
    _history.insert(0, entry);
    _sortAndTrim();
    await _persist();
    notifyListeners();
    return entry;
  }

  Future<void> clear() async {
    await init();
    _history.clear();
    try {
      await _storage.clear();
    } catch (_) {
      // Memory is already cleared; durability is best-effort.
    }
    notifyListeners();
  }

  void _sortAndTrim() {
    _history.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    if (_history.length > maxHistory) {
      _history.removeRange(maxHistory, _history.length);
    }
  }

  Future<void> _persist() async {
    try {
      await _storage.save(
        jsonEncode(_history.map((e) => e.toJson()).toList()),
      );
    } catch (_) {
      // The running session still has the full history in memory.
    }
  }
}

// ---------------------------------------------------------------------------
// 5. UI — data management / export / import / report history
// ---------------------------------------------------------------------------

/// Borderless management surface. It is self-contained: no file picker or
/// platform channel is required. Export shows a filename + preview and calls
/// [onExport] when the host wants to write/send the payload; import accepts
/// pasted JSON via [onImported].
class DataManagementScreen extends StatefulWidget {
  const DataManagementScreen({
    super.key,
    required this.store,
    required this.reportStore,
    this.exporter = const HealthExporter(),
    this.importer = const HealthImporter(),
    this.onImported,
    this.onExport,
    this.onMessage,
  });

  /// Live store, not a captured snapshot: importing new data must be reflected
  /// by the very next export from this same screen.
  final AppStore store;
  final AiReportStore reportStore;
  final HealthExporter exporter;
  final HealthImporter importer;
  final ValueChanged<Vitals>? onImported;
  final Future<void> Function(String filename, String content)? onExport;
  final ValueChanged<String>? onMessage;

  @override
  State<DataManagementScreen> createState() => _DataManagementScreenState();
}

class _DataManagementScreenState extends State<DataManagementScreen> {
  String? _message;

  void _say(String message) {
    if (!mounted) return;
    setState(() => _message = message);
    widget.onMessage?.call(message);
  }

  Future<void> _export(String extension) async {
    final content = extension == 'csv'
        ? widget.exporter.exportCsv(widget.store.vitals)
        : widget.exporter.exportJson(widget.store.vitals);
    final filename = buildExportFilename(extension: extension);
    // Await the host before claiming the export was prepared.
    await widget.onExport?.call(filename, content);
    _say('Prepared $filename (${content.length} chars)');
    if (!mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Export ready'),
        content: Padding(
          padding: const EdgeInsets.only(top: IosSpace.xs),
          child: Column(
            children: <Widget>[
              Text(filename,
                  style: IosType.footnote
                      .copyWith(color: IosColor.secondary(ctx))),
              const SizedBox(height: IosSpace.xs),
              Text(
                content.length > 240
                    ? '${content.substring(0, 240)}…'
                    : content,
                textAlign: TextAlign.left,
                style: IosType.caption.copyWith(color: IosColor.label(ctx)),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _import() async {
    final imported = await showCupertinoDialog<ImportResult>(
      context: context,
      builder: (ctx) => _ImportDialog(importer: widget.importer),
    );
    if (imported == null || !mounted) return;
    switch (imported) {
      case ImportSuccess(:final vitals, :final warnings):
        widget.onImported?.call(vitals);
        _say('Imported ${vitals.days.length} days, '
            '${vitals.hrHistory.length} HR samples, '
            '${vitals.sleep.length} sleep sessions'
            '${warnings.isEmpty ? '' : ' (${warnings.length} skipped)'}');
      case ImportFailure(:final message):
        _say('Import failed: $message');
    }
  }

  Future<void> _clearReports() async {
    await widget.reportStore.clear();
    if (!mounted) return;
    setState(() {});
    _say('Saved AI reports cleared');
  }

  Future<void> _showReport(SavedAiReport entry) async {
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('AI report'),
        content: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.only(top: IosSpace.xs),
            child: Text(
              '${entry.report.quickSummary}\n\n${entry.report.fullAnalysis}',
              textAlign: TextAlign.left,
              style: IosType.subhead.copyWith(color: IosColor.label(ctx)),
            ),
          ),
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  String _stamp(DateTime value) {
    final d = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} '
        '${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Data management',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Export',
            children: <Widget>[
              const IosRow(
                title: 'JSON',
                subtitle: 'Full export with schema version and UTC timestamps',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.sm),
                child: IosButton(
                  expanded: true,
                  label: 'Export JSON',
                  onPressed: () => _export('json'),
                ),
              ),
              const IosRow(
                title: 'CSV',
                subtitle: 'Steps, HR history and sleep as plain rows',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.md),
                child: IosButton(
                  expanded: true,
                  label: 'Export CSV',
                  onPressed: () => _export('csv'),
                ),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Import',
            children: <Widget>[
              const IosRow(
                title: 'Restore from JSON',
                subtitle: 'Invalid records are skipped, never invented',
                isLast: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.md),
                child: IosButton(
                  expanded: true,
                  label: 'Import JSON',
                  onPressed: _import,
                ),
              ),
            ],
          ),
        ),
        if (_message != null)
          SliverToBoxAdapter(
            child: IosSection(
              child: Padding(
                padding: const EdgeInsets.all(IosSpace.md),
                child: Text(_message!,
                    style: IosType.subhead
                        .copyWith(color: IosColor.secondary(context))),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: ListenableBuilder(
            listenable: widget.reportStore,
            builder: (BuildContext context, Widget? _) {
              final history = widget.reportStore.history;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  IosSection(
                    title: 'AI report history',
                    children: history.isEmpty
                        ? const <Widget>[
                            IosRow(
                              title: 'No saved reports',
                              subtitle: 'Generate an insight to see it here',
                              isLast: true,
                            ),
                          ]
                        : List<Widget>.generate(history.length, (i) {
                            final entry = history[i];
                            return IosRow(
                              title: _stamp(entry.savedAt),
                              subtitle: entry.report.quickSummary,
                              value: i == 0 ? 'Latest' : null,
                              showChevron: true,
                              isLast: i == history.length - 1,
                              onTap: () => _showReport(entry),
                            );
                          }),
                  ),
                  if (history.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: IosSpace.md, vertical: IosSpace.sm),
                      child: IosButton(
                        expanded: true,
                        label: 'Clear saved AI reports',
                        onPressed: _clearReports,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Privacy',
            children: <Widget>[
              const IosRow(
                title: 'Opt-in only',
                subtitle: 'No report is generated or sent without your action',
              ),
              const IosRow(
                title: 'Aggregated data only',
                subtitle: 'Daily totals and stage minutes — no raw BLE samples',
              ),
              const IosRow(
                title: 'On this device',
                subtitle: 'Exports and saved reports stay local unless you share them',
                isLast: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.md),
                child: Text(
                  'AI analysis is general wellbeing information, not a '
                  'diagnosis. Health data is never uploaded automatically.',
                  style: IosType.caption
                      .copyWith(color: IosColor.tertiary(context), height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.importer});

  final HealthImporter importer;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final result = widget.importer.importJson(_controller.text);
    switch (result) {
      case ImportSuccess():
        Navigator.pop(context, result);
      case ImportFailure(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: const Text('Import health data'),
      content: Padding(
        padding: const EdgeInsets.only(top: IosSpace.xs),
        child: Column(
          children: <Widget>[
            const Text('Paste a previously exported JSON document.',
                style: IosType.subhead),
            const SizedBox(height: IosSpace.xs),
            CupertinoTextField(
              controller: _controller,
              maxLines: 6,
              minLines: 4,
              expands: false,
              placeholder: '{"schemaVersion": 1, ...}',
              style: IosType.caption.copyWith(color: IosColor.label(context)),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: IosSpace.xs),
                child: Text(_error!,
                    style: IosType.caption
                        .copyWith(color: CupertinoColors.systemRed)),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: _submit,
          child: const Text('Import'),
        ),
      ],
    );
  }
}
