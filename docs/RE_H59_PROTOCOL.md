# H59 Band BLE Protocol — Reverse-Engineered Specification

**Source of truth:** `C:\Users\krish\AppData\Local\Temp\h59_old.apk` (27,650,216 bytes, `com.h59app`).
The app's `assets/index.android.bundle` is **Hermes bytecode v96** (magic `c6 1f bc 03`, 19,615 strings, 12,494 functions). All protocol logic was recovered by parsing the Hermes string/array tables and disassembling/decompiling the relevant functions with `hermes-dec` 0.1.8 (`HBCReader`, `parse_hbc_bytecode`, `decompile_function`). Native libs are stock React-Native/Hermes — **no custom BLE native library**, so 100% of the wire protocol is in JS.

**Confidence legend:** `[HIGH]` = literal constant / direct bytecode; `[MED]` = unambiguous control flow; `[LOW]` = inferred / needs device confirmation.

---

## 0. Verification of the "KNOWN FACTS" (corrections are important)

| Known fact | Verdict | Evidence / correction |
|---|---|---|
| NUS write `6e400002`, notify `6e400003`, service `6e400001` | **Partly wrong** | Write and notify suffixes confirmed. The **service UUID used by the app is `6e40fff0-b5a3-f393-e0a9-e50e24dcca9e`**, NOT `6e400001`. Literal from function 9817: `Object: {'NUS_SERVICE': '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e', 'NUS_WRITE': '6e400002-…', 'NUS_NOTIFY': '6e400003-…', …}`. `setupLink()` (fn 9474) calls `characteristicsForService(UUID.NUS_SERVICE)`. |
| SPP service `de5bf72a`, notify/write `de5bf729` | **Wrong / unverifiable** | The only SPP literal is the **service** `de5bf728-d711-4e47-af26-65e3012a5dc7` (string #763, used in fn 9474). The SPP **write** characteristic is discovered at runtime by `uuid.toLowerCase().includes('72a')` (fn 9476) — i.e. a UUID containing `72a` (consistent with `…de5bf72a-…`), **not a fixed `de5bf729` string**. Notify characteristics are discovered by capability flags `isNotifiable \|\| isIndicatable` (fn 9477), not by fixed UUID. A third service `0000fee7-0000-1000-8000-00805f9b34fb` is also subscribed. |
| CRC = `sum(bytes[0..14]) & 0xFF` | **Confirmed** | `FRAME_LEN = 16` (fn 9817). `crcValid` (fn 9821): `frame.length===16 && (frame.slice(0,15).reduce((a,b)=>a+b,0)&0xFF)===frame[15]`. `buildFrame` (fn 9818) writes the same value to `buf[15]`. |
| Live HR at byte 3, RRI at bytes 6–7 | **Confirmed** | `parseHr` (fn 9828): `frame[0]===105 && frame[1]===1`, HR=`frame[3]`, valid 30..220. `parseHrRri` (fn 9829): RRI=`frame[6] | (frame[7]<<8)`, valid `200 < rri < 3000` ms. |
| parsePpg cross-talk from HR-history idx `0x0d`/`0x0e` | **Confirmed mechanism** | `parsePpg` (fn 9826) only tests `responsePayload(frame)[0] === 13 || 14` and **never checks `frame[0]`**. HR-history packets carry a packet index in `frame[1]` that legitimately reaches 13/14. See §7. |
| LargeData appended foreign frames; `stopHr()` had no call sites | **Confirmed** | `LargeData.onFrame` (fn 10118): when `frame[0] !== 0xBC` and `buffer.length === 0` it pushes **every byte of the foreign frame** into the buffer. `stopHr` exists (fn 9512/9896) but is never invoked by the sync flow. See §8. |

---

## 1. GATT layout & connection sequence

### 1.1 UUID constants `[HIGH]`
Literal object in function 9817:

```
NUS_SERVICE = 6e40fff0-b5a3-f393-e0a9-e50e24dcca9e
NUS_WRITE   = 6e400002-b5a3-f393-e0a9-e50e24dcca9e
NUS_NOTIFY  = 6e400003-b5a3-f393-e0a9-e50e24dcca9e
CCCD        = 00002902-0000-1000-8000-00805f9b34fb
DEVICE_INFO = 0000180a-0000-1000-8000-00805f9b34fb
HW_REV      = 00002a27-0000-1000-8000-00805f9b34fb
FW_REV      = 00002a26-0000-1000-8000-00805f9b34fb
SPP_SERVICE = de5bf728-d711-4e47-af26-65e3012a5dc7   (literal in fn 9474)
EXTRA_SVC   = 0000fee7-0000-1000-8000-00805f9b34fb   (literal in fn 9474)
```

### 1.2 Discovery / subscription (`setupLink`, fn 9474) `[HIGH]`
1. `device.connect({ autoConnect: false })`
2. `device.requestMTU(247)` — on failure logs `[H59 BLE] MTU negotiation failed, using default:` and continues.
3. `device.discoverAllServicesAndCharacteristics()`
4. `characteristicsForService(NUS_SERVICE)` → pick write char where `uuid.toLowerCase().includes('0002')` (fn 9475). If none: throw `Error('NUS write characteristic not found')`.
5. `characteristicsForService(SPP_SERVICE)` → pick write char where `uuid.toLowerCase().includes('72a')` (fn 9476) → stored as `sppWriteChar`.
6. `characteristicsForService('0000fee7-…')`
7. Concatenate characteristics from all services, `filter(c => c.isNotifiable || c.isIndicatable)` (fn 9477), subscribe to each with a monitor; store subscriptions in `notifySubs`, register `onDisconnected`. Increment `generation` on (re)connect; all writers check `generation` before writing.

### 1.3 Write transport `[HIGH]`
- **Standard commands:** `write(op, payload)` → `buildFrame(op,payload)` → `writeRaw(frame)` → `this.writeChar.writeWithResponse(base64)` (NUS write char, with response). Writes are serialized through an `enqueue`/`drainQueue` queue. Evidence (fn 9503 decompiled): `r2 = this.writeChar; … r1 = r2.writeWithResponse;` and `GetById … 'enqueue'`.
- **Large data:** `writeLargeData(bytes)` slices into **20-byte chunks**, each sent to `this.sppWriteChar.writeWithResponse(base64)` followed by `wait(30)` ms (fn 9506 + fn 9508). The websocket/native-bridge path uses `cmd('write', {char:'spp', bytes:chunk})` with the same 20-byte/30 ms parameters (fn 9892).

---

## 2. Standard 16-byte NUS frame

`buildFrame(op, payload = [])` (fn 9818), decompiled evidence:

```js
// FRAME_LEN = 16
function buildFrame(op, payload = []) {
  const f = new Array(16).fill(0);
  f[0] = op & 0xFF;
  payload.slice(0, 15).forEach((v, i) => { f[i + 1] = v & 0xFF; });
  let sum = 0;
  for (let i = 0; i < 16 - 1; i++) sum += f[i];
  f[15] = sum & 0xFF;
  return f;
}
```

| Offset | Meaning |
|---|---|
| 0 | Opcode (command ID) |
| 1..14 | Payload, up to 14 bytes, masked `& 0xFF` |
| 15 | CRC8 = `sum(f[0..14]) & 0xFF` |

`responsePayload(frame) = frame.slice(1)` (fn 9820) — drops the opcode, keeps everything else (including the trailing CRC byte).

---

## 3. Opcode tables

### 3.1 `OP` (fn 9817) `[HIGH]`
```
SET_TIME=1 (0x01), BATTERY=3 (0x03), DEVICE_SUPPORT=60 (0x3C),
START_MEASURE=105 (0x69), STOP_MEASURE=106 (0x6A),
FIND_BAND=80 (0x50), DEVICE_NOTIFY=115 (0x73)
```

### 3.2 `SYNC_OP` (fn 10082) `[HIGH]`
```
HR=21 (0x15), HRV=57 (0x39), STRESS=55 (0x37), STEPS=72 (0x48)
```
History frames are routed by `op = frame[0] & 0x7F` (fn 10060), so the high bit `0x80` is used/masked on sync responses.

### 3.3 LargeData actions (fn 10127) `[HIGH]`
```
0x27 (39) = SLEEP  -> parseSleep
0x2A (42) = SpO2   -> parseBloodOxygen
```

### 3.4 Alarm opcode `[HIGH]`
`0x23` (35), from `ble.write(35, payload)` in functions 11847/11851.

---

## 4. Exact command frames (computed, ready to send)

All frames below are the literal 16-byte arrays produced by `buildFrame` (object buffer literal payloads quoted from disassembly). Byte 15 is the CRC8.

| Command | Op | Payload literal (evidence) | Exact 16 bytes (hex) |
|---|---|---|---|
| **Start live HR** | `0x69` | `NewArrayWithBuffer … # Array: [1, 0]` (fn 9511) | `69 01 00 00 00 00 00 00 00 00 00 00 00 00 00 6A` |
| **Stop HR** | `0x6A` | `Array: [1, 1, 0]` (fn 9512) | `6A 01 01 00 00 00 00 00 00 00 00 00 00 00 00 6C` |
| **Find band / any buzz** | `0x50` | `Array: [85, 170]` (fn 9513) | `50 55 AA 00 00 00 00 00 00 00 00 00 00 00 00 4F` |
| **Battery query** | `0x03` | `NewArray: 0` (fn 9514) | `03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 03` |
| **Raw PPG green** | `0x69` | `Array: [13, 10, 0]` (fn 9509) | `69 0D 0A 00 00 00 00 00 00 00 00 00 00 00 00 80` |
| **Raw PPG IR** | `0x69` | `Array: [14, 10, 0]` (fn 9509) | `69 0E 0A 00 00 00 00 00 00 00 00 00 00 00 00 81` |
| **Stop raw PPG** | `0x6A` | `Array: [1, 13, 0]` (fn 9510) | `6A 01 0D 00 00 00 00 00 00 00 00 00 00 00 00 78` |
| **Device support / capabilities** | `0x3C` | `[]` (fn 9500) | `3C 00 00 00 00 00 00 00 00 00 00 00 00 00 00 3C` |
| **Steps history sync** | `0x48` | `[]` (fn 10066, kind `steps`) | `48 00 00 00 00 00 00 00 00 00 00 00 00 00 00 48` |
| **HRV history, day 0** | `0x39` | `[dayOffset & 0xFF]` (fn 10066) | `39 00 00 00 00 00 00 00 00 00 00 00 00 00 00 39` |
| **Stress history, day 0** | `0x37` | `[dayOffset & 0xFF]` | `37 00 00 00 00 00 00 00 00 00 00 00 00 00 00 37` |
| **HR history, day 0 (UTC=0 example)** | `0x15` | `[utcLo,utcMid,utcHi,utcTop]` little-endian day-start UTC (fn 10048) | `15 00 00 00 00 00 00 00 00 00 00 00 00 00 00 15` |
| **Set time** (example 2026-11-22 12:34:56) | `0x01` | `[bcd(yy),bcd(mm),bcd(dd),bcd(HH),bcd(MM),bcd(SS),1]` | `01 26 11 22 12 34 56 01 00 00 00 00 00 00 00 F7` |
| **Alarm push** (slot 1, 07:30, all days) | `0x23` | `[id,1,bcd(h),bcd(m),b0..b6]` | `23 01 01 07 30 01 01 01 01 01 01 01 00 00 00 63` |
| **Alarm clear** (slot 1) | `0x23` | `[id,0,0,0,0,0,0,0,0,0,0]` | `23 01 00 00 00 00 00 00 00 00 00 00 00 00 00 24` |
| **Sport session start** (run=7) | `0x77` | `[1, sportType]` | `77 01 07 00 00 00 00 00 00 00 00 00 00 00 00 7F` |
| **Sport pause / resume / stop** | `0x77` | `[2|3|4, sportType]` | sub 2 = pause, 3 = resume, 4 = stop (vendor `V6.a(sub, type)` in `SportRunningActivity`; MMI key `AU_MMI_RWS_POWER_OFF`=0x77). **On-air ACK unverified** |

`bcd(n) = ((floor(n/10) << 4) | (n % 10)) & 0xFF` (fn 9501 — literal `10`, `4`, `255`).

### 4.1 Initialization handshake (`initialize`, fn 9500) `[HIGH]`
1. `write(0x01, [bcd(year%100), bcd(month+1), bcd(day), bcd(hour), bcd(minute), bcd(second), 1])`
2. `await wait(400)` — literal `400` at fn 9500.
3. `write(0x3C, [])` → response decoded by `decodeCapabilities` (fn 9825).

### 4.2 Scan / connect (fn 9463, 9402) `[MED]`
- Scan for devices, connect by MAC with `{autoConnect:false}`; on connect: init (above), then `readDeviceInfo()` (GATT HW_REV/FW_REV → `hardware`, `firmware`), `readRssi()`, and finally a confirmation `buzzOnce(FIND_BAND_REASON)` — fn 9402 decompiled: `r7 = r10.findBand; … r9 = r9.FIND_BAND_REASON; r9 = r11.bind(r3)(r9)`.

---

## 5. Live HR / PPG parsing

### 5.1 `parseHr(frame)` (fn 9828) `[HIGH]`
```
if (frame[0] !== 0x69 || frame[1] !== 0x01) return null;
const hr = frame[3];
if (hr == null || hr < 30 || hr > 220) return null;   // literal 30, 220
return hr;
```

### 5.2 `parseHrRri(frame)` (fn 9829) `[HIGH]`
```
if (frame[0] !== 0x69 || frame[1] !== 0x01) return null;
const rri = (frame[6] | (frame[7] << 8));
if (!(rri > 200 && rri < 3000)) return null;          // literal 200, 3000 (ms)
return rri;                                            // RRI in milliseconds
```

### 5.3 `parsePpg(frame)` (fn 9826) `[HIGH]`
Payload = `responsePayload(frame) = frame.slice(1)`. Let `p = payload`.

- `p[0] === 0x0D` (type 13, "green + HR"):
  ```
  { type:13, count:p[2], heartRate:p[3], spo2:0,
    ppg: p[4] | p[5]<<8, rri: p[6] | p[7]<<8, ir:0,
    ax: s16(p[8]|p[9]<<8), ay: s16(p[10]|p[11]<<8), az: s16(p[12]|p[13]<<8) }
  ```
- `p[0] === 0x0E` (type 14, "IR + SpO2"):
  ```
  { type:14, count:p[2], heartRate:0, spo2:p[3],
    ppg: p[4] | p[5]<<8, ir: p[6] | p[7]<<8, rri:0,
    ax: s16(p[8]|p[9]<<8), ay: s16(p[10]|p[11]<<8), az: s16(p[12]|p[13]<<8) }
  ```
- else → `null`.

`s16(v) = v >= 32768 ? v - 65536 : v` (fn 9827).

**⚠ BUG / FIX (see §7):** `parsePpg` does **not** check `frame[0]`. The live-mode gate must be `frame[0] === 0x69 && (frame[1] === 0x0D || frame[1] === 0x0E)`.

### 5.4 Battery response (fn 9830) `[HIGH]`
```
if (frame[0] !== 0x03 || !(frame[1] > 0) || frame[1] > 100) return null;
return { percent: frame[1], charging: frame[2] === 1 };
```

### 5.5 Capabilities (`decodeCapabilities(a,b)`, fn 9825) `[HIGH]`
Arguments are `responsePayload()` of the DEVICE_SUPPORT response / a second payload. Bit tests (all double-negated `!!(x & mask)` in bytecode):

```
a[1] & 0x40 -> deviceNoScreen
a[3] & 0x20 -> supportNotification
a[9] & 0x02 -> supportEcg
a[9] & 0x10 -> supportAudio
b[3] & 0x02 -> supportBloodOxygen
b[3] & 0x04 -> supportBloodPressure
b[3] & 0x10 -> supportOneKeyCheck
b[8] === 1  -> supportNewSleepProtocol
b[9] ?? 0   -> maxWatchFace
b[10] & 0x01 -> supportAppMeasure
b[13] & 0x10 -> supportPressure
b[13] & 0x01 -> supportHrv
```

---

## 6. History sync (`HistorySync`, functions 10052–10081)

### 6.1 Request (fn 10066 `startAttempt`) `[HIGH]`
```
ble.write(SYNC_OP[kind], payload)
payload =
  kind === 'hr'    -> dayStartUtcPayload(dayOffset)   // 4-byte LE uint32 seconds
  kind === 'steps' -> []
  otherwise (hrv, stress) -> [dayOffset & 0xFF]
```
`dayStartUtcPayload(d)` (fn 10048): local midnight of `(today - d days)`, as `floor(getTime()/1000) - round(getTimezoneOffset()*60)` (seconds, UTC-adjusted), emitted little-endian:
`[t & 0xFF, (t>>>8)&0xFF, (t>>>16)&0xFF, (t>>>24)&0xFF]`.

`catchUp` (fn 10108) iterates `['steps','hr','hrv','stress']` for each requested day, with a 300 ms inter-day delay, default 7 days (`arguments[0] ?? 7`), 300 ms timeouts between packets.

### 6.2 Frame dispatcher (fn 10060) `[HIGH]`
```
op = frame[0] & 0x7F;
if (op !== SYNC_OP[plan.kind]) { warn('[H59SYNC] dropping foreign frame 0x' + op.toString(16), 'while syncing'); return; }
armPacketTimer();
if (plan.kind === 'steps' && op === 0x48)  -> parseTodaySteps(frame); finish(true)
else if (plan.kind === 'hr')               -> hrFrame(frame)
else                                       -> slotFrame(frame)
```
Packet bookkeeping uses `frame[1]` as a **packet index** (`expectedLast`, `seen` set) and `frame[6]` is consulted for kind-specific decoding.

### 6.3 HR history frames (fn 10086 `hrFrame`) `[HIGH]`
- `op = frame[0] & 0x7F` must equal `0x15`; `crcValid(frame)` must pass.
- `idx = responsePayload(frame)[0] = frame[1]` (`0..255`).
- `idx === 0xFF` → transfer done.
- `idx === 0` → header: `size = signed8(frame[2])` (number of 13-minute samples), `range = signed8(frame[3])`, allocate `values = new Array(max(0, size*13)).fill(0)`, `index=0`, `utc=0`, `expectedIdx=2`, `anchorWritePos=-1`.
- `idx === 1` → UTC anchor: `utc32 = frame[2] | frame[3]<<8 | frame[4]<<16 | frame[5]<<24 >>> 0`; timezone offset subtracted via `tzOffsetSeconds`; bytes from `frame[6..]` are written at `anchorWritePos` computed from time-of-day/`range`; `anchorWritePos = index`.
- `idx >= 2` → continuation: if `anchorWritePos < 0` drop (`'before UTC anchor — dropped'`); if `idx > size-1` drop (`'beyond declared size'`); if `idx < expectedIdx` drop (`'late/duplicate'`); if `idx > expectedIdx` warn `'HR gap … resyncing'`. Data bytes are written at `anchorWritePos + (idx-2)*13 + i`; `expectedIdx = idx+1`; `done` when `idx === size-1`.

**This is the source of the `0x0d`/`0x0e` cross-talk:** continuation indices run `2 … size-1`, so with `size ≥ 15` the index byte equals `13 (0x0D)` or `14 (0x0E)` — the same values `parsePpg` uses as type tags.

### 6.4 Steps frame (fn 10098 `parseTodaySteps`) `[HIGH]`
Requires `crcValid(frame)` and opcode `0x48`, else warns the literal:
`'[H59SYNC] steps frame rejected: expected opcode 0x48 with valid CRC'`.
The parser operates on `strip(frame)` and uses a 24-bit big-endian reader `be3(o) = (b[o]<<16)|(b[o+1]<<8)|b[o+2]`:
```
totalSteps    = be3(1)
runningSteps  = be3(4)
calorie       = be3(7)
walkDistance  = be3(10)
sportDuration = ((b[13]<<8) | b[14]) * 60     // seconds
```

### 6.5 HRV / stress slots (fn 10096 `slotFrame`) `[MED]`
- `op = frame[0] & 0x7F` must equal `0x39` (HRV) or `0x37` (stress); `crcValid(frame)`.
- `idx = responsePayload(frame)[0]`.
- `idx === 0xFF` → done; `idx === 0` → header (`size = frame[2]`, `range = frame[3]`, for HRV `startInterval` from frame[4] when present, `out = new Array(size).fill(0)`); `idx === 1` → `offset = signed8(frame[2])`; `idx >= 2` → append values. `size === 0` is treated as 288 by the writer.

---

## 7. Bugs to preserve the FIX for

### 7.1 `parsePpg` cross-talk (HIGH confidence)
**Root cause:** the old `parsePpg` (fn 9826) calls `responsePayload(frame)` (= `frame.slice(1)`) and tests only `payload[0] ∈ {0x0D, 0x0E}`. HR-history continuation frames carry their packet index at `frame[1]`; indices 13/14 are valid and occur whenever `size ≥ 15`. Those frames therefore get misparsed as PPG samples (garbage HR/SpO₂/accelerometer).

**Required fix / guard in any reimplementation:**
```js
function isLiveFrame(frame) {
  return frame.length === 16 && frame[0] === 0x69 &&
         (frame[1] === 0x0D || frame[1] === 0x0E);
}
// AND/OR reject the sync high-bit class:
if ((frame[0] & 0x80) !== 0) return null;   // history responses are masked with &0x7F
```
Never feed a frame whose `frame[0] !== 0x69` into `parsePpg`. The app's own dispatcher (fn 10060) already does `op = frame[0] & 0x7F` and drops foreign frames — mirror that at *every* frame consumer.

### 7.2 LargeData foreign-frame append / missing `stopHr()` (HIGH confidence)
`LargeData.onFrame` (fn 10118), decompiled:
```
if (!this.collecting) return;
if ((frame[0] & 0xFF) !== 0xBC) {
   if (this.buffer.length !== 0) return;   // <-- inverted guard
   for (const b of frame) this.buffer.push(b);   // appends FOREIGN frame bytes
   return;
}
...
```
So any live HR/PPG frame arriving while `buffer` is empty seeds the large-data buffer with foreign bytes; the subsequent CRC16 check then fails (`'Large-data corrupt (CRC mismatch)'`, string #3112) or corrupt sleep/SpO₂ data is produced. `stopHr` (fn 9512: `write(0x6A,[1,1,0])`) has **no call sites** in the old app, so live streaming is never halted before a large-data sync.

**Required fix:**
1. Call `stopHr()` (fn 9512: `write(0x6A,[1,1,0])` → `6A 01 01 00 … 00 6C`) — and `stopRawPpg()` if PPG was started (fn 9510: `write(0x6A,[1,13,0])` → `6A 01 0D 00 … 00 78`) — before starting any LargeData collection, and await completion.
2. In `onFrame`, **never append** a frame with `frame[0] !== 0xBC`. Only accept the exact expected action (`frame[1] === wantedAction`), length (`0 < len <= 65536`), and CRC16. Reset `buffer = []` on mismatch; do not accumulate unknown frames.

---

## 8. LargeData / SPP protocol (sleep & SpO₂)

### 8.1 Request frame (fn 10123 `collectOnce`) `[HIGH]`
```
header = [0xBC, action, len & 0xFF, (len >> 8) & 0xFF,
          crc16(payload) & 0xFF, (crc16(payload) >> 8) & 0xFF]
frame  = header.concat(payload)
while (frame.length < 16) frame.push(0x00)         // literal 16
ble.writeLargeData(frame)                           // 20-byte SPP chunks
```
`action`: `0x27` = sleep, `0x2A` = SpO₂. Default timeout 20,000 ms; for SpO₂ the wrapper first tries 8,000 ms and, on failure/empty buffer, retries with `[payload[0]]` only (fn 10122).

### 8.2 Response frame (fn 10118) `[HIGH]`
```
frame[0] === 0xBC
frame[1] === action
len = frame[2] | frame[3] << 8        // uint16 LE, 0 < len <= 65536
expectedCrc = frame[4] | frame[5] << 8
payload = frame.slice(6, 6 + len)
valid iff buffer.length - 6 >= len && crc16(payload) === expectedCrc
```
On CRC mismatch: set `syncError` to `'SpO₂ data corrupt (CRC mismatch)'` (action 0x2A) or `'Sleep data corrupt (CRC mismatch)'` (action 0x27), then `finish(false)`.

### 8.3 CRC16 (fn 10113) `[HIGH]`
Standard **CRC-16/CCITT-FALSE**: init `0xFFFF`, polynomial `0x1021` (literal `40961`), MSB-first, 8 shifts/byte, final `& 0xFFFF` (no final XOR).

### 8.4 SpO₂ payload (fn 10128 `parseBloodOxygen`) `[MED]`
Records of **49 bytes** starting at buffer offset 6 (`(buffer.length - 6) / 49 | 0` records); iterate records while `record[0] & 0xFF !== 0`. For each reading `v = record[i] & 0xFF` in offsets 1..48: accept `70 <= v <= 100`; **odd index → `spo2Max`**, even index → `spo2Min`. Result stored via `useVitals.setVitals({spo2Min, spo2Max})`. If no data → `syncError = 'NO SPO₂ DATA'`.

### 8.5 Sleep payload (fn 10129 `parseSleep`) `[MED]`
Requires `buffer.length >= 7`; `dayIndex = buffer[6] & 0xFF`. From offset 7, read `(stageType, minutes)` pairs while `bytes[i+1] < 8` (literal 8) and within bounds. Stage map (fn 10129 case logic): `1=deep`, `2=light`, `3=awake`, `4=REM`, `5=mapping fallback`. Consecutive equal stages are merged; `minutes` capped at 600. Output: `{dayIndex, stages:[{t,d}], totalMinutes, deepMinutes, lightMinutes, remMinutes, awakeMinutes}` → `useVitals.setVitals({sleepSessions})`.

### 8b. Sport-plus workout history (bc 0x41/0x43 → 0x42/0x44/0x45) — recovered 6 Dec 2026 from the bundled vendor AAR

Source: `android/app/libs/qring_sdk_1.0.0.60.aar` → `classes.jar` →
`com.oudmon.ble.base.communication.sport.SportPlusHandle` (decompiled with jadx).
Runs on the **bc/SPP channel** (same `BC | type | len u16 LE | crc16(body) u16 LE | body` framing as §8 — our `bcFrame`), not the 16-byte NUS frames.

**Requests (app → band):**
| Command | bc type | body |
|---|---|---|
| Summary (all workouts) | `0x41` | `le32(fromUnix)` — the SDK always sends **0** (`getSportPlusSummaryStartTimeSeconds` returns 0); day filtering is app-side |
| Detail for one workout | `0x43` | `[sportType, le32(startUnix)]` |

**Responses (band → phone), all bc frames:**
| bc type | meaning | body layout |
|---|---|---|
| `0x42` | summary | `[count][record...]`; record = `[recLen][sportType][tlv...]`, tlv entry = `[entryLen][key][value...]` with `entryLen = 2 + valueLen` |
| `0x44` | per-workout record layout | `[0][pkgCount u16 LE][x][sampleSec][len,key]...` from offset 4; `len==4 || pkgCount==0` → no detail data |
| `0x45` | detail sample records | `[pkgId u16 LE][records...]`, each record = sum(len) bytes, fields consumed in ascending key order |

Summary TLV keys = SDK `SportPlusData`: `1`=startUnix, `2`=duration, `3`=distance, `4`=calories, `5/6`=speed avg/max, `7/8/9`=HR avg/min/max, `10`=elevation, `11`=uphill, `12`=downhill, `13`=stepRate, `14`=sportCount, `15`=lon, `16`=lat, `17`=rate_real (per-sample bpm), `18`=speed_real, `19`=steps. Ints are LE; 1B=u8, 2B=u16, 4B=u32 (`arrays2Int`).

Flow: send `0x41` → collect `0x42` → parse summary → for each workout send `0x43` → collect `0x44` (layout) then `0x45` packages until `pkgId >= pkgCount` → next workout.

Our port: `lib/protocol.dart` (`buildSportSummaryRequest`, `buildSportDetailRequest`, `parseSportSummaryBody`, `parseSportLayoutBody`, `parseSportDetailsBody`, `SportPlusSync`), transport `BleBandSource.syncSportPlus()` in `lib/ble.dart`, UI on the Sport screen, persisted in `HealthSnapshot.workouts`. Tests: `test/sport_plus_test.dart` (golden frames + collector flow + UI). **On-air support on the H59 is UNVERIFIED** — phone was off adb when this was written; the first live sync either fills "Workouts on your band" or honestly stays empty.

---

### 8c. Nap / lunch-sleep responses (bc 0x3E) — recovered 6 Dec 2026 from the vendor AAR

`LargeDataHandler`: `ACTION_New_Sleep_Protocol_Lunch = 62 (0x3E)`. The band sends
bc-0x3E frames **alongside** the normal bc-0x27 reply to the existing sleep
request `bcFrame(0x27, [daysBack, 1])` — no separate request exists.

Body layout (`parseDaySleepLunch`): `[totalDay][day records...]`; each record
starts at its dayIndex byte and spans `dayLength + 2` bytes:
`[dayIndex][dayLength][startMin u16 LE][endMin u16 LE][(stageType, minutes) pairs...]`.
`startMin`/`endMin` are minutes since that day's local midnight (`dayIndex` 0 =
today, 1 = yesterday, …); stage pairs are `(type, durationMinutes)` bytes from
record offset 6. Stage-type map for naps is NOT decoded — the app keeps raw
type bytes and shows durations only.

Our port: `parseSleepLunchBody` in `lib/protocol.dart`, routed in
`BleBandSource._onBc` → `BandReading.naps` → `Vitals.naps` (persisted), shown as
"Nap · …" rows in the Track → Sleep section. Tests: `test/nap_protocol_test.dart`.
**On-air support on the H59 is UNVERIFIED**.

### 8d. Generic file transfer to the band (bc 49/50/51) — recovered 7 Dec 2026 from the vendor AAR

`FileHandle` (`com.oudmon.ble.base.communication.file`, in `qring_sdk_1.0.0.60.aar`)
sends files (music/ebook/watchface bg) on the bc/SPP channel:

| bc type | direction | body |
|---|---|---|
| `0x31` (49) | → band | `[1][le32(totalBytes)][nameLen u8][name UTF-8]` |
| `0x32` (50) | → band | `[le16(pocketIndex, 1-based)][lzo1x_1(chunk)]`, chunk ≤ **1024** bytes (`EqConstants.CodeIndex.REALTIME_EQ_2`) |
| `0x33` (51) | → band | empty body — vendor `addHeader(51, null)` writes len=0 and crc bytes `FF FF` (= crc16 of empty) |

Each bc frame's bytes are split into **240-byte** BLE writes (vendor `BleDataBean(frame, mPackageLength)`). Compression is **LZO1X-1** (`CompressUtils.compress` → `org.jvcompress.lzo.MiniLZO.lzo1x_1_compress`). Our port: `lib/lzo.dart` (pure Dart; encoder pinned byte-for-byte against the AAR's own `MiniLZO` output in `test/file_transfer_test.dart`), `lib/file_transfer.dart` (frame builders + plan), `BleBandSource.sendFile()` in `lib/ble.dart`, SAF picker `FilePickPlugin.kt`, UI on the Device screen. **Whether the H59 accepts this for music/ebook is UNVERIFIED on air.**

### 8e. Band→phone call control (cmd 0x11) — recovered 7 Dec 2026 from the vendor AAR

`BeanFactory` maps **cmd 17 (0x11)** to `PhoneNotifyRsp`: payload byte 0 = action, `isReject()` == action 1. RealSil `Mmi`: 3 = `AU_MMI_ANSWER_CALL`, 4 = `AU_MMI_REJECT_CALL`, 5 = `AU_MMI_END_ACTIVE_CALL`. Also 0x73 type 6 = `TOUCH_GESTURE_STATE_ANSWER_CALL`. Our port: `parsePhoneNotifyAction`/`phoneCallAction` in `lib/protocol.dart`, routed in `ble.dart` → `BandReading.callAction` → native `CallControlPlugin` (TelecomManager `acceptRingingCall`/`endCall`, gated on `ANSWER_PHONE_CALLS`). A real button press on air is not yet captured.

---

## 9. Misc features

| Feature | Command | Notes |
|---|---|---|
| **Haptics / buzz / find-band / notifications-to-band** | `write(0x50, [0x55,0xAA])` via `ble.findBand()` | All "buzz" features (test buzz, focus, alarms, notifications, medication, low battery) call `buzzOnce(reason)` → `findBand()`. Guards are app-side only: cooldown 10,000 ms, watchdog 8,000 ms, max 15/day, low-battery reserve (fn 9913 constants `10000`, `8000`, `15`, reason `'find-band'`). No distinct per-pattern wire command. |
| **Alarms** | `write(0x23, [id, enabled, bcd(hour), bcd(minute), bit0..bit6])` | 11-byte payload. `[HIGH]` from fn 11847. Clear = `[id,0,0,0,0,0,0,0,0,0,0]` (fn 11851). `weekMask` bits shifted LSB-first. Alarms are also stored locally under `h59.smartalarm.v1`. |
| **Battery** | `write(0x03, [])` → `parseBattery` | See §5.4. |
| **Firmware / hardware** | GATT `DEVICE_INFO` service reads `FW_REV 0x2a26`, `HW_REV 0x2a27` (fn 9495/9878) | Not a custom command. |
| **RSSI** | `device.readRSSI()` (fn 9518) | Standard BLE. |
| **Device notify (`0x73`)** | Band→phone unsolicited events. Native handler `X6/C0395l` stores payload byte0 as `f8356b` (their array excludes the cmd byte, so vendor payload[k] = frame[k+1]); semantics in `da/l.java` + `e9/c.java` + `ha/a.java` | **DECODED 6 Dec** (see `parseDeviceNotify` in `lib/protocol.dart`, tested in `test/device_notify_test.dart`): frame `[115, type, …]`. `1` = HR data changed (observed every 5 min at :30 = the band's logging interval); `2` = BP measured; `3` = SpO₂ sync; `4` = generic sync; `5` = temperature; `7` = UI refresh; `9` = generic event; `11/13` = home sync; **`12` = battery/charge: frame[2]=level%, frame[3]=charging** (observed live `[115,12,49,0,…]` = 49 %); `16` = re-read settings (cmd 22); `37` = 4-byte int event; `48` = couple double-click; **`49` = band-side HIGH-HR alert, frame[2]=bpm**; `50` = drink reminder fired on band; `51` = sedentary reminder fired; `52` = misc action; **`55` = live HR report, frame[2]=bpm**; `56` = 2-byte "praise"; **`58` = heart warning: frame[2]=1 low / 2 high, frame[3]=bpm**; **`64` = SpO₂ report, frame[2]=%**. Types **43/44** (observed in the 06:00:00–06:00:15 hour-boundary burst with 2 and 4) are **not handled natively — semantics still unverified**, kept raw by our decoder. Our app now routes 12/55/64 into readings (battery/HR/SpO₂) and logs alerts/reminders; 0x73 never touches the cmd-105 live-HR lock |

---

## 10. Evidence index (verbatim snippets)

- `FRAME_LEN` / `OP` / `UUID` module — fn 9817 disassembly:
  `Object: {'SET_TIME': 1, 'BATTERY': 3, 'DEVICE_SUPPORT': 60, 'START_MEASURE': 105, 'STOP_MEASURE': 106, 'FIND_BAND': 80, 'DEVICE_NOTIFY': 115}`; `LoadConstUInt8 UInt8: 16` → `PutById … 'FRAME_LEN'`.
- `SYNC_OP` — fn 10082: `Object: {'HR': 21, 'HRV': 57, 'STRESS': 55, 'STEPS': 72}`.
- `buildFrame` — fn 9818; `crcValid` — fn 9821; `responsePayload` — fn 9820; `bcd` — fn 9501; `crc16` — fn 10113.
- `parseHr` — fn 9828 literals `105`, `1`, `30`, `220`; `parseHrRri` — fn 9829 literals `105`, `1`, `6`, `7`, `200`, `3000`.
- `startHr` — fn 9511 `NewArrayWithBuffer … Array: [1, 0]`; `stopHr` — fn 9512 `Array: [1, 1, 0]`; `findBand` — fn 9513 `Array: [85, 170]`; `battery` — fn 9514 `NewArray: 0`.
- `startRawPpg` — fn 9509 `Array: [14, 10, 0]` (IR branch) / `Array: [13, 10, 0]` (green branch).
- Sync dispatcher strings — fn 10060: `'[H59SYNC] dropping foreign frame 0x'`, `72`/`0x48` compare.
- HR history — fn 10086: `'[H59SYNC] HR frame CRC mismatch, idx='`, `'[H59SYNC] HR gap: expected idx'`, `'[H59SYNC] HR continuation idx'`, `r9 = 13` (13 bytes/sample).
- Steps — fn 10098: `'[H59SYNC] steps frame rejected: expected opcode 0x48 with valid CRC'`.
- LargeData — fn 10123: `[188]` (0xBC), length bytes, `crc16`, pad-to-16, `writeLargeData`; fn 10118 `if(!(r1 !== 188))` and foreign-frame push; fn 10127 `action === 42 → parseBloodOxygen`, `action === 39 → parseSleep`.
- Alarms — fn 11847 `r1 = 35; r1 = r3.bind(r4)(r1, r5);` and fn 11851 `new Array(11)`.
- Haptics — fn 9917 `r7 = r10.findBand;` guarded by `[H59Haptic] ...` logs.

---

## 11. Confidence summary

- **HIGH:** UUID constants, frame format + CRC8, all command opcodes/payloads, live HR/RRI/PPG/battery layouts, capabilities bits, history request framing, LargeData 0xBC framing + CRC16 + sleep/SpO₂ actions, alarm framing, haptics mapping, both bug mechanisms.
- **MEDIUM:** HRV/stress slot-frame field semantics, SpO₂/sleep payload record layouts. (`stopRawPpg` is now HIGH — `write(0x6A,[1,13,0])`, fn 9510.)
- **LOW / unverified:** whether `DEVICE_NOTIFY (0x73)` is ever emitted; the exact SPP characteristic UUID string (discovered by `includes('72a')`, not hardcoded); on-device behavior of `0x80`-tagged history opcodes.

No app source was modified. All analysis artifacts are under `C:\Users\krish\AppData\Local\Temp\h59_re\`.
