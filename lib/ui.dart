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

/// One shared switch row. The optional glyph is neutral, like every other
/// row icon; the switch itself carries the on/off state.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.icon,
    this.isLast = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final IconData? icon;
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
              Icon(icon, size: IosIcon.row, color: IosIcon.primary(context)),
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
              activeTrackColor: IosColor.blue,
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
              activeColor: IosColor.blue,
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

/// Horizontally scrollable pill selector (single choice).
class PillSelector extends StatelessWidget {
  const PillSelector({
    super.key,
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

/// Flat metric tile — no background, no border. Colour lives in the glyph
/// and sparkline only.
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.unit,
    required this.color,
    this.spark,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? unit;

  /// Data colour for the sparkline only; the glyph itself stays neutral.
  final Color color;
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
          // The glyph is neutral; [color] is reserved for the real data
          // sparkline below it, not for decorating the icon.
          Icon(icon, size: IosIcon.action, color: IosIcon.primary(context)),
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
  const SleepStageBarsPainter({required this.stages, required this.total});

  final List<SleepStageSlice> stages;
  final int total;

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
    final guide = Paint()
      ..color = IosColor.gray.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (final l in <double>[0.28, 0.55, 0.78, 1.0]) {
      final y = size.height - l * size.height;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
    }
    if (total <= 0) return;
    for (final slice in stages) {
      if (slice.minutes <= 0) continue;
      final x = (slice.startMinute / total) * size.width;
      final width = math.max(1.0, (slice.minutes / total) * size.width - 1);
      final barHeight = level(slice.stage) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - barHeight, width, barHeight),
          const Radius.circular(2),
        ),
        Paint()..color = stageColor(slice.stage),
      );
    }
  }

  @override
  bool shouldRepaint(covariant SleepStageBarsPainter old) =>
      old.total != total || old.stages != stages;
}

/// Stage timeline for one [SleepSession] with start/end clock labels on the
/// axis. Shared by the Today highlights and the sleep detail screen so both
/// render the identical band-reported graph.
class SleepStageBar extends StatelessWidget {
  const SleepStageBar({super.key, required this.session, this.height = 180});

  final SleepSession session;
  final double height;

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
            Flexible(
              child: Text(
                'Sleep stages through the night',
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style:
                    IosType.caption.copyWith(color: IosColor.tertiary(context)),
              ),
            ),
            Text(hm(session.end.hour, session.end.minute),
                style: IosType.caption
                    .copyWith(color: IosColor.secondary(context))),
          ],
        ),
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

/// Solid iOS-blue primary button. [enabled] gives a real disabled state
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

  /// Tinted style for supporting actions. Keeps solid blue for the one
  /// primary action on a screen instead of stacking equal-weight buttons.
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
                ? IosColor.blueWash(context)
                : (destructive ? IosColor.red : IosColor.blue),
        borderRadius: BorderRadius.circular(IosRadius.control),
      ),
      alignment: Alignment.center,
      child: Text(label,
          textAlign: TextAlign.center,
          style: IosType.headline.copyWith(
              color: secondary && enabled
                  ? IosColor.blue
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

/// Discrete bar chart for sampled metrics (heart rate, SpO₂, stress, HRV).
/// Each bar is one real reading; zero-length series show an honest empty state.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.values,
    required this.color,
    this.height = 150,
    this.labels,
    this.times,
    this.showValueTime = false,
    this.fixedMin,
    this.fixedMax,
  });

  final List<double> values;
  final Color color;
  final double height;
  final List<String>? labels;

  /// Real per-point timestamps parallel to [values]; when [showValueTime] is
  /// true each bar renders its value + time. Nothing invented; null-safe.
  final List<DateTime>? times;

  /// Render per-bar value + time labels. Real data only; honest empty.
  final bool showValueTime;

  /// Optional fixed axis. When provided, bar HEIGHT encodes the absolute value
  /// (not per-slice min/max scaling); flat series render correctly; honest.
  final double? fixedMin;
  final double? fixedMax;

  @override
  Widget build(BuildContext context) {
    final semanticSummary = values.isEmpty
        ? 'No data yet'
        : 'Chart with ${values.length} readings; lowest '
            '${values.reduce(math.min).toStringAsFixed(1)}, highest '
            '${values.reduce(math.max).toStringAsFixed(1)}';
    return Semantics(
      label: semanticSummary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            height: height,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                // The chart repaints constantly while live data streams in;
                // a repaint boundary keeps that work off the surrounding text.
                RepaintBoundary(
                  child: CustomPaint(
                    size: Size.fromHeight(height),
                    painter: _SeriesBarPainter(
                      values: values,
                      color: color,
                      times: times,
                      showValueTime: showValueTime,
                      fixedMin: fixedMin,
                      fixedMax: fixedMax,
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
          ),
          if (labels != null)
            Padding(
              padding: const EdgeInsets.only(top: IosSpace.xs),
              child: Row(
                children: <Widget>[
                  // Each label is constrained and ellipsized: long date labels
                  // at large text sizes can never overflow the row.
                  for (var i = 0; i < labels!.length; i++)
                    Expanded(
                      child: Text(
                        labels![i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: i == 0
                            ? TextAlign.start
                            : i == labels!.length - 1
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
      this.fixedMax});
  final List<double> values;
  final Color color;
  final List<DateTime>? times;
  final bool showValueTime;
  final double? fixedMin;
  final double? fixedMax;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = CupertinoColors.systemGrey5
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final y = 14.0 + ((size.height - 28) / 2) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
    }
    if (values.isEmpty) return;

    final hi = fixedMax ?? values.reduce(math.max);
    final lo = fixedMin ?? values.reduce(math.min);
    final range = (hi - lo).abs() < 0.001 ? 1.0 : hi - lo;
    const topPad = 14.0;
    final plot = size.height - topPad * 2;
    final slot = size.width / values.length;
    final barWidth = math.max(1.0, math.min(28.0, slot * 0.7));

    for (var i = 0; i < values.length; i++) {
      final barHeight = math.max(2.0, ((values[i] - lo) / range) * plot);
      final x = i * slot + (slot - barWidth) / 2;
      final y = topPad + plot - barHeight;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barWidth, barHeight),
          const Radius.circular(3),
        ),
        Paint()..color = color,
      );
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
      old.fixedMax != fixedMax;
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
    for (var i = 0; i < values.length; i++) {
      final barH = (values[i] / max) * h;
      final x = i * step + (step - barW) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(x, h - barH, barW, barH), const Radius.circular(5)),
        Paint()
          ..color = i == values.length - 1
              ? IosColor.blue
              : IosColor.blue.withValues(alpha: 0.3),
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
  const BatteryRing({super.key, required this.value, this.size = 54});
  final int value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pct = value.clamp(0, 100) / 100;
    // Colour is status, not decoration: a critically low charge must not look
    // as reassuring as a healthy one.
    final tint = value <= 0
        ? IosIcon.muted(context)
        : pct <= 0.2
            ? IosIcon.destructive(context)
            : pct <= 0.5
                ? IosIcon.warning(context)
                : IosIcon.success(context);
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
