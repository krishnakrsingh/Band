import 'dart:async';

import 'package:flutter/cupertino.dart';

import 'ai.dart';
import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
import 'formatting.dart';
import 'metric_detail.dart';
import 'models.dart';
import 'push.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// Honest placeholder used everywhere a metric has not been supplied.
/// Never substitute a fabricated zero for missing data.
export 'formatting.dart' show kNoData;

// ---------------------------------------------------------------------------
// Shared small widgets
// ---------------------------------------------------------------------------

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

// ---------------------------------------------------------------------------
// 1. Metric details (HR, SpO₂, BP, stress, HRV, steps) — ONE shared
//    architecture in metric_detail.dart: MetricDefinition registry +
//    data-source functions + MetricDetailScreen. Insights explores the same
//    registry; capability gating uses the band's bitmap via store.supports.
// ---------------------------------------------------------------------------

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

  /// Sleep-goal roller: two CupertinoPicker wheels (hours, 10-min steps)
  /// in a sheet, like the alarm editor. Applies on Done only.
  void _showSleepGoalPicker(BuildContext context) {
    final store = widget.store;
    var hours = (store.sleepGoalMinutes ~/ 60).clamp(1, 24);
    var minuteIdx = ((store.sleepGoalMinutes % 60) ~/ 10).clamp(0, 5);
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          height: 300,
          color: IosColor.background(ctx),
          child: SafeArea(
            top: false,
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CupertinoButton(
                      padding:
                          const EdgeInsets.symmetric(horizontal: IosSpace.md),
                      minimumSize: const Size(44, 44),
                      onPressed: () => Navigator.pop(ctx),
                      child: Text('Cancel',
                          style: IosType.body
                              .copyWith(color: IosColor.secondary(ctx))),
                    ),
                    Expanded(
                      child: Text('Sleep goal',
                          textAlign: TextAlign.center,
                          style: IosType.headline
                              .copyWith(color: IosColor.label(ctx))),
                    ),
                    CupertinoButton(
                      padding:
                          const EdgeInsets.symmetric(horizontal: IosSpace.md),
                      minimumSize: const Size(44, 44),
                      onPressed: () {
                        store.setSleepGoalMinutes(
                            (hours * 60 + minuteIdx * 10).clamp(60, 1440));
                        Navigator.pop(ctx);
                      },
                      child: Text('Done',
                          style: IosType.headline
                              .copyWith(color: IosColor.label(ctx))),
                    ),
                  ],
                ),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: CupertinoPicker(
                          scrollController: FixedExtentScrollController(
                              initialItem: hours - 1),
                          itemExtent: 36,
                          onSelectedItemChanged: (i) =>
                              setSheet(() => hours = i + 1),
                          children: List<Widget>.generate(
                            24,
                            (h) => Center(
                              child: Text('${h + 1} h',
                                  style: IosType.body
                                      .copyWith(color: IosColor.label(ctx))),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: CupertinoPicker(
                          scrollController: FixedExtentScrollController(
                              initialItem: minuteIdx),
                          itemExtent: 36,
                          onSelectedItemChanged: (i) =>
                              setSheet(() => minuteIdx = i),
                          children: List<Widget>.generate(
                            6,
                            (m) => Center(
                              child: Text('${m * 10} min',
                                  style: IosType.body
                                      .copyWith(color: IosColor.label(ctx))),
                            ),
                          ),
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
    );
  }

  Widget _buildContent(BuildContext context) {
    final sessions = widget.store.vitals.sleep;
    final hasSession = sessions.isNotEmpty;
    final index = hasSession ? _session.clamp(0, sessions.length - 1) : 0;
    final session = hasSession ? sessions[index] : null;
    final total = session?.totalMinutes ?? 0;
    final hasAwakeSlices =
        session?.stages.any((s) => s.stage == 'awake') ?? false;
    final efficiency = hasAwakeSlices && total > 0
        ? ((session?.asleepMinutes ?? 0) / total * 100).round()
        : null;

    return IosPage(
      title: 'Sleep',
      trailing: SyncButton(
        connected: widget.store.connected,
        syncing: widget.store.syncing,
        onSync: widget.store.sync,
        onBlocked: () =>
            widget.store.showMessage('Connect the band before syncing'),
      ),
      slivers: <Widget>[
        if (sessions.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  IosSpace.md, IosSpace.xs, IosSpace.md, 0),
              child: MetricDateRow(
                color: IosColor.indigo,
                day: sessions[index].start,
                firstDay: sessions.first.start,
                lastDay: sessions.last.start,
                onChanged: (picked) {
                  var best = 0;
                  var bestDiff = 1 << 62;
                  for (var i = 0; i < sessions.length; i++) {
                    final diff =
                        sessions[i].start.difference(picked).inDays.abs();
                    if (diff < bestDiff) {
                      bestDiff = diff;
                      best = i;
                    }
                  }
                  setState(() => _session = best);
                },
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: IosSection(
            bottom: IosSpace.md,
            child: Padding(
              padding: const EdgeInsets.all(IosSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Duration left, goal ring right — the hero's right side
                  // carries the same goal the roller row below edits.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(CupertinoIcons.moon_fill,
                                    size: IosIcon.action,
                                    color: IosIcon.sleep(context)),
                                const SizedBox(width: IosSpace.xs),
                                Flexible(
                                  child: Text(
                                    session == null
                                        ? 'No sleep session recorded'
                                        : '${weekdayInitials[session.start.weekday - 1]} ${session.start.day} · '
                                            '${hm(session.start.hour, session.start.minute)} – '
                                            '${hm(session.end.hour, session.end.minute)}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: IosType.footnote.copyWith(
                                        color: IosColor.secondary(context)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: IosSpace.xs),
                            Text(
                              session == null ? kNoData : session.durationLabel,
                              style: IosType.metric
                                  .copyWith(color: IosColor.label(context)),
                            ),
                          ],
                        ),
                      ),
                      if (hasSession &&
                          widget.store.sleepGoalMinutes > 0) ...<Widget>[
                        const SizedBox(width: IosSpace.sm),
                        Column(
                          children: <Widget>[
                            BatteryRing(
                              value:
                                  (total * 100 / widget.store.sleepGoalMinutes)
                                      .round()
                                      .clamp(0, 999),
                              size: 56,
                              tint: IosColor.indigo,
                            ),
                            const SizedBox(height: 2),
                            Text('of goal',
                                style: IosType.caption.copyWith(
                                    color: IosColor.tertiary(context))),
                          ],
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: IosSpace.md),
                  // Same detailed stage graph as Today — axis labels, legend
                  // and (with real slices) a time scrubber — never the bare
                  // bar alone.
                  if (hasSession)
                    SleepStageScrubber(session: session!)
                  else
                    Text('Stage graph unavailable — no session data',
                        style: IosType.subhead
                            .copyWith(color: IosColor.tertiary(context))),
                  // Stage totals live in the single Stages section below.
                ],
              ),
            ),
          ),
        ),
        // Everything below the graph in one short stack: efficiency and
        // score rows, the goal roller row, naps (only when the band
        // recorded any), one-line footnote. Stage durations already live
        // in the legend under the graph — not repeated here.
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                IosSpace.md, IosSpace.lg, IosSpace.md, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  height: 0.5,
                  color: IosColor.separator(context).withValues(alpha: 0.35),
                ),
                IosRow(
                  title: 'Efficiency',
                  value: efficiency == null ? kNoData : '$efficiency%',
                  subtitle:
                      efficiency == null ? null : 'Time asleep ÷ time in bed',
                ),
                IosRow(
                  title: 'Sleep score',
                  value: session?.sleepScore == null
                      ? kNoData
                      : '${session!.sleepScore}',
                  subtitle: session?.sleepScore == null
                      ? 'No session to score'
                      : 'Derived in-app from real stages',
                ),
                IosRow(
                  icon: CupertinoIcons.moon_fill,
                  iconColor: IosIcon.sleep(context),
                  title: 'Sleep goal',
                  subtitle: 'Stored on this phone',
                  value: shortMinutesLabel(widget.store.sleepGoalMinutes),
                  showChevron: true,
                  isLast: widget.store.vitals.naps.isEmpty,
                  onTap: () => _showSleepGoalPicker(context),
                ),
                if (widget.store.vitals.naps.isNotEmpty) ...<Widget>[
                  const SizedBox(height: IosSpace.md),
                  Text('NAPS ON THE BAND',
                      style: IosType.footnote.copyWith(
                          color: IosColor.secondary(context),
                          letterSpacing: 0.4)),
                  const SizedBox(height: IosSpace.xs),
                  for (var i = 0; i < widget.store.vitals.naps.length; i++)
                    IosRow(
                      icon: CupertinoIcons.moon_stars_fill,
                      iconColor: IosIcon.sleep(context),
                      title: 'Nap · '
                          '${widget.store.vitals.naps[i].start.month}/'
                          '${widget.store.vitals.naps[i].start.day}',
                      subtitle:
                          '${hm(widget.store.vitals.naps[i].start.hour, widget.store.vitals.naps[i].start.minute)}–'
                          '${hm(widget.store.vitals.naps[i].end.hour, widget.store.vitals.naps[i].end.minute)}'
                          ' · recorded by your band',
                      value: shortMinutesLabel(
                          widget.store.vitals.naps[i].totalMinutes),
                      isLast: i == widget.store.vitals.naps.length - 1,
                    ),
                ],
                const SizedBox(height: IosSpace.md),
                Text(
                  'Stages are band-recorded. Score is derived in-app from real stages.',
                  style: IosType.caption
                      .copyWith(color: IosColor.tertiary(context), height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// The stage-bar painter lives in ui.dart as the shared SleepStageBarsPainter /
// SleepStageBar so the Today highlights and this screen render identically.

// ---------------------------------------------------------------------------
// Sport — unique band sport types, start/stop, band workouts.
// ---------------------------------------------------------------------------

/// Vendor sport IDs from `SportTypeCatalog`, keyed by coded id. The picker
/// shows `kSportTypes` entries with duplicate display names removed; counts
/// always come from `kSportTypeCount`, never a hardcoded number. Kept in Dart
/// so no vendor strings are needed at runtime.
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

/// Vendor sport IDs with duplicate display names removed (first ID by sorted
/// vendor id wins). The shipped picker count always comes from this list.
final List<int> kUniqueSportIds = List<int>.unmodifiable(() {
  final sorted = kSportTypes.keys.toList()..sort();
  final seen = <String>{};
  return sorted
      .where((id) => seen.add((kSportTypes[id] ?? '').toLowerCase()))
      .toList();
}());

int get kSportTypeCount => kUniqueSportIds.length;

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
    _ids = List<int>.of(kUniqueSportIds);
    _sportIndex = _ids.indexOf(4);
    if (_sportIndex < 0) _sportIndex = 0;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// True while a start/stop frame is in flight; the primary button renders
  /// disabled so a second tap can neither double-start nor double-stop.
  bool _busy = false;

  Future<void> _toggleSession() async {
    if (_busy) return;
    setState(() => _busy = true);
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
      if (mounted) {
        setState(() => _busy = false);
      } else {
        _busy = false;
      }
    }
  }

  void _showSportPicker() {
    if (_running) {
      widget.store
          .showMessage('Stop the active session before switching sport');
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
                                          color: CupertinoColors.black),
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
            children: <Widget>[
              // Choose the activity first: the start action below applies to
              // this selection.
              IosRow(
                icon: CupertinoIcons.flame_fill,
                title: 'Sport type',
                subtitle: '${_ids.length} coded types available',
                value: kSportTypes[sportId],
                showChevron: true,
                onTap: _showSportPicker,
              ),
              Padding(
                padding: const EdgeInsets.all(IosSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(durationLabel(displayed),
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
                      enabled: !_busy,
                      label: _busy
                          ? (_running ? 'Stopping…' : 'Starting…')
                          : (_running ? 'Stop session' : 'Start session'),
                      onPressed: _toggleSession,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Band',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.dot_radiowaves_left_right,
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
                iconColor: IosIcon.heart(context),
                title: 'Heart rate',
                value: numOrDash(widget.store.vitals.heartRate),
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
                IosRow(
                    title: 'Duration',
                    value: durationLabel(displayed),
                    isLast: true),
              ],
            ),
          ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Elapsed time comes from the phone clock and is real. Distance, '
            'calories, steps and route are not shown unless a real source '
            'provides them.',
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
      final dur = minutesLabel((w.durationSec / 60).round());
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

  String get time => hm(hour, minute);

  String get repeatLabel {
    if (repeat == 0) return 'Once';
    if (repeat == 0x7F) return 'Every day';
    if (repeat == 0x1F) return 'Weekdays';
    if (repeat == 0x60) return 'Weekends';
    final days = <String>[];
    for (var i = 0; i < 7; i++) {
      if (repeat & (1 << i) != 0) days.add(weekdayShortNames[i]);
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

  Future<void> _persist() => widget.store.saveAlarms(_alarms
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
            unawaited(_persist());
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
            unawaited(_persist());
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
          unawaited(_persist());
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
                      isLast: true,
                    ),
                  ]
                : List<Widget>.generate(_alarms.length, (i) {
                    final alarm = _alarms[i];
                    return IosRow(
                      icon: CupertinoIcons.alarm,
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
                  Expanded(
                    child: Text(widget.isNew ? 'New alarm' : 'Edit alarm',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.headline
                            .copyWith(color: IosColor.label(context))),
                  ),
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
              // Expanded cells: seven 44 pt targets do not fit a 320 pt
              // screen, so each day gets an equal share and the circle stays
              // centered inside the full-height tap target.
              child: Row(
                children: List<Widget>.generate(7, (i) {
                  final active = _repeat & (1 << i) != 0;
                  return Expanded(
                    child: CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 44),
                      onPressed: () => setState(() {
                        _repeat =
                            active ? _repeat & ~(1 << i) : _repeat | (1 << i);
                      }),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active
                                ? CupertinoColors.black
                                : const Color(0x00000000),
                            shape: BoxShape.circle,
                          ),
                          child: Text(weekdayInitials[i],
                              style: IosType.footnote.copyWith(
                                  color: active
                                      ? CupertinoColors.white
                                      : IosColor.label(context))),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: IosSpace.sm),
            SwitchRow(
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
                  // A deleted alarm is gone from both the phone copy and the
                  // band slot, so the irreversible action confirms first and
                  // is styled as destructive.
                  onPressed: widget.onDelete == null
                      ? null
                      : () async {
                          final delete = widget.onDelete!;
                          final ok = await showCupertinoDialog<bool>(
                            context: context,
                            builder: (ctx) => CupertinoAlertDialog(
                              title: const Text('Delete this alarm?'),
                              content: const Text(
                                  'It will be removed from this phone and cleared on the band.'),
                              actions: <Widget>[
                                CupertinoDialogAction(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                CupertinoDialogAction(
                                  isDestructiveAction: true,
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) delete();
                        },
                  child: Text('Delete alarm',
                      style: IosType.body.copyWith(color: IosColor.red)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Data — export / import, sync status, retention.
// ---------------------------------------------------------------------------

class DataScreen extends StatefulWidget {
  const DataScreen({
    super.key,
    required this.store,
    this.exporter = const HealthExporter(),
    this.importer = const HealthImporter(),
    this.onImported,
    this.onExport,
  });

  final AppStore store;
  final HealthExporter exporter;
  final HealthImporter importer;
  final ValueChanged<Vitals>? onImported;
  final Future<void> Function(String filename, String content)? onExport;

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  static const List<int> retentionDaysOptions = <int>[0, 365, 90];

  static int _retentionDaysToIndex(int days) =>
      retentionDaysOptions.contains(days)
          ? retentionDaysOptions.indexOf(days)
          : 0;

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
    final handler = widget.onExport;
    // The clipboard copy is the whole action; there is no file and no share
    // sheet, so exactly one confirmation is shown and nothing is claimed
    // when the host is not wired.
    if (handler == null) {
      _say('Export is not available in this build');
      return;
    }
    try {
      await handler(filename, content);
      _say('Copied $filename to the clipboard (${content.length} characters)');
    } catch (error) {
      _say('Could not copy the export: $error');
    }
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
      title: 'Data management',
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
                      Flexible(
                        child: Text(
                          store.connecting
                              ? 'Connecting…'
                              : connected
                                  ? 'Connected'
                                  : 'Not connected',
                          maxLines: 2,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.subhead.copyWith(
                              color: connected
                                  ? IosColor.green
                                  : IosColor.secondary(context)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: IosSpace.sm),
                  Text(
                    vitals.lastSyncAt == null
                        ? 'Never synced yet'
                        : 'Last synced ${relativeAgo(vitals.lastSyncAt)}',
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
              SwitchRow(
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
                    PillSelector(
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
                subtitle:
                    'Full export with schema version and UTC timestamps · copied to the clipboard',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.sm),
                child: IosButton(
                  expanded: true,
                  secondary: true,
                  label: 'Copy JSON',
                  onPressed: () => _export('json'),
                ),
              ),
              IosRow(
                title: 'CSV',
                subtitle:
                    'Steps, HR history and sleep as plain rows · copied to the clipboard',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    IosSpace.md, IosSpace.xs, IosSpace.md, IosSpace.sm),
                child: IosButton(
                  expanded: true,
                  secondary: true,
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
                  secondary: true,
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
                  PillSelector(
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
              SwitchRow(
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                IosButton(
                  expanded: true,
                  enabled: !_loading,
                  label: _loading
                      ? 'Generating…'
                      : (_optedIn ? 'Generate report' : 'Turn on insights'),
                  onPressed: _optedIn
                      ? _generate
                      : () {
                          // Consent is explicit: turning it on does not also
                          // send data; the user presses generate separately.
                          widget.service.setEnabled(true);
                          widget.store.setAiOptedIn(true);
                          setState(() => _optedIn = true);
                        },
                ),
                if (_optedIn && !_loading)
                  Padding(
                    padding: const EdgeInsets.only(top: IosSpace.xs),
                    child: Text(
                      'Generate sends aggregated health numbers to Gemini. '
                      'Nothing is sent automatically.',
                      textAlign: TextAlign.center,
                      style: IosType.caption
                          .copyWith(color: IosColor.tertiary(context)),
                    ),
                  ),
              ],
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
                              'Generated ${relativeAgo(_outcome!.generatedAt)}',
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
                          secondary: true,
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

/// The static "what we ask for" explainer list. Shared by onboarding and the
/// one canonical Permissions & Alerts screen — one description, one place.
class PermissionExplainers extends StatelessWidget {
  const PermissionExplainers({super.key});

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
      'Optional. Buzzes the band on incoming SMS; message text is not read.',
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
    return IosSection(
      title: 'What we ask for',
      children: List<Widget>.generate(_rows.length, (i) {
        final row = _rows[i];
        return IosRow(
          icon: row.icon,
          title: row.title,
          subtitle: row.body,
          value: row.required ? 'Required' : 'Optional',
          isLast: i == _rows.length - 1,
        );
      }),
    );
  }
}

/// Explicit-tap grant buttons. Shared by onboarding and the canonical
/// Permissions & Alerts screen; Android system permissions and system-settings
/// pages are only ever opened from these taps, never requested silently.
class PermissionGrantButtons extends StatelessWidget {
  const PermissionGrantButtons({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: IosSpace.md, vertical: IosSpace.xs),
      child: Column(
        children: <Widget>[
          IosButton(
            expanded: true,
            secondary: true,
            label: 'Grant Bluetooth access',
            onPressed: () {
              if (!store.connected) unawaited(store.connect());
            },
          ),
          const SizedBox(height: IosSpace.sm),
          IosButton(
            expanded: true,
            secondary: true,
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
            secondary: true,
            label: 'Open notification access',
            onPressed: () async {
              final ok = await PushApi.openNotificationSettings();
              if (!ok) {
                store
                    .showMessage('Could not open notification access settings');
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Onboarding's inline permission panel: the shared explainers + grant
/// buttons + the honest footnote. No pushed permissions page exists anymore.
class PermissionActions extends StatelessWidget {
  const PermissionActions({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PermissionExplainers(),
        PermissionGrantButtons(store: store),
        const _Footnote(
          'Denying an optional permission only disables that feature. '
          'Bluetooth is required. Nothing is shared with third parties. '
          'Optional calls, SMS, notification and location access can be '
          'changed later in Android Settings.',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The one canonical Permissions & Alerts destination.
// ---------------------------------------------------------------------------

/// Single Permissions & Alerts screen. Sections:
/// 1. Device permissions — what we ask for + explicit grant buttons.
/// 2. Phone notifications — band-alert master switch, notification access,
///    per-category buzz rules.
/// 3. Calls & SMS — live grant status (no duplicate grant button here).
/// 4. Advanced Android access — system-settings pages for access the app
///    cannot request itself.
///
/// Privacy stance: only the category's type byte ever reaches the band —
/// notification text, titles, senders and package names never leave the phone
/// (native `PackageTypeMapper` does the lookup on-device; the band gets e.g.
/// `whatsapp` = 0x06, nothing else). Rules are stored on this device only.
/// Runtime permissions (Bluetooth, calls, SMS) are distinct from system
/// settings access (notification listener, app settings page) and are never
/// confused: buttons request the former, rows open the latter.
class PermissionsAlertsScreen extends StatefulWidget {
  const PermissionsAlertsScreen({
    super.key,
    required this.store,
    this.gateway = const NativePushGateway(),
    this.onMessage,
  });

  final AppStore store;
  final PushRulesGateway gateway;
  final ValueChanged<String>? onMessage;

  @override
  State<PermissionsAlertsScreen> createState() =>
      _PermissionsAlertsScreenState();
}

class _PermissionsAlertsScreenState extends State<PermissionsAlertsScreen>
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
    final store = widget.store;
    return IosPage(
      title: 'Alerts & permissions',
      slivers: <Widget>[
        // 1. Device permissions.
        const SliverToBoxAdapter(child: PermissionExplainers()),
        SliverToBoxAdapter(child: PermissionGrantButtons(store: store)),
        // 2. Phone notifications: band alerts.
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Phone notifications',
            children: <Widget>[
              SwitchRow(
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
                      SwitchRow(
                        title: kPushCategories[i].label,
                        value: _isOn(kPushCategories[i].type),
                        onChanged: (v) =>
                            _toggleCategory(kPushCategories[i], v),
                        isLast: i == kPushCategories.length - 1,
                      ),
                  ],
          ),
        ),
        // 3. Calls & SMS — live status; the grant button lives in section 1.
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Calls & SMS',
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
                    ? 'Granted — incoming SMS can buzz the band'
                    : 'Not granted — SMS alerts cannot reach the band',
                value: _status.smsGranted ? 'OK' : 'Needed',
                valueColor:
                    _status.smsGranted ? IosColor.green : IosColor.orange,
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: CallControlSection(
            api: store.callControl,
            onMessage: widget.onMessage ?? store.showMessage,
          ),
        ),
        // 4. Privacy: what leaves the phone and what never does.
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Privacy',
            children: <Widget>[
              const IosRow(
                icon: CupertinoIcons.lock_fill,
                title: 'Notification content',
                subtitle:
                    'Text, titles, senders and app package names never leave this phone — only the category type byte is sent to the band.',
                value: 'On device',
              ),
              const IosRow(
                icon: CupertinoIcons.sparkles,
                title: 'AI insights',
                subtitle:
                    'Opt-in only. Aggregated health numbers may go to Gemini on request; notification text is never included.',
                value: 'Opt-in',
              ),
              const IosRow(
                title: 'Stored rules',
                subtitle: 'Buzz rules are stored on this device only.',
                value: 'Local',
                isLast: true,
              ),
            ],
          ),
        ),
        // 5. Advanced Android access the app cannot grant itself.
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Advanced Android access',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.gear,
                title: 'App settings page',
                subtitle:
                    'Where call-answer permission and notification access are managed',
                showChevron: true,
                isLast: true,
                onTap: () async {
                  final ok = await widget.gateway.openAppSettings();
                  if (!ok) {
                    widget.onMessage?.call('Could not open app settings');
                  }
                  await _load();
                },
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(
          child: _Footnote(
            'Runtime permissions (Bluetooth, calls, SMS) are requested only '
            'from the buttons above. Notification access and the app settings '
            'page are Android system settings, opened on demand — they are not '
            'the same thing and are never requested silently.',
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
