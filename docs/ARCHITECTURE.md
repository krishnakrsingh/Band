# H59 Companion App — Architecture

**Scope.** This document describes the shipped source of the Flutter app in
`C:\Users\krish\Downloads\band`: all 19 files in `lib/`, `pubspec.yaml`,
`android/app/src/main/AndroidManifest.xml`, and the Kotlin sources under
`android/app/src/main/kotlin/com/h59/h59/`. It is descriptive, not prescriptive:
where the code is a stub, demo, or honest placeholder, this document says so.
It does **not** modify application source.

**One-line summary.** A single `AppStore` (`ChangeNotifier`) is the only shared
mutable state. Screens read it through `AnimatedBuilder`; a transport-agnostic
`BandSource` abstraction delivers `BandStatus`/`BandReading` streams; `BleBandSource`
implements that abstraction over `flutter_blue_plus` and a pure-Dart wire codec in
`protocol.dart`. Persistence, Gemini AI, and Android notification/call/SMS capture
sit behind narrow seams that degrade to in-memory or no-op behaviour when their
platform dependency is unavailable.

---

## 1. System context

```mermaid
graph TB
    User["User / tester<br/>Samsung S25, Android"]
    App["H59 Flutter app<br/>Cupertino UI, single UI isolate"]

    subgraph External["External systems"]
        Band["H59 screenless band<br/>BLE GATT peripheral"]
        Android["Android OS<br/>NotificationListenerService,<br/>PHONE_STATE, SMS_RECEIVED, boot"]
        Gemini["Google Gemini 3<br/>generativelanguage.googleapis.com"]
        Prefs["SharedPreferences<br/>h59.settings / h59.health / h59.aiReports"]
    end

    User -->|"taps Connect / Sync / metric cards"| App
    App -->|"display, charts, toasts, phone haptics"| User

    App <-->|"NUS 6e40fff0 + bc SPP de5bf728<br/>16-byte frames / 0xBC frames"| Band
    Android -->|"metadata-only events<br/>EventChannel push_events"| App
    App -->|"MethodChannel com.h59.h59/push<br/>settings, permission screen, quick reply"| Android
    App -->|"HTTPS POST, opt-in, aggregated text only"| Gemini
    Gemini -->|"JSON structured output"| App
    App <-->|"settings + health cache"| Prefs
```

**Trust boundary notes**

- The band is a BLE peripheral, not a phone app. The phone is always GATT central.
- The Android capture path is **metadata only**: package names are mapped to a
  numeric type on-device (`PackageTypeMapper.map`), notification bodies, SMS
  bodies, caller numbers and raw package names never cross into Dart or BLE.
- The only string the native haptic bridge may hand to the band is the compile-time
  constant `HapticPayload.VALUE = "h59"` (`BandHapticBridge.kt`).
- Gemini is the only network egress; it is gated by an explicit opt-in and receives
  only an aggregated summary string built by `AiSummaryBuilder`/`buildAiSummary`.

---

## 2. Layer breakdown

Dependency direction is strictly downward within the app; the transport is the
only layer that imports both the protocol and a Flutter plugin.

```mermaid
graph TB
    subgraph UI["UI layer"]
        A["main.dart · screens.dart · features.dart<br/>onboarding.dart · ui.dart · theme.dart"]
    end
    subgraph State["State layer"]
        B["store.dart — AppStore (ChangeNotifier)<br/>models.dart — Vitals / DayRecord / SleepSession"]
    end
    subgraph Transport["Transport layer"]
        C["ble.dart — BandSource / BleBandSource<br/>push.dart — PushApi (channel facade)"]
    end
    subgraph Protocol["Protocol layer"]
        D["protocol.dart — pure command builders,<br/>frame decoders, parsers, AI summary"]
    end
    subgraph Native["Native layer (Android)"]
        E["NotificationPushPlugin + receivers/listener<br/>PushEventBus · BandHaptics · CategoryPrefs"]
    end
    subgraph Persist["Persistence layer"]
        F["persistence.dart — AppPersistence / HealthSnapshot<br/>data_features.dart — AiReportStore + exporters"]
    end
    subgraph AI["AI layer"]
        G["ai.dart — GeminiHealthAi / AiConfig<br/>data_features.dart — AiSummaryBuilder"]
    end

    A -->|"reads getters, calls actions"| B
    A -->|"renders with"| UI
    B -->|"status / readings"| C
    B -->|"save / load"| F
    C -->|"builds bytes, parses bytes"| D
    C -->|"MethodChannel / EventChannel"| E
    A -->|"PushApi.events"| C
    A -->|"AiSummaryBuilder → GeminiHealthAi"| G
    G -->|"AiSamples / buildAiSummary"| D
    F -->|"SharedPreferences"| Persist
```

| Layer | Owns | Files | Must not own |
|---|---|---|---|
| UI | Navigation, layout, rendering, local screen state | `main.dart`, `screens.dart`, `features.dart`, `onboarding.dart`, `ui.dart`, `theme.dart` | BLE bytes, persistence format, AI HTTP |
| State | One shared `Vitals`, settings, connection/sync flags, toast | `store.dart`, `models.dart` | Platform channels, frame parsing |
| Transport | GATT lifecycle, notifications, channel facade | `ble.dart`, `push.dart` | Business interpretation of decoded values |
| Protocol | Wire frames, CRC, timestamps, parsers, AI summary text | `protocol.dart` | Flutter imports, I/O, sockets |
| Native | OS event capture, permission/settings intents, haptic bridge | Kotlin `push/*`, `AndroidManifest.xml` | Notification text, phone numbers, raw package names |
| Persistence | Versioned JSON blobs, memory fallback, export/import | `persistence.dart`, part of `data_features.dart` | BLE, AI network |
| AI | Opt-in Gemini client, structured output parsing, cancellation | `ai.dart`, `AiSummaryBuilder` in `data_features.dart` | Raw BLE samples, device identifiers |

---

## 3. Data flows

### 3.1 Connect → live HR

```mermaid
sequenceDiagram
    participant U as User
    participant S as AppStore
    participant B as BleBandSource
    participant F as FlutterBluePlus
    participant D as Band

    U->>S: Connect button (TodayScreen / BandScreen)
    S->>S: tap() → HapticFeedback.selectionClick()
    S->>S: _connecting = true; _emit()
    S->>B: connect()
    B->>B: _state = scanning; _emit(BandStatus(scanning))
    B->>F: startScan(withServices:[Guid(kService)], 15s)
    F-->>B: onScanResults → strongest RSSI device
    B->>B: _connect(device): _state = connecting; _emit()
    B->>D: connect(license: nonprofit, mtu: 247, timeout: 35s)
    B->>D: discoverServices() → _tx (6e400002), _rx (6e400003), _sppRx (de5bf729)
    B->>D: setNotifyValue(true) on _rx and _sppRx
    B->>B: _rxSub → _frames.add; _sppSub → _bulk.add
    B->>D: write setTime(), battery(), requestSteps(0)
    B->>B: _state = connected; _emit()
    S->>S: _onStatus → _connected = true, _connecting = false, _emit()
    B->>D: startLiveHr(): setHrLogging(true), startMeasure(OpenH59Rt.heartRate)
    B->>B: _hrPoll = Timer.periodic(5s) re-arming startMeasure
    D-->>B: NUS notify 16-byte frame → H59FrameDecoder.add → _onFrame
    B->>B: parseRealtimeResponse(f, heartRate); accepted && 0 < hr < 220
    B-->>S: readings.add(BandReading(heartRate: hr))
    S->>S: _onReading → vitals.heartRate, hrHistory (cap 120), _emit()
    S-->>U: AnimatedBuilder rebuild → MetricCard + SparkBars show new bpm
```

Key names: `AppStore.connect()`, `BleBandSource.connect()`, `BleBandSource._connect`,
`BleBandSource.startLiveHr()`, `H59FrameDecoder.add()`, `BleBandSource._onFrame`,
`AppStore._onReading()`, `OpenH59Protocol.parseRealtimeResponse()`,
`OpenH59Rt.heartRate == 1`.

Notes:

- `BandReading` is explicitly "no new value = null; never invent data".
- `parseBatteryResponse` is tried before the realtime parser; battery/charging
  arrive as `BandReading(battery:, charging:)`.
- `latestRriMs` exists on `Vitals` and is consumed by `VitalsDetailScreen`, but
  no current frame parser sets `BandReading.rriMs`, so it stays `null` on hardware.
- `stopHr()` is idempotent via `_stopping` and is called by `sync()` and `disconnect()`.

### 3.2 Sync (with sequence diagram)

```mermaid
sequenceDiagram
    participant U as User
    participant St as AppStore
    participant Bs as BleBandSource
    participant Pr as OpenH59Protocol
    participant Band as H59 band
    participant Pe as AppPersistence

    U->>St: Sync (TodayScreen / InsightsScreen / BandScreen / DataScreen)
    St->>St: tap(); _syncing=true; _toast=null; _emit()
    St->>Bs: sync()
    Bs->>Bs: stopHr() — stopMeasure(HR), setHrLogging(false), 400ms
    Bs->>Pr: bindBcChannel()
    Pr-->>Bs: [bcFrame(bcLogin, bcLoginBody('')), bcFrame(bcInit)]
    Bs->>Band: write both bc frames over NUS _tx
    Bs->>Band: write requestHrHistory(0), requestSteps(0), requestSleepHistory(), requestSpo2History(0)
    Note over Bs,Band: bc frame for SpO2 is written on NUS TX;<br/>kSppWrite is declared but never discovered/used
    Bs->>Bs: await Future.delayed(1200ms) to collect replies
    Band-->>Bs: NUS RX chunks → H59FrameDecoder → _onFrame (battery / realtime HR)
    Band-->>Bs: SPP RX chunks → BcFrameDecoder(verifyCrc:true) → _onBc
    Bs->>Pr: parseSpo2Response(frame.body)
    Pr-->>Bs: List<Spo2Hour>
    Bs-->>St: readings.add(BandReading(hrBatch: hours.map(h => h.max)))
    St->>St: _onReading → vitals.hrHistory = hrBatch; _emit()
    Note over Bs: bcSleep frames: parseSleepBlobResponse is called<br/>but only debugPrint'd — Vitals.sleep is not updated.<br/>HR history / steps / sleep-history parsers are not routed.
    Bs-->>St: sync() Future completes
    St->>St: vitals.lastSyncAt = DateTime.now(); _toast = lastSyncDetail ?? 'Sync finished (no detail reported)'
    St->>Pe: persistVitals() → saveHealthData(HealthSnapshot)
    Pe->>Pe: jsonEncode → SharedPreferences 'h59.health' (memory-first, best effort)
    St->>St: _syncing=false; _emit()
    St-->>U: UI rebuild; _relative(lastSyncAt) shows "Synced just now"
```

Failure path: any exception from `BleBandSource.sync()` is swallowed by `AppStore.sync()`,
which sets `_toast = 'Sync failed — showing saved data'` and still clears `_syncing`
in `finally`. Cached `HealthSnapshot` remains visible because `vitals` was hydrated
in the `AppStore` constructor.

### 3.3 Charts

All charts are pure renderers of `Vitals`; no chart owns data.

```mermaid
graph LR
    HR["Vitals.hrHistory (List<int>)"] --> SH["SparkBars (TodayScreen)"]
    HR --> TC["TrendChart + _LinePainter<br/>(InsightsScreen, DetailScreen, VitalsDetailScreen)"]
    D["Vitals.days (List<DayRecord>)"] --> SC["StepsChart + _BarPainter"]
    D --> MET["IosType.metric figures"]
    SL["Vitals.sleep (List<SleepSession>)"] --> ST["_SleepTimelinePainter (SleepDetailScreen)"]
    SL --> TC
    R["Vitals + stepGoal"] --> AR["_ActivityRingsPainter (ActivityRingsScreen)"]
    BAT["Vitals.battery"] --> BR["BatteryRing + _RingPainter"]
```

Path: `BandReading` → `AppStore._onReading` → `Vitals` → `AnimatedBuilder(animation: store)`
in `_H59AppState.build` → screen `build` → `ui.dart` widget → `CustomPainter`.
`InsightsScreen._values` and `DetailScreen` switch on a metric string to select the
series; empty series fall back to placeholder literals (e.g. `[60, 62, 59, 64, 61, 63]`
in `InsightsScreen._values`), which is why charts can look populated without a band.

---

## 4. Class responsibility table (every `lib/*.dart` file)

### `lib/main.dart` — entry point, theme, shell, navigation

| Symbol | Responsibility |
|---|---|
| `main()` | `WidgetsFlutterBinding.ensureInitialized()`, status-bar style, `AppPersistence.init()`, `runApp(H59App(...))`. |
| `H59App` / `_H59AppState` | Root `StatefulWidget`. Holds the single `AppStore`; `static const bool demoMode = false` selects `BleBandSource()` vs the demo ticker. Wraps `CupertinoApp` in `AnimatedBuilder(animation: store)`. Chooses `OnboardingScreen` vs `AppShell` from `store.onboarded`. The theme is forced to `Brightness.light` — the brief fixes a white canvas with black text, so no appearance setting exists. |
| `AppShell` / `_AppShellState` | Five-tab `IndexedStack` (Today, Insights, Track, Band, Settings) + `FloatingTabBar` + `ToastPill`. Owns `_index`, one `AiReportStore`, and the `PushApi.events` subscription. `_openMetric` pushes `DetailScreen`; `_openFeature` routes 12 string keys to feature screens; `_openFocus` shows a Cupertino dialog. Starts/stops `PushApi` in `initState`/`dispose`. |

### `lib/models.dart` — domain data and demo seed

| Symbol | Responsibility |
|---|---|
| `DayRecord` | One day (`date`, `steps`, `activeMinutes`, `distanceKm`) plus `goalFraction`. |
| `SleepSession` | One night; derived `lightMinutes` and `durationLabel`. |
| `Vitals` | Mutable aggregate: `heartRate`, `steps`, `battery`, `charging`, `lastSyncAt`, `hrHistory`, `days`, `sleep`, `deviceName`, `firmware`, `restingHr`, `spo2`, `latestRriMs`; derived `lastSleep`, `totalWeekSteps`, `averageWeekSteps`, `bestDaySteps`. |
| `buildDemoVitals()` | Deterministic 7-day step/sleep arrays and a 60-point HR trace. Used only when `source == null && demo && no cached HealthSnapshot`. |

### `lib/store.dart` — single source of truth

| Symbol | Responsibility |
|---|---|
| `AppStore extends ChangeNotifier` | Owns all shared state: `vitals`, `stepGoal`, `haptics`, `autoSync`, `syncIntervalMinutes`, `retentionDays`, `hrAlerts`, `reminders`, `quietHours`, `onboarded`, `connected`, `connecting`, `syncing`, `toast`, `lastError`. The theme is fixed to light, so there is no appearance setting. Hydrates from `AppPersistence`, subscribes to `BandSource.status`/`readings`, runs the 3 s `_tick()` only when there is no source. Actions: `connect()`, `disconnect()`, `sync()`, `tap()`, `setStepGoal`, `setHaptics`, `setAutoSync`, `setSyncIntervalMinutes`, `setRetentionDays`, `setHrAlerts`, `setReminders`, `setQuietHours`, `finishOnboarding()`, `restartOnboarding()`, `persistVitals()`, `clearToast()` (used by the 4 s toast timer), `addDemoWorkout()`, `showMessage()`. `_emit()` is the only `notifyListeners()` call site. |

### `lib/ble.dart` — real BLE transport

| Symbol | Responsibility |
|---|---|
| `kService`, `kWrite`, `kNotify`, `kSppService`, `kSppNotify`, `kSppWrite` | GATT UUID constants (NUS + bc SPP). `kSppWrite` is declared but not used. |
| `BandLinkState` | Link FSM: `idle, scanning, connecting, connected, disconnecting, error`. |
| `BandStatus` | `{state, detail}` status event; `detail` becomes a toast. |
| `BandReading` | Nullable decoded reading: `heartRate`, `rriMs`, `battery`, `charging`, `hrBatch`, `steps`, `firmware`. |
| `BandSource` (abstract) | Transport seam: `status`, `readings`, `connect`, `disconnect`, `startLiveHr`, `stopHr`, `sync`, `dispose`. |
| `BleBandSource` | Implements `BandSource`. Scans by service UUID (strongest RSSI), connects with MTU 247, discovers `_tx/_rx/_sppRx`, subscribes to notifications, sends time/battery/steps, runs live HR polling, owns `H59FrameDecoder` + CRC-checked `BcFrameDecoder`, implements `sync()` as a fire-and-collect sequence, and tears everything down on disconnect/dispose. `_send()` writes with `withoutResponse: c.properties.writeWithoutResponse`. |

### `lib/protocol.dart` — pure wire codec (no Flutter imports)

| Symbol | Responsibility |
|---|---|
| UUID/opcode constants | `nus*Uuid`, `bc*Uuid`, `bcMagic/bcLogin/bcInit/bcSleep/bcSpo2`, `cmd*H59` (setTime 1, battery 3, sleepHistory 13, hrHistory 21, hrLog 22, stress 55, hrv 57, steps 67, realtime 105/106). |
| `OpenH59Rt` | Real-time type ids: `heartRate=1, bloodPressure=2, spo2=3, stress=8, hrv=10`. |
| `openH59Checksum`, `crc16Modbus`, `byteToBcd`, `bcdToDec`, `uint32Le`, `h59Hex` | Checksum/encoding primitives (sum-15, MODBUS 0xA001, BCD, LE u32, debug hex). |
| `makeH59Packet`, `h59FrameLength=16`, `h59MaxPayload=14` | 16-byte `[cmd][payload..14][checksum]` builder. |
| `H59FrameDecoder` | Resynchronising 16-byte NUS frame reassembler with `add()`/`clear()`. |
| `bcFrame`, `BcFrame`, `parseBcFrame`, `BcFrameDecoder` | `[BC][type][len u16][crc16 u16][body]` framing; decoder searches for magic, supports `verifyCrc`. |
| `h59MidnightForOffset`, `h59BandTimestampForDay` | Host-local midnight / "naive midnight" timestamp anchoring. |
| `BpResult`, `DeviceCapabilities`, `BatteryStatus`, `RealtimeSample` | Typed command responses. |
| `HrSample`, `SlotSample`, `StepSample`, `Spo2Hour`, `SleepDayRaw`, `SleepSegment`, `SleepDetail` | Typed history records; `SleepDetail.totals()` aggregates stage minutes. |
| Pure builders | `buildSetTimePacket`, `buildStartMeasurePacket`, `buildStopMeasurePacket`, `buildHrHistoryPacket`, `buildSlotHistoryPacket`, `buildStepsPacket`, `buildSleepHistoryPacket`, `bcLoginBody`, `buildBcLoginFrames`, `buildSpo2Packet`, `buildSleepNightsPacket`. |
| Pure parsers | `parseCapabilities`, `parseBattery`, `parseRealtimeSample`, `medianInt`, `summarizeScalarMeasure`, `summarizeBpMeasure`, `parseHrHistory`, `parseSlotHistory`, `parseStepsHistory`, `parseSleepHistory`, `parseSpo2History`, `parseSleepBlob`. |
| Converters | `toDayRecords(Iterable<StepSample>)`, `toSleepSession(SleepDetail)` → `models.dart` types. |
| `OpenH59Protocol` | Stateless facade: `setTime`, `battery`, `setHrLogging`, `readHrLogging`, `startMeasure`, `stopMeasure`, `requestHrHistory`, `requestStressHistory`, `requestHrvHistory`, `requestSteps`, `requestSleepHistory`, `bindBcChannel`, `requestSpo2History`, `requestSleepNights`, and matching `parse*Response` methods. |
| `AiBpSample`, `AiSamples`, `AiSummary` | Aggregated AI input (per-day maps, `AiSamples.fromProtocol`) and the ready prompt string with day-window metadata. |
| `buildAiSummary(AiSamples)` | Port of the OpenH59 `index.php` AI prompt: 6-month window, 7-day CSV detail, 5th/95th-percentile robust edges via `_robustEdge`, Italian prompt text. `_Agg` is its internal accumulator. |

### `lib/persistence.dart` — versioned on-device cache

| Symbol | Responsibility |
|---|---|
| `persistenceSchemaVersion = 1` | Bumped when the JSON shape changes. |
| `PersistedDay`, `PersistedSleep` | Explicit JSON DTOs with `toJson`/`fromJson`. |
| `HealthSnapshot` | Full band cache DTO (HR, steps, battery, HR history, days, sleep, SpO₂, stress, HRV, temperature, resting HR). |
| `AppPersistence` | `init()` loads/validates settings + health and checks schema; synchronous getters; best-effort `save*` setters that write memory first; `loadHealthData()`, `saveHealthData()`, `clearAll()`, `_checkVersion()`, `_migrate()`. Falls back to memory-only (`usingFallback`) on platform failure. |
| `decodeBlob`, `readInt`, `readDouble`, `readBool`, `readString`, `readDate`, `readIntList`, `readDays`, `readSleep` | Defensive JSON readers: bad fields fall back rather than throw. |

Keys: `h59.settings`, `h59.health`, `h59.schemaVersion`. AI reports use a separate
`h59.aiReports` key owned by `SharedPreferencesAiReportStorage`.

### `lib/ai.dart` — opt-in Gemini client

| Symbol | Responsibility |
|---|---|
| `HealthReport` | Typed output: `quickSummary`, `fullAnalysis`, `recommendations`, `generatedAt`; `toJson()`. |
| `AiFailureReason` | Typed failure taxonomy (`optInRequired`, `missingKey`, `invalidKey`, `permissionDenied`, `modelNotFound`, `rateLimited`, `serverError`, `network`, `badResponse`, `cancelled`, `unknown`). |
| `AiException`, `AiCancelledException` | Throwing path of `analyze()`. |
| `AiResult`, `AiSuccess`, `AiUnavailable` | Sealed result path of `analyzeSafe()`; `AiUnavailable.displayMessage` maps reasons to user-facing text. |
| `AiConfig` | Model/base URL (`gemini-3-flash`, v1beta), key from `GEMINI_API_KEY` dart-define or runtime setter, `enabled` opt-in flag, `generateContentEndpoint`. `toString()` hides the key. |
| `AiCancelToken` | Per-request cancellation: closes the bound `http.Client` to abort the socket. |
| `GeminiHealthAi` | `buildHealthPrompt(summary)`, `analyze()` (POST with `x-goog-api-key`, structured-output schema, 60 s timeout), `analyzeSafe()`, `_parseResponse`, `_parseModelText`, `_readableGoogleError`, `_reasonForStatus`, code-fence stripping, plain-text fallback. Privacy invariant: only the supplied summary leaves the device. |

### `lib/push.dart` — Dart facade over the native capture plugin

| Symbol | Responsibility |
|---|---|
| `PushType` | Numeric type bytes mirrored from Kotlin `PushTypes` (`call=0x00` … `other=0x0e`). |
| `PushKind`, `PushEvent`, `PushStatus` | Metadata-only event/status DTOs with `fromMap()` factories; no text fields. |
| `PushApi` | Static facade over `MethodChannel('com.h59.h59/push')` and `EventChannel('com.h59.h59/push_events')`: `isSupported`, `events`, `status()`, `hasNotificationAccess()`, `openNotificationSettings()` (`openNotificationAccessSettings()` alias), `start()`, `stop()`, `setCategoryEnabled(type, {enabled})`, `sendQuickReply(number, text)`. Every method is a graceful no-op off-Android or when the plugin is missing. |

### `lib/theme.dart` — design tokens

| Symbol | Responsibility |
|---|---|
| `kFont = 'Inter'`, `adaptive()` | Font family and light/dark colour resolution helper. |
| `IosColor` | Semantic surfaces/labels, system tints, soft washes, translucent bars. |
| `IosType` | Apple HIG type ramp, including `metric`/`metricSmall` with tabular figures. |
| `IosSpace`, `IosRadius` | Spacing and radius constants. |

### `lib/ui.dart` — reusable Cupertino widgets and charts

| Symbol | Responsibility |
|---|---|
| `IosPage` | Borderless `CustomScrollView` + `CupertinoSliverNavigationBar`, bottom inset for the floating bar. |
| `IosSection`, `IosRow` | Borderless section header/content and hairline-separated rows. |
| `MetricCard`, `SparkBars` | Data-forward metric tile and mini bar sparkline. |
| `IosButton` | Primary filled pill button. |
| `TrendChart` / `_LinePainter` | Smoothed line chart with labels. |
| `StepsChart` / `_BarPainter` | Seven-day step bars against a goal. |
| `BatteryRing` / `_RingPainter` | Circular battery gauge. |
| `FloatingTabBar` | Floating five-item tab bar with `bottomInset`. |
| `ToastPill` | Bottom toast surface for `store.toast`. |

### `lib/onboarding.dart` — first-run flow

| Symbol | Responsibility |
|---|---|
| `OnboardingScreen` / `_OnboardingScreenState` | Four-step `PageView` with progress dots, `Skip`, `Continue`/`Get started` → `store.finishOnboarding()`. |
| `_Step`, `_OnboardingPage` | Step description record and its rendered page (includes a scanning indicator on the "Find your band" step). |

### `lib/screens.dart` — primary tab surfaces

| Symbol | Responsibility |
|---|---|
| `TodayScreen` | Favorites cards, Highlights with `StepsChart`, Quick actions, Connect/Sync buttons, `_relative(lastSyncAt)`. |
| `InsightsScreen` / `_InsightsScreenState` | Metric/range segmented controls, `TrendChart`, statistics, static insight text, opt-in AI report dialog via `GeminiHealthAi.analyzeSafe()`. |
| `TrackScreen` | Add-data and Explore rows; forwards `onFeature` keys (`sleep`, `sport`, `rings`, `alarms`, `vitals`, `find`, `data`). |
| `BandScreen` | Connection status, `BatteryRing`, firmware/connection rows, Connect/Disconnect and Sync. |
| `SettingsScreen` | Step goal, auto-sync/HR-alert/haptics/reminders/quiet-hours switches, privacy, Advanced feature rows and `PushApi.openNotificationSettings()`. The UI is always light/white. |
| `DetailScreen` | Per-metric detail (Heart rate, Steps, Sleep, default battery) with `TrendChart` and source/last-sync rows. |
| Helpers | `_num`, `_dayLetter`, `_relative`, `_kNoData`. |

### `lib/features.dart` — feature family screens and AI adapters

| Symbol | Responsibility |
|---|---|
| `kNoData`, `_num`, `_relativeSync`, `_durationLabel`, `_minutesLabel`, `_hm` | Honest placeholders and formatters. |
| `_SwitchRow`, `_SliderRow`, `_Footnote`, `_PillSelector`, `_StringPickerSheet`, `_confirm` | Shared controls. |
| `_VitalSpec`, `VitalsDetailScreen` | Nine-vital selector; only HR and SpO₂ have values, others show `kNoData`; HRV shows `latestRriMs` when present. |
| `SleepDetailScreen`, `_SleepTimelinePainter` | Sleep duration/stage breakdown and canvas timeline. |
| `kSportTypes` | Static `Map<int, String>` of the 176 vendor sport ids, kept in Dart so no vendor strings are needed at runtime. |
| `SportScreen` | 176 coded sport types from `kSportTypes`, phone-clock stopwatch; distance/calories/route stay `kNoData`. |
| `_Alarm`, `AlarmsScreen`, `_AlarmEditor` | Local alarm CRUD UI with repeat mask; not sent to the band. |
| `FindBandScreen`, `_FindPulsePainter` | Animated locate UI; message distinguishes connected vs not connected. |
| `DeviceSettingsScreen` | Intervals/reminders/power/calibration controls (UI-level). |
| `DataScreen` | Sync status, retention picker, export/import hooks, Health Connect/Strava marked "Not connected". |
| `HealthAiOutcome`, `HealthAiService`, `StubHealthAiService`, `GeminiHealthAiService` | Provider seam: safe default returns "not configured"; Gemini adapter calls `analyzeSafe()` and maps `AiResult` → `HealthAiOutcome`. |
| `AiInsightsScreen` | Explicit opt-in switch, `_summary()` from `Vitals`, `_generate()` through the injected service (default stub). |
| `ActivityRingsScreen`, `_ActivityRingsPainter` | Move/Exercise/Stand rings derived from `Vitals` + `stepGoal`. |
| `_PermissionExplainer`, `OnboardingPermissionsScreen` | Static permission guide rows (Bluetooth required; rest optional). |

### `lib/data_features.dart` — export/import, AI prompt adaptation, report cache

| Symbol | Responsibility |
|---|---|
| `healthExportSchemaVersion`, `healthExportKind`, `buildExportFilename()` | Version marker, marker string, UTC-stamped filename. |
| `HealthExporter` | `toJsonMap`, `exportJson`, `exportJsonBytes`, `exportCsv`, `exportCsvBytes`; HR CSV rows use an index, never invented timestamps. |
| `ImportResult`, `ImportSuccess`, `ImportFailure` | Sealed import outcome; `warnings` lists skipped bad records. |
| `HealthImporter` | Strict `importBytes`/`importJson`: marker + schema gate, container-type checks, per-record validation, no fabricated values. |
| `AiPromptResult`, `AiPromptReady`, `AiPromptBlocked` | Opt-in gate result for prompt building. |
| `AiSummaryBuilder` | `build()`, `buildPrompt()`, `samplesFromVitals()` → `AiSamples`; adds a caveat note for calories/awake-sleep that the band does not report. |
| `SavedAiReport`, `AiReportStorage`, `MemoryAiReportStorage`, `SharedPreferencesAiReportStorage` | Report DTO and storage seam; memory fallback and dedicated `h59.aiReports` key. |
| `AiReportStore` | `init`, `reload`, `save`, `clear`, newest-first `history` (`maxHistory = 20`), corrupt-blob tolerance. |
| `DataManagementScreen`, `_ImportDialog` | Export JSON/CSV preview, paste-JSON import, report history; callbacks `onExport`/`onImported` are optional injection points. |

### `lib/ecg.dart`, `lib/gps_tracking.dart`, `lib/health_connect.dart`, `lib/logging.dart`

- `ecg.dart` — pure RMSSD/SDNN maths and honest risk states; no wire format, so acquisition is blocked.
- `gps_tracking.dart` — native foreground-service bridge, TCX export, real fixes only.
- `health_connect.dart` — opt-in write-only export with pure row mapping and client record IDs.
- `logging.dart` — persisted manual workout/water/sleep/mindfulness entries.

### `lib/device_features.dart` — device-control builders, OTA/watchface seams

| Symbol | Responsibility |
|---|---|
| `DeviceCmd`, `MusicAction`, `PushType`, `TouchApp` | Recovered command keys and action/app type constants. |
| `ProtocolConfidence`, `DeviceFeatureSpec` | Honesty metadata: `verified` / `inferred` / `stub` per builder, exposed in `DeviceControl.specs`. |
| `DeviceControl` | Pure frame builders: `reboot`, `factoryReset`, `setTime`, `readCapabilities`, `set24Hour`, `setBrightness`, `setBatterySaver`, `findBand`, camera flow, music, `pushNotification` (text gated by `allowNotificationText`), `setAlarm`/`clearAlarm`, reminders, HR interval/alerts, touch config, `closeBluetooth`; `powerOff()` deliberately throws `UnsupportedError`. |
| `WeatherDay`, `WeatherSync` | Weather forecast frame builders. |
| `BandContact`, `ContactsSync` | Contact frame builders with `allowContactSync`/`allowText` gates; quick-SMS refuses text without opt-in. |
| `DfuStep`, `OtaState`, `DfuResult`, `OtaProgress` | DFU state machine vocabulary. |
| `DfuPlatform`, `StubDfuPlatform`, `MethodChannelDfuPlatform` | Vendor DFU seam; stub reports "not yet connected"; channel variant uses `h59/dfu` + `h59/dfu/progress`. |
| `OtaManager` | Sequenced `start()` over all `DfuStep`s, 30 % battery guard, progress stream, advisory `cancel()`, best-effort cleanup. |
| `WatchfaceInfo`, `WatchfaceResult`, `WatchfacePlatform`, `StubWatchfacePlatform`, `MethodChannelWatchfacePlatform`, `WatchfaceManager` | Watchface list/apply/delete seam (`h59/watchface`) plus pure command builders `buildListCommand`, `buildApplyCommand`, `buildDeleteCommand`. |
| `_ControlSwitch`, `_ControlSlider`, `DeviceControlScreen` | UI over the builders; `onCommand` callback is the only real send path, otherwise shows "not wired to a band in this build". `_SliverExt` is a small sliver helper. |

### Native classes (Android, for completeness)

| File / class | Responsibility |
|---|---|
| `MainActivity.kt` / `MainActivity` | Registers `NotificationPushPlugin` once per Flutter engine. |
| `NotificationPushPlugin.kt` / `NotificationPushPlugin` | Implements `MethodChannel` + `EventChannel` + `ActivityAware`; handles `getStatus`, `hasNotificationAccess`, `openNotificationSettings`, `start`, `stop`, `setCategoryEnabled`, `sendQuickReply`; opens API-30+ listener detail screen with list fallback. |
| `H59NotificationListenerService.kt` | System-bound listener; filters own/group/ongoing notifications, 1 s LRU debounce, DND metadata flag, maps package → type, emits metadata, buzzes via `PushHaptics`; starts `CallMonitor`. |
| `CallMonitor.kt` | Phone-state FSM (ringing/offhook/idle), emits metadata (never `EXTRA_INCOMING_NUMBER`), buzzes call/phone-action types. |
| `XPhoneStateReceiver.kt` | Runtime `PHONE_STATE` receiver → `CallMonitor.onState`. |
| `SmsReceiver.kt` | Detects `SMS_RECEIVED` via `"pdus"` presence only; never decodes message bodies. |
| `BootReceiver.kt` | `ACTION_BOOT_COMPLETED` → `NotificationListenerService.requestRebind`. |
| `BandHapticBridge.kt` / `HapticPayload`, `BandHaptics`, `QrBandHapticBridge`, `PushHaptics` | Single haptic funnel with the constant `"h59"` payload invariant. `H59Application` installs the AAR-backed bridge; delivery is unverified on-wrist. |
| `PushTypes.kt` / `PushTypes`, `PackageTypeMapper` | Numeric type constants, stable labels, on-device-only package mapping. |
| `CategoryPrefs.kt` | Per-category haptic switches in `h59_push_prefs`; no event data stored. |
| `PushPermissions.kt`, `PushState.kt` | Permission checks; volatile master-enable and listener-bound flags. |

---

## 5. State ownership and notification flow

### 5.1 Who owns what

| State | Owner | Writers | Readers |
|---|---|---|---|
| `Vitals` and all derived metrics | `AppStore._vitals` | `AppStore` constructor (cache/demo), `_onReading`, `_tick`, `sync()` (`lastSyncAt`) | Every screen via `store.vitals` |
| Settings (`stepGoal`, `haptics`, `autoSync`, `syncIntervalMinutes`, `retentionDays`, `hrAlerts`, `reminders`, `quietHours`, `onboarded`) | `AppStore` fields | `set*` methods → `AppPersistence.save*` | `SettingsScreen`, `H59App`, `DataScreen` |
| Link flags (`connected`, `connecting`, `syncing`) | `AppStore` | `connect`/`disconnect`/`sync`, `_onStatus` | Today/Band/Inserts screens |
| `toast` | `AppStore._toast` | `_onStatus`, `sync`, `connect`, `disconnect`, `showMessage`, `addDemoWorkout` | `AppShell` → `ToastPill` |
| BLE link FSM (`BandLinkState`) | `BleBandSource._state` | `connect`, `_connect`, disconnect listener, `dispose` | Emitted as `BandStatus` → `AppStore._onStatus` |
| AI report history | `AiReportStore._history` | `save`, `reload`, `clear` | `DataManagementScreen` |
| Widget-local UI state (`_index`, `_metric`, `_range`, `_selected`, `_running`, `_elapsed`, `_optedIn`, dialog text, etc.) | Individual `State` objects | Their own callbacks | Their own `build` |
| Native capture state (`PushState.enabled/connected`, `CategoryPrefs`) | Kotlin process singletons | `NotificationPushPlugin`, `H59NotificationListenerService`, `CallMonitor` | `getStatus`, haptic decisions |

### 5.2 Notification flow

```mermaid
graph LR
    A["BleBandSource._status / _readings<br/>broadcast StreamControllers"] --> B["AppStore._statusSub / _readingSub"]
    C["AppStore actions + setters + _tick"] --> D["AppStore._emit()"]
    B --> D
    D --> E["notifyListeners()"]
    E --> F["AnimatedBuilder(animation: store)<br/>in _H59AppState.build"]
    F --> G["CupertinoApp + AppShell rebuild"]
    G --> H["Screens read store.vitals / flags"]
    I["Android PushEventBus"] --> J["EventChannel com.h59.h59/push_events"]
    K --> L["AppShell._pushSub -> store.showMessage(Notification received - band buzz not confirmed)"]
    L --> D
    M["OtaManager._controller"] --> N["DeviceControlScreen._otaSub → _otaStatus"]
    O["AiReportStore.save"] --> P["DataManagementScreen.history"]
```

Important: `notifyListeners()` rebuilds the entire widget subtree under `H59App`;
there is no selector/fine-grained rebuild. `AppPersistence` writes do not notify —
the corresponding `AppStore` setter calls `_emit()` itself. `showMessage()` starts a 4 s timer that calls `clearToast()`, so toasts auto-clear; the timer is cancelled in `dispose()`.



---

## 6. Stream and channel contracts

### 6.1 BLE streams (`ble.dart`)

| Contract | Shape |
|---|---|
| `BandSource.status` | `Stream<BandStatus>`; `BandStatus(BandLinkState state, [String? detail])`. Emitted on scanning → connecting → connected → idle/error/disconnecting. `detail` is surfaced as a toast by `AppStore._onStatus`. |
| `BandSource.readings` | `Stream<BandReading>`; all fields nullable (`heartRate`, `rriMs`, `battery`, `charging`, `hrBatch`, `steps`, `firmware`). Null means "no new value". |
| NUS write | `6e400002-b5a3-f393-e0a9-e50e24dcca9e` (`_tx`); 16-byte frames from `makeH59Packet`; `writeWithoutResponse` honoured. |
| NUS notify | `6e400003-b5a3-f393-e0a9-e50e24dcca9e` (`_rx`) → `H59FrameDecoder.add` → `_onFrame`: `parseBatteryResponse`, then `parseRealtimeResponse(f, OpenH59Rt.heartRate)` with acceptance gate `0 < hr < 220`. |
| bc SPP notify | `de5bf729-d711-4e47-af26-65e3012a5dc7` (`_sppRx`) → `BcFrameDecoder(verifyCrc: true)` → `_onBc`: `bcSpo2 (0x2A)` → `parseSpo2Response` → `BandReading(hrBatch: hours.map((h) => h.max))`; `bcSleep (0x27)` → `parseSleepBlobResponse` (debug only). |
| bc SPP write | `de5bf72a-…` is declared as `kSppWrite`/`bcWriteUuid` but **no write characteristic is discovered or used**; bc frames are written on NUS TX. |
| Live HR re-arm | `_hrPoll` every 5 s re-sends `startMeasure(OpenH59Rt.heartRate)`; `stopHr()` cancels it and sends stop + `setHrLogging(false)`. |

Wire constants: 16-byte NUS frame `[cmd][payload ≤14][checksum=sum(first 15)&0xFF]`;
bc frame `BC | type | len(u16 LE) | crc16-modbus(body)(u16 LE) | body`.

### 6.2 Push MethodChannel — `com.h59.h59/push`

| Method | Arguments | Return | Native behaviour |
|---|---|---|---|
| `getStatus` | — | `Map`: `notificationAccess`, `phoneGranted`, `smsGranted`, `sendSmsGranted`, `listenerConnected`, `enabled` | Reads listener access + `PushPermissions` + `PushState`. `PushStatus.fromMap` defaults `enabled` to true when absent. |
| `hasNotificationAccess` | — | `bool` | `NotificationManager.isNotificationListenerAccessGranted` (API 26+) or secure setting fallback. |
| `openNotificationSettings` / `openNotificationAccessSettings` | — | `bool` | Opens listener detail settings (API 30+) with list fallback. |
| `start` | — | `true` | `PushState.enabled = true`, `CallMonitor.start(ctx)`. |
| `stop` | — | `true` | `PushState.enabled = false` (metadata mirroring continues). |
| `setCategoryEnabled` | `type: Int`, `enabled: Boolean` | `null` | `CategoryPrefs.setEnabled` + `BandHaptics.impl.setCategoryEnabled`. |
| `sendQuickReply` | `number: String`, `text: String` | `bool` / error `BAD_ARGS`, `NO_SEND_SMS`, `SMS_FAILED` | `SmsManager.sendTextMessage` on the phone; text is never pushed to the band. |

Dart side wraps `MissingPluginException`/`PlatformException` into safe defaults;
every method is a no-op when `Platform.isAndroid` is false.

### 6.3 Push EventChannel — `com.h59.h59/push_events`

`PushApi.events` maps each map to `PushEvent.fromMap`. Emitted maps (metadata only):

| `kind` | Fields | Emitter |
|---|---|---|
| `listener` | `kind`, `state: "connected"|"disconnected"`, `ts` | `H59NotificationListenerService.onListenerConnected/onListenerDisconnected` |
| `notification` | `kind`, `type: Int`, `source: String` (stable label), `ts`, `dnd: Boolean` | `H59NotificationListenerService.onNotificationPosted` |
| `call` | `kind`, `state: "ringing"|"offhook"|"idle"`, `ts` | `CallMonitor.onState` |
| `sms` | `kind`, `ts` | `SmsReceiver.onReceive` |

`PushEvent.kind` falls back to `PushKind.notification` for unknown strings. Events
are buffered up to 128 in `PushEventBus` until a Dart listener attaches.

### 6.4 Declared-but-unimplemented channels

| Channel | Dart owner | Native implementation | Effective behaviour |
|---|---|---|---|
| `h59/dfu` | `MethodChannelDfuPlatform` methods `dfu.initCallback`, `dfu.switchToOta`, `dfu.checkFile`, `dfu.start`, `dfu.sendPacket`, `dfu.check`, `dfu.endAndRelease` | none | `MissingPluginException` → `DfuResult.failure` with `StubDfuPlatform.reason` |
| `h59/dfu/progress` | `MethodChannelDfuPlatform.events` (`state`, `step`, `percent`, `message`) | none | no events |
| `h59/watchface` | `watchface.list`, `watchface.apply`, `watchface.delete` | none | `MissingPluginException` → `WatchfaceResult.failure` |

Default managers use `StubDfuPlatform`/`StubWatchfacePlatform`, so the UI reports
"not yet connected" rather than claiming success. There is **no** Dart-side BLE
MethodChannel: BLE goes entirely through `flutter_blue_plus`.

### 6.5 Android manifest contract

Permissions: legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` (≤30), `BLUETOOTH_SCAN`
(`neverForLocation`), `BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE`,
`ACCESS_FINE_LOCATION` (≤30), `POST_NOTIFICATIONS`, `READ_PHONE_STATE`,
`RECEIVE_SMS`, `SEND_SMS`, `ACCESS_NOTIFICATION_POLICY`, `VIBRATE`,
`RECEIVE_BOOT_COMPLETED`. **Deliberately absent:** `READ_SMS`, `READ_CALL_LOG`,
`CALL_PHONE`. Components: `.MainActivity` (launcher, `singleTop`),
`.push.H59NotificationListenerService` (bound with
`BIND_NOTIFICATION_LISTENER_SERVICE`, filters `conversations|alerting`, disables
`ongoing|silent`), `XPhoneStateReceiver`, `SmsReceiver`, `BootReceiver`. `<queries>`
covers `PROCESS_TEXT` and `SMS_DELIVER` for quick-reply visibility.
`android.hardware.bluetooth_le` required; telephony optional. `INTERNET` is added
only by `src/debug/AndroidManifest.xml` for Flutter tooling.

---

## 7. Threading and isolation concerns

- **One Dart isolate.** No `Isolate`, `compute`, or background service is used.
  All BLE callbacks, HTTP completion, timers and `notifyListeners()` run on the UI
  isolate. Long synchronous protocol parsing (e.g. `buildAiSummary`, large bc blob
  parsing) would jank the UI; current inputs are small.
- **Platform callbacks.** `flutter_blue_plus` delivers scan results, connection
  state and characteristic notifications onto the Dart event loop via its binary
  messenger. `BleBandSource` fans them out through broadcast `StreamController`s.
- **Timers.** `AppStore._tick` (3 s, demo only), `BleBandSource._hrPoll` (5 s),
  `SportScreen._ticker` (1 s), plus `Future.delayed` in `connect()` (16 s),
  `sync()` (1.2 s), `stopHr()` (400 ms), `FindBandScreen` (2 s). All are cancelled
  in the owning widget/source's `dispose()` except where noted.
- **Blocking waits.** `BleBandSource.connect()` awaits a fixed 16 s before falling
  back to `FlutterBluePlus.lastScanResults`; the UI stays responsive but the
  "Connecting" state can linger.
- **Network.** `GeminiHealthAi.analyze()` uses a per-request `http.Client` with a
  60 s `.timeout()`. `AiCancelToken.cancel()` closes that client so cancellation
  is prompt; `analyze()` re-checks cancellation after I/O and prefers cancellation
  over transport errors.
- **Native threading.** `BroadcastReceiver.onReceive` runs on the Android main
  thread (keep work short — current receivers only emit metadata). Notification
  listener callbacks arrive on a binder thread. `PushState.enabled/connected`,
  `CallMonitor.last` and `BandHaptics.impl` are `@Volatile`. `PushEventBus` guards
  its `AtomicReference<EventSink>` + bounded `ArrayDeque` with `synchronized`;
  `attach()` flushes buffered events. `CategoryPrefs` uses `SharedPreferences.apply()`
  (async disk write).
- **Isolation boundary.** Native → Dart is one-way for events; Dart → native is
  one-way method calls. There is no shared memory across the boundary.
- **Concurrency guards.** `BleBandSource` uses `_state`, `_liveHr` and `_stopping`
  flags to avoid duplicate scans/streams/stops; `AppStore` guards with `_connected`,
  `_connecting`, `_syncing`; `OtaManager` uses `_running`.

---

## 8. Dependencies and why each exists

| Dependency | Version (pubspec) | Why it exists |
|---|---|---|
| `flutter` (sdk) | — | Flutter framework, `cupertino.dart`, `foundation.dart` (`ChangeNotifier`), `services.dart` (channels, haptics). |
| `cupertino_icons` | `^1.0.8` | The Cupertino icon set used throughout `screens.dart`, `features.dart`, `ui.dart`. |
| `flutter_blue_plus` | `^2.3.15` | Only BLE path: scan/connect/GATT discovery, MTU 247, notify subscriptions, writes, connection-state streams. |
| `http` | `^1.2.0` | Gemini `generateContent` POST and per-request client/cancellation in `ai.dart`. |
| `shared_preferences` | `^2.5.5` | All local persistence: `h59.settings`, `h59.health`, and AI reports via `SharedPreferencesAiReportStorage`. Injectable for tests. |
| `flutter_test` (dev) | sdk | Widget/unit tests (test/ folder present). |
| `flutter_lints` (dev) | `^5.0.0` | Static analysis rules from `analysis_options.yaml`. |

Not declared but present in the workspace: `qring_sdk_1.0.0.60.aar`, `SDKSample.zip`
and RE docs are reference material for the vendor protocol; no Kotlin code in this
app compiles against the AAR yet (see the commented `QrBandHapticBridge` in
`BandHapticBridge.kt`). `uses-material-design: false` and the Inter variable font
in `pubspec.yaml` implement the Apple-inspired typography strategy.

---

## 9. Failure modes

| Failure | Detection | Behaviour | User-visible result |
|---|---|---|---|
| No band found in 15 s scan | `_device == null` and empty `lastScanResults` | `_state = error`, `_emit('No band found — showing saved data')` | Toast; cached `Vitals` still shown |
| Scan throws | `catch` in `connect()` | `_emit('Scan failed: $e')` | Error toast |
| Vendor GATT characteristics missing | `_tx == null || _rx == null` | `StateError` → `catch` in `_connect` | `"Connect failed: Vendor GATT characteristics not found"` |
| Band disconnects | `d.connectionState` → disconnected | cancels HR poll/decoders, clears `_device`, `_state = idle` | Status pill goes grey; data remains |
| HR frame rejected | `accepted == false` or `hr <= 0 || hr >= 220` | frame logged via `debugPrint` only | No fabricated HR value |
| bc frame CRC mismatch | `BcFrameDecoder(verifyCrc: true)` | frame dropped | No bogus SpO₂ batch |
| Sync throws | `catch` in `AppStore.sync()` | toast `'Sync failed — showing saved data'`, `_syncing=false` in `finally` | Last successful cache retained |
| History parsers present but not routed | `ble.dart` never buffers `parseHrHistory`/`parseStepsHistory`/`parseSleepHistory` outputs | steps/days/sleep not refreshed by sync | Charts keep previous/cached data |
| SharedPreferences unavailable | `AppPersistence.init()` catch / `_writeBlob` catch | `usingFallback = true`, memory-only for session | Settings still work until restart |
| Stale/foreign schema | `_checkVersion()` compares `h59.schemaVersion` | older → `_migrate` (currently no-op); newer → `clearAll()` | Local cache dropped rather than crashing |
| Bad imported file | `HealthImporter.importJson` | `ImportFailure` or `ImportSuccess` with `warnings`; bad records skipped | Honest message; no invented values |
| AI not opted in / no key / bad key / quota | `AiException.reason` | `analyzeSafe()` → `AiUnavailable.displayMessage` | Dialog: "AI unavailable — …" |
| Non-JSON Gemini 200 | `_parseResponse` | plain-text fallback into `HealthReport` | Text shown, empty recommendations |
| AI request cancelled | `AiCancelToken.cancel()` | `AiCancelledException` → `AiUnavailable` | "AI analysis cancelled." |
| Push plugin missing / non-Android | `MissingPluginException` / `isSupported == false` | `PushApi` no-op defaults | Push screen rows do nothing |
| Notification permission denied | `hasNotificationAccess() == false` | no listener events, no haptics; settings row can open system page | Metadata mirror silent |
| Haptic bridge wired, delivery unverified | `QrBandHapticBridge` → `MessPushUtil.pushMsg` with constant payload | on-wrist buzz not yet observed | Dart reports "Notification received — band buzz not confirmed" |
| Runtime permission requests present in GPS path | `GpsPlugin.kt` requests location + POST_NOTIFICATIONS | other permissions still require Settings | Denial fails closed with a typed error |
| DFU/watchface vendor channels registered but unrun | `MainActivity.kt` registers both plugins | no charged-band OTA run yet | "not yet connected" status until verified |
| Device control frames written | `AppShell` passes `onCommand` → `store.sendRaw` | toasts gated on write acceptance | No band-side ACK exists for these opcodes |
| Export/import wired | `main.dart` passes `onExport` (clipboard), `onImported` (`replaceVitals`) | export awaited before toast | Imported data persists and is exported by the same screen |
| AI reports durable | `SharedPreferencesAiReportStorage` injected from `AppPersistence.prefs` | memory fallback when prefs unavailable | History survives restart |
| Missing metric | `kNoData = '—'` / `_kNoData` | placeholder instead of zero | Honest blank values |
| Sport is a local stopwatch | `WorkoutLog.shared` entry written on stop | no band/GPS metrics in that entry | Labelled "Local stopwatch" |
| Toast auto-clears | `AppStore.showMessage` starts a 4 s timer → `clearToast()` | previous toast is replaced | Minor UX artefact resolved |

---

## 10. Extension points

### 10.1 Adding a new metric (worked example: stress)

1. **Wire format** — `lib/protocol.dart`: add an opcode constant if needed (there is
   already `cmdStressHistoryH59 = 55`), a typed record (`SlotSample` can be reused),
   and a builder/parser (`buildSlotHistoryPacket`, `parseSlotHistory`,
   `OpenH59Protocol.requestStressHistory`, `parseSlotResponse`). Keep pure: no
   Flutter imports.
2. **Transport** — `lib/ble.dart`: add the field to `BandReading` (e.g. `List<int>? stressBatch`),
   route the response in `_onFrame` or `_onBc` (add a private buffer if replies are
   multi-packet, following the `H59FrameDecoder`/`BcFrameDecoder` pattern), and
   include a request in `BleBandSource.sync()`.
3. **Domain model** — `lib/models.dart`: add the field/series to `Vitals` and any
   derived getters.
4. **State** — `lib/store.dart`: extend `AppStore._onReading()` to write it,
   hydrate it from cache in the constructor, and map it in `persistVitals()`.
5. **Persistence** — `lib/persistence.dart`: add the field to `HealthSnapshot`,
   `toJson`/`fromJson`, and bump `persistenceSchemaVersion` (add a `_migrate` case
   if older installs must be upgraded). `data_features.dart` `HealthExporter`/
   `HealthImporter` must be updated in lockstep.
6. **UI** — `lib/features.dart`: add a `_VitalSpec` and `_value`/`_series` branch in
   `VitalsDetailScreen`; `lib/screens.dart`: add to `InsightsScreen._metrics`/`_values`
   and the `DetailScreen` switch; `lib/ui.dart`: reuse `MetricCard`, `TrendChart`,
   `SparkBars`. Use `kNoData` until real values arrive.
7. **AI (optional)** — `data_features.dart` `AiSummaryBuilder.samplesFromVitals`
   → `AiSamples`, and `protocol.dart` `buildAiSummary` columns. Never add a field
   the band does not report without a caveat note.
8. **Tests** — add a parser test in `test/` and a store test using a fake `BandSource`.

### 10.2 Adding a new screen

- **Tab-level screen:** add a widget to `lib/screens.dart`, insert it into the
  `IndexedStack` in `_AppShellState.build` (`main.dart`), and extend
  `FloatingTabBar` with the new item/count. Pass `store: widget.store`; read only
  through getters.
- **Feature screen:** add the widget to `lib/features.dart` (or a new `lib/*_features.dart`
  following `data_features.dart`/`device_features.dart`), add a `case '<key>'` in
  `AppShell._openFeature` (`main.dart`), and add an `IosRow` with
  `onTap: () => onFeature?.call('<key>')` in `TrackScreen` and/or `SettingsScreen`.
- **State/feedback:** inject `AppStore`; call `store.showMessage(...)` for toasts and
  `store.tap()` for haptics. Do not mutate `store.vitals` from a screen — add a
  store method instead.
- **Platform features:** mirror `PushApi` (`push.dart`): a static facade, a
  `Platform.isAndroid`/`isSupported` guard, `MissingPluginException`/`PlatformException`
  handling, and typed DTOs with `fromMap`. Define the channel name in both Dart and
  Kotlin and register the plugin in `MainActivity.configureFlutterEngine`.
- **Sending a frame:** reuse `DeviceControl`/`WatchfaceManager` builders and inject
  an `onCommand(Uint8List frame, String label)` callback (the seam already present
  in `DeviceControlScreen`) rather than talking to GATT from the widget.

### 10.3 Honest-data and demo behaviour map

| Area | Behaviour today |
|---|---|
| `main.dart` | `demoMode = false` → real `BleBandSource`. Setting it true uses the 3 s `_tick()` fake HR/steps and `buildDemoVitals()` when no cache exists. |
| `models.dart` | `buildDemoVitals()` is deterministic demo data explicitly documented as such. |
| `ble.dart` | Zero/null means "no new value"; HR gate rejects implausible readings; no synthetic samples are emitted. |
| `features.dart` / `screens.dart` | `kNoData`/`_kNoData = '—'` for HRV/BP/stress/temperature/UV/glucose, GPS workout fields, incremental cursor, pending changes. Chart fallbacks in `InsightsScreen._values` are demo-shaped but visibly generic. |
| Push pipeline | Metadata mirroring works; the AAR-backed haptic bridge is installed and verified to compile, but on-wrist delivery is not yet observed. |
| AI | Opt-in required twice (`AiConfig.enabled`, and `AiSummaryBuilder.enabled`); prompts forbid invented values; every failure yields a user-facing "AI unavailable" message. |
| Export/import | Versions, markers and per-record validation; bad items are skipped with warnings, never filled in. |
| Integrations | Health Connect, Strava, DFU and watchface channels report "not connected"/"not yet connected" instead of faking success. |

---

*End of document. Source of truth for every name above is the files listed in the
Scope section; when this document and the code disagree, the code wins.*
