/// One real reading with its real timestamp. `value==0` means "no reading"
/// when used as a gap placeholder; never fabricated. Per-point timing.
class TimedReading {
  const TimedReading({required this.value, required this.time});
  final int value;
  final DateTime time;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'value': value,
        'time': time.toIso8601String(),
      };

  static TimedReading? fromJson(Map<String, dynamic> json) {
    final v = json['value'];
    final t = json['time'];
    if (v is! num) return null;
    final parsed = t is String ? DateTime.tryParse(t) : null;
    if (parsed == null) return null;
    return TimedReading(value: v.round(), time: parsed);
  }
}

class DayRecord {
  final DateTime date;
  final int steps;
  final int activeMinutes;
  final double distanceKm;

  /// Kilocalories reported by cmd 67 (p[7] | p[8] << 8). 0 means the band
  /// sent no calorie value for this day — never a fabricated estimate.
  final int calories;

  const DayRecord({
    required this.date,
    required this.steps,
    required this.activeMinutes,
    required this.distanceKm,
    this.calories = 0,
  });

  double get goalFraction => steps / 10000.0;
}

/// One contiguous sleep stage from the band's bc 0x27 blob.
class SleepStageSlice {
  const SleepStageSlice({
    required this.stage,
    required this.startMinute,
    required this.minutes,
  });

  /// `light`, `deep`, `rem` or `awake`, exactly as reported by the band.
  final String stage;
  final int startMinute;
  final int minutes;
}

class SleepSession {
  final DateTime start;
  final DateTime end;
  final int totalMinutes;
  final int deepMinutes;
  final int remMinutes;

  /// Ordered stage slices for the whole night. Empty only for data imported
  /// from an older export that predates stage-level capture.
  final List<SleepStageSlice> stages;

  const SleepSession({
    required this.start,
    required this.end,
    required this.totalMinutes,
    required this.deepMinutes,
    required this.remMinutes,
    this.stages = const <SleepStageSlice>[],
  });

  /// The band reports awake minutes inside totalMinutes, so subtracting only
  /// deep+REM would wrongly count awake time as light sleep. Prefer the real
  /// stage slices when the firmware supplied them.
  int get lightMinutes {
    if (stages.isNotEmpty) {
      return stages
          .where((s) => s.stage == 'light')
          .fold<int>(0, (sum, s) => sum + s.minutes);
    }
    return (totalMinutes - deepMinutes - remMinutes).clamp(0, totalMinutes);
  }

  /// Awake minutes reported inside [totalMinutes]. Summed from the real
  /// `awake` stage slices when the firmware supplied them; 0 otherwise —
  /// never fabricated. The band's stage-5 awake time is NOT discarded.
  int get awakeMinutes {
    if (stages.isEmpty) return 0;
    return stages
        .where((s) => s.stage == 'awake')
        .fold<int>(0, (sum, s) => sum + s.minutes);
  }

  /// Time actually asleep (total minus awake), clamped. Matches the sleep
  /// efficiency numerator; `totalMinutes` alone counts awake time as sleep.
  int get asleepMinutes => (totalMinutes - awakeMinutes).clamp(0, totalMinutes);

  /// CLEARLY-LABELED DERIVED sleep score (0..100), NOT band-reported. The band
  /// sends no score; this is computed only from real recorded data and is null
  /// when there is no session. Always shown with [sleepScoreIsDerived]=true.
  /// No invented values: missing stages just don't contribute.
  int? get sleepScore {
    if (totalMinutes <= 0) return null;
    final t = totalMinutes.toDouble();
    // duration vs 8h (max 50) + efficiency (max 30) + deep/rem share (max 20)
    final durationScore = (t / 480.0 * 50.0).clamp(0.0, 50.0);
    final efficiencyScore =
        (asleepMinutes.toDouble() / t * 30.0).clamp(0.0, 30.0);
    final stageScore =
        (((deepMinutes + remMinutes).toDouble() / t) * 40.0).clamp(0.0, 20.0);
    return (durationScore + efficiencyScore + stageScore).round().clamp(0, 100);
  }

  /// This score is derived in-app, never a band-reported metric.
  bool get sleepScoreIsDerived => true;

  String get durationLabel =>
      '${totalMinutes ~/ 60}h ${totalMinutes % 60}m';
}

/// Severity of an in-app heart-rate alert. Native notifications are a
/// follow-up: no notification plugin is added by this build.
enum HrAlertLevel { none, low, high }

/// One HR threshold crossing, emitted by [AppStore] via its alert stream.
class HrAlertEvent {
  const HrAlertEvent({
    required this.level,
    required this.bpm,
    required this.time,
    required this.threshold,
  });

  final HrAlertLevel level;
  final int bpm;
  final DateTime time;
  final int threshold;

  String get message => level == HrAlertLevel.low
      ? 'Low heart rate: $bpm bpm (limit $threshold)'
      : 'High heart rate: $bpm bpm (limit $threshold)';
}

class Vitals {
  double heartRate;
  int steps;
  int battery;
  bool charging;
  DateTime? lastSyncAt;
  List<int> hrHistory;
  List<DayRecord> days;
  List<SleepSession> sleep;
  String deviceName;
  String firmware;
  int restingHr;
  int spo2;

  /// Hourly SpO2 maxima decoded from the bc 0x2A history. Empty until the band
  /// actually sends the series — never filled with spot values or estimates.
  List<int> spo2Series;

  /// Hourly SpO2 minima (real bc-0x2A second byte; previously dropped).
  List<int> spo2MinSeries;

  /// Real hour 0..23 per [spo2Series]/[spo2MinSeries] entry; nothing invented.
  List<int> spo2HourKeys;

  /// No-compaction full-day hourly arrays (24 incl. empty `0`); honest;
  /// persisted; parallel. Existing `spo2Series`/`spo2MinSeries` preserved.
  List<int> spo2SeriesWithGaps;
  List<int> spo2MinSeriesWithGaps;

  /// Real 30-min slot index per [stressSamples] entry (cmd 55), if known.
  List<int> stressSlots;

  /// Real 30-min slot index per [hrvSamples] entry (cmd 57), if known.
  List<int> hrvSlots;
  int? latestRriMs;

  /// 30-minute HRV history from cmd 57 (values in ms).
  List<int> hrvSamples;

  /// 30-minute stress history from cmd 55.
  List<int> stressSamples;

  /// Real timestamped heart-rate samples (5-min history + live), per-point
  /// time preserved; no reconstructed spacing; no invented samples. Today
  /// history + live; see [dayHr] for past days. `hrHistory` retained for
  /// back-compat; `hrSamples` is the truth for time-correct graphs.
  List<TimedReading> hrSamples;

  /// Best-effort staged sleep from raw cmd-13 (`parseCmd13Sleep`), separate
  /// from bc-0x27 [sleep]; clearly-labeled + hardware-unverified; no recovered
  /// `ReadSleepDetailsReq`/`SleepNewProtoResp`; nothing invented.
  List<SleepSession> cmd13Sleep;

  /// Real live cmd-105 samples (separate from [hrSamples] history + [hrHistory]);
  /// real `DateTime.now()` at arrival; no fabricated spacing; never merged into
  /// history without honesty. Empty when no live stream.
  List<TimedReading> liveHr;

  /// Past-day heart-rate history keyed by local midnight of that day.
  /// Real cmd-21 `day` pulls; empty when never requested. Today lives in
  /// [hrHistory]; this keeps yesterday/weeks-ago WITHOUT inventing samples.
  Map<DateTime, List<int>> dayHr;

  /// On-demand spot results. 0 means "no reading" — never a fabricated value.
  int stress;
  int hrvSpot;
  int bpSystolic;
  int bpDiastolic;
  int bpHeartRate;

  Vitals({
    this.heartRate = 0,
    this.steps = 0,
    this.battery = 0,
    this.charging = false,
    this.lastSyncAt,
    List<int>? hrHistory,
    List<TimedReading>? hrSamples,
    List<TimedReading>? liveHr,
    List<SleepSession>? cmd13Sleep,
    List<DayRecord>? days,
    List<SleepSession>? sleep,
    this.deviceName = 'Unknown band',
    this.firmware = '—',
    this.restingHr = 0,
    this.spo2 = 0,
    List<int>? spo2Series,
    List<int>? spo2MinSeries,
    List<int>? spo2HourKeys,
    List<int>? spo2SeriesWithGaps,
    List<int>? spo2MinSeriesWithGaps,
    List<int>? hrvSamples,
    List<int>? stressSamples,
    List<int>? stressSlots,
    List<int>? hrvSlots,
    Map<DateTime, List<int>>? dayHr,
    this.stress = 0,
    this.hrvSpot = 0,
    this.bpSystolic = 0,
    this.bpDiastolic = 0,
    this.bpHeartRate = 0,
  })  : hrHistory = hrHistory ?? <int>[],
        hrSamples = hrSamples ?? <TimedReading>[],
        liveHr = liveHr ?? <TimedReading>[],
        cmd13Sleep = cmd13Sleep ?? <SleepSession>[],
        days = days ?? <DayRecord>[],
        sleep = sleep ?? <SleepSession>[],
        spo2Series = spo2Series ?? <int>[],
        spo2MinSeries = spo2MinSeries ?? <int>[],
        spo2HourKeys = spo2HourKeys ?? <int>[],
        spo2SeriesWithGaps = spo2SeriesWithGaps ?? <int>[],
        spo2MinSeriesWithGaps = spo2MinSeriesWithGaps ?? <int>[],
        hrvSamples = hrvSamples ?? <int>[],
        stressSamples = stressSamples ?? <int>[],
        stressSlots = stressSlots ?? <int>[],
        hrvSlots = hrvSlots ?? <int>[],
        dayHr = dayHr ?? <DateTime, List<int>>{};

  SleepSession? get lastSleep => sleep.isEmpty ? null : sleep.last;

  int get totalWeekSteps => days.fold(0, (sum, d) => sum + d.steps);

  int get averageWeekSteps =>
      days.isEmpty ? 0 : (totalWeekSteps / days.length).round();

  int get bestDaySteps {
    if (days.isEmpty) return 0;
    return days.map((d) => d.steps).reduce((a, b) => a > b ? a : b);
  }
}

/// Deterministic demo data so the emulator shows a populated, believable UI.
/// The app still works with zeroes when no band is connected.
Vitals buildDemoVitals() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  const stepValues = <int>[7234, 10432, 8910, 12043, 6543, 11220, 8421];
  final days = <DayRecord>[];
  for (var i = 0; i < stepValues.length; i++) {
    final date = today.subtract(Duration(days: 6 - i));
    final steps = stepValues[i];
    days.add(DayRecord(
      date: date,
      steps: steps,
      activeMinutes: (steps / 105).round(),
      distanceKm: steps * 0.00072,
    ));
  }

  const durations = <int>[432, 398, 465, 351, 487, 410, 442];
  final sleep = <SleepSession>[];
  for (var i = 0; i < durations.length; i++) {
    final night = today.subtract(Duration(days: 6 - i));
    final start = night.subtract(const Duration(hours: 7, minutes: 40));
    final total = durations[i];
    sleep.add(SleepSession(
      start: start,
      end: start.add(Duration(minutes: total)),
      totalMinutes: total,
      deepMinutes: (total * 0.19).round(),
      remMinutes: (total * 0.23).round(),
    ));
  }

  // A plausible resting HR trace with small natural variation.
  const base = <int>[
    66, 65, 67, 68, 70, 72, 74, 76, 73, 70, 68, 66, 65, 64, 66, 68, 71, 73,
    75, 77, 79, 76, 73, 70, 68, 67, 66, 65, 67, 69, 71, 74, 76, 78, 75, 72,
    70, 68, 66, 65, 64, 66, 68, 70, 72, 75, 77, 74, 71, 69, 67, 66, 65, 67,
    69, 71, 73, 76, 78, 75,
  ];

  return Vitals(
    heartRate: 72,
    steps: 8421,
    battery: 78,
    charging: false,
    lastSyncAt: now.subtract(const Duration(minutes: 12)),
    hrHistory: base,
    days: days,
    sleep: sleep,
    restingHr: 62,
    spo2: 98,
    firmware: '2.1.4',
  );
}
