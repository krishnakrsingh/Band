import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'ai.dart';
import 'app_info.dart';
import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
import 'formatting.dart';
import 'metric_detail.dart';
import 'models.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// Today
// ---------------------------------------------------------------------------

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.store,
    required this.onInsights,
    required this.onReminders,
    required this.onWorkout,
    required this.onMetric,
    this.onOpenBand,
  });

  final AppStore store;
  final VoidCallback onInsights;
  final VoidCallback onReminders;
  final VoidCallback onWorkout;
  final ValueChanged<String> onMetric;
  final VoidCallback? onOpenBand;

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
    final hrTimeline = v.hrTimeline;
    final recent =
        v.days.length > 7 ? v.days.sublist(v.days.length - 7) : v.days;
    final lastSleep = v.lastSleep;
    // Never label yesterday's recorded total as today's reading. The band's
    // current-day total is authoritative; absence stays honestly absent.
    final steps = v.steps;
    final hasSteps = v.steps > 0;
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
            : 'bpm · no reading';
    final hasAnyData = hasSteps ||
        v.hrHistory.isNotEmpty ||
        v.days.isNotEmpty ||
        lastSleep != null;
    final avg = v.averageWeekSteps;
    final above = hasSteps && avg > 0 ? ((steps - avg) / avg * 100).round() : 0;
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

    final bandName = v.deviceName.isEmpty || v.deviceName == 'Unknown band'
        ? 'Band'
        : v.deviceName;
    final status = store.connecting
        ? 'Connecting…'
        : store.connected
            ? '$bandName connected'
            : 'Band not connected';

    return IosPage(
      title: 'Today',
      // Only Sync lives in the nav bar. The connection status is a tappable
      // strip below the date: at large Dynamic Type a text button + Sync in
      // the trailing slot cannot both fit.
      trailing: SyncButton(
        connected: store.connected,
        syncing: store.syncing,
        onSync: store.sync,
        onBlocked: () => store.showMessage('Connect the band before syncing'),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.md),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    friendlyDate(DateTime.now()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context)),
                  ),
                ),
                const SizedBox(width: IosSpace.xs),
                Flexible(
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: onOpenBand,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: store.connected
                                ? IosColor.green
                                : store.connecting
                                    ? IosColor.orange
                                    : IosColor.gray,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.footnote.copyWith(
                              color: store.connected
                                  ? IosColor.green
                                  : IosColor.secondary(context),
                            ),
                          ),
                        ),
                        Icon(CupertinoIcons.chevron_right,
                            size: IosIcon.status,
                            color: IosIcon.muted(context)),
                      ],
                    ),
                  ),
                ),
              ],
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
                          value: numOrDash(hrValue),
                          unit: hrUnit,
                          color: IosColor.red,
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
                          value: numOrDash(steps),
                          unit: 'of ${store.stepGoal} goal',
                          color: IosColor.blue,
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
                              ? kNoData
                              : '${lastSleep.totalMinutes ~/ 60}h ${lastSleep.totalMinutes % 60}m',
                          unit: 'last night',
                          color: IosColor.indigo,
                          onTap: () => onMetric('Sleep'),
                        ),
                      ),
                      const SizedBox(width: IosSpace.sm),
                      Expanded(
                        child: MetricCard(
                          icon: CupertinoIcons.battery_100,
                          label: 'Battery',
                          value: numOrDash(v.battery),
                          // Green glyph while charge is fine; the label says
                          // "low battery" out loud only when it actually is.
                          unit: v.battery > 0 && v.battery <= 20
                              ? (v.charging
                                  ? 'charging · low battery'
                                  : 'low battery')
                              : v.charging
                                  ? 'charging'
                                  : 'band charge',
                          color: IosColor.green,
                          // Battery glyph follows charge status, not the
                          // fixed series colour.
                          iconColor: IosIcon.batteryFor(context, v.battery),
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
                    SleepStageBar(
                        session: lastSleep, height: 120, detailed: true),
                  ] else if (recent.isNotEmpty) ...<Widget>[
                    const SizedBox(height: IosSpace.lg),
                    StepsChart(days: recent, goal: store.stepGoal),
                    const SizedBox(height: IosSpace.xs),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: recent
                          .map((d) => Text(
                                dayInitial(d.date),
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
              relativeSynced(v.lastSyncAt),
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
    this.onAiInsights,
    this.onMetric,
  });
  final AppStore store;
  final AiConfig aiConfig;
  final AiReportStore reportStore;

  /// Single AI destination (Settings → Advanced / Insights share one screen).
  final VoidCallback? onAiInsights;

  /// Opens the shared metric detail page for the selected metric id.
  final ValueChanged<String>? onMetric;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _metric = 0;
  int _range = 1;

  /// Specific calendar day picked via date pills (Sleep-page pattern);
  /// null = range trend mode.
  DateTime? _day;

  void _openAiReport(BuildContext context) => widget.onAiInsights?.call();

  /// Metrics the band actually supports, in registry order. Capability-gated
  /// ones appear only when the band's bitmap confirms them; the rest are
  /// named in the hidden footnote instead of showing a permanent "no data".
  List<MetricDefinition> get _visible => supportedMetrics(widget.store);

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    if (_metric >= visible.length) _metric = 0;
    final def = visible[_metric];
    final dayOptions = metricDayOptions(def.id, widget.store.vitals);
    // One control layer: dated metrics browse by day (latest by default);
    // range pills exist only for metrics without calendar dates.
    final effectiveDay =
        _day ?? (dayOptions.isNotEmpty ? dayOptions.last : null);
    final series = effectiveDay != null
        ? metricDaySeries(def.id, widget.store.vitals, effectiveDay,
            hrIntervalMin:
                widget.store.bandHrIntervalMin ?? widget.store.hrIntervalMin)
        : metricSeries(def.id, widget.store.vitals, _range);
    final values = series.values;
    final stats = metricStats(def.id, values);
    // The hero is the current/latest value (honest dash when absent); the
    // average and other aggregates live in the Statistics section below.
    final latest = metricValue(def.id, widget.store.vitals, widget.store);

    final hidden = <String>[
      for (final d in kMetricDefinitions)
        if (!visible.contains(d)) d.title,
    ];

    return IosPage(
      title: 'Insights',
      trailing: SyncButton(
        connected: widget.store.connected,
        syncing: widget.store.syncing,
        onSync: widget.store.sync,
        onBlocked: () =>
            widget.store.showMessage('Connect the band before syncing'),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.md),
            child: PillSelector(
              labels: visible.map((d) => d.pill).toList(),
              selected: _metric,
              onChanged: (v) => setState(() {
                _metric = v;
                _range = 1;
                _day = null;
              }),
            ),
          ),
        ),
        // The canonical date-picker row (same control as detail pages):
        // dated metrics browse by day; ranges exist only below for
        // metrics without calendar dates.
        if (dayOptions.isNotEmpty && effectiveDay != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, 0, IosSpace.md, IosSpace.xs),
              child: MetricDateRow(
                color: def.color,
                day: effectiveDay,
                firstDay: dayOptions.first,
                lastDay: dayOptions.last,
                onChanged: (d) => setState(() => _day = d),
              ),
            ),
          ),
        if (hidden.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: IosSpace.md, vertical: IosSpace.xs),
              child: Text(
                'Hidden until the band reports support: ${hidden.join(', ')}. '
                'The capability bitmap the band sends decides what is shown.',
                style: IosType.caption
                    .copyWith(color: IosColor.tertiary(context), height: 1.45),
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
                  // Value block on top, range as a full-width segmented
                  // control below it — never squeezed into the corner
                  // (where the last pill got clipped) beside dead space.
                  // Balanced hero (same as detail pages): value block
                  // left, sync stamp right centred against it.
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
                            Text(latest.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: (latest.text == kNoData
                                        ? IosType.title3
                                        : IosType.metric)
                                    .copyWith(
                                        color: latest.text == kNoData
                                            ? IosColor.tertiary(context)
                                            : IosColor.label(context))),
                            const SizedBox(height: 2),
                            Text(latest.unitLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.caption.copyWith(
                                    color: IosColor.secondary(context))),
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
                            Text(relativeAgo(widget.store.vitals.lastSyncAt),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: IosType.subhead.copyWith(
                                    color: IosColor.label(context),
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text('LAST SYNC',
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
                  // Range pills only for undated metrics — dated ones are
                  // browsed by the date pills above, never both layers.
                  if (dayOptions.isEmpty) ...<Widget>[
                    const SizedBox(height: IosSpace.md),
                    PillSelector(
                      labels: metricRangeLabels(def.id),
                      expanded: true,
                      selected:
                          _range.clamp(0, metricRangeLabels(def.id).length - 1),
                      onChanged: (v) => setState(() => _range = v),
                    ),
                  ],
                  const SizedBox(height: IosSpace.md),
                  BarChart(
                    values: values,
                    color: def.color,
                    labels: series.labels,
                    // Time-based + interactive for every metric: drag or use
                    // the time slider to read any point's value + timestamp.
                    times: series.times,
                    timeLabels: series.timeLabels,
                    valueFormat: metricValueFormat(def.id),
                    unitLabel: metricUnitSuffix(def.id),
                    // Heart rate: zero baseline, data-scaled top so a flat
                    // series is not shrunk.
                    showValueTime: def.id == 'heartRate',
                    fixedMin: def.id == 'heartRate' ? 0 : null,
                    fixedMax:
                        null, // zero baseline, data-scaled top (home look)
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Statistics',
            child: stats.isEmpty
                ? const IosRow(
                    title: 'No data yet',
                    subtitle: 'Sync your band to see statistics',
                    isLast: true,
                  )
                : MetricStatGrid(stats: stats),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Explore',
            children: <Widget>[
              IosRow(
                icon: def.icon,
                iconColor: def.color,
                title: 'Open ${def.title.toLowerCase()} detail',
                subtitle: def.specialized
                    ? 'Full sleep session, stages and naps'
                    : 'Full trend, statistics and measurement',
                showChevron: true,
                onTap: () => widget.onMetric?.call(def.id),
              ),
              IosRow(
                icon: CupertinoIcons.sparkles,
                title: 'AI insights',
                subtitle:
                    'Opt-in — ${widget.aiConfig.model} — aggregated data only',
                showChevron: true,
                isLast: true,
                onTap: () => _openAiReport(context),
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

  /// Nap rows from the band's lunch-sleep protocol, most recent first, capped
  /// at 3. Real band data only — empty list renders nothing.
  static List<Widget> _napRows(BuildContext context, List<NapSession> naps) {
    if (naps.isEmpty) return const <Widget>[];
    final sorted = (List<NapSession>.of(naps)
          ..sort((a, b) => b.start.compareTo(a.start)))
        .take(3)
        .toList();
    final out = <Widget>[];
    for (var i = 0; i < sorted.length; i++) {
      final n = sorted[i];
      final today = DateTime.now();
      final isToday = n.start.year == today.year &&
          n.start.month == today.month &&
          n.start.day == today.day;
      out.add(IosRow(
        icon: CupertinoIcons.moon_stars_fill,
        iconColor: IosIcon.sleep(context),
        title: 'Nap · ${isToday ? 'today' : 'day ${n.dayIndex}'} '
            '${hm(n.start.hour, n.start.minute)}–${hm(n.end.hour, n.end.minute)}',
        subtitle: 'Reported by the band',
        value: shortMinutesLabel(n.totalMinutes),
        isLast: false,
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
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
                      iconColor: IosIcon.steps(context),
                      title: 'Steps',
                      subtitle: 'Reported by the band',
                      value: steps > 0 ? '$steps' : kNoData,
                    ),
                    IosRow(
                      icon: CupertinoIcons.location,
                      title: 'Distance',
                      subtitle: 'Reported by the band',
                      value: distanceKm > 0
                          ? '${distanceKm.toStringAsFixed(2)} km'
                          : kNoData,
                    ),
                    IosRow(
                      icon: CupertinoIcons.flame_fill,
                      title: 'Calories',
                      subtitle: 'Reported by the band',
                      value: calories > 0 ? '$calories kcal' : kNoData,
                    ),
                    IosRow(
                      icon: CupertinoIcons.stopwatch,
                      title: 'Active minutes',
                      subtitle: 'Reported by the band',
                      value: activeMinutes > 0 ? '$activeMinutes min' : kNoData,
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
                iconColor: IosIcon.heart(context),
                title: 'Latest',
                subtitle: live != null
                    ? 'bpm · live now'
                    : (latestHr != null
                        ? 'bpm · latest recorded'
                        : 'No readings yet'),
                value: numOrDash(latestHr?.value ?? 0),
              ),
              IosRow(
                icon: CupertinoIcons.waveform,
                title: "Today's range",
                subtitle: hrToday.isEmpty
                    ? 'No samples today'
                    : '${hrToday.length} samples from the band',
                value: hrToday.isEmpty ? kNoData : '$hrMin–$hrMax bpm',
              ),
              IosRow(
                icon: CupertinoIcons.heart_fill,
                iconColor: IosIcon.heart(context),
                title: 'Resting heart rate',
                subtitle:
                    v.restingHr > 0 ? 'This morning' : 'No reading recorded',
                value: numOrDash(v.restingHr),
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
                      iconColor: IosIcon.sleep(context),
                      title: 'Last night',
                      subtitle:
                          'Deep ${shortMinutesLabel(sleep.deepMinutes)} · Light ${shortMinutesLabel(sleep.lightMinutes)} · REM ${shortMinutesLabel(sleep.remMinutes)}',
                      value: sleep.durationLabel,
                      showChevron: true,
                      onTap: () => onFeature?.call('sleep'),
                    ),
              // Naps recorded on the band (bc 0x3E lunch-sleep protocol).
              // Real band data only; absent until the band sends them.
              ..._napRows(context, v.naps),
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
                  subtitle: 'Recorded by your band',
                  isLast: true,
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Workouts',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.flame_fill,
                title: 'Sport sessions',
                subtitle: v.workouts.isEmpty
                    ? 'Record a session or sync workouts from the band'
                    : '${v.workouts.length} session${v.workouts.length == 1 ? '' : 's'} from the band',
                value: 'Open',
                showChevron: true,
                isLast: true,
                onTap: () => onFeature?.call('sport'),
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
            child: Text(
              'Everything here comes from your band. There is no manual logging.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kFont,
                fontSize: 13,
                height: 1.38,
                color: IosColor.gray,
              ),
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
  const BandScreen({super.key, required this.store, this.onFeature});
  final AppStore store;

  /// Physical-device management lives here: reminders, band controls and
  /// power/diagnostics are pushed from these rows.
  final ValueChanged<String>? onFeature;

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
      trailing: SyncButton(
        connected: store.connected,
        syncing: store.syncing,
        onSync: store.sync,
        onBlocked: () => store.showMessage('Connect the band before syncing'),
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
                      Icon(CupertinoIcons.gauge,
                          size: IosIcon.empty, color: IosIcon.primary(context)),
                      const SizedBox(width: IosSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(v.deviceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                                Flexible(
                                  child: Text(status,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: IosType.footnote.copyWith(
                                          color: IosColor.secondary(context))),
                                ),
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
                            ? (v.battery <= 20
                                ? 'Charging now · low battery'
                                : 'Charging now')
                            : v.battery <= 20
                                ? 'Low battery — charge the band soon'
                                : 'Battery reported by the band')
                        : 'Waiting for battery level',
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context)),
                  ),
                  const SizedBox(height: IosSpace.md),
                  ConnectToggle(
                    connected: store.connected,
                    connecting: store.connecting,
                    onToggle: store.toggleConnection,
                    expanded: true,
                  ),
                  // A failure is actionable right where it happened: the
                  // message plus the time, above the same Connect button.
                  if (!store.connected && store.lastError != null) ...<Widget>[
                    const SizedBox(height: IosSpace.sm),
                    Text(
                      store.lastErrorAt == null
                          ? store.lastError!
                          : '${store.lastError!} · ${relativeSynced(store.lastErrorAt)}',
                      textAlign: TextAlign.center,
                      style: IosType.footnote
                          .copyWith(color: IosColor.red, height: 1.4),
                    ),
                  ],
                  if (store.connected) ...<Widget>[
                    const SizedBox(height: IosSpace.sm),
                    IosButton(
                      expanded: true,
                      label: 'Find band',
                      onPressed: () async {
                        store.tap();
                        final ok =
                            await store.sendRaw(DeviceControl().findBand());
                        store.showMessage(ok
                            ? 'Locate signal sent to the band'
                            : 'Locate command failed — see Last error');
                      },
                    ),
                  ],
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
                  iconColor: IosIcon.batteryFor(context, v.battery),
                  title: 'Charge',
                  subtitle:
                      v.battery > 0 && v.battery <= 20 ? 'Low battery' : null,
                  value: v.battery > 0 ? '${v.battery}%' : kNoData,
                  isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Manage band',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.alarm,
                title: 'Reminders & alarms',
                subtitle: 'Sedentary, drink, sit interval, up to 5 alarms',
                showChevron: true,
                onTap: () => onFeature?.call('reminders'),
              ),
              IosRow(
                icon: CupertinoIcons.hand_point_left_fill,
                title: 'Band controls',
                subtitle: 'Action button, firmware gesture, calls',
                showChevron: true,
                onTap: () => onFeature?.call('bandctrl'),
              ),
              IosRow(
                icon: CupertinoIcons.power,
                title: 'Power & diagnostics',
                subtitle:
                    'Battery saver, find phone, reboot, reset, device log',
                showChevron: true,
                isLast: true,
                onTap: () => onFeature?.call('power'),
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
            child: Text(
              'H59 is screenless. Every reading and control lives here on your phone.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kFont,
                fontSize: 13,
                height: 1.38,
                color: IosColor.gray,
              ),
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

/// One searchable Settings row. [build] receives whether it is the last
/// *visible* row so the hairline separator is always correct while filtering.
typedef _RowSpec = ({
  String title,
  String keywords,
  Widget Function(bool isLast) build,
});

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();

  String get _query => _searchController.text.trim().toLowerCase();

  bool _matches(String title, String keywords) {
    final query = _query;
    if (query.isEmpty) return true;
    return title.toLowerCase().contains(query) ||
        keywords.toLowerCase().contains(query);
  }

  /// Builds a section sliver with only the rows matching the search query;
  /// an empty sliver when no row matches (the section is hidden entirely).
  Widget _section(String title, List<_RowSpec> rows) {
    final shown = <int>[
      for (var i = 0; i < rows.length; i++)
        if (_matches(rows[i].title, rows[i].keywords)) i,
    ];
    if (shown.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    _anyShownInBuild = true;
    return SliverToBoxAdapter(
      child: IosSection(
        title: title,
        children: <Widget>[
          for (var j = 0; j < shown.length; j++)
            rows[shown[j]].build(j == shown.length - 1),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _anyShownInBuild = false;
    final store = widget.store;
    final rawName = store.vitals.deviceName;
    final bandName = rawName.isEmpty || rawName == 'Unknown band'
        ? 'No band bound'
        : rawName;
    return IosPage(
      title: 'Settings',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.sm, IosSpace.md, 0),
            child: CupertinoTextField(
              controller: _searchController,
              placeholder: 'Search settings',
              onChanged: (_) => setState(() {}),
              suffix: _searchController.text.isEmpty
                  ? null
                  : CupertinoButton(
                      padding: const EdgeInsets.only(right: IosSpace.sm),
                      minimumSize: const Size(44, 44),
                      onPressed: () => setState(_searchController.clear),
                      child: Icon(CupertinoIcons.clear_circled_solid,
                          size: 18, color: IosColor.tertiary(context)),
                    ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      // Neutral surface, not a decorative colour badge.
                      color: IosColor.fill(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(CupertinoIcons.person_fill,
                        size: 22, color: IosIcon.primary(context)),
                  ),
                  const SizedBox(width: IosSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(bandName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.title3),
                        const SizedBox(height: 2),
                        Row(
                          children: <Widget>[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: store.connected
                                    ? IosColor.green
                                    : IosColor.gray,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                store.connected
                                    ? 'Connected'
                                    : 'Not connected — pair from Band',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.footnote.copyWith(
                                    color: store.connected
                                        ? IosColor.green
                                        : IosColor.secondary(context)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Step and sleep goals live on their own metric pages (Steps detail
        // and Sleep detail), not here — they are features of those pages.
        _section('Band', <_RowSpec>[
          // Auto-sync + interval are configured once, in Data management.
          (
            title: 'Heart rate alerts',
            keywords: 'heart rate alerts hr range bpm notify high low',
            build: (isLast) => Column(
                  children: <Widget>[
                    SwitchRow(
                      title: 'Heart rate alerts',
                      subtitle: 'Notify me outside my usual range',
                      value: store.hrAlerts,
                      onChanged: store.setHrAlerts,
                      icon: CupertinoIcons.heart_fill,
                      iconColor: IosIcon.heart(context),
                      isLast: isLast && !store.hrAlerts,
                    ),
                    if (store.hrAlerts) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.xs),
                        child: Text(
                            'Alert range ${store.hrLow}–${store.hrHigh} bpm',
                            style: IosType.body),
                      ),
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: IosSpace.md),
                        child: CupertinoSlider(
                          activeColor: IosColor.red,
                          value: store.hrLow.toDouble().clamp(30, 219),
                          min: 30,
                          max: 219,
                          onChanged: (v) =>
                              store.setHrLow(v.round(), push: false),
                          onChangeEnd: (_) => store.pushHrThresholds(),
                        ),
                      ),
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: IosSpace.md),
                        child: CupertinoSlider(
                          activeColor: IosColor.red,
                          value: store.hrHigh.toDouble().clamp(31, 220),
                          min: 31,
                          max: 220,
                          onChanged: (v) =>
                              store.setHrHigh(v.round(), push: false),
                          onChangeEnd: (_) => store.pushHrThresholds(),
                        ),
                      ),
                    ],
                  ],
                ),
          ),
          (
            title: 'Phone haptics',
            keywords: 'haptics vibration taps feedback',
            build: (isLast) => SwitchRow(
                  title: 'Phone haptics',
                  subtitle: 'Soft taps on actions',
                  value: store.haptics,
                  onChanged: store.setHaptics,
                  icon: CupertinoIcons.waveform,
                  isLast: isLast,
                ),
          ),
        ]),
        _section('Notifications', <_RowSpec>[
          (
            title: 'Reminders',
            keywords: 'reminders alarms sedentary drink sit interval quiet',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.timer,
                  title: 'Reminders',
                  subtitle: 'Alarms, sedentary + drink reminders, sit interval',
                  showChevron: true,
                  isLast: isLast,
                  onTap: () => widget.onFeature?.call('reminders'),
                ),
          ),
          (
            title: 'Quiet mode',
            keywords: 'quiet mode quiet hours do not disturb haptics toasts',
            build: (isLast) => SwitchRow(
                  title: 'Quiet mode',
                  subtitle: 'Suppress app haptics, toasts + reminder sending; '
                      'band-side schedules are unchanged',
                  value: store.quietHours,
                  onChanged: store.setQuietHours,
                  icon: CupertinoIcons.moon_fill,
                  iconColor: IosIcon.sleep(context),
                  isLast: isLast,
                ),
          ),
        ]),
        _section('Data & privacy', <_RowSpec>[
          (
            title: 'Data management',
            keywords:
                'data export import backup sync auto sync interval retention csv json copy wipe',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.tray_full,
                  title: 'Data management',
                  subtitle: 'Export / import, auto-sync, retention',
                  showChevron: true,
                  isLast: isLast,
                  onTap: () => widget.onFeature?.call('data'),
                ),
          ),
          (
            title: 'Notification privacy',
            keywords: 'privacy notification text stays phone third parties',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.lock_fill,
                  title: 'Notification privacy',
                  subtitle:
                      'Notification text stays on this phone; optional AI uses aggregated health data',
                  isLast: isLast,
                ),
          ),
          (
            title: 'Replay setup',
            keywords: 'setup onboarding welcome replay tutorial start over',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.arrow_counterclockwise,
                  title: 'Replay setup',
                  subtitle: 'Show the welcome flow again',
                  showChevron: true,
                  isLast: isLast,
                  onTap: () => _confirmReplaySetup(context),
                ),
          ),
          (
            title: 'Delete all data on this phone',
            keywords:
                'delete wipe reset erase data privacy ai key band binding',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.trash,
                  // Destructive meaning keeps its colour; everything else is
                  // neutral.
                  iconColor: IosIcon.destructive(context),
                  destructive: true,
                  title: 'Delete all data on this phone',
                  subtitle:
                      'Health data, settings, AI key + consent, band binding',
                  showChevron: true,
                  isLast: isLast,
                  onTap: () => _confirmWipe(context),
                ),
          ),
        ]),
        // One canonical Permissions & Alerts destination; onboarding reuses
        // the same underlying actions inline.
        _section('Alerts & permissions', <_RowSpec>[
          (
            title: 'Alerts & permissions',
            keywords:
                'alerts permissions band alerts push notifications categories calls sms bluetooth location notification access buzz rules',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.bell_fill,
                  title: 'Alerts & permissions',
                  subtitle:
                      'Band alert categories, Bluetooth, calls, SMS, notification access',
                  showChevron: true,
                  isLast: isLast,
                  onTap: () => widget.onFeature?.call('alerts'),
                ),
          ),
        ]),
        _section('AI', <_RowSpec>[
          (
            title: 'AI insights',
            keywords:
                'ai insights health report consent key history aggregated opt-in model',
            build: (isLast) => IosRow(
                  icon: CupertinoIcons.sparkles,
                  title: 'AI insights',
                  subtitle: 'Opt-in AI health report',
                  showChevron: true,
                  isLast: isLast,
                  onTap: () => widget.onFeature?.call('ai'),
                ),
          ),
        ]),
        _section('About', <_RowSpec>[
          (
            title: 'Version',
            keywords: 'version app release',
            build: (isLast) =>
                IosRow(title: 'Version', value: kAppVersion, isLast: isLast),
          ),
          (
            title: 'Firmware',
            keywords: 'firmware band software version support',
            build: (isLast) => IosRow(
                title: 'Firmware',
                value: store.vitals.firmware,
                isLast: isLast),
          ),
        ]),
        if (_query.isNotEmpty && !_anyShownInBuild)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: CupertinoIcons.search,
              title: 'No settings match "${_searchController.text.trim()}"',
              message:
                  'Try a broader word: reminders, privacy, permissions, AI, '
                  'goal, sync or data.',
            ),
          ),
      ],
    );
  }

  /// Set by [_section] while the slivers list is built (list literals evaluate
  /// in order, so the empty-state check below sees the final value).
  bool _anyShownInBuild = false;

  /// Replaying setup exits the app's shell back to onboarding; confirm first.
  Future<void> _confirmReplaySetup(BuildContext context) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Replay setup?'),
        content: const Text(
          'The welcome flow will show again. Your data, settings and band '
          'binding are kept.',
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Replay setup'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok == true) widget.store.restartOnboarding();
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
}
