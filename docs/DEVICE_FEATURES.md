# Device-control feature family — implementation notes

Files: `lib/device_features.dart` (implementation), this document (spec + honesty ledger).
No other project files were modified.

## Sources of truth

| Source | What it gave us |
|---|---|
| `lib/protocol.dart` | Verified 16-byte frame + checksum (`makeH59Packet`), BCD helpers, 0xBC large-data framing (`bcFrame`), `buildSetTimePacket` |
| `docs/RE_VENDOR_SDK.md` §4.5, `javap_c.txt` | Command key bytes (`CMD_*` constants), `DfuHandle` step list, large-data action codes |
| `docs/RE_H59_PROTOCOL.md` §3–4 | Exact captured frames for find-band, alarm set/clear, set-time |
| `req_keys.txt`, `javap_reqrsp.txt` | `MixtureReq` keys and read/write sub-byte pattern, `CameraReq` action bytes |
| `docs/FEATURE_PARITY.md` | Feature IDs, OTA battery guard, approach (Dart vs MChannel) |

Confidence tags used in code (`ProtocolConfidence`) and below:

- **VERIFIED** — exact bytes recovered from bytecode/disassembly of the shipped
  app or AAR. Safe to treat as the wire protocol.
- **INFERRED** — command key verified, but the AAR's payload byte offsets were
  not decompiled. The frame is shaped from documented parameter semantics and
  needs one device-in-the-loop capture before being trusted.
- **STUB** — no wire command was recovered; the code refuses to invent one.

## 1. `DeviceControl` — command builders

All methods return `Uint8List` (16-byte NUS frames) and are pure Dart. The
caller owns the BLE write. `DeviceControl.specs` exposes the same ledger at
runtime for UI/tooling.

| Method | Key | Confidence | Notes |
|---|---|---|---|
| `setTime([dt])` | `0x01` | VERIFIED | Delegates to `protocol.dart` `buildSetTimePacket`: BCD yy/mm/dd/HH/MM/SS + weekday 1 |
| `findBand()` | `0x50` | VERIFIED | Exact captured frame `50 55 AA 00 … 00 4F` |
| `setAlarm(...)` / `clearAlarm(slot)` | `0x23` | VERIFIED | `[slot, 1, bcd(h), bcd(m), b0…b6]` / `[slot, 0, 0…0]`; bit 0 = Monday |
| `reboot()` | `0x08` | VERIFIED | `SimpleKeyReq(CMD_RE_BOOT)`, empty payload |
| `factoryReset()` | `0xFF` | VERIFIED | `SimpleKeyReq(CMD_RE_STORE)`, empty payload; destructive — UI confirms |
| `setHrInterval(...)` | `0x16` | VERIFIED | `band.py` `set_hr_logging`: `[2, enabled?1:2, interval]` |
| `cameraShutter()` / `enterCamera()` | `0x02` | VERIFIED | Key + `CameraReq` action byte 4. The band later sends a take-photo notify; the **phone** takes the photo |
| `cameraKeepAwake()` / `exitCamera()` | `0x02` | VERIFIED | Action bytes 5 / 6 from `javap` |
| `readCapabilities()` | `0x3C` | VERIFIED | `DeviceSupportReq`, empty payload |
| `set24Hour(bool)` | `0x0A` | INFERRED | `TimeFormatReq` write sub-byte 2 |
| `setBrightness(int)` | `0x1B` | INFERRED | `[2, 0..100]` |
| `setBatterySaver(bool)` | `0x76` | INFERRED | `[2, 0/1]` |
| `setSedentaryReminder(...)` | `0x25` | INFERRED | `[2, on, bcd start, bcd end, days, interval]` |
| `setDrinkReminder(...)` | `0x27` | INFERRED | `[2, on, bcd h, bcd m, days]` |
| `setTouchConfig(...)` | `0x3B` | INFERRED | Key and `appType` 0–10 table verified; write byte order inferred |
| `setMusicControl(bool)` | `0x1C` | INFERRED | `MusicSwitchReq` write |
| `music*()` | `0x1D` | INFERRED | Action byte: play/pause 0, next 1, prev 2, vol+ 3, vol− 4, mute 5 |
| `pushNotification(text, type)` | `0x72` | INFERRED | `PushMsgUintReq`; **text is gated** by `allowNotificationText`; 12-byte UTF-8 cap |
| `closeBluetooth()` | `0x54` | INFERRED | `BluetoothCloseReq.getWriteInstance()` has no business parameter |
| `setHrAlerts(...)` | `0x16` | INFERRED | Extends verified HR command with high/low threshold bytes from `getWriteInstance(enable, interval, start, low, high)` |
| `powerOff()` | — | STUB | Throws `UnsupportedError`. Vendor calls `BleOperateManager.shutdown()`; `SimpleKeyPowerOffReq` exists but its key was not recovered. Do not guess a high-risk opcode. |

## 2. `WeatherSync` — `CMD_SEND_WEATHER_FORECAST` (`0x1A`)

- Key 0x1A is VERIFIED (`WeatherForecastReq`, `req_keys.txt` line 258).
- Payload `[2, month(BCD), day(BCD), conditionCode, minTemp(i8), maxTemp(i8), uv]`
  is **INFERRED**. The AAR exposes a builder whose field offsets were not
  decompiled, so hardware confirmation is required.
- `buildForecast()` emits at most 4 day frames; temperature is signed
  two's-complement and clamped to −128…127 °C.

## 3. `ContactsSync` — contacts + quick SMS

- Contacts use VERIFIED 0xBC framing (`bcFrame`) with VERIFIED action `0x29`
  (`ACTION_Contacts_New`); legacy firmware uses `0x2D`. Inner record
  (`[type, seq, len+UTF8(name), len+UTF8(phone)]`) is **INFERRED**.
- Quick SMS uses VERIFIED key `0x72` with INFERRED text layout.
- **Privacy by construction:** `allowContactSync` and `allowText` both default
  to `false`. While false, the builders throw *before* encoding any content —
  no contact data or message text is silently pushed to the band.

## 4. `OtaManager` — DFU state machine

`DfuPlatform` is a narrow MethodChannel abstraction over vendor `DfuHandle`.
`MethodChannelDfuPlatform` maps the exact recovered steps to method names:

| `DfuStep` | Channel method | Vendor call |
|---|---|---|
| `initCallback` | `dfu.initCallback` | `DfuHandle.getInstance().initCallback(path)` |
| `switchToOta` | `dfu.switchToOta` | `switchToOta(...)` → `SwitchOTARsp` / `IOpResult`; device reboots and reconnects on `SERIAL_PORT_SERVICE` / `…WRITE` / `…NOTIFY` |
| `checkFile` | `dfu.checkFile` | `checkFile(path)` |
| `start` | `dfu.start` | `start(IOpResult[, force])` |
| `sendPacket` | `dfu.sendPacket` | `sendPacket()` (pump until complete) |
| `check` | `dfu.check` | `check()` (verify) |
| `endAndRelease` | `dfu.endAndRelease` | `endAndRelease()` |

Progress events come from `EventChannel('h59/dfu/progress')` (`DfuHandle`
callbacks → Dart). `OtaManager.start()` enforces the 30 % battery guard from
`FEATURE_PARITY.md` §5.2, emits `OtaProgress` on every step, performs best-effort
`endAndRelease()` cleanup on failure, and supports `cancel()`.

**Stub fallback:** `StubDfuPlatform` (the default) reports
`"not yet connected — the vendor DFU MethodChannel is not wired"` at the first
step, so the UI compiles and behaves honestly with no native plugin.

## 5. `WatchfaceManager`

- `buildListCommand()` / `buildApplyCommand(index)` use VERIFIED `DialIndexReq`
  key `0x75` (payload INFERRED).
- `buildDeleteCommand(id)` uses VERIFIED 0xBC framing + action `0x3A`
  (`ACTION_Custom_WatchFace`), payload INFERRED.
- `WatchfacePlatform` abstracts the large-data `FileHandle` transfer.
  `StubWatchfacePlatform` is the default and reports "not yet connected";
  `MethodChannelWatchfacePlatform` is the optional native path.

## 6. `DeviceControlScreen`

Borderless white/black UI built only from `IosPage`, `IosSection`, `IosRow`,
`IosButton` (plus local switch/slider rows matching the same tokens). Every
control calls the optional `onCommand(frame, label)` callback; with no callback
it reports that the action is not wired, never a false success. Destructive
actions (set time, alarm clear, apply/delete watchface, OTA start, reboot,
close Bluetooth, power off, factory reset) go through `showCupertinoDialog`
confirmation. Contact sync and message text have independent opt-in switches.

Constructor:

```dart
DeviceControlScreen(
  store: appStore,
  control: DeviceControl(),                 // optional, real command builder
  otaManager: OtaManager(),                 // optional, stub by default
  watchfaceManager: WatchfaceManager(),     // optional, stub by default
  onCommand: (frame, label) => ble.write(frame), // optional transport hook
)
```

## Known limitations / next verification steps

1. INFERRED payloads need one capture per command on a real band; the keys and
   framing are already trustworthy.
2. Music action bytes and weather/contact inner layouts are the highest-risk
   guesses — treat them as untrusted until captured.
3. Power off has no wire command; wire `onPowerOff` to a vendor MethodChannel
   `shutdown()` implementation.
4. Long notification text needs a multi-packet path; the 16-byte frame caps it
   at 12 UTF-8 bytes.

## Verification status

- `flutter analyze` (Flutter 3.35.7) reports **no issues in either owned file**.
  (`lib/device_features.dart` and this document.)
- Byte-level spot check of VERIFIED builders against `RE_H59_PROTOCOL.md` §4:
  find band `50 55 AA … 4F`, alarm set `23 01 01 07 30 01… 63`, alarm clear
  `23 01 00… 24`, factory reset `FF…FF`, reboot `08…08` — all match.
- The final workspace analyze run reported 4 errors in **other agents'**
  concurrently-edited files (`lib/main.dart` lines 143/145 area and
  `lib/screens.dart:997`); those files are outside this task's write scope and
  were not touched. `main.dart` already instantiates
  `DeviceControlScreen(store: widget.store)`, which matches this screen's API.
