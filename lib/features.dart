import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';

import 'ai.dart';
import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
import 'ecg.dart';
import 'gps_tracking.dart';
import 'health_connect.dart';
import 'models.dart';
import 'protocol.dart';
import 'push.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// Honest placeholder used everywhere a metric has not been supplied.
/// Never substitute a fabricated zero for missing data.
const String kNoData = '—';

String _num(num value) => value > 0 ? '${value.round()}' : kNoData;

String _relativeSync(DateTime? time) {
  if (time == null) return 'Never';
  final minutes = DateTime.now().difference(time).inMinutes;
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return '$minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return '$hours h ago';
  return '${hours ~/ 24} d ago';
}

String _durationLabel(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  if (hours > 0) {
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s';
  }
  return '${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s';
}

String _minutesLabel(int minutes) =>
    '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';

String _hm(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

const List<String> _weekdays = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const List<String> _dayNames = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun'
];

// ---------------------------------------------------------------------------
// Shared small widgets
// ---------------------------------------------------------------------------

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.isLast = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(
          IosSpace.md, IosSpace.xs, IosSpace.sm, IosSpace.xs),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(
                bottom: BorderSide(
                    color: IosColor.separator(context).withOpacity(0.35),
                    width: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style:
                        IosType.body.copyWith(color: IosColor.label(context))),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(subtitle!,
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(context))),
                  ),
              ],
            ),
          ),
          CupertinoSwitch(
            activeColor: CupertinoColors.black,
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              // Flexible title: a long control name must never push the
              // value off the row.
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.body.copyWith(color: IosColor.label(context)),
                ),
              ),
              const SizedBox(width: IosSpace.sm),
              Text(valueLabel,
                  style: IosType.headline
                      .copyWith(color: IosColor.label(context))),
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle!,
                  style: IosType.footnote
                      .copyWith(color: IosColor.secondary(context))),
            ),
          CupertinoSlider(
            activeColor: CupertinoColors.black,
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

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

class _PillSelector extends StatelessWidget {
  const _PillSelector({
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
      child: Row(
        children: List<Widget>.generate(labels.length, (i) {
          final active = i == selected;
          return Padding(
            padding: const EdgeInsets.only(right: IosSpace.xs),
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              minSize: 0,
              onPressed: () => onChanged(i),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: IosSpace.sm, vertical: IosSpace.xs),
                decoration: BoxDecoration(
                  color:
                      active ? CupertinoColors.black : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(IosRadius.pill),
                ),
                child: Text(labels[i],
                    style: IosType.footnote.copyWith(
                        color: active
                            ? CupertinoColors.white
                            : IosColor.label(context))),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _StringPickerSheet extends StatelessWidget {
  const _StringPickerSheet({
    required this.options,
    required this.initialIndex,
    required this.onChanged,
  });

  final List<String> options;
  final int initialIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 216,
      child: CupertinoPicker(
        scrollController: FixedExtentScrollController(
            initialItem: initialIndex.clamp(0, options.length - 1)),
        itemExtent: 34,
        onSelectedItemChanged: onChanged,
        children: options
            .map((label) => Center(
                  child: Text(label,
                      style: IosType.body
                          .copyWith(color: IosColor.label(context))),
                ))
            .toList(),
      ),
    );
  }
}

Future<void> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String actionLabel,
  required VoidCallback onConfirm,
  bool destructive = true,
}) async {
  final confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: IosSpace.xs),
        child: Text(message, style: IosType.subhead),
      ),
      actions: <Widget>[
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: destructive,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(actionLabel),
        ),
      ],
    ),
  );
  if (confirmed == true) onConfirm();
}

// ---------------------------------------------------------------------------
// 1. Vitals detail — HR, SpO₂, BP, stress, HRV, temperature, body battery,
//    UV and glucose behind one scrollable selector.
// ---------------------------------------------------------------------------

class _VitalSpec {
  const _VitalSpec(this.label, this.icon, this.color, this.unit);

  final String label;
  final IconData icon;
  final Color color;
  final String unit;
}

class VitalsDetailScreen extends StatefulWidget {
  const VitalsDetailScreen({
    super.key,
    required this.store,
    this.initialIndex = 0,
    this.onOpenEcg,
  });

  final AppStore store;
  final int initialIndex;

  /// Optional host callback. When absent the ECG guide is pushed directly.
  final VoidCallback? onOpenEcg;

  @override
  State<VitalsDetailScreen> createState() => _VitalsDetailScreenState();
}

class _VitalsDetailScreenState extends State<VitalsDetailScreen> {
  late int _selected;

  static const List<_VitalSpec> _specs = <_VitalSpec>[
    _VitalSpec(
        'Heart rate', CupertinoIcons.heart_fill, IosColor.red, 'bpm right now'),
    _VitalSpec(
        'SpO₂', CupertinoIcons.circle_lefthalf_fill, IosColor.teal, 'percent'),
    _VitalSpec('Blood pressure', CupertinoIcons.gauge, IosColor.red, 'mmHg'),
    _VitalSpec(
        'Stress', CupertinoIcons.waveform_path, IosColor.orange, '0–100 scale'),
    _VitalSpec(
        'HRV', CupertinoIcons.heart_circle, IosColor.indigo, 'milliseconds'),
    _VitalSpec(
        'Temperature', CupertinoIcons.thermometer, IosColor.orange, 'degrees'),
    _VitalSpec('Body battery', CupertinoIcons.battery_100, IosColor.green,
        'energy score'),
    _VitalSpec('UV', CupertinoIcons.sun_max, IosColor.orange, 'UV index'),
    _VitalSpec('Glucose', CupertinoIcons.drop, IosColor.purple, 'mg/dL'),
  ];

  @override
  void initState() {
    super.initState();
    _selected = widget.initialIndex.clamp(0, _specs.length - 1);
  }

  String _value(int index, Vitals v) {
    switch (index) {
      case 0:
        // The last real sample the band sent (live or logged history). Never
        // a timestamp byte: cmd 21 frames are not live readings.
        if (v.liveHr.isNotEmpty) return '${v.liveHr.last.value.round()}';
        if (v.hrHistory.isNotEmpty) return '${v.hrHistory.last}';
        return _num(v.heartRate);
      case 1:
        return _num(v.spo2);
      case 2:
        return v.bpSystolic > 0 && v.bpDiastolic > 0
            ? '${v.bpSystolic}/${v.bpDiastolic}'
            : kNoData;
      case 3:
        final s = v.stress > 0
            ? v.stress
            : (v.stressSamples.isEmpty ? 0 : v.stressSamples.last);
        return _num(s);
      case 4:
        final h = v.hrvSpot > 0
            ? v.hrvSpot
            : (v.hrvSamples.isEmpty ? 0 : v.hrvSamples.last);
        return _num(h);
      default:
        // No temperature / body-battery / UV / glucose series is decoded yet.
        return kNoData;
    }
  }

  List<double> _series(int index, Vitals v) {
    switch (index) {
      case 0:
        // Canonical timeline: real timestamped history + real live samples.
        final timeline = v.hrTimeline;
        if (timeline.isNotEmpty) {
          return timeline
              .map((e) => e.value.toDouble())
              .toList(growable: false);
        }
        return v.hrHistory.map((e) => e.toDouble()).toList(growable: false);
      case 1:
        // Hourly maxima from bc 0x2A — never HR history, never a spot value.
        return v.spo2Series.map((e) => e.toDouble()).toList(growable: false);
      case 3:
        return v.stressSamples.map((e) => e.toDouble()).toList(growable: false);
      case 4:
        return v.hrvSamples.map((e) => e.toDouble()).toList(growable: false);
      default:
        return const <double>[];
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.store.vitals;
    final spec = _specs[_selected];
    final series = _series(_selected, v);
    final hasChart = series.length >= 2;
    final isReferenceOnly = _selected == 2 || _selected == 5 || _selected == 8;
    // The spot value may be history-derived. Label it honestly whenever the
    // optical sensor has not locked a live HR reading.
    final hrIsFallback = _selected == 0 &&
        v.heartRate > 0 &&
        widget.store.liveHrPhase != LiveHrPhase.locked;
    final hrTimes = _selected == 0
        ? v.hrTimeline.map((e) => e.time).toList(growable: false)
        : null;

    return IosPage(
      title: 'Vitals',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minSize: 0,
        onPressed: widget.store.sync,
        child: Text(widget.store.syncing ? 'Syncing' : 'Sync',
            style: IosType.body.copyWith(color: IosColor.label(context))),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
            child: _PillSelector(
              labels: _specs.map((s) => s.label).toList(),
              selected: _selected,
              onChanged: (i) => setState(() => _selected = i),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            child: MetricCard(
              icon: spec.icon,
              label: spec.label,
              value: _value(_selected, v),
              unit: hrIsFallback ? 'bpm · latest recorded' : spec.unit,
              color: spec.color,
              spark: hasChart ? series : null,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Trend',
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: hasChart
                  ? BarChart(
                      values: series,
                      color: spec.color,
                      height: 160,
                      labels: const <String>['Earlier', 'Midpoint', 'Now'],
                      // Heart rate: real per-sample time + absolute bpm scale.
                      times: hrTimes,
                      showValueTime: _selected == 0,
                      fixedMin: _selected == 0 ? 0 : null,
                      fixedMax: _selected == 0 ? 220 : null,
                    )
                  : Container(
                      height: 120,
                      alignment: Alignment.center,
                      child: Text(
                          'No data recorded for ${spec.label.toLowerCase()}',
                          textAlign: TextAlign.center,
                          style: IosType.subhead
                              .copyWith(color: IosColor.tertiary(context))),
                    ),
            ),
          ),
        ),
        if ({1, 2, 3, 4}.contains(_selected))
          SliverToBoxAdapter(
            child: IosSection(
              child: IosButton(
                expanded: true,
                label: widget.store.connected
                    ? 'Measure ${spec.label.toLowerCase()} now'
                    : 'Connect the band to measure',
                onPressed: widget.store.connected
                    ? () async {
                        final rtype = <int, int>{
                          1: OpenH59Rt.spo2,
                          2: OpenH59Rt.bloodPressure,
                          3: OpenH59Rt.stress,
                          4: OpenH59Rt.hrv,
                        }[_selected]!;
                        await widget.store.measure(rtype);
                        if (mounted) setState(() {});
                      }
                    : widget.store.connect,
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Details',
            children: <Widget>[
              IosRow(
                title: 'Source',
                value: _value(_selected, v) == kNoData ? 'None' : v.deviceName,
              ),
              IosRow(
                title: 'Last sync',
                value: _relativeSync(v.lastSyncAt),
              ),
              IosRow(
                title: 'Records',
                value: hasChart ? '${series.length}' : kNoData,
                subtitle: _selected == 1
                    ? 'Hourly maxima from the bc 0x2A history'
                    : null,
              ),
              if (_selected == 0)
                IosRow(
                  title: 'Live HR',
                  value: widget.store.liveHrStatus,
                  subtitle: hrIsFallback
                      ? 'bpm above is the latest stored value, not a live reading'
                      : 'From cmd 105 realtime frames only',
                ),
              if (_selected == 4 && v.latestRriMs != null)
                IosRow(
                  title: 'Latest RRI (raw interval)',
                  value: '${v.latestRriMs} ms',
                  subtitle: 'Raw beat-to-beat interval, not an HRV score',
                ),
              IosRow(
                icon: CupertinoIcons.waveform_path,
                title: 'ECG',
                subtitle: 'Waveform + estimated metrics · not a medical device',
                value: 'Open',
                showChevron: true,
                onTap: widget.onOpenEcg ??
                    () => Navigator.of(context).push(CupertinoPageRoute<void>(
                          builder: (_) => const EcgGuideScreen(),
                        )),
              ),
              IosRow(
                title: 'Measurement',
                value: hasChart || _value(_selected, v) != kNoData
                    ? 'Available'
                    : 'Not available',
                isLast: true,
              ),
            ],
          ),
        ),
        if (_selected == 1)
          const SliverToBoxAdapter(
            child: _Footnote(
              'The SpO₂ trend is one maximum per hour from the band\'s bc 0x2A '
              'history. The value above is a spot result when one was '
              'measured; missing hours are left blank, not interpolated.',
            ),
          ),
        if (isReferenceOnly)
          const SliverToBoxAdapter(
            child: _Footnote(
              'Reference only — this band is not a medical device. '
              'Consult a qualified professional for clinical decisions.',
            ),
          ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Metrics without a connected data source are shown as a dash. '
            'No value is estimated or filled in.',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Sleep detail — staged sleep, timeline, efficiency/score and naps.
// ---------------------------------------------------------------------------

class SleepDetailScreen extends StatefulWidget {
  const SleepDetailScreen({super.key, required this.store});

  final AppStore store;

  @override
  State<SleepDetailScreen> createState() => _SleepDetailScreenState();
}

class _SleepDetailScreenState extends State<SleepDetailScreen> {
  int _session = 0;

  @override
  Widget build(BuildContext context) {
    final sessions = widget.store.vitals.sleep;
    final hasSession = sessions.isNotEmpty;
    final index = hasSession ? _session.clamp(0, sessions.length - 1) : 0;
    final session = hasSession ? sessions[index] : null;
    final deep = session?.deepMinutes ?? 0;
    final rem = session?.remMinutes ?? 0;
    final light = session?.lightMinutes ?? 0;
    final total = session?.totalMinutes ?? 0;
    final awakeSlices = session == null
        ? <SleepStageSlice>[]
        : session.stages.where((s) => s.stage == 'awake').toList();
    final awake = awakeSlices.fold<int>(0, (sum, s) => sum + s.minutes);
    final efficiency = awakeSlices.isNotEmpty && total > 0
        ? ((total - awake) / total * 100).round()
        : null;

    return IosPage(
      title: 'Sleep',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minSize: 0,
        onPressed: widget.store.sync,
        child: Text(widget.store.syncing ? 'Syncing' : 'Sync',
            style: IosType.body.copyWith(color: IosColor.label(context))),
      ),
      slivers: <Widget>[
        if (sessions.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
              child: _PillSelector(
                labels: sessions
                    .map((s) =>
                        '${_weekdays[s.start.weekday - 1]} ${s.start.day}')
                    .toList(),
                selected: index,
                onChanged: (i) => setState(() => _session = i),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    session == null ? kNoData : session.durationLabel,
                    style:
                        IosType.metric.copyWith(color: IosColor.label(context)),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    session == null
                        ? 'No sleep session recorded'
                        : '${_weekdays[session.start.weekday - 1]} ${session.start.day} · '
                            '${_hm(session.start.hour, session.start.minute)} – '
                            '${_hm(session.end.hour, session.end.minute)}',
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context)),
                  ),
                  const SizedBox(height: IosSpace.lg),
                  if (hasSession)
                    SleepStageBar(session: session!, height: 180)
                  else
                    Text('Stage graph unavailable — no session data',
                        style: IosType.subhead
                            .copyWith(color: IosColor.tertiary(context))),
                  if (hasSession) ...<Widget>[
                    const SizedBox(height: IosSpace.sm),
                    Wrap(
                      spacing: IosSpace.md,
                      runSpacing: IosSpace.xs,
                      children: <Widget>[
                        _stageKey(IosColor.indigo, 'Deep', deep),
                        _stageKey(IosColor.blue, 'Light', light),
                        _stageKey(IosColor.teal, 'REM', rem),
                        if (awake > 0)
                          _stageKey(IosColor.orange, 'Awake', awake),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Stages',
            children: <Widget>[
              IosRow(
                  title: 'Light',
                  value: hasSession ? _minutesLabel(light) : kNoData),
              IosRow(
                  title: 'Deep',
                  value: hasSession ? _minutesLabel(deep) : kNoData),
              IosRow(
                  title: 'REM',
                  value: hasSession ? _minutesLabel(rem) : kNoData),
              IosRow(
                title: 'Awake',
                value: awake > 0 ? _minutesLabel(awake) : kNoData,
                subtitle: awake > 0 ? null : 'No awake minutes in this session',
              ),
              IosRow(
                title: 'Total',
                value: hasSession ? _minutesLabel(total) : kNoData,
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Quality',
            children: <Widget>[
              IosRow(
                title: 'Efficiency',
                value: efficiency == null ? kNoData : '$efficiency%',
                subtitle: efficiency == null
                    ? 'Band did not report awake minutes'
                    : 'Time asleep ÷ time in bed',
              ),
              IosRow(
                title: 'Sleep score',
                value: session?.sleepScore == null
                    ? kNoData
                    : '${session!.sleepScore}',
                // Clearly-labeled DERIVED; the band reports no score.
                subtitle: session?.sleepScore == null
                    ? 'No session to score'
                    : 'Derived in-app from real stages — not band-reported',
              ),
              // App-side sleep goal; local, NOT band-synced TargetSettingReq.
              _SliderRow(
                title: 'Sleep goal',
                valueLabel:
                    '${widget.store.sleepGoalMinutes ~/ 60}h ${widget.store.sleepGoalMinutes % 60}m',
                value: widget.store.sleepGoalMinutes.toDouble(),
                min: 60,
                max: 1440,
                divisions: 138,
                subtitle:
                    'App-side goal; not band-synced (no recovered sleep TargetSettingReq)',
                onChanged: (v) => widget.store.setSleepGoalMinutes(v.round()),
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Stage bars are the band\'s recorded sequence. Awake minutes are '
            'shown when the firmware reports them. Sleep score is a '
            'clearly-labeled DERIVED in-app value, not band-reported. The app '
            'does not ingest any recovered band-nap protocol '
            '(`sleep_lunch_protocol`) and does not log naps by hand — nothing '
            'invented.',
          ),
        ),
      ],
    );
  }

  Widget _stageKey(Color color, String label, int minutes) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: IosSpace.xxs),
        Text('$label ${_minutesLabel(minutes)}',
            style:
                IosType.caption.copyWith(color: IosColor.secondary(context))),
      ],
    );
  }
}

// The stage-bar painter lives in ui.dart as the shared SleepStageBarsPainter /
// SleepStageBar so the Today highlights and this screen render identically.

// ---------------------------------------------------------------------------
// 3. Sport — all 176 vendor sport types, start/stop, GPS placeholder, summary.
// ---------------------------------------------------------------------------

/// Static map of the 176 coded sport IDs from the vendor `SportTypeCatalog`.
/// Kept in Dart so no vendor strings are needed at runtime.
const Map<int, String> kSportTypes = <int, String>{
  4: 'Walk',
  5: 'Rope skipping',
  6: 'Swimming',
  7: 'Run',
  8: 'Hiking',
  9: 'Cycling',
  10: 'Other sports',
  11: 'Swing',
  20: 'Mountain climbing',
  21: 'Badminton',
  22: 'Yoga',
  23: 'Aerobics',
  24: 'Spinning bike',
  25: 'Kayaking',
  26: 'Elliptical machine',
  27: 'Rowing machine',
  28: 'PingPong',
  29: 'Tennis',
  30: 'Golf',
  31: 'Basketball',
  32: 'Football',
  33: 'Volleyball',
  34: 'Rock climbing',
  35: 'Dance',
  36: 'Roller skating',
  40: 'Treadmill',
  41: 'Indoor walking',
  42: 'Trail running',
  43: 'Walking',
  44: 'Playground running',
  45: 'Running for fat loss',
  50: 'Outdoor cycling',
  51: 'Indoor cycling',
  52: 'Mountain biking',
  53: 'BMX',
  55: 'Swimming in the pool',
  56: 'Outdoor swimming',
  57: 'Fin swimming',
  58: 'Synchronized swimming',
  60: 'Outdoor hiking',
  61: 'Orienteering',
  62: 'Fishing',
  63: 'Hunting',
  64: 'Skateboard',
  65: 'Parkour',
  66: 'ATV',
  67: 'Motocross',
  68: 'Racing',
  69: 'Hand crank',
  70: 'Marathon',
  71: 'Hurdle Race',
  80: 'Stair Climber',
  81: 'Stepper',
  82: 'Mixed Aerobic',
  83: 'Kickboxing',
  84: 'Core training',
  85: 'Cross-training',
  86: 'Indoor fitness',
  87: 'Group Gymnastics',
  88: 'Strength training',
  89: 'Interval training',
  90: 'Free training',
  91: 'Flexibility training',
  92: 'Gymnastics',
  93: 'Stretch',
  94: 'Pilates',
  95: 'Horizontal bar',
  96: 'Double bars',
  97: 'Battle Rope',
  98: 'Fitness exercise',
  99: 'Balance training',
  100: 'Step training',
  110: 'Square dance',
  111: 'Ballroom Dance',
  112: 'Belly dance',
  113: 'Ballet',
  114: 'Hip-hop',
  115: 'Zumba',
  116: 'Latin Dance',
  117: 'Jazz Dance',
  118: 'Hip-hop dance',
  119: 'pole dance',
  120: 'Break dance',
  121: 'Folk Dance',
  122: 'Music Dance',
  123: 'Modern Dance',
  124: 'Disco',
  125: 'Tap dance',
  126: 'Other dances',
  130: 'Boxing',
  131: 'Wrestling',
  132: 'Martial Arts',
  133: 'Tai Chi',
  134: 'Muay Thai',
  135: 'Judo',
  136: 'Taekwondo',
  137: 'Karate',
  138: 'Free fight',
  139: 'Swordsmanship',
  140: 'jiu-jitsu',
  141: 'Kendo',
  142: 'Kendo',
  150: 'Beach football',
  151: 'Beach Volleyball',
  152: 'Baseball',
  153: 'Softball',
  154: 'Football',
  155: 'Hockey',
  156: 'Squash',
  157: 'Gateball',
  158: 'Cricket',
  159: 'Handball',
  160: 'Bowling',
  161: 'Polo',
  162: 'Squash',
  163: 'Billiards',
  164: 'Takraw ball',
  165: 'Dodgeball',
  166: 'Water polo',
  167: 'Puck',
  168: 'Shuttlecock',
  169: 'Indoor football',
  170: 'Sandbag',
  171: 'Bocce',
  172: 'Palace Ball',
  173: 'floor ball',
  174: 'Australian Rules Football',
  175: 'Pickball',
  180: 'Outdoor boating',
  181: 'Sailing',
  182: 'Dragon Boat',
  183: 'surfing',
  184: 'Kitesurfing',
  185: 'Paddle',
  186: 'Paddleboard',
  187: 'Indoor surfing',
  188: 'rafting',
  189: 'Snorkeling',
  190: 'Snowboard',
  191: 'Snowboard',
  192: 'Alpine skiing',
  193: 'Cross-country skiing',
  194: 'Orienteering',
  195: 'Bathathlon',
  196: 'Outdoor Skating',
  197: 'Indoor skating',
  198: 'Curling',
  199: 'Snowmobile',
  200: 'Sleigh',
  201: 'Snowmobile',
  202: 'Snowshoeing',
  210: 'Hula hoop',
  211: 'frisbee',
  212: 'Darts',
  213: 'Kite flying',
  214: 'tug of war',
  215: 'Esports',
  216: 'Wanderer',
  217: 'Swing',
  218: 'Shuffleboard',
  219: 'Football',
  220: 'Somatosensory game',
  221: 'Bungee Jumping',
  222: 'Parachuting',
  223: 'Anusara',
  224: 'Yin Yoga',
  225: 'Pregnancy Yoga',
  230: 'Chess',
  231: 'Go',
  232: 'Checkers',
  233: 'Board Games',
  234: 'Bridge',
  235: 'Triathlon',
  236: 'Archery',
  237: 'Compound exercise',
  238: 'Driving',
};

class SportScreen extends StatefulWidget {
  const SportScreen({super.key, required this.store, this.onOpenGps});

  final AppStore store;

  /// Optional host callback. When absent the GPS tracking screen is pushed.
  final VoidCallback? onOpenGps;

  @override
  State<SportScreen> createState() => _SportScreenState();
}

class _SportScreenState extends State<SportScreen> {
  late final List<int> _ids;
  int _sportIndex = 0;
  bool _running = false;
  Duration _elapsed = Duration.zero;
  DateTime? _startedAt;
  Duration? _finishedDuration;
  Timer? _ticker;
  // Band-side session (cmd 0x77). `_bandSent` means the frame was written to
  // the band — the firmware ACK is not decoded yet, so we never claim the
  // band confirmed it.
  bool _bandSent = false;
  String? _bandError;

  @override
  void initState() {
    super.initState();
    _ids = kSportTypes.keys.toList()..sort();
    _sportIndex = _ids.indexOf(4);
    if (_sportIndex < 0) _sportIndex = 0;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _toggleSession() async {
    widget.store.tap();
    final sportId = _ids[_sportIndex];
    if (_running) {
      _ticker?.cancel();
      _ticker = null;
      final finished = _startedAt == null
          ? _elapsed
          : DateTime.now().difference(_startedAt!);
      final minutes = finished.inMinutes;
      // Tell the band to end its session too (cmd 0x77 sub 4) — best effort;
      // the stopwatch result is the phone-side source of truth either way.
      if (_bandSent && widget.store.connected) {
        final ok = await widget.store
            .sendRaw(DeviceControl().stopSport(sportId));
        if (mounted) {
          setState(() {
            _bandSent = false;
            _bandError = ok ? null : 'Band stop command not acknowledged';
          });
        }
      } else if (mounted) {
        setState(() => _bandSent = false);
      }
      if (mounted) {
        setState(() {
          _running = false;
          _elapsed = finished;
          _finishedDuration = finished;
          _startedAt = null;
        });
      }
      widget.store.showMessage(minutes > 0
          ? 'Session stopped — $minutes min on the stopwatch'
          : 'Stopped — under a minute');
      return;
    }
    // Start: phone stopwatch always runs; the band gets cmd 0x77 sub 1 only
    // when actually connected. Frame layout matches the vendor app
    // (SportRunningActivity); ACK semantics unverified on air.
    String? bandNote;
    if (widget.store.connected) {
      final ok = await widget.store
          .sendRaw(DeviceControl().startSport(sportId));
      bandNote = ok
          ? 'Band start command sent (ACK not decoded yet)'
          : 'Band start command failed to send';
    }
    if (mounted) {
      setState(() {
        _running = true;
        _elapsed = Duration.zero;
        _finishedDuration = null;
        _startedAt = DateTime.now();
        _bandSent = widget.store.connected;
        _bandError = bandNote;
      });
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final start = _startedAt;
      if (start == null) return;
      if (!mounted) return;
      setState(() => _elapsed = DateTime.now().difference(start));
    });
  }

  void _showSportPicker() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => Container(
        height: 280,
        color: IosColor.background(ctx),
        child: Column(
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                CupertinoButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Done',
                      style: IosType.body.copyWith(color: IosColor.label(ctx))),
                ),
                Text('Sport type (${_ids.length})',
                    style:
                        IosType.headline.copyWith(color: IosColor.label(ctx))),
                const SizedBox(width: 64),
              ],
            ),
            Expanded(
              child: CupertinoPicker(
                scrollController:
                    FixedExtentScrollController(initialItem: _sportIndex),
                itemExtent: 36,
                onSelectedItemChanged: (i) {
                  if (i >= 0 && i < _ids.length) {
                    setState(() => _sportIndex = i);
                  }
                },
                children: _ids
                    .map((id) => Center(
                          child: Text('$id · ${kSportTypes[id]}',
                              style: IosType.body
                                  .copyWith(color: IosColor.label(ctx))),
                        ))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sportId = _ids[_sportIndex];
    final displayed =
        _running ? _elapsed : (_finishedDuration ?? Duration.zero);
    final hasSummary = !_running && _finishedDuration != null;

    return IosPage(
      title: 'Sport',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Session',
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(_durationLabel(displayed),
                      style: IosType.metric
                          .copyWith(color: IosColor.label(context))),
                  const SizedBox(height: 2),
                  Text(
                    _running
                        ? 'Local stopwatch · ${kSportTypes[sportId]}'
                        : hasSummary
                            ? 'Finished · ${kSportTypes[sportId]}'
                            : 'Ready · ${kSportTypes[sportId]}',
                    style: IosType.footnote
                        .copyWith(color: IosColor.secondary(context)),
                  ),
                  const SizedBox(height: IosSpace.lg),
                  IosButton(
                    expanded: true,
                    label: _running ? 'Stop session' : 'Start session',
                    onPressed: _toggleSession,
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Setup',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.flame_fill,
                iconColor: CupertinoColors.black,
                title: 'Sport type',
                subtitle: '${_ids.length} coded types available',
                value: kSportTypes[sportId],
                showChevron: true,
                onTap: _showSportPicker,
              ),
              IosRow(
                icon: CupertinoIcons.dot_radiowaves_left_right,
                iconColor: CupertinoColors.black,
                title: 'Band session (cmd 0x77)',
                subtitle: _bandError ??
                    (_bandSent
                        ? 'Start sent to band · ACK not decoded yet'
                        : widget.store.connected
                            ? 'Starts with the session when connected'
                            : 'Band not connected — phone stopwatch only'),
                value: _bandSent ? 'Sent' : 'Idle',
              ),
              IosRow(
                icon: CupertinoIcons.location,
                iconColor: CupertinoColors.black,
                title: 'GPS run tracking',
                subtitle:
                    'Phone GPS needs location permission / native service',
                value: 'Open',
                showChevron: true,
                onTap: widget.onOpenGps ??
                    () => Navigator.of(context).push(CupertinoPageRoute<void>(
                          builder: (_) => const GpsTrackingScreen(),
                        )),
              ),
              IosRow(
                icon: CupertinoIcons.heart_fill,
                iconColor: IosColor.red,
                title: 'Heart rate',
                value: _num(widget.store.vitals.heartRate),
                subtitle: widget.store.liveHrPhase == LiveHrPhase.locked
                    ? 'bpm · live while connected'
                    : 'bpm · latest today',
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: _BandWorkoutsSection(store: widget.store),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: hasSummary ? 'Summary' : 'Recorded values',
            children: <Widget>[
              IosRow(title: 'Duration', value: _durationLabel(displayed)),
              IosRow(
                title: 'Distance',
                value: kNoData,
                subtitle: 'No GPS track recorded',
              ),
              IosRow(title: 'Calories', value: kNoData),
              IosRow(title: 'Steps', value: kNoData),
              IosRow(
                title: 'Route',
                value: kNoData,
                subtitle: 'GPS placeholder',
                isLast: true,
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Elapsed time comes from the phone clock and is real. Distance, '
            'calories, steps and route stay blank until a sensor or GPS '
            'source is connected.',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3b. Workouts recorded on the band (sport-plus bc sync) — real band data
// only; the list is empty until a sync actually returns sessions.
// ---------------------------------------------------------------------------

class _BandWorkoutsSection extends StatelessWidget {
  const _BandWorkoutsSection({required this.store});

  final AppStore store;

  static String _when(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(t.year, t.month, t.day);
    final days = today.difference(d).inDays;
    final hm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (days == 0) return 'Today $hm';
    if (days == 1) return 'Yesterday $hm';
    return '${t.day}/${t.month} $hm';
  }

  @override
  Widget build(BuildContext context) {
    final workouts = store.vitals.workouts;
    final children = <Widget>[
      IosRow(
        icon: CupertinoIcons.checkmark_seal,
        iconColor: CupertinoColors.black,
        title: workouts.isEmpty
            ? 'No workouts on the band'
            : '${workouts.length} workout${workouts.length == 1 ? '' : 's'} on the band',
        subtitle: workouts.isEmpty
            ? 'Pulled during sync · empty means the band sent none (or does '
                'not support sport-plus — unverified on air)'
            : 'From the band via sport-plus sync (bc 0x41/0x43)',
        value: workouts.isEmpty ? '—' : '${workouts.length}',
      ),
    ];
    // Most recent first (band summary order preserved, reversed for display).
    for (var i = workouts.length - 1; i >= 0 && i >= workouts.length - 8; i--) {
      final w = workouts[i];
      final name = kSportTypes[w.sportType] ?? 'Sport ${w.sportType}';
      final dur = _minutesLabel((w.durationSec / 60).round());
      final dist = w.distanceM > 0 ? '${(w.distanceM / 1000).toStringAsFixed(2)} km' : kNoData;
      final kcal = w.calories > 0 ? '${w.calories} kcal' : kNoData;
      final hr = w.rateAvg > 0 ? 'avg ${w.rateAvg} bpm' : (w.hrSeries.isNotEmpty ? 'hr series ${w.hrSeries.length}' : kNoData);
      children.add(IosRow(
        title: '$name · $_when(w.startTime)',
        subtitle: '$dur · $dist · $kcal · $hr',
        value: w.steps > 0 ? '${w.steps} steps' : null,
        isLast: i == 0 || i == workouts.length - 8,
      ));
    }
    return IosSection(title: 'Workouts on your band', children: children);
  }
}

// ---------------------------------------------------------------------------
// 4. Alarms — add / edit / delete with time pickers and repeat days.
// ---------------------------------------------------------------------------

class _Alarm {
  _Alarm({required this.slot, required this.hour, required this.minute});

  /// Band alarm slot (0-based). The band stores a fixed number of slots, so a
  /// slot is never reused implicitly by list position.
  final int slot;
  int hour;
  int minute;
  int repeat = 0; // bit 0 = Mon ... bit 6 = Sun
  bool enabled = true;

  String get time => _hm(hour, minute);

  String get repeatLabel {
    if (repeat == 0) return 'Once';
    if (repeat == 0x7F) return 'Every day';
    if (repeat == 0x1F) return 'Weekdays';
    if (repeat == 0x60) return 'Weekends';
    final days = <String>[];
    for (var i = 0; i < 7; i++) {
      if (repeat & (1 << i) != 0) days.add(_dayNames[i]);
    }
    return days.join(', ');
  }
}

class AlarmsScreen extends StatefulWidget {
  const AlarmsScreen({super.key, required this.store});

  final AppStore store;

  @override
  State<AlarmsScreen> createState() => _AlarmsScreenState();
}

class _AlarmsScreenState extends State<AlarmsScreen> {
  static const int _maxSlots = 5;
  final List<_Alarm> _alarms = <_Alarm>[];

  @override
  void initState() {
    super.initState();
    // Restore the app-side copy so the list survives restarts. Entries with
    // missing/garbled fields are skipped; slot collisions keep the first.
    for (final m in widget.store.loadAlarms()) {
      final slot = m['slot'];
      final hour = m['hour'];
      final minute = m['minute'];
      if (slot is! int || hour is! int || minute is! int) continue;
      if (slot < 0 || slot >= _maxSlots) continue;
      final alarm = _Alarm(
          slot: slot, hour: hour.clamp(0, 23), minute: minute.clamp(0, 59));
      alarm.repeat = m['repeat'] is int ? m['repeat'] as int : 0;
      alarm.enabled = m['enabled'] == true;
      if (!_alarms.any((a) => a.slot == alarm.slot)) _alarms.add(alarm);
    }
    _alarms.sort((a, b) => a.slot.compareTo(b.slot));
  }

  void _persist() => widget.store.saveAlarms(_alarms
      .map((a) => <String, dynamic>{
            'slot': a.slot,
            'hour': a.hour,
            'minute': a.minute,
            'repeat': a.repeat,
            'enabled': a.enabled,
          })
      .toList());

  int? _freeSlot() {
    for (var i = 0; i < _maxSlots; i++) {
      if (!_alarms.any((a) => a.slot == i)) return i;
    }
    return null;
  }

  /// Returns true only when the band acknowledged the write.
  Future<bool> _push(_Alarm alarm) async {
    if (!widget.store.connected) return false;
    return widget.store.sendRaw(DeviceControl().setAlarm(
      slot: alarm.slot,
      hour: alarm.hour,
      minute: alarm.minute,
      repeatMask: alarm.repeat,
      enabled: alarm.enabled,
    ));
  }

  Future<bool> _clear(_Alarm alarm) async {
    if (!widget.store.connected) return false;
    return widget.store.sendRaw(DeviceControl().clearAlarm(alarm.slot));
  }

  void _addAlarm() {
    widget.store.tap();
    final slot = _freeSlot();
    if (slot == null) {
      widget.store.showMessage('All $_maxSlots band alarm slots are in use');
      return;
    }
    final alarm = _Alarm(slot: slot, hour: 7, minute: 0);
    showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => _AlarmEditor(
        alarm: alarm,
        isNew: true,
        onSave: () async {
          final navigator = Navigator.of(ctx);
          final connected = widget.store.connected;
          final sent = connected ? await _push(alarm) : false;
          setState(() {
            _alarms.add(alarm);
            _alarms.sort((a, b) => a.slot.compareTo(b.slot));
          });
          _persist();
          navigator.pop();
          widget.store.showMessage(!connected
              ? 'Saved on this phone — connect the band to write it'
              : sent
                  ? 'Alarm sent to the band'
                  : 'Alarm write failed — see Last error');
        },
        onCancel: () => Navigator.pop(ctx),
      ),
    );
  }

  void _editAlarm(_Alarm alarm) {
    widget.store.tap();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => _AlarmEditor(
        alarm: alarm,
        onSave: () async {
          final navigator = Navigator.of(ctx);
          final connected = widget.store.connected;
          final sent = connected ? await _push(alarm) : false;
          setState(() {});
          _persist();
          navigator.pop();
          widget.store.showMessage(!connected
              ? 'Saved on this phone — connect the band to write it'
              : sent
                  ? 'Alarm sent to the band'
                  : 'Alarm write failed — see Last error');
        },
        onCancel: () => Navigator.pop(ctx),
        onDelete: () async {
          final navigator = Navigator.of(ctx);
          final connected = widget.store.connected;
          final cleared = connected ? await _clear(alarm) : false;
          setState(() => _alarms.remove(alarm));
          _persist();
          navigator.pop();
          widget.store.showMessage(!connected
              ? 'Alarm removed here'
              : cleared
                  ? 'Alarm cleared on the band'
                  : 'Alarm clear failed — see Last error');
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Alarms',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minSize: 0,
        onPressed: _addAlarm,
        child: Text('Add',
            style: IosType.body.copyWith(color: IosColor.label(context))),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Band alarms',
            children: _alarms.isEmpty
                ? const <Widget>[
                    IosRow(
                      title: 'No alarms',
                      subtitle: 'Add one to schedule a silent band wake-up',
                    ),
                  ]
                : List<Widget>.generate(_alarms.length, (i) {
                    final alarm = _alarms[i];
                    return IosRow(
                      icon: CupertinoIcons.alarm,
                      iconColor: CupertinoColors.black,
                      title: alarm.time,
                      subtitle: alarm.repeatLabel,
                      value: alarm.enabled ? 'On' : 'Off',
                      showChevron: true,
                      isLast: i == _alarms.length - 1,
                      onTap: () => _editAlarm(alarm),
                    );
                  }),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: IosSpace.md, vertical: IosSpace.sm),
            child: IosButton(
              expanded: true,
              label: 'Add alarm',
              onPressed: _addAlarm,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _Footnote(
            widget.store.connected
                ? 'Alarms are written to the band immediately and saved on this phone. $_maxSlots slots available.'
                : 'Saved on this phone; connect the band to write alarms to it. The band keeps its own copy once written.',
          ),
        ),
      ],
    );
  }
}

class _AlarmEditor extends StatefulWidget {
  const _AlarmEditor({
    required this.alarm,
    required this.onSave,
    required this.onCancel,
    this.onDelete,
    this.isNew = false,
  });

  final _Alarm alarm;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final VoidCallback? onDelete;
  final bool isNew;

  @override
  State<_AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<_AlarmEditor> {
  late int _hour;
  late int _minute;
  late int _repeat;
  late bool _enabled;

  @override
  void initState() {
    super.initState();
    _hour = widget.alarm.hour;
    _minute = widget.alarm.minute;
    _repeat = widget.alarm.repeat;
    _enabled = widget.alarm.enabled;
  }

  void _commit() {
    widget.alarm.hour = _hour;
    widget.alarm.minute = _minute;
    widget.alarm.repeat = _repeat;
    widget.alarm.enabled = _enabled;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: IosColor.background(context),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: IosSpace.md, vertical: IosSpace.xs),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minSize: 0,
                    onPressed: widget.onCancel,
                    child: Text('Cancel',
                        style: IosType.body
                            .copyWith(color: IosColor.secondary(context))),
                  ),
                  Text(widget.isNew ? 'New alarm' : 'Edit alarm',
                      style: IosType.headline
                          .copyWith(color: IosColor.label(context))),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minSize: 0,
                    onPressed: () {
                      _commit();
                      widget.onSave();
                    },
                    child: Text('Save',
                        style: IosType.headline
                            .copyWith(color: IosColor.label(context))),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 120,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: CupertinoPicker(
                      scrollController:
                          FixedExtentScrollController(initialItem: _hour),
                      itemExtent: 34,
                      onSelectedItemChanged: (i) => setState(() => _hour = i),
                      children: List<Widget>.generate(
                          24,
                          (h) => Center(
                                child: Text('$h',
                                    style: IosType.body.copyWith(
                                        color: IosColor.label(context))),
                              )),
                    ),
                  ),
                  Expanded(
                    child: CupertinoPicker(
                      scrollController:
                          FixedExtentScrollController(initialItem: _minute),
                      itemExtent: 34,
                      onSelectedItemChanged: (i) => setState(() => _minute = i),
                      children: List<Widget>.generate(
                          60,
                          (m) => Center(
                                child: Text(m.toString().padLeft(2, '0'),
                                    style: IosType.body.copyWith(
                                        color: IosColor.label(context))),
                              )),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.xs),
              child: Text('Repeat',
                  style: IosType.footnote
                      .copyWith(color: IosColor.secondary(context))),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List<Widget>.generate(7, (i) {
                  final active = _repeat & (1 << i) != 0;
                  return CupertinoButton(
                    padding: EdgeInsets.zero,
                    minSize: 0,
                    onPressed: () => setState(() {
                      _repeat =
                          active ? _repeat & ~(1 << i) : _repeat | (1 << i);
                    }),
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active
                            ? CupertinoColors.black
                            : const Color(0x00000000),
                        shape: BoxShape.circle,
                      ),
                      child: Text(_weekdays[i],
                          style: IosType.footnote.copyWith(
                              color: active
                                  ? CupertinoColors.white
                                  : IosColor.label(context))),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: IosSpace.sm),
            _SwitchRow(
              title: 'Enabled',
              subtitle: 'The band buzzes silently at the set time',
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
              isLast: true,
            ),
            if (widget.onDelete != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: IosSpace.md, vertical: IosSpace.sm),
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minSize: 0,
                  onPressed: widget.onDelete,
                  child: Text('Delete alarm',
                      style: IosType.body
                          .copyWith(color: IosColor.label(context))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Find band — haptic via the store plus visual feedback.
// ---------------------------------------------------------------------------

class FindBandScreen extends StatefulWidget {
  const FindBandScreen({super.key, required this.store});

  final AppStore store;

  @override
  State<FindBandScreen> createState() => _FindBandScreenState();
}

class _FindBandScreenState extends State<FindBandScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _searching = false;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    widget.store.tap();
    setState(() {
      _searching = true;
    });
    _pulse.repeat();
    if (widget.store.connected) {
      final ok = await widget.store.sendRaw(DeviceControl().findBand());
      widget.store.showMessage(ok
          ? 'Locate signal sent to the band'
          : 'Locate command failed — see Last error');
    } else {
      widget.store
          .showMessage('Band not connected — only the phone haptic fired');
    }
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() => _searching = false);
      _pulse.stop();
      _pulse.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Find band',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.lg),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    width: 180,
                    height: 180,
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (BuildContext context, Widget? child) {
                        return CustomPaint(
                          painter: _FindPulsePainter(
                            progress: _searching ? _pulse.value : 0,
                            active: _searching,
                          ),
                          child: const Center(
                            child: Icon(CupertinoIcons.bluetooth,
                                size: 38, color: CupertinoColors.black),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: IosSpace.md),
                  Text(
                    _searching ? 'Sending locate signal…' : 'Ready to locate',
                    style: IosType.headline
                        .copyWith(color: IosColor.label(context)),
                  ),
                  const SizedBox(height: IosSpace.xs),
                  Text(
                    widget.store.connected
                        ? 'Your band will buzz so you can find it.'
                        : 'Connect the band to send the locate signal.',
                    textAlign: TextAlign.center,
                    style: IosType.subhead
                        .copyWith(color: IosColor.secondary(context)),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: IosSpace.md, vertical: IosSpace.sm),
            child: IosButton(
              expanded: true,
              label: _searching ? 'Locating…' : 'Find band',
              onPressed: _find,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Feedback',
            children: <Widget>[
              IosRow(
                title: 'Connection',
                value: widget.store.connected
                    ? 'Connected'
                    : (widget.store.connecting
                        ? 'Connecting'
                        : 'Not connected'),
              ),
              _SwitchRow(
                title: 'Haptics',
                subtitle: 'Phone taps on actions',
                value: widget.store.haptics,
                onChanged: widget.store.setHaptics,
                isLast: true,
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'The phone haptic is real. Band vibration is only sent when a '
            'device is connected.',
          ),
        ),
      ],
    );
  }
}

class _FindPulsePainter extends CustomPainter {
  _FindPulsePainter({required this.progress, required this.active});

  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final base = math.min(size.width, size.height) / 2 - 8;
    canvas.drawCircle(
      center,
      base * 0.55,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = IosColor.gray.withOpacity(0.25),
    );
    if (!active) return;
    for (var i = 0; i < 3; i++) {
      final phase = (progress + i / 3) % 1.0;
      final radius = base * (0.45 + phase * 0.55);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = CupertinoColors.black.withOpacity((1 - phase) * 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FindPulsePainter old) =>
      old.progress != progress || old.active != active;
}

// ---------------------------------------------------------------------------
// 6. Device settings — intervals, reminders, display, power, calibration.
// ---------------------------------------------------------------------------

class DeviceSettingsScreen extends StatefulWidget {
  const DeviceSettingsScreen({
    super.key,
    required this.store,
    this.onPowerCommand,
    this.onFactoryReset,
  });

  final AppStore store;
  final ValueChanged<String>? onPowerCommand;
  final VoidCallback? onFactoryReset;

  @override
  State<DeviceSettingsScreen> createState() => _DeviceSettingsScreenState();
}

class _DeviceSettingsScreenState extends State<DeviceSettingsScreen> {
  // Real device-control frame builder; every wired control sends a real frame.
  static final _control = DeviceControl();
  double _sedentaryInterval = 60;
  bool _sedentary = true;
  bool _drink = true;
  double _brightness = 60;
  bool _time24h = true;
  bool _band24h = true;
  bool _batterySaver = false;
  int _touchAction = 0;

  static const List<String> _touchActions = <String>[
    'None',
    'Raise to wake',
    'Flashlight',
    'Start workout',
    'Find phone'
  ];

  void _reportCommand(String label) {
    widget.store.tap();
    final callback = widget.onPowerCommand;
    if (callback != null) {
      callback(label);
      return;
    }
    widget.store.showMessage('$label is not available in this build');
  }

  /// Send a real device-control frame; honest send-only; no silent no-op.
  void _sendControl(Uint8List frame, String label) {
    widget.store.tap();
    unawaited(widget.store.sendRaw(frame).then((ok) {
      if (ok) widget.store.showMessage('Sent: $label');
    }));
  }

  void _showTouchPicker() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => Container(
        height: 216,
        color: IosColor.background(ctx),
        child: _StringPickerSheet(
          options: _touchActions,
          initialIndex: _touchAction,
          onChanged: (i) {
            setState(() => _touchAction = i);
            // real cmd 0x3B inferred; appType codes are verified 0..10 but
            // these labels are app-chosen, not vendor-readback. hardware-unverified.
            _sendControl(
                _control.setTouchConfig(appType: i), 'Touch configuration');
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Device',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Heart rate',
            child: Column(
              children: <Widget>[
                _SliderRow(
                  title: 'Band sampling interval',
                  // MINUTES, matching cmd 0x16/22; not seconds.
                  valueLabel: '${widget.store.hrIntervalMin} min',
                  value: widget.store.hrIntervalMin.toDouble(),
                  min: 1,
                  max: 60,
                  divisions: 59,
                  // Real, persisted, applied to the band (cmd 22). Not local-only.
                  onChanged: (v) => widget.store.setHrIntervalMin(v.round()),
                  subtitle:
                      'How often the band logs heart rate (cmd 22, minutes; '
                      'on-wrist effect not hardware-verified). The band '
                      'reports the interval it used in its history header '
                      'and every sample is placed on that time axis. The app '
                      'polls live heart rate every 5 s while connected.',
                ),
                IosRow(
                  title: 'Band reports',
                  value: widget.store.bandHrIntervalMin != null
                      ? '${widget.store.bandHrIntervalMin} min'
                      : 'unknown',
                  subtitle: 'Interval the band reported in its last history '
                      'sync — sync the band to read it',
                ),
                IosRow(
                    title: 'High alert',
                    value: widget.store.hrAlerts
                        ? '${widget.store.hrHigh} bpm'
                        : 'off'),
                IosRow(
                    title: 'Low alert',
                    value: widget.store.hrAlerts
                        ? '${widget.store.hrLow} bpm'
                        : 'off'),
                _SwitchRow(
                  title: 'Heart rate alerts',
                  subtitle: 'Notify me outside my usual range',
                  value: widget.store.hrAlerts,
                  onChanged: widget.store.setHrAlerts,
                  isLast: true,
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Reminders',
            children: <Widget>[
              _SwitchRow(
                title: 'Sedentary reminder',
                value: _sedentary,
                onChanged: (v) {
                  setState(() => _sedentary = v);
                  _sendControl(
                      _control.setSedentaryReminder(
                          enabled: v,
                          intervalMinutes: _sedentaryInterval.round()),
                      'Sedentary reminder');
                },
              ),
              _SliderRow(
                title: 'Sit interval',
                valueLabel: '${_sedentaryInterval.round()} min',
                value: _sedentaryInterval,
                min: 15,
                max: 180,
                divisions: 11,
                onChanged: (v) => setState(() => _sedentaryInterval = v),
              ),
              _SwitchRow(
                title: 'Drink reminder',
                subtitle: 'Gentle hydration nudges',
                value: _drink,
                onChanged: (v) {
                  setState(() => _drink = v);
                  _sendControl(
                      _control.setDrinkReminder(enabled: v), 'Drink reminder');
                },
              ),
              IosRow(
                title: 'Drink times',
                value: kNoData,
                subtitle: 'Schedule not configured',
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Display',
            child: Column(
              children: <Widget>[
                _SliderRow(
                  title: 'Brightness',
                  valueLabel: '${_brightness.round()}%',
                  value: _brightness,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  onChanged: (v) {
                    setState(() => _brightness = v);
                    // real cmd 0x1B inferred payload; hardware-unverified
                    _sendControl(
                        _control.setBrightness(v.round()), 'Brightness');
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('Time format',
                          style: IosType.body
                              .copyWith(color: IosColor.label(context))),
                      const SizedBox(height: IosSpace.xs),
                      CupertinoSegmentedControl<bool>(
                        selectedColor: CupertinoColors.black,
                        unselectedColor: CupertinoColors.white,
                        borderColor: CupertinoColors.transparent,
                        pressedColor: CupertinoColors.systemGrey5,
                        groupValue: _time24h,
                        onValueChanged: (v) => setState(() => _time24h = v),
                        children: const <bool, Widget>{
                          false: Padding(
                            padding:
                                EdgeInsets.symmetric(vertical: IosSpace.xs),
                            child: Text('12-hour'),
                          ),
                          true: Padding(
                            padding:
                                EdgeInsets.symmetric(vertical: IosSpace.xs),
                            child: Text('24-hour'),
                          ),
                        },
                      ),
                    ],
                  ),
                ),
                _SwitchRow(
                  title: '24-hour clock on band',
                  // Independent band setting; NOT mirrored from phone. real cmd 0x0A inferred.
                  value: _band24h,
                  onChanged: (v) {
                    setState(() => _band24h = v);
                    _sendControl(_control.set24Hour(v), '24-hour clock');
                  },
                  isLast: true,
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Touch & gestures',
            children: <Widget>[
              IosRow(
                title: 'Button action',
                subtitle: 'Configured on the band',
                value: _touchActions[_touchAction],
                showChevron: true,
                onTap: _showTouchPicker,
              ),
              IosRow(
                title: 'Strength',
                value: kNoData,
                subtitle: 'Not reported by this band',
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Calibration',
            children: <Widget>[
              IosRow(
                title: 'Wear / sensor calibration',
                subtitle: 'Requires the vendor calibration sequence',
                showChevron: true,
                onTap: () => _confirm(
                  context,
                  title: 'Calibration',
                  message: 'Wear calibration needs the band protocol and a '
                      'connected device. Nothing was changed.',
                  actionLabel: 'OK',
                  destructive: false,
                  onConfirm: () {},
                ),
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Power',
            children: <Widget>[
              _SwitchRow(
                title: 'Battery saver',
                subtitle: 'Reduces sampling and brightness',
                value: _batterySaver,
                onChanged: (v) {
                  setState(() => _batterySaver = v);
                  _sendControl(_control.setBatterySaver(v), 'Battery saver');
                },
              ),
              IosRow(
                title: 'Reboot band',
                showChevron: true,
                onTap: () => _confirm(
                  context,
                  title: 'Reboot band',
                  message: 'Rebooting restarts the band firmware.',
                  actionLabel: 'Reboot',
                  onConfirm: () {
                    if (mounted) _reportCommand('Reboot');
                  },
                ),
              ),
              IosRow(
                title: 'Shut down',
                showChevron: true,
                onTap: () => _confirm(
                  context,
                  title: 'Shut down band',
                  message:
                      'The band will stop tracking until powered on again.',
                  actionLabel: 'Shut down',
                  onConfirm: () {
                    if (mounted) _reportCommand('Shut down');
                  },
                ),
              ),
              IosRow(
                title: 'Close Bluetooth',
                showChevron: true,
                onTap: () => _confirm(
                  context,
                  title: 'Close Bluetooth',
                  message: 'The band link will be closed.',
                  actionLabel: 'Close',
                  onConfirm: () {
                    if (mounted) _reportCommand('Close Bluetooth');
                  },
                ),
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Factory reset',
            children: <Widget>[
              IosRow(
                title: 'Restore factory settings',
                subtitle: 'Erases all data stored on the band',
                showChevron: true,
                onTap: () => _confirm(
                  context,
                  title: 'Factory reset',
                  message: 'This erases everything on the band and cannot be '
                      'undone. A verified 0xFF frame is sent; this app does '
                      'not confirm the on-wrist effect.',
                  actionLabel: 'Reset',
                  onConfirm: () {
                    if (!mounted) return;
                    final callback = widget.onFactoryReset;
                    if (callback != null) {
                      callback();
                    } else {
                      widget.store.showMessage(
                          'Factory reset is not available in this build');
                    }
                  },
                ),
                isLast: true,
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Heart-rate interval is written to the band (cmd 22, minutes; '
            'verified key, on-wrist effect not hardware-verified). Other '
            'controls on this screen are local-only; for verified/inferred '
            'wire commands use Device control.',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 7. Data — export / import, sync status, retention, integrations.
// ---------------------------------------------------------------------------

class DataScreen extends StatefulWidget {
  const DataScreen({
    super.key,
    required this.store,
    this.onManageData,
    this.onApiKeyChanged,
  });

  final AppStore store;
  final VoidCallback? onManageData;
  final ValueChanged<String>? onApiKeyChanged;

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  late int _retention = widget.store.retentionDays;
  bool _hcBusy = false;
  String _hcStatus = 'Not connected';

  int get _syncIntervalIndex {
    final m = widget.store.syncIntervalMinutes;
    if (m <= 0) return 0;
    if (m <= 15) return 1;
    if (m <= 60) return 2;
    return 3;
  }

  /// Explicit user action only. Never called automatically on startup/sync.
  Future<void> _exportToHealthConnect() async {
    widget.store.tap();
    if (_hcBusy) return;
    setState(() => _hcBusy = true);
    try {
      if (!await HealthConnectApi.isAvailable()) {
        widget.store
            .showMessage('Health Connect is not available on this device');
        return;
      }
      if (!await HealthConnectApi.hasPermissions()) {
        final granted = await HealthConnectApi.requestPermissions();
        if (!granted) {
          widget.store.showMessage(
              'Health Connect permission not granted — nothing was written');
          return;
        }
      }
      final result = await HealthConnectApi.writeVitals(widget.store.vitals);
      setState(() => _hcStatus = 'Exported ${result.written} rows');
      widget.store.showMessage(
        result.isEmpty
            ? 'No new readings to export — nothing was written'
            : 'Exported ${result.written} rows to Health Connect',
      );
    } on HealthConnectException catch (e) {
      widget.store.showMessage(e.message);
    } finally {
      if (mounted) setState(() => _hcBusy = false);
    }
  }

  /// Opt-in key entry. The key is never displayed after entry, logged, or
  /// sent anywhere except Gemini from the explicit AI action.
  Future<void> _showApiKeyDialog() async {
    final controller = TextEditingController();
    final saved = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Gemini API key'),
        content: Padding(
          padding: const EdgeInsets.only(top: IosSpace.xs),
          child: CupertinoTextField(
            controller: controller,
            obscureText: true,
            placeholder: 'Stored on this device only',
          ),
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final key = controller.text.trim();
    controller.dispose();
    if (key.isEmpty) {
      widget.store.setApiKey('');
      widget.onApiKeyChanged?.call('');
      widget.store.showMessage('Stored API key cleared');
      return;
    }
    widget.store.setApiKey(key);
    widget.onApiKeyChanged?.call(key);
    widget.store.showMessage('API key stored on this device');
  }

  static const List<String> _retentionOptions = <String>[
    'Forever',
    '1 year',
    '90 days'
  ];

  void _run(VoidCallback? callback, String message) {
    widget.store.tap();
    if (callback != null) {
      callback();
      return;
    }
    widget.store.showMessage(message);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final vitals = store.vitals;
    final connected = store.connected;
    final deviceName =
        vitals.deviceName.isEmpty ? 'No band bound' : vitals.deviceName;
    return IosPage(
      title: 'Data',
      slivers: <Widget>[
        // Hero card: connection state, last sync and the one primary action
        // together — nothing to hunt for.
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.sm, IosSpace.md, 0),
            child: Container(
              padding: const EdgeInsets.all(IosSpace.md),
              decoration: BoxDecoration(
                color: IosColor.card(context),
                borderRadius: BorderRadius.circular(IosRadius.card),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: connected ? IosColor.green : IosColor.gray,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: IosSpace.xs),
                      Expanded(
                        child: Text(deviceName,
                            style: IosType.title3
                                .copyWith(color: IosColor.label(context)),
                            overflow: TextOverflow.ellipsis),
                      ),
                      Text(
                        store.connecting
                            ? 'Connecting…'
                            : connected
                                ? 'Connected'
                                : 'Not connected',
                        style: IosType.subhead.copyWith(
                            color: connected
                                ? IosColor.green
                                : IosColor.secondary(context)),
                      ),
                    ],
                  ),
                  const SizedBox(height: IosSpace.sm),
                  Text(
                    vitals.lastSyncAt == null
                        ? 'Never synced yet'
                        : 'Last synced ${_relativeSync(vitals.lastSyncAt)}',
                    style: IosType.headline
                        .copyWith(color: IosColor.label(context)),
                  ),
                  if (store.lastError != null) ...<Widget>[
                    const SizedBox(height: IosSpace.xxs),
                    Text(store.lastError!,
                        style: IosType.footnote.copyWith(color: IosColor.red),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ],
                  const SizedBox(height: IosSpace.md),
                  IosButton(
                    expanded: true,
                    label: store.syncing ? 'Syncing…' : 'Sync now',
                    onPressed: store.sync,
                  ),
                ],
              ),
            ),
          ),
        ),
        // Auto sync: the toggle and the interval belong together.
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Automatic sync',
            children: <Widget>[
              _SwitchRow(
                title: 'Auto sync',
                subtitle: 'Pull steps, HR, stress and sleep while connected',
                value: store.autoSync,
                onChanged: store.setAutoSync,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text('Sync every',
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(context))),
                    const SizedBox(height: IosSpace.xs),
                    _PillSelector(
                      labels: const <String>['Off', '15 min', '1 hour', '4 hours'],
                      selected: _syncIntervalIndex,
                      onChanged: (v) => store.setSyncIntervalMinutes(
                          <int>[0, 15, 60, 240][v]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'History',
            children: <Widget>[
              IosRow(
                title: 'Export history',
                subtitle: 'JSON or CSV, copied to the clipboard',
                showChevron: true,
                onTap: () => _run(widget.onManageData,
                    'Data management is not available in this build'),
              ),
              IosRow(
                title: 'Import history',
                subtitle: 'Paste a saved JSON export',
                showChevron: true,
                onTap: () => _run(widget.onManageData,
                    'Data management is not available in this build'),
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Retention',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Keep health data for',
                      style: IosType.body
                          .copyWith(color: IosColor.label(context))),
                  const SizedBox(height: IosSpace.xs),
                  _PillSelector(
                    labels: _retentionOptions,
                    selected: _retention,
                    onChanged: (v) async {
                      setState(() => _retention = v);
                      widget.store.setRetentionDays(<int>[0, 365, 90][v]);
                      final removed = await widget.store
                          .pruneHealthData(<int>[0, 365, 90][v]);
                      if (removed > 0) {
                        widget.store
                            .showMessage('Removed $removed old records');
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Integrations',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.heart_circle,
                iconColor: CupertinoColors.black,
                title: 'Health Connect',
                subtitle: 'Write steps, heart rate and sleep (opt-in)',
                value: _hcStatus,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: IosSpace.md, vertical: IosSpace.xs),
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minSize: 0,
                  onPressed: _exportToHealthConnect,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                        _hcBusy ? 'Exporting…' : 'Export to Health Connect',
                        style: IosType.body
                            .copyWith(color: IosColor.label(context))),
                  ),
                ),
              ),
              IosRow(
                icon: CupertinoIcons.arrow_up_arrow_down_circle,
                iconColor: CupertinoColors.black,
                title: 'Strava',
                subtitle: 'Upload GPS activities',
                value: 'Not connected',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: IosSpace.md, vertical: IosSpace.xs),
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minSize: 0,
                  onPressed: () => widget.store.showMessage(
                      'Strava sign-in is not configured in this build'),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Connect Strava',
                        style: IosType.body
                            .copyWith(color: IosColor.label(context))),
                  ),
                ),
              ),
              IosRow(
                icon: CupertinoIcons.keyboard,
                title: 'Gemini API key',
                subtitle: 'Optional health-report analysis',
                value: widget.store.hasApiKey ? 'Stored' : 'Not set',
                showChevron: true,
                onTap: _showApiKeyDialog,
                isLast: true,
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Sync always pulls everything the band reports — per-metric incremental '
            'cursors are not tracked yet, and nothing is ever queued for upload: '
            'this app does not send health data anywhere. Health Connect export is '
            'opt-in and write-only — it runs only when you tap Export. Strava is '
            'not connected in this build. Health data stays on this device by '
            'default.',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 8. AI insights — opt-in report UI behind an abstract service interface.
// ---------------------------------------------------------------------------

/// Result of an AI health analysis request. Deliberately simple so the UI
/// never needs to know which provider produced it.
class HealthAiOutcome {
  const HealthAiOutcome._({
    required this.available,
    required this.headline,
    this.detail = '',
    this.recommendations = const <String>[],
    this.generatedAt,
  });

  final bool available;
  final String headline;
  final String detail;
  final List<String> recommendations;
  final DateTime? generatedAt;

  factory HealthAiOutcome.success(HealthReport report) => HealthAiOutcome._(
        available: true,
        headline: report.quickSummary,
        detail: report.fullAnalysis,
        recommendations: report.recommendations,
        generatedAt: report.generatedAt,
      );

  factory HealthAiOutcome.unavailable(String message) => HealthAiOutcome._(
        available: false,
        headline: message,
      );
}

/// Abstract provider so the screen compiles and can be tested without a
/// network client. Switching providers never changes the UI.
abstract class HealthAiService {
  Future<HealthAiOutcome> analyze(String summary);

  /// Opt-in gate. Nothing is sent while disabled.
  void setEnabled(bool enabled) {}
}

/// Safe default used when no provider has been configured. It never calls
/// out to the network and always reports an honest unavailable state.
class StubHealthAiService implements HealthAiService {
  const StubHealthAiService();

  @override
  void setEnabled(bool enabled) {}

  @override
  Future<HealthAiOutcome> analyze(String summary) async {
    return HealthAiOutcome.unavailable(
        'AI analysis is not configured in this build.');
  }
}

/// Adapter over the real [GeminiHealthAi] client in `lib/ai.dart`.
class GeminiHealthAiService implements HealthAiService {
  GeminiHealthAiService({AiConfig? config})
      : _ai = GeminiHealthAi(config: config ?? AiConfig());

  final GeminiHealthAi _ai;

  @override
  void setEnabled(bool enabled) =>
      enabled ? _ai.config.enable() : _ai.config.disable();

  @override
  Future<HealthAiOutcome> analyze(String summary) async {
    final result = await _ai.analyzeSafe(summary);
    return switch (result) {
      AiSuccess(:final report) => HealthAiOutcome.success(report),
      AiUnavailable(:final message) => HealthAiOutcome.unavailable(message),
    };
  }
}

class AiInsightsScreen extends StatefulWidget {
  const AiInsightsScreen({
    super.key,
    required this.store,
    HealthAiService? service,
    this.reportStore,
  }) : service = service ?? const StubHealthAiService();

  final AppStore store;
  final HealthAiService service;
  final AiReportStore? reportStore;

  @override
  State<AiInsightsScreen> createState() => _AiInsightsScreenState();
}

class _AiInsightsScreenState extends State<AiInsightsScreen> {
  late bool _optedIn;
  bool _loading = false;
  HealthAiOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    // Single persisted consent flag; never a private, in-memory copy.
    _optedIn = widget.store.aiOptedIn;
  }

  String _summary() {
    // Use the real 7-day-detail + older-rollup builder instead of an ad-hoc
    // summary, so the AI sees the same data the export does. The opt-in gate
    // is tied to the single consent flag; nothing is built while opted out.
    return AiSummaryBuilder(enabled: _optedIn).buildPrompt(widget.store.vitals);
  }

  Future<void> _generate() async {
    if (_loading) return;
    // Never send anything unless the user has explicitly opted in this session.
    if (!_optedIn) return;
    widget.store.tap();
    setState(() {
      _loading = true;
      _outcome = null;
    });
    try {
      final outcome = await widget.service.analyze(_summary());
      if (outcome case HealthAiOutcome(available: true)) {
        // The report becomes part of durable history, not a one-off dialog.
        await widget.reportStore?.save(HealthReport(
          quickSummary: outcome.headline,
          fullAnalysis: outcome.detail,
          recommendations: outcome.recommendations,
          generatedAt: outcome.generatedAt ?? DateTime.now(),
        ));
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _outcome = outcome;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _outcome = HealthAiOutcome.unavailable(
            'AI report could not be generated: $error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'AI Insights',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Privacy first',
            children: <Widget>[
              _SwitchRow(
                title: 'Enable AI insights',
                subtitle: 'Nothing is sent until you turn this on',
                value: _optedIn,
                onChanged: (v) {
                  widget.service.setEnabled(v);
                  widget.store.setAiOptedIn(v);
                  setState(() {
                    _optedIn = v;
                    _outcome = null;
                  });
                },
              ),
              const IosRow(
                title: 'What is sent',
                subtitle: 'Only aggregated numbers — no raw sensor samples',
                value: 'Aggregated',
              ),
              const IosRow(
                title: 'Where it is processed',
                subtitle: 'A report is generated only on request',
                value: 'On request',
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: IosSpace.md, vertical: IosSpace.sm),
            child: IosButton(
              expanded: true,
              label: _loading
                  ? 'Generating…'
                  : (_optedIn ? 'Generate report' : 'Enable & generate'),
              onPressed: _loading
                  ? () {}
                  : () {
                      if (!_optedIn) {
                        widget.service.setEnabled(true);
                        widget.store.setAiOptedIn(true);
                        setState(() => _optedIn = true);
                      }
                      _generate();
                    },
            ),
          ),
        ),
        if (_loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(IosSpace.lg),
              child: Center(child: CupertinoActivityIndicator(radius: 14)),
            ),
          ),
        if (_outcome != null)
          SliverToBoxAdapter(
            child: IosSection(
              title: 'Report',
              child: Padding(
                padding: const EdgeInsets.all(IosSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      _outcome!.headline,
                      style: IosType.title3.copyWith(
                          color: _outcome!.available
                              ? IosColor.label(context)
                              : IosColor.secondary(context)),
                    ),
                    if (_outcome!.available) ...<Widget>[
                      const SizedBox(height: IosSpace.sm),
                      Text(_outcome!.detail,
                          style: IosType.subhead.copyWith(
                              color: IosColor.secondary(context), height: 1.4)),
                      if (_outcome!.recommendations.isNotEmpty) ...<Widget>[
                        const SizedBox(height: IosSpace.lg),
                        Text('Suggestions',
                            style: IosType.headline
                                .copyWith(color: IosColor.label(context))),
                        const SizedBox(height: IosSpace.xs),
                        ..._outcome!.recommendations.asMap().entries.map(
                              (entry) => IosRow(
                                title: '${entry.key + 1}. ${entry.value}',
                                isLast: entry.key ==
                                    _outcome!.recommendations.length - 1,
                              ),
                            ),
                      ],
                      if (_outcome!.generatedAt != null)
                        Padding(
                          padding: const EdgeInsets.only(top: IosSpace.sm),
                          child: Text(
                              'Generated ${_relativeSync(_outcome!.generatedAt)}',
                              style: IosType.caption
                                  .copyWith(color: IosColor.tertiary(context))),
                        ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: IosSpace.xs),
                        child: Text(
                          'No report was generated. Turn on insights and '
                          'configure a provider to enable analysis.',
                          style: IosType.subhead
                              .copyWith(color: IosColor.tertiary(context)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'AI output is general wellbeing information, not a diagnosis or '
            'medical advice. It never replaces a qualified professional.',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 9. Activity rings — Apple-style move / exercise / stand with CustomPainter.
// ---------------------------------------------------------------------------

class ActivityRingsScreen extends StatelessWidget {
  const ActivityRingsScreen({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final v = store.vitals;
    final today = v.days.isEmpty ? null : v.days.last;
    final steps = v.steps > 0 ? v.steps : (today?.steps ?? 0);
    final active = today?.activeMinutes ?? 0;
    final moveGoal = store.stepGoal;
    const exerciseGoal = 30;

    final moveProgress =
        (steps > 0 && moveGoal > 0) ? (steps / moveGoal).clamp(0.0, 1.0) : 0.0;
    final exerciseProgress =
        active > 0 ? (active / exerciseGoal).clamp(0.0, 1.0) : 0.0;

    return IosPage(
      title: 'Activity',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.md),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    width: 220,
                    height: 220,
                    child: CustomPaint(
                      painter: _ActivityRingsPainter(
                        move: moveProgress,
                        exercise: exerciseProgress,
                        stand: 0,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(_num(steps),
                                style: IosType.metricSmall
                                    .copyWith(color: IosColor.label(context))),
                            Text('steps today',
                                style: IosType.caption.copyWith(
                                    color: IosColor.secondary(context))),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: IosSpace.sm),
                  Text('Today’s rings',
                      style: IosType.headline
                          .copyWith(color: IosColor.label(context))),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Rings',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.circle,
                iconColor: IosColor.red,
                title: 'Move',
                subtitle: 'Steps against your daily goal',
                value: '${_num(steps)} / $moveGoal',
              ),
              IosRow(
                icon: CupertinoIcons.circle,
                iconColor: IosColor.green,
                title: 'Exercise',
                subtitle: 'Active minutes against a 30-minute target',
                value: active > 0 ? '$active / $exerciseGoal min' : kNoData,
              ),
              IosRow(
                icon: CupertinoIcons.circle,
                iconColor: IosColor.blue,
                title: 'Stand',
                subtitle: 'Hours not reported by this band',
                value: kNoData,
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'This week',
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: MetricCard(
                      icon: CupertinoIcons.speedometer,
                      label: 'Steps today',
                      value: _num(steps),
                      unit: 'of $moveGoal goal',
                      color: IosColor.red,
                      spark: v.days.map((d) => d.steps.toDouble()).toList(),
                    ),
                  ),
                  const SizedBox(width: IosSpace.sm),
                  Expanded(
                    child: MetricCard(
                      icon: CupertinoIcons.clock,
                      label: 'Active minutes',
                      value: active > 0 ? '$active' : kNoData,
                      unit: 'today',
                      color: IosColor.green,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (v.days.length >= 2)
          SliverToBoxAdapter(
            child: IosSection(
              title: 'Step trend',
              child: Padding(
                padding: const EdgeInsets.all(IosSpace.md),
                child: TrendChart(
                  values: v.days.map((d) => d.steps.toDouble()).toList(),
                  color: IosColor.red,
                  height: 130,
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Move shows steps, Exercise shows active minutes, and Stand stays '
            'blank because this band does not report stand hours. Calories '
            'are not invented.',
          ),
        ),
      ],
    );
  }
}

class _ActivityRingsPainter extends CustomPainter {
  _ActivityRingsPainter({
    required this.move,
    required this.exercise,
    required this.stand,
  });

  final double move;
  final double exercise;
  final double stand;

  static const List<Color> _colors = <Color>[
    IosColor.red,
    IosColor.green,
    IosColor.blue,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = math.min(size.width, size.height) / 2 - 6;
    final values = <double>[move, exercise, stand];
    for (var i = 0; i < 3; i++) {
      final radius = outer - i * 20;
      if (radius <= 8) continue;
      final rect = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..color = IosColor.gray.withOpacity(0.14),
      );
      final fraction = values[i].clamp(0.0, 1.0);
      if (fraction <= 0) continue;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * fraction,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round
          ..color = _colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ActivityRingsPainter old) =>
      old.move != move || old.exercise != exercise || old.stand != stand;
}

// ---------------------------------------------------------------------------
// 10. Onboarding permissions — extra explainer rows.
// ---------------------------------------------------------------------------

class _PermissionExplainer {
  const _PermissionExplainer(
    this.icon,
    this.title,
    this.body,
    this.required,
  );

  final IconData icon;
  final String title;
  final String body;
  final bool required;
}

class OnboardingPermissionsScreen extends StatelessWidget {
  const OnboardingPermissionsScreen({
    super.key,
    required this.store,
    this.onContinue,
  });

  final AppStore store;
  final VoidCallback? onContinue;

  static const List<_PermissionExplainer> _rows = <_PermissionExplainer>[
    _PermissionExplainer(
      CupertinoIcons.bluetooth,
      'Bluetooth',
      'Required to find, connect and sync with your band.',
      true,
    ),
    _PermissionExplainer(
      CupertinoIcons.bell,
      'Notifications',
      'Optional. Lets chosen app alerts buzz on the band. '
          'Notification text stays on this phone.',
      false,
    ),
    _PermissionExplainer(
      CupertinoIcons.phone,
      'Calls',
      'Optional. Shows incoming calls on the band. '
          'Call audio and history are not uploaded.',
      false,
    ),
    _PermissionExplainer(
      CupertinoIcons.chat_bubble,
      'SMS',
      'Optional. Buzzes the band on incoming SMS; message text is not read. '
          'Quick reply sends an SMS you type.',
      false,
    ),
    _PermissionExplainer(
      CupertinoIcons.location,
      'Location',
      'Optional. Needed only for phone GPS runs. '
          'Bluetooth scanning also requires location on Android.',
      false,
    ),
    _PermissionExplainer(
      CupertinoIcons.person_2,
      'Contacts',
      'Not implemented in this build. No contacts are read or synced.',
      false,
    ),
    _PermissionExplainer(
      CupertinoIcons.wifi,
      'Nearby devices',
      'Not implemented in this build. No Wi-Fi recording import.',
      false,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Permissions',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'What we ask for',
            children: List<Widget>.generate(_rows.length, (i) {
              final row = _rows[i];
              return IosRow(
                icon: row.icon,
                iconColor: CupertinoColors.black,
                title: row.title,
                subtitle: row.body,
                value: row.required ? 'Required' : 'Optional',
                isLast: i == _rows.length - 1,
              );
            }),
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Denying an optional permission only disables that feature. '
            'Bluetooth is the only requirement. Nothing is shared with '
            'third parties. Android asks for each permission separately at '
            'the moment it is needed; notification access is granted in '
            'system Settings. Contacts / Wi-Fi rows are not implemented.',
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: IosSpace.md, vertical: IosSpace.sm),
            child: IosButton(
              expanded: true,
              label: 'Continue',
              onPressed: () {
                final callback = onContinue;
                if (callback != null) {
                  callback();
                } else {
                  store.finishOnboarding();
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Band notification rules — which categories may buzz the band.
// ---------------------------------------------------------------------------

/// Settings screen for band push rules. Shows the master switch, notification
/// access state, and one switch per category. Privacy stance: only the
/// category's type byte ever reaches the band — notification text, titles,
/// senders and package names never leave the phone (native `PackageTypeMapper`
/// does the lookup on-device; the band gets e.g. `whatsapp` = 0x06, nothing
/// else).
class PushRulesScreen extends StatefulWidget {
  const PushRulesScreen({
    super.key,
    this.gateway = const NativePushGateway(),
    this.onMessage,
  });

  final PushRulesGateway gateway;
  final ValueChanged<String>? onMessage;

  @override
  State<PushRulesScreen> createState() => _PushRulesScreenState();
}

class _PushRulesScreenState extends State<PushRulesScreen> {
  PushStatus _status = const PushStatus();
  final Map<int, bool> _enabled = <int, bool>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final status = await widget.gateway.status();
    final cats = await widget.gateway.categories();
    if (!mounted) return;
    setState(() {
      _status = status;
      _enabled
        ..clear()
        ..addAll(cats);
      _loading = false;
    });
  }

  bool _isOn(int type) => _enabled[type] ?? kPushDefaultEnabled.contains(type);

  Future<void> _toggleCategory(PushCategory c, bool on) async {
    setState(() => _enabled[c.type] = on);
    await widget.gateway.setCategoryEnabled(c.type, on);
    widget.onMessage?.call('${c.label} ${on ? 'on' : 'off'}');
  }

  Future<void> _toggleMaster(bool on) async {
    setState(() => _status = PushStatus(
          notificationAccess: _status.notificationAccess,
          phoneGranted: _status.phoneGranted,
          smsGranted: _status.smsGranted,
          sendSmsGranted: _status.sendSmsGranted,
          listenerConnected: _status.listenerConnected,
          enabled: on,
        ));
    if (on) {
      await widget.gateway.start();
    } else {
      await widget.gateway.stop();
    }
    widget.onMessage?.call(on ? 'Band alerts on' : 'Band alerts off');
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Band alerts',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Band alerts',
            children: <Widget>[
              _SwitchRow(
                title: 'Buzz the band for alerts',
                subtitle: 'Calls, messages and app notifications',
                value: _status.enabled,
                onChanged: _toggleMaster,
              ),
              IosRow(
                icon: CupertinoIcons.bell_fill,
                title: 'Notification access',
                subtitle: _status.notificationAccess
                    ? 'Granted'
                    : 'Not granted — the listener cannot see alerts',
                value: _status.notificationAccess ? 'OK' : 'Needed',
                valueColor:
                    _status.notificationAccess ? IosColor.green : IosColor.orange,
                showChevron: true,
                isLast: true,
                onTap: () async {
                  await widget.gateway.openNotificationSettings();
                  await _load();
                },
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Categories',
            children: _loading
                ? <Widget>[
                    const Padding(
                      padding: EdgeInsets.all(IosSpace.md),
                      child: CupertinoActivityIndicator(),
                    ),
                  ]
                : <Widget>[
                    for (var i = 0; i < kPushCategories.length; i++)
                      _SwitchRow(
                        title: kPushCategories[i].label,
                        value: _isOn(kPushCategories[i].type),
                        onChanged: (v) => _toggleCategory(kPushCategories[i], v),
                        isLast: i == kPushCategories.length - 1,
                      ),
                  ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Only the category type byte is sent to the band — notification '
            'text, titles, senders and app package names never leave this '
            'phone. Rules are stored on this device only.',
          ),
        ),
      ],
    );
  }
}
