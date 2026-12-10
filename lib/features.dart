import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'ai.dart';
import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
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
                    color: IosColor.separator(context).withValues(alpha: 0.35),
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
            activeTrackColor: IosColor.blue,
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
            activeColor: IosColor.blue,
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
              minimumSize: const Size(44, 44),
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
  });

  final AppStore store;
  final int initialIndex;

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
  ];

  /// Capability string for each spec, in order. Heart rate is verified on this
  /// band and always available; the others need the band's capability bitmap.
  static const List<String> _specActions = <String>[
    'hr',
    'spo2',
    'blood pressure',
    'stress',
    'hrv',
  ];

  bool _isSupported(int index) => widget.store.supports(_specActions[index]);

  /// Original spec indices the band reports support for. Unknown metrics are
  /// hidden rather than shown with a permanent "no data".
  List<int> get _visible => <int>[
        for (var i = 0; i < _specs.length; i++)
          if (_isSupported(i)) i,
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
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
    final v = widget.store.vitals;
    final visible = _visible;
    if (!visible.contains(_selected)) _selected = visible.first;
    final hidden = <String>[
      for (var i = 0; i < _specs.length; i++)
        if (!visible.contains(i)) _specs[i].label,
    ];
    final spec = _specs[_selected];
    final series = _series(_selected, v);
    final hasChart = series.length >= 2;
    final isReferenceOnly = _selected == 2;
    // The spot value may be history-derived. Label it honestly whenever the
    // optical sensor has not locked a live HR reading.
    final hrIsFallback = _selected == 0 &&
        widget.store.liveHrPhase != LiveHrPhase.locked &&
        _value(0, v) != kNoData;
    final hrTimes = _selected == 0
        ? v.hrTimeline.map((e) => e.time).toList(growable: false)
        : null;

    return IosPage(
      title: 'Vitals',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(44, 44),
        onPressed: widget.store.connected
            ? widget.store.sync
            : () => widget.store.showMessage('Connect the band before syncing'),
        child: Text(widget.store.syncing ? 'Syncing' : 'Sync',
            style: IosType.body.copyWith(
              color: widget.store.connected
                  ? IosColor.label(context)
                  : IosColor.secondary(context),
            )),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
            child: _PillSelector(
              labels: visible.map((i) => _specs[i].label).toList(),
              selected: visible.indexOf(_selected),
              onChanged: (pos) => setState(() => _selected = visible[pos]),
            ),
          ),
        ),
        if (hidden.isNotEmpty)
          SliverToBoxAdapter(
            child: _Footnote(
              'Hidden until the band reports support: ${hidden.join(', ')}. '
              'The capability bitmap the band sends decides what is shown.',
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
                    ? 'One highest reading per hour from your band'
                    : null,
              ),
              if (_selected == 0)
                IosRow(
                  title: 'Live HR',
                  value: widget.store.liveHrStatus,
                  subtitle: hrIsFallback
                      ? 'bpm above is the latest stored value, not a live reading'
                      : 'From realtime readings from your band',
                ),
              if (_selected == 4 && v.latestRriMs != null)
                IosRow(
                  title: 'Latest RRI (raw interval)',
                  value: '${v.latestRriMs} ms',
                  subtitle: 'Raw beat-to-beat interval, not an HRV score',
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
              'The SpO₂ trend shows one maximum per hour from your band. '
              'The value above is a spot result when one was measured; '
              'missing hours are left blank, not interpolated.',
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
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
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
        minimumSize: const Size(44, 44),
        onPressed: widget.store.connected
            ? widget.store.sync
            : () => widget.store.showMessage('Connect the band before syncing'),
        child: Text(widget.store.syncing ? 'Syncing' : 'Sync',
            style: IosType.body.copyWith(
              color: widget.store.connected
                  ? IosColor.label(context)
                  : IosColor.secondary(context),
            )),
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
                    'Stored on this phone; not synced to the band',
                onChanged: (v) => widget.store.setSleepGoalMinutes(v.round()),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: IosSpace.md, vertical: IosSpace.xs),
            child: IosButton(
              expanded: true,
              label: 'Check extra sleep details',
              onPressed: widget.store.connected
                  ? () async {
                      await widget.store.readSleepDetails();
                      if (!mounted) return;
                      widget.store.showMessage(
                          widget.store.vitals.cmd13Sleep.isEmpty
                              ? 'No extra sleep details received'
                              : 'Extra sleep details received');
                    }
                  : () => widget.store
                      .showMessage('Connect the band before pulling sleep'),
            ),
          ),
        ),
        if (widget.store.vitals.cmd13Sleep.isNotEmpty)
          SliverToBoxAdapter(
            child: IosSection(
              title: 'Extra sleep details (unverified)',
              children: <Widget>[
                for (var i = 0; i < widget.store.vitals.cmd13Sleep.length; i++)
                  IosRow(
                    title: '${widget.store.vitals.cmd13Sleep[i].start.month}/'
                        '${widget.store.vitals.cmd13Sleep[i].start.day}',
                    subtitle: 'Separate from band-recorded sleep; unverified',
                    value: _minutesLabel(
                        widget.store.vitals.cmd13Sleep[i].totalMinutes),
                    isLast: i == widget.store.vitals.cmd13Sleep.length - 1,
                  ),
              ],
            ),
          ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Stage bars are the band\'s recorded sequence. Awake minutes are '
            'shown when the firmware reports them. Sleep score is worked out '
            'by the app from real stages, not reported by the band. Nothing '
            'is invented.',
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
  const SportScreen({super.key, required this.store});

  final AppStore store;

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
    final sorted = kSportTypes.keys.toList()..sort();
    final seen = <String>{};
    _ids = sorted
        .where((id) => seen.add((kSportTypes[id] ?? '').toLowerCase()))
        .toList();
    _sportIndex = _ids.indexOf(4);
    if (_sportIndex < 0) _sportIndex = 0;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  bool _toggling = false;

  Future<void> _toggleSession() async {
    if (_toggling) return;
    _toggling = true;
    try {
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
          final ok =
              await widget.store.sendRaw(DeviceControl().stopSport(sportId));
          if (mounted) {
            setState(() {
              _bandSent = false;
              _bandError = ok ? null : 'Band stop command was not sent';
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
      var bandOk = false;
      if (widget.store.connected) {
        bandOk =
            await widget.store.sendRaw(DeviceControl().startSport(sportId));
        bandNote = bandOk
            ? 'Band start command sent; band acknowledgement is not read'
            : 'Band start command failed to send';
      }
      if (mounted) {
        setState(() {
          _running = true;
          _elapsed = Duration.zero;
          _finishedDuration = null;
          _startedAt = DateTime.now();
          _bandSent = bandOk;
          _bandError = bandNote;
        });
      }
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        final start = _startedAt;
        if (start == null) return;
        if (!mounted) return;
        setState(() => _elapsed = DateTime.now().difference(start));
      });
    } finally {
      _toggling = false;
    }
  }

  void _showSportPicker() {
    if (_running) {
      widget.store.showMessage('Stop the active session before switching sport');
      return;
    }
    final query = TextEditingController();
    var filtered = List<int>.of(_ids);
    unawaited(showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setSheet) {
          void choose(int id) {
            final pos = _ids.indexOf(id);
            if (pos >= 0) setState(() => _sportIndex = pos);
            Navigator.pop(ctx);
          }

          return Container(
            height: 440,
            color: IosColor.background(ctx),
            child: Column(
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    CupertinoButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text('Done',
                          style: IosType.body
                              .copyWith(color: IosColor.label(ctx))),
                    ),
                    Text('Sport type (${_ids.length})',
                        style: IosType.headline
                            .copyWith(color: IosColor.label(ctx))),
                    const SizedBox(width: 64),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: IosSpace.md, vertical: IosSpace.xs),
                  child: CupertinoSearchTextField(
                    controller: query,
                    placeholder: 'Search sports',
                    onChanged: (text) {
                      final q = text.trim().toLowerCase();
                      setSheet(() {
                        filtered = q.isEmpty
                            ? List<int>.of(_ids)
                            : _ids
                                .where((id) => (kSportTypes[id] ?? '')
                                    .toLowerCase()
                                    .contains(q))
                                .toList();
                      });
                    },
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text('No sport types match',
                              style: IosType.subhead
                                  .copyWith(color: IosColor.secondary(ctx))))
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (BuildContext ctx, int i) {
                            final id = filtered[i];
                            final name = kSportTypes[id] ?? 'Sport $id';
                            final activePos = _ids.indexOf(id);
                            final active = activePos == _sportIndex;
                            return CupertinoButton(
                              padding: EdgeInsets.zero,
                              onPressed: () => choose(id),
                              child: Container(
                                constraints:
                                    const BoxConstraints(minHeight: 44),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: IosSpace.md, vertical: 8),
                                alignment: Alignment.centerLeft,
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: IosColor.separator(ctx)
                                          .withValues(alpha: 0.35),
                                      width: 0.5,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(name,
                                          style: IosType.body.copyWith(
                                              color: IosColor.label(ctx))),
                                    ),
                                    if (active)
                                      const Icon(CupertinoIcons.check_mark,
                                          size: 18,
                                          color: CupertinoColors.activeBlue),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(query.dispose));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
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
                tileColor: IosColor.orange,
                title: 'Sport type',
                subtitle: '${_ids.length} coded types available',
                value: kSportTypes[sportId],
                showChevron: true,
                onTap: _showSportPicker,
              ),
              IosRow(
                icon: CupertinoIcons.dot_radiowaves_left_right,
                tileColor: IosColor.blue,
                title: 'Band session',
                subtitle: _bandError ??
                    (_bandSent
                        ? 'Start sent to band; acknowledgement not read'
                        : widget.store.connected
                            ? 'Starts with the session when connected'
                            : 'Band not connected — phone stopwatch only'),
                value: _bandSent ? 'Sent' : 'Idle',
              ),
              IosRow(
                icon: CupertinoIcons.heart_fill,
                tileColor: IosColor.red,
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
        if (hasSummary)
          SliverToBoxAdapter(
            child: IosSection(
              title: 'Summary',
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
        tileColor: IosColor.green,
        title: workouts.isEmpty
            ? 'No workouts on the band'
            : '${workouts.length} workout${workouts.length == 1 ? '' : 's'} on the band',
        subtitle: workouts.isEmpty
            ? 'Pulled during sync. Empty means the band sent none (or does '
                'not support it — not verified on hardware).'
            : 'Recorded on your band',
        value: workouts.isEmpty ? '—' : '${workouts.length}',
      ),
    ];
    // Most recent first (band summary order preserved, reversed for display).
    for (var i = workouts.length - 1; i >= 0 && i >= workouts.length - 8; i--) {
      final w = workouts[i];
      final name = kSportTypes[w.sportType] ?? 'Sport ${w.sportType}';
      final dur = _minutesLabel((w.durationSec / 60).round());
      final dist = w.distanceM > 0
          ? '${(w.distanceM / 1000).toStringAsFixed(2)} km'
          : kNoData;
      final kcal = w.calories > 0 ? '${w.calories} kcal' : kNoData;
      final hr = w.rateAvg > 0
          ? 'avg ${w.rateAvg} bpm'
          : (w.hrSeries.isNotEmpty
              ? 'hr series ${w.hrSeries.length}'
              : kNoData);
      children.add(IosRow(
        title: '$name · ${_when(w.startTime)}',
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

  /// Returns true only when the phone's GATT stack accepted the write.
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
    var saving = false;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => _AlarmEditor(
        alarm: alarm,
        isNew: true,
        onSave: () async {
          if (saving) return;
          saving = true;
          try {
            final navigator = Navigator.of(ctx);
            final connected = widget.store.connected;
            final sent = connected ? await _push(alarm) : false;
            if (!mounted) return;
            setState(() {
              _alarms.add(alarm);
              _alarms.sort((a, b) => a.slot.compareTo(b.slot));
            });
            _persist();
            if (navigator.canPop()) navigator.pop();
            widget.store.showMessage(!connected
                ? 'Saved on this phone — connect the band to write it'
                : sent
                    ? 'Alarm sent to the band'
                    : 'Alarm write failed — see Last error');
          } finally {
            saving = false;
          }
        },
        onCancel: () => Navigator.pop(ctx),
      ),
    );
  }

  void _editAlarm(_Alarm alarm) {
    widget.store.tap();
    var saving = false;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => _AlarmEditor(
        alarm: alarm,
        onSave: () async {
          if (saving) return;
          saving = true;
          try {
            final navigator = Navigator.of(ctx);
            final connected = widget.store.connected;
            final sent = connected ? await _push(alarm) : false;
            if (!mounted) return;
            setState(() {});
            _persist();
            if (navigator.canPop()) navigator.pop();
            widget.store.showMessage(!connected
                ? 'Saved on this phone — connect the band to write it'
                : sent
                    ? 'Alarm sent to the band'
                    : 'Alarm write failed — see Last error');
          } finally {
            saving = false;
          }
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
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
    return IosPage(
      title: 'Alarms',
      trailing: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(44, 44),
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
                      tileColor: IosColor.indigo,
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
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;

  @override
  void initState() {
    super.initState();
    _hour = widget.alarm.hour;
    _minute = widget.alarm.minute;
    _repeat = widget.alarm.repeat;
    _enabled = widget.alarm.enabled;
    _hourController = FixedExtentScrollController(initialItem: _hour);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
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
                    minimumSize: const Size(44, 44),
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
                    minimumSize: const Size(44, 44),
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
                      scrollController: _hourController,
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
                      scrollController: _minuteController,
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
                    minimumSize: const Size(44, 44),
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
                  minimumSize: const Size(44, 44),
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
  String? _result;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    if (_searching) return;
    widget.store.tap();
    setState(() {
      _searching = true;
      _result = 'Sending locate signal…';
    });
    if (widget.store.connected) {
      _pulse.repeat();
      final ok = await widget.store.sendRaw(DeviceControl().findBand());
      if (!mounted) return;
      setState(() {
        _result = ok
            ? 'Locate signal sent to the band; band buzz requested'
            : 'Locate command failed — see Last error';
      });
      widget.store.showMessage(_result!);
    } else {
      if (!mounted) return;
      final phoneHaptic = widget.store.haptics && !widget.store.quietHours;
      setState(() {
        _result = phoneHaptic
            ? 'Phone haptic fired; connect the band to send a locate signal'
            : 'Connect the band; phone haptic is currently disabled';
      });
      widget.store.showMessage(_result!);
    }
    if (!mounted) return;
    setState(() => _searching = false);
    _pulse.stop();
    _pulse.reset();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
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
                    _searching
                        ? 'Sending locate signal…'
                        : (_result ?? 'Ready to locate'),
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
              label: _searching ? 'Sending…' : 'Find band',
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
                isLast: true,
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'The phone haptic is real when enabled. Band vibration is only '
            'requested when connected; no band-side acknowledgement is claimed.',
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
        ..color = IosColor.gray.withValues(alpha: 0.25),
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
          ..color = CupertinoColors.black.withValues(alpha: (1 - phase) * 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FindPulsePainter old) =>
      old.progress != progress || old.active != active;
}

// ---------------------------------------------------------------------------
// 7. Data — export / import, sync status, retention, integrations.
// ---------------------------------------------------------------------------

class DataScreen extends StatefulWidget {
  const DataScreen({
    super.key,
    required this.store,
    this.reportStore,
    this.exporter = const HealthExporter(),
    this.importer = const HealthImporter(),
    this.onImported,
    this.onExport,
    this.onApiKeyChanged,
  });

  final AppStore store;
  final AiReportStore? reportStore;
  final HealthExporter exporter;
  final HealthImporter importer;
  final ValueChanged<Vitals>? onImported;
  final Future<void> Function(String filename, String content)? onExport;
  final ValueChanged<String>? onApiKeyChanged;

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  static const List<int> retentionDaysOptions = <int>[0, 365, 90];

  static int _retentionDaysToIndex(int days) =>
      retentionDaysOptions.contains(days) ? retentionDaysOptions.indexOf(days) : 0;

  late int _retention = _retentionDaysToIndex(widget.store.retentionDays);
  String? _message;

  void _say(String message) {
    if (!mounted) return;
    setState(() => _message = message);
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
        // Importing replaces ALL currently saved health data; never silent.
        final ok = await showCupertinoDialog<bool>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Text('Replace all health data?'),
            content: Text(
              'This replaces synced health data on this phone with '
              '${vitals.days.length} days, '
              '${vitals.hrHistory.length} HR samples, '
              '${vitals.sleep.length} sleep sessions'
              '${warnings.isEmpty ? '' : ' (${warnings.length} invalid records skipped)'}. '
              'This cannot be undone.',
              style: IosType.subhead,
            ),
            actions: <Widget>[
              CupertinoDialogAction(
                child: const Text('Cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              CupertinoDialogAction(
                isDestructiveAction: true,
                child: const Text('Replace'),
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
        widget.onImported?.call(vitals);
        _say('Imported ${vitals.days.length} days, '
            '${vitals.hrHistory.length} HR samples, '
            '${vitals.sleep.length} sleep sessions'
            '${warnings.isEmpty ? '' : ' (${warnings.length} skipped)'}');
      case ImportFailure(:final message):
        _say('Import failed: $message');
    }
  }

  int get _syncIntervalIndex {
    final m = widget.store.syncIntervalMinutes;
    if (m <= 0) return 0;
    if (m <= 15) return 1;
    if (m <= 60) return 2;
    return 3;
  }

  static const List<String> _retentionOptions = <String>[
    'Forever',
    '1 year',
    '90 days'
  ];

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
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
                    onPressed: store.connected
                        ? store.sync
                        : () => store
                            .showMessage('Connect the band before syncing'),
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
                      labels: const <String>[
                        'Off',
                        '15 min',
                        '1 hour',
                        '4 hours'
                      ],
                      selected: _syncIntervalIndex,
                      onChanged: (v) => store
                          .setSyncIntervalMinutes(<int>[0, 15, 60, 240][v]),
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
                title: 'JSON',
                subtitle: 'Full export with schema version and UTC timestamps',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.sm),
                child: IosButton(
                  expanded: true,
                  label: 'Copy JSON',
                  onPressed: () => _export('json'),
                ),
              ),
              IosRow(
                title: 'CSV',
                subtitle: 'Steps, HR history and sleep as plain rows',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.sm),
                child: IosButton(
                  expanded: true,
                  label: 'Copy CSV',
                  onPressed: () => _export('csv'),
                ),
              ),
              IosRow(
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
                      final newDays = retentionDaysOptions[v];
                      final currentDays = widget.store.retentionDays;
                      final restricting = newDays > 0 &&
                          (currentDays <= 0 || newDays < currentDays);
                      if (restricting) {
                        final ok = await showCupertinoDialog<bool>(
                          context: context,
                          builder: (ctx) => CupertinoAlertDialog(
                            title: const Text('Delete older records?'),
                            content: Text(
                              'Keeping health data for '
                              '${_retentionOptions[v].toLowerCase()} will '
                              'permanently remove records older than that.',
                              style: IosType.subhead,
                            ),
                            actions: <Widget>[
                              CupertinoDialogAction(
                                child: const Text('Cancel'),
                                onPressed: () => Navigator.of(ctx).pop(false),
                              ),
                              CupertinoDialogAction(
                                isDestructiveAction: true,
                                child: const Text('Delete older'),
                                onPressed: () => Navigator.of(ctx).pop(true),
                              ),
                            ],
                          ),
                        );
                        if (ok != true || !mounted) return;
                      }
                      setState(() => _retention = v);
                      widget.store.setRetentionDays(newDays);
                      final removed =
                          await widget.store.pruneHealthData(newDays);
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
        const SliverToBoxAdapter(
          child: _Footnote(
            'Sync always pulls everything the band reports — per-metric incremental '
            'cursors are not tracked yet, and nothing is uploaded to H59 servers. '
            'Nothing leaves this phone unless you share it or explicitly opt in. '
            'AI reports send aggregated—not raw-sample—health data to Google '
            'Gemini; notification text is never included. Exports and saved AI '
            'reports stay on this device unless shared.',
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
    required this.service,
    this.reportStore,
    this.onApiKeyChanged,
  });

  final AppStore store;
  final HealthAiService service;
  final AiReportStore? reportStore;

  /// Keeps the shared transport config in sync with the stored key.
  final ValueChanged<String>? onApiKeyChanged;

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

  String _stamp(DateTime value) {
    final d = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} '
        '${two(d.hour)}:${two(d.minute)}';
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

  Future<void> _clearReports() async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Clear saved AI reports?'),
        content: const Text(
          'All saved AI report history on this phone will be deleted. '
          'This cannot be undone.',
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('Clear'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.reportStore?.clear();
    if (!mounted) return;
    widget.store.showMessage('Saved AI reports cleared');
  }

  /// Opt-in key entry. The key is never displayed after entry, logged, or
  /// sent anywhere except Gemini from the explicit AI action.
  Future<void> _showApiKeyDialog() async {
    final controller = TextEditingController();
    final String key;
    try {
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
      key = controller.text.trim();
    } finally {
      controller.dispose();
    }
    if (key.isEmpty) {
      final ok = await widget.store.setApiKey('');
      if (!mounted) return;
      widget.onApiKeyChanged?.call('');
      widget.store.showMessage(ok
          ? 'Stored API key cleared'
          : 'Cleared in session; persistence failed');
      return;
    }
    final ok = await widget.store.setApiKey(key);
    if (!mounted) return;
    widget.onApiKeyChanged?.call(key);
    widget.store.showMessage(ok
        ? 'API key stored on this device'
        : 'API key kept for this session; persistence failed');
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
      if (!mounted || !_optedIn) {
        if (mounted) setState(() => _loading = false);
        return;
      }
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
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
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
              ),
              IosRow(
                icon: CupertinoIcons.keyboard,
                title: 'Gemini API key',
                subtitle: 'Optional health-report analysis',
                value: widget.store.hasApiKey ? 'Stored' : 'Not set',
                showChevron: true,
                isLast: true,
                onTap: _showApiKeyDialog,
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
                  : (_optedIn ? 'Generate report' : 'Turn on insights'),
              onPressed: _loading
                  ? () {}
                  : _optedIn
                      ? _generate
                      : () {
                          // Consent is explicit: turning it on does not also
                          // send data; the user presses generate separately.
                          widget.service.setEnabled(true);
                          widget.store.setAiOptedIn(true);
                          setState(() => _optedIn = true);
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              'No report was generated. Check your Gemini '
                              'API key and try again.',
                              style: IosType.subhead
                                  .copyWith(color: IosColor.tertiary(context)),
                            ),
                            const SizedBox(height: IosSpace.xs),
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              onPressed: _showApiKeyDialog,
                              child: Text(
                                widget.store.hasApiKey
                                    ? 'Check your Gemini API key'
                                    : 'Add your Gemini API key',
                                style: IosType.subhead
                                    .copyWith(color: IosColor.label(context)),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (widget.reportStore != null)
          SliverToBoxAdapter(
            child: ListenableBuilder(
              listenable: widget.reportStore!,
              builder: (BuildContext context, Widget? _) {
                final history = widget.reportStore!.history;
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
      'Optional. Bluetooth scanning also requires location on Android.',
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
                tileColor: IosColor.blue,
                title: row.title,
                subtitle: row.body,
                value: row.required ? 'Required' : 'Optional',
                isLast: i == _rows.length - 1,
              );
            }),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: IosSpace.md, vertical: IosSpace.xs),
            child: Column(
              children: <Widget>[
                IosButton(
                  expanded: true,
                  label: 'Grant call & SMS access',
                  onPressed: () async {
                    final already = await PushApi.requestPhonePermissions();
                    store.showMessage(already
                        ? 'Call & SMS access already granted'
                        : 'Android is asking — choose Allow for calls and SMS');
                  },
                ),
                const SizedBox(height: IosSpace.sm),
                IosButton(
                  expanded: true,
                  label: 'Open notification access',
                  onPressed: () async {
                    final ok = await PushApi.openNotificationSettings();
                    if (!ok) {
                      store.showMessage(
                          'Could not open notification access settings');
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Denying an optional permission only disables that feature. '
            'Bluetooth is the only requirement. Nothing is shared with '
            'third parties. Use the buttons above to grant the optional '
            'calls, SMS and notification access, or change them later in '
            'Android Settings.',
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

class _PushRulesScreenState extends State<PushRulesScreen>
    with WidgetsBindingObserver {
  PushStatus _status = const PushStatus();
  final Map<int, bool> _enabled = <int, bool>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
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
                valueColor: _status.notificationAccess
                    ? IosColor.green
                    : IosColor.orange,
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
            title: 'Phone & SMS access',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.phone_fill,
                title: 'Incoming calls',
                subtitle: _status.phoneGranted
                    ? 'Granted — incoming calls can buzz the band'
                    : 'Not granted — call alerts cannot reach the band',
                value: _status.phoneGranted ? 'OK' : 'Needed',
                valueColor:
                    _status.phoneGranted ? IosColor.green : IosColor.orange,
              ),
              IosRow(
                icon: CupertinoIcons.chat_bubble_fill,
                title: 'SMS messages',
                subtitle: _status.smsGranted
                    ? (_status.sendSmsGranted
                        ? 'Granted — SMS alerts and quick reply'
                        : 'Receive granted; quick reply needs send access')
                    : 'Not granted — SMS alerts cannot reach the band',
                value: _status.smsGranted ? 'OK' : 'Needed',
                valueColor:
                    _status.smsGranted ? IosColor.green : IosColor.orange,
                isLast: true,
              ),
              Padding(
                padding: const EdgeInsets.only(top: IosSpace.xs),
                child: IosButton(
                  expanded: true,
                  label: 'Grant call & SMS access',
                  onPressed: () async {
                    final already =
                        await widget.gateway.requestPhonePermissions();
                    widget.onMessage?.call(already
                        ? 'Call & SMS access already granted'
                        : 'Android is asking — choose Allow for calls and SMS');
                    await _load();
                  },
                ),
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
                        onChanged: (v) =>
                            _toggleCategory(kPushCategories[i], v),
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
              placeholder: '{"schemaVersion": 2, ...}',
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
