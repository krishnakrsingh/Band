import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'ai.dart';
import 'ble.dart';
import 'logging.dart';
import 'push.dart';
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
    final recent = v.days.length > 7
        ? v.days.sublist(v.days.length - 7)
        : v.days;
    final lastSleep = v.lastSleep;
    // Live history decode is authoritative; the day list is the fallback.
    final steps = v.steps > 0
        ? v.steps
        : (recent.isEmpty ? 0 : recent.last.steps);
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
            onPressed: () => store.connected
                ? store.disconnect()
                : store.connect(),
            child: Text(
              store.connecting
                  ? 'Connecting'
                  : store.connected ? 'Connected' : 'Connect',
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
            onPressed: () => store.sync(),
            child: Text(store.syncing ? 'Syncing' : 'Sync',
                style: IosType.body.copyWith(color: IosColor.label(context))),
          ),
        ],
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.md),
            child: Text(
              DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', ' / '),
              style: IosType.footnote.copyWith(color: IosColor.secondary(context)),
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
                          spark: v.hrHistory
                              .skip(v.hrHistory.length > 16
                                  ? v.hrHistory.length - 16
                                  : 0)
                              .map((e) => e.toDouble())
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
                    lastSleep == null
                        ? 'Your week at a glance'
                        : 'Last night',
                    style: IosType.headline.copyWith(color: IosColor.label(context)),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    highlightSubtitle,
                    style: IosType.subhead.copyWith(
                        color: IosColor.secondary(context), height: 1.35),
                  ),
                  if (recent.isNotEmpty) ...<Widget>[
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
                subtitle: store.reminders ? 'Gentle nudges are on' : 'Currently off',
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
              style: IosType.footnote.copyWith(
                  color: IosColor.tertiary(context)),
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
  const InsightsScreen({super.key, required this.store});
  final AppStore store;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _metric = 1;
  int _range = 1;
  bool _aiBusy = false;
  final GeminiHealthAi _ai = GeminiHealthAi();

  Future<void> _openAiReport(BuildContext context) async {
    if (_aiBusy) return;
    final consent = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Send health summary?'),
        content: const SingleChildScrollView(
          child: Text(
            'This sends an aggregated summary (steps, heart rate, SpO2, '
            'sleep and battery) to Google Gemini for analysis.\n\n'
            'No notification text, messages or raw samples are sent. '
            'You can decline and nothing leaves the phone.',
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

    final v = widget.store.vitals;
    // Only send values the band actually reported. A missing metric is
    // labelled "no data" instead of sending a fabricated zero.
    final summary = StringBuffer()
      ..writeln('7-day average steps: ${v.averageWeekSteps > 0 ? v.averageWeekSteps : "no data"}')
      ..writeln('Steps today: ${v.steps > 0 ? v.steps : "no data"}')
      ..writeln('Resting heart rate: ${v.restingHr > 0 ? "${v.restingHr} bpm" : "no data"}')
      ..writeln('Current heart rate: ${v.heartRate > 0 ? "${v.heartRate.round()} bpm" : "no data"}')
      ..writeln('SpO2: ${v.spo2 > 0 ? "${v.spo2}%" : "no data"}')
      ..writeln('Last sleep: ${v.lastSleep?.durationLabel ?? "no data"}')
      ..writeln('Battery: ${v.battery > 0 ? "${v.battery}%" : "no data"}');

    setState(() => _aiBusy = true);
    _ai.config.enable();
    final result = await _ai.analyzeSafe(summary.toString());
    if (!context.mounted) return;
    setState(() => _aiBusy = false);

    final String title;
    final String body;
    switch (result) {
      case AiSuccess(:final report):
        title = 'Health insights';
        body = '${report.quickSummary}\n\n${report.recommendations.join('\n• ')}';
      case AiUnavailable(:final displayMessage):
        title = 'AI unavailable';
        body = displayMessage;
    }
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
    'Heart rate', 'Steps', 'Sleep', 'SpO₂'
  ];
  List<double> get _values {
    final v = widget.store.vitals;
    final all = switch (_metric) {
      0 => v.hrHistory.map((e) => e.toDouble()).toList(),
      1 => v.days.map((d) => d.steps.toDouble()).toList(),
      2 => v.sleep.map((s) => s.totalMinutes.toDouble()).toList(),
      _ => v.spo2Series.map((e) => e.toDouble()).toList(),
    };
    // D = recent samples, W = last 7 records, M = last 30 records.
    final limit = _range == 0 ? 40 : (_range == 1 ? 7 : 30);
    return all.length > limit ? all.sublist(all.length - limit) : all;
  }

  Color get _color => <Color>[
        IosColor.red, IosColor.blue, IosColor.indigo, IosColor.teal
      ][_metric];

  @override
  Widget build(BuildContext context) {
    final values = _values;
    final avg = values.isEmpty
        ? 0
        : values.reduce((a, b) => a + b) / values.length;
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
        onPressed: () => widget.store.sync(),
        child: Text('Sync',
            style: IosType.body.copyWith(color: IosColor.label(context))),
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
                      Column(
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
                      CupertinoSegmentedControl<int>(
        selectedColor: CupertinoColors.black,
        unselectedColor: CupertinoColors.white,
        borderColor: CupertinoColors.transparent,
        pressedColor: CupertinoColors.systemGrey5,
                        groupValue: _range,
                        onValueChanged: (v) => setState(() => _range = v),
                        children: <int, Widget>{
                          0: const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: IosSpace.xs, vertical: 5),
                              child: Text('D')),
                          1: const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: IosSpace.xs, vertical: 5),
                              child: Text('W')),
                          2: const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: IosSpace.xs, vertical: 5),
                              child: Text('M')),
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: IosSpace.lg),
                  TrendChart(
                    values: values,
                    color: _color,
                    // HR samples have no per-point clock in the app model, so
                    // never invent 00:00/06:00-style labels.
                    labels: const <String>['Older', 'Recent'],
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
                subtitle: 'Opt-in · Gemini 3 · aggregated data only',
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

class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key, required this.store, this.onFeature});
  final AppStore store;
  final ValueChanged<String>? onFeature;

  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  final WorkoutLog _log = WorkoutLog.shared;

  static const Map<LogKind, String> _units = <LogKind, String>{
    LogKind.workout: 'min',
    LogKind.water: 'ml',
    LogKind.sleep: 'min',
    LogKind.mindfulness: 'min',
  };
  static const List<String> _months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  IconData _iconFor(LogKind kind) => switch (kind) {
        LogKind.workout => CupertinoIcons.flame_fill,
        LogKind.sleep => CupertinoIcons.moon_fill,
        LogKind.water => CupertinoIcons.drop_fill,
        LogKind.mindfulness => CupertinoIcons.leaf_arrow_circlepath,
      };

  Color _colorFor(LogKind kind) => switch (kind) {
        LogKind.workout => IosColor.orange,
        LogKind.sleep => IosColor.indigo,
        LogKind.water => IosColor.teal,
        LogKind.mindfulness => IosColor.green,
      };

  Future<void> _openAddDialog(LogKind kind) async {
    final titleController = TextEditingController(
        text: kind == LogKind.workout ? '' : kind.fallbackTitle);
    final valueController = TextEditingController();
    final noteController = TextEditingController();
    final unit = _units[kind]!;
    String? error;

    final value = await showCupertinoDialog<double>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => CupertinoAlertDialog(
          title: Text('Log ${kind.fallbackTitle.toLowerCase()}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                CupertinoTextField(
                  controller: titleController,
                  placeholder: 'Title (optional)',
                  padding: const EdgeInsets.all(IosSpace.sm),
                ),
                const SizedBox(height: IosSpace.xs),
                CupertinoTextField(
                  controller: valueController,
                  placeholder: kind == LogKind.water
                      ? 'Amount (ml)'
                      : 'Duration (minutes)',
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  padding: const EdgeInsets.all(IosSpace.sm),
                ),
                const SizedBox(height: IosSpace.xs),
                CupertinoTextField(
                  controller: noteController,
                  placeholder: 'Note (optional)',
                  maxLines: 2,
                  padding: const EdgeInsets.all(IosSpace.sm),
                ),
                const SizedBox(height: IosSpace.xs),
                Text('Unit: $unit',
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(dialogContext))),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: IosSpace.xxs),
                    child: Text(error!,
                        style: IosType.footnote.copyWith(color: IosColor.red)),
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () {
                final parsed = double.tryParse(
                    valueController.text.trim().replaceAll(',', '.'));
                if (parsed == null || parsed <= 0) {
                  setDialogState(
                      () => error = 'Enter a value greater than 0');
                  return;
                }
                Navigator.pop(dialogContext, parsed);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final draftTitle = titleController.text.trim();
    final draftNote = noteController.text.trim();
    titleController.dispose();
    valueController.dispose();
    noteController.dispose();
    if (value == null || !mounted) return;
    _log.add(
      kind: kind,
      title: draftTitle,
      value: value,
      unit: unit,
      note: draftNote,
    );
    _log.persist();
    setState(() {});
  }

  void _delete(String id) {
    _log.remove(id);
    _log.persist();
    setState(() {});
  }

  String _timeLabel(DateTime at) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    final hhmm =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    if (diff == 0) return 'Today $hhmm';
    if (diff == 1) return 'Yesterday $hhmm';
    return '${_months[at.month - 1]} ${at.day}, $hhmm';
  }

  String _valueLabel(LogEntry entry) {
    if (entry.kind == LogKind.sleep && entry.unit == 'min' && entry.value >= 60) {
      return '${entry.value.round() ~/ 60}h ${entry.value.round() % 60}m';
    }
    final n = entry.value == entry.value.roundToDouble()
        ? '${entry.value.round()}'
        : entry.value.toStringAsFixed(1);
    return '$n ${entry.unit}'.trim();
  }

  Widget _entryRow(LogEntry entry, bool isLast) {
    final subtitle = <String>[
      _timeLabel(entry.at),
      if (entry.note.isNotEmpty) entry.note,
    ].join(' · ');
    return Dismissible(
      key: ValueKey<String>(entry.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _delete(entry.id),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: IosSpace.md),
        color: IosColor.red.withOpacity(0.12),
        child: const Icon(CupertinoIcons.trash, color: IosColor.red),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(
                  bottom: BorderSide(
                    color: IosColor.separator(context).withOpacity(0.35),
                    width: 0.5,
                  ),
                ),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: IosRow(
                icon: _iconFor(entry.kind),
                iconColor: _colorFor(entry.kind),
                title: entry.title,
                subtitle: subtitle,
                value: _valueLabel(entry),
                isLast: true,
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.all(IosSpace.xs),
              minSize: 44,
              onPressed: () => _delete(entry.id),
              child: const Icon(CupertinoIcons.trash,
                  size: 18, color: IosColor.gray),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _log.recent();
    final monochrome = IosColor.label(context);
    return IosPage(
      title: 'Track',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Add data',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.flame_fill,
                iconColor: monochrome,
                title: 'Workout',
                subtitle: 'Record activity and duration',
                showChevron: true,
                onTap: () => _openAddDialog(LogKind.workout),
              ),
              IosRow(
                icon: CupertinoIcons.moon_fill,
                iconColor: monochrome,
                title: 'Sleep',
                subtitle: 'Log a sleep session',
                showChevron: true,
                onTap: () => _openAddDialog(LogKind.sleep),
              ),
              IosRow(
                icon: CupertinoIcons.drop_fill,
                iconColor: monochrome,
                title: 'Water',
                subtitle: 'Track hydration',
                showChevron: true,
                onTap: () => _openAddDialog(LogKind.water),
              ),
              IosRow(
                icon: CupertinoIcons.leaf_arrow_circlepath,
                iconColor: monochrome,
                title: 'Mindfulness',
                subtitle: 'Minutes of calm',
                showChevron: true,
                onTap: () => _openAddDialog(LogKind.mindfulness),
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Recent entries',
            children: entries.isEmpty
                ? <Widget>[
                    const IosRow(
                      title: 'No entries yet — add one above',
                      subtitle: 'Your logs appear here, newest first',
                      isLast: true,
                    ),
                  ]
                : <Widget>[
                    for (var i = 0; i < entries.length; i++)
                      _entryRow(entries[i], i == entries.length - 1),
                  ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'From your band',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.speedometer,
                iconColor: monochrome,
                title: 'Steps today',
                subtitle: 'Reported by the band',
                value: widget.store.vitals.steps > 0
                    ? '${widget.store.vitals.steps}'
                    : _kNoData,
              ),
              IosRow(
                icon: CupertinoIcons.moon_fill,
                iconColor: IosColor.indigo,
                title: 'Sleep',
                subtitle: widget.store.vitals.lastSleep == null
                    ? 'No sleep session recorded'
                    : 'Last night',
                value: widget.store.vitals.lastSleep?.durationLabel ?? _kNoData,
              ),
              IosRow(
                icon: CupertinoIcons.heart_fill,
                iconColor: IosColor.red,
                title: 'Resting heart rate',
                subtitle: widget.store.vitals.restingHr > 0
                    ? 'This morning'
                    : 'No reading recorded',
                value: _num(widget.store.vitals.restingHr),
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
                  subtitle: 'Stages, timeline and score',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('sleep')),
              IosRow(
                  icon: CupertinoIcons.stopwatch,
                  iconColor: monochrome,
                  title: 'Sport',
                  subtitle: '176 sport modes',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('sport')),
              IosRow(
                  icon: CupertinoIcons.circle,
                  iconColor: monochrome,
                  title: 'Activity rings',
                  subtitle: 'Move, exercise, stand',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('rings')),
              IosRow(
                  icon: CupertinoIcons.alarm,
                  iconColor: monochrome,
                  title: 'Alarms',
                  subtitle: 'Silent band alarms',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('alarms')),
              IosRow(
                  icon: CupertinoIcons.waveform,
                  iconColor: monochrome,
                  title: 'All vitals',
                  subtitle: 'SpO₂, BP, stress, HRV, temperature',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('vitals')),
              IosRow(
                  icon: CupertinoIcons.bell,
                  iconColor: monochrome,
                  title: 'Find band',
                  subtitle: 'Trigger a haptic',
                  showChevron: true,
                  onTap: () => widget.onFeature?.call('find')),
              IosRow(
                  icon: CupertinoIcons.arrow_right_arrow_left,
                  iconColor: monochrome,
                  title: 'Data & sync',
                  subtitle: 'Export, import, Health Connect',
                  showChevron: true,
                  isLast: true,
                  onTap: () => widget.onFeature?.call('data')),
            ],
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
        onPressed: () => store.sync(),
        child: Text(store.syncing ? 'Syncing' : 'Sync',
            style: IosType.body.copyWith(color: IosColor.label(context))),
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
                                style: IosType.title3.copyWith(
                                    color: IosColor.label(context))),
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
                    style: IosType.footnote.copyWith(
                        color: IosColor.secondary(context)),
                  ),
                  const SizedBox(height: IosSpace.md),
                  IosButton(
                    expanded: true,
                    label: store.connecting
                        ? 'Connecting…'
                        : store.connected
                            ? 'Disconnect'
                            : 'Connect band',
                    onPressed: () => store.connected
                        ? store.disconnect()
                        : store.connect(),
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

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store, this.onFeature});
  final AppStore store;
  final ValueChanged<String>? onFeature;

  @override
  Widget build(BuildContext context) {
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
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Krish', style: IosType.title3),
                      SizedBox(height: 2),
                      Text('Personal health profile',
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
                            style: IosType.headline.copyWith(
                                color: IosColor.label(context))),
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
              _switchRow(context, 'Auto sync',
                  'Periodic pull: ${store.syncIntervalMinutes} min (0 = manual)',
                  store.autoSync, store.setAutoSync),
              _switchRow(context, 'Heart rate alerts',
                  'Notify me outside my usual range', store.hrAlerts,
                  store.setHrAlerts),
              _switchRow(context, 'Haptics', 'Soft taps on actions',
                  store.haptics, store.setHaptics, isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Notifications',
            children: <Widget>[
              _switchRow(context, 'Reminders', 'Gentle movement nudges',
                  store.reminders, store.setReminders),
              _switchRow(context, 'Quiet hours', 'Pause nudges overnight',
                  store.quietHours, store.setQuietHours, isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Appearance',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, IosSpace.md, IosSpace.md, IosSpace.md),
              child: CupertinoSegmentedControl<int>(
        selectedColor: CupertinoColors.black,
        unselectedColor: CupertinoColors.white,
        borderColor: CupertinoColors.transparent,
        pressedColor: CupertinoColors.systemGrey5,
                groupValue: store.appearance,
                onValueChanged: store.setAppearance,
                children: const <int, Widget>{
                  0: Padding(
                      padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                      child: Text('System')),
                  1: Padding(
                      padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                      child: Text('Light')),
                  2: Padding(
                      padding: EdgeInsets.symmetric(vertical: IosSpace.xs),
                      child: Text('Dark')),
                },
              ),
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
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'About',
            children: <Widget>[
              const IosRow(title: 'Version', value: '1.0.0'),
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
                  icon: CupertinoIcons.slider_horizontal_below_rectangle,
                  title: 'Device settings',
                  subtitle: 'Intervals, reminders, power, calibration',
                  showChevron: true,
                  onTap: () => onFeature?.call('device')),
              IosRow(
                  icon: CupertinoIcons.sparkles,
                  title: 'AI insights',
                  subtitle: 'Opt-in Gemini 3 health report',
                  showChevron: true,
                  onTap: () => onFeature?.call('ai')),
              IosRow(
                  icon: CupertinoIcons.square_arrow_down,
                  title: 'Data management',
                  subtitle: 'Export, import, AI report history',
                  showChevron: true,
                  onTap: () => onFeature?.call('datamgmt')),
              IosRow(
                  icon: CupertinoIcons.power,
                  title: 'Device control',
                  subtitle: 'OTA, watchfaces, music, camera, power',
                  showChevron: true,
                  onTap: () => onFeature?.call('devicectl')),
              IosRow(
                  icon: CupertinoIcons.bell_fill,
                  title: 'Notification access',
                  subtitle: 'Let the band buzz for calls and alerts',
                  showChevron: true,
                  onTap: () => PushApi.openNotificationSettings()),
              IosRow(
                  icon: CupertinoIcons.question_circle,
                  title: 'Permissions guide',
                  subtitle: 'Bluetooth, notifications, calls, location',
                  showChevron: true,
                  isLast: true,
                  onTap: () => onFeature?.call('permissions')),
            ],
          ),
        ),
      ],
    );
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
                bottom: BorderSide(
                    color: IosColor.separator(context), width: 0.4)),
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

    switch (metric) {
      case 'Heart rate':
        values = v.hrHistory.map((e) => e.toDouble()).toList();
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
                      style: IosType.metric.copyWith(
                          color: IosColor.label(context))),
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
                    TrendChart(values: values, color: color, height: 170),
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
