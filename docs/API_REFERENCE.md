# Public Dart API — current state

**Date:** 10 Dec 2026
Concise index; code is source of truth. Private `_` helpers omitted.

## `main.dart`
- `main`; `H59App`; `AppShell`.

## `store.dart`
- `AppStore`; `LiveHrPhase`; `LiveHrStatus`; `HrAlertLevel`; `HrAlertEvent`;
  `BandReading` re-exports where supplied by transport; `TapBurst`-related
  actions come from `band_taps.dart`.
- Connection `connect`, `disconnect`, `sync`, `sendRaw`.
- Vitals `vitals`, `replaceVitals`, `persistVitals`, `clearToast`,
  `showMessage`; capability `supports`.
- Heart rate `setHrAlerts`, `setHrLow`, `setHrHigh`, `setHrIntervalMin`,
  `measure`, `requestHrDay`, `liveHrStatus`, `liveHrPhase`.
- Sleep `readSleepDetails`, `setSleepGoalMinutes`, `sleepGoalMinutes`.
- Sport `sendRaw` frames; `syncSportPlus` through source; `sync`.
- Reminders `setReminders`, `setQuietHours`, `setSedentaryReminder` frames
  via `DeviceControl`; `setStepGoal`, `setSyncIntervalMinutes`, `setAutoSync`.
- Alarms `loadAlarms`, `saveAlarms`; slots are `DeviceControl`.
- Action `tapAction`, `setTapAction`, `setTapWindowMs`, `tapWindowMs`,
  `lastBurst`, `lastBurstGapsMs`, `lastBurstAction`, `pendingTapCount`,
  `actionApps`, `loadActionApps`, `actionLabel`, `callControl`.
- AI `aiOptedIn`, `setAiOptedIn`, `hasApiKey`, `setApiKey`, `onAiConsentRevoked`.
- Privacy `wipeAllData`, `restartOnboarding`, `finishOnboarding`, `onboarded`;
  `onDataWiped`.
- Data `retentionDays`, `setRetentionDays`, `pruneHealthData`.
- Local `haptics`, `setHaptics`, `tap`, `quietHours`.
- Calls `callControl`; band call actions.

Exact signatures live in `lib/store.dart`; some names above refer to frame
builders rather than direct `AppStore` members.

## `ble.dart`
- `BandSource` contract; `BleBandSource`.
- `BandStatus`, `BandLinkState`; `BandReading`; reading kinds.
- `LiveHrPhase`, `LiveHrLockTracker`, `LiveHrSmoother`.
- `connect`, `disconnect`, `sync`, `syncSportPlus`, `sendRaw`, `measure`.
- `readSleepDetails`, `requestHrDay`, `syncDay`, `reconnect` policy helpers
  where implemented.
- `preferredDeviceId`, `preferredDeviceName`, `supports`, `capabilities`,
  `lastSyncHadData`, `lastSyncDetail`, `lastError`.
- `parseBcSpo2`, sleep / sport-plus routing, protocol utilities re-exported
  by protocol.

## `protocol.dart`
- `makeH59Packet`; `buildSetTimePacket`; CRC helpers; frame decoders.
- `H59Frame`, `BcFrame`, `BcFrameDecoder`, `H59FrameDecoder`.
- `DeviceCapabilities`; capability parsing.
- Vitals / `Vitals`-adjacent samples in models; `TimedReading`,
  `SleepSession`, `SleepStageSlice`, `SportSession`, `NapSession`, `NapStage`,
  `SportSample`, `SpO2Sample`.
- Builders for alarms / reminders / HR / touch / sport where present.
- Parsers for HR history, steps, stress, HRV, SpO₂, sleep, sport-plus, naps,
  call, device notify, capability, firmware / battery.
- `AiSamples`, `AiSummary`, `buildAiSummary`, `samplesFromVitals` adapter in
  `data_features.dart`, AI prompt generation.
- `h59MidnightForOffset`, date helpers; `kSportTypes` in features.

## `device_features.dart`
- `DeviceCmd`; `DeviceControl`; `TouchApp`; find / notify; clock; alarms;
  reminders; HR; touch; sport; power; `closeBluetooth`; `factoryReset`;
  `notifyCategory`.
- `DeviceControlScreen`; `onCommand`; `onOpenAlarms`; confirmation helpers.

## `features.dart`
- `VitalsDetailScreen`; `SleepDetailScreen`; `SportScreen`; `kSportTypes`;
  `AlarmsScreen`; `FindBandScreen` (registered; inline Band action also
  exists); `DataScreen`; `HealthExporter` re-export consumers;
  `HealthAiService`; `GeminiHealthAiService`; `HealthAiOutcome`;
  `AiInsightsScreen`; `OnboardingPermissionsScreen`; `PushRulesScreen`;
  `kPushCategories`; `kNoData`.
- Conditional widgets; honest empty states; confirmation dialogs; searchable
  sport picker.

## `data_features.dart`
- `healthExportSchemaVersion`; `healthExportKind`; `buildExportFilename`.
- `HealthExporter`; `HealthImporter`; `ImportResult`; `ImportSuccess`;
  `ImportFailure`.
- `AiSummaryBuilder`; `AiPromptResult`; `AiPromptReady`; `AiPromptBlocked`.
- `SavedAiReport`; `AiReportStorage`; `MemoryAiReportStorage`;
  `SharedPreferencesAiReportStorage`; `AiReportStore`.

## `screens.dart`
- `TodayScreen`; `InsightsScreen`; `TrackScreen`; `BandScreen`;
  `SettingsScreen`; `DetailScreen`; shared `SleepStageBar` usage.
- Sleep redirect in `DetailScreen('Sleep')`; Battery no longer opened from
  Today.

## `ui.dart`
- `IosPage`, `IosSection`, `IosRow`, `MetricCard`, `SparkBars`, `IosButton`;
  `SleepStageBarsPainter`, `SleepStageBar`.
- `TrendChart`, `BarChart`, `StepsChart`, `BatteryRing`, `FloatingTabBar`,
  `ToastPill`; `kFont`, spacing in theme.

## `onboarding.dart`
- `OnboardingScreen`; four-page flow; skip / continue / permissions.

## `push.dart`
- `PushEvent`, `PushStatus`, `PushCategory`, `kPushCategories`,
  `kPushDefaultEnabled`, `PushApi`, `PushRulesGateway`, `NativePushGateway`,
  `BandPushBridge`.
- Category byte only; no message content.

## `ai.dart`
- `AiConfig`, `GeminiHealthAi`, `HealthReport`, `AiResult`, `AiSuccess`,
  `AiUnavailable`, `AiCancelToken`; safe analysis; aggregated prompt;
  provider errors; no fabricated output.

## `persistence.dart`
- `AppPersistence`; `HealthSnapshot`; `Vitals` persistence; settings; keys;
  schemas; retention pruning; clear / wipe; alarms; AI key; AI consent;
  onboarding; saved band binding.

## `app_info.dart`, `theme.dart`, `call_control.dart`, `band_*.dart`
- `kAppVersion`.
- `IosType`, `IosColor`, `IosSpace`, `IosRadius`, `adaptive`, `kFont`.
- `CallControlApi`, `MethodChannelCallControl`.
- Band action/tap event types + native bridges.
