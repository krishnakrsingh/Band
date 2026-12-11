import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'formatting.dart';
import 'models.dart';
import 'theme.dart';

/// White canvas with an iOS-blue accent. Structure comes from spacing and
/// typography; colour marks interactive elements and data (tiles, charts,
/// sliders, tab selection), not decoration.
class IosPage extends StatelessWidget {
  const IosPage({
    super.key,
    required this.title,
    required this.slivers,
    this.trailing,
    this.leading,
  });

  final String title;
  final List<Widget> slivers;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? const Color(0xFF000000) : CupertinoColors.white,
      child: CustomScrollView(
        slivers: <Widget>[
          CupertinoSliverNavigationBar(
            // All five tabs live in one route subtree (IndexedStack), so the
            // default nav-bar Hero tag would collide across tabs and throw
            // "multiple heroes that share the same tag" on the first push.
            // Opting out of the nav-bar hero removes the Hero entirely.
            transitionBetweenRoutes: false,
            largeTitle: Text(title,
                style: IosType.largeTitle
                    .copyWith(color: IosColor.label(context))),
            middle: Text(title,
                style:
                    IosType.headline.copyWith(color: IosColor.label(context))),
            alwaysShowMiddle: false,
            trailing: trailing,
            leading: leading,
            backgroundColor: IosColor.background(context),
            border: null,
          ),
          ...slivers,
          SliverToBoxAdapter(
            // Pushed pages have no tab bar; tabs need clearance for it.
            child: SizedBox(
              height: Navigator.canPop(context)
                  ? IosSpace.lg
                  : 62 + MediaQuery.paddingOf(context).bottom + IosSpace.lg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Borderless section: quiet header, content directly on the canvas.
class IosSection extends StatelessWidget {
  const IosSection({
    super.key,
    this.title,
    this.action,
    this.children = const <Widget>[],
    this.child,
    this.color,
    this.bottom = IosSpace.xl,
  });

  final String? title;
  final Widget? action;
  final List<Widget> children;
  final Widget? child;
  final Color? color;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(IosSpace.md, 0, IosSpace.md, bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, IosSpace.xs),
              child: Row(
                children: <Widget>[
                  // Flexible so a long section title wraps instead of
                  // overflowing at large Dynamic Type sizes; the action keeps
                  // its intrinsic width.
                  Expanded(
                    child: Text(title!.toUpperCase(),
                        style: IosType.footnote.copyWith(
                            color: IosColor.secondary(context),
                            letterSpacing: 0.4)),
                  ),
                  if (action != null) ...<Widget>[
                    const SizedBox(width: IosSpace.xs),
                    action!,
                  ],
                ],
              ),
            ),
          ...(child != null ? <Widget>[child!] : children),
        ],
      ),
    );
  }
}

/// Flat row — no card, no well, only a hairline when in a list. The glyph is
/// drawn bare and neutral by default ([IosIcon.primary]); pass [iconColor]
/// only when the icon carries real state (error, warning, success).
class IosRow extends StatelessWidget {
  const IosRow({
    super.key,
    required this.title,
    this.icon,
    this.iconColor,
    this.subtitle,
    this.value,
    this.onTap,
    this.showChevron = false,
    this.isLast = false,
    this.valueColor,
    this.destructive = false,
  });

  final String title;
  final IconData? icon;
  final Color? iconColor;
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool isLast;
  final Color? valueColor;

  /// Destructive rows (factory reset) are visually distinct from routine
  /// preferences: red title, never the same treatment as a normal setting.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.fromLTRB(0, IosSpace.xs, 0, IosSpace.xs),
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
          if (icon != null) ...<Widget>[
            Icon(icon,
                size: IosIcon.row,
                color: iconColor ?? IosIcon.primary(context)),
            const SizedBox(width: IosSpace.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title,
                    style: IosType.body.copyWith(
                        color: destructive
                            ? IosColor.red
                            : IosColor.label(context))),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(subtitle!,
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(context)),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
          ),
          if (value != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: IosSpace.xs),
                // Align (not bare Text) so the value hugs the right edge
                // like an iOS settings row instead of shrink-wrapping into
                // a floating middle column.
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    value!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: IosType.subhead.copyWith(
                        color: valueColor ?? IosColor.secondary(context)),
                  ),
                ),
              ),
            ),
          if (showChevron)
            Padding(
              padding: const EdgeInsets.only(left: IosSpace.xs),
              child: Icon(CupertinoIcons.chevron_right,
                  size: IosIcon.status, color: IosIcon.muted(context)),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: onTap,
      child: row,
    );
  }
}

/// One shared switch row. The optional glyph is neutral unless [iconColor]
/// gives it a named metric colour (heart, sleep moon, …); the switch itself
/// carries the on/off state.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.icon,
    this.iconColor,
    this.isLast = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final IconData? icon;
  final Color? iconColor;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    // MergeSemantics so a screen reader announces the switch together with
    // its title/subtitle instead of an unlabeled toggle.
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.fromLTRB(
            IosSpace.md, IosSpace.xs, IosSpace.sm, IosSpace.xs),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(
                  bottom: BorderSide(
                      color:
                          IosColor.separator(context).withValues(alpha: 0.35),
                      width: 0.5)),
        ),
        child: Row(
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon,
                  size: IosIcon.row,
                  color: iconColor ?? IosIcon.primary(context)),
              const SizedBox(width: IosSpace.sm),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(title,
                      style: IosType.body
                          .copyWith(color: IosColor.label(context))),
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
            const SizedBox(width: IosSpace.xs),
            CupertinoSwitch(
              activeTrackColor: CupertinoColors.black,
              value: value,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// One shared slider row with value label + optional subtitle + change-end.
class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.subtitle,
    this.activeColor,
  });

  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String? subtitle;

  /// Slider tint; defaults to iOS blue. Goal sliders pass their metric
  /// colour (steps blue, sleep indigo).
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    // MergeSemantics groups the label, current value and adjustable slider
    // into one announced control.
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            IosSpace.md, IosSpace.sm, IosSpace.md, IosSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                // 2:1 flex keeps long setting names readable at normal size
                // while the value still yields (ellipsis, never overflow) at
                // large Dynamic Type.
                Expanded(
                  flex: 2,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        IosType.body.copyWith(color: IosColor.label(context)),
                  ),
                ),
                const SizedBox(width: IosSpace.xs),
                Flexible(
                  child: Text(
                    valueLabel,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: IosType.headline
                        .copyWith(color: IosColor.label(context)),
                  ),
                ),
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
              activeColor: activeColor ?? CupertinoColors.black,
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ],
        ),
      ),
    );
  }
}

/// Horizontally scrollable pill selector (single choice). With [expanded]
/// the pills share the full width as an even segmented control — used for
/// short fixed sets (time ranges) so they never float in a corner with dead
/// space beside them or get clipped.
class PillSelector extends StatelessWidget {
  const PillSelector({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.expanded = false,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: IosSpace.md),
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final bool expanded;

  /// Horizontal padding of the scrollable row. Hosts that already pad to
  /// the page edge pass `EdgeInsets.only(right: IosSpace.md)` so the first
  /// pill's edge aligns with the content above instead of double-insetting.
  final EdgeInsetsGeometry contentPadding;

  Widget _pill(BuildContext context, int i, {required bool fill}) {
    final active = i == selected;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 40),
      onPressed: () => onChanged(i),
      child: Container(
        width: fill ? double.infinity : null,
        alignment: fill ? Alignment.center : null,
        padding:
            const EdgeInsets.symmetric(horizontal: IosSpace.sm, vertical: 7),
        decoration: BoxDecoration(
          // Every pill has the same shape: inactive get a quiet grey fill
          // (never naked text next to a black blob), active is black.
          color: active
              ? CupertinoColors.black
              : adaptive(
                  context, const Color(0xFFF2F2F7), const Color(0xFF1C1C1E)),
          borderRadius: BorderRadius.circular(IosRadius.pill),
        ),
        child: Text(labels[i],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosType.footnote.copyWith(
                color:
                    active ? CupertinoColors.white : IosColor.label(context))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (expanded) {
      return Row(
        children: List<Widget>.generate(labels.length, (i) {
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                  left: i == 0 ? 0 : IosSpace.xxs,
                  right: i == labels.length - 1 ? 0 : IosSpace.xxs),
              child: _pill(context, i, fill: true),
            ),
          );
        }),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: contentPadding,
      child: Row(
        children: List<Widget>.generate(
          labels.length,
          (i) => Padding(
            padding: EdgeInsets.only(
                right: i == labels.length - 1 ? 0 : IosSpace.xs),
            child: _pill(context, i, fill: false),
          ),
        ),
      ),
    );
  }
}

/// Flat metric tile — no background, no border. Colour lives in the glyph
/// and sparkline.
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.unit,
    required this.color,
    this.iconColor,
    this.spark,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? unit;

  /// Data colour: sparkline, and the glyph by default (heart red, moon
  /// indigo, steps blue). Pass [iconColor] only when the glyph needs a
  /// different live colour than the series (battery charge status).
  final Color color;
  final Color? iconColor;
  final List<double>? spark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final empty = value == '—';
    final content = Container(
      constraints: const BoxConstraints(minHeight: 128),
      decoration: BoxDecoration(
        color: adaptive(context, CupertinoColors.white, CupertinoColors.black),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // The glyph carries its metric colour (heart red, moon indigo,
          // steps blue); battery overrides via [iconColor] by charge.
          Icon(icon, size: IosIcon.action, color: iconColor ?? color),
          const SizedBox(height: IosSpace.sm),
          Text(label,
              style: IosType.footnote
                  .copyWith(color: IosColor.secondary(context))),
          const SizedBox(height: 2),
          Text(value,
              style: (empty ? IosType.title2 : IosType.metric).copyWith(
                  color: empty
                      ? IosColor.tertiary(context)
                      : IosColor.label(context))),
          if (unit != null)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(unit!,
                  style: IosType.caption
                      .copyWith(color: IosColor.secondary(context)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
          if (spark != null && spark!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: IosSpace.xs),
              child: SparkBars(values: spark!, color: color),
            ),
        ],
      ),
    );
    if (onTap == null) return SizedBox(width: double.infinity, child: content);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: onTap,
      child: SizedBox(width: double.infinity, child: content),
    );
  }
}

class SparkBars extends StatelessWidget {
  const SparkBars({super.key, required this.values, required this.color});
  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return Semantics(
        label: 'No data',
        child: const SizedBox(height: 14),
      );
    }
    final max = values.reduce(math.max);
    if (max <= 0) {
      return Semantics(
        label: 'All values are zero',
        child: const SizedBox(height: 14),
      );
    }
    return Semantics(
      label: 'Spark bar chart with ${values.length} readings; highest $max',
      child: SizedBox(
        height: 14,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Each bar is 4px wide + 3px right margin = 7px; cap/downsample
            // so long timelines (e.g. 1,440+ HR samples) never overflow.
            final maxBars = constraints.maxWidth.isFinite
                ? math.max(1, ((constraints.maxWidth + 3) / 7).floor())
                : values.length;
            final display = values.length <= maxBars
                ? values
                : <double>[
                    for (var i = 0; i < maxBars; i++)
                      values[(i * values.length) ~/ maxBars],
                  ];
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: display
                  .map((v) => Container(
                        width: 4,
                        height: math.max(3, (v / max) * 14),
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ))
                  .toList(),
            );
          },
        ),
      ),
    );
  }
}

/// One honest empty state: icon, short title, explanation and an optional
/// action. Replaces ad-hoc "No data" text so every blank section explains
/// itself the same way and never shows a fabricated placeholder.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(compact ? IosSpace.sm : IosSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon,
              size: compact ? IosIcon.action : IosIcon.empty,
              color: IosIcon.muted(context)),
          const SizedBox(height: IosSpace.xs),
          Text(title,
              textAlign: TextAlign.center,
              style: IosType.subhead.copyWith(
                  color: IosColor.secondary(context),
                  fontWeight: FontWeight.w500)),
          if (message != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(message!,
                textAlign: TextAlign.center,
                style: IosType.caption
                    .copyWith(color: IosColor.tertiary(context), height: 1.4)),
          ],
          if (action != null) ...<Widget>[
            const SizedBox(height: IosSpace.sm),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Draws the band's real stage sequence across the night: each real stage
/// slice is a coloured bar whose height encodes how awake the band reported
/// the sleeper to be. When the firmware supplied no stage slices, the slices
/// are derived from the reported deep/light/REM totals — the only data that
/// exists; no minute-by-minute detail is invented.
class SleepStageBarsPainter extends CustomPainter {
  const SleepStageBarsPainter({
    required this.stages,
    required this.total,
    this.selectedMinute,
  });

  final List<SleepStageSlice> stages;
  final int total;

  /// Minute offset into the night picked by the scrubber; a vertical marker
  /// is drawn there. Null = no marker.
  final int? selectedMinute;

  static const List<String> stageOrder = <String>[
    'deep',
    'light',
    'rem',
    'awake'
  ];

  static String stageLabel(String stage) => switch (stage) {
        'deep' => 'Deep',
        'rem' => 'REM',
        'awake' => 'Awake',
        _ => 'Light',
      };

  static Color stageColor(String stage) => switch (stage) {
        'deep' => IosColor.indigo,
        'rem' => IosColor.teal,
        'awake' => IosColor.orange,
        _ => IosColor.blue, // light / unknown reported stage
      };

  static double level(String stage) => switch (stage) {
        'deep' => 0.28,
        'light' => 0.55,
        'rem' => 0.78,
        'awake' => 1.0,
        _ => 0.55,
      };

  @override
  void paint(Canvas canvas, Size size) {
    // Clean graph: no guide lines, no text on the bars. Bars sit on one
    // shared baseline, rounded at the top only — same language as every
    // other chart in the app. Stage is read from colour + height, and the
    // legend below the graph names the colours.
    final baseline = Paint()
      ..color = CupertinoColors.systemGrey5
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      baseline,
    );
    if (total <= 0) return;
    for (final slice in stages) {
      if (slice.minutes <= 0) continue;
      final x = (slice.startMinute / total) * size.width;
      final width = math.max(1.0, (slice.minutes / total) * size.width - 1);
      final barHeight = level(slice.stage) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, size.height - barHeight, width, barHeight),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        Paint()..color = stageColor(slice.stage),
      );
    }
    final minute = selectedMinute;
    if (minute != null && total > 0) {
      final x = (minute.clamp(0, total) / total) * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = CupertinoColors.black.withValues(alpha: 0.65)
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SleepStageBarsPainter old) =>
      old.total != total ||
      old.stages != stages ||
      old.selectedMinute != selectedMinute;
}

/// Coloured legend for one night: each reported stage with its duration and
/// share of the night. Zero-minute stages are omitted, never padded out.
class SleepStageLegend extends StatelessWidget {
  const SleepStageLegend({super.key, required this.session});

  final SleepSession session;

  @override
  Widget build(BuildContext context) {
    final totals = <String, int>{
      'deep': session.deepMinutes,
      'light': session.lightMinutes,
      'rem': session.remMinutes,
      'awake': session.awakeMinutes,
    };
    final total = session.totalMinutes;
    return Wrap(
      spacing: IosSpace.sm,
      runSpacing: IosSpace.xxs,
      children: <Widget>[
        for (final stage in SleepStageBarsPainter.stageOrder)
          if ((totals[stage] ?? 0) > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: SleepStageBarsPainter.stageColor(stage),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '${SleepStageBarsPainter.stageLabel(stage)} '
                  '${shortMinutesLabel(totals[stage]!)}'
                  '${total > 0 ? ' · ${(totals[stage]! * 100 / total).round()}%' : ''}',
                  style: IosType.caption
                      .copyWith(color: IosColor.secondary(context)),
                ),
              ],
            ),
      ],
    );
  }
}

/// Interactive stage timeline for one night with real stage slices: drag
/// across the graph itself and the compact readout shows the stage the
/// band recorded there, its clock range and slice length. When the band sent
/// only stage totals there is no per-minute sequence to scrub, and the
/// widget says so instead of inventing chronology.
class SleepStageScrubber extends StatefulWidget {
  const SleepStageScrubber({super.key, required this.session});

  final SleepSession session;

  @override
  State<SleepStageScrubber> createState() => _SleepStageScrubberState();
}

class _SleepStageScrubberState extends State<SleepStageScrubber> {
  int? _minute;

  SleepStageSlice? _sliceAt(int minute) {
    for (final s in widget.session.stages) {
      if (minute >= s.startMinute && minute < s.startMinute + s.minutes) {
        return s;
      }
    }
    return widget.session.stages.isEmpty ? null : widget.session.stages.last;
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (session.stages.isEmpty || session.totalMinutes <= 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SleepStageBar(session: session, height: 170, detailed: true),
          const SizedBox(height: IosSpace.xs),
          Text(
            'Band sent stage totals only — no minute-by-minute sequence '
            'to scrub.',
            style: IosType.caption
                .copyWith(color: IosColor.tertiary(context), height: 1.4),
          ),
        ],
      );
    }
    final total = session.totalMinutes;
    final minute = (_minute ?? 0).clamp(0, total - 1);
    final slice = _sliceAt(minute);
    final sliceStart = slice == null
        ? session.start
        : session.start.add(Duration(minutes: slice.startMinute));
    final sliceEnd = slice == null
        ? session.start
        : sliceStart.add(Duration(minutes: slice.minutes));
    final stageColor =
        SleepStageBarsPainter.stageColor(slice?.stage ?? 'light');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Compact scrub readout: a small stage-colour dot, the stage name
        // in neutral semibold, then the slice's real clock range + length
        // in quiet secondary text. One line, no oversized coloured headline.
        Row(
          children: <Widget>[
            Container(
              width: 10,
              height: 10,
              decoration:
                  BoxDecoration(color: stageColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: slice == null
                          ? ''
                          : SleepStageBarsPainter.stageLabel(slice.stage),
                      style: IosType.subhead.copyWith(
                          color: IosColor.label(context),
                          fontWeight: FontWeight.w600),
                    ),
                    if (slice != null)
                      TextSpan(
                        text: '  ${hm(sliceStart.hour, sliceStart.minute)}–'
                            '${hm(sliceEnd.hour, sliceEnd.minute)}'
                            ' · ${shortMinutesLabel(slice.minutes)}',
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(context)),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: IosSpace.xs),
        // No slider bar: the stage graph itself is the scrubber — drag or
        // tap across it to walk through the night.
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            void pick(double dx) {
              if (width <= 0 || total <= 1) return;
              setState(() => _minute =
                  (dx / width * (total - 1)).round().clamp(0, total - 1));
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => pick(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
              child: SleepStageBar(
                session: session,
                height: 170,
                detailed: true,
                selectedMinute: minute,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Stage timeline for one [SleepSession]: bars only on the graph (no text
/// overlaid on them), start/end clock labels beneath, and — when [detailed]
/// — the coloured legend below. Identical on Today and the sleep page.
class SleepStageBar extends StatelessWidget {
  const SleepStageBar({
    super.key,
    required this.session,
    this.height = 180,
    this.detailed = false,
    this.selectedMinute,
  });

  final SleepSession session;
  final double height;
  final bool detailed;
  final int? selectedMinute;

  /// Real stage slices when the band sent them; otherwise the three totals
  /// laid out in order (light, deep, REM) — never fabricated per-minute data.
  static List<SleepStageSlice> slicesFor(SleepSession s) => s.stages.isNotEmpty
      ? s.stages
      : <SleepStageSlice>[
          SleepStageSlice(
              stage: 'light', startMinute: 0, minutes: s.lightMinutes),
          SleepStageSlice(
              stage: 'deep',
              startMinute: s.lightMinutes,
              minutes: s.deepMinutes),
          SleepStageSlice(
              stage: 'rem',
              startMinute: s.lightMinutes + s.deepMinutes,
              minutes: s.remMinutes),
        ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: height,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: SleepStageBarsPainter(
                stages: slicesFor(session),
                total: session.totalMinutes,
                selectedMinute: selectedMinute,
              ),
            ),
          ),
        ),
        const SizedBox(height: IosSpace.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(hm(session.start.hour, session.start.minute),
                style: IosType.caption
                    .copyWith(color: IosColor.secondary(context))),
            Text(hm(session.end.hour, session.end.minute),
                style: IosType.caption
                    .copyWith(color: IosColor.secondary(context))),
          ],
        ),
        if (detailed && session.totalMinutes > 0) ...<Widget>[
          const SizedBox(height: IosSpace.xs),
          SleepStageLegend(session: session),
        ],
      ],
    );
  }
}

/// One canonical Connect/Disconnect toggle for the Band destination.
class ConnectToggle extends StatelessWidget {
  const ConnectToggle({
    super.key,
    required this.connected,
    required this.connecting,
    required this.onToggle,
    this.expanded = false,
  });

  final bool connected;
  final bool connecting;
  final VoidCallback onToggle;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final label = connecting
        ? 'Connecting…'
        : connected
            ? 'Disconnect'
            : 'Connect band';
    if (expanded) {
      return IosButton(
          label: label,
          onPressed: onToggle,
          expanded: true,
          // A second tap while a connect is in flight cannot start another.
          enabled: !connecting);
    }
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(44, 44),
      onPressed: onToggle,
      child: Text(label,
          style: IosType.body.copyWith(color: IosColor.label(context))),
    );
  }
}

/// One shared Sync action; hosts only provide wiring, not styling/state copy.
class SyncButton extends StatelessWidget {
  const SyncButton({
    super.key,
    required this.connected,
    required this.syncing,
    required this.onSync,
    required this.onBlocked,
    this.label = 'Sync',
    this.syncingLabel = 'Syncing',
  });

  final bool connected;
  final bool syncing;
  final VoidCallback onSync;
  final VoidCallback onBlocked;
  final String label;
  final String syncingLabel;

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(44, 44),
      // A sync already in flight is not restartable from the button.
      onPressed: syncing ? null : (connected ? onSync : onBlocked),
      child: Text(syncing ? syncingLabel : label,
          style: IosType.body.copyWith(
            color: connected && !syncing
                ? IosColor.label(context)
                : IosColor.secondary(context),
          )),
    );
  }
}

/// Solid **black** primary button — the app's one button colour (pills and
/// destructive red excepted). [enabled] gives a real disabled state
/// (grey, not tappable) instead of a button that looks active but ignores taps.
class IosButton extends StatelessWidget {
  const IosButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.expanded = false,
    this.enabled = true,
    this.destructive = false,
    this.secondary = false,
  });
  final String label;
  final VoidCallback onPressed;
  final bool expanded;
  final bool enabled;

  /// Red fill for irreversible actions that still confirm in a dialog.
  final bool destructive;

  /// Neutral grey style for supporting actions. Keeps solid black for the
  /// one primary action on a screen instead of stacking equal-weight buttons.
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      // Min height + vertical padding instead of a fixed 50: the label can
      // grow to two lines at large Dynamic Type without clipping.
      constraints: BoxConstraints(
        minHeight: 50,
        minWidth: expanded ? double.infinity : 0,
      ),
      padding: const EdgeInsets.symmetric(
          horizontal: IosSpace.lg, vertical: IosSpace.sm),
      decoration: BoxDecoration(
        color: !enabled
            ? IosColor.gray.withValues(alpha: 0.4)
            : secondary
                ? IosColor.fill(context)
                : (destructive ? IosColor.red : CupertinoColors.black),
        borderRadius: BorderRadius.circular(IosRadius.control),
      ),
      alignment: Alignment.center,
      child: Text(label,
          textAlign: TextAlign.center,
          style: IosType.headline.copyWith(
              color: secondary && enabled
                  ? IosColor.label(context)
                  : CupertinoColors.white)),
    );
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: enabled ? onPressed : null,
      child: child,
    );
  }
}

/// Discrete, time-based bar chart for sampled metrics (heart rate, SpO2,
/// steps, sleep, stress, HRV). Each bar is one real reading at a real point
/// in time. The chart is interactive: drag across the bars or move the time
/// slider and the readout shows that point's value and timestamp, with the
/// selected bar highlighted. When a metric has no per-point clock from the
/// band, the readout says which sample it is instead of inventing a time.
class BarChart extends StatefulWidget {
  const BarChart({
    super.key,
    required this.values,
    required this.color,
    this.height = 150,
    this.labels,
    this.times,
    this.timeLabels,
    this.showValueTime = false,
    this.fixedMin,
    this.fixedMax,
    this.valueFormat,
    this.unitLabel,
    this.interactive = true,
  });

  final List<double> values;
  final Color color;
  final double height;
  final List<String>? labels;

  /// Real per-point timestamps parallel to [values]; when [showValueTime] is
  /// true each bar renders its value + time. Nothing invented; null-safe.
  final List<DateTime>? times;

  /// Real per-point clock labels parallel to [values] for metrics whose
  /// band timestamps are slot/hour based rather than full dates.
  final List<String>? timeLabels;

  /// Render per-bar value + time labels. Real data only; honest empty.
  final bool showValueTime;

  /// Optional fixed axis. When provided, bar HEIGHT encodes the absolute value
  /// (not per-slice min/max scaling); flat series render correctly; honest.
  final double? fixedMin;
  final double? fixedMax;

  /// Formats one point for the scrub readout (e.g. sleep hh/mm, SpO2 %).
  final String Function(double)? valueFormat;

  /// Short unit appended in the readout (bpm, steps, ms). Null when
  /// [valueFormat] already encodes the unit.
  final String? unitLabel;

  /// Show the time slider + readout and accept chart drags.
  final bool interactive;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  int? _selected;

  @override
  void didUpdateWidget(BarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sel = _selected;
    if (sel != null && (sel >= widget.values.length || widget.values.isEmpty)) {
      _selected = widget.values.isEmpty ? null : widget.values.length - 1;
    }
  }

  String _formatValue(double v) {
    final fmt = widget.valueFormat;
    if (fmt != null) {
      final base = fmt(v);
      final unit = widget.unitLabel;
      return unit == null || unit.isEmpty ? base : '$base $unit';
    }
    final base = v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
    final unit = widget.unitLabel;
    return unit == null || unit.isEmpty ? base : '$base $unit';
  }

  String _timeFor(int i) {
    final times = widget.times;
    if (times != null && i < times.length) {
      final t = times[i];
      if (t.hour == 0 && t.minute == 0) return shortDate(t);
      return '${shortDate(t)} ${hm(t.hour, t.minute)}';
    }
    final labels = widget.timeLabels;
    if (labels != null && i < labels.length) return labels[i];
    return 'Sample ${i + 1} of ${widget.values.length}';
  }

  void _pickAt(double dx, double width) {
    final n = widget.values.length;
    if (n == 0 || width <= 0) return;
    final idx = (dx / width * (n - 1)).round().clamp(0, n - 1);
    if (idx != _selected) setState(() => _selected = idx);
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    final semanticSummary = values.isEmpty
        ? 'No data yet'
        : 'Chart with ${values.length} readings; lowest '
            '${values.reduce(math.min).toStringAsFixed(1)}, highest '
            '${values.reduce(math.max).toStringAsFixed(1)}';
    final interactive = widget.interactive && values.length >= 2;
    final selected = values.isEmpty
        ? null
        : (_selected ?? values.length - 1).clamp(0, values.length - 1);
    final readout = selected == null
        ? null
        : '${_selected == null ? 'Latest · ' : ''}${_timeFor(selected)} · '
            '${_formatValue(values[selected])}';
    return Semantics(
      label: semanticSummary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (interactive && readout != null)
            Padding(
              padding: const EdgeInsets.only(bottom: IosSpace.xs),
              // Quiet two-tone readout: time in secondary, value semibold —
              // no icon, no shouting. Attached directly to the chart.
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: '${_selected == null ? 'Latest' : ''}'
                          '${_selected == null ? ' · ' : ''}'
                          '${_timeFor(selected!)} · ',
                      style: IosType.footnote
                          .copyWith(color: IosColor.secondary(context)),
                    ),
                    TextSpan(
                      text: _formatValue(values[selected]),
                      style: IosType.footnote.copyWith(
                          color: IosColor.label(context),
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final chart = SizedBox(
                height: widget.height,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    // The chart repaints constantly while live data streams in;
                    // a repaint boundary keeps that work off surrounding text.
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.fromHeight(widget.height),
                        painter: _SeriesBarPainter(
                          values: values,
                          color: widget.color,
                          times: widget.times,
                          showValueTime: widget.showValueTime,
                          fixedMin: widget.fixedMin,
                          fixedMax: widget.fixedMax,
                          selectedIndex: interactive ? selected : null,
                        ),
                      ),
                    ),
                    if (values.isEmpty)
                      Text(
                        'No data yet',
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(context)),
                      ),
                  ],
                ),
              );
              if (!interactive) return chart;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _pickAt(d.localPosition.dx, width),
                onHorizontalDragUpdate: (d) =>
                    _pickAt(d.localPosition.dx, width),
                child: chart,
              );
            },
          ),
          // No slider bar under the graph: the graph itself is the scrubber
          // (drag or tap across it). The readout above tracks the point.
          if (widget.labels != null)
            Padding(
              padding: const EdgeInsets.only(top: IosSpace.xs),
              child: Row(
                children: <Widget>[
                  // Each label is constrained and ellipsized: long date labels
                  // at large text sizes can never overflow the row.
                  for (var i = 0; i < widget.labels!.length; i++)
                    Expanded(
                      child: Text(
                        widget.labels![i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: i == 0
                            ? TextAlign.start
                            : i == widget.labels!.length - 1
                                ? TextAlign.end
                                : TextAlign.center,
                        style: IosType.caption
                            .copyWith(color: IosColor.secondary(context)),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SeriesBarPainter extends CustomPainter {
  _SeriesBarPainter(
      {required this.values,
      required this.color,
      this.times,
      this.showValueTime = false,
      this.fixedMin,
      this.fixedMax,
      this.selectedIndex});
  final List<double> values;
  final Color color;
  final List<DateTime>? times;
  final bool showValueTime;
  final double? fixedMin;
  final double? fixedMax;

  /// Scrub-selected bar: drawn full-strength with a marker dot; the rest
  /// dim so the eye lands on the selected point in time.
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    // One shared chart language everywhere: no guide lines, bars anchored
    // to a single baseline hairline, rounded at the top only.
    const topPad = 10.0;
    const bottomPad = 2.0;
    final baselineY = size.height - bottomPad;
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      Paint()
        ..color = CupertinoColors.systemGrey5
        ..strokeWidth = 1,
    );
    if (values.isEmpty) return;

    var hi = fixedMax ?? values.reduce(math.max);
    var lo = fixedMin ?? values.reduce(math.min);
    if ((hi - lo).abs() < 0.001) {
      // Flat or single-point series (e.g. today's only 00:00 steps slot at
      // 2am): scale from a zero baseline so the bar renders at its true
      // proportion instead of collapsing to a dash.
      lo = fixedMin ?? 0;
      hi = hi == 0 ? 1.0 : hi;
    }
    final range = (hi - lo).abs() < 0.001 ? 1.0 : hi - lo;
    // Tight plot under the baseline declared above: no dead headroom.
    final plot = size.height - topPad - bottomPad;
    final slot = size.width / values.length;
    final barWidth = math.max(1.0, math.min(28.0, slot * 0.7));
    final corner = Radius.circular(math.min(4.0, barWidth / 3));

    for (var i = 0; i < values.length; i++) {
      // Minimum visible height so a tiny latest bar (e.g. today's steps at
      // 1am) still reads as a bar with its marker dot, never invisible.
      final barHeight = ((values[i] - lo) / range) * plot;
      final shownHeight = barHeight.clamp(3.5, plot);
      final x = i * slot + (slot - barWidth) / 2;
      final y = topPad + plot - shownHeight;
      final isSelected = selectedIndex != null && i == selectedIndex;
      // Every bar at full strength, top-rounded, sitting on the baseline.
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, y, barWidth, shownHeight),
          topLeft: corner,
          topRight: corner,
        ),
        Paint()..color = color,
      );
      if (isSelected) {
        canvas.drawCircle(
          Offset(x + barWidth / 2, math.max(4.0, y - 5)),
          3.5,
          Paint()..color = CupertinoColors.black,
        );
      }
      // Per-bar real value + real time (when supplied). Nothing invented.
      if (showValueTime && slot >= 24.0) {
        final vText = values[i] == values[i].roundToDouble()
            ? values[i].toInt().toString()
            : values[i].toStringAsFixed(1);
        final t = (times != null && i < times!.length) ? times![i] : null;
        final hh = t?.hour.toString().padLeft(2, '0');
        final mm = t?.minute.toString().padLeft(2, '0');
        final label = t == null ? vText : '$vText\n$hh:$mm';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(fontSize: 8, color: CupertinoColors.black),
          ),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: slot);
        tp.paint(canvas, Offset(i * slot, 0));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SeriesBarPainter old) =>
      old.values != values ||
      old.color != color ||
      old.times != times ||
      old.showValueTime != showValueTime ||
      old.fixedMin != fixedMin ||
      old.fixedMax != fixedMax ||
      old.selectedIndex != selectedIndex;
}

/// Rounded bars — colour is the data.
class StepsChart extends StatelessWidget {
  const StepsChart({
    super.key,
    required this.days,
    required this.goal,
    this.height = 130,
  });
  final List<DayRecord> days;
  final int goal;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _BarPainter(
          values: days.map((d) => d.steps.toDouble()).toList(),
          goal: goal.toDouble(),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.values, required this.goal});
  final List<double> values;
  final double goal;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final h = size.height - 16;
    final max = math.max(values.reduce(math.max), goal * 1.15);
    final step = size.width / values.length;
    final barW = math.min(22.0, step * 0.46);
    // Same chart language as everywhere else: baseline-anchored,
    // top-rounded, full-strength bars.
    canvas.drawLine(
      Offset(0, h),
      Offset(size.width, h),
      Paint()
        ..color = CupertinoColors.systemGrey5
        ..strokeWidth = 1,
    );
    for (var i = 0; i < values.length; i++) {
      final barH = math.max(3.5, (values[i] / max) * h);
      final x = i * step + (step - barW) / 2;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, h - barH, barW, barH),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        Paint()..color = IosColor.blue,
      );
    }
    final goalY = h - (goal / max) * h;
    final dash = Paint()
      ..color = IosColor.orange
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, goalY), Offset(x + 4, goalY), dash);
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) =>
      old.values != values || old.goal != goal;
}

class BatteryRing extends StatelessWidget {
  const BatteryRing(
      {super.key, required this.value, this.size = 54, this.tint});
  final int value;
  final double size;

  /// Fixed ring colour override (e.g. sleep-goal ring in indigo); null uses
  /// battery charge status colours.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final pct = value.clamp(0, 100) / 100;
    // Colour is charge status, not decoration: a critically low charge must
    // not look as reassuring as a healthy one.
    final tint = this.tint ?? IosIcon.batteryFor(context, value);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
              painter: _RingPainter(pct, tint), size: Size.square(size)),
          Text(value > 0 ? '$value%' : '—',
              style: IosType.footnote.copyWith(color: IosColor.label(context))),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.pct, this.tint);
  final double pct;
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 4;
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = CupertinoColors.systemGrey5);
    if (pct <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      2 * math.pi * pct,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = tint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.pct != pct || old.tint != tint;
}

/// Flat, borderless tab bar on the white canvas.
class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.index,
    required this.onChanged,
    required this.bottomInset,
  });
  final int index;
  final ValueChanged<int> onChanged;
  final double bottomInset;

  static const List<IconData> icons = <IconData>[
    CupertinoIcons.house_fill,
    CupertinoIcons.chart_bar_fill,
    CupertinoIcons.chart_bar,
    CupertinoIcons.dot_radiowaves_left_right,
    CupertinoIcons.gear_alt_fill,
  ];
  static const List<String> labels = <String>[
    'Today',
    'Insights',
    'Track',
    'Band',
    'Settings'
  ];

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        height: 62 + bottomInset,
        padding: EdgeInsets.only(bottom: bottomInset),
        decoration: BoxDecoration(
          color:
              adaptive(context, CupertinoColors.white, CupertinoColors.black),
        ),
        child: Row(
          children: List<Widget>.generate(icons.length, (i) {
            final active = i == index;
            // Accent only for the selected destination; the rest stay muted.
            final color =
                active ? IosIcon.active(context) : IosIcon.secondary(context);
            return Expanded(
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: () => onChanged(i),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(icons[i], size: IosIcon.nav, color: color),
                    const SizedBox(height: 2),
                    Text(labels[i],
                        style: IosType.caption.copyWith(color: color)),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class ToastPill extends StatelessWidget {
  const ToastPill({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Positioned(
      left: IosSpace.md,
      right: IosSpace.md,
      bottom: bottomInset + 74,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: IosSpace.md, vertical: IosSpace.xs),
        constraints: const BoxConstraints(minHeight: 42),
        decoration: BoxDecoration(
          color: CupertinoColors.black,
          borderRadius: BorderRadius.circular(IosRadius.control),
        ),
        child: Center(
          child: Text(message,
              style: IosType.footnote.copyWith(color: CupertinoColors.white),
              textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
