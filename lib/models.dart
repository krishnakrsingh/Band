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
  int? latestRriMs;

  /// 30-minute HRV history from cmd 57 (values in ms).
  List<int> hrvSamples;

  /// 30-minute stress history from cmd 55.
  List<int> stressSamples;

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
    List<DayRecord>? days,
    List<SleepSession>? sleep,
    this.deviceName = 'Unknown band',
    this.firmware = '—',
    this.restingHr = 0,
    this.spo2 = 0,
    List<int>? spo2Series,
    List<int>? hrvSamples,
    List<int>? stressSamples,
    this.stress = 0,
    this.hrvSpot = 0,
    this.bpSystolic = 0,
    this.bpDiastolic = 0,
    this.bpHeartRate = 0,
  })  : hrHistory = hrHistory ?? <int>[],
        days = days ?? <DayRecord>[],
        sleep = sleep ?? <SleepSession>[],
        spo2Series = spo2Series ?? <int>[],
        hrvSamples = hrvSamples ?? <int>[],
        stressSamples = stressSamples ?? <int>[];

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
