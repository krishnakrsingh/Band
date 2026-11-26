# H59 Band Companion â€” Dart API Reference

Reference for every public class, enum, and top-level helper declared in `lib/*.dart`.
Grouped by module. Signatures are copied from the source; descriptions are intentionally
short. "Invariants" notes encode what the code guarantees (clamps, null fallbacks,
empty-collection behavior, privacy gates). This document is descriptive only â€” no app
source was changed.

## Table of contents

1. [Models & domain state (`models.dart`)](#1-models--domain-state-modelsdart)
   - [DayRecord](#dayrecord) Â· [SleepSession](#sleepsession) Â· [Vitals](#vitals) Â· [buildDemoVitals](#builddemovitals)
2. [Application state (`store.dart`)](#2-application-state-storedart)
   - [AppStore](#appstore)
3. [BLE transport (`ble.dart`)](#3-ble-transport-ble-dart)
   - [BandLinkState](#bandlinkstate) Â· [BandStatus](#bandstatus) Â· [BandReading](#bandreading) Â· [BandSource](#bandsource) Â· [BleBandSource](#blebandsource)
4. [OpenH59 wire protocol (`protocol.dart`)](#4-openh59-wire-protocol-protocoldart)
   - [Constants & enums](#constants--enums) Â· [Frame codecs](#frame-codecs) Â· [Parsed result types](#parsed-result-types) Â· [Command builders & parsers](#command-builders--parsers) Â· [OpenH59Protocol](#openh59protocol) Â· [AI summary types](#ai-summary-types)
5. [Persistence (`persistence.dart`)](#5-persistence-persistencedart)
   - [PersistedDay](#persistedday) Â· [PersistedSleep](#persistedsleep) Â· [HealthSnapshot](#healthsnapshot) Â· [AppPersistence](#apppersistence) Â· [JSON helpers](#json-helpers)
6. [Gemini health AI (`ai.dart`)](#6-gemini-health-ai-aidart)
   - [HealthReport](#healthreport) Â· [AiFailureReason](#aifailurereason) Â· [AiException / AiCancelledException](#aiexception--aicancelledexception) Â· [AiResult / AiSuccess / AiUnavailable](#airesult--aisuccess--aiunavailable) Â· [AiConfig](#aiconfig) Â· [AiCancelToken](#aicanceltoken) Â· [GeminiHealthAi](#geminihealthai)
7. [Push facade (`push.dart`)](#7-push-facade-pushdart)
   - [PushType](#pushtype) Â· [PushKind](#pushkind) Â· [PushEvent](#pushevent) Â· [PushStatus](#pushstatus) Â· [PushApi](#pushapi)
8. [Design system & UI primitives (`theme.dart`, `ui.dart`)](#8-design-system--ui-primitives)
   - [IosColor / IosType / IosSpace / IosRadius](#ioscolor--iostype--iosspace--iosradius) Â· [IosPage](#iospage) Â· [IosSection](#iossection) Â· [IosRow](#iosrow) Â· [MetricCard](#metriccard) Â· [SparkBars](#sparkbars) Â· [IosButton](#iosbutton) Â· [TrendChart](#trendchart) Â· [StepsChart](#stepschart) Â· [BatteryRing](#batteryring) Â· [FloatingTabBar](#floatingtabbar) Â· [ToastPill](#toastpill)
9. [App shell & onboarding (`main.dart`, `onboarding.dart`)](#9-app-shell--onboarding)
   - [main](#main) Â· [H59App](#h59app) Â· [AppShell](#appshell) Â· [OnboardingScreen](#onboardingscreen)
10. [Core screens (`screens.dart`)](#10-core-screens-screensdart)
    - [TodayScreen](#todayscreen) Â· [InsightsScreen](#insightsscreen) Â· [TrackScreen](#trackscreen) Â· [BandScreen](#bandscreen) Â· [SettingsScreen](#settingsscreen) Â· [DetailScreen](#detailscreen)
11. [Feature screens & AI UI (`features.dart`)](#11-feature-screens--ai-ui-featuresdart)
    - [VitalsDetailScreen](#vitalsdetailscreen) Â· [SleepDetailScreen](#sleepdetailscreen) Â· [SportScreen](#sportscreen) Â· [AlarmsScreen](#alarmsscreen) Â· [FindBandScreen](#findbandscreen) Â· [DeviceSettingsScreen](#devicesettingsscreen) Â· [DataScreen](#datascreen) Â· [HealthAiOutcome](#healthaioutcome) Â· [HealthAiService](#healthaiservice) Â· [StubHealthAiService](#stubhealthaiservice) Â· [GeminiHealthAiService](#geminihealthaiservice) Â· [AiInsightsScreen](#aiinsightsscreen) Â· [ActivityRingsScreen](#activityringsscreen) Â· [OnboardingPermissionsScreen](#onboardingpermissionsscreen)
12. [Device control features (`device_features.dart`)](#12-device-control-features-device_featuresdart)
    - [DeviceCmd](#devicecmd) Â· [ProtocolConfidence](#protocolconfidence) Â· [DeviceFeatureSpec](#devicefeaturespec) Â· [MusicAction](#musicaction) Â· [PushType (device)](#pushtype-device) Â· [TouchApp](#touchapp) Â· [DeviceControl](#devicecontrol) Â· [WeatherDay](#weatherday) Â· [WeatherSync](#weathersync) Â· [BandContact](#bandcontact) Â· [ContactsSync](#contactssync) Â· [DfuStep / OtaState](#dfustep--otastate) Â· [DfuResult](#dfuresult) Â· [OtaProgress](#otaprogress) Â· [DfuPlatform](#dfuplatform) Â· [StubDfuPlatform](#stubdfuplatform) Â· [MethodChannelDfuPlatform](#methodchanneldfuplatform) Â· [OtaManager](#otamanager) Â· [WatchfaceInfo](#watchfaceinfo) Â· [WatchfaceResult](#watchfaceresult) Â· [WatchfacePlatform](#watchfaceplatform) Â· [StubWatchfacePlatform](#stubwatchfaceplatform) Â· [MethodChannelWatchfacePlatform](#methodchannelwatchfaceplatform) Â· [WatchfaceManager](#watchfacemanager) Â· [DeviceControlScreen](#devicecontrolscreen)
13. [Data features (`data_features.dart`)](#13-data-features-data_featuresdart)
    - [buildExportFilename](#buildexportfilename) Â· [HealthExporter](#healthexporter) Â· [ImportResult / ImportSuccess / ImportFailure](#importresult--importsuccess--importfailure) Â· [HealthImporter](#healthimporter) Â· [AiPromptResult / AiPromptReady / AiPromptBlocked](#aipromptresult--aipromptready--aipromptblocked) Â· [AiSummaryBuilder](#aisummarybuilder) Â· [SavedAiReport](#savedaireport) Â· [AiReportStorage](#aireportstorage) Â· [MemoryAiReportStorage](#memoryaireportstorage) Â· [SharedPreferencesAiReportStorage](#sharedpreferencesaireportstorage) Â· [AiReportStore](#aireportstore) Â· [DataManagementScreen](#datamanagementscreen)

---

## 1. Models & domain state (`models.dart`)

### DayRecord
Immutable one-day activity summary.

- **Constructor:** `const DayRecord({required DateTime date, required int steps, required int activeMinutes, required double distanceKm})`
- **Public API:**

| Member | Type | Description |
|---|---|---|
| `date` | `DateTime` | Calendar day. |
| `steps` | `int` | Steps for the day. |
| `activeMinutes` | `int` | Active minutes. |
| `distanceKm` | `double` | Distance in kilometres. |
| `goalFraction` | `double` | `steps / 10000.0`. |

- **Invariants:** `goalFraction` is **not** clamped â€” it can exceed `1.0` (and is `0.0` for zero steps). All fields are `final`.
- **Usage:**
```dart
final d = DayRecord(date: DateTime(2026), steps: 8421, activeMinutes: 80, distanceKm: 6.06);
print(d.goalFraction); // 0.8421
```

### SleepSession
Immutable sleep interval with stage totals.

- **Constructor:** `const SleepSession({required DateTime start, required DateTime end, required int totalMinutes, required int deepMinutes, required int remMinutes})`
- **Public API:** `start`, `end`, `totalMinutes`, `deepMinutes`, `remMinutes` (all `final`); `int get lightMinutes` = `(totalMinutes - deepMinutes - remMinutes).clamp(0, totalMinutes)`; `String get durationLabel` = `'${h}h ${m}m'`.
- **Invariants:** `lightMinutes` never negative and never larger than `totalMinutes`, even if stage values are inconsistent. No validation that `end.isAfter(start)`.
- **Usage:**
```dart
final s = SleepSession(start: t, end: t.add(const Duration(hours: 8)), totalMinutes: 480, deepMinutes: 90, remMinutes: 110);
print(s.lightMinutes); // 280
print(s.durationLabel); // 8h 0m
```

### Vitals
Mutable aggregate of all current health values; the app's central data object owned by `AppStore`.

- **Constructor:** `Vitals({double heartRate = 0, int steps = 0, int battery = 0, bool charging = false, DateTime? lastSyncAt, List<int>? hrHistory, List<DayRecord>? days, List<SleepSession>? sleep, String deviceName = 'H59 Band', String firmware = 'â€”', int restingHr = 0, int spo2 = 0})`
- **Public API (mutable fields):** `double heartRate`, `int steps`, `int battery`, `bool charging`, `DateTime? lastSyncAt`, `List<int> hrHistory`, `List<DayRecord> days`, `List<SleepSession> sleep`, `String deviceName`, `String firmware`, `int restingHr`, `int spo2`, `int? latestRriMs`.

| Getter | Returns | Description |
|---|---|---|
| `lastSleep` | `SleepSession?` | `sleep.first` or `null` when empty. |
| `totalWeekSteps` | `int` | Sum of `days[*].steps`. |
| `averageWeekSteps` | `int` | Rounded mean, or `0` for empty `days`. |
| `bestDaySteps` | `int` | Max steps, or `0` for empty `days`. |

- **Invariants / null & empty:** nullable list args default to **new empty lists**; `lastSyncAt` and `latestRriMs` default `null` (means "no reading"). `latestRriMs` has no constructor parameter â€” set it directly. `AppStore._onReading` caps `hrHistory` at 120 samples. No field-level range validation.
- **Usage:**
```dart
final v = Vitals(heartRate: 72, steps: 8421);
v.latestRriMs = 812;
print(v.averageWeekSteps); // 0 (no days)
```

### buildDemoVitals
`Vitals buildDemoVitals()` â€” deterministic, populated demo data (7 `DayRecord`s, 7 `SleepSession`s, 60 HR samples, `firmware: '2.1.4'`). Used when no BLE source is injected and no cached health data exists.

```dart
final v = buildDemoVitals();
```

---

## 2. Application state (`store.dart`)

### AppStore
`ChangeNotifier` holding all app state. Transport-agnostic: a real `BandSource` replaces the demo ticker without changing UI.

- **Constructor:** `AppStore({BandSource? source, bool demo = true, AppPersistence? persistence})`
- **Public API:**

| Getter | Type | Description |
|---|---|---|
| `vitals` | `Vitals` | Current mutable vitals object. |
| `stepGoal` | `int` | Daily goal; default `10000`. |
| `haptics`, `autoSync`, `hrAlerts`, `reminders`, `quietHours`, `onboarded`, `connected`, `connecting`, `syncing` | `bool` | Flags; defaults `true, true, false, true, false, false, false, false, false`. |
| `toast` | `String?` | Current one-line message, or `null`. |

| Method | Description |
|---|---|
| `void tap()` | Fires `HapticFeedback.selectionClick()` when `haptics` is on. |
| `Future<void> connect()` | No-op if already connected/connecting; delegates to source or simulates a 1.1 s connect. |
| `Future<void> disconnect()` | Delegates to source or flips `_connected` to `false`. |
| `Future<void> sync()` | No-op if syncing; source path catches errors â†’ toast `'Sync failed â€” showing saved data'`. |
| `void setStepGoal(int value)` | Clamps to `1000â€¦30000`, persists, notifies. |
| `void setHaptics(bool v)` / `setAutoSync` / `setSyncIntervalMinutes` / `setRetentionDays` / `setHrAlerts` / `setReminders` / `setQuietHours` | Set flag, persist, notify. |
| `void finishOnboarding()` / `restartOnboarding()` | Set `onboarded` true/false and persist. |
| `Future<void> persistVitals()` | Writes a `HealthSnapshot` to persistence (no-op if none). |
| `void clearToast()` | Clears `toast` and notifies (no-op if already null). |
| `void addDemoWorkout()` | Sets toast `'Workout saved'`. |
| `void showMessage(String message)` | Sets arbitrary toast text. |
| `void dispose()` | Cancels ticker, subscriptions and disposes source. |

- **Invariants / null & empty:** With `source == null` a 3-second demo `Timer` starts; it only mutates vitals when `connected`. Incoming HR values `> 0` update `heartRate` and append to `hrHistory` capped at 120; `hrBatch` replaces the whole history. Battery/charging/RRI are applied only when non-null. Persistence, if supplied, hydrates settings and cached health in the constructor; The theme is forced to light; no appearance preference exists. Demo vitals load only when `source == null && demo && persistence?.loadHealthData() == null`. Settings mutators call `_emit()`; `AiReportStore` notifies its own listeners.
- **Usage:**
```dart
final persistence = AppPersistence()..init();
final store = AppStore(persistence: persistence);
store.setStepGoal(12000);
await store.connect();
await store.sync();
```

---

## 3. BLE transport (`ble.dart`)

### Constants & UUIDs
`kService`, `kWrite`, `kNotify` (NUS `6e40fff0â€¦`/`6e400002â€¦`/`6e400003â€¦`), `kSppService`, `kSppNotify`, `kSppWrite` (`de5bf728â€¦`/`29`/`2a`).

### BandLinkState
`enum BandLinkState { idle, scanning, connecting, connected, disconnecting, error }`

### BandStatus
`const BandStatus(BandLinkState state, [String? detail])` â€” link state plus optional human detail; `state` and `detail` are `final`.

### BandReading
One decoded reading. `const BandReading({int? heartRate, int? rriMs, int? battery, bool? charging, List<int>? hrBatch, int? steps, String? firmware})` â€” every field `final` and nullable.
**Invariant:** a null field means "no new value" â€” the transport never invents data.

### BandSource
Abstract transport contract.

| Member | Description |
|---|---|
| `Stream<BandStatus> get status` | Connection state stream. |
| `Stream<BandReading> get readings` | Decoded reading stream. |
| `Future<void> connect()`, `disconnect()`, `startLiveHr()`, `stopHr()`, `sync()` | Transport actions. |
| `void dispose()` | Release resources. |

### BleBandSource
`implements BandSource`; real `flutter_blue_plus` transport using `OpenH59Protocol`.

- **Constructor:** `BleBandSource()` â€” sets FBP log level and forwards logs to `debugPrint`.
- **Public API:** the seven `BandSource` members above.
- **Invariants / null & empty:** Scans for the NUS service for 15 s, picks the strongest RSSI, connects with `License.nonprofit`, MTU 247. Finds `_tx`/`_rx` (required) and optional `_sppRx`; throws `StateError` if the vendor characteristics are missing. On connect sends `setTime`, `battery`, `requestSteps(0)`, then starts live HR. `startLiveHr` re-issues the measurement packet every 5 s. `sync()` stops HR, binds the bc channel, and requests HR history, steps, sleep and SpO2. Frames are decoded by `H59FrameDecoder` (NUS) and `BcFrameDecoder(verifyCrc: true)` (SPP). HR readings are only emitted for `0 < hr < 220`. `dispose()` closes both broadcast controllers and cancels all subscriptions.
- **Usage:**
```dart
final source = BleBandSource();
final store = AppStore(source: source);
await source.connect();
```

---

## 4. OpenH59 wire protocol (`protocol.dart`)

Pure-Dart port of the authoritative Python client. Transport-agnostic: builds/parses byte frames only, no Flutter imports.

### Constants & enums

| Name | Value / meaning |
|---|---|
| `nusServiceUuid`, `nusWriteUuid`, `nusNotifyUuid`, `bcWriteUuid`, `bcNotifyUuid` | GATT UUID strings. |
| `bcMagic = 0xBC`, `bcLogin = 0x4A`, `bcInit = 0x30`, `bcSleep = 0x27`, `bcSpo2 = 0x2A` | bc-channel opcodes. |
| `cmdSetTimeH59=1`, `cmdBatteryH59=3`, `cmdSleepHistoryH59=13`, `cmdHrHistoryH59=21`, `cmdHrLogH59=22`, `cmdStressHistoryH59=55`, `cmdHrvHistoryH59=57`, `cmdStepsH59=67`, `cmdRealtimeH59=105`, `cmdRealtimeStopH59=106` | H59 command bytes. |
| `h59FrameLength = 16`, `h59MaxPayload = 14` | NUS frame shape. |
| `h59SleepStages` | `{2:'light', 3:'deep', 4:'rem', 5:'awake'}`. |

`OpenH59Rt` â€” real-time measurement types: `heartRate=1`, `bloodPressure=2`, `spo2=3`, `stress=8`, `hrv=10`; private constructor.

**Top-level helpers:** `openH59Checksum(List<int>)`, `crc16Modbus(List<int>)` (CRC-16/MODBUS poly `0xA001`), `byteToBcd(int)`, `bcdToDec(int)`, `uint32Le(int)`, `h59Hex(List<int>)`, `makeH59Packet(int cmd, [List<int> sub])`, `bcFrame(int typ, [List<int> body])`, `h59MidnightForOffset(int day, {DateTime? now})`, `h59BandTimestampForDay(int day, {DateTime? now})`, `medianInt(List<int>)`, `summarizeScalarMeasure(Iterable<RealtimeSample>)`, `summarizeBpMeasure(Iterable<RealtimeSample>)`, `toDayRecords(Iterable<StepSample>)`, `toSleepSession(SleepDetail)`.

### Frame codecs

- **`H59FrameDecoder({required void Function(Uint8List frame) onFrame})`** â€” reassembles 16-byte NUS frames, resynchronising on a valid checksum. Public: `void add(List<int> chunk)`, `void clear()`. Buffer is dropped if it grows past 1024 bytes.
- **`BcFrame(int type, Uint8List body, bool crcOk)`** â€” decoded bc frame (`const`); `toString()` reports type/length/crcOk.
- **`BcFrame? parseBcFrame(Uint8List frame)`** â€” `null` when magic/length are wrong; `crcOk` reports body CRC match.
- **`BcFrameDecoder({required void Function(BcFrame frame) onFrame, bool verifyCrc = false})`** â€” reassembles fragmented bc notifications. Public: `add(List<int> chunk)`, `clear()`. With `verifyCrc = true` malformed frames are dropped instead of delivered.

```dart
final decoder = H59FrameDecoder(onFrame: (f) => print(h59Hex(f)));
decoder.add(chunk);
```

### Parsed result types

All are immutable value classes (except `SleepDayRaw.segments`).

| Class | Constructor / fields | Notes |
|---|---|---|
| `BpResult` | `const BpResult(int systolic, int diastolic, [int? heartRate])` | Implements `==`, `hashCode`, `toString`. |
| `DeviceCapabilities` | `const DeviceCapabilities({required bool temperature, spo2, bloodPressure, stress, hrv, sleep})` | Decoded from set-time response. |
| `BatteryStatus` | `const BatteryStatus(int level, bool charging)` | Response of cmd 3. |
| `RealtimeSample` | `const RealtimeSample({required int rtype, required bool accepted, required bool error, int? value, BpResult? bp})` | `accepted` = `len(p)>=7 && p[1]==rtype && p[2]==0`; `error` = `p[2]!=0`. |
| `HrSample` | `const HrSample(DateTime time, int bpm)` | One 5-minute HR point. |
| `SlotSample` | `const SlotSample(DateTime time, int value, int slot)` | 30-minute stress/HRV slot. |
| `StepSample` | `const StepSample(DateTime time, int steps, int calories, int distanceMeters)` | 15-minute activity record. |
| `Spo2Hour` | `const Spo2Hour(DateTime time, int hour, int min, int max)` | Hourly SpO2 slot. |
| `SleepDayRaw` | `SleepDayRaw(DateTime date, Uint8List header, List<int> segments)` | Raw cmd-13 bytes; trailing zeros trimmed by parser. |
| `SleepSegment` | `const SleepSegment(String stage, int minutes)` | `stage` âˆˆ light/deep/rem/awake. |
| `SleepDetail` | `const SleepDetail(DateTime date, Uint8List header, List<SleepSegment> segments, DateTime? start)` | `Map<String,int> totals()` â†’ `{light, deep, rem, awake, total}`. |

### Command builders & parsers

Pure top-level functions (also exposed as methods on `OpenH59Protocol`):

| Builder | Parser |
|---|---|
| `buildSetTimePacket(DateTime)` | `parseCapabilities(Uint8List)` |
| `buildStartMeasurePacket(int rtype)` / `buildStopMeasurePacket(int rtype)` | `parseBattery(Uint8List) â†’ BatteryStatus?`, `parseRealtimeSample(p, rtype)` |
| `buildHrHistoryPacket(int day, {DateTime? now})` | `parseHrHistory(Iterable<Uint8List>, DateTime base)` |
| `buildSlotHistoryPacket(int cmd, int day)` | `parseSlotHistory(packets, base, {int defaultInterval = 30})` |
| `buildStepsPacket(int day)` | `parseStepsHistory(packets)` |
| `buildSleepHistoryPacket()` | `parseSleepHistory(packets)` |
| `bcLoginBody(String)`, `buildBcLoginFrames(String)` | â€” |
| `buildSpo2Packet(int day)` | `parseSpo2History(Uint8List body, DateTime base)` |
| `buildSleepNightsPacket()` | `parseSleepBlob(body, {DateTime Function(int)? midnight, DateTime? now})` |

**Invariants:** parsers never fabricate values â€” zero/invalid bytes are skipped; `parseHrHistory`/`parseSlotHistory` return an empty list on the `0xFF` "no data" sub-code; `parseStepsHistory` skips unparsable dates; `parseSleepBlob` skips records with no valid segments. `midnight`/`now` injection makes parsing deterministic in tests.

### OpenH59Protocol
Stateless facade combining command builders and parsers.

- **Constructor:** `OpenH59Protocol({DateTime Function()? now, String? account})` â€” defaults to `DateTime.now` and empty account.
- **Public API:** `DateTime get now`.

| Commands (all â†’ `Uint8List`, `bindBcChannel` â†’ `List<Uint8List>`) | Response parsers |
|---|---|
| `setTime([DateTime? dt])`, `battery()`, `setHrLogging(bool enabled, {int intervalMin = 5})`, `readHrLogging()`, `startMeasure(int rtype)`, `stopMeasure(int rtype)`, `requestHrHistory(int day)`, `requestStressHistory(int day)`, `requestHrvHistory(int day)`, `requestSteps(int day)`, `requestSleepHistory()`, `bindBcChannel([String? account])`, `requestSpo2History(int day)`, `requestSleepNights()` | `parseSetTimeResponse`, `parseBatteryResponse`, `parseRealtimeResponse(p, rtype)`, `parseScalarMeasure`, `parseBpMeasure`, `parseHrHistoryResponse(packets, {day=0, base})`, `parseSlotResponse(packets, {day=0, base, defaultInterval=30})`, `parseStepsResponse`, `parseSleepHistoryResponse`, `decodeBcFrame`, `parseSpo2Response(body, {day=0, base})`, `parseSleepBlobResponse(body, {midnight})` |

- **Usage:**
```dart
final p = OpenH59Protocol();
await characteristic.write(p.setTime());
await characteristic.write(p.requestSteps(0));
final days = toDayRecords(p.parseStepsResponse(packets));
```

### AI summary types

- **`AiBpSample(DateTime time, double systolic, double diastolic)`** â€” `const`, one BP reading.
- **`AiSamples({Map<DateTime,List<int>>? hrBpm, spo2, stress, hrvMs, Map<DateTime,List<StepSample>>? steps, Map<DateTime,List<AiBpSample>>? bp, Map<DateTime,List<SleepSegment>>? sleep, Map<DateTime,String>? notes})`** â€” aggregated daily input; every key normalised to local midnight; notes whitespace-collapsed and empty notes dropped. Factory `AiSamples.fromProtocol({hr, stress, hrvMs, spo2, steps, bp, sleep, notes})` groups typed parser outputs by day.
- **`AiSummary({required String prompt, required int dayCount, required String firstDay, required String lastDay, required int recentDays, required int olderDays})`** â€” `const`; `toString()` reports day counts and prompt length.
- **`AiSummary buildAiSummary(AiSamples input, {DateTime? now})`** â€” builds the verbatim Italian six-month / 7-day-detail prompt. Empty maps yield `dayCount = 0`, `firstDay/lastDay = 'â€”'`, and `(nessun datoâ€¦)` placeholder rows.
- **Usage:**
```dart
final samples = AiSamples.fromProtocol(hr: hrSamples, steps: stepSamples);
final summary = buildAiSummary(samples);
await gemini.analyze(summary.prompt);
```

---

## 5. Persistence (`persistence.dart`)

`persistenceSchemaVersion = 1` â€” bump when any key's shape changes.

### PersistedDay
`const PersistedDay({required DateTime date, required int steps, required int activeMinutes, required double distanceKm})`
- `Map<String,dynamic> toJson()` â€” date as ISO-8601.
- `static PersistedDay? fromJson(Map<String,dynamic>)` â€” `null` when `date` missing/unparsable; numeric fields fall back to `0`.

### PersistedSleep
`const PersistedSleep({required DateTime start, required DateTime end, required int totalMinutes, required int deepMinutes, required int remMinutes})`
- `toJson()`, `static PersistedSleep? fromJson(...)` â€” `null` when `start` or `end` invalid; durations fall back to `0`.

### HealthSnapshot
Mutable cache object independent of `Vitals` (no Flutter/BLE imports).

- **Constructor:** `HealthSnapshot({double heartRate = 0, int steps = 0, int battery = 0, bool charging = false, DateTime? lastSyncAt, List<int>? hrHistory, List<PersistedDay>? days, List<PersistedSleep>? sleep, int spo2 = 0, int stress = 0, int hrv = 0, double temperature = 0, int restingHr = 0})`
- **Public API:** all constructor fields are mutable; `Map<String,dynamic> toJson()` (writes `schemaVersion`); `static HealthSnapshot fromJson(Map<String,dynamic>)`.
- **Invariants:** nullable lists default to **constant empty lists**; `fromJson` uses tolerant readers (bad values â†’ `0`/`false`/`null`, malformed list items skipped).

### AppPersistence
Local settings + health cache over `SharedPreferences`, with in-memory fallback.

- **Constructor:** `AppPersistence({SharedPreferences? prefs})` (injectable for tests).
- **Public API:**

| Member | Description |
|---|---|
| `static int get schemaVersion` | `persistenceSchemaVersion`. |
| `bool get initialized` | True after `init()` completes (even on storage failure). |
| `bool get usingFallback` | True when writes are memory-only. |
| `Future<void> init()` | Load settings/health, check version; must be awaited before getters. |

| Getter | Default | Setter |
|---|---|---|
| `stepGoal` | `10000` | `saveStepGoal(int)` |
| `haptics` | `true` | `saveHaptics(bool)` |
| `autoSync` | `true` | `saveAutoSync(bool)` |
| `hrAlerts` | `false` | `saveHrAlerts(bool)` |
| `reminders` | `true` | `saveReminders(bool)` |
| `quietHours` | `false` | `saveQuietHours(bool)` |
| `syncIntervalMinutes` | `15` | `saveSyncIntervalMinutes(int)` |
| `retentionDays` | `0` (forever) | `saveRetentionDays(int)` |
| `onboarded` | `false` | `saveOnboarded(bool)` |
| `apiKey` | `''` | `saveApiKey(String)` |
| `selectedDeviceId` | `''` | `saveSelectedDeviceId(String)` |

| Method | Description |
|---|---|
| `HealthSnapshot? loadHealthData()` | Cached snapshot from `init()`, or `null` on fresh install. |
| `Future<void> saveHealthData(HealthSnapshot data)` | Replaces cache and writes JSON blob. |
| `Future<void> clearAll()` | Clears memory and removes only `h59.settings`, `h59.health`, `h59.schemaVersion`. |

- **Invariants:** every write updates memory first then best-effort writes to disk; storage exceptions are swallowed. Blobs with a mismatched `schemaVersion` are ignored. A stored version newer than the app's triggers `clearAll()` instead of crashing; older versions go through `_migrate` (currently a no-op).
- **Usage:**
```dart
final p = AppPersistence();
await p.init();
await p.saveStepGoal(12000);
final cached = p.loadHealthData();
```

### JSON helpers
Top-level tolerant readers used by the snapshot classes: `Map<String,dynamic>? decodeBlob(String raw)`, `int readInt(map,key,fallback)`, `double readDouble(...)`, `bool readBool(...)`, `String readString(...)`, `DateTime? readDate(...)`, `List<int> readIntList(...)`, `List<PersistedDay> readDays(...)`, `List<PersistedSleep> readSleep(...)`. **Invariants:** wrong types always return the fallback; lists of non-objects are skipped.

---

## 6. Gemini health AI (`ai.dart`)

### HealthReport
`const HealthReport({required String quickSummary, required String fullAnalysis, required List<String> recommendations, required DateTime generatedAt})` â€” plain-text result; `toJson()`. No Markdown/HTML by contract.

### AiFailureReason
`enum AiFailureReason { optInRequired, missingKey, invalidKey, permissionDenied, modelNotFound, rateLimited, serverError, network, badResponse, cancelled, unknown }`

### AiException / AiCancelledException
- `const AiException(String message, {AiFailureReason reason = AiFailureReason.unknown})` â€” `reason`, `message`, `toString()`.
- `const AiCancelledException()` â€” subclass with reason `cancelled`.

### AiResult / AiSuccess / AiUnavailable
Sealed result of `analyzeSafe`:
- `const AiSuccess(HealthReport report)`.
- `const AiUnavailable({required AiFailureReason reason, required String message})` â€” `String get displayMessage` maps each reason to a short user-facing line (e.g. `'AI unavailable â€” no network connection.'`).

### AiConfig
Runtime configuration; never hardcodes a key.

- **Constructor:** `AiConfig({String? apiKey, String? model, String? baseUrl, bool enabled = false})` â€” key defaults to `String.fromEnvironment('GEMINI_API_KEY')`, trimmed.
- **Statics:** `defaultModel = 'gemini-3-flash'`, `defaultBaseUrl = 'https://generativelanguage.googleapis.com/v1beta'`, `recommendedModels = ['gemini-3-flash', 'gemini-3-pro']`.
- **Public API:** `String get apiKey` / `set apiKey` (trims), `bool get hasApiKey`, `void clearApiKey()`, `String get model` / `set model` (throws `ArgumentError` on empty; any non-empty id accepted), `String get baseUrl` / `set baseUrl` (trims trailing slashes, throws on empty), `Uri get generateContentEndpoint`, `bool enabled`, `void enable()`, `void disable()`, `toString()` (never exposes the key).
- **Usage:**
```dart
final config = AiConfig(apiKey: key)..enable();
```

### AiCancelToken
- **Constructor:** implicit no-arg; `bool get isCancelled`, `void cancel()` (closes the per-request client so the socket tears down promptly), `void throwIfCancelled()` â†’ `AiCancelledException`.

### GeminiHealthAi
Opt-in Gemini 3 client. Only the aggregated `summary` string supplied by the caller leaves the device.

- **Constructor:** `GeminiHealthAi({AiConfig? config, Duration timeout = const Duration(seconds: 60), http.Client Function()? clientFactory})`
- **Public API:** `final AiConfig config`, `final Duration timeout`, `String buildHealthPrompt(String summary)` (prompt with strict "no diagnosis / no invented data" rules), `Future<HealthReport> analyze(String summary, {AiCancelToken? cancelToken})`, `Future<AiResult> analyzeSafe(String summary, {AiCancelToken? cancelToken})`.
- **Invariants / null & empty:** `analyze` throws `AiException(optInRequired)` unless `config.enabled`, `AiException(missingKey)` if no key, and `badResponse` if `summary.trim().isEmpty`. HTTP errors are mapped by status (401/403 â†’ permissionDenied, 404 â†’ modelNotFound, 429 â†’ rateLimited, 5xx â†’ serverError). A 200 with non-JSON text is preserved as plain text with no recommendations. Per-request clients are always closed in `finally`. `analyzeSafe` never throws; it returns `AiUnavailable` for any `AiException`.
- **Usage:**
```dart
final ai = GeminiHealthAi(config: AiConfig(apiKey: key)..enable());
final result = await ai.analyzeSafe('7-day average steps: 8421');
switch (result) {
  case AiSuccess(:final report): print(report.quickSummary);
  case AiUnavailable(:final displayMessage): print(displayMessage);
}
```

---

## 7. Push facade (`push.dart`)

### PushType
Numeric push-type bytes mirroring Kotlin `PushTypes`: `call=0x00`, `sms=0x01`, `qq=0x02`, `wechat=0x03`, `phoneAction=0x04`, `facebook=0x05`, `whatsapp=0x06`, `twitter=0x07`, `skype=0x08`, `line=0x09`, `linkedin=0x0a`, `instagram=0x0b`, `tim=0x0c`, `snapchat=0x0d`, `other=0x0e`. Private constructor.

### PushKind
`enum PushKind { listener, notification, call, sms }` â€” metadata-only category; never carries notification text, numbers or raw package names.

### PushEvent
`const PushEvent({required PushKind kind, int? type, int ts = 0, String? state, String? source, bool dnd = false})`
- `factory PushEvent.fromMap(Map<Object?,Object?>)` â€” unknown `kind` falls back to `notification`; numeric `type`/`ts` via `toInt()`; `dnd` defaults `false`.
- `toString()`.

### PushStatus
`const PushStatus({bool notificationAccess = false, phoneGranted = false, smsGranted = false, sendSmsGranted = false, listenerConnected = false, enabled = true})`
- `factory PushStatus.fromMap(...)` â€” booleans compared with `== true`; `enabled` defaults `true` unless explicitly `false`.

### PushApi
Static facade over the native Android plugin; all methods are graceful no-ops off Android or when the plugin is missing.

| Member | Description |
|---|---|
| `static bool get isSupported` | `Platform.isAndroid` wrapped in try/catch. |
| `static Stream<PushEvent> get events` | Broadcast metadata stream; empty stream off Android. |
| `static Future<PushStatus> status()` | Full permission/state snapshot. |
| `static Future<bool> hasNotificationAccess()` | True only after user grants listener access. |
| `static Future<bool> openNotificationSettings()` / `openNotificationAccessSettings()` | Opens system settings (alias of the former). |
| `static Future<void> start()` / `stop()` | Enable/suspend capture haptics. |
| `static Future<void> setCategoryEnabled(int type, {bool enabled = true})` | Per-category toggle. |
| `static Future<bool> sendQuickReply(String number, String text)` | Sends via `SmsManager`; text is **never** pushed to the band. |

- **Usage:** `PushApi.events.listen((e) => print(e.source)); await PushApi.start();`

---

## 8. Design system & UI primitives

### IosColor / IosType / IosSpace / IosRadius
Static design tokens in `theme.dart`. `adaptive(BuildContext, Color light, Color dark)` resolves a brightness-aware color.
- `IosColor`: `background`, `card`, `elevated`, `fill`, `label`, `secondary`, `tertiary`, `separator` (all `Color Function(BuildContext)`), system tints `blue/green/red/orange/indigo/purple/teal/gray`, soft washes `blueWash/redWash/greenWash/indigoWash/orangeWash/purpleWash`, `bar`, `floatingBar`.
- `IosType`: `largeTitle`, `title1/2/3`, `headline`, `body`, `subhead`, `footnote`, `caption`, `metric`, `metricSmall` (all `const TextStyle`, Inter font).
- `IosSpace`: `xxs=4, xs=8, sm=12, md=16, lg=24, xl=32`. `IosRadius`: `control=10, card=12, sheet=14, pill=999`.

### IosPage
`const IosPage({required String title, required List<Widget> slivers, Widget? trailing, Widget? leading})` â€” borderless scrollable page with large + compact navigation bar and 116 px bottom spacer.

### IosSection
`const IosSection({String? title, Widget? action, List<Widget> children = const [], Widget? child, Color? color, double bottom = IosSpace.xl})` â€” quiet uppercase header + content. `child` takes precedence over `children`.

### IosRow
`const IosRow({required String title, IconData? icon, Color? iconColor, Color? iconWash, String? subtitle, String? value, VoidCallback? onTap, bool showChevron = false, bool isLast = false, Color? valueColor})` â€” flat 52 px row with optional hairline. Null `onTap` yields a non-interactive row.

### MetricCard
`const MetricCard({required IconData icon, required String label, required String value, String? unit, required Color color, Color? wash, List<double>? spark, VoidCallback? onTap})` â€” value `'â€”'` renders as a small tertiary numeral; non-empty `spark` renders `SparkBars`.

### SparkBars
`const SparkBars({required List<double> values, required Color color})` â€” 14 px bar sparkline. **Invariant:** `values.reduce(max)` requires a non-empty list; all-zero values render an empty 14 px box.

### IosButton
`const IosButton({required String label, required VoidCallback onPressed, bool expanded = false})` â€” solid adaptive primary button, 50 px tall.

### TrendChart
`const TrendChart({required List<double> values, required Color color, double height = 150, List<String>? labels})` â€” smoothed line chart with gradient fill. Fewer than 2 values â†’ empty canvas.

### StepsChart
`const StepsChart({required List<DayRecord> days, required int goal, double height = 130})` â€” rounded step bars with dashed goal line. Empty `days` â†’ empty canvas; bar scale is `max(maxSteps, goal * 1.15)`.

### BatteryRing
`const BatteryRing({required int value, double size = 54})` â€” circular progress; `value.clamp(0,100)`, `value == 0` shows `'â€”'` and no arc.

### FloatingTabBar
`const FloatingTabBar({required int index, required ValueChanged<int> onChanged, required double bottomInset})` â€” five tabs (Today, Insights, Track, Band, Settings); `static const icons` and `static const labels`.

### ToastPill
`const ToastPill({required String message})` â€” black rounded bottom pill.

---

## 9. App shell & onboarding

### main
`void main()` â€” initializes bindings, sets light status bar, constructs `AppPersistence`, awaits `init()`, runs `H59App`.

### H59App
`const H59App({AppPersistence? persistence})` â€” root `StatefulWidget`; builds a `CupertinoApp` with `IosColor`/`IosType` tokens. Theme is forced to light (white canvas, black text). `home` = `AppShell` when `store.onboarded`, else `OnboardingScreen`. The private state has `demoMode = false`, so production uses `BleBandSource`.

### AppShell
`const AppShell({required AppStore store, required AiConfig aiConfig, required AppPersistence? persistence})` — five-tab `IndexedStack` hosting Today/Insights/Track/Band/Settings. `initState` initializes `AiReportStore`, calls `PushApi.start()` and listens to `PushApi.events` (reports the metadata toast "Notification received — band buzz not confirmed"); `dispose` cancels the subscription, stops `PushApi`, disposes the OTA manager and focus timer. Private `_openFeature(String key)` routes keys: `sleep`, `sport`, `rings`, `alarms`, `vitals`, `find`, `data`, `device`, `ai`, `permissions`, `datamgmt`, `devicectl`. Unknown keys are ignored.

### OnboardingScreen
`const OnboardingScreen({required AppStore store})` â€” four-step paged welcome (Meet / Permissions / Find band / Ready). "Skip" and the final step call `store.finishOnboarding()`; "Continue" advances the page. Private `_Step` holds icon/color/title/body.

---

## 10. Core screens (`screens.dart`)

All are stateless unless noted; each takes the shared `AppStore` and optional callbacks.

| Screen | Constructor | Purpose / behavior |
|---|---|---|
| **TodayScreen** | `const TodayScreen({required AppStore store, required VoidCallback onInsights, required VoidCallback onReminders, required VoidCallback onFocus, required VoidCallback onWorkout, required ValueChanged<String> onMetric})` | Connect/Sync buttons, four favorite metric cards (HR, steps, sleep, battery), steps chart, quick actions, last-sync label. `onMetric` receives `'Heart rate'`, `'Steps'`, `'Sleep'`, `'Battery'`. |
| **InsightsScreen** | `const InsightsScreen({required AppStore store})` | `StatefulWidget`. Metric segmented control (Heart/Steps/Sleep/SpOâ‚‚), D/W/M range, trend chart, statistics, and opt-in AI report dialog via `GeminiHealthAi.analyzeSafe` (it builds a plain-text summary from `store.vitals`). |
| **TrackScreen** | `const TrackScreen({required AppStore store, ValueChanged<String>? onFeature})` | Add-data rows and Explore rows. `onFeature` keys: `sleep`, `sport`, `rings`, `alarms`, `vitals`, `find`, `data`. |
| **BandScreen** | `const BandScreen({required AppStore store})` | Band name, link status pip, `BatteryRing`, connect/disconnect, firmware/connection/charge rows, privacy copy. |
| **SettingsScreen** | `const SettingsScreen({required AppStore store, ValueChanged<String>? onFeature})` | Step-goal slider (1000â€“30000), band/notification toggles, privacy, about, advanced. `onFeature` keys: `device`, `ai`, `datamgmt`, `devicectl`, `permissions`; notification access calls `PushApi.openNotificationSettings()`. |
| **DetailScreen** | `const DetailScreen({required String metric, required AppStore store})` | Single-metric detail; `metric` `'Heart rate'`, `'Steps'`, `'Sleep'`, or anything else (battery fallback). |

- **Null/empty behavior:** helpers render `'â€”'` for zero/non-positive numbers (`_num`) and `'Never synced'` for `null` `lastSyncAt`. Empty histories fall back to small placeholder series in Insights.

```dart
TodayScreen(store: store, onInsights: () {}, onReminders: () {}, onFocus: () {}, onWorkout: store.addDemoWorkout, onMetric: print);
```

---

## 11. Feature screens & AI UI (`features.dart`)

### VitalsDetailScreen
`const VitalsDetailScreen({required AppStore store, int initialIndex = 0})` â€” `StatefulWidget`; scrollable selector for HR, SpOâ‚‚, BP, stress, HRV, temperature, body battery, UV (and more specs). `initialIndex` clamps into the spec list on build.

### SleepDetailScreen
`const SleepDetailScreen({required AppStore store, VoidCallback? onAddNap})` â€” `StatefulWidget`; staged sleep timeline, efficiency/score, naps. Empty `store.vitals.sleep` shows an honest no-data state; session index is clamped to `[0, length-1]`.

### SportScreen
`const SportScreen({required AppStore store})` â€” `StatefulWidget`; 176 sport modes, in-session timer (`Timer`), start/pause/finish. All workout state is local and in-memory.

### AlarmsScreen
`const AlarmsScreen({required AppStore store})` â€” `StatefulWidget`; local alarm list with a private `_Alarm` (`hour`, `minute`, `repeat` bitmask with bit 0 = Monday, `enabled`, `time`, `repeatLabel â†’ 'Once' | 'Every day' | 'Weekdays' | 'Weekends' | day list`) and `_AlarmEditor`. Alarms are UI-local; no band frame is sent here.

### FindBandScreen
`const FindBandScreen({required AppStore store})` â€” `StatefulWidget` with `SingleTickerProviderStateMixin`; animated pulse while searching, triggers a haptic via the store.

### DeviceSettingsScreen
`const DeviceSettingsScreen({required AppStore store, ValueChanged<String>? onPowerCommand, VoidCallback? onFactoryReset})` â€” `StatefulWidget`; intervals, reminders, display, power, calibration. Private `_reportCommand` calls `onPowerCommand` when supplied; otherwise the UI honestly reports "not wired".

### DataScreen
`const DataScreen({required AppStore store, VoidCallback? onExport, VoidCallback? onImport})` â€” `StatefulWidget`; export/import, sync status, retention selector, integrations.

### HealthAiOutcome
Provider-neutral AI result. `const` factories:
- `HealthAiOutcome.success(HealthReport report)` â†’ `available: true`, `headline = quickSummary`, `detail = fullAnalysis`, `recommendations`, `generatedAt`.
- `HealthAiOutcome.unavailable(String message)` â†’ `available: false`, `headline = message`, empty detail/recommendations, `generatedAt = null`.
Fields: `available`, `headline`, `detail`, `recommendations`, `generatedAt`. Constructor is private.

### HealthAiService
`abstract class HealthAiService { Future<HealthAiOutcome> analyze(String summary); void setEnabled(bool enabled) {} }` â€” opt-in gate defaults to a no-op.

### StubHealthAiService
`const StubHealthAiService()` â€” never calls the network; `analyze` always returns `HealthAiOutcome.unavailable('AI analysis is not configured in this build.')`.

### GeminiHealthAiService
`GeminiHealthAiService({AiConfig? config})` â€” adapter over `GeminiHealthAi`; `setEnabled` calls `config.enable()/disable()`; `analyze` maps `AiSuccess`/`AiUnavailable` into `HealthAiOutcome`.

### AiInsightsScreen
`const AiInsightsScreen({required AppStore store, HealthAiService? service})` â€” defaults to `const StubHealthAiService()`. Explicit opt-in toggle; builds a plain-text summary from `store.vitals` and calls `service.analyze`; shows headline, detail, recommendations and generatedAt.

### ActivityRingsScreen
`const ActivityRingsScreen({required AppStore store})` â€” Apple-style move/exercise/stand rings drawn with a private `CustomPainter`; progress is clamped to `0..1`, with exercise goal 30 minutes and move goal = `store.stepGoal`.

### OnboardingPermissionsScreen
`const OnboardingPermissionsScreen({required AppStore store, VoidCallback? onContinue})` â€” static permission explainers (Bluetooth required; notifications/calls optional; text stays on device).

```dart
Navigator.push(context, CupertinoPageRoute(
  builder: (_) => AiInsightsScreen(
        store: store, service: GeminiHealthAiService())));
```

---

## 12. Device control features (`device_features.dart`)

Pure frame builders plus safe platform stubs. **Honesty contract:** every builder has a declared `ProtocolConfidence`; `stub` builders refuse to invent wire commands.

### DeviceCmd
`const` private constructor; static command keys: `setTime=0x01`, `takingPicture=0x02`, `battery=0x03`, `reboot=0x08`, `timeFormat=0x0A`, `phoneNotify=0x11`, `weatherForecast=0x1A`, `brightness=0x1B`, `musicSwitch=0x1C`, `musicCommand=0x1D`, `alarmClock=0x23`, `sitLong=0x25`, `drinkTime=0x27`, `deviceTouch=0x3B`, `deviceFunctionSupport=0x3C`, `ancs=0x60`, `pushMsg=0x72`, `dialIndex=0x75`, `batterySaving=0x76`, `closeBluetooth=0x54`, `factoryReset=0xFF`, `toOta=0x0F`, `findBand=0x50`; large-data actions `actionContactsNew=0x29`, `actionAlarm=0x2C`, `actionCustomWatchFace=0x3A`, `actionContactsLegacy=0x2D`, `actionLongSit=0x5B`.

### ProtocolConfidence
`enum ProtocolConfidence { verified, inferred, stub }`

### DeviceFeatureSpec
`const DeviceFeatureSpec(String label, int? key, ProtocolConfidence confidence, String note)` â€” audit-row model (`key` nullable for stub features).

### MusicAction
`const` private constructor; `playPause=0`, `next=1`, `previous=2`, `volumeUp=3`, `volumeDown=4`, `mute=5` (action bytes are inferred).

### PushType (device)
`const` private constructor; `call=0`, `sms=1`, `qq=2`, `wechat=3`, `facebook=5` (mirrors `MessPushUtil.pushMsg`).

### TouchApp
`const` private constructor; appType codes `close=0`, `hidMusic=1`, `hidShortVideo=2`, `muslimPraise=3`, `hidEbook=4`, `camera=5`, `phoneCall=6`, `game=7`, `manualHeartRate=8`, `touchEventReport=9`, `loverInteraction=10`.

### DeviceControl
Builds 16-byte command frames. Pure Dart: no BLE, no plugin.

- **Constructor:** `DeviceControl({DateTime Function()? now, this.allowNotificationText = false})`
- **Public API:** `DateTime get now`, `static const List<DeviceFeatureSpec> specs`, and frame builders:

| Method | Returns | Notes |
|---|---|---|
| `reboot()`, `factoryReset()`, `setTime([DateTime?])`, `readCapabilities()` | `Uint8List` | Verified; factory reset is destructive. |
| `set24Hour(bool)`, `setBrightness(int)`, `setBatterySaver(bool)` | `Uint8List` | Inferred payloads; percent clamped `0..100`. |
| `findBand()` | `Uint8List` | Verified exact frame (`50 55 AA â€¦ 4F`). |
| `enterCamera()`, `cameraKeepAwake()`, `exitCamera()`, `cameraShutter()` | `Uint8List` | Camera flow (`cameraShutter` aliases `enterCamera`). |
| `setMusicControl(bool)`, `music(int action)`, `musicPlayPause()`, `musicNext()`, `musicPrevious()`, `musicVolumeUp()`, `musicVolumeDown()` | `Uint8List` | Action bytes inferred. |
| `pushNotification(String text, {int type = PushType.sms})` | `Uint8List` | **Throws `StateError` unless `allowNotificationText` is true**; text truncated to 13 UTF-8 bytes with `'.'` marker. |
| `setAlarm({required int slot, hour, minute, int repeatMask = 0, bool enabled = true})`, `clearAlarm(int slot)` | `Uint8List` | Verified BCD layout; hour clamped `0..23`, minute `0..59`. |
| `setSedentaryReminder({required bool enabled, startHour=9, startMinute=0, endHour=18, endMinute=0, daysMask=0x7F, intervalMinutes=60})`, `setDrinkReminder({required bool enabled, hour=9, minute=0, daysMask=0x7F})` | `Uint8List` | Inferred schedules. |
| `setHrInterval({required bool enabled, int intervalMinutes = 5})`, `setHrAlerts({required int lowBpm, highBpm, int intervalMinutes = 10})`, `readHrSettings()` | `Uint8List` | Verified key `0x16`. |
| `setTouchConfig({required int appType, bool touchEnabled = true, int strength = 5, int sleepTimeMinutes = 3})`, `readTouchConfig()` | `Uint8List` | Inferred payload. |
| `closeBluetooth()` | `Uint8List` | Inferred payload. |
| `powerOff()` | `Uint8List` | **Always throws `UnsupportedError`** â€” no recovered opcode. |

### WeatherDay
`const WeatherDay({required DateTime date, required int minTempC, required int maxTempC, required int conditionCode, int uvIndex = 0})`

### WeatherSync
`const WeatherSync()`; `static const int maxDaysPerPacket = 4`; `Uint8List buildDay(WeatherDay day)` and `List<Uint8List> buildForecast(Iterable<WeatherDay> days)` (takes at most 4 days). Temperatures clamped to signed 8-bit, month/day BCD.

### BandContact
`const BandContact({required String name, required String phone})`

### ContactsSync
`const ContactsSync({this.allowContactSync = false, this.allowText = false})`
- `Uint8List buildContact(BandContact contact, {int sequence = 0})` and `buildLegacyContact(...)` â€” **throw `StateError` unless `allowContactSync`**; names â‰¤ 32 UTF-8 bytes, phone â‰¤ 24.
- `Uint8List buildQuickSms(String text, {int type = PushType.sms})` â€” **throws unless `allowText`**; delegates to `DeviceControl(allowNotificationText: true).pushNotification`.

### DfuStep / OtaState
- `enum DfuStep { initCallback, switchToOta, checkFile, start, sendPacket, check, endAndRelease }`
- `enum OtaState { idle, initializing, switchingToOta, checkingFile, starting, transferring, verifying, finishing, success, failed, canceled }`

### DfuResult
`const DfuResult({required bool ok, required DfuStep step, String message = ''})`; `factory DfuResult.failure(DfuStep step, String message)`; `toString()`.

### OtaProgress
`const OtaProgress({required OtaState state, required DfuStep step, int percent = 0, String message = ''})`; `toString()`.

### DfuPlatform
Abstract vendor AAR seam: `initCallback(String firmwarePath)`, `switchToOta()`, `checkFile(String path)`, `start({bool force = false})`, `sendPacket()`, `check()`, `endAndRelease()` (all `Future<DfuResult>`), plus `Stream<OtaProgress>? get events => null`.

### StubDfuPlatform
No-arg; all methods return a failed `DfuResult` with `reason = 'not yet connected â€” the vendor DFU MethodChannel is not wired'`; `events` is `null`.

### MethodChannelDfuPlatform
`MethodChannelDfuPlatform({MethodChannel? channel, EventChannel? events})` â€” defaults `h59/dfu` and `h59/dfu/progress`. Maps each `DfuStep` to a method name; `MissingPluginException`/`PlatformException` become failed `DfuResult`s. `events` maps native indices into `OtaProgress` with `.clamp(0, values.length-1)`.

### OtaManager
Drives the seven DFU steps in order and exposes progress.

- **Constructor:** `OtaManager({DfuPlatform? platform, this.minBatteryPercent = 30})` â€” defaults to `StubDfuPlatform()`.
- **Public API:** `final DfuPlatform platform`, `final int minBatteryPercent`, `OtaState get state`, `bool get isRunning`, `Stream<OtaProgress> get progress`, `Future<DfuResult> start(String firmwarePath, {int? batteryPercent, bool force = false})`, `Future<void> cancel()`, `void dispose()`.
- **Invariants:** `batteryPercent` defaults to `100` when omitted; below `minBatteryPercent` fails before any destructive step. A second concurrent `start` fails immediately. On step failure a best-effort `endAndRelease()` cleanup runs, and the original failure is returned. `cancel()` is advisory (native flow owns the transfer).

### WatchfaceInfo
`const WatchfaceInfo({required int id, required String name, bool installed = false})`

### WatchfaceResult<T>
`const` private constructor with `ok`, `T? value`, `message`; factories `WatchfaceResult.success(T value)` and `WatchfaceResult.failure(String message)` (`value == null`).

### WatchfacePlatform
Abstract: `Future<WatchfaceResult<List<WatchfaceInfo>>> list()`, `Future<WatchfaceResult<bool>> apply(int index)`, `Future<WatchfaceResult<bool>> delete(int id)`.

### StubWatchfacePlatform
No-arg; all methods return `WatchfaceResult.failure(reason)` where reason is `'not yet connected â€” watchface files need the vendor MethodChannel'`.

### MethodChannelWatchfacePlatform
`MethodChannelWatchfacePlatform({MethodChannel? channel})` â€” default `h59/watchface`; calls `watchface.list/apply/delete`; maps plugin errors to failure results.

### WatchfaceManager
`WatchfaceManager({WatchfacePlatform? platform})` â€” defaults to `StubWatchfacePlatform()`. Frame builders `buildListCommand()`, `buildApplyCommand(int index)`, `buildDeleteCommand(int id)`; delegates `list()`, `apply(int index)`, `delete(int id)` to the platform.

### DeviceControlScreen
`const DeviceControlScreen({required AppStore store, DeviceControl? control, OtaManager? otaManager, WatchfaceManager? watchfaceManager, void Function(Uint8List frame, String label)? onCommand, VoidCallback? onFactoryReset, onPowerOff, onOta, onWatchface, onWeather, onContacts})` â€” `StatefulWidget`; wires the control builders and managers; with no managers supplied it shows an honest "not wired" message. Destructive actions require confirmation; `onCommand` receives the exact frame and label.

```dart
final control = DeviceControl(allowNotificationText: false);
final frame = control.findBand();     // verified
// control.pushNotification('hi');   // throws StateError (privacy gate)
```

---

## 13. Data features (`data_features.dart`)

### buildExportFilename
`String buildExportFilename({String extension = 'json', DateTime? now})` â€” UTC stamp, e.g. `h59-health-20261123T143000Z.json`; non-alphanumeric extension characters are stripped; empty â†’ `json`.

### HealthExporter
`const HealthExporter()` â€” pure export of `Vitals`; no filesystem access.

| Method | Description |
|---|---|
| `Map<String,dynamic> toJsonMap(Vitals vitals, {DateTime? now})` | Versioned map with `kind = 'h59.health-export'`, UTC ISO timestamps. |
| `String exportJson(Vitals, {now})` / `Uint8List exportJsonBytes(Vitals, {now})` | JSON string / UTF-8 bytes. |
| `String exportCsv(Vitals, {now})` / `Uint8List exportCsvBytes(Vitals, {now})` | Three sections (`steps`, `hr`, `sleep`); HR rows use a zero-based index because `Vitals.hrHistory` has no timestamps. |

**Invariant:** every instant is written in UTC; no value is invented.

### ImportResult / ImportSuccess / ImportFailure
Sealed result of `HealthImporter`:
- `const ImportSuccess({required Vitals vitals, List<String> warnings = const []})` â€” missing sections stay empty; no defaults invented for absent data.
- `const ImportFailure(String message)` â€” `toString()`.

### HealthImporter
`const HealthImporter()` â€” strict parser for the exporter's JSON.

| Method | Description |
|---|---|
| `ImportResult importBytes(Uint8List bytes)` | Invalid UTF-8 â†’ `ImportFailure`. |
| `ImportResult importJson(String raw)` | Wrong `kind`, non-int/wrong `schemaVersion`, or non-list section â†’ whole import fails. |

**Invariants:** bad individual records are skipped with warnings (not replaced with fabricated values); HR samples must be positive integers â‰¤ 300; sleep records are rejected when `end.isBefore(start)` or `deep + rem > total`; `battery`/`spo2` are clamped by validation to `0..100`. Nothing throws out of either method.

### AiPromptResult / AiPromptReady / AiPromptBlocked
Sealed result of `AiSummaryBuilder.build`:
- `const AiPromptReady(AiSummary summary)` â€” `String get prompt` â†’ `summary.prompt` (pass directly to `GeminiHealthAi.analyze`).
- `const AiPromptBlocked(String reason)` â€” no data processed on this path.

### AiSummaryBuilder
Turns `Vitals` into the protocol's `AiSamples`, then the verbatim aggregated prompt.

- **Constructor:** `AiSummaryBuilder({this.enabled = false, DateTime Function()? now})`
- **Public API:** `final bool enabled` (must be set true only after explicit opt-in), `AiPromptResult build(Vitals vitals, {Map<DateTime,String>? notes})`, `String buildPrompt(Vitals vitals, {notes})` (throws `StateError` when blocked), `static AiSamples samplesFromVitals(Vitals vitals, {DateTime? now, Map<DateTime,String>? notes})`.
- **Invariants:** while `enabled == false`, `build` returns `AiPromptBlocked` and processes nothing. HR samples are placed in 5-minute slots ending at `lastSyncAt` (or `now`); calories and awake-sleep time are omitted with a clarifying note. No BLE bytes, device IDs or profile fields are used.
- **Usage:**
```dart
final builder = AiSummaryBuilder(enabled: true);
final result = builder.build(vitals);
if (result is AiPromptReady) await ai.analyze(result.prompt);
```

### SavedAiReport
`const SavedAiReport({required HealthReport report, required DateTime savedAt})` â€” cached report + cache timestamp (distinct from `generatedAt`). `toJson()`; `static SavedAiReport? fromJson(Map<String,dynamic>)` â€” strict: returns `null` for any missing/invalid field, keeps only non-empty string recommendations.

### AiReportStorage
`abstract class AiReportStorage { Future<String?> load(); Future<void> save(String raw); Future<void> clear(); }` â€” implementations never need to throw.

### MemoryAiReportStorage
No-arg; keeps the last blob in memory for the session only (`load/save/clear`).

### SharedPreferencesAiReportStorage
`SharedPreferencesAiReportStorage(SharedPreferences prefs)` â€” uses dedicated key `h59.aiReports` (static const `key`) so it cannot collide with `AppPersistence` keys.

### AiReportStore
In-memory report history with optional durable backing; all public methods are safe.

- **Constructor:** `AiReportStore({AiReportStorage? storage, this.maxHistory = 20})` â€” defaults to `MemoryAiReportStorage()`.
- **Public API:** `List<SavedAiReport> get history` (newest first, unmodifiable), `SavedAiReport? get latest` (`null` when empty), `bool get loaded`, `Future<void> init()`, `Future<void> reload()`, `Future<SavedAiReport> save(HealthReport report, {DateTime? savedAt})`, `Future<void> clear()`.
- **Invariants:** `savedAt` defaults to `DateTime.now().toUtc()`; history is sorted descending and trimmed to `maxHistory`. Corrupt JSON blobs are discarded rather than crashing; storage failures degrade to memory-only state and never propagate.

### DataManagementScreen
`const DataManagementScreen({required Vitals vitals, required AiReportStore reportStore, HealthExporter exporter = const HealthExporter(), HealthImporter importer = const HealthImporter(), ValueChanged<Vitals>? onImported, void Function(String filename, String content)? onExport, ValueChanged<String>? onMessage})` â€” `StatefulWidget`; self-contained export preview / pasted-JSON import / report-history UI. No file picker or platform channel required: the host handles writing via `onExport` and applying imported data via `onImported`. Import failures are displayed via `onMessage` or an internal message line.

```dart
DataManagementScreen(
  vitals: store.vitals,
  reportStore: reportStore,
  onExport: (filename, content) => share(filename, content),
  onImported: (v) => apply(v),
)
```
