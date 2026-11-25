import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'models.dart';

/// Typed reasons a Health Connect export can fail. No failure is reported as
/// success: `written` is only ever the count acknowledged by the native side.
enum HealthConnectFailure {
  pluginMissing,
  unavailable,
  updateNeeded,
  permissionDenied,
  noActivity,
  busy,
  invalidData,
  writeFailed,
  unknown,
}

/// A typed error from the Health Connect bridge.
class HealthConnectException implements Exception {
  const HealthConnectException(this.reason, this.message);

  final HealthConnectFailure reason;
  final String message;

  @override
  String toString() => 'HealthConnectException(${reason.name}: $message)';
}

/// Outcome of a successful [HealthConnectApi.writeVitals] call.
class HealthConnectWriteResult {
  const HealthConnectWriteResult({
    required this.written,
    required this.requested,
  });

  /// Records actually acknowledged by Health Connect.
  final int written;

  /// Rows handed to the native side after pure-mapping validation.
  final int requested;

  bool get isEmpty => written == 0;

  @override
  String toString() =>
      'HealthConnectWriteResult(written: $written, requested: $requested)';
}

// ---------------------------------------------------------------------------
// Pure mapping layer — no Flutter / platform-channel calls below this line.
// ---------------------------------------------------------------------------

/// One sleep stage, carried as a relative minute offset by [HcSleepRecord].
class HcSleepStage {
  const HcSleepStage(this.start, this.end, this.stage);

  final DateTime start;
  final DateTime end;

  /// One of `deep`, `light`, `rem`. AWAKE is never invented by the band data.
  final String stage;

  Map<String, Object?> toMap() => <String, Object?>{
        'startMs': start.millisecondsSinceEpoch,
        'endMs': end.millisecondsSinceEpoch,
        'stage': stage,
      };
}

/// Platform-neutral representation of one row to be written to Health Connect.
///
/// [toMap] is the exact MethodChannel wire shape parsed by
/// `HealthConnectPlugin.kt`; keeping it here makes the whole mapping testable
/// without a platform channel or an Android device.
abstract class HcRecord {
  const HcRecord({
    required this.start,
    required this.end,
    required this.startOffsetSeconds,
    required this.endOffsetSeconds,
  });

  final DateTime start;
  final DateTime end;
  final int startOffsetSeconds;
  final int endOffsetSeconds;

  String get type;

  /// Stable identity derived only from real record fields. Repeating an export
  /// of the same reading updates the same Health Connect row instead of
  /// creating a duplicate.
  String get clientRecordId =>
      'h59-$type-${start.millisecondsSinceEpoch}-${end.millisecondsSinceEpoch}';

  Map<String, Object?> toMap() => <String, Object?>{
        'type': type,
        'clientRecordId': clientRecordId,
        'startMs': start.millisecondsSinceEpoch,
        'endMs': end.millisecondsSinceEpoch,
        'startOffsetSeconds': startOffsetSeconds,
        'endOffsetSeconds': endOffsetSeconds,
      };
}

class HcStepsRecord extends HcRecord {
  const HcStepsRecord({
    required super.start,
    required super.end,
    required super.startOffsetSeconds,
    required super.endOffsetSeconds,
    required this.count,
  });

  final int count;

  @override
  String get type => 'steps';

  @override
  Map<String, Object?> toMap() => <String, Object?>{
        ...super.toMap(),
        'count': count,
      };
}

class HcDistanceRecord extends HcRecord {
  const HcDistanceRecord({
    required super.start,
    required super.end,
    required super.startOffsetSeconds,
    required super.endOffsetSeconds,
    required this.distanceMeters,
  });

  final double distanceMeters;

  @override
  String get type => 'distance';

  @override
  Map<String, Object?> toMap() => <String, Object?>{
        ...super.toMap(),
        'distanceMeters': distanceMeters,
      };
}

/// Daily active-minute total. The interval is the band's reporting window,
/// *not* an invented workout start/end (the band sends no in-day timing).
class HcExerciseRecord extends HcRecord {
  const HcExerciseRecord({
    required super.start,
    required super.end,
    required super.startOffsetSeconds,
    required super.endOffsetSeconds,
  });

  @override
  String get type => 'exercise';
}

/// One instantaneous heart-rate sample wrapped in the minimum valid interval.
class HcHeartRateRecord extends HcRecord {
  const HcHeartRateRecord({
    required super.start,
    required super.end,
    required super.startOffsetSeconds,
    required super.endOffsetSeconds,
    required this.bpm,
  });

  final int bpm;

  @override
  String get type => 'heartRate';

  @override
  Map<String, Object?> toMap() => <String, Object?>{
        ...super.toMap(),
        'bpm': bpm,
      };
}

class HcSleepRecord extends HcRecord {
  const HcSleepRecord({
    required super.start,
    required super.end,
    required super.startOffsetSeconds,
    required super.endOffsetSeconds,
    required this.stages,
  });

  final List<HcSleepStage> stages;

  @override
  String get type => 'sleep';

  @override
  Map<String, Object?> toMap() => <String, Object?>{
        ...super.toMap(),
        'stages': stages.map((HcSleepStage s) => s.toMap()).toList(),
      };
}

DateTime _midnight(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime _windowEnd(DateTime dayStart, DateTime? lastSyncAt, DateTime now) {
  final DateTime nextMidnight = dayStart.add(const Duration(days: 1));
  final DateTime cap;
  if (lastSyncAt != null &&
      lastSyncAt.isAfter(dayStart) &&
      lastSyncAt.isBefore(nextMidnight)) {
    cap = lastSyncAt;
  } else {
    cap = now;
  }
  // A reporting day that has not started yet has no real window at all.
  if (!cap.isAfter(dayStart)) return dayStart;
  if (cap.isBefore(nextMidnight)) return cap;
  return nextMidnight;
}

void _addSleepStage(
  List<HcSleepStage> stages,
  int minutes,
  String stage,
  DateTime start,
  DateTime cursor,
  DateTime end,
) {
  if (minutes <= 0) return;
  final DateTime candidate = cursor.add(Duration(minutes: minutes));
  final DateTime limited = candidate.isAfter(end) ? end : candidate;
  if (limited.isAfter(start) && limited.isAfter(cursor)) {
    stages.add(HcSleepStage(cursor, limited, stage));
  }
}

/// Pure `Vitals -> Health Connect rows` mapping.
///
/// Rules (mirroring the app's honest-data contract):
///  * `0` / missing means "no reading" -> the row is skipped, never filled in.
///  * `hrHistory` is deliberately not written: it has no per-sample timestamps.
///  * Daily totals use the band's reporting day as their validity window and
///    are capped at [lastSyncAt] (or [now]) so no future interval is claimed.
///  * Sleep stages are laid out in the order deep -> rem -> light from the
///    reported minutes; no AWAKE stage is invented.
///  * [now] is injectable so this function is fully deterministic in tests.
List<HcRecord> buildHealthConnectRecords(
  Vitals vitals, {
  DateTime? now,
}) {
  final DateTime reference = now ?? DateTime.now();
  final DateTime? anchor = vitals.lastSyncAt;
  final List<HcRecord> records = <HcRecord>[];

  // Per-day records are authoritative for steps/distance/active minutes.
  // Duplicate dates are dropped rather than summed (ambiguous provenance).
  final Set<DateTime> seenDays = <DateTime>{};
  for (final DayRecord day in vitals.days) {
    final DateTime dayStart = _midnight(day.date);
    if (!seenDays.add(dayStart)) continue;
    final DateTime end = _windowEnd(dayStart, anchor, reference);
    if (!end.isAfter(dayStart)) continue;
    final int startOffset = dayStart.timeZoneOffset.inSeconds;
    final int endOffset = end.timeZoneOffset.inSeconds;

    if (day.steps > 0) {
      records.add(HcStepsRecord(
        start: dayStart,
        end: end,
        startOffsetSeconds: startOffset,
        endOffsetSeconds: endOffset,
        count: day.steps,
      ));
    }
    if (day.distanceKm > 0) {
      records.add(HcDistanceRecord(
        start: dayStart,
        end: end,
        startOffsetSeconds: startOffset,
        endOffsetSeconds: endOffset,
        distanceMeters: day.distanceKm * 1000.0,
      ));
    }
    if (day.activeMinutes > 0) {
      final int availableMinutes = end.difference(dayStart).inMinutes;
      final int minutes = day.activeMinutes > availableMinutes
          ? availableMinutes
          : day.activeMinutes;
      if (minutes > 0) {
        records.add(HcExerciseRecord(
          start: dayStart,
          end: dayStart.add(Duration(minutes: minutes)),
          startOffsetSeconds: startOffset,
          endOffsetSeconds: endOffset,
        ));
      }
    }
  }

  // Only fall back to the aggregate step counter when no day carries steps.
  if (vitals.steps > 0 &&
      !records.any((HcRecord r) => r is HcStepsRecord) &&
      anchor != null) {
    final DateTime dayStart = _midnight(anchor);
    final DateTime end = _windowEnd(dayStart, anchor, reference);
    if (end.isAfter(dayStart)) {
      records.add(HcStepsRecord(
        start: dayStart,
        end: end,
        startOffsetSeconds: dayStart.timeZoneOffset.inSeconds,
        endOffsetSeconds: end.timeZoneOffset.inSeconds,
        count: vitals.steps,
      ));
    }
  }

  // A spot HR is only timestampable when the app recorded a sync time.
  final double bpmValue = vitals.heartRate;
  if (bpmValue.isFinite && bpmValue > 0 && anchor != null) {
    final DateTime at = anchor.isAfter(reference) ? reference : anchor;
    final DateTime start = at.subtract(const Duration(seconds: 1));
    records.add(HcHeartRateRecord(
      start: start,
      end: at,
      startOffsetSeconds: at.timeZoneOffset.inSeconds,
      endOffsetSeconds: at.timeZoneOffset.inSeconds,
      bpm: bpmValue.round(),
    ));
  }

  for (final SleepSession session in vitals.sleep) {
    if (!session.end.isAfter(session.start) || session.totalMinutes <= 0) {
      continue;
    }
    final DateTime reportedEnd =
        session.start.add(Duration(minutes: session.totalMinutes));
    final DateTime end =
        reportedEnd.isBefore(session.end) ? reportedEnd : session.end;
    final List<HcSleepStage> stages = <HcSleepStage>[];
    DateTime cursor = session.start;
    _addSleepStage(
        stages, session.deepMinutes, 'deep', session.start, cursor, end);
    cursor = stages.isEmpty ? cursor : stages.last.end;
    _addSleepStage(
        stages, session.remMinutes, 'rem', session.start, cursor, end);
    cursor = stages.isEmpty ? cursor : stages.last.end;
    _addSleepStage(
        stages, session.lightMinutes, 'light', session.start, cursor, end);
    if (stages.isEmpty) continue;
    records.add(HcSleepRecord(
      start: session.start,
      end: end,
      startOffsetSeconds: session.start.timeZoneOffset.inSeconds,
      endOffsetSeconds: end.timeZoneOffset.inSeconds,
      stages: stages,
    ));
  }

  return records;
}

// ---------------------------------------------------------------------------
// Platform facade — everything below this line touches the MethodChannel.
// ---------------------------------------------------------------------------

/// Opt-in Android Health Connect export facade.
///
/// Nothing is read from Health Connect, nothing leaves the device, and no call
/// is made at all on non-Android platforms or when the user has not opted in
/// in the calling UI. Every failure is a typed [HealthConnectException].
class HealthConnectApi {
  HealthConnectApi._();

  static const MethodChannel _channel =
      MethodChannel('com.h59.h59/health_connect');

  static bool get isSupported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// `false` when Health Connect is missing, needs an update, the plugin is
  /// not registered, or this is not Android. Never claims availability.
  static Future<bool> isAvailable() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// True only when *all* write permissions this export needs are granted.
  static Future<bool> hasPermissions() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermissions') ?? false;
    } on PlatformException catch (e) {
      final HealthConnectFailure reason = _reasonFor(e.code);
      if (reason == HealthConnectFailure.unavailable ||
          reason == HealthConnectFailure.updateNeeded) {
        return false;
      }
      throw HealthConnectException(reason, e.message ?? 'Permission check failed');
    } on MissingPluginException {
      throw const HealthConnectException(
        HealthConnectFailure.pluginMissing,
        'Health Connect plugin is not registered.',
      );
    }
  }

  /// Shows the Health Connect permission screen. Returns true only if every
  /// required write permission was granted; a partial grant is a denial.
  static Future<bool> requestPermissions() async {
    if (!isSupported) {
      throw const HealthConnectException(
        HealthConnectFailure.unavailable,
        'Health Connect is only available on Android.',
      );
    }
    try {
      return await _channel.invokeMethod<bool>('requestPermissions') ?? false;
    } on PlatformException catch (e) {
      throw HealthConnectException(
        _reasonFor(e.code),
        e.message ?? 'Permission request failed',
      );
    } on MissingPluginException {
      throw const HealthConnectException(
        HealthConnectFailure.pluginMissing,
        'Health Connect plugin is not registered.',
      );
    }
  }

  /// Writes only real readings present in [vitals]; zero/missing values are
  /// skipped by [buildHealthConnectRecords]. The returned count is the number
  /// of rows the native side confirmed it inserted.
  static Future<HealthConnectWriteResult> writeVitals(Vitals vitals) async {
    if (!isSupported) {
      throw const HealthConnectException(
        HealthConnectFailure.unavailable,
        'Health Connect is only available on Android.',
      );
    }
    final List<HcRecord> records = buildHealthConnectRecords(vitals);
    if (records.isEmpty) {
      return const HealthConnectWriteResult(written: 0, requested: 0);
    }
    try {
      final Map<Object?, Object?>? reply =
          await _channel.invokeMethod<Map<Object?, Object?>>(
        'writeVitals',
        <String, Object?>{
          'records': records.map((HcRecord r) => r.toMap()).toList(),
        },
      );
      final int written = (reply?['written'] as num?)?.toInt() ?? -1;
      if (written != records.length) {
        throw HealthConnectException(
          HealthConnectFailure.writeFailed,
          'Health Connect acknowledged $written of ${records.length} rows.',
        );
      }
      return HealthConnectWriteResult(
        written: written,
        requested: records.length,
      );
    } on PlatformException catch (e) {
      throw HealthConnectException(
        _reasonFor(e.code),
        e.message ?? 'Health Connect write failed',
      );
    } on MissingPluginException {
      throw const HealthConnectException(
        HealthConnectFailure.pluginMissing,
        'Health Connect plugin is not registered.',
      );
    }
  }

  static HealthConnectFailure _reasonFor(String? code) {
    switch (code) {
      case 'HC_UNAVAILABLE':
        return HealthConnectFailure.unavailable;
      case 'HC_UPDATE_NEEDED':
        return HealthConnectFailure.updateNeeded;
      case 'HC_PERMISSION_DENIED':
        return HealthConnectFailure.permissionDenied;
      case 'HC_NO_ACTIVITY':
      case 'HC_NO_CONTEXT':
        return HealthConnectFailure.noActivity;
      case 'HC_BUSY':
        return HealthConnectFailure.busy;
      case 'HC_BAD_ARGS':
      case 'HC_BAD_RECORD':
        return HealthConnectFailure.invalidData;
      case 'HC_WRITE_FAILED':
        return HealthConnectFailure.writeFailed;
      default:
        return HealthConnectFailure.unknown;
    }
  }
}
