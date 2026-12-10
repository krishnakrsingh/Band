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
- `CallControlSection` (live band call-button permission status, shared by
  Permissions & Alerts).

## `device_settings.dart`
- `RemindersScreen` (canonical persisted reminder state + alarm editor link).
- `BandControlsScreen` (action button mappings, tap window, HR sampling,
  firmware gesture).
- `PowerDiagnosticsScreen` (battery saver, find-phone test, diagnostics,
  reboot / close Bluetooth / factory reset with confirmations).
- Shared `_DeviceCommandMixin`: one `sendDevice` (honest "not wired" +
  GATT-acceptance semantics) and one destructive-action confirmation.

## `features.dart`
- `SleepDetailScreen`; `SportScreen`; `kSportTypes`; `kUniqueSportIds`;
  `kSportTypeCount`; `AlarmsScreen`; `DataScreen`;
  `HealthExporter` re-export consumers; `HealthAiService`;
  `GeminiHealthAiService`; `HealthAiOutcome`; `AiInsightsScreen`;
  `PermissionsAlertsScreen` (the ONE permissions destination);
  `PermissionExplainers`; `PermissionGrantButtons`; `PermissionActions`;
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

## `metric_detail.dart`
- `MetricDefinition`; `kMetricDefinitions`; `metricById`; `metricByName`;
  `supportedMetrics`; `metricRangeLabels`; `MetricSeries` (values, real times,
  real axis labels); `metricSeries`; `formatMetricTimestamp`;
  `metricValueFormat`; `MetricValue`; `metricValue`; `MetricStat`;
  `metricStats`; `metricDetails`; `pastDayRows`; `MetricDetailScreen` (stateful
  range selector); `metricDetailSlivers`.
- One registry + data source + page for HR, steps, SpO₂, blood pressure, stress
  and HRV. Sleep is `specialized: true` and keeps `SleepDetailScreen`.

## `screens.dart`
- `TodayScreen`; `InsightsScreen`; `TrackScreen`; `BandScreen`;
  `SettingsScreen`; shared `SleepStageBar` usage.
- `InsightsScreen` renders the shared metric registry (capability-gated pills,
  per-metric ranges) and opens `MetricDetailScreen` via `onMetric`.
- `SettingsScreen` sections are built from per-row specs, so search filters
  individual rows and keeps the no-results state.

## `ui.dart`
- `IosPage`, `IosSection`, `IosRow` (incl. `destructive`), `MetricCard`,
  `SparkBars`, `EmptyState`; `SleepStageBarsPainter`, `SleepStageBar`.
- `IosIcon` in `theme.dart`: the one icon language (sizes `nav`/`row`/`action`/
  `status`/`empty`; colours `primary`/`secondary`/`muted`/`active`/`success`/
  `warning`/`destructive`). Rows render bare neutral glyphs; colour is passed
  only when it communicates state.
- `IosButton` with `enabled`, `secondary` and `destructive` variants (solid
  blue = the one primary action, tinted = supporting, red = irreversible).
- `BarChart`, `StepsChart`, `BatteryRing`, `FloatingTabBar`, `ToastPill`.
- Shared `SwitchRow`, `SliderRow`, `PillSelector`, `ConnectToggle`, `SyncButton`
  (switch/slider rows merge semantics; connect/sync are guarded while busy).
- `kFont`, `h59Theme()`, spacing in theme. Shared formatting in
  `formatting.dart`: `kNoData`, `numOrDash`, `hm`, `minutesLabel`,
  `shortMinutesLabel`, `durationLabel`, `friendlyDate`, weekday/month + date
  helpers.

## `onboarding.dart`
- `OnboardingScreen`; three-page flow; skip / continue / shared permissions.

## `push.dart`
- `PushEvent`, `PushStatus`, `PushCategory`, `kPushCategories`,
  `kPushDefaultEnabled`, `PushApi`, `PushRulesGateway`, `NativePushGateway`,
  `BandPushBridge`.
- Category byte only; no message content.
- Native `sendQuickReply` + Dart `PushApi.sendQuickReply` facade exists but no
  app UI currently calls it; no quick-reply promise is shown to users.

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
