# Architecture — current state (26 Nov 2026)

This document describes the code that ships in this repository. Historical
reverse-engineering notes, critiques and work logs are kept unchanged as
evidence; claims here are tied to `file:line`. Hardware evidence is in
[HARDWARE_GATE.md](HARDWARE_GATE.md).

## 1. Layering at a glance

```
Band (H59_BA06)
  │  NUS 6e40fff0 / 6e400002 / 6e400003 and SPP de5bf728/29/2a
  ▼
lib/ble.dart        BleBandSource: scan, GATT, decoders, live-HR lock, spot measure
  │  Stream<BandStatus> + Stream<BandReading> (BandSource contract, ble.dart:137-171)
  ▼
lib/store.dart      AppStore (ChangeNotifier): all app state, cached vitals, settings
  │  notifyListeners() → AnimatedBuilder in main.dart:70-96
  ▼
lib/screens.dart + lib/features.dart + lib/{device,data,gps,ecg}_features.dart
  │  Cupertino UI built from lib/ui.dart primitives and lib/theme.dart tokens
  ▼
lib/persistence.dart (SharedPreferences JSON) │ opt-in export │ opt-in Gemini via lib/ai.dart
```

The data layer is transport-agnostic: `AppStore` accepts any `BandSource`
(`store.dart:14-16,82-83`). `demoMode` is hard-compiled `false`
(`main.dart:55-60`), so the shipped app uses the real BLE transport; the
`ticker`/random demo path (`store.dart:76-81,400-410`, `models.dart:169-221`)
is only reachable when no source is injected (tests, UI-only sessions).

## 2. Dart module map (19 files in `lib/`)

| File | Responsibility / entry points |
|---|---|
| `main.dart` | `main()` startup + manual-log restore (`20-44`); `H59App` light theme and onboarding gate (`46-98`); `AppShell` five tabs and feature routing (`100-333`). |
| `models.dart` | `DayRecord:1`, `SleepStageSlice:23`, `SleepSession:36`, `HrAlertEvent:76`, `Vitals:94`, demo data `:169`. Zero means "no reading" (`119-124`). |
| `store.dart` | Single `AppStore:14`; reading hydration `:238-309`; HR alerts `:311-343`; connect/sync/measure `:345-398,546-581`; persistence bridge `:594-638`. |
| `ble.dart` | UUID constants `:13-18`; `LiveHrLockTracker:29`; `BandReading:72`; `BandSource:137`; `BleBandSource:173`; history pull `:542-566`; `measure()`:649; frame routing `:725-800`. |
| `protocol.dart` | Pure Dart port of the OpenH59 Python client (`:1-13`); constants `:24-83`; CRC/checksum `:91-114`; `H59FrameDecoder:153`; `BcFrameDecoder:234`; typed samples `:308-525`; `OpenH59Protocol:947` with builders/parsers `:959-1040`; capability gate `:331-419`; conversions `:894,916`; AI summary `AiSummary:1162`, `buildAiSummary:1313`. |
| `screens.dart` | `TodayScreen:36`, `InsightsScreen:311`, `TrackScreen:616`, `BandScreen:990`, `SettingsScreen:1151`, `DetailScreen:1369`. |
| `features.dart` | `VitalsDetailScreen:317`, `SleepDetailScreen:570`, `SportScreen:1116`, `AlarmsScreen:1387`, `FindBandScreen:1727`, `DeviceSettingsScreen:1905`, `DataScreen:2223`, `HealthAiService` adapters `:2613-2654`, `AiInsightsScreen:2656`, `ActivityRingsScreen:2852`, `OnboardingPermissionsScreen:3072`. |
| `device_features.dart` | `DeviceCmd:32` and `ProtocolConfidence:71`; `DeviceControl:143` frame builders; `OtaManager:780` / `WatchfaceManager:1118` with native + honest stub platforms `:627-661,995-1016`; `DeviceControlScreen:1259`. |
| `data_features.dart` | `HealthExporter:55`, `HealthImporter:195`, `AiSummaryBuilder:429`, `AiReportStore:667`, `DataManagementScreen:768`. |
| `ai.dart` | `AiConfig:129`, `AiCancelToken:207`, `GeminiHealthAi:236`; typed failures `:32-122`; HTTP call `:312-372`; status mapping `:553-580`. |
| `persistence.dart` | `HealthSnapshot:127`, `AppPersistence:234`, keys `:247-249`, JSON helpers `:443-515`. |
| `logging.dart` | `LogKind:7`, `LogEntry:39`, `WorkoutLog:95`; versioned JSON and corrupt-row tolerance `:156-189`. |
| `ui.dart` | Borderless primitives `IosPage:10`, `IosSection:52`, `IosRow:99`, `MetricCard:194`, `IosButton:295`; charts `TrendChart:333`, `BarChart:386`, `StepsChart:549`, `BatteryRing:612`, `FloatingTabBar:664`, `ToastPill:725`. |
| `theme.dart` | Inter type ramp `IosType:62`; colours/tints `IosColor:16`; spacing/radii `:102,111`. |
| `onboarding.dart` | Four-page first-run flow `OnboardingScreen:7` (`main.dart:88-93` gates on `store.onboarded`). |
| `push.dart` | Metadata-only `PushEvent:34`, `PushStatus:72`, `PushApi:105`; method/event channels `:108-109`. |
| `health_connect.dart` | Pure `Vitals → records` mapping `:243`; opt-in write-only `HealthConnectApi:377`. |
| `gps_tracking.dart` | Real Haversine/pace maths `:96-299`; `GpsApi:214` native-first facade; `GpsTrack:300`; `GpsTrackingScreen:411`. |
| `ecg.dart` | Non-diagnostic session/metric types `:59-149`; waveform painter `:151`; guide/measure/result/history UI `:251,390,608,704`; default control throws `UnsupportedError` (`:54-55`). |

## 3. State and data flow

1. **Connect** (`store.dart:345-359` → `ble.dart:298-374`): the transport first
   tries the bound MAC, then an unfiltered BLE scan selecting by advertised
   `H59*`/`QWATCH`/`COLMI`/`PUBU` name (`ble.dart:253-295,305-374`). The band's
   advertised name and remote id are published as readings
   (`ble.dart:428-434`) and persisted by the store (`store.dart:238-247`).
2. **Negotiate + pull**: cmd 1 (`set_time`) reply yields `DeviceCapabilities`
   (`ble.dart:729-736`, `protocol.dart:331-419`); connect immediately requests
   all history families (`ble.dart:436-450,542-566`). Optional features are
   gated by `AppStore.supports()` (`store.dart:190-193`).
3. **Decode**: NUS 16-byte frames with checksum resync (`protocol.dart:141-188`),
   bc/SPP frames with CRC-16/MODBUS (`protocol.dart:190-277`); typed
   `BandReading`s are emitted (`ble.dart:57-135,600-637,777-800`). Nothing is
   synthesised when bytes do not arrive (`ble.dart:71`).
4. **Publish**: `_onReading` copies only real values into `Vitals`
   (`store.dart:238-309`), batches disk writes (`store.dart:297-307`), and
   `notifyListeners()` rebuilds the UI (`main.dart:70-96`).
5. **Persist / export / analyse**: `persistVitals()` writes a versioned JSON
   snapshot (`store.dart:594-638`); explicit export/import is in
   `data_features.dart:55-360`; Gemini receives only an aggregated prompt after
   opt-in (`data_features.dart:429-565`, `ai.dart:231-235`).

## 4. Native Android bridges

Registered in
`android/app/src/main/kotlin/com/h59/h59/MainActivity.kt:11-39`; permissions and
component declarations are in
`android/app/src/main/AndroidManifest.xml:1-149`. `H59Application.kt:15-26`
initialises the vendored QRing SDK once and degrades gracefully if it fails.

| Channel | Kotlin side | Purpose |
|---|---|---|
| `com.h59.h59/push`, `/push_events` | `push/NotificationPushPlugin.kt:23`, `push/H59NotificationListenerService.kt:10` | metadata-only notification/call/SMS events and category switches; no notification text is sent (`lib/push.dart:28-32`). |
| `h59/dfu`, `h59/dfu/progress` | `ota/DfuPlugin.kt:43,46-47,150-160` | opt-in OTA state machine (hardware-unverified). |
| `h59/watchface`, `h59/watchface/progress` | `watchface/WatchfacePlugin.kt:38,41-42,106-113` | list/apply/delete/install watchfaces (hardware-unverified). |
| `com.h59.h59/gps`, `/gps_events` | `gps/GpsPlugin.kt:31,37-38`, `gps/GpsForegroundService.kt:28` | user-started foreground location service; Dart label never claims background recording for the fallback stream (`lib/gps_tracking.dart:49-56`). |
| `com.h59.h59/health_connect` | `health/HealthConnectPlugin.kt:49,55` | write-only Health Connect export; no read permissions (`AndroidManifest.xml:25-30`). |

The vendored build input is `android/app/libs/qring_sdk_1.0.0.60.aar`; the
root-level AAR, SDK zip and PDFs are ignored research artifacts, not app inputs.

## 5. UI contract

`main.dart:64-87` forces `Brightness.light`, white scaffold and black primary
colour regardless of OS theme. `ui.dart:8-9` states the rule: structure from
spacing and typography, not boxes; colour for data only. Charts are bars:
sleep-stage bars from real slices (`features.dart:719,880-929`), `BarChart` for
HR/SpO₂/stress/HRV (`features.dart:446-451`, `screens.dart:531-537,1449`),
steps bars (`ui.dart:549-610`) and `SparkBars` (`ui.dart:265-292`). The
line-chart primitive (`ui.dart:333`) is only used by the activity-rings step
trend (`features.dart:2973-2985`).

## 6. Honesty boundaries

- No fabricated vital values: unknown HR/spot values stay `0`/`null` and render
  as `—` (`models.dart:119-124`, `screens.dart:14-15`).
- No fake "live" HR: only `LiveHrPhase.locked` from a real cmd 105 frame may
  label a value live (`ble.dart:22-45,758-772`, `screens.dart:65-77`).
- No invented hardware success: `sendRaw` reports GATT-write acceptance only
  (`ble.dart:149-152`, `store.dart:511-523`); haptics, OTA, spot measures and
  live HR remain unverified per `HARDWARE_GATE.md:95-114`.
- No silent network calls: Gemini is opt-in and only sends an aggregated
  summary (`features.dart:2725-2735`, `ai.dart:231-235,315-320`).
- Strava (`features.dart:2528-2546`) and ECG acquisition (`ecg.dart:54-55,251-284`)
  are explicitly not implemented; the native stub platforms refuse to guess
  wire commands (`device_features.dart:627-661,995-1016`).
