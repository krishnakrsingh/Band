# API reference — current state (26 Nov 2026)

> **07 Dec 2026:** the slop audit removed watch-only and generic-phone features
> (watchfaces/OTA, brightness/camera/music/weather/contacts, ECG, phone-GPS runs,
> Health Connect, band file transfer) and merged Data management into the Data
> screen. Entries below that describe them are historical; see HANDOVER.md and
> REALNESS.md for the current state.


Index of the **public** Dart API in `lib/`. Private widgets/helpers are omitted.
Line numbers refer to the committed source; this is a map, not a tutorial —
see [ARCHITECTURE.md](ARCHITECTURE.md) for data flow and
[USER_MANUAL.md](USER_MANUAL.md) for behaviour.

## `lib/main.dart`

- `void main()` — initialises bindings, restores `WorkoutLog`, wires
  `WorkoutLog.persistenceSink`, runs `H59App` (`main.dart:20-44`).
- `H59App` (StatefulWidget) — light Cupertino theme, `demoMode = false`,
  onboarding gate (`main.dart:46-98`).
- `AppShell` (StatefulWidget) — five tabs (Today, Insights, Track, Band,
  Settings), `AppStore`/`AiConfig`/`AiReportStore`/`OtaManager`/
  `WatchfaceManager` ownership, `_openFeature` route switch, 25-minute local
  focus timer (`main.dart:100-333`).

## `lib/models.dart`

- `DayRecord` — `date, steps, activeMinutes, distanceKm, calories`, `goalFraction`
  (`:1-20`).
- `SleepStageSlice` — `stage` (`light|deep|rem|awake`), `startMinute`, `minutes`
  (`:23-34`).
- `SleepSession` — `start, end, totalMinutes, deepMinutes, remMinutes, stages`,
  `lightMinutes`, `durationLabel` (`:36-69`).
- `enum HrAlertLevel { none, low, high }` and `HrAlertEvent` — in-app alert
  stream payload (`:73-92`).
- `Vitals` — mutable cache of HR, steps, battery, histories, spot results;
  getters `lastSleep`, `totalWeekSteps`, `averageWeekSteps`, `bestDaySteps`
  (`:94-165`).
- `Vitals buildDemoVitals()` — deterministic demo data for source-less tests
  (`:169-221`).

## `lib/store.dart`

- `AppStore extends ChangeNotifier` — constructor accepts `BandSource?`,
  `demo`, `AppPersistence?` (`:14-100`). Key getters: `vitals`, `stepGoal`,
  `haptics`, `autoSync`, `hrAlerts`, `hrLow/hrHigh`, `reminders`, `quietHours`,
  `onboarded`, `connected`, `connecting`, `syncing`, `toast`, `liveHrPhase`,
  `liveHrStatus`, `capabilities`, `boundDeviceId`, `apiKey`, `hasApiKey`,
  `lastError`, `lastErrorAt`, `hrAlertEvents`, `activeHrAlert`, `retentionDays`,
  `syncIntervalMinutes` (`:150-202,462-472`).
- Methods: `supports(action)` (`:193`), `connect/disconnect/sync` (`:345-398`),
  `setStepGoal/setHaptics/setAutoSync/setHrAlerts/setHrLow/setHrHigh/
  setReminders/setQuietHours` (`:412-496`), `pruneHealthData(days)` (`:428`),
  `setRetentionDays/setSyncIntervalMinutes` (`:463-475`),
  `finishOnboarding/restartOnboarding` (`:498-509`), `sendRaw` (`:513`),
  `unbind` (`:527`), `measure(rtype, {count})` (`:546`), `persistVitals` (`:594`),
  `replaceVitals` (`:642`), `showMessage/clearToast` (`:648-677`).

## `lib/ble.dart`

- Constants: `kService`, `kWrite`, `kNotify`, `kSppService`, `kSppNotify`,
  `kSppWrite` (`:13-18`).
- `enum BandLinkState` (`:20`), `enum LiveHrPhase { idle, searching, locked }`
  (`:25`), `LiveHrLockTracker.observeHrFrame/reset` (`:29-45`), `BandStatus`
  (`:47-55`).
- `BandReading` — null fields mean "no new value": HR, RRI, battery, charging,
  hrBatch, steps, firmware, HRV, SpO₂ + hourly `spo2Series`, capabilities,
  deviceId/name, stress/HRV/BP spot values, `days`, `sleep` (`:57-135`).
- `BandSource` — `status`, `readings`, `connect`, `disconnect`, `startLiveHr`,
  `stopHr`, `sync`, `lastSyncDetail`, `sendRaw`, `preferredDeviceId`, `measure`,
  `unbind`, `dispose` (`:137-171`).
- `BleBandSource implements BandSource` — real GATT transport, `capabilities`
  getter (`:173-221`); `spo2ReadingFromBcBody(body, protocol)` (`:61-69`).

## `lib/protocol.dart`

- Constants and helpers: NUS/bc UUIDs, `bcMagic/bcLogin/bcInit/bcSleep/bcSpo2`,
  cmd IDs (`:24-60`), `OpenH59Rt` rtype ids (`:63-71`), sleep stage map (`:73-79`),
  `openH59Checksum`, `crc16Modbus`, BCD/LE helpers, `h59Hex` (`:89-134`),
  `makeH59Packet` (`:141`), `bcFrame` (`:192`).
- Decoders: `H59FrameDecoder.add/clear` (`:153-188`), `BcFrame` (`:207`),
  `BcFrameDecoder.add/clear` (`:234-277`).
- Typed data: `BpResult:309`, `DeviceCapabilities.supports:331-419`,
  `deviceSupportsAction(caps, action):410`, `BatteryStatus:422`,
  `RealtimeSample:431`, `HrSample:448`, `SlotSample:456`, `StepSample:465`,
  `Spo2Hour:475`, `SleepDayRaw:486`, `SleepSegment:495`, `SleepDetail:504`.
- `OpenH59Protocol` (`:947`) builders `:959-992`: `setTime`, `battery`,
  `readCapabilities`, `unbindFrames`, `setHrLogging`, `readHrLogging`,
  `startMeasure`, `stopMeasure`, `requestHrHistory`, `requestStressHistory`,
  `requestHrvHistory`, `requestSteps`, `requestSleepHistory`, `bindBcChannel`,
  `requestSpo2History`, `requestSleepNights`; parsers `:996-1040`:
  `parseSetTimeResponse`, `parseBatteryResponse`, `parseRealtimeResponse`,
  `parseBpMeasure`, `parseHrHistoryResponse`, `parseSlotResponse`,
  `parseStepsResponse`, `parseSleepHistoryResponse`, `decodeBcFrame`,
  `parseSpo2Response`, `parseSleepBlobResponse`.
- Conversions `toDayRecords:894`, `toSleepSession:916`; AI summary types
  `AiBpSample:1051`, `AiSamples:1060`, `AiSummary:1162`, `buildAiSummary:1313`.
  `AiSummaryBuilder.samplesFromVitals` lives in `data_features.dart:468`.

## `lib/screens.dart`

`TodayScreen:36`, `InsightsScreen:311`, `TrackScreen:616`, `BandScreen:990`,
`SettingsScreen:1151`, `DetailScreen:1369`. These are UI-only public widgets;
all state comes from the injected `AppStore`.

## `lib/features.dart`

`VitalsDetailScreen:317`, `SleepDetailScreen:570`, `SportScreen:1116`,
`AlarmsScreen:1387`, `FindBandScreen:1727`, `DeviceSettingsScreen:1905`,
`DataScreen:2223`, `HealthAiOutcome:2582`, `HealthAiService:2613`,
`StubHealthAiService:2622` (always reports unavailable),
`GeminiHealthAiService:2636` (real adapter), `AiInsightsScreen:2656`,
`ActivityRingsScreen:2852`, `OnboardingPermissionsScreen:3072`.
`kSportTypes` is the static 176-entry vendor sport catalogue (`:937`).

## `lib/device_features.dart`

- `DeviceCmd:32`, `enum ProtocolConfidence { verified, inferred, stub }:71`,
  `DeviceFeatureSpec:83`, `MusicAction:98`, `PushType:111`, `TouchApp:122`,
  `DeviceControl:143` (pure frame builders with explicit privacy gate),
  `WeatherDay:408`, `WeatherSync:430`, `BandContact:463`, `ContactsSync:475`.
- `enum DfuStep:537`, `enum OtaState:547`, `DfuResult:562`, `OtaProgress:581`,
  `DfuPlatform:608`, `StubDfuPlatform:627`, `MethodChannelDfuPlatform:667`,
  `OtaManager:780`.
- `WatchfaceInfo:935`, `WatchfaceResult:947`, `WatchfaceProgress:965`,
  `WatchfacePlatform:976`, `StubWatchfacePlatform:995`,
  `MethodChannelWatchfacePlatform:1025`, `WatchfaceManager:1118`,
  `DeviceControlScreen:1259`.

## `lib/data_features.dart`

- `healthExportSchemaVersion = 1:35`, `healthExportKind:39`,
  `buildExportFilename:44`, `HealthExporter` (`toJsonMap:60`, `exportJson:96`,
  `exportJsonBytes:99`, `exportCsv:107`, `exportCsvBytes:145`).
- `ImportResult` sealed hierarchy `:166-187`; `HealthImporter.importBytes:198`,
  `importJson:206` (strict marker/version validation, skips bad rows).
- `AiPromptResult` (`AiPromptReady:404`, `AiPromptBlocked:413`),
  `AiSummaryBuilder.build/buildPrompt:437,453`,
  `samplesFromVitals:468`.
- `SavedAiReport:573`, `AiReportStorage:621`, `MemoryAiReportStorage:629`,
  `SharedPreferencesAiReportStorage:644`, `AiReportStore:667`
  (`init`, `reload`, `history`, `latest`, `save`, `clear`),
  `DataManagementScreen:768`.

## `lib/ai.dart`

- `HealthReport` (`quickSummary`, `fullAnalysis`, `recommendations`,
  `generatedAt`, `toJson`) `:10-29`.
- `enum AiFailureReason:32`, `AiException:71`, `AiCancelledException:81`,
  `AiResult` sealed hierarchy (`AiSuccess:91`, `AiUnavailable:98` with
  `displayMessage:105`).
- `AiConfig:129` — `defaultModel = 'gemini-3-flash'` (`:130`), `defaultBaseUrl`
  (`:131`), `recommendedModels` (`:135`), `apiKey`/`hasApiKey`/`clearApiKey`
  (`:154-160`), `model`/`baseUrl` setters (`:162-186`), `generateContentEndpoint`
  (`:188`), `enabled` + `enable()/disable()` (`:191-196`).
- `AiCancelToken:207` (`cancel`, `isCancelled`), `GeminiHealthAi:236`
  (`analyze:312`, `analyzeSafe`, `buildHealthPrompt`, `timeout = 60 s:239`).

## `lib/persistence.dart`

`persistenceSchemaVersion = 1:9`; `PersistedDay:12`,
`PersistedSleepStage:49`, `PersistedSleep:78`, `HealthSnapshot:127`;
`AppPersistence:234` (`init:260`, settings getters `:276-295`, setters `:302-319`,
`loadHealthData:324`, `saveHealthData:327`, `pruneHealthData:334`, `clearAll:351`,
`schemaVersion:252`, `usingFallback:258`); JSON helpers `decodeBlob:443`,
`readInt:452`, `readDouble:459`, `readBool:465`, `readString:471`,
`readDate:477`, `readIntList:483`, `readDays:491`, `readSleep:504`.

## `lib/logging.dart`

`logSchemaVersion = 1:4`; `enum LogKind { workout, water, sleep, mindfulness }:7`;
`LogKindX.wireName/fallbackTitle/fromWire:14-36`; `LogEntry:39` with
`toJson/fromJson:60,71`; `WorkoutLog:95` (`shared:100`, `persistenceSink:104`,
`persist:107`, `entries:119`, `recent:121`, `add:124`, `remove:148`, `clear:154`,
`encode:161`, `decode:165`).

## `lib/health_connect.dart`

`enum HealthConnectFailure:9`, `HealthConnectException:22`,
`HealthConnectWriteResult:33`, `HcSleepStage:57`, `HcRecord:78` and record
subclasses `:109-187`, `buildHealthConnectRecords:243`,
`HealthConnectApi.isAvailable:393`, `hasPermissions:405`,
`requestPermissions:426`, `writeVitals:451`.

## `lib/gps_tracking.dart`

`GpsSource` enum `:56`, `gpsBridgeStatus:59`, `GpsPoint:96`, `GpsFix:132`,
`GpsStartResult:185`, `GpsApi:214`, `GpsTrack:300` (distance/pace/TCX),
`GpsTrackingScreen:411`.

## `lib/ecg.dart`

`EcgControlCallback:51`, `unavailableEcgControl:54`, `EcgRiskStatus:59`,
`EcgSession:69`, `EcgDerivedMetrics:121`, `EcgWaveformPainter:151`,
`EcgWaveform:203`, `EcgGuideScreen:251`, `EcgMeasureScreen:390`,
`EcgResultScreen:608`, `EcgHistoryScreen:704`. No acquisition transport is
supplied by the app: the default control fails honestly (`ecg.dart:54-55`).

## `lib/push.dart`

`PushType:8`, `PushKind:32`, `PushEvent:34`, `PushStatus:72`, `PushApi:105`
(`isSupported:111`, `events:120`, `status:128`, `hasNotificationAccess:143`,
`openNotificationSettings:155`, `start:171`, `stop:183`, `setCategoryEnabled:194`,
`sendQuickReply:213`). Events contain metadata only (`push.dart:28-32`).

## `lib/ui.dart` and `lib/theme.dart`

`IosPage:10`, `IosSection:52`, `IosRow:99`, `MetricCard:194`, `SparkBars:265`,
`IosButton:295`, `TrendChart:333`, `BarChart:386`, `StepsChart:549`,
`BatteryRing:612`, `FloatingTabBar:664`, `ToastPill:725`. Theme tokens:
`IosColor:16`, `IosType:62`, `IosSpace:102`, `IosRadius:111`.
