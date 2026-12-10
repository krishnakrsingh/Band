/// The three real device-management destinations split out of the former
/// oversized `DeviceControlScreen`:
///
/// * [RemindersScreen]      — reminders + alarms (canonical store state).
/// * [BandControlsScreen]   — action button, HR sampling, firmware gesture.
/// * [PowerDiagnosticsScreen] — battery saver, find phone, diagnostics, power.
///
/// All protocol frame builders stay in `device_features.dart`; these screens
/// only compose them. Nothing here talks to a transport directly: writes go
/// through the caller-supplied `onCommand` callback, which reports whether the
/// phone's GATT stack accepted the write (NOT band-side acknowledgement).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';

import 'band_actions.dart';
import 'band_taps.dart';
import 'device_features.dart';
import 'formatting.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// Shared send/confirm plumbing for the split device destinations, so the
/// honest "not wired" message and the destructive-action confirmation exist
/// exactly once.
mixin _DeviceCommandMixin<T extends StatefulWidget> on State<T> {
  AppStore get deviceStore;

  DeviceControl get deviceControl;

  /// Called with the exact frame and a human label; returns true only when
  /// the phone's GATT stack accepted the write.
  Future<bool> Function(Uint8List frame, String label)? get deviceCommand;

  Future<bool> sendDevice(Uint8List frame, String label) async {
    deviceStore.tap();
    final callback = deviceCommand;
    if (callback == null) {
      deviceStore.showMessage('$label is not wired to a band in this build');
      return false;
    }
    final ok = await callback(frame, label);
    // The callback owns user feedback (it knows whether the write was
    // accepted); a second toast here would double-report the same failure.
    if (!ok) debugPrint('[DEVICECTL] $label write was not sent');
    return ok;
  }

  Future<void> confirmDevice({
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onConfirm,
    bool destructive = false,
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
    if (confirmed == true && mounted) onConfirm();
  }
}

// ---------------------------------------------------------------------------
// A. Reminders
// ---------------------------------------------------------------------------

/// Reminders and alarms. Reads/writes the ONE canonical reminder state on
/// [AppStore] (master + sedentary + drink + sit interval, all persisted) and
/// opens the single alarm editor instead of duplicating it.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, required this.store, this.onOpenAlarms});

  final AppStore store;

  /// Opens the canonical [AlarmsScreen] (same editor used everywhere).
  final VoidCallback? onOpenAlarms;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  double? _sitIntervalDraft;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) {
          final store = widget.store;
          return IosPage(
            title: 'Reminders & alarms',
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Alarms',
                  children: <Widget>[
                    IosRow(
                      icon: CupertinoIcons.alarm,
                      title: 'Band alarms',
                      subtitle:
                          'Up to 5 slots · time, repeat, enable and delete',
                      value: 'Open',
                      showChevron: true,
                      isLast: true,
                      onTap: widget.onOpenAlarms,
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Reminders',
                  children: <Widget>[
                    SwitchRow(
                      title: 'Reminders',
                      subtitle: 'Master switch for sedentary + drink nudges',
                      value: store.reminders,
                      onChanged: store.setReminders,
                    ),
                    SwitchRow(
                      title: 'Sedentary reminder',
                      value: store.sedentaryReminder,
                      onChanged: store.setSedentaryReminder,
                    ),
                    SliderRow(
                      title: 'Sit interval',
                      valueLabel:
                          '${(_sitIntervalDraft ?? store.sitIntervalMinutes).round()} min',
                      value: _sitIntervalDraft ??
                          store.sitIntervalMinutes.toDouble(),
                      min: 15,
                      max: 180,
                      divisions: 11,
                      onChanged: (value) =>
                          setState(() => _sitIntervalDraft = value),
                      onChangeEnd: (value) {
                        store.setSitIntervalMinutes(value.round());
                        setState(() => _sitIntervalDraft = null);
                      },
                    ),
                    SwitchRow(
                      title: 'Drink reminder',
                      value: store.drinkReminder,
                      onChanged: store.setDrinkReminder,
                    ),
                    // What the band will actually be told: master AND
                    // individual switches. Saved intent, not a band
                    // confirmation.
                    IosRow(
                      title: 'Effective band reminders',
                      subtitle: store.reminders
                          ? 'Master is on; each reminder follows its own switch'
                          : 'Paused: the master switch is off',
                      value: store.reminders &&
                              (store.sedentaryReminder || store.drinkReminder)
                          ? 'On'
                          : 'Off',
                      isLast: true,
                    ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: IosSpace.md, vertical: IosSpace.xs),
                  child: Text(
                    'Reminder payloads are inferred from the vendor protocol and '
                    'not yet verified on hardware. The app can confirm the write '
                    'was sent, not that the band scheduled or buzzed anything. '
                    'Settings are saved on this phone and re-sent when the band '
                    'reconnects.',
                    style: TextStyle(
                      fontFamily: kFont,
                      fontSize: 11,
                      height: 1.45,
                      color: IosColor.gray,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
}

// ---------------------------------------------------------------------------
// B. Band controls
// ---------------------------------------------------------------------------

/// Band-side controls: action-button mappings, tap window, HR sampling
/// interval and the firmware gesture. Writes go through [onCommand].
class BandControlsScreen extends StatefulWidget {
  const BandControlsScreen({
    super.key,
    required this.store,
    this.control,
    this.onCommand,
  });

  final AppStore store;
  final DeviceControl? control;
  final Future<bool> Function(Uint8List frame, String label)? onCommand;

  @override
  State<BandControlsScreen> createState() => _BandControlsScreenState();
}

class _BandControlsScreenState extends State<BandControlsScreen>
    with _DeviceCommandMixin {
  late DeviceControl _control;

  double _hrInterval = 10;
  int _touchDraft = 9;

  /// Vendor `TouchApp` names in appType order.
  static const List<String> _touchLabels = <String>[
    'Off',
    'Music control',
    'Short video',
    'Tasbih',
    'Ebook',
    'Camera',
    'Answer call',
    'Game',
    'Manual heart rate',
    'Touch report',
    'Couple',
  ];

  static String _touchLabel(int appType) =>
      appType >= 0 && appType < _touchLabels.length
          ? _touchLabels[appType]
          : 'Band gesture $appType';

  @override
  AppStore get deviceStore => widget.store;

  @override
  DeviceControl get deviceControl => _control;

  @override
  Future<bool> Function(Uint8List frame, String label)? get deviceCommand =>
      widget.onCommand;

  @override
  void initState() {
    super.initState();
    _control = widget.control ?? DeviceControl();
    _hrInterval = widget.store.hrIntervalMin.toDouble();
    _touchDraft = widget.store.touchAppType;
    unawaited(widget.store.loadActionApps());
  }

  String _windowLabel() =>
      '${(widget.store.tapWindowMs / 1000).toStringAsFixed(1)} s';

  /// Live explanation of what the phone recognised. It names the burst, the
  /// press count, the largest gap and the action, so a slow double that split
  /// into two singles is visible instead of being guessed at.
  String _tapStatus(AppStore store) {
    if (store.pendingTapCount > 0) {
      final int count = store.pendingTapCount;
      return 'Listening… $count ${count == 1 ? 'press' : 'presses'} so far · '
          'closes after ${_windowLabel()} of silence';
    }
    final TapBurst? burst = store.lastBurst;
    if (burst == null) {
      return 'No band press yet. Press the band button once and watch this '
          'line — it names the burst the phone actually recognised.';
    }
    final List<int> gaps = store.lastBurstGapsMs;
    final int presses = gaps.length + 1;
    final int maxGap =
        gaps.isEmpty ? 0 : gaps.reduce((int a, int b) => a > b ? a : b);
    final TapAction action = store.lastBurstAction ?? TapAction.nothing;
    final String actionText = action.kind == TapActionKind.nothing
        ? 'nothing mapped'
        : store.actionLabel(action);
    return 'Last: ${burst.label} · $presses '
        '${presses == 1 ? 'press' : 'presses'}'
        '${maxGap > 0 ? ' · $maxGap ms max gap' : ''} → $actionText';
  }

  /// Slider for the burst boundary, with a live readout of real presses.
  Future<void> _showTapWindowSheet() async {
    int valueMs = widget.store.tapWindowMs;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext outer) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setSheet) => Container(
          height: 360,
          color: IosColor.background(ctx),
          child: Column(
            children: <Widget>[
              _actionSheetHeader(ctx, 'Tap window'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
                child: Text(
                  'How long the phone waits for another press before it '
                  'decides single, double or triple. 1.5 s matches this band: '
                  'measured presses arrived 0.66–1.33 s apart. The firmware '
                  'reports nothing for taps faster than about 0.6 s, so a very '
                  'fast double tap arrives as a single press no matter what '
                  'this is set to.',
                  style:
                      IosType.footnote.copyWith(color: IosColor.secondary(ctx)),
                ),
              ),
              const SizedBox(height: IosSpace.sm),
              Text('${(valueMs / 1000).toStringAsFixed(1)} s',
                  style: IosType.title2),
              CupertinoSlider(
                value: valueMs.toDouble(),
                min: 400,
                max: 2000,
                divisions: 16,
                onChanged: (double v) =>
                    setSheet(() => valueMs = (v / 100).round() * 100),
                onChangeEnd: (double v) =>
                    widget.store.setTapWindowMs((v / 100).round() * 100),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: IosSpace.md),
                child: Text(
                  'Press the band button now. The line below updates on every '
                  'press, so you can see exactly where the boundary falls.',
                  style:
                      IosType.footnote.copyWith(color: IosColor.secondary(ctx)),
                ),
              ),
              const SizedBox(height: IosSpace.sm),
              Expanded(
                child: AnimatedBuilder(
                  animation: widget.store,
                  builder: (BuildContext c, Widget? _) => Padding(
                    padding: const EdgeInsets.all(IosSpace.md),
                    child: Text(
                      _tapStatus(widget.store),
                      style: IosType.body,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// Test the call action without waiting for a band burst.
  Future<void> _testCall(String number) async {
    final String result = await ActionButtonApi.quickCall(number);
    if (!mounted) return;
    widget.store.showMessage(switch (result) {
      'called' => 'Call sent to $number',
      'dialer' => 'Dialer opened for $number — tap call to place it',
      'no-number' => 'Enter a number first',
      _ => 'Call failed on this phone',
    });
  }

  /// Action picker for one tap burst. Three views share one sheet: the action
  /// list, the launchable-app list and the emergency-call number form.
  Future<void> _showActionPicker(TapBurst burst) async {
    debugPrint('[TAP] picker open burst=${burst.name}');
    await widget.store.loadActionApps();
    if (!mounted) return;
    final TapAction existing = widget.store.tapAction(burst);
    final TextEditingController number = TextEditingController(
      text: existing.kind == TapActionKind.quickCall ? existing.argument : '',
    );
    int view = 0; // 0 = actions, 1 = apps, 2 = call number
    final String burstLabel = switch (burst) {
      TapBurst.single => 'Single tap',
      TapBurst.double => 'Double tap',
      TapBurst.triple => 'Triple tap',
    };
    try {
      await showCupertinoModalPopup<void>(
        context: context,
        builder: (BuildContext outer) => StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheet) {
            final TapAction current = widget.store.tapAction(burst);
            void choose(TapAction action) {
              debugPrint('[TAP] picker burst=${burst.name} '
                  'chosen=${action.encode()}');
              widget.store.setTapAction(burst, action);
              Navigator.pop(ctx);
            }

            final List<Widget> body;
            if (view == 1) {
              final apps = widget.store.actionApps;
              body = <Widget>[
                _actionSheetHeader(ctx, 'Open app',
                    onBack: () => setSheet(() => view = 0)),
                Expanded(
                  child: apps.isEmpty
                      ? Center(
                          child: Text('No launchable apps found',
                              style: IosType.subhead
                                  .copyWith(color: IosColor.secondary(ctx))),
                        )
                      : ListView(
                          children: <Widget>[
                            for (final app in apps)
                              _actionSheetOption(
                                ctx,
                                title: app.label,
                                subtitle: app.package,
                                selected:
                                    current.kind == TapActionKind.openApp &&
                                        current.argument == app.package,
                                onTap: () => choose(TapAction(
                                    TapActionKind.openApp,
                                    argument: app.package)),
                              ),
                          ],
                        ),
                ),
              ];
            } else if (view == 2) {
              body = <Widget>[
                _actionSheetHeader(ctx, 'Emergency call',
                    onBack: () => setSheet(() => view = 0)),
                Padding(
                  padding: const EdgeInsets.all(IosSpace.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'The number dialled when this burst is recognised. '
                        'The first save asks for the phone-call permission; '
                        'without it the dialer opens instead. Use Test call '
                        'to check it now.',
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(ctx)),
                      ),
                      const SizedBox(height: IosSpace.sm),
                      CupertinoTextField(
                        controller: number,
                        keyboardType: TextInputType.phone,
                        placeholder: 'Phone number',
                        padding: const EdgeInsets.all(12),
                        style: IosType.body,
                      ),
                      const SizedBox(height: IosSpace.md),
                      CupertinoButton.filled(
                        onPressed: () {
                          final String raw = number.text.trim();
                          if (raw.isEmpty) return;
                          // Ask now so a later burst can place the call
                          // directly; the dialer remains the fallback.
                          unawaited(ActionButtonApi.ensureCallPermission());
                          choose(TapAction(TapActionKind.quickCall,
                              argument: raw));
                        },
                        child: const Text('Save number'),
                      ),
                      const SizedBox(height: IosSpace.xs),
                      CupertinoButton(
                        onPressed: () {
                          final String raw = number.text.trim();
                          if (raw.isEmpty) return;
                          unawaited(_testCall(raw));
                        },
                        child: const Text('Test call'),
                      ),
                    ],
                  ),
                ),
              ];
            } else {
              body = <Widget>[
                _actionSheetHeader(ctx, '$burstLabel action'),
                Expanded(
                  child: ListView(
                    children: <Widget>[
                      _actionSheetOption(
                        ctx,
                        title: 'Band default',
                        subtitle: 'Run the gesture the band sent '
                            '(camera, heart rate…)',
                        selected: current.kind == TapActionKind.followBand,
                        onTap: () => choose(TapAction.followBand),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Nothing',
                        selected: current.kind == TapActionKind.nothing,
                        onTap: () => choose(TapAction.nothing),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Camera app',
                        subtitle: 'Open the camera app already on this phone',
                        selected: current.kind == TapActionKind.camera,
                        onTap: () => choose(TapAction.camera),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Manual heart rate',
                        selected: current.kind == TapActionKind.manualHeartRate,
                        onTap: () => choose(TapAction.manualHeartRate),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Flashlight',
                        selected: current.kind == TapActionKind.flashlight,
                        onTap: () => choose(TapAction.flashlight),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Play / pause media',
                        selected: current.kind == TapActionKind.mediaPlayPause,
                        onTap: () => choose(TapAction.mediaPlayPause),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Open app…',
                        subtitle: current.kind == TapActionKind.openApp
                            ? widget.store.actionLabel(current)
                            : 'Pick any installed launcher app',
                        selected: false,
                        onTap: () => setSheet(() => view = 1),
                      ),
                      _actionSheetOption(
                        ctx,
                        title: 'Emergency call…',
                        subtitle: current.kind == TapActionKind.quickCall
                            ? current.argument
                            : 'Call a number you choose',
                        selected: false,
                        onTap: () => setSheet(() => view = 2),
                      ),
                    ],
                  ),
                ),
              ];
            }

            return Padding(
              padding:
                  EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                height: 440,
                color: IosColor.background(ctx),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: body,
                ),
              ),
            );
          },
        ),
      );
    } finally {
      number.dispose();
    }
    // The store emits, but this screen is not an AnimatedBuilder, so refresh
    // the row value explicitly after a mapping change.
    if (mounted) setState(() {});
  }

  Widget _actionSheetHeader(BuildContext ctx, String title,
          {VoidCallback? onBack}) =>
      Row(
        children: <Widget>[
          CupertinoButton(
            onPressed: onBack ?? () => Navigator.pop(ctx),
            child: Text(onBack != null ? 'Back' : 'Done',
                style: IosType.body.copyWith(color: IosColor.label(ctx))),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosType.headline.copyWith(color: IosColor.label(ctx)),
            ),
          ),
          const SizedBox(width: 64),
        ],
      );

  Widget _actionSheetOption(
    BuildContext ctx, {
    required String title,
    String? subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding:
              const EdgeInsets.symmetric(horizontal: IosSpace.md, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                  color: IosColor.separator(ctx).withValues(alpha: 0.35),
                  width: 0.5),
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(title,
                        style:
                            IosType.body.copyWith(color: IosColor.label(ctx))),
                    if (subtitle != null)
                      Text(subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.footnote
                              .copyWith(color: IosColor.secondary(ctx))),
                  ],
                ),
              ),
              if (selected)
                const Icon(CupertinoIcons.check_mark,
                    size: 20, color: CupertinoColors.activeBlue),
            ],
          ),
        ),
      );

  Future<void> _pickTouchGesture() async {
    final controller = FixedExtentScrollController(initialItem: _touchDraft);
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (BuildContext ctx) => Container(
        height: 280,
        color: IosColor.background(ctx),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                CupertinoButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Done',
                      style: IosType.body.copyWith(color: IosColor.label(ctx))),
                ),
                Expanded(
                  child: Text(
                    'Firmware gesture',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        IosType.headline.copyWith(color: IosColor.label(ctx)),
                  ),
                ),
                const SizedBox(width: 64),
              ],
            ),
            Expanded(
              child: CupertinoPicker(
                itemExtent: 36,
                scrollController: controller,
                onSelectedItemChanged: (i) => setState(() => _touchDraft = i),
                children: List<Widget>.generate(
                    _touchLabels.length,
                    (i) => Center(
                          child: Text(_touchLabels[i],
                              style: IosType.body
                                  .copyWith(color: IosColor.label(ctx))),
                        )),
              ),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => IosPage(
          title: 'Band controls',
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: IosSection(
                title: 'Action button',
                children: <Widget>[
                  for (final burst in TapBurst.values)
                    IosRow(
                      title: switch (burst) {
                        TapBurst.single => 'Single tap',
                        TapBurst.double => 'Double tap',
                        TapBurst.triple => 'Triple tap',
                      },
                      subtitle: switch (burst) {
                        TapBurst.single => 'One press of the band button',
                        TapBurst.double =>
                          'Two deliberate presses, about 1 s apart',
                        TapBurst.triple =>
                          'Three deliberate presses, about 1 s apart',
                      },
                      value: widget.store
                          .actionLabel(widget.store.tapAction(burst)),
                      showChevron: true,
                      onTap: () => _showActionPicker(burst),
                    ),
                  IosRow(
                    title: 'Tap window',
                    subtitle: 'Single tap fires after this much silence',
                    value: _windowLabel(),
                    showChevron: true,
                    onTap: _showTapWindowSheet,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: IosSpace.xs),
                    child: Text(
                      'Your band sends one event per press. Measured on air: '
                      'presses 0.66–1.33 s apart each arrived as their own '
                      'frame, and an intentional fast double tap sent nothing '
                      'at all — the firmware drops presses faster than about '
                      '0.6 s. Press with about a second between presses for '
                      'double and triple; a fast double tap cannot be '
                      'recovered by the phone. Long press and motion gestures '
                      'are not reported by this firmware.',
                      style: IosType.footnote
                          .copyWith(color: IosColor.secondary(context)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: IosSpace.sm),
                    child: AnimatedBuilder(
                      animation: widget.store,
                      builder: (BuildContext context, Widget? _) => Text(
                        _tapStatus(widget.store),
                        style: IosType.footnote
                            .copyWith(color: IosColor.secondary(context)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: IosSection(
                title: 'Heart rate',
                children: <Widget>[
                  SliderRow(
                    title: 'Band sampling interval',
                    valueLabel: '${_hrInterval.round()} min',
                    value: _hrInterval,
                    min: 1,
                    max: 60,
                    divisions: 59,
                    onChanged: (value) => setState(() => _hrInterval = value),
                  ),
                  IosButton(
                    expanded: true,
                    secondary: true,
                    label: 'Apply interval',
                    // Use the single persisted path; not a local-only send.
                    onPressed: () =>
                        widget.store.setHrIntervalMin(_hrInterval.round()),
                  ),
                  IosRow(
                    title: 'Band reports',
                    subtitle:
                        'Interval the band reported in its last history sync',
                    value: widget.store.bandHrIntervalMin != null
                        ? '${widget.store.bandHrIntervalMin} min'
                        : 'unknown',
                    isLast: true,
                  ),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: IosSection(
                title: 'Band firmware button',
                children: <Widget>[
                  IosRow(
                    title: 'Firmware gesture',
                    subtitle: 'Which built-in band action the button triggers; '
                        'effect on hardware not verified',
                    value: _touchLabel(_touchDraft),
                    showChevron: true,
                    onTap: _pickTouchGesture,
                  ),
                  IosButton(
                    expanded: true,
                    secondary: true,
                    label: 'Apply touch config',
                    onPressed: () async {
                      widget.store.setTouchAppType(_touchDraft);
                      await sendDevice(
                          _control.setTouchConfig(appType: _touchDraft),
                          'Touch config');
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: IosSpace.xs),
                    child: Text(
                      'The gesture choice is saved on this phone and re-sent '
                      'when the band reconnects. The write payload byte order '
                      'is inferred and the band gives no read-back, so the app '
                      'cannot confirm the firmware accepted it.',
                      style: IosType.footnote
                          .copyWith(color: IosColor.secondary(context)),
                    ),
                  ),
                ],
              ),
            ),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
                child: Text(
                  'Some controls are not yet verified on hardware. The H59 '
                  'band has no screen, so display, watchface, OTA, weather, '
                  'contacts and music-control features are not offered.',
                  style: TextStyle(
                    fontFamily: kFont,
                    fontSize: 11,
                    height: 1.45,
                    color: IosColor.gray,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

// ---------------------------------------------------------------------------
// C. Power & diagnostics
// ---------------------------------------------------------------------------

/// Battery saver, find-phone test, device diagnostics and the destructive
/// power actions. Every destructive action keeps its confirmation.
class PowerDiagnosticsScreen extends StatefulWidget {
  const PowerDiagnosticsScreen({
    super.key,
    required this.store,
    this.control,
    this.onCommand,
  });

  final AppStore store;
  final DeviceControl? control;
  final Future<bool> Function(Uint8List frame, String label)? onCommand;

  @override
  State<PowerDiagnosticsScreen> createState() => _PowerDiagnosticsScreenState();
}

class _PowerDiagnosticsScreenState extends State<PowerDiagnosticsScreen>
    with _DeviceCommandMixin {
  late DeviceControl _control;
  bool _findPhoneTest = false;

  @override
  AppStore get deviceStore => widget.store;

  @override
  DeviceControl get deviceControl => _control;

  @override
  Future<bool> Function(Uint8List frame, String label)? get deviceCommand =>
      widget.onCommand;

  @override
  void initState() {
    super.initState();
    _control = widget.control ?? DeviceControl();
  }

  @override
  void dispose() {
    if (_findPhoneTest) unawaited(FindPhoneApi.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) {
          final store = widget.store;
          final v = store.vitals;
          return IosPage(
            title: 'Power & diagnostics',
            slivers: <Widget>[
              // Ordinary preference first: saved, reversible, no disruption.
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Power',
                  children: <Widget>[
                    SwitchRow(
                      title: 'Battery saver',
                      subtitle: 'Saved intent, re-sent on connect · '
                          'no band read-back',
                      value: store.batterySaver,
                      onChanged: (value) async {
                        store.setBatterySaver(value);
                        final ok = await sendDevice(
                            _control.setBatterySaver(value), 'Battery saver');
                        // The band never acknowledges this opcode, so a failed
                        // GATT write is the only thing we can detect; roll the
                        // saved intent back and say so honestly.
                        if (!ok && mounted) store.setBatterySaver(!value);
                      },
                      isLast: true,
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Phone alerts',
                  children: <Widget>[
                    IosRow(
                      title: 'Test find-phone alert',
                      subtitle: 'Same ringtone and vibration the band triggers',
                      value: _findPhoneTest
                          ? 'Playing · tap to stop'
                          : 'Tap to test',
                      showChevron: true,
                      isLast: true,
                      onTap: () async {
                        if (_findPhoneTest) {
                          await FindPhoneApi.stop();
                          if (mounted) setState(() => _findPhoneTest = false);
                          return;
                        }
                        final started = await FindPhoneApi.start();
                        if (!mounted) return;
                        setState(() => _findPhoneTest = started);
                        if (!started) {
                          store.showMessage(
                              'Phone alert unavailable on this device');
                        }
                      },
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Diagnostics',
                  children: <Widget>[
                    IosRow(title: 'Band', value: v.deviceName),
                    IosRow(title: 'Firmware', value: v.firmware),
                    IosRow(
                        title: 'Connection',
                        value: store.connected ? 'Active' : 'Inactive'),
                    IosRow(
                        title: 'Charge',
                        value: v.battery > 0 ? '${v.battery}%' : kNoData),
                    IosRow(
                        icon: CupertinoIcons.exclamationmark_triangle,
                        // Red only when an error actually exists.
                        iconColor: store.lastError == null
                            ? null
                            : IosIcon.destructive(context),
                        title: 'Last error',
                        subtitle: store.lastErrorAt == null
                            ? null
                            : relativeSynced(store.lastErrorAt),
                        value: store.lastError ?? 'None',
                        valueColor: store.lastError == null
                            ? null
                            : IosIcon.destructive(context)),
                    IosRow(
                        icon: CupertinoIcons.bolt_fill,
                        title: 'Last band event',
                        subtitle:
                            'Alerts and reminders fired on the band itself',
                        value: store.lastBandEvent ?? 'None',
                        isLast: true),
                  ],
                ),
              ),
              // Disruptive but recoverable: the band restarts or drops the link.
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Band actions',
                  children: <Widget>[
                    IosRow(
                      title: 'Reboot band',
                      showChevron: true,
                      onTap: () => confirmDevice(
                        title: 'Reboot band',
                        message:
                            'The band will restart and briefly stop tracking.',
                        actionLabel: 'Reboot',
                        onConfirm: () =>
                            sendDevice(_control.reboot(), 'Reboot'),
                      ),
                    ),
                    IosRow(
                      title: 'Close band Bluetooth',
                      showChevron: true,
                      isLast: true,
                      onTap: () => confirmDevice(
                        title: 'Close Bluetooth',
                        message:
                            'The band link will be closed and need reconnecting.',
                        actionLabel: 'Close',
                        destructive: true,
                        onConfirm: () => sendDevice(
                            _control.closeBluetooth(), 'Close Bluetooth'),
                      ),
                    ),
                  ],
                ),
              ),
              // Irreversible: visually distinct from every routine setting.
              SliverToBoxAdapter(
                child: IosSection(
                  title: 'Danger zone',
                  children: <Widget>[
                    // No power-off row: no verified vendor MethodChannel or
                    // wire opcode.
                    IosRow(
                      title: 'Factory reset',
                      subtitle: 'Erases all data stored on the band',
                      destructive: true,
                      showChevron: true,
                      isLast: true,
                      onTap: () => confirmDevice(
                        title: 'Factory reset',
                        message:
                            'This erases everything on the band and cannot be '
                            'undone. A verified reset frame will be sent.',
                        actionLabel: 'Reset',
                        destructive: true,
                        onConfirm: () => sendDevice(
                            _control.factoryReset(), 'Factory reset'),
                      ),
                    ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
                  child: Text(
                    'A successful write means the phone’s Bluetooth stack '
                    'accepted the command. This firmware does not acknowledge '
                    'these commands, so the app cannot confirm the band acted '
                    'on them.',
                    style: TextStyle(
                      fontFamily: kFont,
                      fontSize: 11,
                      height: 1.45,
                      color: IosColor.gray,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
}
