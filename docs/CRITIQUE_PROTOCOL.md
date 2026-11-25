# Protocol correctness audit — `protocol.dart`, `ble.dart`, `device_features.dart`

**Role:** independent protocol correctness audit. No app source was modified by this audit.
**Date:** 2026-11-23.
**Authority order used for adjudication** (as declared in `lib/protocol.dart:1-7` and `docs/PORT_OPENH59.md:5-11`):

1. `C:\Users\krish\AppData\Local\Temp\openh59\band.py` — working Python client for the user's exact H59 band. Wins all conflicts.
2. `collect.py`, `setup.py`, `bc_test.py`, `docs/APPUNTI-TECNICI.md` — call-order and verified byte examples.
3. `docs/RE_VENDOR_SDK.md`, `docs/RE_SDK_PDF.md`, `docs/RE_H59_PROTOCOL.md`, `docs/RE_QWATCH_PROTOCOL.md` — bytecode/teardown evidence for opcodes, UUIDs, framing. These describe *different apps/device generations* (H59 old app, QWatch Pro, QRing vendor SDK) and are used as corroboration, not overrides.

**Bottom line:** the pure Dart protocol layer (`lib/protocol.dart`) is a close, line-for-line port of `band.py` and is largely correct. The BLE transport (`lib/ble.dart`) contains **three first-contact-fatal defects**: all bc/SPP requests are written to the NUS characteristic, the battery parser consumes every notification live-HR never gets parsed, and the bc login is performed with an empty account. Real-hardware communication **will not work on the first try**.

**Score: 5 / 10 overall**

| File | Score | Reason |
|---|---:|---|
| `lib/protocol.dart` (pure encoder/parsers) | **9/10** | Faithful port of `band.py`; correct CRC, endianness, offsets, payloads, opcodes. Minor: stricter CRC receive policy than the Python source; timezone is host-local instead of Europe/Rome. |
| `lib/ble.dart` (transport/routing) | **3/10** | Wrong GATT characteristic for the entire bc channel; no opcode-based frame routing; empty bc account; NUS responses not collected. |
| `lib/device_features.dart` (device control) | **6/10** | Command keys and the handful of "verified" frames check out; several payload layouts are explicitly inferred and two of them conflict with the vendor's own factories. Honest stubs, no invented high-risk opcodes. |

---

## Findings at a glance

| ID | Area | Verdict | Severity | One-line finding |
|---|---|---|---|---|
| F1 | bc/SPP write routing | **VERIFIED-WRONG** | P0 | `kSppWrite` is declared but never discovered; all `0xBC` frames go out on NUS `6e400002`. |
| F2 | NUS frame routing | **VERIFIED-WRONG** | P0 | `parseBattery()` has no `p[0]==3` gate, so `_onFrame()` swallows every 16-byte frame as a battery reading; live HR is never decoded. |
| F3 | bc login | **VERIFIED-WRONG** | P0 | `bindBcChannel()` is called with no account → login body is `01 01 00 FF FE` with no username. Python uses configured `BAND_ACCOUNT`. |
| F4 | realtime parser gate | **VERIFIED-WRONG** | P1 | `parseRealtimeSample()` never checks `p[0]==105`; history frames with `p[1]==1, p[2]==0` can be misread as HR. |
| F5 | stopHr payload | **CONFLICT (Python wins)** | P1 | Dart matches `band.py` `[rtype,0,0]`, but SDK teardown documents `write(0x6A,[1,1,0])`. `stopHr()` is **not** missing in Dart — it is called by `sync()`. |
| F6 | HR alert payload | **SUSPECT** | P1 | Dart omits the vendor's `startInterval` field. |
| F7 | touch config payload | **SUSPECT** | P1 | Leading sub-byte `2` vs vendor's `type = 9/0`; `type` vs `appType` conflated. |
| F8 | history completeness | **SUSPECT** | P2 | `sync()` never requests stress (55) / HRV (57) though `collect.py` does. |
| F9 | bc receive strictness | **SUSPECT** | P2 | `verifyCrc: true` drops frames silently; Python never verifies received CRC. |
| F10 | CRC poly/init | **CONFIRMED-CORRECT** | — | `0xFFFF`/`0xA001` matches `band.py`, `RE_VENDOR_SDK`, and the *literals* in both other docs; their prose calling it `0x1021`/`0x8408` is self-contradictory. |
| F11 | UUIDs / frame format / endianness / offsets / bc action codes | **CONFIRMED-CORRECT** | — | All byte-level values match the Python source. |
| F12 | "verified" claims in `device_features.dart` | **CONFIRMED-CORRECT (keys)** / **SUSPECT (2 payloads)** | P2 | Key bytes check out; find-band/alarm/HR-interval frames are right; power-off stub is honest. |

---

## Detailed findings — side by side

### F1 — bc channel frames sent to the wrong GATT characteristic — **VERIFIED-WRONG (P0)**

`band.py` writes every bc frame to `BC_WRITE` (`de5bf72a`), explicitly *not* to NUS `RX`:

```python
# band.py:38
BC_WRITE = "de5bf72a-d711-4e47-af26-65e3012a5dc7"
# band.py:407-411
async def _bc_send(self, typ: int, body: bytes = b"") -> None:
    assert self.client is not None
    frame = bc_frame(typ, body)
    _bclog(f"TX type=0x{typ:02x}", frame)
    await self.client.write_gatt_char(BC_WRITE, frame, response=False)
```

```dart
// ble.dart:15-17
const String kSppService = 'de5bf728-d711-4e47-af26-65e3012a5dc7';
const String kSppNotify = 'de5bf729-d711-4e47-af26-65e3012a5dc7';
const String kSppWrite = 'de5bf72a-d711-4e47-af26-65e3012a5dc7'; // declared, never used again
// ble.dart:173-180 — discovery assigns only _tx, _rx, _sppRx
final u = c.uuid.str.toLowerCase().replaceAll('-', '');
if (u.endsWith(kWrite.replaceAll('-', ''))) _tx = c;
if (u.endsWith(kNotify.replaceAll('-', ''))) _rx = c;
if (u.endsWith(kSppNotify.replaceAll('-', ''))) _sppRx = c;
// ble.dart:207-212 — every write goes to NUS
Future<void> _send(Uint8List bytes) async {
  final c = _tx;
  if (c == null || !c.device.isConnected) return;
  debugPrint('[BLE] TX $bytes');
  await c.write(bytes, withoutResponse: c.properties.writeWithoutResponse);
}
// ble.dart:246-253
await stopHr();
for (final frame in _protocol.bindBcChannel()) {
  await _send(frame);                 // <-- login 0x4A + init 0x30 to NUS RX
}
...
await _send(_protocol.requestSpo2History(0)); // <-- bc 0x2A to NUS RX
```

`_sppWrite` does not exist anywhere in `ble.dart` (verified by search). Corroboration: `APPUNTI-TECNICI.md:60` and `RE_VENDOR_SDK.md:440-442` both name `de5bf72a` as `SERIAL_PORT_CHARACTER_WRITE`; `PORT_OPENH59.md:97-98` tells the transport to "send bc requests on `bcWriteUuid`" — the transport ignores that note.

**Impact:** 100% of bc traffic (login, init, SpO2 history 0x2A, sleep blob 0x27) is undeliverable. No SpO2 history, no sleep stages, ever. `BcFrameDecoder` will sit idle on `_sppRx`. This alone fails first-try hardware communication.

---

### F2 — battery parser has no opcode gate; it eats every NUS frame — **VERIFIED-WRONG (P0)**

Python routes by `frame[0]` before any parser sees the payload:

```python
# band.py:188-195
def _on_tx(self, _, data: bytearray) -> None:
    b = bytes(data)
    if b[0] == CMD_REALTIME:              # 105
        self._rt_q.put_nowait(b)
    else:
        self._other[b[0]] = b
        if self._collecting:
            self._hist.append(b)
# band.py:239-247 — battery() reads only the frame stored under key 3
p = self._other[CMD_BATTERY]
return p[1], bool(p[2])
```

The SDK teardown adds explicit guards:

```js
// RE_H59_PROTOCOL.md:183-185
if (frame[0] !== 0x03 || !(frame[1] > 0) || frame[1] > 100) return null;
return { percent: frame[1], charging: frame[2] === 1 };
```

The Dart parser checks **none** of these:

```dart
// protocol.dart:476-480
BatteryStatus? parseBattery(Uint8List p) {
  if (p.length < 3) return null;
  return BatteryStatus(p[1], p[2] != 0);
}
// ble.dart:267-281 — battery is tested FIRST and returns early
void _onFrame(Uint8List f) {
  final battery = _protocol.parseBatteryResponse(f);
  if (battery != null) {
    _readings.add(BandReading(battery: battery.level, charging: battery.charging));
    return;                                  // <-- unconditional early return
  }
  final sample = _protocol.parseRealtimeResponse(f, OpenH59Rt.heartRate);
  ...
}
```

Every frame emitted by `H59FrameDecoder` is exactly 16 bytes, so `parseBattery` **always** returns non-null. A live HR frame `69 01 01 3C ...` becomes `BatteryStatus(level=1, charging=false)` and returns before `parseRealtimeResponse` is reached.

**Impact:** live HR is never emitted; the UI sees a bogus battery level (the opcode byte) for every notification. Also, `set-time`, HR-history, steps and sleep responses are all mislabelled as battery. This is a second, independent first-contact failure.

---

### F3 — bc login with an empty account — **VERIFIED-WRONG (P0)**

```python
# band.py:434-445
async def _bc_login(self) -> bool:
    from config import BAND_ACCOUNT
    if not self._bc_ready:
        return False
    body = b"\x01\x01\x00" + BAND_ACCOUNT.encode("utf-16")  # 'utf-16' include il BOM ff fe
    await self._bc_send(BC_LOGIN, body)
    await asyncio.sleep(0.4)
    await self._bc_send(BC_INIT)
    await asyncio.sleep(0.4)
    self._bc_drain()
    return True
# bc_test.py:17 / :29
from config import BAND_ADDRESS, BAND_ACCOUNT
print(f"Account handshake: {BAND_ACCOUNT}")
```

```dart
// protocol.dart:701-708 — encoder itself is correct
Uint8List bcLoginBody(String account) {
  final out = <int>[0x01, 0x01, 0x00, 0xFF, 0xFE];
  for (final unit in account.codeUnits) { out.add(unit & 0xFF); out.add((unit >> 8) & 0xFF); }
  return Uint8List.fromList(out);
}
// protocol.dart:830-832
OpenH59Protocol({DateTime Function()? now, String? account})
    : _now = now ?? DateTime.now,
      _account = account ?? '';        // <-- silent empty default
// ble.dart:67
final OpenH59Protocol _protocol = OpenH59Protocol();   // no account supplied
// ble.dart:247
for (final frame in _protocol.bindBcChannel()) { ... }  // no account argument
```

The resulting login body is only `01 01 00 FF FE` — five bytes, no QWatch username. `APPUNTI-TECNICI.md:62` states the handshake is "login `0x4A` con l'account dell'app ... configurabile via `.env` (`BAND_ACCOUNT`)" and that the account is the QWatch username (part before `@`).

**Impact:** even after fixing F1, the device is likely to reject the bc session, so all bc reads still fail. The encoder is right; the *wiring* is not.

---

### F4 — realtime parser lacks an opcode gate — **VERIFIED-WRONG (P1, masked by F2)**

```python
# band.py:263
if len(p) < 7 or p[1] != rtype or p[2] != 0:
```
```js
// RE_H59_PROTOCOL.md:224-226 (mandatory dispatcher)
op = frame[0] & 0x7F;
if (op !== SYNC_OP[plan.kind]) { warn('[H59SYNC] dropping foreign frame ...'); return; }
```
```dart
// protocol.dart:498-500
final matches = p[1] == rtype && p[2] == 0;   // no p[0] / 0x7F check
```

An HR-history packet (`cmd 21`) with `p[1] == 1` (the UTC-anchor packet index) and `p[2] == 0` in the timestamp is accepted as an HR sample. The same class of bug is the documented `parsePpg` cross-talk in `RE_H59_PROTOCOL.md §7.1`. `parseCapabilities()` (`protocol.dart:463-473`) and `parseStepsHistory()` likewise do not gate on `p[0]`, but those are only called explicitly with the matching response stream, so the risk is lower.

**Impact:** sporadic fake HR values during history sync, once F2 is fixed.

---

### F5 — stopHr payload: conflict, and the "missing stopHr" claim is FALSE — **CONFLICT (Python wins) — P1**

The SDK teardown documents a different stop payload than the working Python client:

```js
// RE_H59_PROTOCOL.md:115 (fn 9512)
// Stop HR | 0x6A | Array: [1, 1, 0] | 6A 01 01 00 ... 00 6C
// RE_H59_PROTOCOL.md:278-292 — MUST be called before large-data collection
// 1. Call stopHr() (fn 9512: write(0x6A,[1,1,0]) → 6A 01 01 00 … 00 6C)
//    — and stopRawPpg() … before starting any LargeData collection, and await completion.
```
```python
# band.py:276-277 (the authoritative client)
finally:
    await self._send(make_packet(CMD_REALTIME_STOP, bytes([rtype, 0, 0])))
```
```dart
// protocol.dart:486-487
Uint8List buildStopMeasurePacket(int rtype) =>
    makeH59Packet(cmdRealtimeStopH59, <int>[rtype, 0, 0]);
// ble.dart:227-242 — stopHr() exists, and ble.dart:246 calls it inside sync()
Future<void> stopHr() async {
  if (_stopping) return;
  _stopping = true;
  try {
    if (_liveHr) {
      await _send(_protocol.stopMeasure(OpenH59Rt.heartRate));
      await _send(_protocol.setHrLogging(false));
    }
    _liveHr = false;
    _hrPoll?.cancel();
    _hrPoll = null;
    await Future<void>.delayed(const Duration(milliseconds: 400));
  } finally { _stopping = false; }
}
```

**Adjudication:** Dart is byte-identical to `band.py` → **CONFIRMED-CORRECT under the declared hierarchy**. The `0x6A 01 01 00 ... 6C` frame belongs to the older h59 app teardown, which is a different firmware generation; the task's "missing stopHr" suspicion is **not confirmed** — `stopHr()` is present, called at the top of `sync()`, and cancels the 5-second polling timer. Residual risk: if the band in fact expects the SDK form `[1,1,0]`, the stop is a no-op; verify on hardware, but do not "fix" it away from `band.py` without a capture.

Related: `startMeasure` (`protocol.dart:483-484` → `69 01 01 ... 6B`) matches `band.py:253`, while `RE_H59_PROTOCOL.md:114` records the old app's `69 01 00 ... 6A`. Same adjudication.

---

### F6 — `setHrAlerts` payload probably missing a field — **SUSPECT (P1)**

```java
// RE_VENDOR_SDK.md:272 / :795 and RE_SDK_PDF.md:306
HeartRateSettingReq.getWriteInstance(enable, interval, startInterval, low, high)
// sample: getWriteInstance(true, 10, 10, 40, 110)  -> enable, interval, start, low, high
```
```dart
// device_features.dart:349-360
Uint8List setHrAlerts({required int lowBpm, required int highBpm, int intervalMinutes = 10}) =>
    makeH59Packet(0x16, <int>[
      2, 1, intervalMinutes.clamp(0, 255).toInt(),
      lowBpm.clamp(0, 255).toInt(), highBpm.clamp(0, 255).toInt(),
    ]);
```

The vendor factory carries five business fields; the Dart frame carries four after the `2` write sub-byte (enable, interval, low, high) — no `startInterval`. The 3-byte form in `setHrInterval` (`[2, flag, interval]`) *is* correct because it is copied verbatim from `band.py:235` and works on this band. The extended form is not covered by `band.py`. Needs a device-in-the-loop capture before trusting the "high/low alerts" control.

---

### F7 — touch configuration payload conflicts with the vendor write factory — **SUSPECT (P1)**

```kotlin
// RE_SDK_PDF.md:511-512 (verbatim vendor guide §9.2)
TouchControlReq.getReadInstance(isTouch)
TouchControlReq.getWriteInstance(type, isTouch, strength[, sleepTime])
// "type = 9 opens, 0 closes"; strength 1..10; sleepTime 1..5 min
```
```dart
// device_features.dart:367-379
Uint8List setTouchConfig({required int appType, bool touchEnabled = true,
                          int strength = 5, int sleepTimeMinutes = 3}) =>
    makeH59Packet(DeviceCmd.deviceTouch, <int>[
      2,                    // <-- MixtureReq write sub-byte, not 9/0
      appType & 0xFF,       // <-- 0..10 from the appType table
      touchEnabled ? 1 : 0,
      strength.clamp(0, 255).toInt(),
      sleepTimeMinutes.clamp(0, 255).toInt(),
    ]);
```

`RE_VENDOR_SDK.md:286` names the first factory argument `appType`, while `RE_SDK_PDF.md` calls it `type` and pins it to 9/0 — the two derived docs disagree on naming, but neither supports a leading `2` followed by a 0..10 selector. The `appType` table itself (0..10) is verified; the *byte order* is not. File already labels this `inferred` (`device_features.dart:365-366`), which is honest, but the UI exposes it as an actionable control.

---

### F8 — `sync()` omits two history requests that the Python collector always issues — **SUSPECT (P2)**

```python
# collect.py:113-128
hr    = await band.heart_rate_history(d)
st    = await band.steps_history(d)
stress = await band.stress_history(d)   # cmd 55
hrv    = await band.hrv_history(d)      # cmd 57
spo2   = await band.spo2_history(d)
```
```dart
// ble.dart:250-253
await _send(_protocol.requestHrHistory(0));
await _send(_protocol.requestSteps(0));
await _send(_protocol.requestSleepHistory());
await _send(_protocol.requestSpo2History(0));
```

No `requestStressHistory` / `requestHrvHistory` calls anywhere in `ble.dart` (they exist in `protocol.dart:855-858` but are unused), and no response collection/dispatch for cmd 55/57. Also `sync()` only requests day 0; `collect.py:114` iterates `range(days + 1)` with incremental day resolution (`collect.py:39-62`).

---

### F9 — received bc CRC is enforced where Python is deliberately tolerant — **SUSPECT (P2)**

```python
# band.py:379-398 — reassemble only; NO CRC verification on RX
frame = bytes(self._bc_buf[:total])
del self._bc_buf[:total]
_bclog(f"RX frame type=0x{frame[1]:02x}", frame)
self._bc_q.put_nowait(frame)
# band.py:424-431 — response selected by same type, longest body; CRC never checked
```
```dart
// ble.dart:82-83
late final BcFrameDecoder _bulk =
    BcFrameDecoder(onFrame: _onBc, verifyCrc: true);
// protocol.dart:254
if (decoded != null && (!verifyCrc || decoded.crcOk)) { onFrame(decoded); }
```

Strictness is normally good, but here the authoritative client works **without** it. If any firmware/version computes the bc CRC differently (see the documentation conflict in F10), `verifyCrc: true` silently discards every sleep/SpO2 frame while `band.py` would still parse it. Loosen to `verifyCrc: false` to match the source of truth, or log drops explicitly.

---

### F10 — CRC polynomial/init — **CONFIRMED-CORRECT** (and two docs contradict their own evidence)

```python
# band.py:82-88
def crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if (crc & 1) else crc >> 1
    return crc
```
```dart
// protocol.dart:99-108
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
```

| Source | Literal | Prose claim | Adjudication |
|---|---|---|---|
| `band.py:82-88` | `0xA001`, init `0xFFFF`, `>> 1` | — | authority |
| `RE_VENDOR_SDK.md:43, 518-531` | `0xA001`, init `0xFFFF` | "Modbus-style" | agrees |
| `RE_H59_PROTOCOL.md:321` | **"literal 40961"** | claims `poly 0x1021`, "MSB-first" | prose wrong: 40961 = `0xA001`, and `>> 1` is LSB-first |
| `RE_QWATCH_PROTOCOL.md:192,198` | **`(i2>>1)^40961`** | claims "0x8408 reflected poly" | prose wrong: 40961 = `0xA001`; `0x8408` = 33792, `0x1021` = 4129 |

The docs' prose is internally inconsistent; every quoted *literal* is `0xA001` (= 40961). The Dart code is bit-identical to `band.py`. Same for the 8-bit NUS checksum (`band.py:78-79` ↔ `protocol.dart:85-92`; summing 15 or 16 bytes is identical because byte 15 is zero when the CRC is computed). **No change needed.** Consider fixing the two doc prose lines to prevent a future "correct" regression to `0x1021`.

---

### F11 — byte-level values that all check out — **CONFIRMED-CORRECT**

| Item | Python / authoritative | Dart | Verdict |
|---|---|---|---|
| NUS service / write / notify | `APPUNTI-TECNICI.md:14-16`, `band.py:32-33`: `6e40fff0…`, `6e400002…`, `6e400003…` | `protocol.dart:25-31`, `ble.dart:12-14` | correct |
| bc write / notify | `band.py:38-39`: `de5bf72a…`, `de5bf729…` | `protocol.dart:34-37`, `ble.dart:15-17` | correct (but see F1 — routing is not) |
| 16-byte frame `[cmd][14 payload][sum&FF]` | `band.py:97-103` | `protocol.dart:135-143` | correct |
| bc frame `BC|type|len u16LE|crc u16LE|body` | `band.py:91-94` | `protocol.dart:186-198` | correct (no padding, same as Python) |
| bc types `0x4A/0x30/0x27/0x2A` | `band.py:42-45` | `protocol.dart:39-43` | correct |
| large-data action codes | `RE_VENDOR_SDK.md:374-384`: `0x29/0x2C/0x3A/0x2D/0x5B` | `device_features.dart:63-67` | all correct |
| opcodes 1,3,13,21,22,55,57,67,105,106 | `band.py:58-67` | `protocol.dart:45-54` | correct |
| RT types 1/2/3/8/10 | `band.py:70-75` | `protocol.dart:57-65` | correct |
| sleep stages 2/3/4/5 | `band.py:47` | `protocol.dart:68-73` | correct |
| BCD / inverse BCD | `band.py:106-111` | `protocol.dart:111-112` | correct |
| set-time payload BCD×6 + `1` | `band.py:215-220` | `protocol.dart:452-460` | correct (timezone caveat below) |
| capability bitmap offsets `b0==1, b3&2, b3&4, b13&16, b13&32, b8==1` | `band.py:228-232` | `protocol.dart:463-474` | correct |
| realtime BP offsets sys=`p[4]`, dia=`p[5]`, hr=`p[3]` | `band.py:267-269` | `protocol.dart:502-511` | correct |
| HR-history naive-midnight `ts + utcoffset`, `<L` LE | `band.py:289-295` | `protocol.dart:273-285, 547-549` | correct |
| HR-history packet assembly `sub1→p[6:15]`, chunk `p[2:15]`, 288 points | `band.py:299-316` | `protocol.dart:552-594` | correct |
| slot history `[day]`, `interval=p[3] or 30`, slot `(sub-1)*13+i` | `band.py:323-337` | `protocol.dart:596-627` | correct |
| steps request `[day,0x0f,0x00,0x5f,0x01]`, LE fields at 7/9/11 | `band.py:527-543` | `protocol.dart:629-661` | correct |
| sleep cmd 13 raw segments `p[2:15]`, trim trailing zeros | `band.py:356-376` | `protocol.dart:663-697` | correct |
| bc login body `01 01 00 FF FE` + UTF-16LE | `band.py:439` | `protocol.dart:701-708` | correct (wiring wrong, F3) |
| SpO2 request `[(-day)&0xFF]`, body `[day]+24 (min,max)` | `band.py:456-466` | `protocol.dart:716-734` | correct |
| sleep blob request `[0xff,0x01]`, 6-byte record, `(end-start)%1440`, `(stage,dur)` pairs | `band.py:468-518` | `protocol.dart:736-782` | correct |
| find-band `50 55 AA … 4F`, alarm 11-byte payload, reboot `0x08`, factory reset `0xFF` | `RE_H59_PROTOCOL.md:116,127-128`; `RE_VENDOR_SDK.md:568-609` | `device_features.dart:195-224, 277-296` | correct |

Two documented divergences were checked and are **not** Dart bugs: `RE_H59_PROTOCOL.md:122` records steps history as opcode `0x48` with empty payload (the old app's "today total"), whereas `band.py:527` uses `0x43`=67 with the 5-byte detail payload — the vendor table (`RE_VENDOR_SDK.md:579,593`) confirms `0x43 = CMD_GET_STEP_SOMEDAY_DETAIL` and `0x48 = CMD_GET_STEP_TODAY`, so the Python/Dart request is the correct one for 15-minute history. Likewise `APPUNTI-TECNICI.md:69-72` describes the sleep-blob request as `[giorno,0x01]` with a 7-byte header, while `band.py:517` and `_parse_sleep_blob` use `[0xFF,0x01]` and N×6-byte records; Dart follows `band.py`, which wins.

Timezone caveat (not a wire mismatch): `band.py:30, 213-214` pins `Europe/Rome` and converts `dt` with `astimezone(LOCAL_TZ)`; `protocol.dart:273-285, 452-460` uses the host zone and never converts. On a device not set to Europe/Rome, set-time and history anchors drift by the offset difference. `PORT_OPENH59.md:102-104` acknowledges this but only for parsing, not for `setTime()`.

---

### F12 — "unsupported claims" audit of `device_features.dart` — mixed

The file's central claim (`device_features.dart:28`: "all values are HIGH confidence from javap bytecode constants") holds for the **key bytes**: every `DeviceCmd` constant maps to `RE_VENDOR_SDK.md §4.5`, and every bc action code maps to `§3.5`. The explicitly "verified" frames compute correctly:

- `findBand()` → `50 55 AA 00…00 4F` — matches `RE_H59_PROTOCOL.md:116` (CRC `0x50+0x55+0xAA=0x14F → 0x4F`).
- `setAlarm()` / `clearAlarm()` — 11-byte payload, LSB-first week mask, matches `RE_H59_PROTOCOL.md:127-128` and `RE_VENDOR_SDK.md:336`.
- `reboot()` / `factoryReset()` — correct `CMD_RE_BOOT`/`CMD_RE_STORE`.
- `setHrInterval()` — exact `band.py:235` payload.
- `powerOff()` (`device_features.dart:396-400`) **deliberately throws** — matches `RE_SDK_PDF.md AMB-06` / `RE_VENDOR_SDK.md:881` (SDK-side `shutdown()`, no recovered wire key). No invented high-risk frame. **Honest.**

Non-verified claims are generally labelled `inferred` (specs at `device_features.dart:155-190`). Two of them are more than merely unverified — they conflict with the vendor's own factory signatures (F6, F7). Also note `RE_SDK_PDF.md:8-27` explicitly says the vendor PDFs contain **no frame layout and no CRC rule**, so any "verified" *payload* (as opposed to key) cannot be sourced from those PDFs; the only verified payloads here come from `band.py` or the `RE_H59` app teardown.

---

## Prioritized fix list — what to change to work on real hardware first try

1. **P0 — Discover and use the SPP write characteristic.** In `ble.dart:_connect()`, add `if (u.endsWith(kSppWrite.replaceAll('-',''))) _sppWrite = c;`. Add a `_bcSend(Uint8List)` that writes to `_sppWrite`. Route `bindBcChannel()`, `requestSpo2History()`, `requestSleepNights()` and any other `bcFrame()` output through it. Never send `0xBC` frames on `_tx`. (F1)
2. **P0 — Route NUS frames by opcode before parsing.** Either mirror `band.py:_on_tx` (`switch (f[0] & 0x7F)`) or add explicit gates: `parseBattery` requires `p[0]==3`, `1 <= p[1] <= 100`; `parseRealtimeSample` requires `(p[0] & 0x7F)==105`. In `_onFrame`, test realtime/battery by opcode, not "battery first with no gate". (F2, F4)
3. **P0 — Supply the real bc account.** Thread the QWatch username (the `BAND_ACCOUNT` equivalent, part before `@`) into `OpenH59Protocol(account: ...)` or `bindBcChannel(account)`. Fail loudly if missing rather than sending a 5-byte login body. (F3)
4. **P1 — Confirm the realtime stop frame on hardware.** Keep `band.py`'s `[rtype,0,0]` unless a capture shows the band ignores it; if it does, switch to the SDK's `[1,1,0]` (`6A 01 01 00…6C`). Ensure stop is sent whenever any stream (HR, raw PPG) is active, before bc collection. Do **not** simply delete the existing `stopHr()` call — it is present and correct in intent. (F5)
5. **P1 — Device-verify the two suspect control payloads** (`setHrAlerts` missing `startInterval`; `setTouchConfig` leading byte `2` vs `9/0`). Until verified, keep them labelled inferred and keep them out of one-tap UI paths. (F6, F7)
6. **P2 — Complete the sync request set and add a real response dispatcher.** Send cmd 55/57 per day and collect cmd 21/55/57/67/13 replies by opcode like `band.py:_request()` (`ble.dart` currently discards everything except battery and HR). (F8, F2)
7. **P2 — Align bc receive policy with Python** (`verifyCrc: false`, or keep strict but log CRC mismatches with the computed value), and implement SPP write chunking/padding only if a capture shows the band needs it. (F9)
8. **P3 — Pin time handling.** Inject `Europe/Rome` (or the device's reported zone) for `setTime()` and all midnight anchors, or document that the app must run in the band's zone. (F11 caveat)
9. **P3 — Correct the CRC prose** in `docs/RE_H59_PROTOCOL.md:321` and `docs/RE_QWATCH_PROTOCOL.md:198` to state `0xA001` (literal 40961), so nobody "fixes" the correct implementation to `0x1021`. (F10)
10. **P3 — Make `PORT_OPENH59.md` integration notes enforceable** (e.g. a test asserting bc frames are written to `bcWriteUuid` and that a `cmd 3` gate exists), so documentation and transport cannot drift apart again.

---

## Method / limitations

- Verdicts are based on static comparison of the exact bytes and control flow quoted above; no physical band was available in this audit, so "VERIFIED-WRONG" means "deviates from the authoritative source / documented behaviour", not "observed failing on hardware".
- The reverse-engineering docs describe at least three different devices/apps (H59 old app, QWatch Pro, QRing vendor SDK). Where they conflict with `band.py`, the stated source hierarchy was applied and the conflict is recorded rather than silently resolved.
- The AI-summary port (`protocol.dart:921-1442`) and UI code were out of scope except where they make protocol claims.
- No app source files were modified during this audit.
