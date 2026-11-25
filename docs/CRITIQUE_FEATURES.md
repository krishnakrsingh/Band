# Feature-parity critique — evidence-backed audit

**Role:** feature-parity auditor (no app source modified).
**Sources read:** `FEATURE_PARITY.md` (102 feature IDs, not "90+"), `FEATURE_COVERAGE.md`,
`FEATURES_BUILT.md`, `DEVICE_FEATURES.md`, `DATA_FEATURES.md`, and every `lib/*.dart` plus
the Kotlin bridge and `AndroidManifest.xml`.
**Verification run:** `flutter analyze --no-pub` → No issues found;
`flutter test --no-pub` → 40/40 pass. Both are true and both are nearly irrelevant to
parity: the tests are pure parser/JSON unit tests and `test/widget_test.dart` is literally
`expect(1 + 1, 2)`. No hardware, integration, or end-to-end BLE test exists.

## Verdict

**Feature coverage: 2.5 / 10.**

`FEATURE_PARITY.md` defines full parity as "all of P0–P3 shipped and verified on the real
Galaxy S25 with the band worn" (§4). Measured against that definition, coverage is **0%**:
zero milestones (M0–M8) meet their exit criteria. Weighted credit (real = 1.0, partial =
0.5, UI only = 0.25, stub = 0.1, absent = 0) gives 16.4/102 = 16%, i.e. **1.6/10**. I award
2.5 rather than 1.6 only because the transport and the pure-Dart protocol layer are
genuinely good, tested work — but they are largely *not connected to the app* (see §2).

| Status | Count | Meaning used here |
|---|---|---|
| **Real** | 4 | End-to-end: byte/command → decode/store → UI, exercised by the running app |
| **Partial** | 12 | Some real machinery, but a critical leg is missing or broken |
| **UI only** | 20 | Screen/rows exist and mutate local state; no BLE/native effect |
| **Stub** | 14 | Builder/scaffold exists but refuses or cannot act (or is a toast) |
| **Absent** | 52 | No code, no permission, no data model, no screen |

**P0 scorecard (FEATURE_PARITY §4):** capabilities ✗ · live HR ✓ · steps/sleep/HR sync ✗ ·
battery ✓ · goals (local only) ~ · cache (partial) ~ · manual logging ✗ · HR alert ✗ ·
connect ✓. Roughly 3 of 9 P0 exit criteria pass.

---

## 1. Complete 102-feature audit

Statuses are deliberately harsh: "the parser exists in `protocol.dart`" is **not** an
implementation if no caller in the app ever invokes it. Every "Evidence" citation is a
concrete location or an absence verified by ripgrep over `lib/**/*.dart`.

### G0 — Foundation (P0)

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-001 | Scan & discover | **Partial** | `lib/ble.dart:99-145` scans NUS UUID and picks strongest RSSI. No scan list UI, no MAC/RSSI display, no user-initiated scan beyond "Connect". |
| F-002 | Pair / bind / reconnect / unbind | **Absent** | `BleBandSource._connect` connects to whatever advertises; no bond, no MAC persisted (`persistence.dart` has `selectedDeviceId` getter but no writer/use), no reconnect on relaunch, no unbind command. |
| F-003 | Capability negotiation | **Stub** | `parseCapabilities` (`protocol.dart:463`) and `DeviceControl.readCapabilities()` (`device_features.dart:204`) exist; neither is called by the app. No ~90-flag bitmask, no UI gating. |
| F-004 | Set/read device time + 24 h | **Partial** | `ble.dart:194` sends verified `setTime()` on connect. 24 h switch (`features.dart:1794`) only mutates `_band24h` local state; no `TimeFormatReq` write, no read-back. |
| F-005 | Battery + charging | **Real** | `ble.dart:268-273` → `AppStore._onReading:125-126` → `BatteryRing`/Today tile. Low-battery alert (part of F-005) is absent. |
| F-006 | Firmware/version info | **Absent** | `BandReading.firmware` field (`ble.dart:44`) is never populated; no `AppRevisionReq` builder. UI shows demo `'2.1.4'` (`models.dart:135`) or `'—'`. |
| F-007 | Manual sync (all metrics) | **Partial (broken)** | `ble.dart:245-255` requests only HR, steps, sleep, SpO₂. Of those, HR/steps replies are never parsed in-app; sleep is parsed then discarded; SpO₂ is mis-routed (see F-101). `store.sync():158-184` still sets `lastSyncAt` and toasts "Sync complete". |
| F-008 | Auto-sync + incremental cursors | **Stub** | `store.autoSync` is a persisted boolean (`store.dart:205`) with no scheduler and no cursor. `sync_entity` equivalent does not exist. |
| F-009 | Cached/offline data | **Partial** | `persistence.dart` persists 12 `Vitals` fields; relative "Synced x min ago" is real. No per-metric series, no sport/sleep stages beyond totals, no per-device store. |
| F-010 | Live HR streaming | **Real** | `ble.dart:194-200,215-242`, `protocol.dart:483-519`, `store.dart:116-127`. RRI captured too. Hardware pass still outstanding. |
| F-011 | HR history sync | **Stub** | `requestHrHistory(0)` is sent (`ble.dart:250`), but `parseHrHistoryResponse` is called only in `test/protocol_test.dart`. No history reaches `vitals.hrHistory` from bulk sync. |
| F-012 | Today steps/distance/calories | **UI only** | `requestSteps(0)` sent, `parseStepsResponse`/`toDayRecords` never called in `lib/`. Values come from demo (`models.dart:88-98`) or cached snapshot. Calories/distance are not parsed at all. |
| F-013 | Sleep (both protocols) | **UI only** | `ble.dart:293-296` parses the bc sleep blob and throws the result away (`nights` used only in `debugPrint`). `SleepDetailScreen` renders demo/cache sessions; awake/efficiency/score always `—`; "Add nap" is an explicit "not connected" dialog (`features.dart:647-663`). No old/new protocol switch. |
| F-014 | Goals/targets | **Partial** | `setStepGoal` persisted locally (`store.dart:198-202`); no `TargetSettingReq`, no kcal/distance/sport/sleep goals. |
| F-015 | Profile | **Absent** | No profile model/screen; Settings hardcodes `Text('Krish')` (`screens.dart:863`). |
| F-016 | Find band | **UI only + false claim** | `FindBandScreen._find()` calls only `store.tap()` (phone haptic) but tells the user "Locate signal sent to the band" when connected (`features.dart:1482-1484`). Verified `DeviceControl.findBand()` builder exists but is unreachable from the app (no `onCommand` passed, §2). |
| F-017 | HR high/low alerts | **UI only** | `store.hrAlerts` boolean persisted; `setHrAlerts` builder never wired; threshold rows show `—` (`features.dart:1702-1703`); no local notification. |
| F-018 | Phone-action haptics | **Real** | `AppStore.tap()` → `HapticFeedback.selectionClick()` (`store.dart:104-106`). |

### G1 — Health metrics (P1)

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-101 | SpO₂ history + interval | **Partial (broken)** | `ble.dart:286-291` parses bc 0x2A correctly, then feeds `h.max` into `BandReading.hrBatch`, which `store.dart:127` assigns to **hrHistory**. A sync overwrites the HR chart with SpO₂ percentages. No SpO₂ series, no interval setting, no `BloodOxygenSettingReq`. |
| F-102 | SpO₂ spot measurement | **Absent** | `OpenH59Rt.spo2 = 3` constant exists; no UI action, no measure wizard, no result storage. |
| F-103 | BP history + manual entry | **Absent** | `BpResult`/`parseBpMeasure` exist but are never called outside tests; no history request, no manual entry model. Vitals tile → `—`. |
| F-104 | BP spot + calibration | **Absent** | `OpenH59Rt.bloodPressure` constant only; no flow. |
| F-105 | HRV history + manual | **Stub** | `requestHrvHistory` (`protocol.dart:857`) has zero callers; `hrv_detail`/`hrv_manual` equivalents absent; UI shows raw `latestRriMs` explicitly labelled "not an HRV score" (`features.dart:445-450`). |
| F-106 | HRV spot measurement | **Absent** | No `manualModeHrv` equivalent or button. |
| F-107 | Temperature | **UI only** | Vitals selector shows `—` (`features.dart:344-354`); no parser, no `DegreeSwitchReq`, no manual entry. |
| F-108 | Stress ("pressure") | **Absent** | `requestStressHistory` has zero callers; there is no stress tile on Today despite FEATURE_PARITY §6 requiring one. |
| F-109 | Glucose + continuous glucose | **UI only** | 9th Vitals pill → `—`; no data model beyond the label. |
| F-110 | Body battery | **Absent** | No algorithm, table, or fields (`consume`, `charge`, confidence, etc.). Pill exists only in `features.dart:333`. |
| F-111 | One-key health check | **Absent** | No orchestration code. |
| F-112 | Health settings / intervals | **UI only** | `DeviceSettingsScreen` sliders mutate `_hrInterval` etc.; footnote: "Controls are local in this build" (`features.dart:1929-1933`). |
| F-113 | Wear / calibration | **UI only** | Dialog says "Nothing was changed" (`features.dart:1832-1840`). |
| F-114 | PPG raw + RRI blocks | **Partial** | `latestRriMs` from live frames is real; no PPG samples, no RRI block index, no advanced sensor screen. |
| F-115 | Menstruation cycle | **Absent** | No model, screen, or command. |

### G2 — ECG and diagnostics (P2)

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-201 | ECG guide + posture | **Absent** | `grep -i ecg lib/` → 0 matches. |
| F-202 | Waveform capture/display | **Absent** | No `HealthEcgRsp` framing, no recorder. |
| F-203 | QTC/RMSSD/SDNN/PNN20/QRS/ST | **Absent** | No metrics calculator. |
| F-204 | History/calendar/detail/share | **Absent** | No record model. |
| F-205 | 6-dimension risk analysis | **Absent** | No provider/unavailable/disclaimer logic. |
| F-206 | Failure states | **Absent** | None. |

`FEATURE_COVERAGE.md:31` is honest that ECG is "Not implemented"; `FEATURE_PARITY.md` still lists all six as in-scope P2.

### G3 — Activity, sport, GPS

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-301 | Manual workout logging | **Stub** | `AppStore.addDemoWorkout()` (`store.dart:260-264`) shows "Workout saved" and stores nothing. All four Track "Add data" rows call it (`screens.dart:556-591`). |
| F-302 | Band sport records | **Absent** | No `SportPlusHandle`/`ReadBandSportReq` equivalent, no record model. |
| F-303 | 176 coded sport types | **Real** | `kSportTypes` (176 entries) + `CupertinoPicker` in `features.dart:924-1032`. Genuine, but only a label catalog. |
| F-304 | Start/stop sport from phone | **UI only** | Timer from phone clock only; no `PhoneSportReq`, no HR/distance sampling, no persistence. |
| F-305 | GPS run tracking | **Absent** | SportScreen row: "Phone location tracking is not enabled in this build" (`features.dart:1087-1093`). No `geolocator`, no foreground service, no map. |
| F-306 | Band GPS + time sync | **Absent** | No `Action_GPSSupport` handling. |
| F-307 | Strava export | **Stub** | DataScreen row permanently "Not connected"; "Strava sign-in is not configured in this build" (`features.dart:2117-2131`). |
| F-308 | Google Fit / Health Connect | **Stub** | Same at `features.dart:2094-2108`. |
| F-309 | Reduce-fat / weight program | **Absent** | No model/screen/AI plan. |

### G4 — Notifications, calls, SMS

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-401 | Notification listener → band | **Partial (phone-only)** | Native listener real (`H59NotificationListenerService.kt:36-70`) but emits category + timestamp only, never text/package; `BandHaptics.impl = NoOpBandHapticBridge` (`BandHapticBridge.kt:21-33`) and the AAR-backed implementation is **commented out** (lines 49-78). No band push, no `message_push` table, no per-app UI. |
| F-402 | Incoming call alert on band | **Stub** | `CallMonitor.kt:17-40` emits "ringing/offhook" metadata and calls the no-op buzz; caller number/name deliberately never read. No ANCS bind. |
| F-403 | SMS alert + quick replies | **Partial** | `SmsReceiver.kt:8-18` detects PDUs without reading text and buzzes a no-op. `sendQuickReply` exists in the plugin (`NotificationPushPlugin.kt:110-125`) but has no UI and sends via SmsManager, not to the band. |
| F-404 | Quick SMS template management | **Absent** | No storage or screen. |
| F-405 | Call forwarding | **Absent** | No `CALL_PHONE` permission in manifest; no screen. |
| F-406 | Contacts sync | **Stub** | `ContactsSync.buildContact` (`device_features.dart:491-505`) is gated and never called in the app; no contacts plugin in `pubspec.yaml`, no picker. |
| F-407 | Per-app push switches | **Partial** | Native `CategoryPrefs` + `PushTypes` map package→category (`PackageTypeMapper`), but no Settings rows call `PushApi.setCategoryEnabled` (grep shows zero callers) and no `SetANCSReq` bitmask is sent. |
| F-408 | ANCS bind | **Absent** | No `BindAncsReq` equivalent. |
| F-409 | DND / quiet hours | **Partial** | `store.quietHours` local toggle; native listener suppresses buzz during Android DND. No `DndReq` written to band. |
| F-410 | Custom light/vibration patterns | **Absent** | No builder. |
| F-411 | HR alert local notification | **Absent** | No `flutter_local_notifications` dependency; no notification tap-through. |
| F-412 | Firebase/push messages | **Absent** | No FCM plugin or service. |
| F-413 | Background-running guide | **UI only** | Explainer row only (`features.dart:2684-2709`); no ignore-battery-optimizations intent. |

`main.dart:97-99` shows a toast "Band buzz: …" for every push event even though no buzz occurs — a user-visible false claim.

### G5 — Reminders / device configuration

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-501 | Band alarms | **UI only** | `AlarmsScreen` list is `_alarms` in widget state (`features.dart:1174-1212`); footnote admits local-only. Separate verified `setAlarm` builder is inert (§2). |
| F-502 | Sedentary reminder | **UI only** | Local switch/slider in `DeviceSettingsScreen`; builder not wired. |
| F-503 | Drink reminder | **UI only** | Same. |
| F-504 | AI reminders | **Absent** | None. |
| F-505 | Band display settings | **UI only** | Brightness/24 h mutate local fields; no clock style, orientation, screen-on time, palm-screen. |
| F-506 | Battery saving | **UI only** | Local `_batterySaver`. |
| F-507 | Touch/gesture config | **UI only** | Picker offers 5 invented labels (`features.dart:1653-1655`) that do not match the vendor `TouchApp` table (`device_features.dart:122-136`); nothing written. |
| F-508 | Units & language | **UI only** | 24 h switch local; no °C/°F or device language. |
| F-509 | Water/sleep/mindfulness logging | **Stub** | All three call `addDemoWorkout` toast (`screens.dart:565-591`). |

### G6 — Maintenance, OTA, files

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-601 | Firmware OTA | **Stub** | `OtaManager` + `MethodChannelDfuPlatform` are a Dart scaffold; default is `StubDfuPlatform` which fails at step 1 (`device_features.dart:622-655`). No native DFU plugin registered in `MainActivity.kt` / manifest; firmware path is a text field. |
| F-602 | Watchface marketplace | **Stub** | `WatchfaceManager` has 0x75/bc 0x3A builders; default `StubWatchfacePlatform` reports "not yet connected" (`device_features.dart:932-949`); no catalog, preview, pricing or installer. |
| F-603 | Custom (DIY) watchface | **Absent** | None. |
| F-604 | Themes/wallpapers/avatars | **Absent** | None. |
| F-605 | Resource update | **Absent** | None. |
| F-606 | Power controls | **UI only / stub** | Reboot/close-BT/reset builders exist but `_send` has no callback in `main.dart:148`, so every action reports "not wired"; `powerOff()` throws `UnsupportedError` (`device_features.dart:396`). |
| F-607 | Unbind / forget | **Absent** | No screen or command. |
| F-608 | Diagnostics log | **Absent** | None. |
| F-609 | Feedback | **Absent** | None. |

### G7 — Media, camera, audio

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-701 | Camera remote | **Stub** | `enterCamera()`/`cameraShutter()` builders (`device_features.dart:226-239`) but no camera permission in manifest, no camera plugin, no band-notify listener, and `onCommand` never wired. |
| F-702 | Music control | **Stub** | `music*` builders only; no media-session plugin, no band→phone command listener. |
| F-703 | Jieli/Realtek BLE audio + lyrics | **Absent** | No AAR bridge at all. |
| F-704 | Upload music/album/ebook | **Absent** | None. |
| F-705 | Recording list/play/delete | **Absent** | None. |
| F-706 | Wi-Fi recording import | **Absent** | No `NEARBY_WIFI_DEVICES` permission, no Wi-Fi plugin. |
| F-707 | Meeting transcription | **Absent** | No `RECORD_AUDIO` permission, no speech API, no quota model. |

### G8 — Social, companion, content

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-801 | Friends | **Absent** | No HTTP client for social endpoints (`http` dependency exists but is used only by `ai.dart`). |
| F-802 | Lover/couple | **Absent** | None. |
| F-803 | Praise/likes | **Absent** | None. |
| F-804 | QR pairing/sharing | **Absent** | No QR plugin. |
| F-805 | Horoscope | **Absent** | None. |
| F-806 | AI health analysis | **Partial** | Real Gemini HTTP client (`ai.dart:236+`) and report history (`data_features.dart:631+`) exist, but it is a generic wellbeing summary, not the vendor's score/language/date-range `ai_analyze_entity` model. No API key configured. Opt-in is bypassed by `InsightsScreen._openAiReport` which calls `_ai.config.enable()` unconditionally (`screens.dart:308`). |
| F-807 | In-app chat | **Absent** | None. |
| F-808 | Account / app lock | **UI only** | Hardcoded "Krish" name; no login, no `local_auth`, no profile/goals sync. |
| F-809 | Home card ordering | **UI only** | Today "Favorites → Edit" text has no `onTap` (`screens.dart:106-108`). |

### G9 — Prayer / Quran / Islamic

| ID | Feature | Status | Evidence / gap |
|---|---|---|---|
| F-901 | Prayer times + calculation | **Absent** | No prayer algorithm; `quran.json` asset is not bundled. |
| F-902 | Prayer counting on band | **Absent** | No `MuslimReq` equivalent. |
| F-903 | Worship-time reminders | **Absent** | None. |
| F-904 | Qibla direction | **Absent** | No compass plugin. |
| F-905 | Quran reader | **Absent** | None. |
| F-906 | 99 Names | **Absent** | None. |
| F-907 | Tasbeeh counter | **Absent** | None. |

---

## 2. The central structural problem: good code, dead ends

The repository contains three layers that are individually reasonable but **do not form a
pipeline**:

1. **`protocol.dart` / `device_features.dart`** — pure builders and parsers (well tested).
2. **`ble.dart`** — a real BLE transport, but it only wires battery, live HR, and two bc
   parsers; steps/HR-history/capability parsers are never called; SpO₂ is mis-routed; sleep
   is discarded.
3. **`store.dart` / the screens** — a `Vitals` model with 12 fields and screens that render
   `—` for everything else.

Concretely:

- `main.dart:148` constructs `DeviceControlScreen(store: widget.store)` with **no**
  `onCommand`, `onOta`, `onWatchface`, `otaManager` or `watchfaceManager`. Therefore every
  device-control row ends in `store.showMessage('… is not wired to a band in this build')`
  (`device_features.dart:1219-1227`). The verified alarm/find/reboot/brightness/touch
  builders exist but are unreachable.
- `BleBandSource` has no generic `write(Uint8List)` method on `BandSource`, so the Dart
  command builders have no path to the radio. This single missing seam blocks F-003,
  F-004, F-014, F-016, F-017, F-501–F-508, F-606, F-701, F-702.
- `store.sync()` reports success purely on the absence of an exception; `ble.dart:245-255`
  does not wait for or ingest any history response. "Synced just now" is therefore a
  success message for a data path that delivered nothing.
- `screens.dart:603-606` renders a hard-coded "Evening walk · Yesterday · 34 min · 3.1 km"
  as a "Recent entry"; `screens.dart:1111` invents `[78, 80, 79, 82]` as the battery detail
  chart. Both violate FEATURE_PARITY §8 acceptance rule 1 ("No invented data").
- `features.dart:1482-1484` claims a locate signal was sent; none was.
- `main.dart:98` labels push metadata as "Band buzz"; the bridge is a no-op.

---

## 3. Documentation claims that the code does not support

| # | Document / claim | Reality |
|---|---|---|
| 1 | `FEATURE_COVERAGE.md:9` "BLE scan / connect / bind / MTU … Implemented" | Scan/connect/MTU real; **bind, MAC persistence, auto-reconnect and unbind do not exist**. |
| 2 | `FEATURE_COVERAGE.md:11` "HR history, stress, HRV — Parsers + AI summary … Implemented, 25 tests pass" | The parsers are exercised **only in tests**; `requestStressHistory`/`requestHrvHistory` have zero callers in `lib/`. The AI summary builder consumes live `hrHistory` only, not stress/HRV series. |
| 3 | `FEATURE_COVERAGE.md:12` "Steps / calories / distance (15-min) — Parser + UI Implemented" | `parseStepsResponse`/`toDayRecords` have zero callers in `lib/`; calories are never parsed. UI values are demo or cached. |
| 4 | `FEATURE_COVERAGE.md:13` "Sleep (staged) — Parser + screen Implemented" | `ble.dart:293-296` parses then discards sleep nights; naps are an explicit "not connected" dialog. |
| 5 | `FEATURE_COVERAGE.md:14` "SpO₂ hourly min/max Implemented" | Values are injected into the **HR history** list (`ble.dart:289-291`); no SpO₂ series is stored anywhere. |
| 6 | `FEATURE_COVERAGE.md:15` "On-demand HR / SpO₂ / BP / stress … Implemented" | Only live HR exists. There is no measure action for SpO₂/BP/stress; `VitalsDetailScreen` hardcodes `—` for 7 of 9 metrics. |
| 7 | `FEATURE_COVERAGE.md:18` "Alarms (set/edit/delete/repeat) Implemented" | In-memory widget state, lost on restart, never sent to band. The code's own footnote says so. |
| 8 | `FEATURE_COVERAGE.md:19` "Find band / haptics Implemented" | Phone haptic only; UI falsely claims a band signal was sent. |
| 9 | `FEATURE_COVERAGE.md:20` "Notification / call / SMS → haptics … Native Kotlin bridge … Implemented" | `BandHaptics.impl` is `NoOpBandHapticBridge`; the real AAR implementation is commented-out pseudocode. **Nothing ever buzzes.** |
| 10 | `FEATURE_COVERAGE.md:21` "Device settings … Implemented" | Code footnote: "Controls are local in this build." |
| 11 | `FEATURE_COVERAGE.md:25` "Contacts / quick SMS … Implemented (record layout inferred)" | Builder exists behind privacy gates but no contacts plugin, picker, send UI, or caller. |
| 12 | `FEATURE_COVERAGE.md:26` "Music / camera control Implemented (payload inferred)" | Builders only; unreachable from the app (no `onCommand`). |
| 13 | `FEATURE_COVERAGE.md:28` "AI health report … Implemented; needs valid API key" | HTTP client real, but no key is configured and `InsightsScreen` bypasses the opt-in gate. |
| 14 | `FEATURE_COVERAGE.md:35-41` Verification block | True commands, but the 40 tests never exercise BLE, native bridges, or any screen (`widget_test.dart` asserts `1+1==2`). It is not evidence of parity. |
| 15 | `FEATURE_COVERAGE.md:32` "Meetings / prayer / Quran / social — not implemented (low-priority novelty)" | Directly contradicts `FEATURE_PARITY.md:3-8,344-345`: the novelty decision is "no longer in force" and "P3 items … are not cancelled". The coverage doc quietly reverted a superseded policy. |
| 16 | `FEATURE_PARITY.md:339` P0 definition of done | 3 of 9 criteria pass. No milestone M0–M8 exit criteria are met. |
| 17 | `FEATURE_PARITY.md:440-454` §8 acceptance checklist | Rule 1 (no invented data) violated twice; rule 2 (capability gating) not implemented; rule 3 (resume from cursor) not implemented; rule 4 (permission rationale/denial) only partly; rule 6 (ECG disclaimers) vacuous since ECG absent; rule 7 (hardware walkthrough) not done. |
| 18 | `FEATURES_BUILT.md:12` "All 10 screens … implemented" | Screens exist, but `FEATURES_BUILT.md:128-134` itself admits navigation was left to the parent. Only 12 feature keys are routed in `main.dart:117-151`; no ECG/prayer/social/sport-record screens exist to route. |
| 19 | `DEVICE_FEATURES.md:26-53` confidence ledger | Honest (VERIFIED/INFERRED/STUB). The problem is not the ledger — it is that even VERIFIED builders are never executed by the running app. |
| 20 | `DATA_FEATURES.md` / `DATA_FEATURES.md:150-153` | Honest about scope; but "AI summary pipeline" does not include any of the 102 parity features end-to-end (it summarises cached steps/HR/sleep only). |

---

## 4. Top 20 gaps — concrete build order

Estimates are person-days (pd) for one engineer already familiar with this codebase,
**excluding** protocol RE time, AAR licensing review, and hardware-in-the-loop cycles.
"Extend" names the existing file to modify first.

| # | Gap (feature IDs) | Extend | Work | Effort | Depends on |
|---|---|---|---|---|---|
| 1 | Dead data path: wire steps + HR history + sleep + SpO₂ parsers into the store (F-007, F-011–F-013, F-101) | `lib/ble.dart` `sync()`/`_onFrame`/`_onBc`; `lib/store.dart` | Add response packet accumulation with 0xFF terminators, call `parseStepsResponse`/`toDayRecords`, `parseHrHistoryResponse`, `parseSleepBlobResponse`→`toSleepSession`, emit typed `BandReading` fields; await responses before declaring sync complete | 4–6 pd | none |
| 2 | Fix SpO₂→`hrBatch` corruption and discarded sleep nights (F-101, F-013) | `lib/ble.dart:283-297` | Add `spo2Hours`/`sleepNights` to `BandReading`; remove `hrBatch` misuse; add regression test | 0.5–1 pd | #1 |
| 3 | Generic `BandSource.write(Uint8List)` + pass `onCommand` from `main.dart` (F-004, F-014, F-016, F-017, F-501–F-508, F-606, F-701, F-702) | `lib/ble.dart`, `lib/main.dart:117-155` | Expose write on abstract source; inject into `DeviceControlScreen` and `DeviceSettingsScreen`; surface real success/failure from ack | 2–3 pd | none |
| 4 | Capability negotiation on connect + gating (F-003) | `lib/ble.dart:_connect`, `lib/store.dart`, `lib/protocol.dart:463` | Send `readCapabilities()`, parse response into `AppStore.capabilities`, hide/disable unsupported rows with explanation | 2–3 pd | #3 |
| 5 | Bind / MAC persistence / auto-reconnect / unbind (F-002, F-607) | `lib/ble.dart`, `lib/persistence.dart:195-204`, `lib/store.dart` | Remember device ID, reconnect on launch, explicit unbind command + confirmation, negotiate bond | 3–4 pd | #3 |
| 6 | HR alerts: thresholds, boundary checks, local notification tap-through (F-017, F-411) | `lib/store.dart`, `lib/features.dart:1702-1709`, `pubspec.yaml` | Add `flutter_local_notifications`, persist low/high, check live HR, deep-link to HR detail | 3–4 pd | #1, #3 |
| 7 | Real manual logging for workout/water/sleep/mindfulness (F-301, F-503, F-509) | `lib/store.dart:260-264`, `lib/models.dart`, `lib/persistence.dart`, `lib/screens.dart:542-680` | Replace toast with typed entries + timestamps, persist, render real "Recent entries", delete hard-coded "Evening walk" and detail-chart fake values | 3–4 pd | none |
| 8 | Spot measurements for SpO₂ / BP / HRV / stress (F-102, F-104, F-106, F-108) | `lib/ble.dart`, `lib/protocol.dart:56-65`, `lib/features.dart:309-477` | Generic `measure(rtype, n)` with median/BP summarisation, guide + result UI, store fields | 4–6 pd | #3, #1 |
| 9 | Stress + HRV history and manual entry (F-105, F-108) | `lib/ble.dart:sync`, `lib/store.dart`, `lib/features.dart`, `lib/models.dart` | Call existing `requestStressHistory`/`requestHrvHistory`, map `SlotSample` to series, charts, manual values | 3–4 pd | #1 |
| 10 | Band push bridge: make haptics actually reach the band (F-401–F-403) | `android/.../push/BandHapticBridge.kt:20-33`, `lib/push.dart`, `lib/main.dart:96-99` | Implement `QrBandHapticBridge` over AAR `MessPushUtil`/`SetANCSReq` (keep constant-payload invariant), route events to BLE push; obtain legal approval for AAR | 4–6 pd | AAR licence |
| 11 | Per-app toggles + ANCS bind/read (F-407, F-408) | `lib/features.dart` (new screen), `lib/push.dart`, `lib/device_features.dart:50` | Call `PushApi.setCategoryEnabled` from UI, build 0x60 bind/read frames, persist rules | 3–4 pd | #10 |
| 12 | Two-way band alarms (F-501) | `lib/features.dart:1165-1272`, `lib/device_features.dart:277-296` | Merge local editor with `setAlarm`/`clearAlarm`/read-back; persist slots; remove "local only" footnote | 2–3 pd | #3 |
| 13 | Reminders, display and touch commands wired (F-502, F-503, F-505–F-508) | `lib/features.dart:1626-1934`, `lib/device_features.dart:299-387` | Bind each local control to its builder; read current values on entry; correct touch-action labels to `TouchApp` table | 3–4 pd | #3, #4 |
| 14 | Auto-sync scheduler + incremental cursors (F-008) | `lib/persistence.dart`, `lib/store.dart`, new native WorkManager shim | Per-metric cursor table, background sync on reconnect/timer, "Synced x ago" derived from real last-sync | 5–8 pd | #1 |
| 15 | Temperature, glucose, UV, body-battery models + parsers + charts (F-107, F-109, F-110, F-114) | `lib/models.dart`, `lib/protocol.dart`, `lib/features.dart:326-477` | Extend `Vitals`, decode bc/command frames or document unsupported, reimplement body-battery algorithm with provenance labels | 6–10 pd | #1 |
| 16 | GPS run tracking with map + history (F-305, F-306) | `lib/features.dart:924-1135`, `pubspec.yaml`, `android` foreground service | `geolocator` + foreground service, polyline persistence, distance/calorie computation, A-GPS injection | 6–10 pd | #7 |
| 17 | OTA native DFU plugin + file picker (F-601) | `android/.../MainActivity.kt`, `lib/device_features.dart:657-746`, `lib/main.dart:148` | Register DFU MethodChannel over `DfuHandle`, 7-step mapping, progress EventChannel, resume + ≥30 % guard, real file picker | 8–12 pd | AAR licence |
| 18 | Watchface/theme transfer MChannel (F-602–F-605) | `android` plugin, `lib/device_features.dart:925-1016` | Register `WatchfacePlatform`, catalog fetch, `FileHandle` transfer with progress, apply/delete | 8–12 pd | #17 |
| 19 | Health Connect / Strava integrations (F-307, F-308) | `lib/features.dart:2094-2131`, new native plugins | Health Connect Kotlin API + Dart facade, Strava OAuth via `flutter_web_auth_2`, TCX generation + retry queue | 8–12 pd | credentials |
| 20 | ECG acquisition + waveform + honest risk states (F-201–F-206) | new `lib/ecg.dart`, `android` MChannel, `lib/features.dart` | Recover `HealthEcgRsp` framing, capture waveform, compute QTC/RMSSD/SDNN, `estimated/unavailable` provider modes + disclaimers; **no diagnostic claims** | 10–15 pd + RE | opcode RE, regulatory review |

Deliberately **not** in the top 20: F-703–F-707 (vendor codecs/Wi-Fi/transcription), all
G8 social features except AI, and all G9 prayer/Quran features. They are larger, cloud- or
asset-dependent, and should not start before P0/P1 data integrity is fixed. They remain
in scope per `FEATURE_PARITY.md` §4 and must be scheduled before any claim of parity.

---

## 5. Score rationale (2.5/10)

- **+ Transport and protocol quality:** verified NUS/SPP framing, checksums, staged sleep
  parser, 176-sport catalog, strict export/import, honest "—" rendering in several screens.
  This is the strongest part of the repo and is worth roughly a point.
- **+ Honesty scaffolding:** confidence ledger in `device_features.dart`, explicit "not
  connected"/"not available in this build" copy, privacy gates on text/contacts, disclaimers.
- **− No end-to-end metric pipeline:** the flagship features (steps, sleep, SpO₂ history,
  HR history) either never reach the store or are actively corrupted.
- **− Every device-control builder is unreachable from the app:** ~25 verified/inferred
  commands are dead code.
- **− Native push is a no-op with a misleading UI toast.**
- **− 0 of 102 features in G2, G7, G9; 52 absent overall.**
- **− Docs overstate coverage in at least 13 places (§3) and quietly reverted the P3 policy.**
- **− Test suite gives false assurance:** 40/40 green with no integration coverage; no
  hardware run despite the parity definition requiring one.

To reach 5/10 the team must complete items 1–10 above (P0 + core P1). To claim 10/10 it
must ship and hardware-verify all M0–M8 milestones, including the 52 absent features.
