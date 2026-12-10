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

import 'dart:typed_data';

import 'package:flutter/cupertino.dart';

import 'call_control.dart';
import 'protocol.dart';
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

  // No read-back builders are exposed without verified response decoding.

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

  /// Close the band's Bluetooth link. Key 0x54 VERIFIED; write payload INFERRED
  /// (`BluetoothCloseReq.getWriteInstance()` has no business parameter).
  Uint8List closeBluetooth() =>
      makeH59Packet(DeviceCmd.closeBluetooth, <int>[2]);
}

// ---------------------------------------------------------------------------
// 2. Call control (band button → phone call), shared by Permissions & Alerts.
// ---------------------------------------------------------------------------

/// Band-button call control status (cmd 0x11 / 0x73 type 6 → TelecomManager).
/// The ANSWER_PHONE_CALLS permission is a runtime permission, so instead of
/// requesting it silently the row opens the app's system settings page; the
/// status text is queried live and says honestly when it's missing.
class CallControlSection extends StatefulWidget {
  const CallControlSection(
      {super.key, required this.api, required this.onMessage});
  final CallControlApi api;
  final ValueChanged<String> onMessage;

  @override
  State<CallControlSection> createState() => _CallControlSectionState();
}

class _CallControlSectionState extends State<CallControlSection>
    with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    widget.api.hasPermission().then((g) {
      if (mounted) setState(() => _granted = g);
    });
  }

  @override
  Widget build(BuildContext context) {
    final granted = _granted;
    return IosSection(
      title: 'Band call button',
      children: <Widget>[
        IosRow(
          icon: CupertinoIcons.phone_fill,
          title: 'Answer / reject from band',
          subtitle: granted == null
              ? 'Checking permission…'
              : granted
                  ? 'Band button answers or rejects the ringing call'
                  : 'Needs the ANSWER_PHONE_CALLS permission — tap to grant',
          value: granted == true ? 'On' : 'Grant',
          // Granted is a real success state; missing is attention, not error.
          valueColor: granted == null
              ? null
              : granted
                  ? IosIcon.success(context)
                  : IosIcon.warning(context),
          showChevron: true,
          isLast: true,
          onTap: () async {
            if (_granted == true) return;
            final ok = await widget.api.openAppSettings();
            if (!ok) widget.onMessage('Could not open app settings');
          },
        ),
      ],
    );
  }
}
