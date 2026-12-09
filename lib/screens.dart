import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'ai.dart';
import 'app_info.dart';
import 'ble.dart';
import 'data_features.dart';
import 'models.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

const String _kNoData = '—';
String _num(num v) => v > 0 ? '${v.round()}' : _kNoData;

String _dayLetter(DateTime d) {
  const letters = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  return letters[d.weekday - 1];
}

String _relative(DateTime? t) {
  if (t == null) return 'Never synced';
  final mins = DateTime.now().difference(t).inMinutes;
  if (mins < 1) return 'Synced just now';
  if (mins < 60) return 'Synced $mins min ago';
  final hrs = mins ~/ 60;
  if (hrs < 24) return 'Synced $hrs h ago';
  return 'Synced ${hrs ~/ 24} d ago';
}

// ---------------------------------------------------------------------------
// Today
// ---------------------------------------------------------------------------

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.store,
    required this.onInsights,
    required this.onReminders,
    required this.onFocus,
    required this.onWorkout,
    required this.onMetric,
  });

  final AppStore store;
  final VoidCallback onInsights;
  final VoidCallback onReminders;
  final VoidCallback onFocus;
  final VoidCallback onWorkout;
  final ValueChanged<String> onMetric;

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
    final hrTimeline = v.hrTimeline;
    final recent =
        v.days.length > 7 ? v.days.sublist(v.days.length - 7) : v.days;
    final lastSleep = v.lastSleep;
    // Live history decode is authoritative; the day list is the fallback.
    final steps =
        v.steps > 0 ? v.steps : (recent.isEmpty ? 0 : recent.last.steps);
    // A cached heartRate is NOT a live reading. Only the transport's lock
    // tracker can claim "live"; everything else is labelled as recorded data.
    final hrLive = store.liveHrPhase == LiveHrPhase.locked && v.heartRate > 0;
    final hrValue = hrLive
        ? v.heartRate
        : (v.hrHistory.isNotEmpty
            ? v.hrHistory.last
            : (v.heartRate > 0 ? v.heartRate : 0));
    final hrUnit = hrLive
        ? 'bpm · live'
        : hrValue > 0
            ? 'bpm · latest recorded'
            : 'bpm · resting ${_num(v.restingHr)}';
    final hasAnyData = v.steps > 0 ||
        v.hrHistory.isNotEmpty ||
        v.days.isNotEmpty ||
        lastSleep != null;
    final avg = v.averageWeekSteps;
    final above = avg > 0 ? ((steps - avg) / avg * 100).round() : 0;
    final stepDelta = above != 0
        ? ' — ${above > 0 ? '+' : ''}$above% steps than your average'
        : '';
    final highlightSubtitle = !hasAnyData
        ? 'Connect your band to start collecting data.'
        : lastSleep != null
            ? '${lastSleep.durationLabel} of sleep on your last night$stepDelta.'
            : steps > 0
                ? '$steps steps recorded today$stepDelta.'
                : 'No readings recorded yet.';

    return IosPage(
      title: 'Today',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minSize: 0,
            onPressed: () =>
                store.connected ? store.disconnect() : store.connect(),
            child: Text(
              store.connecting
                  ? 'Connecting'
                  : store.connected
                      ? 'Connected'
                      : 'Connect',
              style: IosType.body.copyWith(
                color: store.connected
                    ? IosColor.label(context)
                    : IosColor.secondary(context),
              ),
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minSize: 0,
            onPressed: store.connected
                ? () => store.sync()
                : () => store.showMessage('Connect the band before syncing'),
            child: Text(store.syncing ? 'Syncing' : 'Sync',
                style: IosType.body.copyWith(
                  color: store.connected
                      ? IosColor.label(context)
                      : IosColor.secondary(context),
                )),
          ),
        ],
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.md),
            child: Text(
              DateTime.now()
                  .toIso8601String()
                  .substring(0, 10)
                  .replaceAll('-', ' / '),
              style:
                  IosType.footnote.copyWith(color: IosColor.secondary(context)),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Favorites',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.sm, IosSpace.sm, IosSpace.sm, IosSpace.sm),
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: MetricCard(
                          icon: CupertinoIcons.heart_fill,
                          label: 'Heart rate',
                          value: _num(hrValue),
                          unit: hrUnit,
                          color: IosColor.red,
                          wash: IosColor.redWash(context),
                          spark: hrTimeline
                              .skip(hrTimeline.length > 16
                                  ? hrTimeline.length - 16
                                  : 0)
                              .map((e) => e.value.toDouble())
                              .toList(),
                          onTap: () => onMetric('Heart rate'),
                        ),
                      ),
                      const SizedBox(width: IosSpace.sm),
                      Expanded(
                        child: MetricCard(
                          icon: CupertinoIcons.speedometer,
                          label: 'Steps',
                          value: _num(steps),
                          unit: 'of ${store.stepGoal} goal',
                          color: IosColor.blue,
                          wash: IosColor.blueWash(context),
                          spark: recent.map((d) => d.steps.toDouble()).toList(),
                          onTap: () => onMetric('Steps'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: IosSpace.sm),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: MetricCard(
                          icon: CupertinoIcons.moon_fill,
                          label: 'Sleep',
                          value: lastSleep == null
                              ? _kNoData
                              : '${lastSleep.totalMinutes ~/ 60}h ${lastSleep.totalMinutes % 60}m',
                          unit: 'last night',
                          color: IosColor.indigo,
                          wash: IosColor.indigoWash(context),
                          onTap: () => onMetric('Sleep'),
                        ),
                      ),
                      const SizedBox(width: IosSpace.sm),
                      Expanded(
                        child: MetricCard(
                          icon: CupertinoIcons.battery_100,
                          label: 'Battery',
                          value: _num(v.battery),
                          unit: v.charging ? 'charging' : 'band charge',
                          color: IosColor.green,
                          wash: IosColor.greenWash(context),
                          onTap: () => onMetric('Battery'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Highlights',
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    lastSleep == null ? 'Your week at a glance' : 'Last night',
                    style: IosType.headline
                        .copyWith(color: IosColor.label(context)),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    highlightSubtitle,
                    style: IosType.subhead.copyWith(
                        color: IosColor.secondary(context), height: 1.35),
                  ),
                  if (lastSleep != null) ...<Widget>[
                    // "Last night" header gets the real band stage graph —
                    // never the steps chart under a sleep headline.
                    const SizedBox(height: IosSpace.lg),
                    SleepStageBar(session: lastSleep, height: 120),
                  ] else if (recent.isNotEmpty) ...<Widget>[
                    const SizedBox(height: IosSpace.lg),
                    StepsChart(days: recent, goal: store.stepGoal),
                    const SizedBox(height: IosSpace.xs),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: recent
                          .map((d) => Text(
                                _dayLetter(d.date),
                                style: IosType.caption.copyWith(
                                    color: IosColor.secondary(context)),
                              ))
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Quick actions',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.chart_bar_fill,
                title: 'Insights',
                subtitle: 'Trends from your synced data',
                onTap: onInsights,
                showChevron: true,
              ),
              IosRow(
                icon: CupertinoIcons.bell,
                title: 'Reminders',
                subtitle: store.reminders ? 'Reminders on' : 'Currently off',
                onTap: onReminders,
                showChevron: true,
              ),
              IosRow(
                icon: CupertinoIcons.timer,
                title: 'Focus',
                subtitle: 'Calm work intervals',
                onTap: onFocus,
                showChevron: true,
              ),
              IosRow(
                icon: CupertinoIcons.flame_fill,
                title: 'Workout',
                subtitle: 'Record a session',
                onTap: onWorkout,
                showChevron: true,
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
            child: Text(
              _relative(v.lastSyncAt),
              style:
                  IosType.footnote.copyWith(color: IosColor.tertiary(context)),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Insights
// ---------------------------------------------------------------------------

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({
    super.key,
    required this.store,
    required this.aiConfig,
    required this.reportStore,
  });
  final AppStore store;
  final AiConfig aiConfig;
  final AiReportStore reportStore;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _metric = 1;
  int _range = 1;
  bool _aiBusy = false;
  late final GeminiHealthAi _ai = GeminiHealthAi(config: widget.aiConfig);

  Future<void> _openAiReport(BuildContext context) async {
    if (_aiBusy) return;
    final consent = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Send health summary?'),
        content: const SingleChildScrollView(
          child: Text(
            'This sends daily aggregates of steps, heart rate, SpO₂, stress, '
            'HRV, blood pressure and sleep stages to Google Gemini.\n\n'
            'No battery level, notification text, messages or raw BLE frames '
            'are sent. You can decline and nothing leaves the phone.',
          ),
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Don’t send'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (consent != true || !context.mounted) return;

    // The real builder produces a 7-day detail + older-rollup prompt from the
    // same data the export uses; missing values are never fabricated.
    final summary =
        AiSummaryBuilder(enabled: true).buildPrompt(widget.store.vitals);

    setState(() => _aiBusy = true);
    // Consent here is per tap, so allow this one request — but restore the
    // previous state afterwards instead of clobbering the persisted opt-in.
    final previous = widget.aiConfig.enabled;
    widget.aiConfig.enable();
    late final AiResult result;
    try {
      result = await _ai.analyzeSafe(summary);
    } finally {
      widget.aiConfig.enabled = previous;
    }
    if (!context.mounted) return;
    setState(() => _aiBusy = false);

    final String title;
    final String body;
    switch (result) {
      case AiSuccess(:final report):
        await widget.reportStore.save(report);
        title = 'Health insights';
        body =
            '${report.quickSummary}\n\n${report.recommendations.join('\n• ')}';
      case AiUnavailable(:final displayMessage):
        title = 'AI unavailable';
        body = displayMessage;
    }
    if (!context.mounted) return;
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: <Widget>[
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  static const List<String> _metrics = <String>[
    'Heart rate',
    'Steps',
    'Sleep',
    'SpO₂'
  ];

  /// Range labels per metric. They say what the range really covers: hours
  /// for the sample series (heart rate, SpO₂), days/nights for the daily
  /// lists. No more ambiguous "D / W / M".
  List<String> get _rangeLabels => switch (_metric) {
        0 => const <String>['3h', '12h', '24h'],
        1 => const <String>['7d', '30d', '90d'],
        2 => const <String>['7n', '30n', '90n'],
        _ => const <String>['6h', '12h', '24h'],
      };

  /// The selected series plus the real per-point timestamps when the metric
  /// has them (heart rate). Null times = the metric has no per-point clock.
  ({List<double> values, List<DateTime>? times}) _series(Vitals v) {
    switch (_metric) {
      case 0:
        final timeline = v.hrTimeline;
        if (timeline.isEmpty) {
          // Older cache without timestamps: keep the most recent samples and
          // do NOT invent a clock.
          final limit = _range == 0 ? 36 : (_range == 1 ? 144 : 288);
          final history = v.hrHistory;
          final cut = history.length > limit
              ? history.sublist(history.length - limit)
              : history;
          return (
            values: cut.map((e) => e.toDouble()).toList(),
            times: null,
          );
        }
        // Real time window over the real timeline (the band's own interval).
        final minutes = _range == 0 ? 180 : (_range == 1 ? 720 : 1440);
        final cutoff = DateTime.now().subtract(Duration(minutes: minutes));
        final windowed = timeline.where((s) => s.time.isAfter(cutoff)).toList();
        // If the band logged nothing inside the window, show its newest
        // samples with their real times rather than an empty chart.
        final shown = windowed.isNotEmpty
            ? windowed
            : timeline.sublist(timeline.length > 12 ? timeline.length - 12 : 0);
        return (
          values: shown.map((s) => s.value.toDouble()).toList(),
          times: shown.map((s) => s.time).toList(),
        );
      case 1:
        final limit = _range == 0 ? 7 : (_range == 1 ? 30 : 90);
        final days = v.days.length > limit
            ? v.days.sublist(v.days.length - limit)
            : v.days;
        return (
          values: days.map((d) => d.steps.toDouble()).toList(),
          times: null,
        );
      case 2:
        final limit = _range == 0 ? 7 : (_range == 1 ? 30 : 90);
        final nights = v.sleep.length > limit
            ? v.sleep.sublist(v.sleep.length - limit)
            : v.sleep;
        return (
          values: nights.map((s) => s.totalMinutes.toDouble()).toList(),
          times: null,
        );
      default:
        final limit = _range == 0 ? 6 : (_range == 1 ? 12 : 24);
        final series = v.spo2Series;
        final cut = series.length > limit
            ? series.sublist(series.length - limit)
            : series;
        return (
          values: cut.map((e) => e.toDouble()).toList(),
          times: null,
        );
    }
  }

  Color get _color => <Color>[
        IosColor.red,
        IosColor.blue,
        IosColor.indigo,
        IosColor.teal
      ][_metric];

  @override
  Widget build(BuildContext context) {
    final series = _series(widget.store.vitals);
    final values = series.values;
    final avg =
        values.isEmpty ? 0 : values.reduce((a, b) => a + b) / values.length;
    final hi = values.isEmpty ? 0 : values.reduce(math.max);
    final lo = values.isEmpty ? 0 : values.reduce(math.min);
    final total = values.fold<double>(0, (a, b) => a + b);

    String fmt(num x) {
      if (values.isEmpty) return _kNoData;
      if (_metric == 2) return '${x.round() ~/ 60}h ${x.round() % 60}m';
      return x.round().toString();
    }

    return IosPage(
      title: 'Insights',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minSize: 0,
        onPressed: widget.store.connected
            ? () => widget.store.sync()
            : () => widget.store.showMessage('Connect the band before syncing'),
        child: Text('Sync',
            style: IosType.body.copyWith(
              color: widget.store.connected
                  ? IosColor.label(context)
                  : IosColor.secondary(context),
            )),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.md),
            child: CupertinoSegmentedControl<int>(
              selectedColor: CupertinoColors.black,
              unselectedColor: CupertinoColors.white,
              borderColor: CupertinoColors.transparent,
              pressedColor: CupertinoColors.systemGrey5,
              groupValue: _metric,
              onValueChanged: (v) => setState(() => _metric = v),
              children: <int, Widget>{
                0: const Padding(
                    padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                    child: Text('Heart')),
                1: const Padding(
                    padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                    child: Text('Steps')),
                2: const Padding(
                    padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                    child: Text('Sleep')),
                3: const Padding(
                    padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                    child: Text('SpO₂')),
              },
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, IosSpace.md, IosSpace.md, IosSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // Expanded so the explicit range labels (3h/12h/24h)
                      // can never push the title off a narrow screen.
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(_metrics[_metric],
                                style: IosType.footnote.copyWith(
                                    color: IosColor.secondary(context))),
                            const SizedBox(height: 4),
                            Text(fmt(avg),
                                style: (fmt(avg) == _kNoData
                                        ? IosType.title3
                                        : IosType.metric)
                                    .copyWith(
                                        color: fmt(avg) == _kNoData
                                            ? IosColor.tertiary(context)
                                            : IosColor.label(context))),
                            Text('average',
                                style: IosType.caption.copyWith(
                                    color: IosColor.secondary(context))),
                          ],
                        ),
                      ),
                      const SizedBox(width: IosSpace.sm),
                      CupertinoSegmentedControl<int>(
                        selectedColor: CupertinoColors.black,
                        unselectedColor: CupertinoColors.white,
                        borderColor: CupertinoColors.transparent,
                        pressedColor: CupertinoColors.systemGrey5,
                        groupValue: _range,
                        onValueChanged: (v) => setState(() => _range = v),
                        children: <int, Widget>{
                          for (var i = 0; i < _rangeLabels.length; i++)
                            i: Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: IosSpace.xs, vertical: 5),
                                child: Text(_rangeLabels[i])),
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: IosSpace.lg),
                  BarChart(
                    values: values,
                    color: _color,
                    labels: const <String>['Older', 'Recent'],
                    // Heart rate: real per-sample time and an absolute bpm
                    // scale (0..220) so a flat series is not shrunk.
                    times: series.times,
                    showValueTime: _metric == 0,
                    fixedMin: _metric == 0 ? 0 : null,
                    fixedMax: _metric == 0 ? 220 : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Statistics',
            children: values.isEmpty
                ? <Widget>[
                    const IosRow(
                      title: 'No data yet',
                      subtitle: 'Sync your band to see statistics',
                      isLast: true,
                    ),
                  ]
                : <Widget>[
                    IosRow(title: 'Average', value: fmt(avg)),
                    IosRow(title: 'Highest', value: fmt(hi)),
                    IosRow(title: 'Lowest', value: fmt(lo)),
                    IosRow(
                        title: _metric == 2 ? 'Total time' : 'Total',
                        value: fmt(total),
                        isLast: true),
                  ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Insight',
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Row(
                children: <Widget>[
                  const Icon(CupertinoIcons.lightbulb,
                      size: 20, color: IosColor.orange),
                  const SizedBox(width: IosSpace.sm),
                  Expanded(
                    child: Text(
                      values.isEmpty
                          ? 'No ${_metrics[_metric].toLowerCase()} records yet. '
                              'Sync your band to see a trend.'
                          : 'Your ${_metrics[_metric].toLowerCase()} reading is based on '
                              '${values.length} record${values.length == 1 ? '' : 's'}. '
                              'More data gives a clearer trend.',
                      style: IosType.subhead.copyWith(
                          color: IosColor.secondary(context), height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Intelligence',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.sparkles,
                title: _aiBusy ? 'Analysing…' : 'AI health report',
                subtitle: 'Opt-in — Gemini 3 — aggregated data only',
                showChevron: true,
                isLast: true,
                onTap: _aiBusy ? null : () => _openAiReport(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Track
// ---------------------------------------------------------------------------

class TrackScreen extends StatelessWidget {
  const TrackScreen({super.key, required this.store, this.onFeature});
  final AppStore store;
  final ValueChanged<String>? onFeature;

  static String _durLabel(int minutes) {
    if (minutes <= 0) return '0m';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return h > 0 ? '${h}h ${m}m' : '${m}m';
  }

  /// Nap rows from the band's lunch-sleep protocol (bc 0x3E), most recent
  /// first, capped at 3. Real band data only — empty list renders nothing.
  static List<Widget> _napRows(List<NapSession> naps) {
    if (naps.isEmpty) return const <Widget>[];
    final sorted = (List<NapSession>.of(naps)
          ..sort((a, b) => b.start.compareTo(a.start)))
        .take(3)
        .toList();
    final out = <Widget>[];
    String hm(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    for (var i = 0; i < sorted.length; i++) {
      final n = sorted[i];
      final today = DateTime.now();
      final isToday = n.start.year == today.year &&
          n.start.month == today.month &&
          n.start.day == today.day;
      out.add(IosRow(
        icon: CupertinoIcons.moon_stars_fill,
        iconColor: IosColor.indigo,
        title: 'Nap · ${isToday ? 'today' : 'day ${n.dayIndex}'} '
            '${hm(n.start)}–${hm(n.end)}',
        subtitle: 'Reported by the band',
        value: _durLabel(n.totalMinutes),
        isLast: false,
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
    final monochrome = IosColor.label(context);
    final today = v.days.isEmpty ? null : v.days.last;
    final steps = v.steps > 0 ? v.steps : (today?.steps ?? 0);
    final distanceKm = today?.distanceKm ?? 0;
    final calories = today?.calories ?? 0;
    final activeMinutes = today?.activeMinutes ?? 0;
    final hasToday =
        steps > 0 || distanceKm > 0 || calories > 0 || activeMinutes > 0;

    // Heart-rate rows read the ONE canonical series (history + live).
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final hrToday =
        v.hrTimeline.where((r) => !r.time.isBefore(dayStart)).toList();
    final live = v.liveHr.isEmpty ? null : v.liveHr.last;
    final latestHr = live ?? (hrToday.isEmpty ? null : hrToday.last);
    final hrMin =
        hrToday.isEmpty ? 0 : hrToday.map((r) => r.value).reduce(math.min);
    final hrMax =
        hrToday.isEmpty ? 0 : hrToday.map((r) => r.value).reduce(math.max);

    final sleep = v.lastSleep;

    return IosPage(
      title: 'Track',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Today · from your band',
            children: !hasToday
                ? <Widget>[
                    const IosRow(
                      title: 'No band data yet',
                      subtitle: 'Connect and sync from the Band tab',
                      isLast: true,
                    ),
                  ]
                : <Widget>[
                    IosRow(
                      icon: CupertinoIcons.speedometer,
                      iconColor: monochrome,
                      title: 'Steps',
                      subtitle: 'Reported by the band',
                      value: steps > 0 ? '$steps' : _kNoData,
                    ),
                    IosRow(
                      icon: CupertinoIcons.location,
                      iconColor: monochrome,
                      title: 'Distance',
                      subtitle: 'Reported by the band',
                      value: distanceKm > 0
                          ? '${distanceKm.toStringAsFixed(2)} km'
                          : _kNoData,
                    ),
                    IosRow(
                      icon: CupertinoIcons.flame_fill,
                      iconColor: monochrome,
                      title: 'Calories',
                      subtitle: 'Reported by the band',
                      value: calories > 0 ? '$calories kcal' : _kNoData,
                    ),
                    IosRow(
                      icon: CupertinoIcons.stopwatch,
                      iconColor: monochrome,
                      title: 'Active minutes',
                      subtitle: 'Reported by the band',
                      value:
                          activeMinutes > 0 ? '$activeMinutes min' : _kNoData,
                      isLast: true,
                    ),
                  ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Heart rate',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.heart_fill,
                iconColor: IosColor.red,
                title: 'Latest',
                subtitle: live != null
                    ? 'bpm · live now'
                    : (latestHr != null
                        ? 'bpm · latest recorded'
                        : 'No readings yet'),
                value: _num(latestHr?.value ?? 0),
              ),
              IosRow(
                icon: CupertinoIcons.waveform,
                iconColor: monochrome,
                title: "Today's range",
                subtitle: hrToday.isEmpty
                    ? 'No samples today'
                    : '${hrToday.length} samples from the band',
                value: hrToday.isEmpty ? _kNoData : '$hrMin–$hrMax bpm',
              ),
              IosRow(
                icon: CupertinoIcons.moon_fill,
                iconColor: IosColor.indigo,
                title: 'Resting heart rate',
                subtitle:
                    v.restingHr > 0 ? 'This morning' : 'No reading recorded',
                value: _num(v.restingHr),
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Sleep',
            children: <Widget>[
              sleep == null
                  ? const IosRow(
                      title: 'No sleep session recorded',
                      subtitle: 'The band logs sleep automatically',
                      isLast: false,
                    )
                  : IosRow(
                      icon: CupertinoIcons.moon_fill,
                      iconColor: IosColor.indigo,
                      title: 'Last night',
                      subtitle:
                          'Deep ${_durLabel(sleep.deepMinutes)} · Light ${_durLabel(sleep.lightMinutes)} · REM ${_durLabel(sleep.remMinutes)}',
                      value: sleep.durationLabel,
                      showChevron: true,
                      onTap: () => onFeature?.call('sleep'),
                    ),
              // Naps recorded on the band (bc 0x3E lunch-sleep protocol).
              // Real band data only; absent until the band sends them.
              ..._napRows(v.naps),
              if (sleep == null && v.naps.isEmpty)
                const IosRow(
                  title: 'No naps recorded',
                  subtitle: 'The band reports naps with the sleep sync',
                  isLast: true,
                )
              else if (v.naps.isNotEmpty)
                IosRow(
                  title: v.naps.length == 1
                      ? '1 nap on the band'
                      : '${v.naps.length} naps on the band',
                  subtitle: 'Lunch-sleep protocol (bc 0x3E)',
                  isLast: true,
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Explore',
            children: <Widget>[
              IosRow(
                  icon: CupertinoIcons.moon_fill,
                  iconColor: monochrome,
                  title: 'Sleep detail',
                  subtitle: 'Stages, timeline, awake and totals',
                  showChevron: true,
                  onTap: () => onFeature?.call('sleep')),
              IosRow(
                  icon: CupertinoIcons.stopwatch,
                  iconColor: monochrome,
                  title: 'Sport',
                  subtitle: '176 sport modes',
                  showChevron: true,
                  onTap: () => onFeature?.call('sport')),
              IosRow(
                  icon: CupertinoIcons.alarm,
                  iconColor: monochrome,
                  title: 'Alarms',
                  subtitle: 'Silent band alarms',
                  showChevron: true,
                  onTap: () => onFeature?.call('alarms')),
              IosRow(
                  icon: CupertinoIcons.waveform,
                  iconColor: monochrome,
                  title: 'All vitals',
                  subtitle: 'SpO₂, BP, stress, HRV, temperature',
                  showChevron: true,
                  onTap: () => onFeature?.call('vitals')),
              IosRow(
                  icon: CupertinoIcons.bell,
                  iconColor: monochrome,
                  title: 'Find band',
                  subtitle: 'Trigger a haptic',
                  showChevron: true,
                  onTap: () => onFeature?.call('find')),
              IosRow(
                  icon: CupertinoIcons.arrow_right_arrow_left,
                  iconColor: monochrome,
                  title: 'Data & sync',
                  subtitle: 'Export, import, Health Connect',
                  showChevron: true,
                  isLast: true,
                  onTap: () => onFeature?.call('data')),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
            child: Text(
              'Everything on this page comes from the band. There is no manual '
              'logging — nothing here is typed in or estimated by hand.',
              textAlign: TextAlign.center,
              style: IosType.footnote,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Band
// ---------------------------------------------------------------------------

class BandScreen extends StatelessWidget {
  const BandScreen({super.key, required this.store});
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
    final status = store.connecting
        ? 'Connecting…'
        : store.connected
            ? 'Connected'
            : 'Not connected';
    final pip = store.connected ? IosColor.green : IosColor.gray;

    return IosPage(
      title: 'Band',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minSize: 0,
        onPressed: store.connected
            ? () => store.sync()
            : () => store.showMessage('Connect the band before syncing'),
        child: Text(store.syncing ? 'Syncing' : 'Sync',
            style: IosType.body.copyWith(
              color: store.connected
                  ? IosColor.label(context)
                  : IosColor.secondary(context),
            )),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(CupertinoIcons.gauge,
                          size: 26, color: CupertinoColors.black),
                      const SizedBox(width: IosSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(v.deviceName,
                                style: IosType.title3
                                    .copyWith(color: IosColor.label(context))),
                            const SizedBox(height: 3),
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                      color: pip,
                                      borderRadius: BorderRadius.circular(3)),
                                ),
                                const SizedBox(width: 6),
                                Text(status,
                                    style: IosType.footnote.copyWith(
                                        color: IosColor.secondary(context))),
                              ],
                            ),
                          ],
                        ),
                      ),
                      BatteryRing(value: v.battery),
                    ],
                  ),
                  const SizedBox(height: IosSpace.sm),
                  Text(
                    v.battery > 0
                        ? (v.charging
                            ? 'Charging now'
                            : 'Battery reported by the band')
                        : 'Waiting for battery level',
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context)),
                  ),
                  const SizedBox(height: IosSpace.md),
                  IosButton(
                    expanded: true,
                    label: store.connecting
                        ? 'Connecting…'
                        : store.connected
                            ? 'Disconnect'
                            : 'Connect band',
                    onPressed: () =>
                        store.connected ? store.disconnect() : store.connect(),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Device information',
            children: <Widget>[
              IosRow(
                  icon: CupertinoIcons.info,
                  title: 'Firmware',
                  value: v.firmware),
              IosRow(
                  icon: CupertinoIcons.bluetooth,
                  title: 'Connection',
                  value: store.connected ? 'Active' : 'Inactive'),
              IosRow(
                  icon: CupertinoIcons.battery_100,
                  title: 'Charge',
                  value: v.battery > 0 ? '${v.battery}%' : _kNoData),
              IosRow(
                  icon: CupertinoIcons.exclamationmark_triangle,
                  title: 'Last error',
                  subtitle: store.lastErrorAt == null
                      ? null
                      : _relative(store.lastErrorAt),
                  value: store.lastError ?? 'None'),
              IosRow(
                  icon: CupertinoIcons.bolt_fill,
                  title: 'Last band event',
                  subtitle: 'Alerts and reminders fired on the band itself',
                  value: store.lastBandEvent ?? 'None',
                  isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'What the band does',
            children: <Widget>[
              const IosRow(
                  icon: CupertinoIcons.heart_fill,
                  iconColor: IosColor.red,
                  iconWash: Color(0x00FFFFFF),
                  title: 'Live heart rate',
                  subtitle: 'Streamed while connected'),
              const IosRow(
                  icon: CupertinoIcons.waveform,
                  title: 'Silent haptics',
                  subtitle: 'Alarms, nudges, find band'),
              const IosRow(
                  icon: CupertinoIcons.lock_fill,
                  iconColor: IosColor.green,
                  iconWash: Color(0x00FFFFFF),
                  title: 'On-device privacy',
                  subtitle: 'Notification text never leaves the phone',
                  isLast: true),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
            child: Text(
              'H59 is screenless. Every reading and control lives here on your phone.',
              textAlign: TextAlign.center,
              style: IosType.footnote,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store, this.onFeature});
  final AppStore store;
  final ValueChanged<String>? onFeature;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final rawName = store.vitals.deviceName;
    final bandName = rawName.isEmpty || rawName == 'Unknown band'
        ? 'No band bound'
        : rawName;
    return IosPage(
      title: 'Settings',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
              child: Row(
                children: <Widget>[
                  const Icon(CupertinoIcons.person_fill,
                      size: 30, color: CupertinoColors.black),
                  const SizedBox(width: IosSpace.sm),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(bandName, style: IosType.title3),
                      const SizedBox(height: 2),
                      Text(
                          store.connected
                              ? 'Connected band'
                              : 'No profile on device',
                          style: IosType.footnote),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Band',
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text('Daily step goal', style: IosType.body),
                        Text('${store.stepGoal}',
                            style: IosType.headline
                                .copyWith(color: IosColor.label(context))),
                      ],
                    ),
                    CupertinoSlider(
                      activeColor: CupertinoColors.black,
                      value: store.stepGoal.toDouble(),
                      min: 1000,
                      max: 30000,
                      divisions: 29,
                      onChanged: (v) => store.setStepGoal(v.round()),
                    ),
                  ],
                ),
              ),
              _switchRow(
                  context,
                  'Auto sync',
                  'Periodic pull: ${store.syncIntervalMinutes} min (0 = manual)',
                  store.autoSync,
                  store.setAutoSync),
              _switchRow(
                  context,
                  'Heart rate alerts',
                  'Notify me outside my usual range',
                  store.hrAlerts,
                  store.setHrAlerts),
              _switchRow(context, 'Haptics', 'Soft taps on actions',
                  store.haptics, store.setHaptics,
                  isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Notifications',
            children: <Widget>[
              _switchRow(
                  context,
                  'Reminders',
                  'Band sedentary + drink reminders (inferred, unverified)',
                  store.reminders,
                  store.setReminders),
              _switchRow(
                  context,
                  'Quiet hours',
                  'Suppress app haptics + reminders',
                  store.quietHours,
                  store.setQuietHours,
                  isLast: true),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: IosSpace.sm),
            child: Text(
              'The interface is always a white canvas with black text; '
              'colour is reserved for health data.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Privacy',
            children: <Widget>[
              const IosRow(
                icon: CupertinoIcons.lock_fill,
                iconColor: IosColor.green,
                iconWash: Color(0x00FFFFFF),
                title: 'On-device processing',
                subtitle: 'Notification text never leaves this phone',
              ),
              IosRow(
                title: 'Replay setup',
                subtitle: 'Show the welcome flow again',
                showChevron: true,
                onTap: store.restartOnboarding,
              ),
              IosRow(
                icon: CupertinoIcons.trash,
                title: 'Delete all data on this phone',
                subtitle:
                    'Health data, settings, AI key + consent, band binding',
                showChevron: true,
                isLast: true,
                onTap: () => _confirmWipe(context),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'About',
            children: <Widget>[
              const IosRow(title: 'Version', value: kAppVersion),
              IosRow(
                  title: 'Firmware',
                  value: store.vitals.firmware,
                  isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Advanced',
            children: <Widget>[
              IosRow(
                  icon: CupertinoIcons.sparkles,
                  title: 'AI insights',
                  subtitle: 'Opt-in Gemini 3 health report',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('ai')),
              IosRow(
                  icon: CupertinoIcons.power,
                  title: 'Device control',
                  subtitle: 'Alarms, reminders, gestures, power',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('devicectl')),
              IosRow(
                  icon: CupertinoIcons.bell_fill,
                  title: 'Band alerts',
                  subtitle: 'Notification access + per-category buzz rules',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('push')),
              IosRow(
                  icon: CupertinoIcons.question_circle,
                  title: 'Permissions guide',
                  subtitle: 'Bluetooth, notifications, calls, location',
                  showChevron: true,
                  isLast: true,
                  onTap: () => widget.onFeature?.call('permissions')),
            ],
          ),
        ),
      ],
    );
  }

  /// Destructive but honest: states exactly what is wiped (everything on this
  /// phone, incl. the band binding and AI consent) and what is NOT touched
  /// (the band's own data and alarms — those need a live link).
  Future<void> _confirmWipe(BuildContext context) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Delete all data on this phone?'),
        content: const Text(
          'Deletes synced health data, settings, the saved AI key and consent, '
          'and the band binding stored on this phone. The band itself keeps '
          'its own data and alarms. The welcome flow will show again.',
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('Delete'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.store.tap();
      await widget.store.wipeAllData();
    }
  }

  Widget _switchRow(BuildContext context, String title, String subtitle,
      bool value, ValueChanged<bool> onChanged,
      {bool isLast = false}) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(
          IosSpace.md, IosSpace.xs, IosSpace.sm, IosSpace.xs),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(
                bottom:
                    BorderSide(color: IosColor.separator(context), width: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: IosType.body),
                const SizedBox(height: 1),
                Text(subtitle,
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context))),
              ],
            ),
          ),
          CupertinoSwitch(
              activeColor: CupertinoColors.black,
              value: value,
              onChanged: onChanged),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Metric detail
// ---------------------------------------------------------------------------

class DetailScreen extends StatelessWidget {
  const DetailScreen({super.key, required this.metric, required this.store});
  final String metric;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
    late final List<double> values;
    late final Color color;
    late final String value;
    late final String unit;
    List<DateTime>? hrTimes;

    switch (metric) {
      case 'Heart rate':
        // Real timestamped timeline preferred; no reconstructed spacing.
        final timeline = v.hrTimeline;
        if (timeline.isNotEmpty) {
          values = timeline.map((s) => s.value.toDouble()).toList();
          hrTimes = timeline.map((s) => s.time).toList();
        } else {
          values = v.hrHistory.map((e) => e.toDouble()).toList();
        }
        color = IosColor.red;
        final live = store.liveHrPhase == LiveHrPhase.locked && v.heartRate > 0;
        value = live
            ? _num(v.heartRate)
            : v.hrHistory.isNotEmpty
                ? '${v.hrHistory.last}'
                : (v.heartRate > 0 ? _num(v.heartRate) : _kNoData);
        unit = live
            ? 'bpm right now'
            : value == _kNoData
                ? 'bpm · no reading'
                : 'bpm · latest recorded';
        break;
      case 'Steps':
        values = v.days.map((d) => d.steps.toDouble()).toList();
        color = IosColor.blue;
        value = v.steps > 0
            ? _num(v.steps)
            : _num(v.days.isEmpty ? 0 : v.days.last.steps);
        unit = 'steps today';
        break;
      case 'Sleep':
        values = v.sleep.map((s) => s.totalMinutes.toDouble()).toList();
        color = IosColor.indigo;
        value = v.lastSleep == null
            ? _kNoData
            : '${v.lastSleep!.totalMinutes ~/ 60}h ${v.lastSleep!.totalMinutes % 60}m';
        unit = 'last night';
        break;
      default:
        // The band reports only a current level; no battery series exists.
        values = <double>[];
        color = IosColor.green;
        value = v.battery > 0 ? '${v.battery}%' : _kNoData;
        unit = v.battery > 0 ? 'current band charge' : 'waiting for a reading';
    }

    return IosPage(
      title: metric,
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(value,
                      style: IosType.metric
                          .copyWith(color: IosColor.label(context))),
                  const SizedBox(height: 2),
                  Text(unit,
                      style: IosType.footnote
                          .copyWith(color: IosColor.secondary(context))),
                  const SizedBox(height: IosSpace.lg),
                  if (values.isEmpty)
                    Text(
                      metric == 'Battery'
                          ? 'Battery history is not recorded — only the current level is available.'
                          : 'No $metric history recorded yet.',
                      style: IosType.subhead.copyWith(
                          color: IosColor.secondary(context), height: 1.35),
                    )
                  else
                    BarChart(
                        values: values,
                        color: color,
                        height: 170,
                        times: hrTimes,
                        showValueTime: metric == 'Heart rate',
                        // absolute bpm scale for HR, not per-slice scaling
                        fixedMin: metric == 'Heart rate' ? 0 : null,
                        fixedMax: metric == 'Heart rate' ? 220 : null),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Details',
            children: <Widget>[
              IosRow(title: 'Source', value: v.deviceName),
              IosRow(
                  title: 'Last sync',
                  value: _relative(v.lastSyncAt).replaceFirst('Synced ', '')),
              if (metric == 'Steps' && v.days.isNotEmpty) ...<Widget>[
                IosRow(
                    title: 'Distance',
                    value: v.days.last.distanceKm > 0
                        ? '${v.days.last.distanceKm.toStringAsFixed(2)} km'
                        : _kNoData),
                IosRow(
                    title: 'Calories',
                    value: v.days.last.calories > 0
                        ? '${v.days.last.calories} kcal'
                        : _kNoData),
                IosRow(
                    title: 'Active',
                    value: v.days.last.activeMinutes > 0
                        ? '${v.days.last.activeMinutes} min'
                        : _kNoData),
              ],
              IosRow(title: 'Records', value: '${values.length}', isLast: true),
            ],
          ),
        ),
      ],
    );
  }
}
