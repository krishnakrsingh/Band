# H59 — QA / TEST PLAN

Status: **draft for execution** · Owner: QA · Last verified: 2026-11-23
Scope: H59 Flutter companion app (`C:\Users\krish\Downloads\band`). This plan
covers verification only — it does not propose changes to application source.

---

## 1. Purpose and quality gates

The H59 band has no display; the phone is the only interface. Quality therefore
 hinges on three things: (1) never showing invented data, (2) BLE/sync working
 reliably on real hardware, and (3) privacy promises (on-device notification
 handling, AI opt-in) being observable in the UI. Product principles are in
 `docs/PRODUCT.md` §1; the feature-to-file map is in `docs/FEATURE_COVERAGE.md`.

Release sign-off requires **all** of the following:

1. `flutter analyze` → no *new* issues (see known-baseline note in §3.3).
2. `flutter test` → 40/40 passing (current baseline, §4).
3. §6 manual scripts executed on the emulator **and** §7 hardware matrix on the
   physical Galaxy S25 with a worn band.
4. §8 BLE cases executed; §9–§12 flows verified.
5. §13 sign-off checklist signed with no open P0/P1 defects.

---

## 2. Test pyramid

```
   ┌───────────────────────────────────────────────────────────────┐
   │ HARDWARE / DEVICE (manual, physical band)              §7, §8 │
   │ scan · connect · live HR · haptics · sync · BT off · disconnect│
   └───────────────────────────────────────────────────────────────┘
      ┌─────────────────────────────────────────────────────────┐
      │ INTEGRATION (app shell + BLE + persistence)      §6, §10 │
      │ onboarding → tabs → detail screens → restart (manual)    │
      └─────────────────────────────────────────────────────────┘
         ┌──────────────────────────────────────────────────┐
         │ WIDGET — smoke test only (GAP)              §14   │
         │ render 5 tabs, tap targets, theme, navigation     │
         └──────────────────────────────────────────────────┘
            ┌───────────────────────────────────────────┐
            │ UNIT — 40 automated tests (healthy)  §4   │
            │ protocol codecs/parsers, AI summary,      │
            │ export/import, AiReportStore, 1 smoke     │
            └───────────────────────────────────────────┘
```

| Layer | Automated today? | Tool | Where |
|---|---|---|---|
| Unit | Yes — 40 tests | `flutter test` (`flutter_test`) | `test/protocol_test.dart`, `test/data_features_test.dart` |
| Widget | No — smoke only | `flutter_test` + `testWidgets` | `test/widget_test.dart` (1 trivial test) |
| Integration | No automated suite (`integration_test` not in `pubspec.yaml`) | Manual on emulator/device | §6, §10 |
| Hardware / BLE | No automated suite | Manual `adb` + physical band | §7, §8 |

**Consequence:** the protocol/parser core is well covered, but every layer that
touches Flutter widgets, platform channels, BLE transport or real hardware is
currently unverified by automation. Treat §6–§12 as release-blocking manual work.

---

## 3. Environment and commands

### 3.1 Toolchain (verified 2026-11-23)

| Item | Value |
|---|---|
| Flutter | 3.35.7 stable, framework `adc9010625`, Dart 3.9.2 |
| Flutter install | `C:\src\flutter\bin` (not on PATH by default in this shell) |
| adb | `C:\Users\krish\AppData\Local\Android\Sdk\platform-tools\adb.exe` |
| Emulator | `sdk gphone64 x86 64`, `emulator-5554`, Android 17 (API 37) |
| Physical target | Samsung SM-S931B (Galaxy S25), Android 17 — **not connected at time of writing** |
| Other `flutter devices` | Windows (desktop), Chrome 157, Edge 157 — UI-only, no BLE |
| Debug APK | `build\app\outputs\flutter-apk\app-debug.apk` (from prior build) |

`adb devices -l` output at verification time:

```
List of devices attached
emulator-5554          device product:sdk_gphone64_x86_64 model:sdk_gphone64_x86_64 device:emu64xa transport_id:9
```

> **Hardware gate is currently blocked:** no physical device is attached. Only
> the emulator is available, and it cannot exercise BLE/haptics. A physical
> Galaxy S25 + worn band must be attached before §7/§8 can be signed off.

### 3.2 Exact commands (PowerShell)

```powershell
# Put Flutter on PATH for the session
$env:Path = 'C:\src\flutter\bin;' + $env:Path

# Static analysis / unit tests (run from C:\Users\krish\Downloads\band)
flutter analyze
flutter test
flutter test test/protocol_test.dart
flutter test test/data_features_test.dart
flutter test test/widget_test.dart
flutter test --coverage                      # optional coverage report

# Devices
adb devices -l
flutter devices

# Build & deploy
flutter build apk --debug
adb install -r build\app\outputs\flutter-apk\app-debug.apk
adb uninstall com.h59.h59                     # clean-install / fresh-onboarding test
adb shell am force-stop com.h59.h59           # background/resume test
adb shell am start -n com.h59.h59/.MainActivity

# Observability
adb logcat -s flutter                         # debugPrint / FBP BLE logs from ble.dart
adb logcat -s FlutterActivity                 # activity lifecycle
flutter run -d emulator-5554                  # hot-reload UI iteration
flutter run -d <S25-serial>                   # physical hardware pass

# Appearance / dark mode (emulator)
adb shell cmd uimode night yes
adb shell cmd uimode night no
adb shell settings put system font_scale 1.3  # large-text / accessibility pass

# Bluetooth state (emulator / device with shell permission)
adb shell svc bluetooth disable
adb shell svc bluetooth enable
```

### 3.3 Known baseline / environmental caveats

- `flutter analyze` previously reported one pre-existing warning:
  `unused_field - lib/ble.dart` (`_sppTx`). Do not fail the build on this
  baseline; do fail on any new issue.
- A clean debug build on this machine may fail inside cached
  `permission_handler_android-14.1.1` because its `build.gradle.kts` requests
  `compileSdk = 37` while only platform 36 is installed (documented in
  `docs/PUSH_IMPLEMENTATION.md`). Install SDK platform 37 before sign-off; do
  **not** apply the temporary cached-dependency patch used previously.
- Gemini key currently returns `API_KEY_INVALID`; graceful degradation is
  expected behaviour to verify, not a defect (§10 / `docs/AI_INTEGRATION.md`).
- `PRODUCT.md` §5 still describes an older state ("BLE not ported"). The code
  now has a real `lib/ble.dart` transport; execute this plan against current code.

---

## 4. Exact existing test inventory (40/40 passing)

Verified with `flutter test` on 2026-11-23: **All tests passed! (40)**.
Distribution: `protocol_test.dart` = 24, `data_features_test.dart` = 15,
`widget_test.dart` = 1.

### 4.1 `test/widget_test.dart` — 1 test

| Test | What it covers |
|---|---|
| `smoke` | `expect(1 + 1, 2)`. Confirms the test harness runs. **Covers no app code** — no widget is pumped, no screen rendered. |

### 4.2 `test/protocol_test.dart` — 24 tests (pure Dart, no Flutter widgets)

| Group | Test | What it covers |
|---|---|---|
| CRC and checksum | `checksum is sum of first 15 bytes & 0xFF` | `openH59Checksum` vector behaviour. |
| CRC and checksum | `crc16Modbus matches Python crc16_modbus vectors` | `crc16Modbus` init `0xFFFF`, poly `0xA001` (empty, `0xFF`, `0x00`, `0xFF 0x01`). |
| CRC and checksum | `BCD helpers` | `byteToBcd`/`bcdToDec` round-trip (26, 5). |
| CRC and checksum | `uint32Le` | Little-endian encoding (`0`, `0x01020304`). |
| NUS frames | `exact command bytes from band.py / docs` | Byte-exact frames for start/stop HR, battery, set-time, HR history, stress, HRV, steps, sleep. |
| NUS frames | `set hr logging and measure start/stop` | `cmdHrLogH59` `[2,1,5]`/`[2,2,5]` and on-demand BP start frame. |
| NUS frames | `FrameDecoder reassembles split notifications` | `H59FrameDecoder` joins a frame delivered in 3 chunks. |
| bc / SPP frames | `bcFrame exact bytes` | `bcFrame` magic/type/len/CRC for SpO₂, sleep, init. |
| bc / SPP frames | `bcLoginBody uses UTF-16 with FF FE BOM` | Login body bytes and 2-frame handshake. |
| bc / SPP frames | `BcFrameDecoder handles fragmentation and leading garbage` | `BcFrameDecoder` resync past junk, join fragments, `crcOk == true`. |
| setup and realtime parsers | `capability bitmap from set_time response` | `parseCapabilities` flags: temp, SpO₂, BP, stress, HRV, sleep. |
| setup and realtime parsers | `battery response` | `parseBattery` level 78, charging true. |
| setup and realtime parsers | `realtime HR / SpO₂ / stress and BP frames` | `parseRealtimeSample` accepted HR, BP struct, error flag. |
| setup and realtime parsers | `median matches Python statistics.median + int()` | `medianInt`, `summarizeScalarMeasure`, `summarizeBpMeasure`. |
| history parsers | `HR history 5-minute curve (cmd 21)` | `parseHrHistory` header/sub-frames, 5-min spacing, `0xFF` empty. |
| history parsers | `stress/HRV slots from APPUNTI-TECNICI.md` | `parseSlotHistory` slot math, 30-min interval, 21:30 mapping. |
| history parsers | `steps 15-minute record (cmd 67)` | `parseStepsHistory` BCD date, cal/steps/distance, invalid record skip. |
| history parsers | `raw sleep history from cmd 13` | `parseSleepHistory` day header + segment bytes. |
| bc history parsers | `hourly SpO₂ min/max from APPUNTI-TECNICI.md` | `parseSpo2History` 24 pairs, min/max, hour/time mapping. |
| bc history parsers | `staged sleep blob (light 352, deep 90, REM 63, awake 2, 00:41)` | `parseSleepBlob` multi-night totals and start time. |
| models.dart conversions | `toDayRecords aggregates 15-minute samples` | Daily step/distance aggregation. |
| models.dart conversions | `toSleepSession maps stages` | `SleepDetail` → `SleepSession` stage mapping. |
| buildAiSummary | `6-month summary with 7-day detail and older recap` | Prompt header, period line, averages, CSV columns/rows, notes, footer. |
| buildAiSummary | `robust 5th/95th percentile with >=12 samples` | Single glitch (40 bpm) excluded from daily minimum. |

### 4.3 `test/data_features_test.dart` — 15 tests

| Group | Test | What it covers |
|---|---|---|
| HealthExporter | `JSON carries schema, marker and UTC timestamps` | `schemaVersion`, `kind`, ISO-8601 `Z` stamps for days/sleep. |
| HealthExporter | `byte exports are UTF-8 encodings of the string exports` | `exportJsonBytes` / `exportCsvBytes`. |
| HealthExporter | `CSV has steps, HR and sleep sections with UTC day/sleep stamps` | CSV header, `steps`/`hr`/`sleep` rows. |
| HealthExporter | `buildExportFilename is stamped and sanitised` | `h59-health-<UTC>-<ext>.json/csv`. |
| HealthImporter JSON roundtrip | `rebuilds every field without warnings` | Full Vitals round-trip incl. days/sleep/timestamps. |
| HealthImporter JSON roundtrip | `accepts bytes from exportJsonBytes` | `importBytes` path. |
| HealthImporter strict validation | `malformed JSON and wrong version fail` | Bad JSON, wrong schemaVersion/kind/days type → `ImportFailure`. |
| HealthImporter strict validation | `bad individual records are skipped and warned, never fabricated` | Negative steps and non-int HR skipped with warnings. |
| HealthImporter strict validation | `inconsistent sleep stages are skipped` | Implausible deepMinutes → warning, night dropped. |
| AiSummaryBuilder | `blocked until the user opts in` | `enabled:false` → `AiPromptBlocked`; `buildPrompt` throws. |
| AiSummaryBuilder | `builds a 7-day-detail + older-rollup Gemini prompt` | 9 days → 7 recent + 2 older, CSV sections, "not reported" note. |
| AiSummaryBuilder | `the prompt is non-empty and safe to hand to GeminiHealthAi` | Wrapping via `buildHealthPrompt` delimiters. |
| AiReportStore | `latest, history and memory-backed restart survival` | Save/order/latest/clear across simulated restart. |
| AiReportStore | `corrupt blobs and storage failures degrade gracefully` | Malformed JSON → empty history, no crash. |
| AiReportStore | `SharedPreferences backing survives a second store instance` | Real `SharedPreferences` backing across new store instance. |

**Coverage blind spot:** none of these 40 tests execute a Flutter widget, a
platform channel, `BleBandSource`, `AppStore`, `AppPersistence`, `ai.dart`'s HTTP
client, `device_features.dart`, or `push.dart`. See §14.

---

## 5. Manual test conventions

- **IDs:** `TC-ONB` onboarding, `TC-TOD` Today, `TC-INS` Insights, `TC-TRK`
  Track, `TC-BND` Band, `TC-SET` Settings, `TC-DTL` detail/feature screens,
  `TC-BLE` BLE, `TC-PUSH` notifications, `TC-AI`, `TC-PERS`, `TC-UI`, `TC-A11Y`.
- **Demo data rule:** with no band connected the app must show muted dashes /
  "showing saved data", never fabricated numbers (`PRODUCT.md` §1). Any invented
  value is a **P0**.
- Record screenshot per screen (both themes) into the QA evidence folder.
- Capture `adb logcat -s flutter` when a case fails.

---

## 6. Manual test cases — app flows, 5 tabs and every feature screen

### 6.0 Onboarding (first launch)

| ID | Steps | Expected result |
|---|---|---|
| TC-ONB-01 | Fresh install (`adb uninstall com.h59.h59` then install/launch). | 4-page onboarding: *Meet your H59 → A few permissions → Find your band → You're ready*. Progress dots advance; button reads `Continue`, then `Get started`. |
| TC-ONB-02 | Tap `Skip` on page 1. | Onboarding dismissed, Today tab shown, `onboarded=true` persisted. |
| TC-ONB-03 | Page 2 text check. | States Bluetooth is needed and notification access is **optional**; states "Notification text never leaves this phone." No permission dialog is forced by this page. |
| TC-ONB-04 | Page 3 with band nearby/off. | Spinner "Scanning for H59…" appears; does not hang indefinitely (BLE scan has 15 s timeout + 16 s fallback in `ble.dart`). |
| TC-ONB-05 | Advance to page 4, tap `Get started`. | App shell with 5 tabs appears; Today is index 0. |
| TC-ONB-06 | Settings → Privacy → Replay setup (route `permissions`). | `OnboardingPermissionsScreen` opens; continue pops back to Settings. |

### 6.1 Tab 1 — Today (`TodayScreen`)

| ID | Steps | Expected result |
|---|---|---|
| TC-TOD-01 | Open app on Today. | Title "Today"; four tinted tiles labelled **Heart rate, Steps, Sleep, Battery**; mini sparklines; Highlights headline + 7-day step bar chart with goal line; last-sync timestamp. |
| TC-TOD-02 | With no readings / after fresh install. | Tiles show muted dash — no invented values. Timestamp reads never/unknown, not a fake time. |
| TC-TOD-03 | Tap `Connect`. | Button → `Connecting…` then `Connected`; status stream from `BleBandSource` drives the label; live HR tile updates. |
| TC-TOD-04 | Tap `Sync`. | Button → `Syncing…`; on completion cards/charts refresh and "Synced x min ago" appears. |
| TC-TOD-05 | Force sync failure (BT off mid-sync, §8). | Toast "Sync failed — showing saved data"; previously cached cards remain visible. |
| TC-TOD-06 | Quick actions: `Insights`, `Reminders`, `Focus`, `Workout`. | Insights → tab index 1. Reminders → Settings tab (index 4). Focus → `CupertinoAlertDialog` with Cancel/Start; Start shows "Focus session started" toast. Workout → adds demo workout and Recent entry appears. |
| TC-TOD-07 | Tap each metric tile. | `DetailScreen(metric: …)` pushed with large value + unit, full-width chart, source/last-sync/record count. |

### 6.2 Tab 2 — Insights (`InsightsScreen`)

| ID | Steps | Expected result |
|---|---|---|
| TC-INS-01 | Open Insights. | Title "Insights"; metric segmented control with 4 metrics (Heart rate / Steps / Sleep / SpO₂); range control Day / Week / Month. |
| TC-INS-02 | Cycle all 4 metrics × 3 ranges (12 combinations). | Chart with gradient fill updates each time; Average / Highest / Lowest / Total block and contextual insight card update; no stale values; no crash on empty metric. |
| TC-INS-03 | Open with no synced data. | Empty/muted state, no fabricated trend line or statistics. |
| TC-INS-04 | Open `AI insights` route (`ai`). | `AiInsightsScreen` opens (see TC-DTL-10). |

### 6.3 Tab 3 — Track (`TrackScreen`)

| ID | Steps | Expected result |
|---|---|---|
| TC-TRK-01 | Open Track. | Title "Track"; "Add data" actions for **Workout / Sleep / Water / Mindfulness**; Recent entries list. |
| TC-TRK-02 | Add each of the 4 entry types. | Entry appears in Recent entries with its value and correct timestamp; no duplicate on single tap. |
| TC-TRK-03 | Feature tiles: Sleep, Sport, Rings, Alarms, Vitals, Find, Data. | Each calls the matching route (`sleep`, `sport`, `rings`, `alarms`, `vitals`, `find`, `data`); verify each screen in §6.5. |
| TC-TRK-04 | Scroll to bottom of Recent entries with 20+ entries. | List scrolls smoothly, no clipping under the floating tab bar. |

### 6.4 Tab 4 — Band (`BandScreen`)

| ID | Steps | Expected result |
|---|---|---|
| TC-BND-01 | Open Band. | Title "Band"; status card with device name, connection pip and battery ring; primary Connect/Disconnect action; device info (firmware, connection, charge); capability list (live HR, silent haptics, on-device privacy). |
| TC-BND-02 | Connect with band on. | Pip turns connected, battery/firmware populate from real frames (cmd 3 / set-time response). |
| TC-BND-03 | Tap `Find band` route (`find`) while connected. | `FindBandScreen` opens; tapping "Find band" buzzes the physical band. |
| TC-BND-04 | Disconnect. | State returns idle; label flips to Connect; app does not crash; cached readings remain. |

### 6.5 Tab 5 — Settings (`SettingsScreen`)

| ID | Steps | Expected result |
|---|---|---|
| TC-SET-01 | Open Settings. | Title "Settings"; profile header; sections Band, Notifications, Appearance, Privacy, About. |
| TC-SET-02 | Band section: daily step-goal slider; auto sync, HR alerts, haptics switches. | Slider clamps 1000–30000 and updates Highlights goal line; each switch persists (§10). |
| TC-SET-03 | Notifications: reminders, quiet hours. | Switches toggle and persist; quiet hours affects haptic behaviour on device. |
| TC-SET-04 | Appearance: System / Light / Dark. | Theme switches immediately (§11). |
| TC-SET-05 | Privacy + About. | On-device processing note, replay setup, version and firmware visible. |
| TC-SET-06 | Feature rows. | Routes open correctly: `device` (DeviceSettingsScreen), `ai` (AiInsightsScreen), `datamgmt` (DataManagementScreen), `devicectl` (DeviceControlScreen), `permissions` (OnboardingPermissionsScreen). |

### 6.6 Detail and feature screens (every screen reachable from the 5 tabs)

| ID | Screen / route | Steps | Expected result |
|---|---|---|---|
| TC-DTL-01 | `DetailScreen` (metric) | Tap each Today tile. | Large value + unit; full-width trend chart; Details block with source, last sync, record count. |
| TC-DTL-02 | `SleepDetailScreen` (`sleep`) | Open from Track; add nap; inspect stages. | Staged night (light/deep/REM/awake) rendered with totals; "Add nap" adds an entry; no fabricated nights when data absent. |
| TC-DTL-03 | `SportScreen` (`sport`) | Open; start/stop a session. | 176 sport types available via `kSportTypes`; Start → "Stop session" label; stop finalizes session. |
| TC-DTL-04 | `ActivityRingsScreen` (`rings`) | Open. | Rings for Steps today / Active minutes / (move goal) render with real or muted values. |
| TC-DTL-05 | `AlarmsScreen` (`alarms`) | Add, edit, delete an alarm with repeat days. | Alarm appears, edits persist in list, delete removes it; repeat days shown correctly. |
| TC-DTL-06 | `VitalsDetailScreen` (`vitals`) | Open; cycle on-demand HR / SpO₂ / BP / stress selectors; also temperature, body battery, UV, glucose. | Start/stop measure flows work; real readings appear when band worn; **temperature/body-battery/UV/glucose are UI-only with data mapping pending** (`FEATURE_COVERAGE.md`) — must show muted dash, not a fake number. |
| TC-DTL-07 | `FindBandScreen` (`find`) | Tap "Find band" connected / disconnected. | Connected: haptic burst on band, label "Locating…" then resets. Disconnected: graceful message/no crash. |
| TC-DTL-08 | `DataScreen` (`data`) | Open. | Stubs for Health Connect and Strava show "not connected" — no crash, no false connection claim. |
| TC-DTL-09 | `DeviceSettingsScreen` (`device`) | Adjust HR interval, reminders, brightness, touch, power controls; apply. | Frames built/sent when band connected; sliders and Apply buttons respond; no crash when disconnected. |
| TC-DTL-10 | `AiInsightsScreen` (`ai`) | Open with AI off; then opt in with invalid key; then with no network. | Off: prompt blocked / no analysis. Invalid key: "AI unavailable — check API key", app stays live. Offline: "no network connection". Reports list shows saved history. |
| TC-DTL-11 | `DataManagementScreen` (`datamgmt`) | Export JSON, Export CSV, Import JSON (valid, malformed, wrong version), clear. | Files produced with stamped names; valid import rebuilds data; malformed import shows warning/skips records without crash; report history visible. |
| TC-DTL-12 | `DeviceControlScreen` (`devicectl`) | Music (play/pause, next/prev, volume), camera, brightness apply, contacts build, SMS alert push, firmware start, watchface query, intervals, touch config. | Each action builds/sends the intended frame when connected; disabled/no-band behaviour is graceful. OTA/watchface are scaffold/stub — must not claim success. |
| TC-DTL-13 | Focus modal | Today → Focus → Cancel / Start. | Cancel dismisses without toast; Start shows "Focus session started". |

---

## 7. Hardware test matrix

Prerequisite: physical Samsung Galaxy S25 attached (`adb devices -l` must show
its serial), H59 band charged and **worn on the tester's wrist** (sensor contact
is required for real HR/SpO₂/BP readings).

| # | Phone Bluetooth | Band worn / powered | Host | Purpose | Expected outcome |
|---|---|---|---|---|---|
| H1 | ON | Worn, charged | S25 physical | Happy path | Scan finds band by strongest RSSI, connect succeeds, live HR updates, haptic works, sync populates history. |
| H2 | OFF (system setting / `svc bluetooth disable`) | Worn | S25 physical | Adapter-off degradation | Scan/connect reports error state "No band found — showing saved data" or explicit scan failure; **no crash**; cached data visible. Re-enable BT and retry succeeds. |
| H3 | ON | Band removed from wrist | S25 physical | Sensor-no-contact | HR/SpO₂/BP show no/invalid values; app shows dashes or "not reported", never a fabricated number. |
| H4 | ON | Band powered off / out of range | S25 physical | Connection loss | `connectionState` listener flips to idle, streams cleared, UI returns to Connect; app remains responsive. |
| H5 | ON | n/a | Emulator `emulator-5554` | Fast UI iteration only | All 5 tabs and screens render/navigate. BLE is unavailable — must degrade without crash. **Not valid for BLE/haptic sign-off.** |
| H6 | ON | Worn | S25, Airplane mode on (BT re-enabled) | AI offline path | BLE sync still works; AI request fails with "no network connection" (TC-AI-03). |
| H7 | ON | Worn | S25, reboot with app backgrounded | Boot receiver + persistence | Notification listener rebinds after reboot (BootReceiver); settings/history restored (§10). |

`docs/PRODUCT.md` §5 device reference: Samsung SM-S931B (Galaxy S25), Android 17;
emulator `Medium_Phone_API_37.0` for UI iteration only. Current connected
emulator is `sdk gphone64 x86 64` API 37 — equivalent for UI purposes.

---

## 8. BLE test cases (`BleBandSource` / `lib/protocol.dart`)

| ID | Case | Steps | Expected result |
|---|---|---|---|
| TC-BLE-01 | Scan success | Worn band on, Today → Connect (or onboarding page 3). | 15 s scan filtered by NUS service `6e40fff0…`; strongest-RSSI device chosen; status `scanning → connecting → connected`; `flutter logcat` shows FBP logs. |
| TC-BLE-02 | Scan — no band | Band off, tap Connect. | After 15 s scan + fallback, status `error`, detail "No band found — showing saved data"; no hang past ~31 s; retry possible. |
| TC-BLE-03 | Connect & GATT setup | Band on, connect. | MTU 247 requested; services discovered; NUS write/notify (`6e400002`/`6e400003`) and SPP notify (`de5bf729`) found; set-time + battery + steps requests sent; live HR started. Missing characteristics → "Vendor GATT characteristics not found" error state. |
| TC-BLE-04 | Live HR stream | Band worn, connected, move arm. | HR frames (`cmd 105`) update tile; 5 s re-poll keeps stream alive; implausible values (>0 and <220 gate in `_onFrame`) ignored rather than shown. |
| TC-BLE-05 | Permissions denied | Fresh install; when Android prompts `BLUETOOTH_SCAN/CONNECT`, tap Deny. | Scan fails gracefully with error detail; no crash. Settings → permissions route can re-explain and re-trigger request. |
| TC-BLE-06 | Adapter off mid-session | Connected, then `adb shell svc bluetooth disable`. | `connectionState` → disconnected; poll timer cancelled; decoders cleared; UI idle; cached data still shown. Re-enable and reconnect succeeds. |
| TC-BLE-07 | Disconnect during sync | Tap Sync, then physically power band off / move out of range after ~0.5 s. | `stopHr()` then bulk frames; disconnect handler cancels `_rxSub`/`_sppSub` and clears decoders; no crash; UI shows sync failure + saved data; app usable afterwards. |
| TC-BLE-08 | stopHr discipline | Complete a sync, then observe live HR resumes. | `stopHr()` is called before bind/sync and live HR restarted after; no foreign HR frames contaminate bulk history (PRODUCT.md §5 requirement). |
| TC-BLE-09 | CRC corruption (NUS) | Inject/observe a 16-byte frame with wrong checksum (e.g. via `H59FrameDecoder` unit-level injection; on-device, simulate noisy frames). | `H59FrameDecoder` resyncs on next valid checksum; corrupted frame dropped; no crazy value rendered. *Unit test exists for split frames but **not** for corrupted-checksum resync — see §14.* |
| TC-BLE-10 | CRC corruption (bc/SPP) | Send a `0xBC` frame with bad CRC-16/MODBUS. | `BcFrameDecoder(verifyCrc:true)` (production) drops it; `crcOk=false` frames never reach `_onBc`; no crash. |
| TC-BLE-11 | Large-data fragmentation | Sync a day with many HR (288×5-min) + steps + sleep + SpO₂ records. | NUS and bc decoders reassemble frames split across notifications; history screens populate fully; no truncation at notification boundaries; buffers bounded (1024 NUS / 70000 bc). |
| TC-BLE-12 | Leading garbage / resync | Foreign bytes before a frame (e.g. after stopHr race). | Decoders discard junk and deliver one clean frame (existing unit test covers `BcFrameDecoder` leading garbage; verify same live). |
| TC-BLE-13 | SPP sleep/SpO₂ channel | Sync while wearing band overnight data present. | `bcSpo2` (0x2A) hours and `bcSleep` (0x27) nights parsed; Insights SpO₂ and Sleep screens populate; `debugPrint` shows BC frame types. |

Protocol constants to verify against frames in logs (from `ble.dart` /
`protocol.dart`): NUS `6e40fff0` / write `6e400002` / notify `6e400003`;
SPP `de5bf728` / notify `de5bf729` / write `de5bf72a`; NUS frame CRC =
`sum(bytes[0..14]) & 0xFF`; bc CRC = CRC-16/MODBUS `0xA001`; live HR = byte 3;
ignore HR-history indices `0x0d`/`0x0e`; always `stopHr()` after streaming.

---

## 9. Notification permission flow

| ID | Steps | Expected result |
|---|---|---|
| TC-PUSH-01 | Fresh install, open Settings → Permissions (`OnboardingPermissionsScreen`). | Explanation of why notification access is requested; processing is on-device; no forced grant. |
| TC-PUSH-02 | Tap "Open notification access settings" / `openNotificationAccessSettings`. | Android Settings → Notification access screen for "H59 band notifications" service opens. |
| TC-PUSH-03 | Toggle listener OFF, send a WhatsApp notification. | No haptic event;`PushStatus.notificationAccess=false`, `listenerConnected=false`. No notification text appears anywhere in the app. |
| TC-PUSH-04 | Grant listener access, send notification / incoming call / SMS. | App shows toast "Band buzz: notification/call/sms"; event is metadata only (`kind`, `type`, `source` label like `whatsapp`, `ts`, `dnd`, `state`). **No message body, caller number or raw package name** is displayed or stored (`PUSH_IMPLEMENTATION.md` §Privacy). With band connected, band buzzes using constant payload `"h59"`. |
| TC-PUSH-05 | DND / quiet hours ON, send notification. | Event carries `dnd=true`; haptic suppressed per filtering rules. |
| TC-PUSH-06 | Per-category switches (Settings, native `CategoryPrefs`). | Disabling a category stops its haptic while other categories still work. |
| TC-PUSH-07 | SMS permission path. | `RECEIVE_SMS` grant requested from Dart; receiver only checks `hasExtra("pdus")`; no SMS text enters the app. On Android 13+ grant behaves as documented in `PUSH_IMPLEMENTATION.md`. |
| TC-PUSH-08 | Reboot device (H7). | `BootReceiver` calls `requestRebind`; listener reconnects without user action. |
| TC-PUSH-09 | Run on Windows/Chrome/Edge targets. | `PushApi` methods are graceful no-ops — no crash, no MissingPluginException in logs. |
> Known gap: the vendor haptic bridge is installed and compiled, but an on-wrist buzz has not been observed; the app does not claim delivery.
> Known gap: the native haptic bridge is `NoOp` until the vendor AAR transport is
> wired (`docs/PUSH_IMPLEMENTATION.md`). TC-PUSH-04's physical buzz is therefore
> expected to **fail until that seam is implemented** — track as a known gap,
> not a regression. The Dart-side toast/metadata flow must still pass.

---

## 10. AI opt-in / offline and persistence across restart

### 10.1 AI (`docs/AI_INTEGRATION.md`)

| ID | Steps | Expected result |
|---|---|---|
| TC-AI-01 | Open AI screen without opting in. | No HTTP request is made; prompt is blocked (`AiPromptBlocked`); no "analysis" shown. |
| TC-AI-02 | Tap the AI action to opt in with the current invalid key. | Shows "AI unavailable — check API key"; no crash; app remains usable. Expected with current key. |
| TC-AI-03 | Opt in with valid key but Airplane mode on (H6). | "no network connection"; no crash; retry works when network returns. |
| TC-AI-04 | Valid key + network (if available). | `AiSuccess` report with quick summary, expandable full analysis and recommendations; prompt contains only aggregated data — never raw sample lists or identifiers. |
| TC-AI-05 | Cancel an in-flight analysis. | `cancelled` → "AI analysis cancelled"; no stale report rendered. |
| TC-AI-06 | Inspect saved reports after generating two. | Reports appear in history (latest first); survive restart via `AiReportStore` + `SharedPreferences` (unit-tested). |

### 10.2 Persistence across restart

| ID | Steps | Expected result |
|---|---|---|
| TC-PERS-01 | Set step goal, toggles (auto sync/HR alerts/haptics/reminders/quiet hours), sync interval and retention; `adb shell am force-stop` then relaunch. | All settings restored from `h59.settings` (schemaVersion 1); no default-value flash because `persistence.init()` is awaited before first frame. |
| TC-PERS-02 | Sync real data, force-stop, relaunch (offline). | `h59.health` cache restored: HR/steps/sleep/SpO₂/battery/last-sync unchanged; Today/Insights show cached values, not dashes. |
| TC-PERS-03 | Complete onboarding, force-stop, relaunch. | App opens straight to shell — onboarding not repeated. |
| TC-PERS-04 | Settings → Replay setup + finish, relaunch. | `onboarded` state respected after restart. |
| TC-PERS-05 | Corrupt `h59.health` / bump schema manually via `adb shell run-as com.h59.h59` (debug build) or clear app data. | App degrades gracefully (in-memory fallback), no crash; newer schema cleared; re-sync repopulates. |
| TC-PERS-06 | `adb uninstall` / clear data. | Fresh install state: onboarding shown, dashes for vitals, empty report history. |

---

## 11. Dark / light theme

| ID | Steps | Expected result |
|---|---|---|
| TC-UI-01 | Appearance = Light; capture all 5 tabs + all 13 feature screens. | Cupertino light surfaces, blue accent used only for meaning; text legible; no invisible labels. |
| TC-UI-02 | Appearance = Dark; repeat captures. | Dark backgrounds, readable secondary/tertiary labels, charts and battery ring adapt; accent not garish. |
| TC-UI-03 | Appearance = System; `adb shell cmd uimode night yes` / `no`. | Theme follows platform brightness live without restart. |
| TC-UI-04 | Toggle theme while on each detail screen. | Charts/labels recolour without layout break; no stale light widgets. |
| TC-UI-05 | Large text (`font_scale 1.3`) + long device names. | No text truncation/overflow in tiles, status cards, alerts. |

---

## 12. Accessibility / tap targets

| ID | Steps | Expected result |
|---|---|---|
| TC-A11Y-01 | Inspect all tappable rows/buttons across 5 tabs. | Minimum ~44×44 dp touch targets; floating tab bar does not clip content or cover the last list row. |
| TC-A11Y-02 | Enable TalkBack (emulator) and traverse Today → Detail → back. | Controls announce labels; icon-only controls have semantics; no unlabelled buttons. |
| TC-A11Y-03 | Reduce motion / large text. | Animations degrade gracefully; PageView and charts remain usable. |
| TC-A11Y-04 | Colour independence. | Status conveyed by text/pip shape as well as colour (connection, charging, trends) — accent is not the only signal. |
| TC-A11Y-05 | Screen reader on AI/import error messages. | Error text ("AI unavailable…", import warnings) is in widget tree and readable. |

---

## 13. Sign-off checklist

```
BUILD & STATIC
[ ] flutter analyze — only the known ble.dart baseline warning, no new issues
[ ] flutter test — 40/40 passed (evidence: console output saved)
[ ] flutter build apk --debug — succeeds (SDK 37 installed, no dependency patch)
[ ] adb devices -l — physical S25 serial present (hardware gate unblocked)

ONBOARDING & 5 TABS
[ ] TC-ONB-01..06  onboarding incl. Skip/replay
[ ] TC-TOD-01..07  Today tiles, sync/failure, quick actions, metric detail
[ ] TC-INS-01..04  all 4 metrics x 3 ranges; empty state
[ ] TC-TRK-01..04  4 entry types + 7 feature routes
[ ] TC-BND-01..04  status card, connect, find, disconnect
[ ] TC-SET-01..06  all settings + 5 feature routes

FEATURE SCREENS
[ ] TC-DTL-01..13 every screen in main.dart _openFeature + Focus modal

HARDWARE & BLE
[ ] H1..H7 matrix executed on physical band (H5 emulator UI-only marked)
[ ] TC-BLE-01..13 all BLE cases; TC-BLE-08 stopHr discipline confirmed in logs
[ ] TC-BLE-09/10 CRC corruption handled without crash or fabricated values

PERMISSIONS / PRIVACY / AI
[ ] TC-PUSH-01..09 notification access; metadata-only event verified; NoOp gap recorded
[ ] TC-AI-01..06 opt-in, invalid-key/offline graceful degradation, report history
[ ] TC-PERS-01..06 settings + health + onboarding survive restart; clean install ok

VISUAL / A11Y
[ ] TC-UI-01..05 light + dark captures for all screens
[ ] TC-A11Y-01..05 tap targets, TalkBack, colour independence

DEFECTS
[ ] No open P0 (fabricated data, crash, data loss, privacy leak)
[ ] No open P1 (BLE/haptic/sync failure on supported hardware)
[ ] Known gaps documented: physical haptic bridge NoOp, invalid Gemini key,
    OTA/watchface stubs, Health Connect/Strava stubs, temperature/UV/glucose
    data mapping pending, ECG/social features not implemented
[ ] QA sign-off: ____________________   Date: ____________
```

---

## 14. Currently missing tests (gaps to schedule)

Ranked by risk. These are **not** present in `test/` today.

| Priority | Missing test | Risk |
|---|---|---|
| P0 | Automated BLE transport tests with a mocked `FlutterBluePlus` (`BleBandSource`: scan/connect/state machine, disconnect cleanup, `stopHr` discipline, notify wiring). | BLE is the product's core; zero automated coverage today. |
| P0 | Widget tests rendering all 5 tabs and pumping navigation to all 13 feature screens (`testWidgets` + `pumpWidget`). | A layout/runtime crash in any screen would only be caught manually. |
| P0 | Hardware-in-the-loop test for live HR/haptic/sync on physical band (H1/H2/H4, TC-BLE-01/04/07). | Cannot run in CI; must be a scheduled manual gate. |
| P1 | `AppStore` unit tests (settings setters/clamping, demo-vs-real source selection, toast/state emission, `addDemoWorkout`). | Business logic untested. |
| P1 | `AppPersistence` unit tests with mocked `SharedPreferences` (save/load, fallback on plugin failure, schema migration/clear). | Persistence failures could silently lose data. |
| P1 | `push.dart` / native bridge tests: `PushEvent.fromMap`, `PushStatus.fromMap`, permission-state paths, metadata-only invariant. | Privacy claim is verified by code review only. |
| P1 | `ai.dart` HTTP-layer tests: failure mapping table (`API_KEY_INVALID`, 403, 429, 5xx, timeout, cancel), `buildHealthPrompt` delimiters, no-key path. | Graceful degradation untested; only summary builder is tested. |
| P1 | `device_features.dart` tests: `DeviceControl` frame builders, `OtaManager` 7-step map, `WatchfaceManager`, `WeatherSync`, `ContactsSync` PII gates. | Inferred payloads could be wrong; no automated check. |
| P2 | Golden/screenshot tests for light/dark themes and 5 tabs. | Visual regressions slip through manual passes. |
| P2 | `H59FrameDecoder` corrupted-checksum resync unit test; `BcFrameDecoder` verifyCrc=false drop-path test. | Existing decoder tests cover split frames + leading garbage, but not corruption. |
| P2 | Timezone/DST boundary tests for `h59MidnightForOffset` / `h59BandTimestampForDay` (Rome vs local zone). | History timestamps could shift across DST. |
| P2 | Integration test (`integration_test` package) for full onboarding → sync → restart → export/import flow. | No automated end-to-end path. |
| P2 | Accessibility semantics test (`Semantics` tree) and tap-target size assertions in widget tests. | Accessibility verified manually only. |
| P3 | Performance benchmark: scroll with 6 months of history, large bc sleep blob fragmentation. | No baseline for jank. |
| P3 | Notification-permission end-to-end automated flow (Android instrumentation). | Manual-only today. |

**Summary:** 40 unit tests cover protocol/parser/AI-summary/export-import logic
well. Everything from the widget layer upward — especially BLE transport,
platform bridges, persistence wiring and all hardware behaviour — is currently
**untested by automation** and relies on the manual scripts in §6–§12 for sign-off.
