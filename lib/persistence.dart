import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Version of the on-disk JSON shape. Bump this when a key is removed or
/// changes type, or when old values cannot be read with a safe fallback.
/// Purely additive keys (read via [readInt]/[readIntList] with defaults) are
/// backwards compatible and do not force a destructive migration.
const int persistenceSchemaVersion = 1;

/// One persisted day of activity. JSON encoding is intentionally explicit.
class PersistedDay {
  const PersistedDay({
    required this.date,
    required this.steps,
    required this.activeMinutes,
    required this.distanceKm,
    this.calories = 0,
  });

  final DateTime date;
  final int steps;
  final int activeMinutes;
  final double distanceKm;
  final int calories;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'date': date.toIso8601String(),
        'steps': steps,
        'activeMinutes': activeMinutes,
        'distanceKm': distanceKm,
        'calories': calories,
      };

  static PersistedDay? fromJson(Map<String, dynamic> json) {
    final date = readDate(json, 'date');
    if (date == null) return null;
    return PersistedDay(
      date: date,
      steps: readInt(json, 'steps', 0),
      activeMinutes: readInt(json, 'activeMinutes', 0),
      distanceKm: readDouble(json, 'distanceKm', 0),
      calories: readInt(json, 'calories', 0),
    );
  }
}

/// One persisted sleep stage. Kept flat so it survives export/import.
class PersistedSleepStage {
  const PersistedSleepStage({
    required this.stage,
    required this.startMinute,
    required this.minutes,
  });

  final String stage;
  final int startMinute;
  final int minutes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'stage': stage,
        'startMinute': startMinute,
        'minutes': minutes,
      };

  static PersistedSleepStage? fromJson(Map<String, dynamic> json) {
    final stage = json['stage'];
    if (stage is! String || stage.isEmpty) return null;
    return PersistedSleepStage(
      stage: stage,
      startMinute: readInt(json, 'startMinute', 0),
      minutes: readInt(json, 'minutes', 0),
    );
  }
}

/// One persisted sleep session. JSON encoding is intentionally explicit.
class PersistedSleep {
  const PersistedSleep({
    required this.start,
    required this.end,
    required this.totalMinutes,
    required this.deepMinutes,
    required this.remMinutes,
    this.stages = const <PersistedSleepStage>[],
  });

  final DateTime start;
  final DateTime end;
  final int totalMinutes;
  final int deepMinutes;
  final int remMinutes;
  final List<PersistedSleepStage> stages;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'totalMinutes': totalMinutes,
        'deepMinutes': deepMinutes,
        'remMinutes': remMinutes,
        'stages': stages.map((s) => s.toJson()).toList(),
      };

  static PersistedSleep? fromJson(Map<String, dynamic> json) {
    final start = readDate(json, 'start');
    final end = readDate(json, 'end');
    if (start == null || end == null) return null;
    return PersistedSleep(
      start: start,
      end: end,
      totalMinutes: readInt(json, 'totalMinutes', 0),
      deepMinutes: readInt(json, 'deepMinutes', 0),
      remMinutes: readInt(json, 'remMinutes', 0),
      stages: (json['stages'] is List)
          ? (json['stages'] as List)
              .whereType<Map<String, dynamic>>()
              .map(PersistedSleepStage.fromJson)
              .whereType<PersistedSleepStage>()
              .toList()
          : const <PersistedSleepStage>[],
    );
  }
}

/// Everything cached from the band. Kept independent of [Vitals] so the
/// persistence layer can be tested/wired without importing UI or BLE code.
class HealthSnapshot {
  HealthSnapshot({
    this.heartRate = 0,
    this.steps = 0,
    this.battery = 0,
    this.charging = false,
    this.lastSyncAt,
    List<int>? hrHistory,
    List<TimedReading>? hrSamples,
    List<PersistedDay>? days,
    List<TimedSteps>? stepSamples,
    List<PersistedSleep>? sleep,
    this.spo2 = 0,
    this.stress = 0,
    this.hrv = 0,
    this.temperature = 0,
    this.restingHr = 0,
    List<int>? hrvSamples,
    List<int>? stressSamples,
    List<int>? spo2Series,
    List<int>? spo2MinSeries,
    List<int>? spo2HourKeys,
    List<int>? spo2SeriesWithGaps,
    List<int>? spo2MinSeriesWithGaps,
    List<int>? stressSlots,
    List<int>? hrvSlots,
    Map<String, List<int>>? dayHr,
    List<SportSession>? workouts,
    List<NapSession>? naps,
    this.hrvSpot = 0,
    this.bpSystolic = 0,
    this.bpDiastolic = 0,
    this.bpHeartRate = 0,
  })  : hrHistory = hrHistory ?? <int>[],
        hrSamples = hrSamples ?? <TimedReading>[],
        days = days ?? <PersistedDay>[],
        stepSamples = stepSamples ?? <TimedSteps>[],
        sleep = sleep ?? <PersistedSleep>[],
        hrvSamples = hrvSamples ?? <int>[],
        stressSamples = stressSamples ?? <int>[],
        spo2Series = spo2Series ?? <int>[],
        spo2MinSeries = spo2MinSeries ?? <int>[],
        spo2HourKeys = spo2HourKeys ?? <int>[],
        spo2SeriesWithGaps = spo2SeriesWithGaps ?? <int>[],
        spo2MinSeriesWithGaps = spo2MinSeriesWithGaps ?? <int>[],
        stressSlots = stressSlots ?? <int>[],
        hrvSlots = hrvSlots ?? <int>[],
        dayHr = dayHr ?? <String, List<int>>{},
        workouts = workouts ?? <SportSession>[],
        naps = naps ?? <NapSession>[];

  double heartRate;
  int steps;
  int battery;
  bool charging;
  DateTime? lastSyncAt;
  List<int> hrHistory;
  List<TimedReading> hrSamples;
  List<PersistedDay> days;

  /// Real 15-minute step records. Additive; empty in older caches.
  List<TimedSteps> stepSamples;
  List<PersistedSleep> sleep;
  int spo2;
  int stress;
  int hrv;
  double temperature;
  int restingHr;
  List<int> hrvSamples;
  List<int> stressSamples;

  /// Hourly SpO2 maxima decoded from bc 0x2A. Empty means no capture yet.
  List<int> spo2Series;
  List<int> spo2MinSeries;
  List<int> spo2HourKeys;
  List<int> spo2SeriesWithGaps;
  List<int> spo2MinSeriesWithGaps;
  List<int> stressSlots;
  List<int> hrvSlots;

  /// Past-day heart-rate history keyed by ISO-8601 local-midnight string.
  /// Additive; empty when never pulled. Real cmd-21 `day` data only.
  Map<String, List<int>> dayHr;

  /// Band-recorded workout sessions (sport-plus bc sync). Additive; empty
  /// when never synced. Real band data only.
  List<SportSession> workouts;

  /// Band-recorded naps (bc 0x3E lunch-sleep). Additive; empty when the band
  /// sent none. Real band data only.
  List<NapSession> naps;
  int hrvSpot;
  int bpSystolic;
  int bpDiastolic;
  int bpHeartRate;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schemaVersion': persistenceSchemaVersion,
        'heartRate': heartRate,
        'steps': steps,
        'battery': battery,
        'charging': charging,
        'lastSyncAt': lastSyncAt?.toIso8601String(),
        'hrHistory': hrHistory,
        'hrSamples': hrSamples.map((e) => e.toJson()).toList(),
        'days': days.map((PersistedDay d) => d.toJson()).toList(),
        'stepSamples': stepSamples.map((e) => e.toJson()).toList(),
        'sleep': sleep.map((PersistedSleep s) => s.toJson()).toList(),
        'spo2': spo2,
        'stress': stress,
        'hrv': hrv,
        'temperature': temperature,
        'restingHr': restingHr,
        'hrvSamples': hrvSamples,
        'stressSamples': stressSamples,
        'spo2Series': spo2Series,
        'spo2MinSeries': spo2MinSeries,
        'spo2HourKeys': spo2HourKeys,
        'spo2SeriesWithGaps': spo2SeriesWithGaps,
        'spo2MinSeriesWithGaps': spo2MinSeriesWithGaps,
        'stressSlots': stressSlots,
        'hrvSlots': hrvSlots,
        'dayHr': dayHr,
        'workouts': workouts.map((w) => w.toJson()).toList(),
        'naps': naps.map((n) => n.toJson()).toList(),
        'hrvSpot': hrvSpot,
        'bpSystolic': bpSystolic,
        'bpDiastolic': bpDiastolic,
        'bpHeartRate': bpHeartRate,
      };

  static HealthSnapshot fromJson(Map<String, dynamic> json) => HealthSnapshot(
        heartRate: readDouble(json, 'heartRate', 0),
        steps: readInt(json, 'steps', 0),
        battery: readInt(json, 'battery', 0),
        charging: readBool(json, 'charging', false),
        lastSyncAt: readDate(json, 'lastSyncAt'),
        hrHistory: readIntList(json, 'hrHistory'),
        hrSamples: readTimedReadings(json, 'hrSamples'),
        days: readDays(json, 'days'),
        stepSamples: (json['stepSamples'] is List)
            ? (json['stepSamples'] as List)
                .whereType<Map<String, dynamic>>()
                .map(TimedSteps.fromJson)
                .whereType<TimedSteps>()
                .toList()
            : const <TimedSteps>[],
        sleep: readSleep(json, 'sleep'),
        spo2: readInt(json, 'spo2', 0),
        stress: readInt(json, 'stress', 0),
        hrv: readInt(json, 'hrv', 0),
        temperature: readDouble(json, 'temperature', 0),
        restingHr: readInt(json, 'restingHr', 0),
        hrvSamples: readIntList(json, 'hrvSamples'),
        stressSamples: readIntList(json, 'stressSamples'),
        spo2Series: readIntList(json, 'spo2Series'),
        spo2MinSeries: readIntList(json, 'spo2MinSeries'),
        spo2HourKeys: readIntList(json, 'spo2HourKeys'),
        spo2SeriesWithGaps: readIntList(json, 'spo2SeriesWithGaps'),
        spo2MinSeriesWithGaps: readIntList(json, 'spo2MinSeriesWithGaps'),
        stressSlots: readIntList(json, 'stressSlots'),
        hrvSlots: readIntList(json, 'hrvSlots'),
        dayHr: readDayHr(json, 'dayHr'),
        workouts: (json['workouts'] is List)
            ? (json['workouts'] as List)
                .whereType<Map<String, dynamic>>()
                .map(SportSession.fromJson)
                .whereType<SportSession>()
                .toList()
            : const <SportSession>[],
        naps: (json['naps'] is List)
            ? (json['naps'] as List)
                .whereType<Map<String, dynamic>>()
                .map(NapSession.fromJson)
                .whereType<NapSession>()
                .toList()
            : const <NapSession>[],
        hrvSpot: readInt(json, 'hrvSpot', 0),
        bpSystolic: readInt(json, 'bpSystolic', 0),
        bpDiastolic: readInt(json, 'bpDiastolic', 0),
        bpHeartRate: readInt(json, 'bpHeartRate', 0),
      );
}

/// Local persistence for app settings and the synced health cache.
///
/// Call [init] once during startup and await it before reading any getter.
/// Every write updates an in-memory cache first, then best-effort writes to
/// SharedPreferences. If the platform store is unavailable (plugin error,
/// restricted platform, tests), the in-memory cache keeps the app working for
/// the remainder of the session instead of throwing.
class AppPersistence {
  AppPersistence({SharedPreferences? prefs}) : _injectedPrefs = prefs;

  static bool get _secureStorageSupported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  final SharedPreferences? _injectedPrefs;
  SharedPreferences? _prefs;

  /// Exposed only so the AI report cache can use the same initialized store.
  SharedPreferences? get prefs => _prefs;
  bool _initialized = false;

  final Map<String, dynamic> _settings = <String, dynamic>{};
  HealthSnapshot? _health;

  /// Runtime cache for [apiKey]. On Android the persisted value lives only in
  /// [SecureStorePlugin], encrypted with Android Keystore. Other platforms use
  /// the legacy settings blob. Never print this value.
  String _apiKey = '';
  bool _secureStorageAvailable = false;
  static const MethodChannel _secureChannel = MethodChannel(
    'com.h59.h59/secure',
  );

  static const String _settingsKey = 'h59.settings';
  static const String _healthKey = 'h59.health';
  static const String _versionKey = 'h59.schemaVersion';

  /// SharedPreferences key for saved Gemini reports (owned by `AiReportStore`
  /// in `data_features.dart`, which uses the same string). Cleared by
  /// [clearAll]; declared here to avoid a `persistence` → `data_features`
  /// import cycle.
  static const String kAiReportsKey = 'h59.aiReports';

  /// The schema version written into every JSON blob and the version key.
  static int get schemaVersion => persistenceSchemaVersion;

  /// True after [init] finished, even if the platform store failed.
  bool get initialized => _initialized;

  /// True when writes are memory-only (no usable SharedPreferences).
  bool get usingFallback => _prefs == null;

  Future<void>? _initFuture;

  Future<void> init() async {
    if (_initialized) return;
    await (_initFuture ??= _initImpl().whenComplete(() => _initFuture = null));
  }

  Future<void> _initImpl() async {
    if (_initialized) return;
    try {
      _prefs = _injectedPrefs ?? await SharedPreferences.getInstance();
      _loadSettings();
      _apiKey = readString(_settings, 'apiKey', '');
      _loadHealth();
      await _checkVersion();
      await _migrateApiKeyToSecureStore();
    } catch (_) {
      // Platform store unavailable: keep defaults in memory and carry on.
      _prefs = null;
    }
    _initialized = true;
  }

  // ---- Settings getters (synchronous; hydrated by init) -------------------

  int get stepGoal => readInt(_settings, 'stepGoal', 10000);

  /// App-side sleep goal minutes (local; NOT band-synced `TargetSettingReq`).
  int get sleepGoalMinutes => readInt(_settings, 'sleepGoalMinutes', 480);
  bool get haptics => readBool(_settings, 'haptics', true);
  bool get autoSync => readBool(_settings, 'autoSync', true);

  /// Minutes between automatic health syncs while connected. 0 = manual only.
  int get syncIntervalMinutes => readInt(_settings, 'syncIntervalMinutes', 15);

  /// Band-side heart-rate sampling interval in MINUTES (cmd 0x16/22).
  /// Default 5; persisted and re-applied on connect. Clamped by the store.
  int get hrIntervalMin => readInt(_settings, 'hrIntervalMin', 10);

  /// Max gap between two presses of one burst, in MILLISECONDS. The band sends
  /// a cmd 0x02 frame per press with no count (captured for gaps of 750 ms+),
  /// so this is the only disambiguation we have. Persisted; clamped to
  /// 400..2000 by the store.
  int get tapWindowMs => readInt(_settings, 'tapWindowMs', 1500);

  /// 0 = forever, otherwise days of history to keep.
  int get retentionDays => readInt(_settings, 'retentionDays', 0);
  bool get hrAlerts => readBool(_settings, 'hrAlerts', false);
  int get hrLow => readInt(_settings, 'hrLow', 50);
  int get hrHigh => readInt(_settings, 'hrHigh', 120);
  bool get reminders => readBool(_settings, 'reminders', true);
  bool get sedentaryReminder => readBool(_settings, 'sedentaryReminder', true);
  bool get drinkReminder => readBool(_settings, 'drinkReminder', true);
  int get sitIntervalMinutes => readInt(_settings, 'sitIntervalMinutes', 60);
  bool get quietHours => readBool(_settings, 'quietHours', false);

  /// Saved battery-saver intent (no band read-back; re-sent on connect).
  bool get batterySaver => readBool(_settings, 'batterySaver', false);

  /// Saved firmware gesture appType (TouchApp 0..10; default touchEventReport).
  int get touchAppType => readInt(_settings, 'touchAppType', 9);
  bool get onboarded => readBool(_settings, 'onboarded', false);

  /// Persisted Gemini opt-in. `false` by default: nothing is sent until the
  /// user explicitly switches AI insights on, and the choice survives restart.
  bool get aiOptedIn => readBool(_settings, 'aiOptedIn', false);

  String get apiKey => _apiKey;
  String get selectedDeviceId => readString(_settings, 'selectedDeviceId', '');
  String get deviceName => readString(_settings, 'deviceName', '');

  // ---- Settings setters (best-effort disk write) --------------------------
  // NOTE: the legacy `manualLog` key (manual workout/water/sleep entries) is
  // no longer read or written; clearAll() removes it with the settings blob.

  Future<void> saveStepGoal(int value) => _saveSetting('stepGoal', value);
  Future<void> saveSleepGoalMinutes(int value) =>
      _saveSetting('sleepGoalMinutes', value);
  Future<void> saveHaptics(bool value) => _saveSetting('haptics', value);
  Future<void> saveAutoSync(bool value) => _saveSetting('autoSync', value);
  Future<void> saveSyncIntervalMinutes(int value) =>
      _saveSetting('syncIntervalMinutes', value);
  Future<void> saveHrIntervalMin(int value) =>
      _saveSetting('hrIntervalMin', value);
  Future<void> saveRetentionDays(int value) =>
      _saveSetting('retentionDays', value);
  Future<void> saveHrAlerts(bool value) => _saveSetting('hrAlerts', value);
  Future<void> saveHrLow(int value) => _saveSetting('hrLow', value);
  Future<void> saveHrHigh(int value) => _saveSetting('hrHigh', value);
  Future<void> saveReminders(bool value) => _saveSetting('reminders', value);
  Future<void> saveSedentaryReminder(bool value) =>
      _saveSetting('sedentaryReminder', value);
  Future<void> saveDrinkReminder(bool value) =>
      _saveSetting('drinkReminder', value);
  Future<void> saveSitIntervalMinutes(int value) =>
      _saveSetting('sitIntervalMinutes', value);
  Future<void> saveQuietHours(bool value) => _saveSetting('quietHours', value);

  Future<void> saveBatterySaver(bool value) =>
      _saveSetting('batterySaver', value);

  Future<void> saveTouchAppType(int value) =>
      _saveSetting('touchAppType', value);
  Future<void> saveOnboarded(bool value) => _saveSetting('onboarded', value);
  Future<void> saveAiOptedIn(bool value) => _saveSetting('aiOptedIn', value);
  Future<bool> saveApiKey(String value) async {
    _apiKey = value;
    if (_secureStorageSupported) {
      // Android never silently downgrades secrets to plaintext SharedPreferences.
      _settings.remove('apiKey');
      var secureOk = false;
      if (_secureStorageAvailable) {
        try {
          secureOk = value.isEmpty
              ? await _secureChannel.invokeMethod<bool>('clear') ?? false
              : await _secureChannel.invokeMethod<bool>(
                      'write', <String, Object?>{'value': value}) ??
                  false;
        } on PlatformException {
          // Keep the key only in memory rather than persisting plaintext.
        } on MissingPluginException {
          _secureStorageAvailable = false;
        }
      }
      // Remove any legacy plaintext; persist no API key in SharedPreferences.
      await _persistSettings();
      return secureOk;
    }
    _settings['apiKey'] = value;
    await _persistSettings();
    return true;
  }

  Future<void> saveSelectedDeviceId(String value) =>
      _saveSetting('selectedDeviceId', value);
  Future<void> saveDeviceName(String value) =>
      _saveSetting('deviceName', value);

  /// App-side copy of the band alarm list. The band is the source of truth
  /// once an alarm is written (read-back is NOT implemented); this copy only
  /// keeps the Alarms screen stable across app restarts.
  Future<void> saveAlarms(List<Map<String, dynamic>> alarms) =>
      _saveSetting('alarms', alarms);

  /// Loads the saved alarm list. Missing/corrupt values yield an empty list;
  /// malformed entries are dropped by the caller.
  List<Map<String, dynamic>> loadAlarms() {
    final raw = _settings['alarms'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .toList();
  }

  /// Action-button mapping: burst name (`single`/`double`/`triple`) → encoded
  /// `TapAction`. Missing entries fall back to the store defaults.
  Map<String, String> loadTapActions() {
    final raw = _settings['tapActions'];
    if (raw is! Map) return const <String, String>{};
    return raw.map(
      (Object? key, Object? value) =>
          MapEntry(key.toString(), value.toString()),
    );
  }

  Future<void> saveTapActions(Map<String, String> actions) =>
      _saveSetting('tapActions', Map<String, String>.from(actions));

  Future<void> saveTapWindowMs(int milliseconds) =>
      _saveSetting('tapWindowMs', milliseconds);

  // ---- Health cache -------------------------------------------------------

  /// Returns the cached snapshot loaded by [init], or null on a fresh install.
  HealthSnapshot? loadHealthData() => _health;

  /// Writes the whole health cache. Call after each sync and on teardown.
  Future<void> saveHealthData(HealthSnapshot data) async {
    _health = data;
    await _writeBlob(_healthKey, data.toJson());
  }

  /// Deletes cached days/sleep older than [retentionDays]. 0 means keep
  /// everything. Returns how many records were actually removed.
  Future<int> pruneHealthData(int retentionDays) async {
    if (retentionDays <= 0) return 0;
    final snapshot = _health;
    if (snapshot == null) return 0;
    final now = DateTime.now();
    final cutoff = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: retentionDays));
    final cutoffSec = cutoff.millisecondsSinceEpoch ~/ 1000;
    final oldDays = snapshot.days.where((d) => d.date.isBefore(cutoff)).length;
    final oldSleep = snapshot.sleep.where((s) => s.end.isBefore(cutoff)).length;
    final oldHrSamples =
        snapshot.hrSamples.where((s) => s.time.isBefore(cutoff)).length;
    final oldNaps = snapshot.naps.where((n) => n.end.isBefore(cutoff)).length;
    final oldWorkouts = snapshot.workouts
        .where((w) => w.startTimeUnix > 0 && w.startTimeUnix < cutoffSec)
        .length;
    final oldDayHrKeys = snapshot.dayHr.keys.where((k) {
      final dt = DateTime.tryParse(k);
      return dt != null && dt.isBefore(cutoff);
    }).length;
    final removed = oldDays +
        oldSleep +
        oldHrSamples +
        oldNaps +
        oldWorkouts +
        oldDayHrKeys;
    if (removed == 0) return 0;
    snapshot.days =
        snapshot.days.where((d) => !d.date.isBefore(cutoff)).toList();
    snapshot.sleep =
        snapshot.sleep.where((s) => !s.end.isBefore(cutoff)).toList();
    snapshot.hrSamples =
        snapshot.hrSamples.where((s) => !s.time.isBefore(cutoff)).toList();
    snapshot.naps =
        snapshot.naps.where((n) => !n.end.isBefore(cutoff)).toList();
    snapshot.workouts = snapshot.workouts
        .where((w) => w.startTimeUnix <= 0 || w.startTimeUnix >= cutoffSec)
        .toList();
    snapshot.dayHr.removeWhere((k, _) {
      final dt = DateTime.tryParse(k);
      return dt != null && dt.isBefore(cutoff);
    });
    await saveHealthData(snapshot);
    return removed;
  }

  /// Removes only the keys owned by this class and resets the in-memory cache.
  Future<void> clearAll() async {
    _settings.clear();
    _apiKey = '';
    _health = null;
    if (_secureStorageAvailable) {
      try {
        await _secureChannel.invokeMethod<bool>('clear');
      } on PlatformException {
        // Best effort; encrypted prefs still contain no readable plaintext key.
      } on MissingPluginException {
        _secureStorageAvailable = false;
      }
    }
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await Future.wait<void>(<Future<void>>[
        prefs.remove(_settingsKey),
        prefs.remove(_healthKey),
        prefs.remove(_versionKey),
        // AI report cache uses a dedicated key owned by AiReportStore; clear it
        // too so "forget everything" leaves no saved health-derived reports.
        prefs.remove(kAiReportsKey),
      ]);
    } catch (_) {
      // Best effort: memory is already cleared.
    }
  }

  // ---- Internals ----------------------------------------------------------

  Future<void> _saveSetting(String key, Object value) async {
    _settings[key] = value; // memory first, so the session stays correct
    await _persistSettings();
  }

  /// Move a legacy plaintext key to Android Keystore when native secure
  /// storage is available, then rewrite SharedPreferences without `apiKey`.
  Future<void> _migrateApiKeyToSecureStore() async {
    if (!_secureStorageSupported) return;
    try {
      _secureStorageAvailable =
          await _secureChannel.invokeMethod<bool>('isAvailable') ?? false;
    } on PlatformException {
      _secureStorageAvailable = false;
    } on MissingPluginException {
      _secureStorageAvailable = false;
    } catch (_) {
      _secureStorageAvailable = false;
    }
    if (!_secureStorageAvailable) {
      // Fail closed on Android: no legacy plaintext key may remain at rest.
      _apiKey = '';
      _settings.remove('apiKey');
      await _persistSettings();
      return;
    }

    try {
      final secureKey = await _secureChannel.invokeMethod<String>('read') ?? '';
      if (secureKey.isNotEmpty) {
        _apiKey = secureKey;
      } else if (_apiKey.isNotEmpty) {
        await _secureChannel
            .invokeMethod<bool>('write', <String, Object?>{'value': _apiKey});
      }
      _settings.remove('apiKey');
      await _persistSettings();
    } on PlatformException {
      _settings.remove('apiKey');
      await _persistSettings();
    } on MissingPluginException {
      _secureStorageAvailable = false;
      _apiKey = '';
      _settings.remove('apiKey');
      await _persistSettings();
    }
  }

  Future<void> _persistSettings() async {
    final Map<String, dynamic> json = <String, dynamic>{
      ..._settings,
      'schemaVersion': persistenceSchemaVersion,
    };
    if (_secureStorageSupported) json.remove('apiKey');
    await _writeBlob(_settingsKey, json);
  }

  Future<void> _writeBlob(String key, Map<String, dynamic> json) async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(key, jsonEncode(json));
    } catch (_) {
      // Keep the in-memory value; do not propagate storage failures.
    }
  }

  void _loadSettings() {
    _settings.clear();
    final raw = _prefs?.getString(_settingsKey);
    if (raw == null) return;
    final decoded = decodeBlob(raw);
    if (decoded == null ||
        readInt(decoded, 'schemaVersion', -1) != persistenceSchemaVersion) {
      return;
    }
    decoded.remove('schemaVersion');
    _settings.addAll(decoded);
  }

  void _loadHealth() {
    _health = null;
    final raw = _prefs?.getString(_healthKey);
    if (raw == null) return;
    final decoded = decodeBlob(raw);
    if (decoded == null ||
        readInt(decoded, 'schemaVersion', -1) != persistenceSchemaVersion) {
      return;
    }
    _health = HealthSnapshot.fromJson(decoded);
  }

  Future<void> _checkVersion() async {
    final prefs = _prefs;
    if (prefs == null) return;
    final stored = prefs.getInt(_versionKey);
    if (stored == persistenceSchemaVersion) return;
    if (stored == null) {
      await prefs.setInt(_versionKey, persistenceSchemaVersion);
      return;
    }
    if (stored > persistenceSchemaVersion) {
      // Newer format than we understand: drop our keys rather than crash.
      await clearAll();
    } else {
      _migrate(stored);
    }
    await prefs.setInt(_versionKey, persistenceSchemaVersion);
  }

  void _migrate(int oldVersion) {
    // No migrations yet. When the schema version is bumped, transform the
    // already-loaded _settings / _health maps here before re-persisting.
  }
}

// ---- Explicit JSON helpers ------------------------------------------------

Map<String, dynamic>? decodeBlob(String raw) {
  try {
    final value = jsonDecode(raw);
    return value is Map<String, dynamic> ? value : null;
  } catch (_) {
    return null;
  }
}

int readInt(Map<String, dynamic> json, String key, int fallback) {
  final value = json[key];
  if (value is int) return value;
  if (value is num) return value.round();
  return fallback;
}

double readDouble(Map<String, dynamic> json, String key, double fallback) {
  final value = json[key];
  if (value is num) return value.toDouble();
  return fallback;
}

bool readBool(Map<String, dynamic> json, String key, bool fallback) {
  final value = json[key];
  if (value is bool) return value;
  return fallback;
}

String readString(Map<String, dynamic> json, String key, String fallback) {
  final value = json[key];
  if (value is String) return value;
  return fallback;
}

DateTime? readDate(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return DateTime.tryParse(value);
  return null;
}

/// Reads `List<TimedReading>`; malformed rows skipped, never fabricated.
List<TimedReading> readTimedReadings(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) return const <TimedReading>[];
  return value
      .whereType<Map<String, dynamic>>()
      .map(TimedReading.fromJson)
      .whereType<TimedReading>()
      .toList(growable: false);
}

/// Reads a `Map<String, List<int>>` blob (e.g. per-day HR keyed by ISO date).
/// Tolerant: bad keys/values are skipped, never fabricated.
Map<String, List<int>> readDayHr(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! Map) return const <String, List<int>>{};
  final out = <String, List<int>>{};
  value.forEach((k, v) {
    if (k is! String) return;
    if (v is! List) return;
    final rows =
        v.whereType<num>().map((e) => e.round()).toList(growable: false);
    if (rows.isNotEmpty) out[k] = rows;
  });
  return out;
}

List<int> readIntList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) return const <int>[];
  return value.whereType<num>().map((e) => e.round()).toList(growable: false);
}

List<PersistedDay> readDays(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) return const <PersistedDay>[];
  final result = <PersistedDay>[];
  for (final item in value) {
    if (item is Map<String, dynamic>) {
      final day = PersistedDay.fromJson(item);
      if (day != null) result.add(day);
    }
  }
  return result;
}

List<PersistedSleep> readSleep(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) return const <PersistedSleep>[];
  final result = <PersistedSleep>[];
  for (final item in value) {
    if (item is Map<String, dynamic>) {
      final session = PersistedSleep.fromJson(item);
      if (session != null) result.add(session);
    }
  }
  return result;
}
