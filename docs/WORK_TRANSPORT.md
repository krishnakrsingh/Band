# Transport-layer build order: items #4, #5, #6, #8, #9

Scope: `lib/protocol.dart`, `lib/models.dart`, `lib/persistence.dart`,
`lib/ble.dart`, `lib/store.dart` only, plus a new test file. Existing UI-facing
signatures (`connect`, `sync`, `sendRaw`, `vitals`, `hrAlerts`, `setHrAlerts`, …)
are unchanged; everything below is additive.

## #4 — Capability negotiation and honest gating

- `ble.dart`: on connect the verified `set_time` request is sent as before; its
  cmd `0x01` reply is now parsed in `_onFrame` with
  `OpenH59Protocol.parseSetTimeResponse` and delivered as
  `BandReading.capabilities`. The bitmap is cleared on disconnect.
- `protocol.dart`:
  - `const int cmdCapabilitiesH59 = 0x3C` (`DeviceSupportReq` key, no captured
    response layout — exposed but not relied on).
  - `Uint8List buildReadCapabilitiesPacket()` /
    `OpenH59Protocol.readCapabilities()`.
  - `DeviceCapabilities.supports(String action)` and
    `bool deviceSupportsAction(DeviceCapabilities? caps, String action)`.
    Known actions: `hr`/`heartRate`, `battery`, `steps` (always available —
    verified on this band), `spo2`/`bloodOxygen`, `bp`/`bloodPressure`,
    `stress`, `hrv`, `sleep`, `temp`/`temperature`. Unknown actions return
    `false`; optional metrics return `false` until negotiation completes.
- `store.dart`: `DeviceCapabilities? get capabilities`, `bool supports(String action)`.
  `measure()` and the optional-history paths are gated through `supports`.
  No UI file was edited, so screens can call `store.supports('spo2')` etc. to
  hide/disable rows; where they do not yet do so, no fake value is produced.

## #5 — Bind / device id / auto-reconnect / unbind

- `ble.dart`: `BandSource.preferredDeviceId` (getter/setter) and
  `BandReading.deviceId`. `BleBandSource.connect()` first tries
  `BluetoothDevice.fromId(savedId)` (Android MAC), then prefers a matching
  scan result, then falls back to strongest RSSI. The connected remote id is
  emitted as a reading.
- `store.dart`: on construction, a persisted `selectedDeviceId` is copied to
  `source.preferredDeviceId` and `connect()` is attempted from a microtask
  (real transport only). `_onReading` persists the connected id; it is exposed
  as `String? get boundDeviceId`.
  `Future<void> unbind()` stops band-side sessions via the source, clears the
  persisted id (`saveSelectedDeviceId('')`), clears local binding/capabilities
  and reports a toast.
- `protocol.dart`: `const List<int> kAllRealtimeTypes`,
  `List<Uint8List> buildUnbindFrames()` / `OpenH59Protocol.unbindFrames()`,
  `Future<void> BandSource.unbind({List<int>? bandFrame})`.
  **Honesty note:** no band-side unbind opcode was recovered; `0x54` collides
  with GPS-online (`docs/ROADMAP.md §1.3`), so nothing is invented. The frames
  actually sent are the five verified `stopMeasure` frames; an optional
  captured frame can be passed as `bandFrame` later. Bond-state removal via a
  native platform channel remains a follow-up.
- `persistence.dart`: `selectedDeviceId` / `saveSelectedDeviceId` already
  existed and are now actually used.

## #6 — HR alerts (in-app only)

- `persistence.dart`: `int get hrLow` (default 50), `int get hrHigh`
  (default 120), `Future<void> saveHrLow(int)`, `saveHrHigh(int)`. Additive
  settings keys with fallbacks, so no destructive schema bump.
- `models.dart`: `enum HrAlertLevel { none, low, high }` and
  `class HrAlertEvent { level, bpm, time, threshold, message }`.
- `store.dart`: `int get hrLow/hrHigh`, `void setHrLow(int)`, `setHrHigh(int)`
  (clamped and kept ordered, persisted); `Stream<HrAlertEvent> get hrAlertEvents`,
  `void Function(HrAlertEvent)? onHrAlert`, `HrAlertEvent? get activeHrAlert`,
  `String? get hrAlertMessage`. Live HR is checked against the thresholds when
  `hrAlerts` is on; a crossing emits a typed event plus an in-app toast, with
  a 60 s per-level cooldown. Normal HR clears the active alert without an
  extra notification. **No notification plugin was added** — a native
  notification with tap-through is an explicit follow-up.

## #8 — Spot measurements

- `ble.dart`: `Future<BandReading> measure(int rtype, {int count = 10})` on
  `BandSource` (default empty implementation) and a real override in
  `BleBandSource`. It pauses live HR, sends `startMeasure`, collects only
  accepted real-time frames for that `rtype`, sends `stopMeasure`, restores
  live HR, then summarises with `summarizeScalarMeasure` /
  `summarizeBpMeasure`. No samples ⇒ empty reading, no fabricated value.
- `BandReading` new fields: `spo2`, `stress`, `hrvSpot`, `bpSystolic`,
  `bpDiastolic`, `bpHeartRate` (all `int?`).
- `store.dart`: `Future<BandReading> measure(int rtype, {int count = 10})`
  maps rtype → capability action, refuses ungated/unsupported features, maps
  the returned reading into `Vitals` via `_onReading`, toasts a real result (or
  "No measurement received — showing saved data") and persists the cache.
- `models.dart Vitals` new fields: `List<int> stressSamples`, `int stress`,
  `int hrvSpot`, `int bpSystolic`, `int bpDiastolic`, `int bpHeartRate`
  (0 = no reading). `hrvSamples` remains the history series.

## #9 — Stress + HRV history

- `ble.dart.sync()` already requests cmd 55/57; `_publishHistory()` now parses
  both with `OpenH59Protocol.parseSlotResponse` and emits `BandReading.hrv`
  (HRV) and the new `BandReading.stressSamples` (stress).
- `store.dart._onReading` maps them to `vitals.hrvSamples` and
  `vitals.stressSamples`; `persistVitals()` and the cached-load path round-trip
  both series plus the spot fields through `HealthSnapshot`.

## Verification

Commands (Flutter 3.35.7, `$env:Path='C:\src\flutter\bin;'+$env:Path`) and exact
final output after the last source edit:

```
PS C:\Users\krish\Downloads\band> flutter analyze --no-pub
Analyzing band...                                               
No issues found! (ran in 6.1s)
```

```
PS C:\Users\krish\Downloads\band> flutter test --no-pub
...
00:01 +59: C:/Users/krish/Downloads/band/test/widget_test.dart: smoke
00:01 +60: C:/Users/krish/Downloads/band/test/widget_test.dart: smoke
00:01 +61: C:/Users/krish/Downloads/band/test/widget_test.dart: smoke
00:01 +62: All tests passed!
```

The same commands were also run immediately before the final `DeviceCapabilities`
equality tweak: `No issues found! (ran in 7.1s)` and a full 62/62 pass.

62/62 tests pass (was 40/40 before this work; added
`test/transport_features_test.dart` with 9 tests covering gating, bind/unbind
persistence, HR alert thresholds/stream, capability-gated measurement, stress
and HRV series, and snapshot round-trip). No hardware was available, so no
on-band verification was performed; parser/measurement logic is exercised only
with injected frames in unit tests.

One out-of-scope one-line cleanup was needed to keep `flutter analyze` green:
removed the unused `import 'dart:math';` from `test/ecg_gps_test.dart` (no other
line in that file was changed).

## Follow-ups (deliberately not done here)

- Native HR-alert notification + tap-through (needs a plugin dependency).
- Band-side unbind frame / Android bond removal (needs hardware capture).
- UI rows for `supports()`, spot measurement wizard, thresholds and stress/HRV
  charts (UI files are owned by other workers).
