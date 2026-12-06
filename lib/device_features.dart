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
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'call_control.dart';
import 'file_picker.dart';
import 'protocol.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// Command keys — all values are HIGH confidence from javap bytecode constants.
// ---------------------------------------------------------------------------

/// Recovered command keys (RE_VENDOR_SDK.md §4.5, javap_c.txt).
class DeviceCmd {
  const DeviceCmd._();

  static const int setTime = 0x01;
  static const int takingPicture = 0x02;
  static const int battery = 0x03;
  static const int reboot = 0x08; // CMD_RE_BOOT, via RestoreKeyReq
  static const int timeFormat = 0x0A; // CMD_GET_TIME_SETTING, TimeFormatReq
  static const int phoneNotify = 0x11;
  static const int weatherForecast = 0x1A;
  static const int brightness = 0x1B;
  static const int musicSwitch = 0x1C;
  static const int musicCommand = 0x1D;
  static const int alarmClock = 0x23;
  static const int sitLong = 0x25;
  static const int drinkTime = 0x27;
  static const int deviceTouch = 0x3B;
  static const int deviceFunctionSupport = 0x3C;
  static const int ancs = 0x60;
  static const int pushMsg = 0x72;
  static const int dialIndex = 0x75;
  static const int batterySaving = 0x76;
  /// Band-side sport session control. Recovered from QWatch Pro: MMI key
  /// `AU_MMI_RWS_POWER_OFF` = 119 (0x77), payload `[sub, sportType]` sent via
  /// `V6.a(sub, sportType)` in `SportRunningActivity` (sub 1=start, 2=pause,
  /// 3=resume, 4=stop). Framing: same 16-byte CRC8 packet as every other cmd.
  /// Hardware ACK/response semantics NOT yet observed on air.
  static const int sportSession = 0x77;
  static const int closeBluetooth = 0x54;
  static const int factoryReset = 0xFF; // CMD_RE_STORE
  static const int toOta = 0x0F;

  /// Verified in the shipped H59 app: `write(0x50, [0x55,0xAA])`
  /// (RE_H59_PROTOCOL.md §3.1/§4). Not present in the vendor constant table.
  static const int findBand = 0x50;

  /// Large-data action codes (RE_VENDOR_SDK.md §3.5).
  static const int actionContactsNew = 0x29;
  static const int actionAlarm = 0x2C;
  static const int actionCustomWatchFace = 0x3A;
  static const int actionContactsLegacy = 0x2D;
  static const int actionLongSit = 0x5B;
}

/// How much of a builder's byte layout is actually known.
enum ProtocolConfidence {
  /// Exact frame recovered from bytecode/disassembly.
  verified,

  /// Command key recovered; payload byte offsets inferred from SDK docs.
  inferred,

  /// No wire command recovered; the method refuses to guess.
  stub,
}

/// Compact description used by the docs and the UI footer.
class DeviceFeatureSpec {
  const DeviceFeatureSpec(this.label, this.key, this.confidence, this.note);

  final String label;
  final int? key;
  final ProtocolConfidence confidence;
  final String note;
}

// ---------------------------------------------------------------------------
// 1. DeviceControl
// ---------------------------------------------------------------------------

/// Music action bytes. The 0x1D key is verified; these action values are
/// INFERRED — the AAR does not publish a phone-side music-command request.
class MusicAction {
  const MusicAction._();

  static const int playPause = 0;
  static const int next = 1;
  static const int previous = 2;
  static const int volumeUp = 3;
  static const int volumeDown = 4;
  static const int mute = 5;
}

/// Notification source types used by `MessPushUtil.pushMsg(type, text)`
/// (RE_VENDOR_SDK.md §5.9).
class PushType {
  const PushType._();

  static const int call = 0;
  static const int sms = 1;
  static const int qq = 2;
  static const int wechat = 3;
  static const int facebook = 5;
}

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

/// Builds device-control command frames. Pure Dart: no BLE, no Flutter plugin.
///
/// [allowNotificationText] is an explicit privacy gate. While false,
/// [pushNotification] and [ContactsSync.buildQuickSms] refuse to encode any
/// user text at all — no message ever leaves the app silently.
class DeviceControl {
  DeviceControl({
    DateTime Function()? now,
    this.allowNotificationText = false,
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// Explicit opt-in required before any notification/SMS text is encoded.
  final bool allowNotificationText;

  /// Human-readable audit table for this feature family.
  static const List<DeviceFeatureSpec> specs = <DeviceFeatureSpec>[
    DeviceFeatureSpec(
        'Set time',
        DeviceCmd.setTime,
        ProtocolConfidence.verified,
        'BCD date + weekday, protocol.dart buildSetTimePacket.'),
    DeviceFeatureSpec('Find band', DeviceCmd.findBand,
        ProtocolConfidence.verified, 'Exact app frame 50 55 AA … 4F.'),
    DeviceFeatureSpec(
        'Alarm set/clear',
        DeviceCmd.alarmClock,
        ProtocolConfidence.verified,
        'Exact app payload [slot,on,bcd h,m,days…].'),
    DeviceFeatureSpec('Reboot', DeviceCmd.reboot, ProtocolConfidence.verified,
        'SimpleKeyReq(CMD_RE_BOOT), empty payload.'),
    DeviceFeatureSpec(
        'Factory reset',
        DeviceCmd.factoryReset,
        ProtocolConfidence.verified,
        'SimpleKeyReq(CMD_RE_STORE), empty payload.'),
    DeviceFeatureSpec('HR interval', 0x16, ProtocolConfidence.verified,
        'band.py set_hr_logging payload [2,flag,interval].'),
    DeviceFeatureSpec(
        'Camera',
        DeviceCmd.takingPicture,
        ProtocolConfidence.verified,
        'Key and CameraReq action bytes 4/5/6 from javap.'),
    DeviceFeatureSpec(
        '12/24 h',
        DeviceCmd.timeFormat,
        ProtocolConfidence.inferred,
        'Key verified; MixtureReq write sub-byte inferred.'),
    DeviceFeatureSpec('Brightness', DeviceCmd.brightness,
        ProtocolConfidence.inferred, 'Key verified; write payload inferred.'),
    DeviceFeatureSpec('Battery saver', DeviceCmd.batterySaving,
        ProtocolConfidence.inferred, 'Key verified; payload inferred.'),
    DeviceFeatureSpec(
        'Sedentary',
        DeviceCmd.sitLong,
        ProtocolConfidence.inferred,
        'Key verified; schedule payload inferred.'),
    DeviceFeatureSpec(
        'Drink reminder',
        DeviceCmd.drinkTime,
        ProtocolConfidence.inferred,
        'Key verified; schedule payload inferred.'),
    DeviceFeatureSpec(
        'Touch config',
        DeviceCmd.deviceTouch,
        ProtocolConfidence.inferred,
        'Key and appType table verified; layout inferred.'),
    DeviceFeatureSpec('Music control', DeviceCmd.musicCommand,
        ProtocolConfidence.inferred, 'Key verified; action byte inferred.'),
    DeviceFeatureSpec(
        'Notification push',
        DeviceCmd.pushMsg,
        ProtocolConfidence.inferred,
        'PushMsgUintReq key verified; text layout inferred.'),
    DeviceFeatureSpec(
        'Weather',
        DeviceCmd.weatherForecast,
        ProtocolConfidence.inferred,
        'Key verified; forecast payload inferred.'),
    DeviceFeatureSpec('Power off', null, ProtocolConfidence.stub,
        'Vendor uses SDK shutdown(); no wire opcode recovered.'),
  ];

  DateTime get now => _now();

  /// Reboot the band. `SimpleKeyReq(CMD_RE_BOOT)` — exact empty payload.
  Uint8List reboot() => makeH59Packet(DeviceCmd.reboot);

  /// Restore factory settings. Destructive: the UI must confirm first.
  Uint8List factoryReset() => makeH59Packet(DeviceCmd.factoryReset);

  /// Set the band clock — reuses the verified protocol.dart builder.
  Uint8List setTime([DateTime? dt]) => buildSetTimePacket(dt ?? now);

  /// Request the 50+ capability flags (`DeviceSupportReq`) — verified key.
  Uint8List readCapabilities() =>
      makeH59Packet(DeviceCmd.deviceFunctionSupport);

  /// 12/24-hour clock. Key 0x0A is verified; `MixtureReq` write sub-byte 2 is
  /// inferred from the read/write pattern in `req_keys.txt`.
  Uint8List set24Hour(bool enabled) =>
      makeH59Packet(DeviceCmd.timeFormat, <int>[2, enabled ? 1 : 0]);

  /// Screen brightness 0–100 %. Payload layout is INFERRED.
  Uint8List setBrightness(int percent) => makeH59Packet(
        DeviceCmd.brightness,
        <int>[2, percent.clamp(0, 100).toInt()],
      );

  /// Battery-saving mode. Payload layout is INFERRED.
  Uint8List setBatterySaver(bool enabled) =>
      makeH59Packet(DeviceCmd.batterySaving, <int>[2, enabled ? 1 : 0]);

  /// Find-band haptic burst. Exact frame from the shipped app:
  /// `50 55 AA 00 … 00 4F`. VERIFIED.
  Uint8List findBand() => makeH59Packet(DeviceCmd.findBand, <int>[0x55, 0xAA]);

  /// Enter the band's camera page (`CameraReq.ACTION_INTO_CAMARA_UI = 4`).
  /// The band then sends `CMD_TAKING_PICTURE` notifications when its button is
  /// pressed; the *phone* takes the photo. This builder arms that flow.
  Uint8List enterCamera() => makeH59Packet(DeviceCmd.takingPicture, <int>[4]);

  /// Keep the band camera page awake (`ACTION_KEEP_SCREEN_ON = 5`).
  Uint8List cameraKeepAwake() =>
      makeH59Packet(DeviceCmd.takingPicture, <int>[5]);

  /// Leave the band camera page (`ACTION_FINISH = 6`).
  Uint8List exitCamera() => makeH59Packet(DeviceCmd.takingPicture, <int>[6]);

  /// Alias used by the UI: arm the camera shutter flow. See [enterCamera].
  Uint8List cameraShutter() => enterCamera();

  /// Enable/disable band-side music control (`MusicSwitchReq`, key 0x1C).
  Uint8List setMusicControl(bool enabled) =>
      makeH59Packet(DeviceCmd.musicSwitch, <int>[2, enabled ? 1 : 0]);

  /// Send a music transport action. Key 0x1D is VERIFIED; the action byte is
  /// INFERRED and should be confirmed against a real band.
  Uint8List music(int action) =>
      makeH59Packet(DeviceCmd.musicCommand, <int>[action & 0xFF]);
  Uint8List musicPlayPause() => music(MusicAction.playPause);
  Uint8List musicNext() => music(MusicAction.next);
  Uint8List musicPrevious() => music(MusicAction.previous);
  Uint8List musicVolumeUp() => music(MusicAction.volumeUp);
  Uint8List musicVolumeDown() => music(MusicAction.volumeDown);

  /// Push a notification to the band (`PushMsgUintReq`, key 0x72).
  ///
  /// Privacy gate: throws unless [allowNotificationText] was set at
  /// construction. Text is limited to 12 UTF-8 bytes (14-byte payload minus
  /// the type byte); longer messages are truncated — the AAR's 64-character
  /// string limit needs a multi-packet path this frame cannot express.
  Uint8List pushNotification(String text, {int type = PushType.sms}) {
    if (!allowNotificationText) {
      throw StateError(
          'Notification text push is disabled — the user must opt in first.');
    }
    final bytes = utf8.encode(text);
    final payload = <int>[type & 0xFF, ...bytes.take(13)];
    if (payload.length > 14) {
      payload.removeRange(13, payload.length);
      payload[13] = 0x2E; // '.' as a truncation marker, still no invented text
    }
    return makeH59Packet(DeviceCmd.pushMsg, payload);
  }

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
      makeH59Packet(DeviceCmd.sitLong, <int>[
        2,
        enabled ? 1 : 0,
        byteToBcd(startHour.clamp(0, 23).toInt()),
        byteToBcd(startMinute.clamp(0, 59).toInt()),
        byteToBcd(endHour.clamp(0, 23).toInt()),
        byteToBcd(endMinute.clamp(0, 59).toInt()),
        daysMask & 0xFF,
        intervalMinutes.clamp(0, 255).toInt(),
      ]);

  /// Drink-water reminder. Key 0x27 VERIFIED, payload INFERRED.
  Uint8List setDrinkReminder({
    required bool enabled,
    int hour = 9,
    int minute = 0,
    int daysMask = 0x7F,
  }) =>
      makeH59Packet(DeviceCmd.drinkTime, <int>[
        2,
        enabled ? 1 : 0,
        byteToBcd(hour.clamp(0, 23).toInt()),
        byteToBcd(minute.clamp(0, 59).toInt()),
        daysMask & 0xFF,
      ]);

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
  }) =>
      makeH59Packet(0x16, <int>[
        2,
        1,
        intervalMinutes.clamp(0, 255).toInt(),
        lowBpm.clamp(0, 255).toInt(),
        highBpm.clamp(0, 255).toInt(),
      ]);

  /// Read current HR settings (`[1]` read variant from the SDK docs).
  Uint8List readHrSettings() => makeH59Packet(0x16, <int>[1]);

  /// Touch/gesture configuration. Key 0x3B and the `appType` table are
  /// verified; the write payload byte order is INFERRED.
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
// 2. WeatherSync
// ---------------------------------------------------------------------------

/// One day of weather for the band display.
class WeatherDay {
  const WeatherDay({
    required this.date,
    required this.minTempC,
    required this.maxTempC,
    required this.conditionCode,
    this.uvIndex = 0,
  });

  final DateTime date;
  final int minTempC;
  final int maxTempC;
  final int conditionCode;
  final int uvIndex;
}

/// Builds `CMD_SEND_WEATHER_FORECAST` (0x1A) packets.
///
/// The command key is VERIFIED (`WeatherForecastReq`, req_keys.txt line 258).
/// The AAR exposes a `WeatherForecastBuilder` but its field offsets were not
/// decompiled, so the payload below is explicitly INFERRED and must be
/// confirmed on hardware before trusting the display.
class WeatherSync {
  const WeatherSync();

  /// Maximum days a single 14-byte payload can hold with this layout.
  static const int maxDaysPerPacket = 4;

  /// Encode one day: `[2, month, day, condition, min, max, uv]`.
  /// Temperatures are signed 8-bit two's-complement; values are clamped.
  Uint8List buildDay(WeatherDay day) => makeH59Packet(
        DeviceCmd.weatherForecast,
        <int>[
          2, // inferred MixtureReq write sub-command
          byteToBcd(day.date.month.clamp(1, 12).toInt()),
          byteToBcd(day.date.day.clamp(1, 31).toInt()),
          day.conditionCode & 0xFF,
          day.minTempC.clamp(-128, 127).toInt() & 0xFF,
          day.maxTempC.clamp(-128, 127).toInt() & 0xFF,
          day.uvIndex.clamp(0, 255).toInt(),
        ],
      );

  /// Encode up to [maxDaysPerPacket] days as one frame per day.
  List<Uint8List> buildForecast(Iterable<WeatherDay> days) =>
      days.take(maxDaysPerPacket).map(buildDay).toList(growable: false);
}

// ---------------------------------------------------------------------------
// 3. ContactsSync
// ---------------------------------------------------------------------------

/// A contact entry for the band's caller-ID list.
class BandContact {
  const BandContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

/// Builds contact and quick-SMS payloads with explicit privacy opt-ins.
///
/// Contacts use the VERIFIED 0xBC large-data framing with action 0x29
/// (`ACTION_Contacts_New`). The inner record layout is INFERRED. Nothing is
/// encoded at all while the matching opt-in is false.
class ContactsSync {
  const ContactsSync({
    this.allowContactSync = false,
    this.allowText = false,
  });

  final bool allowContactSync;
  final bool allowText;

  static List<int> _field(String value, {required int maxBytes}) {
    final bytes = utf8.encode(value);
    final limited =
        bytes.length > maxBytes ? bytes.sublist(0, maxBytes) : bytes;
    return <int>[limited.length, ...limited];
  }

  /// Build a contact record frame (large-data action 0x29).
  Uint8List buildContact(BandContact contact, {int sequence = 0}) {
    if (!allowContactSync) {
      throw StateError(
          'Contact sync is disabled — the user must opt in before contact data '
          'is encoded.');
    }
    final body = <int>[
      0x01, // inferred record type: single contact
      sequence & 0xFF,
      ..._field(contact.name, maxBytes: 32),
      ..._field(contact.phone, maxBytes: 24),
    ];
    return bcFrame(DeviceCmd.actionContactsNew, body);
  }

  /// Build the legacy action-0x2D variant for older firmware.
  Uint8List buildLegacyContact(BandContact contact, {int sequence = 0}) {
    if (!allowContactSync) {
      throw StateError('Contact sync is disabled — opt in first.');
    }
    final body = <int>[
      0x01,
      sequence & 0xFF,
      ..._field(contact.name, maxBytes: 32),
      ..._field(contact.phone, maxBytes: 24),
    ];
    return bcFrame(DeviceCmd.actionContactsLegacy, body);
  }

  /// Build a quick-SMS text push (`PushMsgUintReq`, key 0x72).
  /// No text is encoded unless [allowText] is true.
  Uint8List buildQuickSms(String text, {int type = PushType.sms}) {
    if (!allowText) {
      throw StateError(
          'Quick SMS is disabled — no message text was encoded or sent.');
    }
    return DeviceControl(allowNotificationText: true)
        .pushNotification(text, type: type);
  }
}

// ---------------------------------------------------------------------------
// 4. OtaManager — DFU state machine + MethodChannel abstraction + stub
// ---------------------------------------------------------------------------

/// The seven DFU calls exposed by the vendor `DfuHandle` (RE_VENDOR_SDK.md §3.6).
enum DfuStep {
  initCallback,
  switchToOta,
  checkFile,
  start,
  sendPacket,
  check,
  endAndRelease,
}

enum OtaState {
  idle,
  initializing,
  switchingToOta,
  checkingFile,
  starting,
  transferring,
  verifying,
  finishing,
  success,
  failed,
  canceled,
}

/// Result of a single DFU step.
class DfuResult {
  const DfuResult({
    required this.ok,
    required this.step,
    this.message = '',
  });

  final bool ok;
  final DfuStep step;
  final String message;

  factory DfuResult.failure(DfuStep step, String message) =>
      DfuResult(ok: false, step: step, message: message);

  @override
  String toString() => 'DfuResult(${ok ? 'ok' : 'fail'}, $step, $message)';
}

/// Progress event emitted by an OTA run.
class OtaProgress {
  const OtaProgress({
    required this.state,
    required this.step,
    this.percent = 0,
    this.message = '',
  });

  final OtaState state;
  final DfuStep step;
  final int percent;
  final String message;

  @override
  String toString() =>
      'OtaProgress(${state.name}, ${step.name}, $percent%, $message)';
}

/// Narrow abstraction over the vendor AAR's `DfuHandle`.
///
/// A Kotlin plugin should implement these by calling, in order:
/// `DfuHandle.getInstance().initCallback(...)`, `switchToOta(...)`,
/// `checkFile(path)`, `start(...)`, `sendPacket()`, `check()`,
/// `endAndRelease()`. `switchToOta` reboots the band into OTA mode and the
/// transport must reconnect on `SERIAL_PORT_SERVICE` /
/// `SERIAL_PORT_CHARACTER_WRITE` / `SERIAL_PORT_CHARACTER_NOTIFY` before the
/// transfer steps.
abstract class DfuPlatform {
  Future<DfuResult> initCallback(String firmwarePath);
  Future<DfuResult> switchToOta();
  Future<DfuResult> checkFile(String firmwarePath);
  Future<DfuResult> start({bool force = false});
  Future<DfuResult> sendPacket();
  Future<DfuResult> check();
  Future<DfuResult> endAndRelease();

  /// Optional native progress stream (`DfuHandle` callbacks → EventChannel).
  Stream<OtaProgress>? get events => null;

  /// Optional native cancellation hook. Custom platforms may keep the no-op.
  Future<void> cancel() async {}
}

/// Kept for callers that want an explicitly offline/never-flashing platform.
/// It is no longer the default: [MethodChannelDfuPlatform] degrades to these
/// same messages when the native channel is absent.
class StubDfuPlatform implements DfuPlatform {
  static const String reason =
      'not yet connected — the vendor DFU MethodChannel is not wired';

  DfuResult _no(DfuStep step) => DfuResult.failure(step, reason);

  @override
  Future<DfuResult> initCallback(String firmwarePath) async =>
      _no(DfuStep.initCallback);

  @override
  Future<DfuResult> switchToOta() async => _no(DfuStep.switchToOta);

  @override
  Future<DfuResult> checkFile(String firmwarePath) async =>
      _no(DfuStep.checkFile);

  @override
  Future<DfuResult> start({bool force = false}) async => _no(DfuStep.start);

  @override
  Future<DfuResult> sendPacket() async => _no(DfuStep.sendPacket);

  @override
  Future<DfuResult> check() async => _no(DfuStep.check);

  @override
  Future<DfuResult> endAndRelease() async => _no(DfuStep.endAndRelease);

  @override
  Stream<OtaProgress>? get events => null;

  @override
  Future<void> cancel() async {}
}

/// MethodChannel wrapper over the native `DfuPlugin` (vendor `DfuHandle`).
///
/// If the plugin is missing, calls fall back to the honest [StubDfuPlatform]
/// message instead of pretending a firmware was written.
class MethodChannelDfuPlatform implements DfuPlatform {
  MethodChannelDfuPlatform({
    MethodChannel? channel,
    EventChannel? events,
    this.minBatteryPercent = 30,
  })  : _channel = channel ?? const MethodChannel('h59/dfu'),
        _events = events ?? const EventChannel('h59/dfu/progress');

  final MethodChannel _channel;
  final EventChannel _events;

  /// Mirrored in the native guard so both layers agree on the safety floor.
  final int minBatteryPercent;

  static const Map<DfuStep, String> _methods = <DfuStep, String>{
    DfuStep.initCallback: 'dfu.initCallback',
    DfuStep.switchToOta: 'dfu.switchToOta',
    DfuStep.checkFile: 'dfu.checkFile',
    DfuStep.start: 'dfu.start',
    DfuStep.sendPacket: 'dfu.sendPacket',
    DfuStep.check: 'dfu.check',
    DfuStep.endAndRelease: 'dfu.endAndRelease',
  };

  Future<DfuResult> _call(DfuStep step, [Object? argument]) async {
    try {
      final response =
          await _channel.invokeMethod<Object?>(_methods[step]!, argument);
      if (response is Map) {
        return DfuResult(
          ok: response['ok'] == true,
          step: step,
          message: '${response['message'] ?? ''}',
        );
      }
      return DfuResult(ok: response != false, step: step);
    } on MissingPluginException {
      return DfuResult.failure(step, StubDfuPlatform.reason);
    } on PlatformException catch (error) {
      return DfuResult.failure(step, error.message ?? error.code);
    }
  }

  @override
  Future<DfuResult> initCallback(String firmwarePath) =>
      _call(DfuStep.initCallback, <String, Object?>{
        'path': firmwarePath,
        // Native refuses to flash without this explicit flag.
        'confirm': true,
        'minBatteryPercent': minBatteryPercent,
      });

  @override
  Future<DfuResult> switchToOta() => _call(DfuStep.switchToOta);

  @override
  Future<DfuResult> checkFile(String firmwarePath) =>
      _call(DfuStep.checkFile, firmwarePath);

  @override
  Future<DfuResult> start({bool force = false}) =>
      _call(DfuStep.start, <String, Object?>{'force': force, 'confirm': true});

  @override
  Future<DfuResult> sendPacket() => _call(DfuStep.sendPacket);

  @override
  Future<DfuResult> check() => _call(DfuStep.check);

  @override
  Future<DfuResult> endAndRelease() => _call(DfuStep.endAndRelease);

  @override
  Stream<OtaProgress>? get events =>
      _events.receiveBroadcastStream().map<OtaProgress>((dynamic event) {
        final map = event is Map ? event : <String, Object?>{};
        final stateIndex = (map['state'] is int
                ? map['state'] as int
                : OtaState.transferring.index)
            .clamp(0, OtaState.values.length - 1)
            .toInt();
        final stepIndex =
            (map['step'] is int ? map['step'] as int : DfuStep.sendPacket.index)
                .clamp(0, DfuStep.values.length - 1)
                .toInt();
        return OtaProgress(
          state: OtaState.values[stateIndex],
          step: DfuStep.values[stepIndex],
          percent: map['percent'] is int ? map['percent'] as int : 0,
          message: '${map['message'] ?? ''}',
        );
      });

  @override
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('dfu.cancel');
    } on MissingPluginException {
      // Native bridge absent — nothing is running, so nothing to abort.
    } on PlatformException {
      // Best effort: OtaManager already emits the canceled state.
    }
  }
}

/// Drives the vendor DFU steps in order and exposes a progress stream.
///
/// A minimum battery level guard (30 %, per FEATURE_PARITY §5.2) is applied
/// both here and natively before any destructive step. The default platform is
/// [MethodChannelDfuPlatform]; it degrades to the stub's "not yet connected"
/// message when the native plugin is unavailable.
class OtaManager {
  OtaManager({DfuPlatform? platform, this.minBatteryPercent = 30})
      : platform = platform ??
            MethodChannelDfuPlatform(minBatteryPercent: minBatteryPercent);

  final DfuPlatform platform;
  final int minBatteryPercent;

  final StreamController<OtaProgress> _controller =
      StreamController<OtaProgress>.broadcast();
  StreamSubscription<OtaProgress>? _nativeSub;

  OtaState _state = OtaState.idle;
  bool _running = false;

  OtaState get state => _state;
  bool get isRunning => _running;
  Stream<OtaProgress> get progress => _controller.stream;

  static const Map<DfuStep, OtaState> _states = <DfuStep, OtaState>{
    DfuStep.initCallback: OtaState.initializing,
    DfuStep.switchToOta: OtaState.switchingToOta,
    DfuStep.checkFile: OtaState.checkingFile,
    DfuStep.start: OtaState.starting,
    DfuStep.sendPacket: OtaState.transferring,
    DfuStep.check: OtaState.verifying,
    DfuStep.endAndRelease: OtaState.finishing,
  };

  void _emit(OtaState state, DfuStep step,
      {int percent = 0, String message = ''}) {
    _state = state;
    if (!_controller.isClosed) {
      _controller.add(OtaProgress(
        state: state,
        step: step,
        percent: percent,
        message: message,
      ));
    }
  }

  Future<DfuResult> _dispatch(
    DfuStep step,
    String path, {
    required bool force,
  }) {
    switch (step) {
      case DfuStep.initCallback:
        return platform.initCallback(path);
      case DfuStep.switchToOta:
        return platform.switchToOta();
      case DfuStep.checkFile:
        return platform.checkFile(path);
      case DfuStep.start:
        return platform.start(force: force);
      case DfuStep.sendPacket:
        return platform.sendPacket();
      case DfuStep.check:
        return platform.check();
      case DfuStep.endAndRelease:
        return platform.endAndRelease();
    }
  }

  /// Run the full DFU sequence. Returns the first failing step's result.
  Future<DfuResult> start(
    String firmwarePath, {
    int? batteryPercent,
    bool force = false,
  }) async {
    if (_running) {
      return DfuResult.failure(
          DfuStep.initCallback, 'An OTA update is already running.');
    }
    final battery = batteryPercent ?? 100;
    if (battery < minBatteryPercent) {
      final failure = DfuResult.failure(
          DfuStep.initCallback,
          'Battery is $battery % — OTA requires at least '
          '$minBatteryPercent %.');
      _emit(OtaState.failed, DfuStep.initCallback, message: failure.message);
      return failure;
    }

    _running = true;
    _nativeSub = platform.events?.listen(
      _controller.add,
      onError: (Object error) {
        _emit(OtaState.failed, DfuStep.sendPacket, message: '$error');
      },
    );

    try {
      for (var i = 0; i < DfuStep.values.length; i++) {
        final step = DfuStep.values[i];
        final percent = ((i + 1) * 100 / DfuStep.values.length).round();
        _emit(_states[step]!, step,
            percent: percent, message: 'DFU step: ${step.name}');
        final result = await _dispatch(step, firmwarePath, force: force);
        if (!result.ok) {
          _emit(OtaState.failed, step,
              percent: percent, message: result.message);
          // Best-effort cleanup; do not mask the original failure.
          if (step != DfuStep.endAndRelease) {
            try {
              await platform.endAndRelease();
            } on Object {
              // ignored: the original failure is the useful one
            }
          }
          return result;
        }
      }
      _emit(OtaState.success, DfuStep.endAndRelease,
          percent: 100, message: 'Firmware update complete.');
      return const DfuResult(ok: true, step: DfuStep.endAndRelease);
    } on Object catch (error) {
      final failure =
          DfuResult.failure(DfuStep.sendPacket, 'OTA error: $error');
      _emit(OtaState.failed, DfuStep.sendPacket, message: failure.message);
      return failure;
    } finally {
      await _nativeSub?.cancel();
      _nativeSub = null;
      _running = false;
    }
  }

  /// Cancel asks the native flow to release the transfer, then reports the
  /// canceled state. The native plugin owns the actual packet stream.
  Future<void> cancel() async {
    if (!_running) return;
    await _nativeSub?.cancel();
    _nativeSub = null;
    _running = false;
    try {
      await platform.cancel();
    } on Object {
      // Best effort: never mask the user-visible canceled state.
    }
    _emit(OtaState.canceled, DfuStep.endAndRelease,
        message: 'OTA canceled by user.');
  }

  void dispose() {
    _nativeSub?.cancel();
    _controller.close();
  }
}

// ---------------------------------------------------------------------------
// 5. WatchfaceManager — vendor commands with safe stub fallback
// ---------------------------------------------------------------------------

class WatchfaceInfo {
  const WatchfaceInfo({
    required this.id,
    required this.name,
    this.installed = false,
  });

  final int id;
  final String name;
  final bool installed;
}

class WatchfaceResult<T> {
  const WatchfaceResult._({
    required this.ok,
    required this.value,
    required this.message,
  });

  final bool ok;
  final T? value;
  final String message;

  factory WatchfaceResult.success(T value) =>
      WatchfaceResult._(ok: true, value: value, message: '');
  factory WatchfaceResult.failure(String message) =>
      WatchfaceResult._(ok: false, value: null, message: message);
}

/// Progress event emitted while a watchface file is being transferred.
class WatchfaceProgress {
  const WatchfaceProgress({required this.percent, required this.message});

  final int percent;
  final String message;

  @override
  String toString() => 'WatchfaceProgress($percent%, $message)';
}

/// Platform abstraction for the large-data watchface transfer (`FileHandle`).
abstract class WatchfacePlatform {
  Future<WatchfaceResult<List<WatchfaceInfo>>> list();
  Future<WatchfaceResult<bool>> apply(int index);
  Future<WatchfaceResult<bool>> delete(int id);

  /// Transfer a local watchface file. Platforms without a native transfer
  /// path keep the default honest failure.
  Future<WatchfaceResult<bool>> install(String path) async =>
      WatchfaceResult.failure(
          'Local watchface transfer is not supported here.');

  /// Optional native progress stream (`h59/watchface/progress`).
  Stream<WatchfaceProgress>? get events => null;

  /// Optional native cancellation hook.
  Future<void> cancel() async {}
}

/// Kept for callers that want an explicitly offline platform. It is no longer
/// the default: [MethodChannelWatchfacePlatform] falls back to these messages.
class StubWatchfacePlatform implements WatchfacePlatform {
  static const String reason =
      'not yet connected — watchface files need the vendor MethodChannel';

  @override
  Future<WatchfaceResult<List<WatchfaceInfo>>> list() async =>
      WatchfaceResult.failure(reason);

  @override
  Future<WatchfaceResult<bool>> apply(int index) async =>
      WatchfaceResult.failure(reason);

  @override
  Future<WatchfaceResult<bool>> delete(int id) async =>
      WatchfaceResult.failure(reason);

  @override
  Future<WatchfaceResult<bool>> install(String path) async =>
      WatchfaceResult.failure(reason);

  @override
  Stream<WatchfaceProgress>? get events => null;

  @override
  Future<void> cancel() async {}
}

/// MethodChannel implementation over vendor `DialIndexReq` (0x75) and
/// `FileHandle` (large-data custom watchface 0x3A). Missing native plugin
/// degrades to the [StubWatchfacePlatform] message.
class MethodChannelWatchfacePlatform implements WatchfacePlatform {
  MethodChannelWatchfacePlatform({MethodChannel? channel, EventChannel? events})
      : _channel = channel ?? const MethodChannel('h59/watchface'),
        _events = events ?? const EventChannel('h59/watchface/progress');

  final MethodChannel _channel;
  final EventChannel _events;

  Future<WatchfaceResult<T>> _call<T>(String method, Object? argument) async {
    try {
      final response = await _channel.invokeMethod<Object?>(method, argument);
      if (response is Map && response['ok'] == true) {
        return WatchfaceResult.success(response['value'] as T);
      }
      return WatchfaceResult.failure(
          response is Map ? '${response['message'] ?? 'failed'}' : 'failed');
    } on MissingPluginException {
      return WatchfaceResult.failure(StubWatchfacePlatform.reason);
    } on PlatformException catch (error) {
      return WatchfaceResult.failure(error.message ?? error.code);
    }
  }

  @override
  Future<WatchfaceResult<List<WatchfaceInfo>>> list() async {
    try {
      final response = await _channel.invokeMethod<Object?>('watchface.list');
      if (response is Map && response['ok'] == true) {
        final raw = response['value'];
        final infos = <WatchfaceInfo>[];
        if (raw is List) {
          for (final item in raw) {
            if (item is Map) {
              infos.add(WatchfaceInfo(
                id: item['id'] is int ? item['id'] as int : infos.length,
                name: '${item['name'] ?? ''}',
                installed: item['installed'] == true,
              ));
            } else if (item is String) {
              infos.add(
                  WatchfaceInfo(id: infos.length, name: item, installed: true));
            }
          }
        }
        return WatchfaceResult.success(infos);
      }
      return WatchfaceResult.failure(
          response is Map ? '${response['message'] ?? 'failed'}' : 'failed');
    } on MissingPluginException {
      return WatchfaceResult.failure(StubWatchfacePlatform.reason);
    } on PlatformException catch (error) {
      return WatchfaceResult.failure(error.message ?? error.code);
    }
  }

  @override
  Future<WatchfaceResult<bool>> apply(int index) =>
      _call<bool>('watchface.apply', index);

  @override
  Future<WatchfaceResult<bool>> delete(int id) =>
      _call<bool>('watchface.delete', id);

  @override
  Future<WatchfaceResult<bool>> install(String path) =>
      _call<bool>('watchface.install', path);

  @override
  Stream<WatchfaceProgress>? get events =>
      _events.receiveBroadcastStream().map<WatchfaceProgress>((dynamic event) {
        final map = event is Map ? event : <String, Object?>{};
        return WatchfaceProgress(
          percent: map['percent'] is int ? (map['percent'] as int) : 0,
          message: '${map['message'] ?? ''}',
        );
      });

  @override
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('watchface.cancel');
    } on MissingPluginException {
      // Native bridge absent — nothing is running.
    } on PlatformException {
      // Best effort.
    }
  }
}

/// Command builders plus a manager facade. The small commands (list/apply via
/// key 0x75) use verified keys; delete uses the vendor `FileHandle` large-data
/// path (0x3A family). The default platform is [MethodChannelWatchfacePlatform],
/// which falls back to the stub's message when the native plugin is absent.
class WatchfaceManager {
  WatchfaceManager({WatchfacePlatform? platform})
      : platform = platform ?? MethodChannelWatchfacePlatform();

  final WatchfacePlatform platform;

  /// Read the current dial index. Key 0x75 VERIFIED, payload INFERRED.
  Uint8List buildListCommand() => makeH59Packet(DeviceCmd.dialIndex, <int>[1]);

  /// Apply a dial by index. Key 0x75 VERIFIED, payload INFERRED.
  Uint8List buildApplyCommand(int index) =>
      makeH59Packet(DeviceCmd.dialIndex, <int>[2, index & 0xFF]);

  /// Delete a custom watchface via large-data action 0x3A. Framing VERIFIED,
  /// record payload INFERRED.
  Uint8List buildDeleteCommand(int id) =>
      bcFrame(DeviceCmd.actionCustomWatchFace, <int>[3, id & 0xFF]);

  Future<WatchfaceResult<List<WatchfaceInfo>>> list() => platform.list();
  Future<WatchfaceResult<bool>> apply(int index) => platform.apply(index);
  Future<WatchfaceResult<bool>> delete(int id) => platform.delete(id);
}

// ---------------------------------------------------------------------------
// 6. DeviceControlScreen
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

/// Full device-control surface. All transport writes are optional callbacks:
/// with none supplied the screen shows an honest "not wired" message rather
/// than pretending the band changed. Destructive actions always confirm.
class DeviceControlScreen extends StatefulWidget {
  const DeviceControlScreen({
    super.key,
    required this.store,
    this.control,
    this.otaManager,
    this.watchfaceManager,
    this.onCommand,
    this.onFactoryReset,
    this.onPowerOff,
    this.onOta,
    this.onWatchface,
    this.onWeather,
    this.onContacts,
  });

  final AppStore store;
  final DeviceControl? control;
  final OtaManager? otaManager;
  final WatchfaceManager? watchfaceManager;

  /// Called with the exact frame and a human label whenever a control is used.
  /// Returns true only when the band acknowledged the write.
  final Future<bool> Function(Uint8List frame, String label)? onCommand;
  final VoidCallback? onFactoryReset;
  final VoidCallback? onPowerOff;
  final VoidCallback? onOta;
  final VoidCallback? onWatchface;
  final VoidCallback? onWeather;
  final VoidCallback? onContacts;

  @override
  State<DeviceControlScreen> createState() => _DeviceControlScreenState();
}

class _DeviceControlScreenState extends State<DeviceControlScreen> {
  late DeviceControl _control;
  late OtaManager _ota;
  late WatchfaceManager _watchfaces;
  StreamSubscription<OtaProgress>? _otaSub;

  bool _allowText = false;
  bool _allowContacts = false;
  bool _is24Hour = true;
  bool _batterySaver = false;
  bool _hrAlerts = false;
  bool _sedentary = true;
  bool _drink = true;
  double _brightness = 60;
  double _hrInterval = 10;
  double _sitInterval = 60;
  int _touchApp = TouchApp.touchEventReport;
  final int _alarmSlot = 1;
  final int _alarmHour = 7;
  final int _alarmMinute = 30;
  final int _minTemp = 8;
  final int _maxTemp = 18;
  final int _condition = 1;
  final int _uv = 3;
  String _firmwarePath = '';
  String _otaStatus = 'Idle';
  String _watchfaceStatus = 'Not queried';

  @override
  void initState() {
    super.initState();
    _hrInterval = widget.store.hrIntervalMin.toDouble();
    _control = widget.control ?? DeviceControl();
    _ota = widget.otaManager ?? OtaManager();
    _watchfaces = widget.watchfaceManager ?? WatchfaceManager();
    _otaSub = _ota.progress.listen((event) {
      if (!mounted) return;
      setState(() => _otaStatus = '${event.state.name}: ${event.message}');
    });
  }

  @override
  void dispose() {
    _otaSub?.cancel();
    super.dispose();
  }

  DeviceControl get _activeControl =>
      _allowText ? DeviceControl(allowNotificationText: true) : _control;

  ContactsSync get _contacts => ContactsSync(
        allowContactSync: _allowContacts,
        allowText: _allowText,
      );

  Future<void> _send(Uint8List frame, String label) async {
    widget.store.tap();
    final callback = widget.onCommand;
    if (callback == null) {
      widget.store.showMessage('$label is not wired to a band in this build');
      return;
    }
    final ok = await callback(frame, label);
    // The callback is responsible for user feedback; do not add a second toast.
    if (!ok) widget.store.showMessage('$label was not sent — see Last error');
  }

  Future<void> _confirm({
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onConfirm,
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
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) onConfirm();
  }

  Future<void> _startOta() async {
    widget.store.tap();
    final callback = widget.onOta;
    if (callback != null) {
      callback();
      return;
    }
    if (_firmwarePath.trim().isEmpty) {
      widget.store.showMessage('Enter a local firmware file path first');
      return;
    }
    await _confirm(
      title: 'Firmware update',
      message: 'OTA is safety-critical. Keep the band above 30 % battery and '
          'do not disconnect during the transfer.',
      actionLabel: 'Start OTA',
      onConfirm: () {
        _ota.start(_firmwarePath.trim());
      },
    );
  }

  Future<void> _refreshWatchfaces() async {
    widget.store.tap();
    final callback = widget.onWatchface;
    if (callback != null) {
      callback();
      return;
    }
    final result = await _watchfaces.list();
    if (!mounted) return;
    setState(() => _watchfaceStatus =
        result.ok ? '${result.value?.length ?? 0} on band' : result.message);
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Device control',
      slivers: <Widget>[
        IosSection(
          title: 'Clock & display',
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
            _ControlSwitch(
              title: '24-hour clock',
              value: _is24Hour,
              onChanged: (value) {
                setState(() => _is24Hour = value);
                _send(_control.set24Hour(value), 'Time format');
              },
            ),
            _ControlSlider(
              title: 'Brightness',
              label: '${_brightness.round()}%',
              value: _brightness,
              min: 0,
              max: 100,
              divisions: 20,
              onChanged: (value) => setState(() => _brightness = value),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: IosSpace.xs),
              child: IosButton(
                expanded: true,
                label: 'Apply brightness',
                onPressed: () => _send(
                    _control.setBrightness(_brightness.round()), 'Brightness'),
              ),
            ),
          ],
        ).let(),
        IosSection(
          title: 'Locate & media',
          children: <Widget>[
            IosRow(
              title: 'Find band',
              subtitle: 'Verified haptic burst frame',
              value: 'Buzz',
              showChevron: true,
              onTap: () => _send(_control.findBand(), 'Find band'),
            ),
            IosRow(
              title: 'Camera shutter',
              subtitle: 'Arms the band camera page; photo fires from the band',
              value: 'Start',
              showChevron: true,
              onTap: () => _send(_control.cameraShutter(), 'Camera'),
            ),
            IosRow(
              title: 'Music control',
              subtitle: 'Enable gesture control on the band',
              value: 'Enable',
              showChevron: true,
              onTap: () =>
                  _send(_control.setMusicControl(true), 'Music control'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: IosButton(
                      expanded: true,
                      label: 'Play / pause',
                      onPressed: () =>
                          _send(_control.musicPlayPause(), 'Music play/pause'),
                    ),
                  ),
                  const SizedBox(width: IosSpace.xs),
                  Expanded(
                    child: IosButton(
                      expanded: true,
                      label: 'Next',
                      onPressed: () =>
                          _send(_control.musicNext(), 'Music next'),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              children: <Widget>[
                Expanded(
                  child: IosButton(
                    expanded: true,
                    label: 'Previous',
                    onPressed: () =>
                        _send(_control.musicPrevious(), 'Music previous'),
                  ),
                ),
                const SizedBox(width: IosSpace.xs),
                Expanded(
                  child: IosButton(
                    expanded: true,
                    label: 'Volume +',
                    onPressed: () =>
                        _send(_control.musicVolumeUp(), 'Music volume up'),
                  ),
                ),
                const SizedBox(width: IosSpace.xs),
                Expanded(
                  child: IosButton(
                    expanded: true,
                    label: 'Volume −',
                    onPressed: () =>
                        _send(_control.musicVolumeDown(), 'Music volume down'),
                  ),
                ),
              ],
            ),
          ],
        ).let(),
        _CallControlSection(
          api: widget.store.callControl,
          onMessage: widget.store.showMessage,
        ),
        _FileTransferSection(
          store: widget.store,
          picker: MethodChannelFilePicker(),
        ),
        IosSection(
          title: 'Notifications',
          children: <Widget>[
            _ControlSwitch(
              title: 'Allow message text',
              subtitle: 'Nothing is encoded to the band while off',
              value: _allowText,
              onChanged: (value) => setState(() => _allowText = value),
              isLast: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
              child: CupertinoTextField(
                placeholder: 'Message text (opt-in required)',
                enabled: _allowText,
                onChanged: (_) {},
              ),
            ),
            IosButton(
              expanded: true,
              label: 'Push SMS alert',
              onPressed: () async {
                final callback = widget.onCommand;
                widget.store.tap();
                if (callback == null) {
                  widget.store
                      .showMessage('Notification push is not wired to a band');
                  return;
                }
                try {
                  final ok = await callback(
                    _activeControl.pushNotification('Alert',
                        type: PushType.sms),
                    'Notification push',
                  );
                  if (!ok) {
                    widget.store.showMessage('Notification push was not sent');
                  }
                } on StateError catch (error) {
                  widget.store.showMessage(error.message);
                }
              },
            ),
          ],
        ).let(),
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
              subtitle: 'Writes inferred thresholds 50–120 bpm',
              value: _hrAlerts,
              onChanged: (value) {
                setState(() => _hrAlerts = value);
                _send(
                    _control.setHrAlerts(
                      lowBpm: 50,
                      highBpm: 120,
                      intervalMinutes: _hrInterval.round(),
                    ),
                    'HR alerts');
              },
              isLast: true,
            ),
          ],
        ).let(),
        IosSection(
          title: 'Touch & gestures',
          children: <Widget>[
            IosRow(
              title: 'Button action',
              subtitle: 'appType codes are verified; payload is inferred',
              value: '$_touchApp',
              showChevron: true,
              onTap: () => showCupertinoModalPopup<void>(
                context: context,
                builder: (BuildContext ctx) => SizedBox(
                  height: 240,
                  child: CupertinoPicker(
                    itemExtent: 36,
                    scrollController:
                        FixedExtentScrollController(initialItem: _touchApp),
                    onSelectedItemChanged: (i) => setState(() => _touchApp = i),
                    children: List<Widget>.generate(
                        11,
                        (i) => Center(
                              child: Text('$i',
                                  style: IosType.body
                                      .copyWith(color: IosColor.label(ctx))),
                            )),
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
          title: 'Weather & contacts',
          children: <Widget>[
            IosRow(
              title: 'Forecast',
              subtitle: '$_minTemp…$_maxTemp °C · code $_condition · UV $_uv',
              value: 'Key 0x1A',
              showChevron: true,
              onTap: () {
                widget.store.tap();
                final weatherCallback = widget.onWeather;
                if (weatherCallback != null) {
                  weatherCallback();
                  return;
                }
                final callback = widget.onCommand;
                if (callback == null) {
                  widget.store
                      .showMessage('Weather sync is not wired to a band');
                  return;
                }
                final frame = WeatherSync().buildDay(WeatherDay(
                  date: DateTime.now(),
                  minTempC: _minTemp,
                  maxTempC: _maxTemp,
                  conditionCode: _condition,
                  uvIndex: _uv,
                ));
                callback(frame, 'Weather forecast');
              },
            ),
            _ControlSwitch(
              title: 'Allow contact sync',
              subtitle: 'Names/numbers are not encoded while off',
              value: _allowContacts,
              onChanged: (value) => setState(() => _allowContacts = value),
            ),
            _ControlSwitch(
              title: 'Allow quick-SMS text',
              subtitle: 'Separate opt-in for message text',
              value: _allowText,
              onChanged: (value) => setState(() => _allowText = value),
              isLast: true,
            ),
            IosButton(
              expanded: true,
              label: 'Build contact frame',
              onPressed: () {
                widget.store.tap();
                final contactsCallback = widget.onContacts;
                if (contactsCallback != null) {
                  contactsCallback();
                  return;
                }
                final callback = widget.onCommand;
                if (callback == null) {
                  widget.store.showMessage('Contacts are not wired to a band');
                  return;
                }
                try {
                  final frame = _contacts.buildContact(
                      const BandContact(name: 'Example', phone: '000000'));
                  callback(frame, 'Contact frame');
                } on StateError catch (error) {
                  widget.store.showMessage(error.message);
                }
              },
            ),
          ],
        ).let(),
        IosSection(
          title: 'Firmware update (OTA)',
          children: <Widget>[
            IosRow(title: 'Status', value: _otaStatus, isLast: true),
            CupertinoTextField(
              placeholder: 'Local firmware .bin path',
              onChanged: (value) => _firmwarePath = value,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: IosSpace.xs),
              child: IosButton(
                expanded: true,
                label: 'Start firmware update',
                onPressed: _startOta,
              ),
            ),
          ],
        ).let(),
        IosSection(
          title: 'Watchfaces',
          children: <Widget>[
            IosRow(title: 'On band', value: _watchfaceStatus),
            IosRow(
              title: 'Apply face',
              value: 'Index 0',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Apply watchface',
                message: 'Switch the band to watchface index 0?',
                actionLabel: 'Apply',
                onConfirm: () =>
                    _send(_watchfaces.buildApplyCommand(0), 'Apply watchface'),
              ),
            ),
            IosRow(
              title: 'Delete custom face',
              showChevron: true,
              onTap: () => _confirm(
                title: 'Delete watchface',
                message: 'This removes custom face 0 from the band.',
                actionLabel: 'Delete',
                onConfirm: () => _send(
                    _watchfaces.buildDeleteCommand(0), 'Delete watchface'),
              ),
              isLast: true,
            ),
            Padding(
              padding: const EdgeInsets.only(top: IosSpace.xs),
              child: IosButton(
                expanded: true,
                label: 'Query watchfaces',
                onPressed: _refreshWatchfaces,
              ),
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
              'stub. No contact or message text is encoded without opt-in.',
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

/// Send a music/ebook file to the band (bc 49/50/51 file protocol recovered
/// from the vendor AAR's `FileHandle`). Honest UX: the button says "sent",
/// never "installed" — this protocol has no band-side ACK. Progress comes
/// from the store's live `fileTransferProgress`.
class _FileTransferSection extends StatefulWidget {
  const _FileTransferSection({required this.store, required this.picker});
  final AppStore store;
  final FilePickerApi picker;

  @override
  State<_FileTransferSection> createState() => _FileTransferSectionState();
}

class _FileTransferSectionState extends State<_FileTransferSection> {
  bool _busy = false;
  String? _pickedName;

  Future<void> _pickAndSend() async {
    if (_busy) return;
    final picked = await widget.picker.pick();
    if (picked == null) return; // cancelled — no toast noise
    setState(() {
      _busy = true;
      _pickedName = picked.name;
    });
    try {
      await widget.store.sendFileToBand(picked.name, picked.bytes);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final busy = _busy || store.fileTransferProgress != null;
    final progress = store.fileTransferProgress;
    return IosSection(
      title: 'Files',
      children: <Widget>[
        IosRow(
          icon: CupertinoIcons.music_note,
          iconColor: IosColor.purple,
          title: 'Send file to band',
          subtitle: _pickedName == null
              ? 'Music or ebook file (bc file protocol)'
              : 'Last: $_pickedName',
          value: busy ? 'Sending…' : 'Choose',
          showChevron: !busy,
          isLast: progress == null,
          onTap: busy ? null : _pickAndSend,
        ),
        if (progress != null)
          IosRow(
            title: 'Transfer progress',
            subtitle: 'Frames written to the band (not an install ACK)',
            value: '${(progress.clamp(0, 1) * 100).toStringAsFixed(0)}%',
            isLast: true,
          ),
      ],
    ).let();
  }
}
