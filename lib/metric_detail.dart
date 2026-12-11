/// One reusable metric-detail architecture for every numeric band metric.
///
/// A [MetricDefinition] describes identity (id, title, unit, icon, colour,
/// capability gate, measurement action). The data-source functions
/// ([metricValue], [metricSeries], [metricStats], [metricDetails]) compute the
/// real band data for a metric id, and [MetricDetailScreen] renders the single
/// canonical detail page (hero value, trend chart, statistics, details,
/// measurement action, honest empty states) on top of the shared visual
/// components in `ui.dart`.
///
/// Sleep is deliberately NOT forced through this numeric layout: its registry
/// entry is marked [MetricDefinition.specialized] and navigation keeps routing
/// to the dedicated `SleepDetailScreen`, which reuses the same shared visual
/// components (`SleepStageBar`, `IosSection`, `IosRow`).
library;

import 'package:flutter/cupertino.dart';

import 'ble.dart';
import 'formatting.dart';
import 'models.dart';
import 'protocol.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// Static identity + presentation for one metric. Data comes from the
/// data-source functions below, never from per-screen copies.
class MetricDefinition {
  const MetricDefinition({
    required this.id,
    required this.title,
    required this.pill,
    required this.unit,
    required this.icon,
    required this.color,
    this.capability,
    this.measureType,
    this.specialized = false,
    this.sourceDescription,
  });

  final String id;
  final String title;

  /// Short label for the Insights pill selector.
  final String pill;
  final String unit;
  final IconData icon;
  final Color color;

  /// Capability key checked against the band's bitmap; null = always shown.
  final String? capability;

  /// `OpenH59Rt` measure type for the "measure now" action; null = none.
  final int? measureType;

  /// True for sleep: specialized presentation, not the generic numeric page.
  final bool specialized;
  final String? sourceDescription;
}

/// The single registry. Order = Insights pill order.
const List<MetricDefinition> kMetricDefinitions = <MetricDefinition>[
  MetricDefinition(
    id: 'heartRate',
    title: 'Heart rate',
    pill: 'Heart',
    unit: 'bpm',
    icon: CupertinoIcons.heart_fill,
    color: IosColor.red,
    capability: 'hr',
    measureType: OpenH59Rt.heartRate,
    sourceDescription: 'Logged samples + realtime readings from your band',
  ),
  MetricDefinition(
    id: 'steps',
    title: 'Steps',
    pill: 'Steps',
    unit: 'steps',
    icon: CupertinoIcons.speedometer,
    color: IosColor.blue,
    capability: 'steps',
    sourceDescription: 'Daily totals reported by your band',
  ),
  MetricDefinition(
    id: 'sleep',
    title: 'Sleep',
    pill: 'Sleep',
    unit: 'per night',
    icon: CupertinoIcons.moon_fill,
    color: IosColor.indigo,
    // Sleep data (bc 0x27) is core and shown before capability negotiation,
    // consistent with Today/Track; only optional metrics follow the bitmap.
    specialized: true,
    sourceDescription: 'Sleep stages recorded by your band',
  ),
  MetricDefinition(
    id: 'spo2',
    title: 'SpO₂',
    pill: 'SpO₂',
    unit: 'percent',
    icon: CupertinoIcons.circle_lefthalf_fill,
    color: IosColor.teal,
    capability: 'spo2',
    measureType: OpenH59Rt.spo2,
    sourceDescription: 'Spot result + hourly maxima reported by your band',
  ),
  MetricDefinition(
    id: 'bloodPressure',
    title: 'Blood pressure',
    pill: 'BP',
    unit: 'mmHg',
    icon: CupertinoIcons.gauge,
    color: IosColor.red,
    capability: 'blood pressure',
    measureType: OpenH59Rt.bloodPressure,
    sourceDescription: 'Measured on demand when the band supports it',
  ),
  MetricDefinition(
    id: 'stress',
    title: 'Stress',
    pill: 'Stress',
    unit: '0–100 scale',
    icon: CupertinoIcons.waveform_path,
    color: IosColor.orange,
    capability: 'stress',
    measureType: OpenH59Rt.stress,
    sourceDescription: 'Samples reported by your band when supported',
  ),
  MetricDefinition(
    id: 'hrv',
    title: 'HRV',
    pill: 'HRV',
    unit: 'milliseconds',
    icon: CupertinoIcons.heart_circle,
    color: IosColor.indigo,
    capability: 'hrv',
    measureType: OpenH59Rt.hrv,
    sourceDescription: 'Samples reported by your band when supported',
  ),
];

MetricDefinition? metricById(String id) {
  for (final d in kMetricDefinitions) {
    if (d.id == id) return d;
  }
  return null;
}

/// Calendar days (local midnights, ascending) that actually have data for
/// [id] — the options behind the date pills, mirroring the Sleep page's
/// per-night selector. Empty for metrics whose band data carries no
/// calendar date (SpO₂ hour-of-day, stress/HRV slots): no dates invented.
List<DateTime> metricDayOptions(String id, Vitals v) {
  final days = <DateTime>{};
  void add(DateTime t) => days.add(DateTime(t.year, t.month, t.day));
  switch (id) {
    case 'heartRate':
      for (final s in v.hrTimeline) {
        add(s.time);
      }
      for (final d in v.dayHr.keys) {
        add(d);
      }
    case 'steps':
      for (final s in v.stepSamples) {
        add(s.time);
      }
      for (final d in v.days) {
        add(d.date);
      }
    case 'sleep':
      for (final s in v.sleep) {
        add(s.start);
      }
    default:
      return const <DateTime>[];
  }
  return days.toList()..sort();
}

/// One specific calendar day's series for [id] — the graph behind a date
/// pill. Steps: that day's real 15-minute slots (or its whole-day total
/// when only the daily record exists). Heart rate: that day's timestamped
/// samples, falling back to cmd-21 day-pull values spaced by the band's
/// own reported logging interval. Sleep: that night's total at its start.
MetricSeries metricDaySeries(String id, Vitals v, DateTime day,
    {int hrIntervalMin = 10}) {
  final d = DateTime(day.year, day.month, day.day);
  bool sameDay(DateTime t) =>
      t.year == d.year && t.month == d.month && t.day == d.day;
  switch (id) {
    case 'steps':
      final slots =
          v.stepSamples.where((s) => sameDay(s.time)).toList(growable: false);
      if (slots.isNotEmpty) {
        final first = slots.first.time;
        final last = slots.last.time;
        return MetricSeries(
          slots.map((s) => s.steps.toDouble()).toList(),
          times: slots.map((s) => s.time).toList(),
          labels: first == last
              ? null
              : <String>[
                  hm(first.hour, first.minute),
                  hm(last.hour, last.minute)
                ],
        );
      }
      for (final r in v.days) {
        if (sameDay(r.date)) {
          return MetricSeries(<double>[r.steps.toDouble()],
              times: <DateTime>[d]);
        }
      }
      return const MetricSeries(<double>[]);
    case 'heartRate':
      final pts =
          v.hrTimeline.where((s) => sameDay(s.time)).toList(growable: false);
      if (pts.isNotEmpty) {
        return MetricSeries(
          pts.map((s) => s.value.toDouble()).toList(),
          times: pts.map((s) => s.time).toList(),
        );
      }
      for (final entry in v.dayHr.entries) {
        if (!sameDay(entry.key)) continue;
        final vals = entry.value.where((x) => x > 0).toList(growable: false);
        if (vals.isEmpty) return const MetricSeries(<double>[]);
        // Cmd-21 day pulls are logged at the band's interval from midnight;
        // space them by that reported interval (never a guessed cadence).
        final step = Duration(minutes: hrIntervalMin.clamp(1, 60));
        return MetricSeries(
          vals.map((x) => x.toDouble()).toList(),
          times: <DateTime>[
            for (var i = 0; i < vals.length; i++) d.add(step * i),
          ],
        );
      }
      return const MetricSeries(<double>[]);
    case 'sleep':
      for (final s in v.sleep) {
        if (sameDay(s.start)) {
          return MetricSeries(<double>[s.totalMinutes.toDouble()],
              times: <DateTime>[s.start]);
        }
      }
      return const MetricSeries(<double>[]);
    default:
      return const MetricSeries(<double>[]);
  }
}

/// Human label for a picked calendar day: relative for today/yesterday,
/// otherwise "Fri 11 Dec".
String formatMetricDay(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final label =
      '${weekdayShortNames[day.weekday - 1]} ${day.day} ${monthShortNames[day.month - 1]}';
  if (day == today) return 'Today · $label';
  if (day == today.subtract(const Duration(days: 1))) {
    return 'Yesterday · $label';
  }
  return label;
}

/// The one canonical date control for every dated page (metric details,
/// Insights, Sleep nights): a calendar row showing the selected day;
/// tapping opens a wheel date picker bounded to the days that actually
/// have data. Replaces all per-page pill selectors.
class MetricDateRow extends StatelessWidget {
  const MetricDateRow({
    super.key,
    required this.color,
    required this.day,
    required this.firstDay,
    required this.lastDay,
    required this.onChanged,
  });

  final Color color;
  final DateTime day;
  final DateTime firstDay;
  final DateTime lastDay;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    return IosRow(
      icon: CupertinoIcons.calendar,
      iconColor: color,
      title: formatMetricDay(day),
      subtitle: 'Tap to pick a day',
      showChevron: true,
      isLast: true,
      onTap: () => _showMetricDatePicker(
        context,
        day: day,
        firstDay: firstDay,
        lastDay: lastDay,
        onChanged: onChanged,
      ),
    );
  }
}

/// Wheel date-picker sheet bounded to [firstDay]..[lastDay] so only days
/// with real band data can be picked.
void _showMetricDatePicker(
  BuildContext context, {
  required DateTime day,
  required DateTime firstDay,
  required DateTime lastDay,
  required ValueChanged<DateTime> onChanged,
}) {
  var picked = day;
  showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => Container(
      height: 340,
      color: IosColor.background(ctx),
      child: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
                  minimumSize: const Size(44, 44),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Cancel',
                      style: IosType.body
                          .copyWith(color: IosColor.secondary(ctx))),
                ),
                Expanded(
                  child: Text('Pick a day',
                      textAlign: TextAlign.center,
                      style: IosType.headline
                          .copyWith(color: IosColor.label(ctx))),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
                  minimumSize: const Size(44, 44),
                  onPressed: () {
                    onChanged(DateTime(picked.year, picked.month, picked.day));
                    Navigator.pop(ctx);
                  },
                  child: Text('Done',
                      style: IosType.headline
                          .copyWith(color: IosColor.label(ctx))),
                ),
              ],
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: day,
                minimumDate: firstDay,
                maximumDate: lastDay,
                onDateTimeChanged: (d) => picked = d,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Resolves both registry ids ('heartRate') and display titles ('Heart rate').
MetricDefinition? metricByName(String name) {
  final needle = name.trim().toLowerCase();
  for (final d in kMetricDefinitions) {
    if (d.id.toLowerCase() == needle || d.title.toLowerCase() == needle) {
      return d;
    }
  }
  return null;
}

/// Metrics the band actually supports, in registry order. Metrics without a
/// capability key (none today — hr/steps are verified core) always show;
/// the rest follow the band's capability bitmap.
List<MetricDefinition> supportedMetrics(AppStore store) => <MetricDefinition>[
      for (final d in kMetricDefinitions)
        if (d.capability == null || store.supports(d.capability!)) d,
    ];

/// Range labels per metric id. They say what the range really covers: hours
/// for sample series, days/nights for daily lists. No ambiguous "D / W / M".
List<String> metricRangeLabels(String id) => switch (id) {
      'heartRate' => const <String>['3h', '12h', '24h'],
      'steps' => const <String>['Today', '7d', '30d'],
      'sleep' => const <String>['7n', '30n', '90n'],
      'spo2' => const <String>['6h', '12h', '24h'],
      'stress' || 'hrv' => const <String>['1d', '3d', 'All'],
      _ => const <String>['7d', '30d', 'All'],
    };

class MetricSeries {
  const MetricSeries(this.values, {this.times, this.labels, this.timeLabels});

  final List<double> values;

  /// Real per-point timestamps parallel to [values]; null when the metric has
  /// no per-point clock. Never invented.
  final List<DateTime>? times;

  /// Real per-point clock labels parallel to [values] for slot/hour-based
  /// band data (SpO₂ hour-of-day, stress/HRV 30-min slots), where the band
  /// reports a position within the day but no calendar date.
  final List<String>? timeLabels;

  /// Real axis labels for the shown slice (dates, clock hours); null when the
  /// metric has no meaningful endpoints. Never generic filler if real labels
  /// exist.
  final List<String>? labels;
}

/// The shared data source for a metric's ranged series. Insights and the
/// detail page both read through this so they can never disagree.
MetricSeries metricSeries(String id, Vitals v, int range) {
  switch (id) {
    case 'heartRate':
      final timeline = v.hrTimeline;
      if (timeline.isEmpty) {
        // Older cache without timestamps: keep the most recent samples and
        // do NOT invent a clock.
        final limit = range == 0 ? 36 : (range == 1 ? 144 : 288);
        final history = v.hrHistory;
        final cut = history.length > limit
            ? history.sublist(history.length - limit)
            : history;
        return MetricSeries(cut.map((e) => e.toDouble()).toList());
      }
      // Real time window over the real timeline (the band's own interval).
      final minutes = range == 0 ? 180 : (range == 1 ? 720 : 1440);
      final cutoff = DateTime.now().subtract(Duration(minutes: minutes));
      final windowed = timeline.where((s) => s.time.isAfter(cutoff)).toList();
      // Nothing inside the window -> show the newest real samples with their
      // real times rather than an empty chart.
      final shown = windowed.isNotEmpty
          ? windowed
          : timeline.sublist(timeline.length > 12 ? timeline.length - 12 : 0);
      return MetricSeries(
        shown.map((s) => s.value.toDouble()).toList(),
        times: shown.map((s) => s.time).toList(),
      );
    case 'steps':
      if (range == 0) {
        // Today, quarter-hour by quarter-hour, from the band's real
        // 15-minute records: each bar is the steps walked in that slot at
        // that real time — scrubbing reads back "12/11 14:15 · 132 steps".
        final now = DateTime.now();
        var daySamples = v.stepSamples
            .where((s) =>
                s.time.year == now.year &&
                s.time.month == now.month &&
                s.time.day == now.day)
            .toList();
        if (daySamples.isEmpty && v.stepSamples.isNotEmpty) {
          // No slots for today yet: graph the latest day that has them.
          final lastDay = DateTime(v.stepSamples.last.time.year,
              v.stepSamples.last.time.month, v.stepSamples.last.time.day);
          daySamples = v.stepSamples
              .where((s) =>
                  s.time.year == lastDay.year &&
                  s.time.month == lastDay.month &&
                  s.time.day == lastDay.day)
              .toList();
        }
        if (daySamples.isNotEmpty) {
          final firstT = daySamples.first.time;
          final lastT = daySamples.last.time;
          return MetricSeries(
            daySamples.map((s) => s.steps.toDouble()).toList(),
            times: daySamples.map((s) => s.time).toList(),
            labels: firstT == lastT
                ? null
                : <String>[
                    hm(firstT.hour, firstT.minute),
                    hm(lastT.hour, lastT.minute),
                  ],
          );
        }
        // Older cache without intraday records: today's whole-day total as
        // a single honest bar.
        final today = todaySteps(v);
        return today > 0
            ? MetricSeries(<double>[today.toDouble()],
                times: <DateTime>[DateTime(now.year, now.month, now.day)])
            : const MetricSeries(<double>[]);
      }
      final limit = range == 1 ? 7 : 30;
      final days = v.days.length > limit
          ? v.days.sublist(v.days.length - limit)
          : v.days;
      return MetricSeries(
        days.map((d) => d.steps.toDouble()).toList(),
        // Each bar is one whole day at its real date.
        times: days.map((d) => d.date).toList(),
        labels: days.length >= 2
            ? <String>[shortDate(days.first.date), shortDate(days.last.date)]
            : null,
      );
    case 'sleep':
      final limit = range == 0 ? 7 : (range == 1 ? 30 : 90);
      final nights = v.sleep.length > limit
          ? v.sleep.sublist(v.sleep.length - limit)
          : v.sleep;
      return MetricSeries(
        nights.map((s) => s.totalMinutes.toDouble()).toList(),
        // Each bar is one night at its real start time.
        times: nights.map((s) => s.start).toList(),
        labels: nights.length >= 2
            ? <String>[
                shortDate(nights.first.start),
                shortDate(nights.last.start),
              ]
            : null,
      );
    case 'spo2':
      // Hourly maxima from bc 0x2A — never HR history, never a spot value.
      final limit = range == 0 ? 6 : (range == 1 ? 12 : 24);
      final series = v.spo2Series;
      final offset = series.length > limit ? series.length - limit : 0;
      final cut = series.sublist(offset);
      final keys = v.spo2HourKeys;
      final aligned = keys.length == series.length && cut.length >= 2;
      return MetricSeries(
        cut.map((e) => e.toDouble()).toList(),
        // Real hour-of-day per point; the band sends no date for these, so
        // the scrubber shows the clock only, never an invented date.
        timeLabels: aligned
            ? <String>[
                for (final k in keys.sublist(offset)) hm(k.clamp(0, 23), 0),
              ]
            : null,
        labels: aligned
            ? <String>[hm(keys[offset], 0), hm(keys[series.length - 1], 0)]
            : null,
      );
    case 'stress':
      return _slotSeries(v.stressSamples, v.stressSlots, range);
    case 'hrv':
      return _slotSeries(v.hrvSamples, v.hrvSlots, range);
    default:
      // bloodPressure has no decoded history series — honest empty.
      return const MetricSeries(<double>[]);
  }
}

/// Stress/HRV are 30-minute-slot samples. When the band supplied real slot
/// indexes aligned with the samples, each point gets its real clock-of-day
/// label (slot × 30 min); the band sends no date for these, so none is
/// shown. Without aligned slots the series carries no clock at all — the
/// chart falls back to "Sample N of M" rather than inventing times.
MetricSeries _slotSeries(List<int> samples, List<int> slots, int range) {
  final limit = range == 0 ? 48 : (range == 1 ? 144 : samples.length);
  final offset = samples.length > limit ? samples.length - limit : 0;
  final cut = samples.sublist(offset);
  final aligned = slots.length == samples.length;
  return MetricSeries(
    cut.map((e) => e.toDouble()).toList(),
    timeLabels: aligned
        ? <String>[
            for (final slot in slots.sublist(offset))
              hm(((slot * 30) ~/ 60) % 24, (slot * 30) % 60),
          ]
        : null,
  );
}

/// Short unit appended to a scrubbed point's value. Null when
/// [metricValueFormat] already encodes the unit (sleep h/m, SpO₂ %).
String? metricUnitSuffix(String id) => switch (id) {
      'heartRate' => 'bpm',
      'steps' => 'steps',
      'hrv' => 'ms',
      _ => null,
    };

/// Real timestamp label for a per-sample metric point (date + clock).
String formatMetricTimestamp(DateTime value) {
  final local = value.toLocal();
  return '${shortDate(local)} ${hm(local.hour, local.minute)}';
}

/// Display format for a metric's numeric values.
String Function(double) metricValueFormat(String id) => switch (id) {
      'sleep' => (x) => '${x.round() ~/ 60}h ${x.round() % 60}m',
      'spo2' => (x) => '${x.round()}%',
      'bloodPressure' => (x) => x.round().toString(),
      'steps' => (x) => x.round().toString(),
      _ => (x) => x.round().toString(),
    };

class MetricValue {
  const MetricValue(this.text, this.unitLabel);

  final String text;
  final String unitLabel;
}

/// Today's whole-day step total as the band reports it: the live current-day
/// count and today's daily-history record are both real band numbers taken
/// at different sync moments, so the larger (latest known) wins. This is
/// what the Steps hero shows — never a stale zero while the chart's today
/// bar has a real total.
int todaySteps(Vitals v) {
  final now = DateTime.now();
  var best = v.steps;
  for (final d in v.days) {
    if (d.date.year == now.year &&
        d.date.month == now.month &&
        d.date.day == now.day &&
        d.steps > best) {
      best = d.steps;
    }
  }
  return best;
}

/// Yesterday's completed whole-day record, if the band sent one.
DayRecord? yesterdayRecord(Vitals v) {
  final now = DateTime.now();
  final y = DateTime(now.year, now.month, now.day - 1);
  for (final d in v.days) {
    if (d.date.year == y.year &&
        d.date.month == y.month &&
        d.date.day == y.day) {
      return d;
    }
  }
  return null;
}

/// Latest/current value for a metric. Missing data is [kNoData]; a cached HR
/// is never labelled live — only the transport's locked live phase is.
MetricValue metricValue(String id, Vitals v, AppStore store) {
  switch (id) {
    case 'heartRate':
      final live = store.liveHrPhase == LiveHrPhase.locked && v.heartRate > 0;
      if (live) return MetricValue(numOrDash(v.heartRate), 'bpm right now');
      if (v.liveHr.isNotEmpty) {
        return MetricValue(
            '${v.liveHr.last.value.round()}', 'bpm · latest recorded');
      }
      if (v.hrHistory.isNotEmpty) {
        return MetricValue('${v.hrHistory.last}', 'bpm · latest recorded');
      }
      return MetricValue(
        v.heartRate > 0 ? numOrDash(v.heartRate) : kNoData,
        v.heartRate > 0 ? 'bpm · latest recorded' : 'bpm · no reading',
      );
    case 'steps':
      final today = todaySteps(v);
      return MetricValue(
        today > 0 ? numOrDash(today) : kNoData,
        today > 0 ? 'steps today' : 'steps today · no reading',
      );
    case 'sleep':
      final s = v.lastSleep;
      return MetricValue(
        s == null ? kNoData : s.durationLabel,
        s == null ? 'last night · no session' : 'last night',
      );
    case 'spo2':
      return MetricValue(numOrDash(v.spo2), 'percent · spot result');
    case 'bloodPressure':
      return MetricValue(
        v.bpSystolic > 0 && v.bpDiastolic > 0
            ? '${v.bpSystolic}/${v.bpDiastolic}'
            : kNoData,
        'mmHg · systolic/diastolic',
      );
    case 'stress':
      final s = v.stress > 0
          ? v.stress
          : (v.stressSamples.isEmpty ? 0 : v.stressSamples.last);
      return MetricValue(numOrDash(s), '0–100 scale · latest');
    case 'hrv':
      final h = v.hrvSpot > 0
          ? v.hrvSpot
          : (v.hrvSamples.isEmpty ? 0 : v.hrvSamples.last);
      return MetricValue(numOrDash(h), 'milliseconds · latest');
    default:
      return const MetricValue(kNoData, '');
  }
}

/// One rendered statistic row. Missing values use [kNoData]; nothing inferred.
class MetricStat {
  const MetricStat(this.label, this.value, {this.subtitle});

  final String label;
  final String value;
  final String? subtitle;
}

/// Shared statistics over a series: average / highest / lowest, plus a
/// total only where summing means something (steps over the period, sleep
/// time). A summed "total bpm" or "total %" is nonsense and was removed.
List<MetricStat> metricStats(String id, List<double> values) {
  if (values.isEmpty) return const <MetricStat>[];
  final fmt = metricValueFormat(id);
  final avg = values.reduce((a, b) => a + b) / values.length;
  final hi = values.reduce((a, b) => a > b ? a : b);
  final lo = values.reduce((a, b) => a < b ? a : b);
  final rows = <MetricStat>[
    MetricStat('Average', fmt(avg)),
    MetricStat('Highest', fmt(hi)),
    MetricStat('Lowest', fmt(lo)),
  ];
  if (id == 'steps' || id == 'sleep') {
    final total = values.fold<double>(0, (a, b) => a + b);
    rows.add(MetricStat(id == 'sleep' ? 'Total time' : 'Total', fmt(total)));
  }
  return rows;
}

/// Metric-specific detail tiles only (live-HR status, raw RRI, steps
/// distance/calories/active). Source band and last-sync already live in
/// the hero/footnote — repeating them as tiles was clutter.
List<MetricStat> metricDetails(String id, Vitals v, AppStore store,
    {required int recordCount}) {
  final value = metricValue(id, v, store);
  final rows = <MetricStat>[];
  if (id == 'heartRate') {
    final hrIsFallback =
        store.liveHrPhase != LiveHrPhase.locked && value.text != kNoData;
    rows.add(MetricStat(
      'Live HR',
      store.liveHrStatus,
      subtitle: hrIsFallback
          ? 'Value above is the latest stored value, not a live reading'
          : 'From realtime readings from your band',
    ));
  }
  if (id == 'hrv' && v.latestRriMs != null) {
    rows.add(MetricStat(
      'Latest RRI (raw interval)',
      '${v.latestRriMs} ms',
      subtitle: 'Raw beat-to-beat interval, not an HRV score',
    ));
  }
  if (id == 'steps' && v.days.isNotEmpty) {
    final last = v.days.last;
    rows.add(MetricStat(
        'Distance',
        last.distanceKm > 0
            ? '${last.distanceKm.toStringAsFixed(2)} km'
            : kNoData));
    rows.add(MetricStat(
        'Calories', last.calories > 0 ? '${last.calories} kcal' : kNoData));
    rows.add(MetricStat('Active',
        last.activeMinutes > 0 ? '${last.activeMinutes} min' : kNoData));
  }
  return rows;
}

/// Past-day HR rows from real cmd-21 day pulls (never reconstructed).
List<Widget> pastDayRows(Vitals v) {
  final entries = v.dayHr.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final out = <Widget>[];
  for (final entry in entries) {
    final readings = entry.value.where((x) => x > 0).toList(growable: false);
    if (readings.isEmpty) continue;
    final average =
        readings.reduce((a, b) => a + b) / readings.length.toDouble();
    out.add(IosRow(
      title: '${entry.key.month}/${entry.key.day}',
      subtitle: '${readings.length} real readings',
      value: '${average.round()} bpm',
    ));
  }
  return out;
}

/// The one canonical metric detail page. Handles identity, title/units,
/// current value, history + ranges, chart, statistics, empty states,
/// measurement actions and data-source explanations — configured entirely
/// by [MetricDefinition], not by per-metric screen code.
class MetricDetailScreen extends StatefulWidget {
  const MetricDetailScreen(
      {super.key, required this.metricId, required this.store});

  final String metricId;
  final AppStore store;

  @override
  State<MetricDetailScreen> createState() => _MetricDetailScreenState();
}

class _MetricDetailScreenState extends State<MetricDetailScreen> {
  // Steps opens on today intraday (the page's whole point); other metrics
  // keep their mid-range default.
  late final int _initialRange = widget.metricId == 'steps' ? 0 : 1;
  late int _range = _initialRange;

  /// Specific calendar day picked via date pills; null = range trend mode.
  DateTime? _selectedDay;

  // No realtime streaming auto-starts on page open: heart rate comes from
  // the band's own interval logging (10-min default) read at sync. The
  // page's Measure button takes one bounded spot reading on demand.

  @override
  Widget build(BuildContext context) {
    final def = metricById(widget.metricId) ?? kMetricDefinitions.first;
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) => IosPage(
        title: def.title,
        slivers: metricDetailSlivers(context, def, widget.store,
            range: _range,
            onRangeChanged: (r) => setState(() {
                  _range = r;
                  _selectedDay = null;
                }),
            selectedDay: _selectedDay,
            onDayChanged: (d) => setState(() => _selectedDay = d)),
      ),
    );
  }
}

/// Slivers for the shared metric detail body; also reusable by embedding hosts.
/// [range] indexes [metricRangeLabels]; the host owns the selected value.
/// [selectedDay] (host-owned) switches the chart to that one calendar day —
/// the date-pill mode mirroring the Sleep page's per-night selector;
/// picking a range clears it.
List<Widget> metricDetailSlivers(
  BuildContext context,
  MetricDefinition def,
  AppStore store, {
  int range = 1,
  ValueChanged<int>? onRangeChanged,
  DateTime? selectedDay,
  ValueChanged<DateTime?>? onDayChanged,
}) {
  final v = store.vitals;
  final supported = def.capability == null || store.supports(def.capability!);
  final value = metricValue(def.id, v, store);
  final dayOptions = metricDayOptions(def.id, v);
  // One control layer only: metrics with real calendar dates are browsed
  // BY DAY (latest day by default); range pills exist only for metrics
  // whose band data has no dates. Never both stacked.
  final effectiveDay =
      selectedDay ?? (dayOptions.isNotEmpty ? dayOptions.last : null);
  final series = effectiveDay != null
      ? metricDaySeries(def.id, v, effectiveDay,
          hrIntervalMin: store.bandHrIntervalMin ?? store.hrIntervalMin)
      : metricSeries(def.id, v, range);
  final stats = metricStats(def.id, series.values);
  final details =
      metricDetails(def.id, v, store, recordCount: series.values.length);
  final rangeLabels = metricRangeLabels(def.id);
  // Right-hand hero stamp: the latest point's real date/time (date only
  // for midnight daily totals — never a fake-looking "00:00"), or the
  // last-sync recency when the series has no clock. It sits vertically
  // centred against the value block (not floating at the top), so the
  // header uses the full width as one balanced unit.
  final lastPointTime =
      series.times?.isNotEmpty == true ? series.times!.last : null;
  final heroStampLabel = lastPointTime != null ? 'LAST SAMPLE' : 'LAST SYNC';
  final heroStampValue = lastPointTime != null
      ? (lastPointTime.hour == 0 && lastPointTime.minute == 0
          ? shortDate(lastPointTime)
          : formatMetricTimestamp(lastPointTime))
      : relativeSynced(v.lastSyncAt);
  // One continuous flow with a tight rhythm — hero, controls, chart,
  // summary grid, actions, footnote. No stacked section cards, no
  // duplicate stat/detail row lists, no dead gaps between blocks.
  Widget sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: IosSpace.xs),
        child: Text(text.toUpperCase(),
            style: IosType.footnote.copyWith(
                color: IosColor.secondary(context), letterSpacing: 0.4)),
      );
  Widget hairline() => Container(
        height: 0.5,
        color: IosColor.separator(context).withValues(alpha: 0.35),
      );

  final summaryStats = <MetricStat>[
    // Steps leads with explicit whole-day totals (today so far + yesterday
    // completed) — the numbers users actually look for on this page.
    if (def.id == 'steps') ...<MetricStat>[
      MetricStat(
        'Today',
        todaySteps(v) > 0 ? '${todaySteps(v)} steps' : kNoData,
        subtitle: 'Whole-day total so far',
      ),
      if (yesterdayRecord(v) != null)
        MetricStat(
          'Yesterday',
          '${yesterdayRecord(v)!.steps} steps',
          subtitle: 'Completed full day',
        ),
    ],
    ...stats,
    ...details,
  ];
  final footnoteParts = <String>[
    if (def.sourceDescription != null) 'Source: ${def.sourceDescription!}.',
    if (def.id == 'spo2')
      'Trend shows one maximum per hour; the value above is a spot result. Missing hours stay blank.',
    if (def.id == 'bloodPressure')
      'Reference only — this band is not a medical device.',
    'Missing data shows as a dash — nothing is estimated.',
  ];

  return <Widget>[
    // ── Hero + controls + chart (one uninterrupted block) ──────────────
    SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.fromLTRB(IosSpace.md, IosSpace.md, IosSpace.md, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Balanced two-column hero: identity/value/unit left, the
            // sample stamp right — vertically centred against the value
            // block so the header reads as one unit across the full width.
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(def.icon, size: 18, color: def.color),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(def.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.footnote.copyWith(
                                    color: IosColor.secondary(context))),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        value.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (value.text == kNoData
                                ? IosType.title2
                                : IosType.metric)
                            .copyWith(
                                color: value.text == kNoData
                                    ? IosColor.tertiary(context)
                                    : IosColor.label(context)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value.unitLabel.isEmpty ? def.unit : value.unitLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption
                            .copyWith(color: IosColor.secondary(context)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: IosSpace.md),
                Flexible(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(heroStampValue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: IosType.subhead.copyWith(
                              color: IosColor.label(context),
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(heroStampLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: IosType.caption.copyWith(
                              color: IosColor.tertiary(context),
                              letterSpacing: 0.4)),
                    ],
                  ),
                ),
              ],
            ),
            if (!supported) ...<Widget>[
              const SizedBox(height: IosSpace.sm),
              Text(
                'Your band has not reported support for ${def.title.toLowerCase()}. '
                'Values below are honest placeholders until the capability bitmap confirms it.',
                style: IosType.caption
                    .copyWith(color: IosColor.secondary(context), height: 1.4),
              ),
            ],
            const SizedBox(height: IosSpace.sm),
            // The single control layer: the canonical date-picker row
            // when the metric has real calendar days, range pills only
            // when it does not. Never both.
            if (dayOptions.isNotEmpty &&
                effectiveDay != null &&
                onDayChanged != null)
              MetricDateRow(
                color: def.color,
                day: effectiveDay,
                firstDay: dayOptions.first,
                lastDay: dayOptions.last,
                onChanged: onDayChanged,
              )
            else if (dayOptions.isEmpty && rangeLabels.length > 1)
              PillSelector(
                labels: rangeLabels,
                expanded: true,
                selected: range.clamp(0, rangeLabels.length - 1),
                onChanged: onRangeChanged ?? (_) {},
              ),
            const SizedBox(height: IosSpace.sm),
            if (series.values.isEmpty)
              EmptyState(
                icon: def.icon,
                compact: true,
                title: 'No ${def.title.toLowerCase()} recorded yet',
                message: 'Connect and sync your band to fill this trend. '
                    'Missing data stays blank — nothing is estimated.',
              )
            else
              BarChart(
                values: series.values,
                color: def.color,
                height: 160,
                labels: series.labels,
                // Time-based + interactive: every bar is the value at its
                // real point in time; drag the graph to read any point.
                times: series.times,
                timeLabels: series.timeLabels,
                valueFormat: metricValueFormat(def.id),
                unitLabel: metricUnitSuffix(def.id),
                // Heart rate: zero baseline, data-scaled top.
                showValueTime: def.id == 'heartRate',
                fixedMin: def.id == 'heartRate' ? 0 : null,
                fixedMax: null,
              ),
          ],
        ),
      ),
    ),
    // ── Summary grid (statistics + details as tiles, not row lists) ────
    SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.fromLTRB(IosSpace.md, IosSpace.lg, IosSpace.md, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            hairline(),
            const SizedBox(height: IosSpace.md),
            sectionLabel('Summary'),
            if (stats.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: IosSpace.xs),
                child: Text('No data yet — sync your band to see statistics.',
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context))),
              ),
            if (summaryStats.isNotEmpty) MetricStatGrid(stats: summaryStats),
          ],
        ),
      ),
    ),
    // ── Steps: daily goal slider (full-bleed row, own padding) ─────────
    if (def.id == 'steps')
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, IosSpace.md, IosSpace.md, 0),
              child: hairline(),
            ),
            SliderRow(
              title: 'Daily step goal',
              valueLabel: '${store.stepGoal}',
              value: store.stepGoal.toDouble(),
              min: 1000,
              max: 30000,
              divisions: 29,
              subtitle: todaySteps(v) > 0
                  ? '${todaySteps(v)} today · '
                      '${(todaySteps(v) * 100 / store.stepGoal).round()}% of goal · '
                      'stored on this phone, not synced to the band'
                  : 'Stored on this phone; not synced to the band',
              onChanged: (x) => store.setStepGoal(x.round()),
            ),
          ],
        ),
      ),
    // ── Actions ─────────────────────────────────────────────────────────
    if (def.measureType != null && supported)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              IosSpace.md, IosSpace.sm, IosSpace.md, 0),
          child: IosButton(
            expanded: true,
            label: store.connected
                ? 'Measure ${def.title.toLowerCase()} now'
                : 'Connect the band to measure',
            onPressed: store.connected
                ? () async {
                    await store.measure(def.measureType!);
                  }
                : store.toggleConnection,
          ),
        ),
      ),
    // Heart-rate extra as one plain row: the sampling interval (picker
    // sheet — no fake-looking pill strip, no manual day-load button;
    // past days appear in the date picker once synced).
    if (def.id == 'heartRate')
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              IosSpace.md, IosSpace.lg, IosSpace.md, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              hairline(),
              const SizedBox(height: IosSpace.xs),
              IosRow(
                icon: CupertinoIcons.heart_fill,
                iconColor: IosIcon.heart(context),
                title: 'Band sampling',
                subtitle: store.bandHrIntervalMin != null
                    ? 'Band reports ${store.bandHrIntervalMin} min'
                    : 'Not reported by the band yet',
                value: '${store.hrIntervalMin} min',
                showChevron: true,
                onTap: () => _showHrIntervalPicker(context, store),
              ),
            ],
          ),
        ),
      ),
    SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.fromLTRB(IosSpace.md, IosSpace.lg, IosSpace.md, 0),
        child: _MetricFootnote(footnoteParts.join(' ')),
      ),
    ),
  ];
}

/// Two-column tile grid for summary statistics/details: label over value,
/// filling the width instead of a long sparse row list.
class MetricStatGrid extends StatelessWidget {
  const MetricStatGrid({super.key, required this.stats});

  final List<MetricStat> stats;

  Widget _tile(BuildContext context, MetricStat s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(s.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                IosType.footnote.copyWith(color: IosColor.secondary(context))),
        const SizedBox(height: 2),
        Text(s.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosType.subhead.copyWith(
                color: IosColor.label(context), fontWeight: FontWeight.w600)),
        if (s.subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(s.subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: IosType.caption
                    .copyWith(color: IosColor.tertiary(context), height: 1.35)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < stats.length; i += 2)
          Padding(
            padding:
                EdgeInsets.only(bottom: i + 2 < stats.length ? IosSpace.md : 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: _tile(context, stats[i])),
                const SizedBox(width: IosSpace.lg),
                Expanded(
                  child: i + 1 < stats.length
                      ? _tile(context, stats[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Native action-sheet picker for the band sampling interval presets.
void _showHrIntervalPicker(BuildContext context, AppStore store) {
  showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('Band sampling interval'),
      message: const Text('How often the band measures heart rate on its own.'),
      actions: <Widget>[
        for (final preset in AppStore.hrIntervalPresets)
          CupertinoActionSheetAction(
            isDefaultAction: preset == store.hrIntervalMin,
            onPressed: () {
              store.setHrIntervalMin(preset);
              Navigator.pop(ctx);
            },
            child: Text('$preset min'),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancel'),
      ),
    ),
  );
}

class _MetricFootnote extends StatelessWidget {
  const _MetricFootnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: IosSpace.md, vertical: IosSpace.xs),
      child: Text(text,
          style: IosType.caption
              .copyWith(color: IosColor.tertiary(context), height: 1.45)),
    );
  }
}
