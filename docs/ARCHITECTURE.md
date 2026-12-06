# Architecture — current state (07 Dec 2026)

This document describes the code that ships in this repository. Historical
reverse-engineering notes, critiques and work logs are kept unchanged as
evidence. Hardware evidence is in [HARDWARE_GATE.md](HARDWARE_GATE.md); the
honesty ledger is [REALNESS.md](REALNESS.md).

## 1. Layering at a glance

```
Band (H59_BA06, screenless ring)
  │  NUS 6e40fff0 / 6e400002 / 6e400003 and SPP de5bf728/29/2a
  ▼
lib/ble.dart        BleBandSource: scan, GATT, decoders, live-HR lock, spot measure
  │  Stream<BandStatus> + Stream<BandReading> (BandSource contract)
  ▼
lib/store.dart      AppStore (ChangeNotifier): all app state, cached vitals, settings
  │  notifyListeners() → AnimatedBuilder in main.dart
  ▼
lib/screens.dart + lib/features.dart + lib/{device,data}_features.dart
  │  Cupertino UI built from lib/ui.dart primitives and lib/theme.dart tokens
  ▼
lib/persistence.dart (SharedPreferences JSON) │ opt-in export │ opt-in Gemini via lib/ai.dart
```

The data layer is transport-agnostic: `AppStore` accepts any `BandSource`.
`demoMode` is hard-compiled `false` (`main.dart`), so the shipped app uses the
real BLE transport; the demo path is only reachable when no source is injected
(tests, UI-only sessions).

## 2. Dart module map (16 files in `lib/`)

| File | Responsibility / entry points |
|---|---|
| `main.dart` | `main()` startup; `H59App` light theme and onboarding gate; `AppShell` five tabs, feature routing, push-event bridge to the band. |
| `models.dart` | `DayRecord`, `SleepStageSlice`, `SleepSession`, `HrAlertEvent`, `Vitals`, demo data. Zero means "no reading". |
| `store.dart` | Single `AppStore`: reading hydration, HR alerts, connect/sync/measure, capability gate `supports()`, persistence bridge. |
| `ble.dart` | UUID constants; `LiveHrLockTracker`; `BandReading`; `BandSource`; `BleBandSource`: history pull, `measure()`, frame routing. |
| `protocol.dart` | Pure Dart port of the OpenH59 Python client: constants, CRC/checksum, `H59FrameDecoder`, `BcFrameDecoder`, typed samples, builders/parsers, capability gate, sleep/sport-plus/nap parsers, AI summary builder. |
| `screens.dart` | `TodayScreen`, `InsightsScreen`, `TrackScreen`, `BandScreen`, `SettingsScreen`, `DetailScreen`. |
| `features.dart` | `VitalsDetailScreen` (capability-gated), `SleepDetailScreen`, `SportScreen`, `AlarmsScreen`, `FindBandScreen`, `DataScreen` (sync + export/import + retention + AI history), `HealthAiService` adapters, `AiInsightsScreen`, `OnboardingPermissionsScreen`, `PushRulesScreen`. |
| `device_features.dart` | `DeviceCmd` keys; `DeviceControl` frame builders (time, alarms, reminders, HR interval, touch, power); `DeviceControlScreen`. |
| `data_features.dart` | `HealthExporter`, `HealthImporter`, `AiSummaryBuilder`, `AiReportStore`. |
| `ai.dart` | `AiConfig`, `AiCancelToken`, `GeminiHealthAi`; typed failures; HTTP call; status mapping. |
| `persistence.dart` | `HealthSnapshot`, `AppPersistence`, keys, JSON helpers. |
| `ui.dart` | Borderless primitives `IosPage`, `IosSection`, `IosRow`, `MetricCard`, `IosButton`; charts `TrendChart`, `BarChart`, `StepsChart`, `BatteryRing`, `FloatingTabBar`, `ToastPill`. |
| `theme.dart` | Inter type ramp `IosType`; colours/tints `IosColor`; spacing/radii. |
| `onboarding.dart` | Four-page first-run flow (`main.dart` gates on `store.onboarded`). |
| `push.dart` | Metadata-only `PushEvent`, `PushStatus`, `PushApi`; method/event channels; `BandPushBridge` (category byte → band). |
| `call_control.dart` | `CallControlApi` facade over the native TelecomManager plugin. |

## 3. State and data flow

1. **Connect**: the transport first tries the bound MAC, then an unfiltered BLE
   scan selecting by advertised `H59*`/`QWATCH`/`COLMI`/`PUBU` name. The band's
   advertised name and remote id are published as readings and persisted.
2. **Negotiate + pull**: the cmd 1 (`set_time`) reply yields
   `DeviceCapabilities`; connect immediately requests all history families.
   Optional features are gated by `AppStore.supports()`.
3. **Decode**: NUS 16-byte frames with checksum resync, bc/SPP frames with
   CRC-16/MODBUS; typed `BandReading`s are emitted. Nothing is synthesised when
   bytes do not arrive.
4. **Publish**: `_onReading` copies only real values into `Vitals`, batches disk
   writes, and `notifyListeners()` rebuilds the UI.
5. **Persist / export / analyse**: `persistVitals()` writes a versioned JSON
   snapshot; explicit export/import lives in `data_features.dart` and is
   surfaced on the Data screen; Gemini receives only an aggregated prompt after
   opt-in.

## 4. Native Android bridges

Registered in `android/app/src/main/kotlin/com/h59/h59/MainActivity.kt`;
permissions and component declarations are in
`android/app/src/main/AndroidManifest.xml`.

| Channel | Kotlin side | Purpose |
|---|---|---|
| `com.h59.h59/push`, `/push_events` | `push/NotificationPushPlugin.kt`, `push/H59NotificationListenerService.kt` | metadata-only notification/call/SMS events and category switches; no notification text leaves the phone. |
| `com.h59.h59/callcontrol` | `call/CallControlPlugin.kt` | band-button answer/reject via `TelecomManager` (runtime `ANSWER_PHONE_CALLS`). |

The notification listener also emits the category byte's `buzz` decision;
`lib/push.dart` `BandPushBridge` writes the 0x72 category frame over the app's
own BLE link. There is no vendor SDK in the app anymore.

## 5. UI contract

`main.dart` forces `Brightness.light`, white scaffold and black primary colour
regardless of OS theme. `ui.dart` states the rule: structure from spacing and
typography, not boxes; colour for data only. Charts are bars: sleep-stage bars
from real slices, `BarChart` for HR/SpO₂/stress/HRV, steps bars and `SparkBars`.

## 6. Honesty boundaries

- No fabricated vital values: unknown HR/spot values stay `0`/`null` and render
  as `—` (`models.dart`, `screens.dart`).
- No fake "live" HR: only `LiveHrPhase.locked` from a real cmd 105 frame may
  label a value live (`ble.dart`, `screens.dart`).
- No invented hardware success: `sendRaw` reports GATT-write acceptance only;
  haptics, spot measures and live HR remain unverified per `HARDWARE_GATE.md`.
- No silent network calls: Gemini is opt-in and only sends an aggregated
  summary (`features.dart`, `ai.dart`).
- The band has no screen: watch-only features are not built. See
  [HANDOVER.md](HANDOVER.md) for the 07 Dec 2026 removals.
