/// Pure Dart port of the authoritative OpenH59 Python BLE client.
///
/// Source of truth: `C:\Users\krish\AppData\Local\Temp\openh59\band.py`
/// (with `collect.py`, `index.php` and `docs\APPUNTI-TECNICI.md` for the
/// collector/AI-summary behaviour). Wire protocol recovered by the Python
/// project from the user's exact H59 band; where the older SDK reverse
/// engineering in `docs/RE_H59_PROTOCOL.md` disagrees, the Python client wins.
///
/// This library is transport agnostic: it only builds byte frames and parses
/// byte frames. A separate transport (e.g. flutter_blue_plus in `ble.dart`)
/// owns the GATT writes/notifications. Only dart:typed_data, dart:math and the
/// app's own `models.dart` are imported. Nothing here imports Flutter.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'models.dart';

// ---------------------------------------------------------------------------
// UUIDs, opcodes and channel constants (band.py lines 32-67)
// ---------------------------------------------------------------------------

/// Nordic UART service (from docs/RE_H59_PROTOCOL.md, used by ble.dart).
const String nusServiceUuid = '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e';

/// NUS write characteristic — band.py `RX`.
const String nusWriteUuid = '6E400002-B5A3-F393-E0A9-E50E24DCCA9E';

/// NUS notify characteristic — band.py `TX`.
const String nusNotifyUuid = '6E400003-B5A3-F393-E0A9-E50E24DCCA9E';

/// "Rich" bc channel SPP write — band.py `BC_WRITE`.
const String bcWriteUuid = 'de5bf72a-d711-4e47-af26-65e3012a5dc7';

/// "Rich" bc channel SPP notify — band.py `BC_NOTIFY`.
const String bcNotifyUuid = 'de5bf729-d711-4e47-af26-65e3012a5dc7';

const int bcMagic = 0xBC;
const int bcLogin = 0x4A;
const int bcInit = 0x30;
const int bcSleep = 0x27;
const int bcSpo2 = 0x2A;

// Sport-plus workout history — vendor QRing SDK `SportPlusHandle`
// (qring_sdk_1.0.0.60.aar, decompiled 6 Dec 2026). Large-data (0xBC/SPP)
// channel, NOT the 16-byte NUS frames:
//   summary request  : bcFrame(0x41, le32(fromUnix)) — vendor SDK always sends 0
//   detail request   : bcFrame(0x43, [sportType, ...le32(startTime)])
//   summary response : bc type 0x42, body = [count, records...]
//   layout response  : bc type 0x44, body = [0, pkgCount(le16), x, sampleSec,
//                      (len,key) pairs from offset 4]
//   details response : bc type 0x45, body = [pkgId(le16), fixed-len records...]
// Key ids = SDK `SportPlusData`: 1 start, 2 dur, 3 dist, 4 kcal, 5/6 speed,
// 7/8/9 hr avg/min/max, 10 elev, 11 uphill, 12 downhill, 13 stepRate,
// 14 sportCount, 15 lon, 16 lat, 17 rate_real, 18 speed_real, 19 steps.
// Vendor ints are little-endian; 1B=u8, 2B=u16, 4B=u32 (`arrays2Int`).
// ON-AIR behaviour on the H59 is UNVERIFIED — parsers pin the vendor layout.
const int bcSportSummaryReq = 0x41;
const int bcSportDetailReq = 0x43;
const int bcSportSummaryRsp = 0x42;
const int bcSportLayoutRsp = 0x44;
const int bcSportDetailsRsp = 0x45;

/// Lunch/nap sleep (`ACTION_New_Sleep_Protocol_Lunch` = 62 = 0x3E) — the band
/// sends bc-0x3E frames alongside the normal bc-0x27 sleep response to the
/// existing sleep request (`bcFrame(0x27, [daysBack, 1])`); no separate request
/// exists. Recovered from the vendor AAR `LargeDataHandler.parseDaySleepLunch`.
const int bcSleepLunch = 0x3E;

const int cmdSetTimeH59 = 1;
const int cmdBatteryH59 = 3;
const int cmdSleepHistoryH59 = 13;
const int cmdHrHistoryH59 = 21;
const int cmdHrLogH59 = 22;
const int cmdStressHistoryH59 = 55;
const int cmdHrvHistoryH59 = 57;
const int cmdStepsH59 = 67;
const int cmdRealtimeH59 = 105;
const int cmdRealtimeStopH59 = 106;

/// `DEVICE_NOTIFY` (0x73) — unsolicited band→phone events. The band emits
/// these; the vendor app never sends 0x73. Type semantics decoded from QWatch
/// Pro (`da/l.java`, `e9/c.java`, `ha/a.java` — see docs/RE_QWATCH_PROTOCOL.md
/// and docs/RE_H59_PROTOCOL.md §3): payload byte k of the vendor handler
/// equals frame byte k+1 here (their array excludes the cmd byte).
const int cmdDeviceNotifyH59 = 115;

/// One decoded `DEVICE_NOTIFY` (cmd 0x73) event. Only fields the vendor
/// actually uses are exposed; [type] is always the raw type byte so unknown
/// types stay visible instead of being silently dropped.
class DeviceNotifyEvent {
  const DeviceNotifyEvent(this.type, this.raw);

  /// Raw type byte (frame byte 1). Known values documented on each getter.
  final int type;

  /// Full frame, for debugging unknown types.
  final Uint8List raw;

  int _b(int i) => raw.length > i ? raw[i] : 0;

  /// Type 1 — HR data changed on the band (arrives at the band's HR logging
  /// interval; observed every 5 min at :30 on H59_BA06 with a 5-min interval).
  bool get isHrDataChanged => type == 1;

  /// Type 12 — battery/charge: frame[2] = level %, frame[3] = charging flag.
  /// Observed live: `[115, 12, 49, 0, …]` (49 %, not charging).
  bool get isBattery => type == 12;
  int? get batteryLevel => isBattery ? _b(2) : null;
  bool? get isCharging => isBattery ? _b(3) != 0 : null;

  /// Type 55 — live HR report from the band ("device HR report"), frame[2] bpm.
  bool get isHrReport => type == 55;
  int? get hrBpm => isHrReport ? _b(2) : null;

  /// Type 64 (0x40) — SpO₂ report from the band, frame[2] = %.
  bool get isSpo2Report => type == 64;
  int? get spo2Value => isSpo2Report ? _b(2) : null;

  /// Type 49 — band-side HIGH-HR alert notification, frame[2] = bpm
  /// (vendor strings: "Your heart rate is detected to be too high (currently: N)").
  /// Type 58 — heart warning: frame[2] = 1 low / 2 high, frame[3] = bpm
  /// ("Your current heart rate is too low/high").
  bool get isHrAlertHigh => type == 49 || (type == 58 && _b(2) == 2);
  bool get isHrAlertLow => type == 58 && _b(2) == 1;
  int? get hrAlertBpm => type == 49 ? _b(2) : (type == 58 ? _b(3) : null);

  /// Type 6 — touch-gesture "answer call" (vendor `DeviceNotifyRsp
  /// .TOUCH_GESTURE_STATE_ANSWER_CALL`). Routed to phone call control.
  bool get isAnswerCallGesture => type == 6;

  /// Type 40 (0x28) — band touch gesture. frame[2] = gesture kind
  /// (0 = touch, 1 = gesture), frame[3] = app state, using the vendor
  /// `TouchApp` codes (1 music, 5 camera, 6 answer call, 8 manual heart rate,
  /// 9 touch report …). Layout per `DeviceNotifyRsp` aa/bb fields.
  bool get isTouchGesture => type == 40;
  int? get gestureKind => isTouchGesture ? _b(2) : null;
  int? get gestureState => isTouchGesture ? _b(3) : null;

  /// Type 62 (0x3E) — the band asks the phone to ring or stop
  /// (`FindPhoneRsp`: payload[0] = 1 start, 0 stop).
  bool get isFindPhone => type == 62;
  bool? get findPhoneOn => isFindPhone ? _b(2) != 0 : null;

  /// Type 38 (0x26) — camera realtime control: frame[2] =
  /// 0 preview / 1 result (`CAMERA_REALTIME_CONTROL_*`).
  bool get isCameraRealtime => type == 38;
  int? get cameraRealtimeAction => isCameraRealtime ? _b(2) : null;

  /// Type 50 — drink-water reminder fired on the band.
  bool get isDrinkReminder => type == 50;

  /// Type 51 — sedentary reminder fired on the band.
  bool get isSedentaryReminder => type == 51;

  /// Types 2/3/4/5/7/16/37/48/52/56/… — vendor maps these to BP / SpO₂ /
  /// temp / generic refresh / settings re-read / couple-button etc.; kept as
  /// raw [type] only, semantics per da/l.java, not all re-verified on air.
  bool get isKnown =>
      isHrDataChanged ||
      isBattery ||
      isHrReport ||
      isSpo2Report ||
      isAnswerCallGesture ||
      isTouchGesture ||
      isFindPhone ||
      isCameraRealtime ||
      type == 49 ||
      type == 58 ||
      isDrinkReminder ||
      isSedentaryReminder;
}

/// App-state codes the band reports in a touch gesture (vendor `TouchApp`).
class TouchAppState {
  const TouchAppState._();

  static const int close = 0;
  static const int music = 1;
  static const int shortVideo = 2;
  static const int muslimPraise = 3;
  static const int ebook = 4;
  static const int camera = 5;
  static const int answerCall = 6;
  static const int game = 7;
  static const int manualHeartRate = 8;
  static const int touchReport = 9;
  static const int lover = 10;
}

/// Band→phone camera actions on cmd 0x02 (`CameraNotifyRsp`).
class CameraAction {
  const CameraAction._();

  static const int intoCameraUi = 1;
  static const int takePhoto = 2;
  static const int finish = 3;

  // Phone→band direction, recovered from the vendor AAR. The app no longer
  // writes these: the phone camera app owns preview and shutter, so there is
  // no in-app camera session to enter, keep awake or exit.
  static const int enter = 4;
  static const int keepAwake = 5;
  static const int exit = 6;
}

/// Decodes a band→phone camera action (cmd 0x02). Returns null for other
/// commands or when no action byte is present (0 = no action).
int? parseCameraNotifyAction(Uint8List f) {
  if (f.isEmpty || (f[0] & 0x7F) != 0x02 || f.length < 2) return null;
  final action = f[1];
  return action == 0 ? null : action;
}

/// Recovered cmd 0x02 control frame. Kept for the golden-frame protocol test;
/// the app itself no longer writes it now that it opens the phone camera app.
Uint8List buildCameraActionPacket(int action) =>
    makeH59Packet(0x02, <int>[action & 0xFF]);

/// Decodes a cmd 0x73 frame. Returns null for any other cmd or a frame too
/// short to carry a type byte — never invents an event.
DeviceNotifyEvent? parseDeviceNotify(Uint8List f) {
  if (f.isEmpty || (f[0] & 0x7F) != cmdDeviceNotifyH59) return null;
  if (f.length < 2) return null;
  return DeviceNotifyEvent(f[1], f);
}

/// `PHONE_NOTIFY` (cmd 0x11 = 17) — band→phone call-control events, recovered
/// from the vendor AAR: `BeanFactory` maps cmd 17 to `PhoneNotifyRsp` whose
/// payload byte 0 is `action` (`isReject()` == action 1). The RealSil
/// `Mmi` constants add the full scale: 3 = answer call, 4 = reject call,
/// 5 = end active call. Decoded here as a raw action byte — see
/// [phoneCallAction].
const int cmdPhoneNotifyH59 = 17;

/// What a cmd-0x11 action byte means. Vendor-verified: 1 = reject
/// (`PhoneNotifyRsp.isReject`). 3/4/5 come from `Mmi.AU_MMI_ANSWER_CALL /
/// REJECT_CALL / END_ACTIVE_CALL` — mapped but NOT observed on air yet.
enum PhoneCallAction { answer, reject, endActive, unknown }

PhoneCallAction phoneCallAction(int rawAction) {
  switch (rawAction) {
    case 1: // vendor isReject()
    case 4: // Mmi.AU_MMI_REJECT_CALL
      return PhoneCallAction.reject;
    case 3: // Mmi.AU_MMI_ANSWER_CALL
      return PhoneCallAction.answer;
    case 5: // Mmi.AU_MMI_END_ACTIVE_CALL
      return PhoneCallAction.endActive;
    default:
      return PhoneCallAction.unknown;
  }
}

/// Decodes a cmd 0x11 frame to its action byte. Null for other cmds or an
/// empty payload.
int? parsePhoneNotifyAction(Uint8List f) {
  if (f.isEmpty || (f[0] & 0x7F) != cmdPhoneNotifyH59) return null;
  if (f.length < 2) return null;
  return f[1] & 0xFF;
}

/// `DeviceSupportReq` (`DeviceCmd.deviceFunctionSupport` in the SDK RE notes).
/// The responder layout is not captured, so the *verified* capability source is
/// the cmd 1 (set_time) response via [parseCapabilities]; this key is exposed as
/// an explicit negotiation request for a future hardware capture.
const int cmdCapabilitiesH59 = 0x3C;

/// Real-time measurement types — band.py class `RT`.
class OpenH59Rt {
  static const int heartRate = 1;
  static const int bloodPressure = 2;
  static const int spo2 = 3;
  static const int stress = 8;
  static const int hrv = 10;

  const OpenH59Rt._();
}

/// Sleep stage codes used by the bc sleep blob (band.py `SLEEP_STAGES`).
const Map<int, String> h59SleepStages = <int, String>{
  2: 'light',
  3: 'deep',
  4: 'rem',
  5: 'awake',
};

/// Length of a NUS frame, and number of payload bytes in it.
const int h59FrameLength = 16;
const int h59MaxPayload = 14;

// ---------------------------------------------------------------------------
// CRC / checksum (band.py lines 78-88)
// ---------------------------------------------------------------------------

/// band.py `checksum(p)`: `sum(p) & 255`. Callers pass the 16-byte buffer
/// before the CRC byte is written (i.e. the first 15 bytes are summed).
int openH59Checksum(List<int> packet) {
  var sum = 0;
  final limit = min(15, packet.length);
  for (var i = 0; i < limit; i++) {
    sum = (sum + packet[i]) & 0xFF;
  }
  return sum;
}

/// band.py `crc16_modbus`: CRC-16/MODBUS, init 0xFFFF, poly 0xA001.
///
/// NOTE: the older SDK document quotes CRC-16/CCITT-FALSE (poly 0x1021);
/// the Python client that actually talks to this band uses MODBUS 0xA001.
/// This function deliberately matches the Python client.
int crc16Modbus(List<int> data) {
  var crc = 0xFFFF;
  for (final b in data) {
    crc ^= b & 0xFF;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xA001 : crc >> 1;
    }
  }
  return crc & 0xFFFF;
}

/// BCD helpers — band.py `byte_to_bcd` / `bcd_to_dec` (lines 106-111).
int byteToBcd(int b) => ((b ~/ 10) << 4) | (b % 10);
int bcdToDec(int b) => ((b >> 4) & 15) * 10 + (b & 15);

/// 4-byte little-endian uint32 — Python `struct.pack("<L", ...)`.
Uint8List uint32Le(int value) => Uint8List.fromList(<int>[
      value & 0xFF,
      (value >>> 8) & 0xFF,
      (value >>> 16) & 0xFF,
      (value >>> 24) & 0xFF,
    ]);

int _le16(Uint8List bytes, int offset) =>
    bytes[offset] | (bytes[offset + 1] << 8);

String h59Hex(List<int> bytes) => bytes
    .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0'))
    .join(' ')
    .toUpperCase();

// ---------------------------------------------------------------------------
// Frame encoder / decoder (band.py lines 91-103, 379-432)
// ---------------------------------------------------------------------------

/// band.py `make_packet(cmd, sub)`: 16 bytes, `[cmd][payload..14][checksum]`.
Uint8List makeH59Packet(int cmd, [List<int> sub = const <int>[]]) {
  final p = Uint8List(h59FrameLength);
  p[0] = cmd & 0xFF;
  for (var i = 0; i < min(sub.length, h59MaxPayload); i++) {
    p[i + 1] = sub[i] & 0xFF;
  }
  p[h59FrameLength - 1] = openH59Checksum(p);
  return p;
}

/// Reassembles NUS notifications into 16-byte frames, resynchronising on a
/// valid checksum if a chunk is split or foreign bytes appear.
class H59FrameDecoder {
  H59FrameDecoder({required this.onFrame});

  final void Function(Uint8List frame) onFrame;
  final List<int> _buf = <int>[];

  bool _valid(List<int> f) =>
      f.length == h59FrameLength && openH59Checksum(f) == f[h59FrameLength - 1];

  void add(List<int> chunk) {
    _buf.addAll(chunk);
    while (_buf.length >= h59FrameLength) {
      final candidate = _buf.sublist(0, h59FrameLength);
      if (_valid(candidate)) {
        _buf.removeRange(0, h59FrameLength);
        onFrame(Uint8List.fromList(candidate));
        continue;
      }
      var found = -1;
      for (var i = 1; i + h59FrameLength <= _buf.length; i++) {
        if (_valid(_buf.sublist(i, i + h59FrameLength))) {
          found = i;
          break;
        }
      }
      if (found > 0) {
        _buf.removeRange(0, found);
      } else {
        _buf.removeAt(0);
      }
    }
  }

  void clear() => _buf.clear();
}

/// band.py `bc_frame(typ, body)`:
/// `BC | type | len(u16 LE) | crc16-modbus(body, u16 LE) | body`.
Uint8List bcFrame(int typ, [List<int> body = const <int>[]]) {
  final b = Uint8List.fromList(body);
  final crc = crc16Modbus(b);
  return Uint8List.fromList(<int>[
    bcMagic,
    typ & 0xFF,
    b.length & 0xFF,
    (b.length >> 8) & 0xFF,
    crc & 0xFF,
    (crc >> 8) & 0xFF,
    ...b,
  ]);
}

/// A decoded bc frame. `crcOk` reports whether the body checksum matched.
class BcFrame {
  const BcFrame(this.type, this.body, this.crcOk);

  final int type;
  final Uint8List body;
  final bool crcOk;

  @override
  String toString() =>
      'BcFrame(type=0x${type.toRadixString(16)}, len=${body.length}, crcOk=$crcOk)';
}

/// Parses one complete bc frame; returns null if the magic/length are wrong.
BcFrame? parseBcFrame(Uint8List frame) {
  if (frame.length < 6 || frame[0] != bcMagic) return null;
  final len = _le16(frame, 2);
  if (frame.length < 6 + len) return null;
  final expected = _le16(frame, 4);
  final body = Uint8List.fromList(frame.sublist(6, 6 + len));
  return BcFrame(frame[1], body, crc16Modbus(body) == expected);
}

/// Reassembles fragmented bc notifications — band.py `_on_bc` (lines 379-398).
///
/// [verifyCrc] defaults to false to mirror the Python client exactly (it only
/// reassembles). Set it to true for production hardening; malformed frames are
/// then dropped instead of being delivered.
class BcFrameDecoder {
  BcFrameDecoder({required this.onFrame, this.verifyCrc = false});

  final void Function(BcFrame frame) onFrame;
  final bool verifyCrc;
  final List<int> _buf = <int>[];

  void add(List<int> chunk) {
    _buf.addAll(chunk);
    while (true) {
      final i = _buf.indexOf(bcMagic);
      if (i < 0) {
        _buf.clear();
        return;
      }
      if (i > 0) _buf.removeRange(0, i);
      if (_buf.length < 6) return;
      final len = _buf[2] | (_buf[3] << 8);
      final total = 6 + len;
      if (_buf.length < total) {
        // A corrupt length must not stall the decoder forever. Only resync
        // when a later magic starts a frame that is already complete in the
        // buffer — a 0xBC byte inside a body cannot satisfy that test.
        var searchFrom = 1;
        var resynced = false;
        while (searchFrom < _buf.length) {
          final next = _buf.indexOf(bcMagic, searchFrom);
          if (next < 0) break;
          if (next + 5 < _buf.length) {
            final nextLen = _buf[next + 2] | (_buf[next + 3] << 8);
            if (next + 6 + nextLen <= _buf.length) {
              _buf.removeRange(0, next);
              resynced = true;
              break;
            }
          }
          searchFrom = next + 1;
        }
        if (resynced) continue;
        if (_buf.length > 65541) _buf.clear();
        return;
      }
      final frame = Uint8List.fromList(_buf.sublist(0, total));
      _buf.removeRange(0, total);
      final decoded = parseBcFrame(frame);
      if (decoded != null && (!verifyCrc || decoded.crcOk)) {
        onFrame(decoded);
      }
    }
  }

  void clear() => _buf.clear();
}

// ---------------------------------------------------------------------------
// Sport-plus workout history (vendor QRing SDK `SportPlusHandle`, recovered
// from qring_sdk_1.0.0.60.aar classes.jar on 6 Dec 2026 — see the bc constants
// above). Requests go out on the bc/SPP write characteristic as bcFrames:
//   summary : bcFrame(0x41, le32(fromUnix))  — vendor always sends from=0
//   details : bcFrame(0x43, [sportType, ...le32(startUnix)])
// Responses arrive as bc frames of type 0x42 (summary), 0x44 (per-workout
// record layout), 0x45 (per-workout sample records). All parsing below mirrors
// the SDK's parseSummary/parseRequest/parseDetails byte-for-byte; on-air
// behaviour on the H59 firmware is NOT yet verified.
// ---------------------------------------------------------------------------

List<int> _le32(int v) => <int>[
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ];

/// Vendor `DataTransferUtils.arrays2Int`: 1B=u8, 2B=le16, 4B=le32, else -1.
int _vendorInt(Uint8List b) {
  if (b.length == 1) return b[0] & 0xFF;
  if (b.length == 2) return _le16(b, 0) & 0xFFFF;
  if (b.length == 4) {
    return (b[0] & 0xFF) |
        ((b[1] & 0xFF) << 8) |
        ((b[2] & 0xFF) << 16) |
        ((b[3] & 0xFF) << 24);
  }
  return -1;
}

/// Summary request (`SportPlusHandle.cmdSummary`). The vendor SDK always
/// passes 0 (`getSportPlusSummaryStartTimeSeconds` returns 0), so the band
/// answers with every workout it has; day filtering happens app-side.
Uint8List buildSportSummaryRequest({int fromUnixSeconds = 0}) =>
    bcFrame(bcSportSummaryReq, _le32(fromUnixSeconds));

/// Detail request for one workout (`SportPlusHandle.cmdRequest`):
/// body = `[sportType, startUnix le32]`.
Uint8List buildSportDetailRequest(int sportType, int startTimeUnix) =>
    bcFrame(bcSportDetailReq, <int>[sportType & 0xFF, ..._le32(startTimeUnix)]);

/// Parses a bc-0x42 summary body: `[count][record...]`, each record
/// `[recLen][sportType][tlv...]` where a tlv entry is
/// `[entryLen][key][value...]` with `entryLen = 2 + valueLen`.
/// Mirrors `SportPlusHandle.parseSummary` + `setKeyValues`.
List<SportSession> parseSportSummaryBody(Uint8List body) {
  if (body.isEmpty) return const <SportSession>[];
  final count = body[0] & 0xFF;
  final out = <SportSession>[];
  var i = 1;
  for (var n = 0; n < count && i < body.length; n++) {
    final recLen = body[i] & 0xFF;
    if (recLen < 2 || i + recLen > body.length) break;
    final rec = body.sublist(i, i + recLen);
    final sportType = rec[1] & 0xFF;
    final fields = <int, int>{};
    var b = 0;
    while (3 + b < recLen) {
      final entryLen = rec[2 + b] & 0xFF;
      if (entryLen < 2) break;
      final key = rec[3 + b] & 0xFF;
      final valueLen = entryLen - 2;
      final end = (4 + b + valueLen) > recLen ? recLen : 4 + b + valueLen;
      if (4 + b <= end) {
        fields[key] = _vendorInt(rec.sublist(4 + b, end));
      }
      b += entryLen;
    }
    int f(int key) => fields[key] ?? 0;
    out.add(SportSession(
      sportType: sportType,
      startTimeUnix: f(1),
      durationSec: f(2),
      distanceM: f(3),
      calories: f(4),
      speedAvg: f(5),
      speedMax: f(6),
      rateAvg: f(7),
      rateMin: f(8),
      rateMax: f(9),
      elevation: f(10),
      uphill: f(11),
      downhill: f(12),
      stepRate: f(13),
      sportCount: f(14),
      steps: f(19),
    ));
    i += recLen;
  }
  return out;
}

/// Per-workout record layout from a bc-0x44 body (`SportPlusHandle
/// .parseRequest`): `[0][pkgCount le16][x][sampleSec][len,key]*`.
/// Null when the body carries no data (length 4 or pkgCount 0).
class SportDetailLayout {
  const SportDetailLayout({
    required this.packageCount,
    required this.sampleSecond,
    required this.lengths,
    required this.recordLength,
  });

  final int packageCount;
  final int sampleSecond;

  /// key (SportPlusData id) → byte length, sorted by key like the SDK's
  /// SparseIntArray iteration order.
  final Map<int, int> lengths;
  final int recordLength;
}

SportDetailLayout? parseSportLayoutBody(Uint8List body) {
  if (body.length < 4 || body[0] != 0) return null;
  final packageCount = _le16(body, 1) & 0xFFFF;
  if (body.length == 4 || packageCount == 0) return null;
  final sampleSecond = body[3] & 0xFF;
  final lengths = <int, int>{};
  var recordLength = 0;
  for (var i = 4; i + 1 < body.length; i += 2) {
    final len = body[i] & 0xFF;
    final key = body[i + 1] & 0xFF;
    lengths[key] = len;
    recordLength += len;
  }
  final sorted = Map<int, int>.fromEntries(
      lengths.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  return SportDetailLayout(
    packageCount: packageCount,
    sampleSecond: sampleSecond,
    lengths: sorted,
    recordLength: recordLength,
  );
}

/// One decoded sample record inside a bc-0x45 body.
class SportDetailSample {
  const SportDetailSample(this.packageId, this.values);

  /// Package index (`byte2Int(data, 0)` = le16 at body offset 0).
  final int packageId;

  /// SportPlusData key → decoded value (rate_real = key 17 = live bpm).
  final Map<int, int> values;
}

/// Parses a bc-0x45 details body against [layout]: `[pkgId le16][records...]`,
/// each record exactly [SportDetailLayout.recordLength] bytes, fields consumed
/// in ascending key order (the SDK iterates its SparseIntArray sorted).
List<SportDetailSample> parseSportDetailsBody(
    Uint8List body, SportDetailLayout layout) {
  if (body.length < 2 || layout.recordLength <= 0) return const [];
  final packageId = _le16(body, 0) & 0xFFFF;
  final out = <SportDetailSample>[];
  var index = 2;
  while (index + layout.recordLength <= body.length) {
    final rec = body.sublist(index, index + layout.recordLength);
    final values = <int, int>{};
    var flag = 0;
    for (final e in layout.lengths.entries) {
      final len = e.value;
      if (flag + len > rec.length) break;
      values[e.key] = _vendorInt(rec.sublist(flag, flag + len));
      flag += len;
    }
    out.add(SportDetailSample(packageId, values));
    index += layout.recordLength;
  }
  return out;
}

/// Stateful collector for one sport-plus sync round, driven by decoded bc
/// frames (transport-agnostic and unit-testable). Usage:
///   send buildSportSummaryRequest() → waitSummary() → for each session
///   beginDetails() → send buildSportDetailRequest(type, start) →
///   waitDetails() → feed() the 0x44/0x45 frames as they arrive.
class SportPlusSync {
  final Completer<List<SportSession>> _summary =
      Completer<List<SportSession>>();
  List<SportSession> sessions = const <SportSession>[];

  SportDetailLayout? _layout;
  int _expectedPackages = 0;
  int _gotPackage = -1;
  final List<int> _hrSeries = <int>[];
  Completer<List<int>>? _details;

  bool get summaryDone => _summary.isCompleted;

  /// Feed one decoded bc frame. Returns true when the frame was sport-plus.
  bool feed(BcFrame frame) {
    switch (frame.type) {
      case bcSportSummaryRsp:
        sessions = parseSportSummaryBody(frame.body);
        if (!_summary.isCompleted) _summary.complete(sessions);
        return true;
      case bcSportLayoutRsp:
        _layout = parseSportLayoutBody(frame.body);
        _expectedPackages = _layout?.packageCount ?? 0;
        _gotPackage = -1;
        _hrSeries.clear();
        if (_layout == null && _details != null && !_details!.isCompleted) {
          // Band said "no detail data for this workout" — empty, not stuck.
          _details!.complete(const <int>[]);
          _details = null;
        }
        return true;
      case bcSportDetailsRsp:
        final layout = _layout;
        if (layout == null) return true;
        for (final s in parseSportDetailsBody(frame.body, layout)) {
          _gotPackage = s.packageId;
          final rate = s.values[17]; // SportPlusData.rate_real
          if (rate != null && rate > 0) _hrSeries.add(rate);
        }
        final d = _details;
        if (d != null &&
            !_gotPackage.isNegative &&
            _gotPackage >= _expectedPackages) {
          if (!d.isCompleted) d.complete(List<int>.of(_hrSeries));
          _details = null;
        }
        return true;
      default:
        return false;
    }
  }

  Future<List<SportSession>> waitSummary(Duration timeout) =>
      _summary.future.timeout(timeout, onTimeout: () => const <SportSession>[]);

  /// Arm the details wait; call BEFORE sending the detail request.
  Future<List<int>> beginDetails() {
    _layout = null;
    _expectedPackages = 0;
    _gotPackage = -1;
    _hrSeries.clear();
    final c = Completer<List<int>>();
    _details = c;
    return c.future;
  }

  Future<List<int>> waitDetails(Duration timeout) {
    final d = _details;
    if (d == null) return Future<List<int>>.value(const <int>[]);
    return d.future.timeout(timeout, onTimeout: () {
      _details = null;
      return List<int>.of(_hrSeries);
    });
  }
}

// ---------------------------------------------------------------------------
// Nap / lunch-sleep responses (bc 0x3E) — vendor AAR `LargeDataHandler
// .parseDaySleepLunch` (qring_sdk_1.0.0.60.aar, 6 Dec 2026). Body layout:
//   [totalDay][day records...]
// each day record (length dayLength+2, starting at its dayIndex byte):
//   [dayIndex][dayLength][startMin u16 LE][endMin u16 LE][(stageType, minutes)…]
// start/end are MINUTES since that day's local midnight; dayIndex 0 = today.
// Stage type bytes are kept RAW (nap stage map not decoded — no guessed names).
// ON-AIR behaviour on the H59 is UNVERIFIED.
// ---------------------------------------------------------------------------

List<NapSession> parseSleepLunchBody(Uint8List body, {DateTime? now}) {
  if (body.length < 3) return const <NapSession>[];
  final totalDay = body[0] & 0xFF;
  if (totalDay == 0) return const <NapSession>[];
  final out = <NapSession>[];
  var pos = 1; // body offset of the current record's dayIndex byte
  for (var d = 0; d < totalDay && pos + 2 <= body.length; d++) {
    final dayIndex = body[pos] & 0xFF;
    final dayLength = body[pos + 1] & 0xFF;
    final recLen = dayLength + 2;
    if (recLen < 6 || pos + recLen > body.length) break;
    final rec = body.sublist(pos, pos + recLen);
    final startMin = _le16(rec, 2) & 0xFFFF;
    final endMin = _le16(rec, 4) & 0xFFFF;
    final zeroMs =
        h59MidnightForOffset(dayIndex, now: now).millisecondsSinceEpoch;
    final stages = <NapStage>[];
    for (var i = 6; i + 1 < rec.length; i += 2) {
      stages.add(NapStage(type: rec[i] & 0xFF, minutes: rec[i + 1] & 0xFF));
    }
    out.add(NapSession(
      dayIndex: dayIndex,
      start: DateTime.fromMillisecondsSinceEpoch(zeroMs + startMin * 60000),
      end: DateTime.fromMillisecondsSinceEpoch(zeroMs + endMin * 60000),
      stages: stages,
    ));
    pos += recLen;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Calendar helpers (band.py `midnight_ts`, lines 114-117)
// ---------------------------------------------------------------------------

/// Local midnight of `(today - day * 86400s)` — the Python `midnight_ts(day)`
/// anchor expressed as a Dart DateTime in the device/host local zone.
///
/// band.py hardcodes `Europe/Rome`; Dart uses the host zone. Pass [now] (and
/// run the app in the same zone) for identical results, or supply the
/// `midnight` callback to the blob parsers when emulating Rome elsewhere.
DateTime h59MidnightForOffset(int day, {DateTime? now}) {
  final n = now ?? DateTime.now();
  return DateTime(n.year, n.month, n.day - day);
}

/// The "naive" timestamp band.py sends for HR history: local midnight encoded
/// as if it were UTC (`ts + utcoffset`), little-endian uint32.
int h59BandTimestampForDay(int day, {DateTime? now}) {
  final base = h59MidnightForOffset(day, now: now);
  return base.millisecondsSinceEpoch ~/ 1000 + base.timeZoneOffset.inSeconds;
}

// ---------------------------------------------------------------------------
// Typed models
// ---------------------------------------------------------------------------

/// band.py `BPResult`.
class BpResult {
  const BpResult(this.systolic, this.diastolic, [this.heartRate]);

  final int systolic;
  final int diastolic;
  final int? heartRate;

  @override
  bool operator ==(Object other) =>
      other is BpResult &&
      other.systolic == systolic &&
      other.diastolic == diastolic &&
      other.heartRate == heartRate;

  @override
  int get hashCode => Object.hash(systolic, diastolic, heartRate);

  @override
  String toString() =>
      'BpResult($systolic/$diastolic${heartRate == null ? '' : ', hr=$heartRate'})';
}

/// Response of cmd 1 (set_time) — the device capability bitmap.
class DeviceCapabilities {
  const DeviceCapabilities({
    required this.temperature,
    required this.spo2,
    required this.bloodPressure,
    required this.stress,
    required this.hrv,
    required this.sleep,
  });

  final bool temperature;
  final bool spo2;
  final bool bloodPressure;
  final bool stress;
  final bool hrv;
  final bool sleep;

  @override
  bool operator ==(Object other) =>
      other is DeviceCapabilities &&
      other.temperature == temperature &&
      other.spo2 == spo2 &&
      other.bloodPressure == bloodPressure &&
      other.stress == stress &&
      other.hrv == hrv &&
      other.sleep == sleep;

  @override
  int get hashCode => Object.hash(
        temperature,
        spo2,
        bloodPressure,
        stress,
        hrv,
        sleep,
      );

  /// Honest feature gate. Core transport features (live HR, battery, steps)
  /// are verified on this band and are always available; optional metrics are
  /// only reported when the device capability bitmap says so. An unknown
  /// [action] is refused rather than guessed.
  bool supports(String action) {
    final key = action.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
    switch (key) {
      case 'hr':
      case 'heartrate':
      case 'battery':
      case 'steps':
        return true;
      case 'spo2':
      case 'bloodoxygen':
        return spo2;
      case 'bp':
      case 'bloodpressure':
        return bloodPressure;
      case 'stress':
        return stress;
      case 'hrv':
        return hrv;
      case 'sleep':
        return sleep;
      case 'temp':
      case 'temperature':
        return temperature;
      default:
        return false;
    }
  }

  @override
  String toString() =>
      'DeviceCapabilities(temp:$temperature spo2:$spo2 bp:$bloodPressure '
      'stress:$stress hrv:$hrv sleep:$sleep)';
}

/// Gate used by the store. Core features are verified on this band and remain
/// available before negotiation; optional ones need a reported capability,
/// and unknown actions are refused.
bool deviceSupportsAction(DeviceCapabilities? caps, String action) {
  final key = action.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
  if (key == 'hr' || key == 'heartrate' || key == 'battery' || key == 'steps') {
    return true;
  }
  return caps?.supports(action) ?? false;
}

/// Response of cmd 3.
class BatteryStatus {
  const BatteryStatus(this.level, this.charging);

  final int level;
  final bool charging;
}

/// One decoded real-time frame (cmd 105). [accepted] mirrors band.py's gate
/// `len(p) >= 7 and p[1] == rtype and p[2] == 0`; [error] mirrors `p[2] != 0`.
class RealtimeSample {
  const RealtimeSample({
    required this.rtype,
    required this.accepted,
    required this.error,
    this.value,
    this.bp,
    this.rriMs,
  });

  final int rtype;
  final bool accepted;
  final bool error;
  final int? value;
  final BpResult? bp;

  /// The band's own beat-to-beat interval from bytes 6–7 (vendor fn 9829,
  /// validity `200 < rri < 3000` ms), present on heart-rate frames.
  final int? rriMs;
}

/// One 5-minute heart-rate history point (cmd 21).
class HrSample {
  const HrSample(this.time, this.bpm);

  final DateTime time;
  final int bpm;
}

/// One 30-minute stress/HRV slot (cmd 55 / 57).
class SlotSample {
  const SlotSample(this.time, this.value, this.slot);

  final DateTime time;
  final int value;
  final int slot;
}

/// One 15-minute steps/calories/distance record (cmd 67).
class StepSample {
  const StepSample(this.time, this.steps, this.calories, this.distanceMeters);

  final DateTime time;
  final int steps;
  final int calories;
  final int distanceMeters;
}

/// One hourly SpO2 slot from the bc 0x2A channel.
class Spo2Hour {
  const Spo2Hour(this.time, this.hour, this.min, this.max);

  final DateTime time;
  final int hour;
  final int min;
  final int max;
}

/// Raw sleep history day from cmd 13 (segment byte semantics unconfirmed in
/// the Python client — kept as raw bytes, exactly like band.py `SleepDay`).
class SleepDayRaw {
  SleepDayRaw(this.date, this.header, this.segments);

  final DateTime date;
  final Uint8List header;
  final List<int> segments;
}

/// A staged sleep segment from the bc 0x27 blob.
class SleepSegment {
  const SleepSegment(this.stage, this.minutes);

  /// light | deep | rem | awake
  final String stage;
  final int minutes;
}

/// A decoded night from the bc 0x27 blob — band.py `SleepDetail`.
class SleepDetail {
  const SleepDetail(this.date, this.header, this.segments, this.start);

  final DateTime date;
  final Uint8List header;
  final List<SleepSegment> segments;
  final DateTime? start;

  /// band.py `SleepDetail.totals()`.
  Map<String, int> totals() {
    final out = <String, int>{
      'light': 0,
      'deep': 0,
      'rem': 0,
      'awake': 0,
    };
    var total = 0;
    for (final s in segments) {
      out[s.stage] = (out[s.stage] ?? 0) + s.minutes;
      total += s.minutes;
    }
    out['total'] = total;
    return out;
  }
}

// ---------------------------------------------------------------------------
// Command builders and response parsers (pure functions)
// ---------------------------------------------------------------------------

/// band.py `set_time` payload: BCD date + weekday byte 1.
Uint8List buildSetTimePacket(DateTime dt) => makeH59Packet(cmdSetTimeH59, <int>[
      byteToBcd(dt.year % 2000),
      byteToBcd(dt.month),
      byteToBcd(dt.day),
      byteToBcd(dt.hour),
      byteToBcd(dt.minute),
      byteToBcd(dt.second),
      1,
    ]);

/// band.py `set_time` response → capability map (lines 228-232).
DeviceCapabilities parseCapabilities(Uint8List response) {
  final b = response.length > 1 ? response.sublist(1) : const <int>[];
  bool bit(int i, int mask) => i < b.length && (b[i] & mask) != 0;
  return DeviceCapabilities(
    temperature: b.isNotEmpty && b[0] == 1,
    spo2: bit(3, 2),
    bloodPressure: bit(3, 4),
    stress: bit(13, 16),
    hrv: bit(13, 32),
    sleep: b.length > 8 && b[8] == 1,
  );
}

/// band.py `battery`: `p[1]` level, `p[2]` charging.
BatteryStatus? parseBattery(Uint8List p) {
  if (p.length < 3) return null;
  return BatteryStatus(p[1], p[2] != 0);
}

/// Start/stop real-time measurement — band.py `measure` (lines 253, 277).
Uint8List buildStartMeasurePacket(int rtype) =>
    makeH59Packet(cmdRealtimeH59, <int>[rtype, 1]);

Uint8List buildStopMeasurePacket(int rtype) =>
    makeH59Packet(cmdRealtimeStopH59, <int>[rtype, 0, 0]);

/// Explicit `DeviceSupportReq` frame. No captured response layout exists yet,
/// so callers must use the cmd 1 (set_time) response for the actual bitmap.
Uint8List buildReadCapabilitiesPacket() => makeH59Packet(cmdCapabilitiesH59);

/// Every real-time measurement type the client can start.
const List<int> kAllRealtimeTypes = <int>[
  OpenH59Rt.heartRate,
  OpenH59Rt.bloodPressure,
  OpenH59Rt.spo2,
  OpenH59Rt.stress,
  OpenH59Rt.hrv,
];

/// Frames actually sent when unbinding: stop every real-time session we may
/// have started. There is **no recovered band-side unbind opcode** (the SDK's
/// "unbind" is an Android-side binding removal, and `0x54` collides with
/// GPS-online), so nothing is fabricated here. A captured unbind frame can be
/// supplied by the caller and sent after these.
List<Uint8List> buildUnbindFrames() => <Uint8List>[
      for (final rtype in kAllRealtimeTypes) buildStopMeasurePacket(rtype),
    ];

/// Sedentary-reminder schedule (cmd 0x25). Key VERIFIED, payload INFERRED.
Uint8List buildSedentaryReminderPacket({
  required bool enabled,
  int startHour = 9,
  int startMinute = 0,
  int endHour = 18,
  int endMinute = 0,
  int daysMask = 0x7F,
  int intervalMinutes = 60,
}) =>
    makeH59Packet(0x25, <int>[
      2,
      enabled ? 1 : 0,
      byteToBcd(startHour.clamp(0, 23).toInt()),
      byteToBcd(startMinute.clamp(0, 59).toInt()),
      byteToBcd(endHour.clamp(0, 23).toInt()),
      byteToBcd(endMinute.clamp(0, 59).toInt()),
      daysMask & 0xFF,
      intervalMinutes.clamp(0, 255).toInt(),
    ]);

/// Drink-water reminder (cmd 0x27). Key VERIFIED, payload INFERRED.
Uint8List buildDrinkReminderPacket({
  required bool enabled,
  int hour = 9,
  int minute = 0,
  int daysMask = 0x7F,
}) =>
    makeH59Packet(0x27, <int>[
      2,
      enabled ? 1 : 0,
      byteToBcd(hour.clamp(0, 23).toInt()),
      byteToBcd(minute.clamp(0, 59).toInt()),
      daysMask & 0xFF,
    ]);

/// Extended HR settings including alert thresholds (cmd 0x16/22). The
/// three-byte `[2, 1, interval]` form is the VERIFIED `set_hr_logging`
/// payload; the trailing threshold bytes are INFERRED from
/// `HeartRateSettingReq.getWriteInstance(enable, interval, start, low, high)`.
Uint8List buildHrAlertPacket({
  required int lowBpm,
  required int highBpm,
  int intervalMinutes = 10,
  bool enabled = true,
}) =>
    makeH59Packet(cmdHrLogH59, <int>[
      2,
      // 1/2 enable/disable mirrors the VERIFIED 3-byte set_hr_logging form.
      enabled ? 1 : 2,
      intervalMinutes.clamp(0, 255).toInt(),
      lowBpm.clamp(0, 255).toInt(),
      highBpm.clamp(0, 255).toInt(),
    ]);

/// Decode one real-time reply frame: `69 <type> <err> <b3> <b4> <b5> ...`.
RealtimeSample parseRealtimeSample(Uint8List p, int rtype) {
  if (p.length < 7) {
    return RealtimeSample(
      rtype: rtype,
      accepted: false,
      error: p.length >= 3 && p[2] != 0,
    );
  }
  // ONLY cmd 105 (0x69) carries real-time samples. A cmd 21 HR-history frame
  // with index 1 has p[1] == 1 (== OpenH59Rt.heartRate) and p[2] == 0 (low
  // byte of the UTC anchor): without this guard it was decoded as a live
  // heart rate and the timestamp's second byte was shown as bpm.
  // Real capture: day-start ts 1796428800 -> anchor frame decoded as 84 bpm.
  if (p[0] != cmdRealtimeH59) {
    return RealtimeSample(rtype: rtype, accepted: false, error: false);
  }
  final matches = p[1] == rtype && p[2] == 0;
  if (!matches) {
    return RealtimeSample(rtype: rtype, accepted: false, error: p[2] != 0);
  }
  if (rtype == OpenH59Rt.bloodPressure) {
    final sys = p[4];
    final dia = p[5];
    return RealtimeSample(
      rtype: rtype,
      accepted: true,
      error: false,
      value: p[3],
      bp: sys != 0 && dia != 0 ? BpResult(sys, dia, p[3]) : null,
    );
  }
  if (rtype == OpenH59Rt.heartRate) {
    // Vendor parseHr (fn 9828): byte3 is a bpm only within 30..220.
    // Vendor parseHrRri (fn 9829): bytes 6–7 carry the measured beat
    // interval in ms, valid when 200 < rri < 3000. On-wrist captures
    // (6 Dec 2026) show byte3 == 0 while a *valid* RRI streams beat to
    // beat, so the honest live value falls back to 60000 / rri — derived
    // from the band's own measurement, never invented.
    final rri = p.length >= 8 ? (p[6] | (p[7] << 8)) : 0;
    final rriValid = rri > 200 && rri < 3000;
    final int? hr;
    if (p[3] >= 30 && p[3] <= 220) {
      hr = p[3];
    } else if (rriValid) {
      hr = (60000 / rri).round();
    } else {
      hr = null; // genuinely searching: no usable band measurement
    }
    return RealtimeSample(
      rtype: rtype,
      accepted: true,
      error: false,
      value: hr,
      rriMs: rriValid ? rri : null,
    );
  }
  return RealtimeSample(
    rtype: rtype,
    accepted: true,
    error: false,
    value: p[3] != 0 ? p[3] : null,
  );
}

/// Python `statistics.median` followed by `int(...)` for integer samples.
int? medianInt(List<int> values) {
  if (values.isEmpty) return null;
  final sorted = <int>[...values]..sort();
  final n = sorted.length;
  if (n.isOdd) return sorted[n ~/ 2];
  return (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) ~/ 2;
}

/// Smooths the live heart rate from a stream of cmd 105 frames.
///
/// The band's own byte3 (30..220, vendor fn 9828) always wins when present.
/// Otherwise the value is derived from the band's RRI field — but a single
/// beat interval jitters, so the published bpm is `60000 / median(last N
/// RRIs)`. The median is robust against one bad beat; nothing is invented —
/// every RRI in the window is a real band measurement (fn 9829 validity).
class LiveHrSmoother {
  LiveHrSmoother({this.window = 8, this.minBeats = 3});

  /// How many recent RRIs form the median.
  final int window;

  /// Minimum beats before a derived bpm is published (avoids 1-beat spikes).
  final int minBeats;

  final List<int> _rri = <int>[];

  void reset() => _rri.clear();

  /// Observe one HR frame. [byte3] is the frame's byte3, [rriMs] the decoded
  /// RRI. Returns the bpm to publish, or null while still searching / warming
  /// up. The RRI range is re-validated here (vendor fn 9829: 200 < rri < 3000)
  /// so a bad frame can never enter the window.
  int? observe({required int byte3, int? rriMs}) {
    if (byte3 >= 30 && byte3 <= 220) {
      _rri.clear(); // band computed its own value; no smoothing needed
      return byte3;
    }
    if (rriMs == null || rriMs <= 200 || rriMs >= 3000) return null;
    _rri.add(rriMs);
    if (_rri.length > window) _rri.removeAt(0);
    if (_rri.length < minBeats) return null;
    return (60000 / medianInt(_rri)!.toDouble()).round();
  }
}

/// band.py scalar branch of `measure()`.
int? summarizeScalarMeasure(Iterable<RealtimeSample> samples) =>
    medianInt(samples
        .where((s) => s.accepted && s.value != null)
        .map((s) => s.value!)
        .toList());

/// band.py blood-pressure branch of `measure()` (median of each component).
BpResult? summarizeBpMeasure(Iterable<RealtimeSample> samples) {
  final bp = samples
      .where((s) => s.accepted && s.bp != null)
      .map((s) => s.bp!)
      .toList();
  if (bp.isEmpty) return null;
  final sys = medianInt(bp.map((b) => b.systolic).toList());
  final dia = medianInt(bp.map((b) => b.diastolic).toList());
  final hr = medianInt(bp.map((b) => b.heartRate ?? 0).toList());
  return BpResult(sys!, dia!, (hr == null || hr == 0) ? null : hr);
}

/// cmd 21 request: little-endian "naive midnight" timestamp.
Uint8List buildHrHistoryPacket(int day, {DateTime? now}) => makeH59Packet(
    cmdHrHistoryH59, uint32Le(h59BandTimestampForDay(day, now: now)));

/// cmd 21 (HR history) frame layout — from the vendor app's `hrFrame`
/// (docs/RE_H59_PROTOCOL.md §6.3) and confirmed on real hardware:
///
/// * `idx == 0`   → header: `p[2]` = frame count, `p[3]` = sample interval
///                  in MINUTES (the band reports the interval it used).
/// * `idx == 1`   → UTC anchor: `p[2..5]` little-endian day-start seconds,
///                  `p[6..14]` the first 9 samples.
/// * `idx >= 2`   → 13 samples in `p[2..14]`, slot `9 + (idx-2)*13` counted
///                  from the anchor.
///
/// Samples are placed by INDEX, not by arrival order, so a dropped frame does
/// not shift every later sample, and the time axis uses the interval the BAND
/// reported (so changing the reading-frequency setting changes the real axis).
/// Nothing is fabricated: missing slots stay empty (`bpm == 0`).
List<HrSample> parseHrHistory(Iterable<Uint8List> packets, DateTime base,
    {bool includeGaps = false, int defaultIntervalMinutes = 5}) {
  var interval = defaultIntervalMinutes.clamp(1, 60);
  int? anchorUtc;
  // Relative slot -> bpm (index-addressed, gap tolerant).
  final bySlot = <int, int>{};
  var maxSlot = -1;

  for (final p in packets) {
    if (p.length < 3) continue;
    final idx = p[1];
    if (idx == 0xFF) break; // transfer complete
    if (idx == 0) {
      // Header: p[3] is the sample interval in minutes (real capture: 5).
      if (p.length >= 4 && p[3] >= 1 && p[3] <= 60) interval = p[3];
      continue;
    }
    if (idx == 1) {
      if (p.length < 15) continue;
      anchorUtc = p[2] | (p[3] << 8) | (p[4] << 16) | (p[5] << 24);
      for (var i = 0; i < 9; i++) {
        bySlot[i] = p[6 + i];
      }
      if (maxSlot < 8) maxSlot = 8;
      continue;
    }
    if (p.length < 15) continue;
    final start = 9 + (idx - 2) * 13;
    for (var i = 0; i < 13; i++) {
      bySlot[start + i] = p[2 + i];
    }
    if (maxSlot < start + 12) maxSlot = start + 12;
  }

  // The anchor is the day start the app requested (the band echoes it), so
  // the first sample sits at slot 0. If the band anchors later in the day,
  // shift the whole series by the real number of minutes.
  var anchorSlot = 0;
  if (anchorUtc != null) {
    final baseEncoded =
        base.millisecondsSinceEpoch ~/ 1000 + base.timeZoneOffset.inSeconds;
    final deltaMin = (anchorUtc - baseEncoded) ~/ 60;
    if (deltaMin >= 0 && deltaMin < 1440) anchorSlot = deltaMin ~/ interval;
  }

  // One day holds 1440/interval samples; never map slots past the day.
  final daySlots = max(1, 1440 ~/ interval);
  final limit = min(daySlots, maxSlot + 1);
  final out = <HrSample>[];
  for (var i = 0; i < limit; i++) {
    final v = bySlot[i] ?? 0;
    if (v == 0 && !includeGaps) continue;
    out.add(
        HrSample(base.add(Duration(minutes: interval * (i + anchorSlot))), v));
  }
  return out;
}

/// The heart-rate sample interval (minutes) the band reported in the cmd 21
/// history header (`p[3]`). Null when the band sent no header. This is the
/// band's own read-back of its logging interval — not an app-side guess.
int? parseHrHistoryInterval(Iterable<Uint8List> packets) {
  for (final p in packets) {
    if (p.length < 4) continue;
    if (p[1] == 0 && p[3] >= 1 && p[3] <= 60) return p[3];
  }
  return null;
}

/// cmd 55 / 57 request: `[day]`.
Uint8List buildSlotHistoryPacket(int cmd, int day) =>
    makeH59Packet(cmd, <int>[day & 0xFF]);

/// band.py `_slot_history` (lines 318-337) — one value per slot.
List<SlotSample> parseSlotHistory(
  Iterable<Uint8List> packets,
  DateTime base, {
  int defaultInterval = 30,
  bool includeGaps = false,
}) {
  var interval = defaultInterval;
  final values = <int, int>{};
  var maxSlot = -1;
  for (final p in packets) {
    if (p.length < 4) continue;
    final sub = p[1];
    if (sub == 0xFF) return const <SlotSample>[];
    if (sub == 0) {
      interval = p[3] != 0 ? p[3] : defaultInterval;
    } else {
      if (p.length < 15) continue;
      for (var i = 0; i < 13; i++) {
        final slot = (sub - 1) * 13 + i;
        if (slot > maxSlot) maxSlot = slot;
        final v = p[2 + i];
        if (v != 0) values[slot] = v;
      }
    }
  }
  // Real slot indices are always preserved; nothing is fabricated. [includeGaps]
  // emits empty slots (value 0) so position == real slot, never shifted left.
  final slots = <int>[
    if (includeGaps)
      ...List<int>.generate(maxSlot + 1, (i) => i)
    else
      ...values.keys,
  ]..sort();
  return <SlotSample>[
    for (final slot in slots)
      SlotSample(base.add(Duration(minutes: interval * slot)),
          values[slot] ?? 0, slot),
  ];
}

/// cmd 67 request: `[day, 0x0f, 0x00, 0x5f, 0x01]`.
Uint8List buildStepsPacket(int day) => makeH59Packet(cmdStepsH59, <int>[
      day & 0xFF,
      0x0F,
      0x00,
      0x5F,
      0x01,
    ]);

/// band.py `steps_history` (lines 525-544).
List<StepSample> parseStepsHistory(Iterable<Uint8List> packets) {
  final out = <StepSample>[];
  for (final p in packets) {
    if (p.length < 13) continue;
    final sub = p[1];
    if (sub == 0xFF || sub == 0xF0) continue;
    final year = bcdToDec(p[1]) + 2000;
    final month = bcdToDec(p[2]);
    final day = bcdToDec(p[3]);
    final timeIndex = p[4];
    final cal = p[7] | (p[8] << 8);
    final steps = p[9] | (p[10] << 8);
    final dist = p[11] | (p[12] << 8);
    if (month < 1 || month > 12 || day < 1 || day > 31) continue;
    if (timeIndex < 0 || timeIndex >= 96) continue;
    final t = DateTime(year, month, day, timeIndex ~/ 4, (timeIndex % 4) * 15);
    if (t.year != year || t.month != month || t.day != day) continue;
    out.add(StepSample(t, steps, cal, dist));
  }
  return out;
}

/// cmd 13 request (no payload).
Uint8List buildSleepHistoryPacket() => makeH59Packet(cmdSleepHistoryH59);

/// Parse a raw cmd-13 sleep day into staged segments using the repo's
/// recovered vendor stage map in `docs/RE_H59_PROTOCOL.md` (NOT the bc-0x27
/// numbering): **1=deep, 2=light, 3=awake, 4=REM, 5=mapping fallback**;
/// consecutive equal stages merged; per-stage minutes capped at 600.
///
/// HONESTY: `protocol.dart` treats the authoritative OpenH59 Python client as
/// source-of-truth and that client does NOT parse cmd-13 segments (kept raw in
/// [SleepDayRaw], "segment byte semantics unconfirmed"). This is a SEPARATE,
/// clearly-labeled best-effort port of the vendor map; it does not override
/// bc-0x27 (`parseSleepBlob`) and is NOT hardware-verified. Returns empty when
/// nothing parseable; never fabricates.
SleepDetail? parseCmd13Sleep(SleepDayRaw day) {
  const stageMap = <int, String>{1: 'deep', 2: 'light', 3: 'awake', 4: 'rem'};
  final segs = day.segments;
  final out = <SleepSegment>[];
  var i = 0;
  String? last;
  while (i + 1 < segs.length) {
    final stageType = segs[i];
    var minutes = segs[i + 1];
    i += 2;
    final name = stageMap[stageType];
    if (name == null) continue; // 5=mapping fallback / unknown -> skip
    if (minutes > 600) minutes = 600; // vendor cap
    if (minutes <= 0) continue;
    if (name == last && out.isNotEmpty) {
      final prev = out.removeLast();
      out.add(SleepSegment(name, (prev.minutes + minutes).clamp(0, 600)));
    } else {
      out.add(SleepSegment(name, minutes));
    }
    last = name;
  }
  if (out.isEmpty) return null;
  return SleepDetail(day.date, day.header, out, null);
}

/// band.py `sleep_history` (lines 347-376): raw segment bytes per day.
List<SleepDayRaw> parseSleepHistory(Iterable<Uint8List> packets) {
  final days = <SleepDayRaw>[];
  SleepDayRaw? cur;
  for (final p in packets) {
    if (p.length < 5) continue;
    final sub = p[1];
    if (sub == 0xFF) break;
    if (sub == 0x00) {
      final year = 2000 + p[2];
      final month = p[3];
      final day = p[4];
      if (month < 1 || month > 12 || day < 1 || day > 31) {
        cur = null;
        continue;
      }
      final d = DateTime(year, month, day);
      if (d.year != year || d.month != month || d.day != day) {
        cur = null;
        continue;
      }
      cur = SleepDayRaw(d, Uint8List.fromList(p), <int>[]);
      days.add(cur);
    } else if (cur != null) {
      final end = min(15, p.length);
      for (var i = 2; i < end; i++) {
        cur.segments.add(p[i]);
      }
    }
  }
  for (final d in days) {
    while (d.segments.isNotEmpty && d.segments.last == 0) {
      d.segments.removeLast();
    }
  }
  return days;
}

/// bc login handshake: `[0x01,0x01,0x00] + UTF-16(account) with BOM FF FE`
/// (band.py `_bc_login`, lines 434-445; Python 'utf-16' includes the BOM).
Uint8List bcLoginBody(String account) {
  final out = <int>[0x01, 0x01, 0x00, 0xFF, 0xFE];
  for (final unit in account.codeUnits) {
    out.add(unit & 0xFF);
    out.add((unit >> 8) & 0xFF);
  }
  return Uint8List.fromList(out);
}

/// The two frames sent by band.py `_bc_login`.
List<Uint8List> buildBcLoginFrames(String account) => <Uint8List>[
      bcFrame(bcLogin, bcLoginBody(account)),
      bcFrame(bcInit),
    ];

/// bc 0x2A request: `[(-day) & 0xFF]`.
Uint8List buildSpo2Packet(int day) => bcFrame(bcSpo2, <int>[(-day) & 0xFF]);

/// band.py `spo2_history` (lines 447-466): `[day] + 24 (min,max) pairs`.
///
/// [includeGaps] default false preserves the OpenH59 behavior (hours with no
/// reading `hi==0` omitted). Set true to keep every hour slot so positional
/// index == real hour; no reading is synthesized — `min`/`max` stay 0 and
/// callers can tell empty from measured. Real `hour` is always set.
List<Spo2Hour> parseSpo2History(Uint8List body, DateTime base,
    {bool includeGaps = false}) {
  if (body.length < 3) return const <Spo2Hour>[];
  final pairs = body.sublist(1);
  final out = <Spo2Hour>[];
  final hours = min(24, pairs.length ~/ 2);
  for (var h = 0; h < hours; h++) {
    final lo = pairs[2 * h];
    final hi = pairs[2 * h + 1];
    if (hi != 0) {
      out.add(Spo2Hour(base.add(Duration(hours: h)), h, lo, hi));
    } else if (includeGaps) {
      out.add(Spo2Hour(base.add(Duration(hours: h)), h, 0, 0));
    }
  }
  return out;
}

/// bc 0x27 request. band.py `sleep_nights()` always asks for the full blob.
Uint8List buildSleepNightsPacket() => bcFrame(bcSleep, <int>[0xFF, 0x01]);

/// band.py `_parse_sleep_blob` (lines 468-510).
///
/// [midnight] defaults to `(day) => h59MidnightForOffset(day)`, i.e.
/// `midnight_ts(day)` anchored in local time. Inject it for deterministic
/// tests or to emulate Europe/Rome on a device in another zone.
List<SleepDetail> parseSleepBlob(
  Uint8List body, {
  DateTime Function(int day)? midnight,
  DateTime? now,
}) {
  final midnightFor = midnight ?? (int d) => h59MidnightForOffset(d, now: now);
  if (body.length < 8) return const <SleepDetail>[];
  final n = body[0];
  var i = 1;
  final out = <SleepDetail>[];
  for (var record = 0; record < n; record++) {
    if (i + 6 > body.length) break;
    final idx = body[i];
    final startMin = body[i + 2] | (body[i + 3] << 8);
    final endMin = body[i + 4] | (body[i + 5] << 8);
    final dur = (endMin - startMin) % 1440;
    i += 6;
    final segs = <SleepSegment>[];
    var acc = 0;
    while (i + 2 <= body.length && acc < dur) {
      final stage = body[i];
      final du = body[i + 1];
      final name = h59SleepStages[stage];
      if (name == null) break;
      if (du != 0) segs.add(SleepSegment(name, du));
      acc += du;
      i += 2;
    }
    if (segs.isEmpty) continue;
    final base = midnightFor(idx);
    out.add(SleepDetail(
      base,
      Uint8List(0),
      segs,
      base.add(Duration(minutes: startMin)),
    ));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Conversion helpers into the app's existing models.dart types.
// ---------------------------------------------------------------------------

/// Aggregates 15-minute steps records into `models.dart` `DayRecord`s.
List<DayRecord> toDayRecords(Iterable<StepSample> samples) {
  final byDay = <DateTime, List<StepSample>>{};
  for (final s in samples) {
    final key = DateTime(s.time.year, s.time.month, s.time.day);
    (byDay[key] ??= <StepSample>[]).add(s);
  }
  final keys = byDay.keys.toList()..sort();
  return <DayRecord>[
    for (final key in keys)
      DayRecord(
        date: key,
        steps: byDay[key]!.fold(0, (a, s) => a + s.steps),
        activeMinutes:
            (byDay[key]!.fold<int>(0, (a, s) => a + s.steps) / 105).round(),
        distanceKm:
            byDay[key]!.fold<int>(0, (a, s) => a + s.distanceMeters) / 1000.0,
        calories: byDay[key]!.fold<int>(0, (a, s) => a + s.calories),
      ),
  ];
}

/// Converts a staged bc night into a `models.dart` `SleepSession`.
SleepSession toSleepSession(SleepDetail night) {
  final t = night.totals();
  final start = night.start ?? night.date;
  var cursor = 0;
  final slices = <SleepStageSlice>[];
  for (final seg in night.segments) {
    if (seg.minutes <= 0) continue;
    slices.add(SleepStageSlice(
      stage: seg.stage,
      startMinute: cursor,
      minutes: seg.minutes,
    ));
    cursor += seg.minutes;
  }
  return SleepSession(
    start: start,
    end: start.add(Duration(minutes: t['total'] ?? 0)),
    totalMinutes: t['total'] ?? 0,
    deepMinutes: t['deep'] ?? 0,
    remMinutes: t['rem'] ?? 0,
    stages: slices,
  );
}

// ---------------------------------------------------------------------------
// High-level facade
// ---------------------------------------------------------------------------

/// stateless facade: command builders + parse helpers in one place.
/// A transport calls `build*`/`request*` to write bytes, then feeds replies
/// into the matching `parse*` method (or the pure top-level functions).
class OpenH59Protocol {
  OpenH59Protocol({DateTime Function()? now, String? account})
      : _now = now ?? DateTime.now,
        _account = account ?? '';

  final DateTime Function() _now;
  final String _account;

  DateTime get now => _now();

  // -- commands -------------------------------------------------------------

  Uint8List setTime([DateTime? dt]) => buildSetTimePacket(dt ?? now);
  Uint8List battery() => makeH59Packet(cmdBatteryH59);

  /// Explicit capability request. The app relies on the set_time response;
  /// see [parseSetTimeResponse] and [buildReadCapabilitiesPacket].
  Uint8List readCapabilities() => buildReadCapabilitiesPacket();

  /// Verified teardown frames used by unbind.
  List<Uint8List> unbindFrames() => buildUnbindFrames();

  /// band.py `set_hr_logging`: `[2, enabled?1:2, interval]`.
  Uint8List setHrLogging(bool enabled, {int intervalMin = 5}) =>
      makeH59Packet(cmdHrLogH59, <int>[2, enabled ? 1 : 2, intervalMin & 0xFF]);

  /// The SDK doc's "read settings" variant of cmd 22 (`[1]`).
  Uint8List readHrLogging() => makeH59Packet(cmdHrLogH59, <int>[1]);

  Uint8List startMeasure(int rtype) => buildStartMeasurePacket(rtype);
  Uint8List stopMeasure(int rtype) => buildStopMeasurePacket(rtype);

  Uint8List requestHrHistory(int day) => buildHrHistoryPacket(day, now: now);
  Uint8List requestStressHistory(int day) =>
      buildSlotHistoryPacket(cmdStressHistoryH59, day);
  Uint8List requestHrvHistory(int day) =>
      buildSlotHistoryPacket(cmdHrvHistoryH59, day);
  Uint8List requestSteps(int day) => buildStepsPacket(day);
  Uint8List requestSleepHistory() => buildSleepHistoryPacket();

  /// bc channel bind/handshake (Python `_bc_login`).
  List<Uint8List> bindBcChannel([String? account]) =>
      buildBcLoginFrames(account ?? _account);

  Uint8List requestSpo2History(int day) => buildSpo2Packet(day);
  Uint8List requestSleepNights() => buildSleepNightsPacket();

  // -- responses ------------------------------------------------------------

  DeviceCapabilities parseSetTimeResponse(Uint8List p) => parseCapabilities(p);
  BatteryStatus? parseBatteryResponse(Uint8List p) => parseBattery(p);
  RealtimeSample parseRealtimeResponse(Uint8List p, int rtype) =>
      parseRealtimeSample(p, rtype);
  int? parseScalarMeasure(Iterable<RealtimeSample> samples) =>
      summarizeScalarMeasure(samples);
  BpResult? parseBpMeasure(Iterable<RealtimeSample> samples) =>
      summarizeBpMeasure(samples);

  List<HrSample> parseHrHistoryResponse(
    Iterable<Uint8List> packets, {
    int day = 0,
    DateTime? base,
    bool includeGaps = false,
  }) =>
      parseHrHistory(packets, base ?? h59MidnightForOffset(day, now: now),
          includeGaps: includeGaps);

  /// The heart-rate sampling interval (minutes) the band reported in the cmd
  /// 21 history header — the band's read-back of its logging interval.
  int? hrHistoryIntervalMinutes(Iterable<Uint8List> packets) =>
      parseHrHistoryInterval(packets);

  List<SlotSample> parseSlotResponse(
    Iterable<Uint8List> packets, {
    int day = 0,
    DateTime? base,
    int defaultInterval = 30,
    bool includeGaps = false,
  }) =>
      parseSlotHistory(
        packets,
        base ?? h59MidnightForOffset(day, now: now),
        defaultInterval: defaultInterval,
        includeGaps: includeGaps,
      );

  List<StepSample> parseStepsResponse(Iterable<Uint8List> packets) =>
      parseStepsHistory(packets);

  List<SleepDayRaw> parseSleepHistoryResponse(Iterable<Uint8List> packets) =>
      parseSleepHistory(packets);

  BcFrame? decodeBcFrame(Uint8List frame) => parseBcFrame(frame);

  List<Spo2Hour> parseSpo2Response(
    Uint8List body, {
    int day = 0,
    DateTime? base,
    bool includeGaps = false,
  }) =>
      parseSpo2History(body, base ?? h59MidnightForOffset(day, now: now),
          includeGaps: includeGaps);

  List<SleepDetail> parseSleepBlobResponse(
    Uint8List body, {
    DateTime Function(int day)? midnight,
  }) =>
      parseSleepBlob(body, midnight: midnight, now: now);
}

// ---------------------------------------------------------------------------
// AI summary — faithful port of index.php `action=ai_prompt` (lines 207-402)
// ---------------------------------------------------------------------------

/// Signed/diastolic pair for an on-demand BP measurement with its timestamp.
class AiBpSample {
  const AiBpSample(this.time, this.systolic, this.diastolic);

  final DateTime time;
  final double systolic;
  final double diastolic;
}

/// Aggregated input for [buildAiSummary]. Keys are normalised to local dates.
class AiSamples {
  AiSamples({
    Map<DateTime, List<int>>? hrBpm,
    Map<DateTime, List<int>>? spo2,
    Map<DateTime, List<int>>? stress,
    Map<DateTime, List<int>>? hrvMs,
    Map<DateTime, List<StepSample>>? steps,
    Map<DateTime, List<AiBpSample>>? bp,
    Map<DateTime, List<SleepSegment>>? sleep,
    Map<DateTime, String>? notes,
  })  : hrBpm = _normalizeMap(hrBpm ?? const <DateTime, List<int>>{}),
        spo2 = _normalizeMap(spo2 ?? const <DateTime, List<int>>{}),
        stress = _normalizeMap(stress ?? const <DateTime, List<int>>{}),
        hrvMs = _normalizeMap(hrvMs ?? const <DateTime, List<int>>{}),
        steps = _normalizeMap(steps ?? const <DateTime, List<StepSample>>{}),
        bp = _normalizeMap(bp ?? const <DateTime, List<AiBpSample>>{}),
        sleep = _normalizeMap(sleep ?? const <DateTime, List<SleepSegment>>{}),
        notes = _normalizeNotes(notes ?? const <DateTime, String>{});

  final Map<DateTime, List<int>> hrBpm;
  final Map<DateTime, List<int>> spo2;
  final Map<DateTime, List<int>> stress;
  final Map<DateTime, List<int>> hrvMs;
  final Map<DateTime, List<StepSample>> steps;
  final Map<DateTime, List<AiBpSample>> bp;
  final Map<DateTime, List<SleepSegment>> sleep;
  final Map<DateTime, String> notes;

  /// Convenience constructor from the typed parser outputs.
  factory AiSamples.fromProtocol({
    Iterable<HrSample>? hr,
    Iterable<SlotSample>? stress,
    Iterable<SlotSample>? hrvMs,
    Iterable<Spo2Hour>? spo2,
    Iterable<StepSample>? steps,
    Iterable<AiBpSample>? bp,
    Iterable<SleepDetail>? sleep,
    Map<DateTime, String>? notes,
  }) {
    return AiSamples(
      hrBpm: _byDay<HrSample, int>(
          hr ?? const <HrSample>[], (s) => s.time, (s) => s.bpm),
      stress: _byDay<SlotSample, int>(
          stress ?? const <SlotSample>[], (s) => s.time, (s) => s.value),
      hrvMs: _byDay<SlotSample, int>(
          hrvMs ?? const <SlotSample>[], (s) => s.time, (s) => s.value),
      spo2: _byDay<Spo2Hour, int>(
          spo2 ?? const <Spo2Hour>[], (s) => s.time, (s) => s.max),
      steps: _byDay<StepSample, StepSample>(
          steps ?? const <StepSample>[], (s) => s.time, (s) => s),
      bp: _byDay<AiBpSample, AiBpSample>(
          bp ?? const <AiBpSample>[], (s) => s.time, (s) => s),
      sleep: _byDayNights(sleep ?? const <SleepDetail>[]),
      notes: notes,
    );
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static Map<DateTime, List<T>> _normalizeMap<T>(
    Map<DateTime, List<T>> src,
  ) {
    final out = <DateTime, List<T>>{};
    src.forEach((k, v) => out[_day(k)] = <T>[...v]);
    return out;
  }

  static Map<DateTime, String> _normalizeNotes(Map<DateTime, String> src) {
    final out = <DateTime, String>{};
    src.forEach((k, v) {
      final n = v.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (n.isNotEmpty) out[_day(k)] = n;
    });
    return out;
  }

  static Map<DateTime, List<R>> _byDay<T, R>(
    Iterable<T> items,
    DateTime Function(T) time,
    R Function(T) value,
  ) {
    final out = <DateTime, List<R>>{};
    for (final item in items) {
      final key = _day(time(item));
      (out[key] ??= <R>[]).add(value(item));
    }
    return out;
  }

  static Map<DateTime, List<SleepSegment>> _byDayNights(
    Iterable<SleepDetail> nights,
  ) {
    final out = <DateTime, List<SleepSegment>>{};
    for (final night in nights) {
      final key = _day(night.date);
      (out[key] ??= <SleepSegment>[]).addAll(night.segments);
    }
    return out;
  }
}

/// Result of [buildAiSummary]: the ready-to-send prompt plus a little metadata.
class AiSummary {
  const AiSummary({
    required this.prompt,
    required this.dayCount,
    required this.firstDay,
    required this.lastDay,
    required this.recentDays,
    required this.olderDays,
  });

  final String prompt;
  final int dayCount;
  final String firstDay;
  final String lastDay;
  final int recentDays;
  final int olderDays;

  @override
  String toString() => 'AiSummary(days=$dayCount, recent=$recentDays, '
      'older=$olderDays, chars=${prompt.length})';
}

// Static prompt blocks copied verbatim from index.php lines 307-341.
const String _aiHeader = '''
Sei un assistente prudente per insight di benessere; NON sei un medico.

Analizza i dati di salute raccolti da un braccialetto fitness (modello H59) relativi a un singolo utente negli ultimi 6 mesi. Valuta i dati esclusivamente dal punto di vista sanitario.

== ISTRUZIONI ==
1. Riassumi lo stato di salute generale che emerge dai dati.
2. Individua le tendenze nel tempo (miglioramenti o peggioramenti) per ciascuna metrica.
3. Segnala valori anomali o potenziali campanelli d'allarme (es. SpO2 bassa, battito a riposo elevato, HRV in calo, sonno insufficiente, pressione alta), distinguendo le anomalie PERSISTENTI dai singoli valori isolati che possono essere artefatti del sensore (vedi NOTA SULLA QUALITÀ DEI DATI).
4. Evidenzia possibili correlazioni tra le metriche (es. stress alto ↔ HRV basso ↔ sonno scarso).
5. Fornisci consigli pratici e personalizzati per migliorare i parametri.
6. Indica chiaramente quando sarebbe opportuno consultare un medico.
7. Tieni conto delle NOTE PERSONALI scritte dall'utente (sezione dedicata più sotto): usale per interpretare i valori osservati (es. attività fisica, viaggi, alimentazione, stress, malesseri) e per rendere analisi e consigli più pertinenti alla sua vita reale. Distingui ciò che è spiegato da una nota (atteso) da ciò che resta inspiegato (da approfondire).
IMPORTANTE: questa è un'analisi informativa e NON sostituisce il parere di un medico.

== METRICHE E UNITÀ ==
- Battito (HR): battiti al minuto (bpm). A riposo tipico 60-100.
- SpO2: saturazione dell'ossigeno nel sangue (%). Normale >= 95%.
- Stress: indice 0-100 (più alto = più stress).
- HRV: variabilità della frequenza cardiaca (ms). Più alto = generalmente migliore.
- Passi / Calorie (kcal) / Distanza (m): attività fisica giornaliera.
- Sonno: minuti totali e suddivisione in fasi (leggero, profondo, REM, sveglio).
- Pressione (PA): sistolica/diastolica (mmHg). Riferimento ~120/80.

== NOTA SULLA QUALITÀ DEI DATI ==
I dati provengono da un sensore ottico da polso (H59) che può occasionalmente produrre letture errate ISOLATE (cali o picchi momentanei non fisiologici). Per limitarne l'effetto, i valori min/max giornalieri qui riportati NON sono il minimo/massimo assoluto del giorno ma il 5°/95° percentile: quindi hr_min ≈ battito a riposo e hr_max ≈ picco sotto sforzo, già ripuliti dai singoli glitch.
Di conseguenza:
- Considera attendibili soprattutto le anomalie PERSISTENTI o RICORRENTI (su più ore o più giorni), non i singoli valori fuori scala.
- Se un valore appare clinicamente implausibile e non è confermato dal contesto (giorni vicini, altre metriche correlate), trattalo come probabile artefatto del sensore e segnalalo come tale, senza darlo per certo né costruirci sopra un allarme.

''';

const String _aiTwoLevelIntro = '''
I dati giornalieri sono su DUE livelli: gli ULTIMI 7 GIORNI in dettaglio completo (usali per i consigli azionabili) e i MESI PRECEDENTI come recap sintetico (usalo per i trend di lungo periodo). I 7 giorni recenti NON sono ripetuti nel recap.

== ULTIMI 7 GIORNI (dettaglio, CSV) ==
data,hr_med,hr_min,hr_max,spo2_med,spo2_min,stress_med,stress_max,hrv_med,passi,kcal,dist_m,sonno_tot_min,sonno_leggero,sonno_profondo,sonno_rem,sonno_sveglio,pa_sist,pa_diast
''';

const String _aiOlderHeader =
    'data,hr_med,hr_min,hr_max,spo2_med,spo2_min,stress_med,hrv_med,passi,sonno_tot_min';

const String _aiNotesIntro = '''
== NOTE PERSONALI DELL'UTENTE (contesto qualitativo) ==
Annotazioni scritte dall'utente per spiegare cosa è successo in certi giorni o fasce orarie (attività fisica, eventi, viaggi, alimentazione, malesseri...). NON sono dati clinici ma contesto reale: usale per interpretare i numeri e personalizzare consigli e segnalazioni (es. molti passi e battito alto in un giorno con nota "corsa" sono attesi; un sonno scarso con nota "viaggio" non è un campanello d'allarme). Formato: una riga per giorno, "data: nota".
''';

/// Internal per-day aggregates used while building the prompt.
class _Agg {
  final hr = <int>[];
  final spo2 = <int>[];
  final stress = <int>[];
  final hrv = <int>[];
  int steps = 0;
  int cal = 0;
  int dist = 0;
  bool hasSteps = false;
  final sys = <double>[];
  final dia = <double>[];
  final sleep = <String, int>{
    'light': 0,
    'deep': 0,
    'rem': 0,
    'awake': 0,
  };
  bool hasSleep = false;
  String? note;
}

/// PHP `PERCENT_RANK()`-based robust edge: 5th/95th percentile when there are
/// at least 12 samples, raw min/max otherwise (index.php lines 240-261).
int _robustEdge(List<int> values, {required bool low}) {
  if (values.isEmpty) return 0;
  if (values.length < 12) {
    return low ? values.reduce(min) : values.reduce(max);
  }
  final sorted = <int>[...values]..sort();
  final n = sorted.length;
  final candidates = <int>[];
  for (var i = 0; i < n; i++) {
    final rank = sorted.indexWhere((v) => v == sorted[i]) + 1;
    final pr = n == 1 ? 0.0 : (rank - 1) / (n - 1);
    if (low ? pr >= 0.05 : pr <= 0.95) candidates.add(sorted[i]);
  }
  if (candidates.isEmpty) return low ? sorted.first : sorted.last;
  return low ? candidates.reduce(min) : candidates.reduce(max);
}

String _num(double v) {
  var s = v.toStringAsFixed(1);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s.isEmpty ? '0' : s;
}

String _avgStr(List<num> xs) => xs.isEmpty
    ? '—'
    : _num(xs.fold<num>(0, (a, b) => a + b).toDouble() / xs.length);
String _minStr(List<num> xs) =>
    xs.isEmpty ? '—' : _num(xs.reduce(min).toDouble());
String _maxStr(List<num> xs) =>
    xs.isEmpty ? '—' : _num(xs.reduce(max).toDouble());
String _sumStr(List<num> xs) =>
    xs.isEmpty ? '—' : _num(xs.fold<num>(0, (a, b) => a + b).toDouble());
String _cell(num? v) => v == null ? '' : _num(v.toDouble());

String _dateStr(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Builds the same aggregated 6-month / 7-day-detail summary OpenH59 sends to
/// its AI model (index.php `action=ai_prompt`), but returns it as a string so
/// the Flutter app can hand it to Gemini. The prompt text is Italian and
/// verbatim from the Python project's dashboard.
AiSummary buildAiSummary(AiSamples input, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final startDate = DateTime(n.year, n.month - 6, n.day);
  final cut7 =
      DateTime(n.year, n.month, n.day).subtract(const Duration(days: 7));
  final utcNow = n.toUtc();
  final startUtc = DateTime(
    utcNow.year,
    utcNow.month - 6,
    utcNow.day,
    utcNow.hour,
    utcNow.minute,
    utcNow.second,
  );

  bool inWindow(DateTime day) => !day.isBefore(startDate);
  bool sampleInWindow(DateTime t) => !t.toUtc().isBefore(startUtc);

  final days = <DateTime, _Agg>{};
  _Agg aggFor(DateTime d) => days.putIfAbsent(d, _Agg.new);
  void put(DateTime d, void Function(_Agg) f) => f(aggFor(d));

  for (final e in input.hrBpm.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) => a.hr.addAll(e.value));
  }
  for (final e in input.spo2.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) => a.spo2.addAll(e.value));
  }
  for (final e in input.stress.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) => a.stress.addAll(e.value));
  }
  for (final e in input.hrvMs.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) => a.hrv.addAll(e.value));
  }
  for (final e in input.steps.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) {
      for (final s in e.value) {
        a.hasSteps = true;
        a.steps += s.steps;
        a.cal += s.calories;
        a.dist += s.distanceMeters;
      }
    });
  }
  for (final e in input.bp.entries) {
    if (!inWindow(e.key)) continue;
    for (final b in e.value) {
      if (!sampleInWindow(b.time)) continue;
      put(e.key, (a) {
        a.sys.add(b.systolic);
        a.dia.add(b.diastolic);
      });
    }
  }
  for (final e in input.sleep.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) {
      for (final s in e.value) {
        a.hasSleep = true;
        a.sleep[s.stage] = (a.sleep[s.stage] ?? 0) + s.minutes;
      }
    });
  }
  for (final e in input.notes.entries) {
    if (!inWindow(e.key)) continue;
    put(e.key, (a) => a.note = e.value);
  }

  final keys = days.keys.toList()..sort();
  final colHrAvg = <num>[];
  final colHrMin = <num>[];
  final colHrMax = <num>[];
  final colSpo2Avg = <num>[];
  final colSpo2Min = <num>[];
  final colStressAvg = <num>[];
  final colStressMax = <num>[];
  final colHrvAvg = <num>[];
  final colSteps = <num>[];
  final colSys = <num>[];
  final colDia = <num>[];
  final colSleepTotal = <num>[];
  final metrics = <DateTime, Map<String, num>>{};

  for (final k in keys) {
    final a = days[k]!;
    final m = <String, num>{};
    if (a.hr.isNotEmpty) {
      m['hr_a'] = a.hr.fold<num>(0, (x, y) => x + y) / a.hr.length;
      m['hr_mn'] = _robustEdge(a.hr, low: true);
      m['hr_mx'] = _robustEdge(a.hr, low: false);
      colHrAvg.add(m['hr_a']!);
      colHrMin.add(m['hr_mn']!);
      colHrMax.add(m['hr_mx']!);
    }
    if (a.spo2.isNotEmpty) {
      m['spo2_a'] = a.spo2.fold<num>(0, (x, y) => x + y) / a.spo2.length;
      m['spo2_mn'] = _robustEdge(a.spo2, low: true);
      colSpo2Avg.add(m['spo2_a']!);
      colSpo2Min.add(m['spo2_mn']!);
    }
    if (a.stress.isNotEmpty) {
      m['stress_a'] = a.stress.fold<num>(0, (x, y) => x + y) / a.stress.length;
      m['stress_mx'] = _robustEdge(a.stress, low: false);
      colStressAvg.add(m['stress_a']!);
      colStressMax.add(m['stress_mx']!);
    }
    if (a.hrv.isNotEmpty) {
      m['hrv_a'] = a.hrv.fold<num>(0, (x, y) => x + y) / a.hrv.length;
      colHrvAvg.add(m['hrv_a']!);
    }
    if (a.hasSteps) {
      m['steps'] = a.steps;
      m['cal'] = a.cal;
      m['dist'] = a.dist;
      colSteps.add(a.steps);
    }
    if (a.sys.isNotEmpty) {
      m['sys'] = a.sys.fold<num>(0, (x, y) => x + y) / a.sys.length;
      m['dia'] = a.dia.fold<num>(0, (x, y) => x + y) / a.dia.length;
      colSys.add(m['sys']!);
      colDia.add(m['dia']!);
    }
    if (a.hasSleep) {
      final total = a.sleep.values.fold<int>(0, (x, y) => x + y);
      m['sleep_tot'] = total;
      m['sleep_light'] = a.sleep['light'] ?? 0;
      m['sleep_deep'] = a.sleep['deep'] ?? 0;
      m['sleep_rem'] = a.sleep['rem'] ?? 0;
      m['sleep_awake'] = a.sleep['awake'] ?? 0;
      colSleepTotal.add(total);
    }
    metrics[k] = m;
  }

  final buf = StringBuffer();
  buf.write(_aiHeader);
  buf.writeln('== RIEPILOGO PERIODO ==');
  buf.writeln(
    'Intervallo: dal ${keys.isEmpty ? '—' : _dateStr(keys.first)} al '
    '${keys.isEmpty ? '—' : _dateStr(keys.last)} — ${days.length} giorni con dati.',
  );
  buf.writeln(
    'Battito: media ${_avgStr(colHrAvg)} bpm '
    '(min giornaliero ${_minStr(colHrMin)}, picco ${_maxStr(colHrMax)}).',
  );
  buf.writeln(
    'SpO2: media ${_avgStr(colSpo2Avg)}% (minimo ${_minStr(colSpo2Min)}%).',
  );
  buf.writeln(
    'Stress: media ${_avgStr(colStressAvg)} (picco ${_maxStr(colStressMax)}).',
  );
  buf.writeln('HRV: media ${_avgStr(colHrvAvg)} ms.');
  buf.writeln(
    'Passi: totale ${_sumStr(colSteps)}, media ${_avgStr(colSteps)}/giorno.',
  );
  buf.writeln(
    'Pressione: media ${_avgStr(colSys)}/${_avgStr(colDia)} mmHg.',
  );
  final sleepHours = colSleepTotal.isEmpty
      ? '—'
      : '${_num(colSleepTotal.fold<num>(0, (a, b) => a + b).toDouble() / colSleepTotal.length / 60)}h';
  buf.writeln(
    'Sonno: media $sleepHours a notte '
    '(${colSleepTotal.length} notti registrate).',
  );

  buf.writeln(); // blank line before the two-level detail sections
  buf.write(_aiTwoLevelIntro);
  final recent = keys.where((k) => k.isAfter(cut7)).toList();
  final older = keys.where((k) => !k.isAfter(cut7)).toList();
  String recentRow(DateTime k) {
    final m = metrics[k]!;
    final s = days[k]!.hasSleep;
    return <String>[
      _dateStr(k),
      _cell(m['hr_a']),
      _cell(m['hr_mn']),
      _cell(m['hr_mx']),
      _cell(m['spo2_a']),
      _cell(m['spo2_mn']),
      _cell(m['stress_a']),
      _cell(m['stress_mx']),
      _cell(m['hrv_a']),
      _cell(m['steps']),
      _cell(m['cal']),
      _cell(m['dist']),
      s ? '${m['sleep_tot']}' : '',
      s ? '${m['sleep_light']}' : '',
      s ? '${m['sleep_deep']}' : '',
      s ? '${m['sleep_rem']}' : '',
      s ? '${m['sleep_awake']}' : '',
      _cell(m['sys']),
      _cell(m['dia']),
    ].join(',');
  }

  for (final k in recent) {
    buf.writeln(recentRow(k));
  }
  if (recent.isEmpty) buf.writeln('(nessun dato negli ultimi 7 giorni)');

  buf.writeln('\n== MESI PRECEDENTI (recap giornaliero, CSV) ==');
  buf.writeln(_aiOlderHeader);
  String olderRow(DateTime k) {
    final m = metrics[k]!;
    return <String>[
      _dateStr(k),
      _cell(m['hr_a']),
      _cell(m['hr_mn']),
      _cell(m['hr_mx']),
      _cell(m['spo2_a']),
      _cell(m['spo2_mn']),
      _cell(m['stress_a']),
      _cell(m['hrv_a']),
      _cell(m['steps']),
      days[k]!.hasSleep ? '${m['sleep_tot']}' : '',
    ].join(',');
  }

  for (final k in older) {
    buf.writeln(olderRow(k));
  }
  if (older.isEmpty) buf.writeln('(nessun dato nei mesi precedenti)');

  buf.writeln(); // blank line before personal notes
  buf.write(_aiNotesIntro);
  final notes = <DateTime, String>{
    for (final k in keys)
      if (days[k]!.note != null) k: days[k]!.note!,
  };
  if (notes.isEmpty) {
    buf.writeln('(nessuna nota inserita dall\'utente)');
  } else {
    notes.forEach((k, v) => buf.writeln('${_dateStr(k)}: $v'));
  }

  buf.writeln(
    '== FINE DATI ==\n\nProcedi ora con l\'analisi sanitaria seguendo le istruzioni qui sopra.',
  );

  return AiSummary(
    prompt: buf.toString(),
    dayCount: days.length,
    firstDay: keys.isEmpty ? '—' : _dateStr(keys.first),
    lastDay: keys.isEmpty ? '—' : _dateStr(keys.last),
    recentDays: recent.length,
    olderDays: older.length,
  );
}
