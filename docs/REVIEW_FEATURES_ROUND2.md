# Feature-parity re-review — Round 2 (after the fix round)

**Role:** independent re-reviewer. No app source was modified.
**Sources read:** `docs/CRITIQUE_FEATURES.md` (the 102-feature baseline), all four work logs
(`WORK_TRANSPORT.md`, `WORK_LOGGING.md`, `WORK_ECG_GPS.md`, `WORK_OTA_WATCHFACE.md`), every
`lib/**/*.dart`, every `android/app/src/main/kotlin/**/*.kt`, `pubspec.yaml` and
`android/app/build.gradle.kts`. Claims in the work logs were treated as unverified until the
corresponding symbol was found in code with a concrete line number.

**Method:** re-scored the same 102 IDs with the same rubric used in the original audit
(Real = 1.0 · Partial = 0.5 · UI only = 0.25 · Stub = 0.1 · Absent = 0). A status is only
upgraded when there is a reachable path from a running-app action to a radio command, a
decode, a store write **and** — for "Real" — a UI read. Docs and work-log claims score
nothing by themselves.

---

## Verdict

**Revised score: 3.5 / 10** (was 2.5/10). Weighted credit is now 28.0/102 = 2.75/10; the
extra 0.75 is awarded for genuinely good transport, native-bridge and honesty work, using
the same courtesy the baseline applied. It is **not** a parity score.

**"Every possible feature implemented" is NOT achieved — not remotely.** 38 of 102 features
still have no code at all, 18 are screen-only, and 5 are scaffolds that cannot act. That is
**61/102 (60%) with no real end-to-end delivery**. Worse, the baseline's own definition of
parity ("all of P0–P3 shipped and verified on the real Galaxy S25 with the band worn",
`FEATURE_PARITY.md` §4) is still **0% met**: all four work logs state in writing that no
hardware was available, so no milestone exit criterion can have been exercised. The round
fixed the *central structural defect* of the first audit (good code, dead ends) for the
core data path and for device-control commands. It did not close the hardware, native or
credential blockers, and it left several user-facing false claims in place.

### Counts (same 102 features)

| Status | Round 1 | Round 2 | Δ |
|---|---:|---:|---:|
| **Real** | 4 | **5** | +1 |
| **Partial** | 12 | **36** | +24 |
| **UI only** | 20 | **18** | −2 |
| **Stub** | 14 | **5** | −9 |
| **Absent** | 52 | **38** | −14 |
| Weighted | 16.4/102 (1.6) | **28.0/102 (2.75)** | +11.6 |

32 statuses changed, all upward; none were downgraded. The work is real but heavily
concentrated in moving Absent/Stub → Partial, not Partial → Real.

---

## 1. Gaps CLOSED

### 1.1 The dead data path — now a working pipeline (the single biggest win)

| Feature | Evidence | Honest residual |
|---|---|---|
| **F-011 HR history sync: Stub → Real** | `lib/ble.dart:362` sends `requestHrHistory(0)`; `lib/ble.dart:383-386` calls `parseHrHistoryResponse` and emits `BandReading.hrBatch`; `lib/store.dart:186` writes `vitals.hrHistory`; `lib/features.dart:363-365` feeds the TrendChart. | No hardware run. History replaces, not merges with, live samples (`store.dart:186`). |
| **F-012 steps: UI only → Partial** | `lib/ble.dart:298,363` requests steps; `lib/ble.dart:388-393` calls `parseStepsResponse` and sums samples; `lib/store.dart:187` writes `vitals.steps`; rendered by Today. | `toDayRecords` still has no production caller; one total, no per-day series; distance/calories still never parsed. |
| **F-007 manual sync: broken → Partial** | `lib/ble.dart:357-380` now requests HR, steps, stress, HRV, sleep (NUS) plus SpO₂ and sleep-nights (bc); `lib/ble.dart:382-406` parses four histories. | Still declares success on *absence of an exception* after fixed 1.5 s/1.8 s sleeps (`ble.dart:367,379`; `store.dart:282-287`). Sleep is parsed then thrown away. |
| **F-101 SpO₂ mis-route FIXED** | SpO₂ now goes to its own field: `lib/ble.dart:540-545` → `BandReading.spo2` → `lib/store.dart:188-190` → `lib/features.dart:355` and `lib/data_features.dart:87`. No code writes SpO₂ into `hrBatch` any more. | It is a **single max value**, not an hourly series; no interval setting, no `BloodOxygenSettingReq`. Status stays Partial. |
| **F-105 / F-108 HRV + stress history: Stub/Absent → Partial** | `lib/ble.dart:364-365` requests both; `lib/ble.dart:394-405` parses via `parseSlotResponse`; `lib/store.dart:191-196` writes `hrvSamples`/`stressSamples`; round-tripped at `lib/persistence.dart:146-147,168-169`. | **The UI never reads them.** `lib/features.dart:350-360` still returns `kNoData` for BP, stress and HRV, with a now-false comment claiming the store has no such series. No stress tile on Today. |

### 1.2 Capability, binding and command reachability

| Feature | Evidence | Honest residual |
|---|---|---|
| **F-002 bind / reconnect / unbind: Absent → Partial** | `lib/ble.dart:176-185` reconnects to the saved remote id first; `lib/ble.dart:292` emits it; `lib/store.dart:78-85` auto-reconnects from persistence on launch; `lib/store.dart:170-173` persists the bound id; `lib/store.dart:366-381` + `lib/ble.dart:471-483` + `lib/protocol.dart:579,943` implement unbind (stop-session frames, disconnect, clear binding). | No verified band-side unbind opcode exists (0x54 collides with GPS-online); no native Android bond removal. Local forget only. |
| **F-003 capability negotiation: Stub → Partial** | `lib/ble.dart:296,499-505` parses the verified cmd-1 (set_time) reply into `DeviceCapabilities`; `lib/store.dart:131,151` exposes `supports()`; `lib/protocol.dart:362,407` implements `supports`/`deviceSupportsAction`; gating is actually applied in `lib/store.dart:399`. | **No UI file calls `supports()`** (grep: only `store.dart:399`). The 0x3C `DeviceSupportReq` builder is unused. No rows are hidden or disabled. |
| **F-004 time / 24 h: improved, stays Partial** | `lib/device_features.dart:1441` sends `setTime()`; `:1449` sends `set24Hour()`; reachable via `lib/main.dart:150-158` → `screens.dart:1276-1279`. | No read-back; `DeviceSettingsScreen`'s own `_band24h` is still local-only (`lib/features.dart:1674,1821-1822`). |
| **F-016 find band: UI only → Partial** | A real band command now leaves the app: `lib/device_features.dart:1480` sends `findBand()` through the wired `onCommand` (`lib/main.dart:155-158`). | **The dedicated `FindBandScreen` is still a false claim**: `lib/features.dart:1501-1509` calls only `store.tap()` yet tells a connected user "Locate signal sent to the band". |
| **F-501–F-506, F-606: UI only → Partial** | The dead-end is gone: `lib/main.dart:155-158` passes `onCommand` to `DeviceControlScreen`, `_send` at `lib/device_features.dart:1348-1356` now dispatches real frames. Rows include alarms `:1607-1614,1626`, sedentary/drink reminders `:1634-1639,1656`, HR interval `:1678`, battery saver `:1872`, reboot `:1882`, close-BT `:1893`, factory reset `:1930`, brightness `:1466`, camera `:1487`, music `:1495-1545`. | Dedicated screens (`AlarmsScreen` `lib/features.dart:1190-1213`, `DeviceSettingsScreen`) remain local-only. Toast is unconditional "Sent: $label" (`main.dart:157`) — no ack is awaited. `powerOff()` still throws (`device_features.dart:396`). Touch-action labels (F-507) remain invented. |
| **F-701 / F-702 camera & music: Stub → Partial** | Same `_send` path: `device_features.dart:1487,1495-1545` puts camera/music bytes on the radio. | No camera permission/plugin, no media-session plugin, no band→phone notify listener, so the *remote-control loop* cannot complete. |

### 1.3 HR alerts, spot measurement, logging

| Feature | Evidence | Honest residual |
|---|---|---|
| **F-017 HR alerts: UI only → Partial** | Typed `HrAlertEvent` + `HrAlertLevel` in `lib/models.dart`; threshold checks, 60 s cooldown and event stream at `lib/store.dart:215-247`; thresholds persisted at `lib/persistence.dart:227-228,242-243`. | In-app toast/stream only; no `flutter_local_notifications` (F-411 still Absent); `lib/features.dart:1727-1728` still shows `—` for thresholds. |
| **F-102 / F-104 / F-106 spot SpO₂ / BP / HRV: Absent → Partial (backend only)** | `lib/ble.dart:419-468` implements real `measure(rtype)`: start, collect only accepted frames, stop, summarize (BP uses `parseBpMeasure`); `lib/store.dart:385-420` gates it through `supports()` and maps results into `Vitals`; new fields at `ble.dart:38,42-46`, `models.dart:76-85`. | **Zero UI callers**: grep finds `measure(` only in `store.dart`/`ble.dart`/tests. No wizard, no button. The Vitals screen still renders `—` for BP/HRV even if a value is stored (`features.dart:350-360`). |
| **F-301 / F-509 manual logging: Stub → Partial** | `lib/logging.dart:39-185` is a real typed, versioned log with validation and tolerant decode; `lib/screens.dart:593,603+` opens real add dialogs for workout/water/sleep/mindfulness, renders only real entries, supports delete, and removes the invented "Evening walk". Fake HR/SpO₂/battery chart fallbacks are gone. | `WorkoutLog.decode/encode` (`logging.dart:151-179`) is **not wired into `AppPersistence`** — entries die on restart. The codec is dead code. |

### 1.4 Native OTA / watchface — real bridges, fail-closed

| Feature | Evidence | Honest residual |
|---|---|---|
| **F-601 firmware OTA: Stub → Partial** | `android/.../ota/DfuPlugin.kt:117-124,150,253,309,380-385` implements `h59/dfu` MethodChannel + progress EventChannel over `DfuHandle` with CRC16 pre-flight and callback-driven 7 steps; registered at `MainActivity.kt:19-21`; AAR vendored (`android/app/libs/qring_sdk_1.0.0.60.aar`, 3,042,508 B) and declared at `build.gradle.kts:50`; `OtaManager` defaults to `MethodChannelDfuPlatform` (`device_features.dart:783`). | **Every call returns `OTA_VENDOR_NOT_READY` in this build**: no custom `Application` registers `QCBluetoothCallbackCloneReceiver` or calls `BleOperateManager.getInstance(app).init()` (work log §6). No firmware picker (still a text field at `device_features.dart:1813-1814`), no hardware run. |
| **F-602 watchface marketplace: Stub → Partial** | `android/.../watchface/WatchfacePlugin.kt:75-82,106,155-212,271-351` implements list/apply/delete/install over `FileHandle` + `DialIndexReq`; registered at `MainActivity.kt:22-24`; default platform at `device_features.dart:1120`. | No catalog UI, preview, pricing or installer screen; `DeviceControlScreen` rows still use the pure-Dart frame builders, not the channel (`WORK_OTA_WATCHFACE.md` §6). Fails closed without the vendor SDK link. |
| **F-607 unbind: Absent → Partial** | Covered in §1.2. | Local forget + stop frames only. |

### 1.5 Honest UI/model scaffolding where there was nothing (still NOT real)

| Feature | New status | Evidence | Why it is not credit-worthy as "real" |
|---|---|---|---|
| F-201–F-206 ECG (6) | Absent → **UI only** | `lib/ecg.dart:69-145` (model + RMSSD/SDNN maths), `:151-228` (waveform painter), `:251-761` (guide/measure/result/history screens). Command constants `:36-45` are **never written**. | Default control throws `UnsupportedError` (`ecg.dart:54-56`); default sample stream is empty; QTc stays `null`; risk enum has only `estimated`/`unavailable` (`:59-64`) — no 6-dimension analysis, no QRS/ST/PNN20, no persistence, no 0x78 protocol-generation check. |
| F-305 GPS run | Absent → **UI only** | `lib/gps_tracking.dart:62-169` (Haversine, TCX, derived pace), `:188-510` (track/export/history UI). | Default stream emits nothing; no permission request, no foreground service, no map, no calorie model, no band GPS. TCX is a preview dialog only. |

### 1.6 Honesty fixes worth recording

- `lib/main.dart:101` replaces the false "Band buzz: …" toast with "Notification event received (band haptics pending)".
- `WORK_LOGGING` removed all invented series: no `[78,80,79,82]` battery chart, no fabricated HR/SpO₂ sparklines, no hard-coded "Evening walk" (`lib/screens.dart`).
- ECG/GPS code consistently displays `—` / explicit "not connected" copy instead of plausible-looking numbers.

---

## 2. Gaps still OPEN, grouped by blocker

### 2.1 Hardware (nothing here can be signed off without a band)

- **Zero hardware-in-the-loop verification for any feature.** All four work logs say so
  explicitly (`WORK_TRANSPORT.md:124-126`, `WORK_ECG_GPS.md:180-192`,
  `WORK_OTA_WATCHFACE.md:219-244`). Zero of milestones M0–M8 meet their exit criteria
  under `FEATURE_PARITY.md` §4.
- **F-601 OTA / F-602 watchface cannot touch hardware** — vendor SDK BLE link is never
  established (`MainActivity.kt` registers only the three Flutter plugins; no
  `QCBluetoothCallbackCloneReceiver`, no `BleOperateManager.init()`). Both channels fail
  closed by design. No firmware was flashed.
- **F-305 / F-306 GPS** — no foreground location service, no permission grant, no map,
  no A-GPS warming, no band GPS/time sync. `kGpsVendorOnlineCommand` is an unused constant
  (`gps_tracking.dart:29`).
- **F-201–F-206 ECG acquisition** — no capture transport, no real sample rate, no lead
  contact/charging/not-worn device states.
- **F-401–F-403 push haptics** — `BandHaptics.impl` is still `NoOpBandHapticBridge`
  (`BandHapticBridge.kt:20-33`); the AAR-backed `QrBandHapticBridge` is still commented-out
  pseudocode (`:49-78`). **Nothing ever buzzes the band.** F-402/F-403 still read no
  caller/text. The AAR now exists locally, so this is a wiring + verification job, not a
  licensing invention.
- **F-002 / F-607 native bond removal** needs a platform channel and a device.

### 2.2 Credentials / accounts

- **F-806 AI health report** — no API key is configured; `lib/screens.dart:336` still calls
  `_ai.config.enable()` unconditionally, bypassing the documented opt-in.
- **F-307 Strava export** — no OAuth client/tokens; TCX generation exists but no upload,
  retry queue or sign-in. The DataScreen row is still "Not connected".
- **F-308 Google Fit / Health Connect** — no account wiring, no plugin, row still
  "Not connected".
- **F-412 Firebase/push messages** — no FCM plugin or service.
- **AAR licensing review** — the vendor AAR is now vendored in the repo; legal sign-off
  before shipping is still outstanding despite `flutter build apk --debug` succeeding.

### 2.3 Native / platform work not done

- `pubspec.yaml` functional plugins are only `flutter_blue_plus`, `http` and
  `shared_preferences`. **No** `geolocator`, `workmanager`, `flutter_local_notifications`, `local_auth`,
  `health_connect`, camera or media-session plugin. Therefore F-008, F-411, F-305, F-808,
  F-307/F-308, F-701/F-702 native legs and F-703–F-707 are blocked.
- **F-008 auto-sync + incremental cursors** — still a persisted boolean
  (`store.dart:98,323`; `persistence.dart:225,240`); no scheduler, no per-metric cursor, no
  `sync_entity` equivalent.
- **F-411 HR alert local notification** — only a toast + stream (`store.dart:215-247`);
  no notification, no tap-through to HR detail.
- **F-406 contacts sync**, **F-404 SMS templates**, **F-405 call forwarding** — no
  contacts plugin/picker, no template store, no `CALL_PHONE` permission.
- **F-408 ANCS bind**, **F-410 custom light/vibration patterns**, **F-409 DND write** —
  no `BindAncsReq`, no pattern builder, no `DndReq` (quiet hours is local-only).
- **F-707 transcription**, **F-706 Wi-Fi import**, **F-703 BLE audio** — no
  `RECORD_AUDIO`, no `NEARBY_WIFI_DEVICES`, no codec AAR bridge.
- **F-609 diagnostics log / F-608 / F-609 feedback** — no code.
- **F-603–F-605 DIY watchface / themes / resource update** — `TypeDiyWatchFace` is a
  native constant only; no flow.

### 2.4 Reverse-engineering unknowns (do not fabricate a protocol)

- **ECG opcode generation:** vendor `0x6C–0x70` vs QWatch Pro `0x78`; `0x78` is
  `CMD_PHONE_SPORT_N0TIFY` in the vendor table. No protocol-generation check exists, so
  `ecg.dart` correctly refuses to send anything (`WORK_ECG_GPS.md` §1.1).
- **`HealthEcgRsp` framing, sample rate, lead posture, QT interval** — unrecovered; QTc
  deliberately `null`.
- **Band-side unbind opcode** — unrecovered; 0x54 collides with GPS-online. Current
  `unbindFrames()` are only the five verified stop-measure frames (`protocol.dart:579`).
- **Sleep:** both protocols unimplemented end-to-end. `lib/ble.dart:547-550` parses then
  **discards** sleep nights; `requestSleepHistory()` result is never published; the
  staged blob → `SleepSession` mapping has no production caller; "Add nap" is an explicit
  "not connected" dialog (`lib/features.dart:664-671`); no old/new protocol switch.
- **BP calibration/reference, SpO₂ interval (`BloodOxygenSettingReq`), temperature/glucose/
  UV decoders, body-battery algorithm, `TargetSettingReq`, `PhoneSportReq`, band sport
  records, `MuslimReq`** — all undefined; do not guess.
- **Steps detail:** calories and distance have no parser, and `toDayRecords`
  (`protocol.dart:883`) is still unused in `lib/`.

### 2.5 Cross-cutting honesty gaps that remain (not a "blocker" category, but open)

These are user-visible defects, not missing features. They should be fixed before any
parity claim:

| # | Problem | Evidence |
|---|---|---|
| 1 | Find-band screen lies when connected | `lib/features.dart:1507-1509` |
| 2 | Device-control toast claims "Sent: …" with no ack check | `lib/main.dart:155-158`; `lib/device_features.dart:1348-1355` |
| 3 | Vitals UI shows `—` for BP/stress/HRV **even though the store now holds those values**; stale comment says the store has no such series | `lib/features.dart:350-360`, `:376-378` |
| 4 | Sleep nights parsed then discarded | `lib/ble.dart:547-550` |
| 5 | SpO₂ is one max, never an hourly series | `lib/ble.dart:540-545` |
| 6 | Sync declares success on fixed timeouts, not on received responses | `lib/ble.dart:367,379`; `lib/store.dart:282-287` |
| 7 | Spot-measurement backend has no UI caller; codec for manual logs has no persistence caller | `lib/store.dart:385` (no callers); `lib/logging.dart:151-179` (unused) |
| 8 | AI report opt-in bypassed | `lib/screens.dart:336` |

---

## 3. Compact status grid (all 102 IDs)

`R` Real · `P` Partial · `U` UI only · `S` Stub · `A` Absent. `↑` = upgraded this round.

| Group | Statuses |
|---|---|
| **G0** (18) | F-001 P · F-002 P↑ · F-003 P↑ · F-004 P · F-005 R · F-006 A · F-007 P · F-008 S · F-009 P · F-010 R · F-011 **R↑** · F-012 P↑ · F-013 U · F-014 P · F-015 A · F-016 P↑ · F-017 P↑ · F-018 R |
| **G1** (15) | F-101 P · F-102 P↑ · F-103 P↑ · F-104 P↑ · F-105 P↑ · F-106 P↑ · F-107 U · F-108 P↑ · F-109 U · F-110 A · F-111 A · F-112 U · F-113 U · F-114 P · F-115 A |
| **G2** (6) | F-201 U↑ · F-202 U↑ · F-203 U↑ · F-204 U↑ · F-205 U↑ · F-206 U↑ |
| **G3** (9) | F-301 P↑ · F-302 A · F-303 R · F-304 U · F-305 U↑ · F-306 A · F-307 S · F-308 S · F-309 A |
| **G4** (13) | F-401 P · F-402 S · F-403 P · F-404 A · F-405 A · F-406 S · F-407 P · F-408 A · F-409 P · F-410 A · F-411 A · F-412 A · F-413 U |
| **G5** (9) | F-501 P↑ · F-502 P↑ · F-503 P↑ · F-504 A · F-505 P↑ · F-506 P↑ · F-507 U · F-508 U · F-509 P↑ |
| **G6** (9) | F-601 P↑ · F-602 P↑ · F-603 A · F-604 A · F-605 A · F-606 P↑ · F-607 P↑ · F-608 A · F-609 A |
| **G7** (7) | F-701 P↑ · F-702 P↑ · F-703 A · F-704 A · F-705 A · F-706 A · F-707 A |
| **G8** (9) | F-801 A · F-802 A · F-803 A · F-804 A · F-805 A · F-806 P · F-807 A · F-808 U · F-809 U |
| **G9** (7) | F-901 A · F-902 A · F-903 A · F-904 A · F-905 A · F-906 A · F-907 A |

Group totals: G0 R4/P10/U1/S1/A2 · G1 P8/U4/A3 · G2 U6 · G3 R1/P1/U2/S2/A3 ·
G4 P4/S2/U1/A6 · G5 P6/U2/A1 · G6 P4/A5 · G7 P2/A5 · G8 P1/U2/A6 · G9 A7.

---

## 4. Score rationale (3.5/10)

**+ Real gain:** the first audit's headline defect — parsers and builders that never ran —
is substantially repaired. HR/steps/stress/HRV history now decode into the store; SpO₂ no
longer corrupts the HR chart; capability bytes are parsed; MAC binding, auto-reconnect and
local unbind work; `onCommand` makes ~25 device-control rows reach the radio; OTA and
watchface have genuine native MethodChannel/EventChannel bridges over the vendored AAR;
manual logging is real in-session; ECG/GPS/TCX have honest model + UI scaffolding. That is
worth roughly a full point over the baseline.

**− Why it stops at 3.5:**
- Only **one** feature moved to Real (F-011). 32 upgrades produced 24 Partials, not shippable
  features.
- **38 Absent + 18 UI only + 5 Stub = 61/102** are still not delivered end-to-end. Entire
  groups remain blank: G9 (7/7 absent), G7 (5/7 absent), most of G8.
- **Zero hardware verification**; OTA/watchface deliberately fail closed; push haptics are
  still a no-op.
- Stored stress/HRV/BP values are invisible to the UI, spot-measurement code has no caller,
  and sync still reports success on a timer rather than on responses.
- The Find-band false claim and the unconditional "Sent:" toast survive the fix round.
- No new functional plugin was added (`pubspec.yaml` unchanged in practice), so every
  native-blocked feature stays blocked.

**To reach 5/10:** wire the store→UI display for stress/HRV/BP, add the spot-measurement
wizard, persist `WorkoutLog`, publish sleep nights, fix the two false claims, add local
notifications, and do at least one real-band verification pass for the data path.

**To approach 10/10:** all P0–P3 features must ship **and** be verified on the actual Galaxy
S25 with the band worn, including ECG acquisition and risk states, Strava/Health Connect,
native GPS, OTA/watchface end-to-end, and the 38 currently-absent features. None of that
has happened.
