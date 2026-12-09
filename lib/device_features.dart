/// Remaining DEVICE-CONTROL feature family for the H59 band.
///
/// Wire keys and the 16-byte / 0xBC framing come from the recovered protocol in
/// `lib/protocol.dart`, `docs/RE_VENDOR_SDK.md` (bytecode command table) and
/// `docs/RE_H59_PROTOCOL.md` (exact frames captured from the shipped app).
///
/// HONESTY CONTRACT: every builder below declares its confidence. A *verified*
/// builder uses bytes recovered directly from bytecode/disassembly. An
/// *inferred* builder uses a verified command key but a payload layout that the
/// reverse engineering did not fully decompile; it needs one device-in-the-loop
/// capture before being trusted. A *stub* has no recovered wire command and
/// refuses to invent one. Nothing in this file talks to a transport directly —
/// callers write the returned frames over the BLE link they already own.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';

import 'call_control.dart';
import 'band_actions.dart';
import 'band_taps.dart';
import 'protocol.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// Command keys — all values are HIGH confidence from javap bytecode constants.
// ---------------------------------------------------------------------------
/// Recovered command keys (RE_VENDOR_SDK.md §4.5, javap_c.txt). Display-only
/// keys (brightness 0x1B, time format 0x0A, camera 0x02, music 0x1C/0x1D,
/// weather 0x1A, watchface dial 0x75, OTA 0x0F) were removed with the
/// watch-face feature stack — the H59 band has no screen.
class DeviceCmd {
  const DeviceCmd._();

  static const int setTime = 0x01;
  static const int battery = 0x03;
  static const int reboot = 0x08; // CMD_RE_BOOT, via RestoreKeyReq
  static const int phoneNotify = 0x11;
  static const int alarmClock = 0x23;
  static const int sitLong = 0x25;
  static const int drinkTime = 0x27;
  static const int deviceTouch = 0x3B;
  static const int deviceFunctionSupport = 0x3C;
  static const int pushMsg = 0x72;
  static const int closeBluetooth = 0x54;
  static const int batterySaving = 0x76;

  /// Band-side sport session control. Recovered from QWatch Pro: MMI key
  /// `AU_MMI_RWS_POWER_OFF` = 119 (0x77), payload `[sub, sportType]` sent via
  /// `V6.a(sub, sportType)` in `SportRunningActivity` (sub 1=start, 2=pause,
  /// 3=resume, 4=stop). Framing: same 16-byte CRC8 packet as every other cmd.
  /// Hardware ACK/response semantics NOT yet observed on air.
  static const int sportSession = 0x77;
  static const int factoryReset = 0xFF; // CMD_RE_STORE

  /// Verified in the shipped H59 app: `write(0x50, [0x55,0xAA])`
  /// (RE_H59_PROTOCOL.md §3.1/§4). Not present in the vendor constant table.
  static const int findBand = 0x50;
}

// ---------------------------------------------------------------------------
// 1. DeviceControl
// ---------------------------------------------------------------------------

/// Touch `appType` codes from the vendor guide (appType 0..10).
class TouchApp {
  const TouchApp._();

  static const int close = 0;
  static const int hidMusic = 1;
  static const int hidShortVideo = 2;
  static const int muslimPraise = 3;
  static const int hidEbook = 4;
  static const int camera = 5;
  static const int phoneCall = 6;
  static const int game = 7;
  static const int manualHeartRate = 8;
  static const int touchEventReport = 9;
  static const int loverInteraction = 10;
}

/// Builds device-control command frames for the screenless H59 band. Pure
/// Dart: no BLE, no Flutter plugin — callers write the returned frames over
/// the BLE link they already own.
class DeviceControl {
  DeviceControl({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  DateTime get now => _now();

  /// Reboot the band. `SimpleKeyReq(CMD_RE_BOOT)` — exact empty payload.
  Uint8List reboot() => makeH59Packet(DeviceCmd.reboot);

  /// Restore factory settings. Destructive: the UI must confirm first.
  Uint8List factoryReset() => makeH59Packet(DeviceCmd.factoryReset);

  /// Set the band clock — reuses the verified protocol.dart builder.
  Uint8List setTime([DateTime? dt]) => buildSetTimePacket(dt ?? now);

  /// Request the capability flags (`DeviceSupportReq`) — verified key.
  Uint8List readCapabilities() =>
      makeH59Packet(DeviceCmd.deviceFunctionSupport);

  /// Battery-saving mode. Payload layout is INFERRED.
  Uint8List setBatterySaver(bool enabled) =>
      makeH59Packet(DeviceCmd.batterySaving, <int>[2, enabled ? 1 : 0]);

  /// Find-band haptic burst. Exact frame from the shipped app:
  /// `50 55 AA 00 … 00 4F`. VERIFIED.
  Uint8List findBand() => makeH59Packet(DeviceCmd.findBand, <int>[0x55, 0xAA]);

  /// Buzz the band for a notification category (`PushMsgUintReq`, key 0x72).
  ///
  /// Privacy: the payload is the category byte alone ([type]). Notification
  /// text, titles, senders and package names are never passed in, so they
  /// cannot be encoded. The key is verified; the single-byte payload layout is
  /// INFERRED until one device-in-the-loop capture confirms it.
  Uint8List notifyCategory(int type) =>
      makeH59Packet(DeviceCmd.pushMsg, <int>[type & 0xFF]);

  /// Start a sport session ON THE BAND. Frame: `77 01 <sportType> …` —
  /// recovered from the vendor decompile (`V6.a(1, type)` in
  /// `SportRunningActivity`), so the bytes match the vendor app; whether the
  /// H59 firmware ACKs or acts on it is unverified until tested on air.
  Uint8List startSport(int sportType) =>
      makeH59Packet(DeviceCmd.sportSession, <int>[1, sportType & 0xFF]);

  /// Pause the band-side sport session (`77 02 <type>`).
  Uint8List pauseSport(int sportType) =>
      makeH59Packet(DeviceCmd.sportSession, <int>[2, sportType & 0xFF]);

  /// Resume the band-side sport session (`77 03 <type>`).
  Uint8List resumeSport(int sportType) =>
      makeH59Packet(DeviceCmd.sportSession, <int>[3, sportType & 0xFF]);

  /// Stop / end the band-side sport session (`77 04 <type>`).
  Uint8List stopSport(int sportType) =>
      makeH59Packet(DeviceCmd.sportSession, <int>[4, sportType & 0xFF]);

  /// Set a band alarm. Exact layout from RE_H59_PROTOCOL.md §4:
  /// `[slot, 1, bcd(hour), bcd(minute), b0 … b6]`, bit 0 = Monday.
  Uint8List setAlarm({
    required int slot,
    required int hour,
    required int minute,
    int repeatMask = 0,
    bool enabled = true,
  }) {
    final days = List<int>.generate(7, (i) => (repeatMask >> i) & 1);
    return makeH59Packet(DeviceCmd.alarmClock, <int>[
      slot & 0xFF,
      enabled ? 1 : 0,
      byteToBcd(hour.clamp(0, 23)),
      byteToBcd(minute.clamp(0, 59)),
      ...days,
    ]);
  }

  /// Clear a band alarm slot. Exact app payload `[slot, 0, 0 … 0]`. VERIFIED.
  Uint8List clearAlarm(int slot) => makeH59Packet(
      DeviceCmd.alarmClock, <int>[slot & 0xFF, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);

  /// Sedentary reminder schedule. Key 0x25 VERIFIED, payload INFERRED.
  Uint8List setSedentaryReminder({
    required bool enabled,
    int startHour = 9,
    int startMinute = 0,
    int endHour = 18,
    int endMinute = 0,
    int daysMask = 0x7F,
    int intervalMinutes = 60,
  }) =>
      buildSedentaryReminderPacket(
        enabled: enabled,
        startHour: startHour,
        startMinute: startMinute,
        endHour: endHour,
        endMinute: endMinute,
        daysMask: daysMask,
        intervalMinutes: intervalMinutes,
      );

  /// Drink-water reminder. Key 0x27 VERIFIED, payload INFERRED.
  Uint8List setDrinkReminder({
    required bool enabled,
    int hour = 9,
    int minute = 0,
    int daysMask = 0x7F,
  }) =>
      buildDrinkReminderPacket(
        enabled: enabled,
        hour: hour,
        minute: minute,
        daysMask: daysMask,
      );

  /// Heart-rate sampling interval. The three-byte form is the VERIFIED
  /// `band.py set_hr_logging` payload (`cmd 22`, key 0x16).
  Uint8List setHrInterval({
    required bool enabled,
    int intervalMinutes = 5,
  }) =>
      makeH59Packet(0x16, <int>[
        2,
        enabled ? 1 : 2,
        intervalMinutes.clamp(0, 255).toInt(),
      ]);

  /// Extended HR settings including alert thresholds. Uses the same verified
  /// key/sub-byte; the two trailing threshold bytes are INFERRED from
  /// `HeartRateSettingReq.getWriteInstance(enable, interval, start, low, high)`.
  Uint8List setHrAlerts({
    required int lowBpm,
    required int highBpm,
    int intervalMinutes = 10,
    bool enabled = true,
  }) =>
      buildHrAlertPacket(
        lowBpm: lowBpm,
        highBpm: highBpm,
        intervalMinutes: intervalMinutes,
        enabled: enabled,
      );

  /// Read current HR settings (`[1]` read variant from the SDK docs).
  Uint8List readHrSettings() => makeH59Packet(0x16, <int>[1]);

  /// Touch/gesture configuration. Key 0x3B and the `appType` table are
  /// verified; the write payload byte order is INFERRED. On the band this is
  /// the gesture that fires phone-side actions (camera 5, call 6, manual HR 8).
  Uint8List setTouchConfig({
    required int appType,
    bool touchEnabled = true,
    int strength = 5,
    int sleepTimeMinutes = 3,
  }) =>
      makeH59Packet(DeviceCmd.deviceTouch, <int>[
        2,
        appType & 0xFF,
        touchEnabled ? 1 : 0,
        strength.clamp(0, 255).toInt(),
        sleepTimeMinutes.clamp(0, 255).toInt(),
      ]);

  /// Read touch/gesture configuration (`getReadInstance(true)` in the guide).
  Uint8List readTouchConfig() =>
      makeH59Packet(DeviceCmd.deviceTouch, <int>[1, 1]);

  /// Close the band's Bluetooth link. Key 0x54 VERIFIED; write payload INFERRED
  /// (`BluetoothCloseReq.getWriteInstance()` has no business parameter).
  Uint8List closeBluetooth() =>
      makeH59Packet(DeviceCmd.closeBluetooth, <int>[2]);

  /// Power off the band.
  ///
  /// STUB — deliberately throws. The vendor SDK implements shutdown as an
  /// SDK-side call (`BleOperateManager.shutdown()`); although
  /// `SimpleKeyPowerOffReq` exists in the AAR, no wire key was recovered, so
  /// inventing a frame here could trigger an unrelated high-risk command.
  /// Route this through the vendor MethodChannel instead.
  Uint8List powerOff() => throw UnsupportedError(
        'Power off has no recovered wire opcode. The vendor SDK uses '
        'BleOperateManager.shutdown(); wire this action to the AAR '
        'MethodChannel rather than sending a guessed frame.',
      );
}

// ---------------------------------------------------------------------------
// 2. Device control screen
// ---------------------------------------------------------------------------

/// Flat switch row, matched to the borderless design in lib/ui.dart.
class _ControlSwitch extends StatelessWidget {
  const _ControlSwitch({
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
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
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

/// Compact slider with a live value label.
class _ControlSlider extends StatelessWidget {
  const _ControlSlider({
    required this.title,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String title;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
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
              Text(label,
                  style: IosType.headline
                      .copyWith(color: IosColor.label(context))),
            ],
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

/// Full device-control surface for the screenless band. All transport writes
/// are optional callbacks: with none supplied the screen shows an honest
/// "not wired" message rather than pretending the band changed. Destructive
/// actions always confirm.
class DeviceControlScreen extends StatefulWidget {
  const DeviceControlScreen({
    super.key,
    required this.store,
    this.control,
    this.onCommand,
    this.onFactoryReset,
    this.onPowerOff,
  });

  final AppStore store;
  final DeviceControl? control;

  /// Called with the exact frame and a human label whenever a control is used.
  /// Returns true only when the phone's GATT stack accepted the write
  /// (NOT band-side acknowledgement; this firmware never acks these opcodes).
  final Future<bool> Function(Uint8List frame, String label)? onCommand;
  final VoidCallback? onFactoryReset;
  final VoidCallback? onPowerOff;

  @override
  State<DeviceControlScreen> createState() => _DeviceControlScreenState();
}

class _DeviceControlScreenState extends State<DeviceControlScreen> {
  late DeviceControl _control;

  bool _batterySaver = false;
  bool _hrAlerts = false;
  bool _sedentary = true;
  bool _drink = true;
  double _hrInterval = 10;
  double _sitInterval = 60;
  int _touchApp = TouchApp.touchEventReport;
  bool _findPhoneTest = false;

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
          : 'appType $appType';
  final int _alarmSlot = 1;
  final int _alarmHour = 7;
  final int _alarmMinute = 30;

  @override
  void initState() {
    super.initState();
    _hrInterval = widget.store.hrIntervalMin.toDouble();
    _hrAlerts = widget.store.hrAlerts;
    _control = widget.control ?? DeviceControl();
    unawaited(widget.store.loadActionApps());
  }

  Future<void> _send(Uint8List frame, String label) async {
    widget.store.tap();
    final callback = widget.onCommand;
    if (callback == null) {
      widget.store.showMessage('$label is not wired to a band in this build');
      return;
    }
    final ok = await callback(frame, label);
    // The callback owns user feedback (it knows whether the write was accepted);
    // a second toast here would double-report the same failure.
    if (!ok) debugPrint('[DEVICECTL] $label write was not sent');
  }

  Future<void> _confirm({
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
                  color: IosColor.separator(ctx).withOpacity(0.35), width: 0.5),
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

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Device control',
      slivers: <Widget>[
        IosSection(
          title: 'Clock',
          children: <Widget>[
            IosRow(
              title: 'Set band time',
              subtitle: 'Writes the current phone time in BCD',
              value: 'Now',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Set band time',
                message: 'The band clock will be set to the phone\'s current '
                    'time and timezone.',
                actionLabel: 'Set time',
                onConfirm: () => _send(_control.setTime(), 'Set time'),
              ),
            ),
          ],
        ).let(),
        IosSection(
          title: 'Locate',
          children: <Widget>[
            IosRow(
              title: 'Find band',
              subtitle: 'Verified haptic burst frame',
              value: 'Buzz',
              showChevron: true,
              onTap: () => _send(_control.findBand(), 'Find band'),
            ),
          ],
        ).let(),
        IosSection(
          title: 'Action button',
          children: <Widget>[
            IosRow(
              title: 'Single tap',
              subtitle: 'One press of the band button',
              value: widget.store
                  .actionLabel(widget.store.tapAction(TapBurst.single)),
              showChevron: true,
              onTap: () => _showActionPicker(TapBurst.single),
            ),
            IosRow(
              title: 'Double tap',
              subtitle: 'Two deliberate presses, about 1 s apart',
              value: widget.store
                  .actionLabel(widget.store.tapAction(TapBurst.double)),
              showChevron: true,
              onTap: () => _showActionPicker(TapBurst.double),
            ),
            IosRow(
              title: 'Triple tap',
              subtitle: 'Three deliberate presses, about 1 s apart',
              value: widget.store
                  .actionLabel(widget.store.tapAction(TapBurst.triple)),
              showChevron: true,
              onTap: () => _showActionPicker(TapBurst.triple),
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
                'The H59 sends one cmd 0x02 frame per press. Measured on air: '
                'presses 0.66–1.33 s apart each arrived as their own frame, and '
                'an intentional fast double tap sent nothing at all — the '
                'firmware drops presses faster than about 0.6 s. So press with '
                'about a second between presses for double and triple; a fast '
                'double tap cannot be recovered by the phone. Long press and '
                'motion gestures are not reported by this firmware.',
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
        ).let(),
        _CallControlSection(
          api: widget.store.callControl,
          onMessage: widget.store.showMessage,
        ),
        IosSection(
          title: 'Reminders',
          children: <Widget>[
            IosRow(
              title: 'Alarm slot $_alarmSlot',
              subtitle: 'Set or clear a verified alarm frame',
              value: '${_alarmHour.toString().padLeft(2, '0')}:'
                  '${_alarmMinute.toString().padLeft(2, '0')}',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Set alarm',
                message:
                    'Write a daily repeating alarm at this time to the band?',
                actionLabel: 'Set alarm',
                onConfirm: () => _send(
                    _control.setAlarm(
                      slot: _alarmSlot,
                      hour: _alarmHour,
                      minute: _alarmMinute,
                      repeatMask: 0x7F,
                    ),
                    'Set alarm'),
              ),
            ),
            IosRow(
              title: 'Clear alarm',
              subtitle: 'Removes the alarm in slot $_alarmSlot',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Clear alarm',
                message: 'The alarm in slot $_alarmSlot will be erased.',
                actionLabel: 'Clear',
                destructive: true,
                onConfirm: () =>
                    _send(_control.clearAlarm(_alarmSlot), 'Clear alarm'),
              ),
            ),
            _ControlSwitch(
              title: 'Sedentary reminder',
              value: _sedentary,
              onChanged: (value) {
                setState(() => _sedentary = value);
                _send(
                    _control.setSedentaryReminder(
                      enabled: value,
                      intervalMinutes: _sitInterval.round(),
                    ),
                    'Sedentary reminder');
              },
            ),
            _ControlSlider(
              title: 'Sit interval',
              label: '${_sitInterval.round()} min',
              value: _sitInterval,
              min: 15,
              max: 180,
              divisions: 11,
              onChanged: (value) => setState(() => _sitInterval = value),
            ),
            _ControlSwitch(
              title: 'Drink reminder',
              value: _drink,
              onChanged: (value) {
                setState(() => _drink = value);
                _send(_control.setDrinkReminder(enabled: value),
                    'Drink reminder');
              },
              isLast: true,
            ),
          ],
        ).let(),
        IosSection(
          title: 'Heart rate',
          children: <Widget>[
            _ControlSlider(
              title: 'Band sampling interval',
              label: '${_hrInterval.round()} min',
              value: _hrInterval,
              min: 1,
              max: 60,
              divisions: 59,
              onChanged: (value) => setState(() => _hrInterval = value),
            ),
            IosButton(
              expanded: true,
              label: 'Apply interval',
              // Use the single persisted path; not a local-only send.
              onPressed: () =>
                  widget.store.setHrIntervalMin(_hrInterval.round()),
            ),
            IosRow(
              title: 'Band reports',
              subtitle: 'Interval the band reported in its last history sync',
              value: widget.store.bandHrIntervalMin != null
                  ? '${widget.store.bandHrIntervalMin} min'
                  : 'unknown',
            ),
            _ControlSwitch(
              title: 'High / low alerts',
              subtitle:
                  'Writes the ${widget.store.hrLow}–${widget.store.hrHigh} '
                  'bpm thresholds from Settings',
              value: _hrAlerts,
              onChanged: (value) {
                setState(() => _hrAlerts = value);
                // The store persists the switch/thresholds and writes the
                // single inferred cmd 0x16 frame; don't send a second copy.
                widget.store.setHrAlerts(value);
              },
              isLast: true,
            ),
          ],
        ).let(),
        IosSection(
          title: 'Band firmware button',
          children: <Widget>[
            IosRow(
              title: 'Firmware gesture',
              subtitle: 'Vendor appType table; write payload is inferred',
              value: _touchLabel(_touchApp),
              showChevron: true,
              onTap: () => showCupertinoModalPopup<void>(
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
                                style: IosType.body
                                    .copyWith(color: IosColor.label(ctx))),
                          ),
                          Expanded(
                            child: Text(
                              'Firmware gesture',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.headline
                                  .copyWith(color: IosColor.label(ctx)),
                            ),
                          ),
                          const SizedBox(width: 64),
                        ],
                      ),
                      Expanded(
                        child: CupertinoPicker(
                          itemExtent: 36,
                          scrollController: FixedExtentScrollController(
                              initialItem: _touchApp),
                          onSelectedItemChanged: (i) =>
                              setState(() => _touchApp = i),
                          children: List<Widget>.generate(
                              _touchLabels.length,
                              (i) => Center(
                                    child: Text(_touchLabels[i],
                                        style: IosType.body.copyWith(
                                            color: IosColor.label(ctx))),
                                  )),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IosButton(
              expanded: true,
              label: 'Apply touch config',
              onPressed: () => _send(
                  _control.setTouchConfig(appType: _touchApp), 'Touch config'),
            ),
          ],
        ).let(),
        IosSection(
          title: 'Phone alerts',
          children: <Widget>[
            IosRow(
              title: 'Test find-phone alert',
              subtitle: 'Same ringtone and vibration the band triggers',
              value: _findPhoneTest ? 'Playing · tap to stop' : 'Tap to test',
              showChevron: true,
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
                  widget.store
                      .showMessage('Phone alert unavailable on this device');
                }
              },
            ),
          ],
        ).let(),
        IosSection(
          title: 'Power',
          children: <Widget>[
            _ControlSwitch(
              title: 'Battery saver',
              value: _batterySaver,
              onChanged: (value) {
                setState(() => _batterySaver = value);
                _send(_control.setBatterySaver(value), 'Battery saver');
              },
            ),
            IosRow(
              title: 'Reboot band',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Reboot band',
                message: 'The band will restart and briefly stop tracking.',
                actionLabel: 'Reboot',
                onConfirm: () => _send(_control.reboot(), 'Reboot'),
              ),
            ),
            IosRow(
              title: 'Close band Bluetooth',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Close Bluetooth',
                message: 'The band link will be closed and need reconnecting.',
                actionLabel: 'Close',
                destructive: true,
                onConfirm: () =>
                    _send(_control.closeBluetooth(), 'Close Bluetooth'),
              ),
            ),
            IosRow(
              title: 'Power off',
              subtitle:
                  'Requires the vendor SDK shutdown call — no wire opcode',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Power off band',
                message: 'No power-off wire command was recovered. This action '
                    'needs the vendor MethodChannel; nothing will be sent.',
                actionLabel: 'Continue',
                destructive: true,
                onConfirm: () {
                  final callback = widget.onPowerOff;
                  if (callback != null) {
                    callback();
                  } else {
                    widget.store.showMessage(
                        'Power off needs the vendor MethodChannel (stub)');
                  }
                },
              ),
            ),
            IosRow(
              title: 'Factory reset',
              subtitle: 'Erases all data stored on the band',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Factory reset',
                message: 'This erases everything on the band and cannot be '
                    'undone. A verified 0xFF frame will be sent.',
                actionLabel: 'Reset',
                destructive: true,
                onConfirm: () {
                  final callback = widget.onFactoryReset;
                  if (callback != null) {
                    callback();
                  } else {
                    _send(_control.factoryReset(), 'Factory reset');
                  }
                },
              ),
              isLast: true,
            ),
          ],
        ).let(),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: IosSpace.md),
            child: Text(
              'Keys come from the recovered H59/vendor bytecode. Frames marked '
              'as inferred need one device-in-the-loop capture. Power off is a '
              'stub. The H59 band has no screen, so display, watchface, OTA, '
              'weather, contacts and music-control features are not offered.',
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
  }
}

/// Tiny helper so each IosSection is a sliver without repeating the wrapper.
extension _SliverExt on Widget {
  SliverToBoxAdapter let() => SliverToBoxAdapter(child: this);
}

/// Band-button call control status (cmd 0x11 / 0x73 type 6 → TelecomManager).
/// The ANSWER_PHONE_CALLS permission is a runtime permission, so instead of
/// requesting it silently the row opens the app's system settings page; the
/// status text is queried live and says honestly when it's missing.
class _CallControlSection extends StatefulWidget {
  const _CallControlSection({required this.api, required this.onMessage});
  final CallControlApi api;
  final ValueChanged<String> onMessage;

  @override
  State<_CallControlSection> createState() => _CallControlSectionState();
}

class _CallControlSectionState extends State<_CallControlSection> {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    widget.api.hasPermission().then((g) {
      if (mounted) setState(() => _granted = g);
    });
  }

  @override
  Widget build(BuildContext context) {
    final granted = _granted;
    return IosSection(
      title: 'Calls',
      children: <Widget>[
        IosRow(
          icon: CupertinoIcons.phone_fill,
          iconColor: IosColor.green,
          title: 'Answer / reject from band',
          subtitle: granted == null
              ? 'Checking permission…'
              : granted
                  ? 'Band button answers or rejects the ringing call'
                  : 'Needs the ANSWER_PHONE_CALLS permission — tap to grant',
          value: granted == true ? 'On' : 'Grant',
          showChevron: true,
          isLast: true,
          onTap: () async {
            if (_granted == true) return;
            final ok = await widget.api.openAppSettings();
            if (!ok) widget.onMessage('Could not open app settings');
          },
        ),
      ],
    ).let();
  }
}
