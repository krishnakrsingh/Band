# QWatch Pro → Flutter: Complete Feature-Parity Specification

**Status:** Feature inventory and UX/flow mapping (evidence-backed). This document is the
authoritative build target for **full feature parity**, per the user's explicit goal. It
supersedes the "deliberately skip novelty features" decision in `PRODUCT.md` §4b — that
decision is no longer in force. No competitor UI was used as a visual reference; only
feature names, data schemas, capability flags, permissions, SDK APIs and activity/flow
names were analysed.

**Method:** static analysis only.
- APK `C:\Users\krish\AppData\Local\Temp\qwatchpro.apk` — `com.qcwireless.qcwatch`,
  versionName `1.0.3.61`, versionCode 237, minSdk 26, targetSdk 36. DEX string pools
  (72 229 + 55 031 strings), Room `CREATE TABLE` statements, `aapt dump badging`,
  `aapt dump resources`, binary manifest tree, asset list.
- Vendor SDK sample `C:\Users\krish\AppData\Local\Temp\vendor\sample\` — Kotlin/Java source,
  manifests, resources, and `qring_sdk_1.0.0.60.aar` (1 075 classes).
- Existing `docs/PRODUCT.md` and `docs/UI_STRATEGY.md` (our target screens and design system).

**Evidence tags used below:** `[DB]` Room schema / DAO SQL in DEX · `[D]` DEX string ·
`[M]` manifest permission/component · `[SDK]` method/class in vendor AAR or sample code ·
`[A]` APK asset · `[B]` BLE protocol fact already verified on hardware in `PRODUCT.md` §5.

---

## 1. Evidence base

### 1.1 Room database (complete table inventory found in DEX `[DB]`)

| Table group | Tables | What it tells us |
|---|---|---|
| Steps / distance / calories | `step_total`, `step_detail`, `target_entity` | Daily totals + intraday buckets with `counts`, `miles`, `calories`, `total_active_time`; goals for steps/calorie/distance/sport time/sleep time. |
| Sleep | `sleep_total`, `sleep_detail`, `sleep_lunch_protocol`, `sleep_new_protocol` | Two generations of sleep protocol; total/deep/light/REM/awake, start/end, nap (`lunch`) list — must support both. |
| Heart | `heart_rate_detail`, `manual_heart_entity`, `app_heart` | Device history, manual entries, app-side entries. |
| HRV | `hrv_detail`, `hrv_manual` | Device RRI-derived HRV + manual values. |
| SpO₂ | `blood_oxygen`, `blood_oxygen_manual` | `min_array`/`max_array` per day. |
| Blood pressure | `blood_pressure`, `blood_pressure_manual` | SBP/DBP, measurement location, averages/min/max. |
| Glucose | `blood_sugar`, `app_sugar`, `app_continuous_sugar` | Device sugar + app sugar + continuous glucose (min/max per hour). |
| Temperature | `temperature_entity`, `app_temperature` | Continuous and one-shot/m manual temperature, `min` flag, upload markers. |
| Stress / pressure | `pressure_detail`, `pressure_manual`, `BlePressure`, `PressureRsp` | Vendor calls stress "pressure" (0–100 scale); interval + manual + settings. |
| Body battery | `body_battery` | Derived energy score with `consume`, `charge`, `recovery_rate`, `deep_sleep_hours`, `avg_heart`, `avg_hrv`, `points_json`, `state`, `confidence`, `frozen_since`, pre/post-sleep fields. |
| ECG | `qc_ecg_entity`, `ecg_measurement_analysis`, `ecg_risk_analysis_cache` | Raw waveform JSON, `sample_rate_hz`, device heart samples/packets, QTC, RMSSD, waveform, risk state, cached risk reports keyed by fingerprint + rule version. |
| UV | `ultra_violet_detail` | Intraday UV index history. |
| GPS / sport | `gps_detail`, `sport_plus_detail`, `strava_gps_export`, `strava_sync_task` | Tracks with polyline JSON, sport type, duration/distance/calories/steps/HR interval; Strava upload queue with retries. |
| Reduce fat / weight | `reduce_fat_detail` | gender/age/height, monthly + daily goals, weight, weight_change, plan, calorie_goal, generated image(s). |
| Menstruation | `menstruation` | start/end/duration per month, alarm flag. |
| Muslim / prayer | `muslim_detail`, `muslim_total`, `worship_time_entity`, `quran_entity`, `anla_name_entity`, `customer_praise_entity` | Prayer counts by interval/day, worship times with offset/advance reminders, Quran content (zh/en/ar), 99 names with collections, praise counts. |
| Meeting / audio | `meeting_entity`, `audio_file_entity`, `transcription_daily_usage`, `transcription_quota_session` | Audio path, theme/name, JSON transcript, summary, todo, mind map, transcription progress/language; per-user quota ledger. |
| AI analysis | `ai_analyze_entity` | `analyze_type`, `content`, `score`, `language_code`, time range, cache eligibility. |
| Device config | `device_setting`, `message_push`, `sync_entity`, `target_entity`, `user` | Per-device settings blobs, per-package notification switches, last-sync cursors, profile/goals. |
| Watchfaces / media | `watch_face`, `watch_face_index`, `watch_theme_face`, `watch_wallpaper_face`, `custom_face`, `pay_watch_face`, `music_to_device`, `song_menu`, `ebook_entity`, `contact_entity`, `feedback` | Market + custom faces, themes, wallpapers, paid faces, music/ebook/contact sync, feedback. |

Third-party DBs found: WorkManager (`WorkSpec`, `WorkTag`, `WorkName`, `WorkProgress`,
`SystemIdInfo`), OkDownload (`breakpoint`, `block`, `okdownloadResponseFilename`), AMap
location caches (`AP`, `CL`, `RGCAREA`, `RGCPOI`, `RGCROAD`, `RGCSITE`, `RGCUPDATE`,
`galdata_new`, `wof`, `hstdata`, `locStateData`) — these are implementation detail of
GPS/location/download features, not separate user features.

### 1.2 Capability flags (DEX, full set) `[D]`

| Flag(s) | Meaning / feature gated |
|---|---|
| `Action_SupportHeart`, `Action_SupportSleep`, `Action_hrvSupport`, `Action_last_step` | HR, sleep, HRV, last-step sync. |
| `Action_pressureSupport`, `Action_bloodSugarSupport`, `Action_temperature`, `action_temperature_200` | Stress, glucose, temperature (incl. 0.01 °C/200-scale variant). |
| `action_support_ecg`, `action_ecg_contact_on_back` | ECG + electrodes on band's back (measurement posture differs). |
| `action_support_body_battery`, `action_support_ultra_violet`, `action_support_reduce_fat` | Body battery, UV, weight-loss program. |
| `action_support_audio`, `action_support_audio_coding`, `action_audio_is_opus`, `Action_JieLiMusic`, `Action_lyricsSupport` | BLE audio / lyrics (Jieli + Realtek codecs). |
| `action_support_muslim`, `Action_muslimNotification`, `Action_muslimUserTarget`, `Action_Action_muslimDefaultTarget`, `Action_last_pray_location` | Prayer times,目标, location, notifications. |
| `action_support_wifi_import`, `Action_device_wifi_name/pwd/ip/port` | Wi-Fi file import (recordings). |
| `ACTION_supportNotification`, `Action_supportCallReminder`, `Action_MessagePushDeviceSupport`, `Action_smsQuickText`, `Action_SupportContact`, `Action_otherSoftwarePush`, `Action_forwardPhoneNumber`, `Action_Pending_Push_*` | Notification/call/SMS bridge, quick replies, contacts, call forwarding. |
| `ACTION_supportAlarm`, `ACTION_supportDrink`, `ACTION_supportLongSit`, `Action_supportDoNotDisturb`, `Action_disturbFlag`, `Action_manualDND` | Alarms, drink reminder, sedentary reminder, DND. |
| `Action_GPSSupport`, `Action_gpsLocationTime`, `Action_Gps_Warming`, `Action_Action_gpsPermission` | On-band GPS, location time sync, A-GPS warming. |
| `Action_musicSupport`, `Action_AlbumSupport`, `Action_Ebook`, `Action_support4G`, `Action_smartCard`, `Action_smartEyeMask`, `Action_ringTouchOnly`, `Action_RoundScreen`, `Action_screenBand` | Music, album, ebook, eSIM/e-card, smart eye mask, touch-only/round/screen-band device variants. |
| `Action_deviceAvatarSupport`, `Action_deviceThemeSupport`, `Action_deviceWallpaperSupport`, `Action_watchFaceApiFlag`, `Action_maxWatchFace`, `Action_watchFaceMarketVersion`, `Action_serverMarketSize` | Avatars, themes, wallpapers, watchface API/marketplace. |
| `action_newSleepProtocol`, `Action_Support_REM`, `Action_Support_showPlate` | New sleep protocol, REM, plate display. |
| `action_ai_analyze`, `action_support_analyze`, `action_last_ai_analyze_time`, `action_last_reduce_fat_ai_analyze_time` | AI health analysis. |
| `action_support_meeting_record`, `action_support_friends`, `action_support_lover`, `action_new_praise`, `action_lover_interactive_count`, `action_lover_last_interactive_time`, `Action_LOVER_REMIND_*` | Meeting recording, friends, lover/couple features. |
| `Action_batteryLow`, `Action_batteryWarmingOpen`, `Action_warming*`, `action_last_step`, `Action_lastSyncTodaySteps`, `Action_LAST_TOADY_UPLOAD_STEP*` | Battery alerts, background sync warming/whitelist/lock, step upload. |
| `action_not_support_take_photo`, `Action_UserPhotoAction`, `Action_DeviceActionList`, `Action_CustomTarget`, `Action_DeviceNotScreen`, `Action_devTest_development` | Camera capability negation, user photo/actions, custom targets, screenless devices (our case!), dev mode. |
| `action_use_24_hour_format`, `Action_Language_Curr`, `Action_China_App`, `Action_supportCs`, `Action_GoogleFit`, `Action_csChatLogin` | 24 h clock, language, China SKU, customer service, Google Fit, chat login. |

### 1.3 Permissions requested by QWatch Pro `[M]`

Bluetooth scan/connect/advertise, location (fine/coarse/background/extra commands),
`NEARBY_WIFI_DEVICES` (Wi-Fi recording import), contacts read/write, `CALL_PHONE`,
`READ_PHONE_STATE`, `READ_CALL_LOG`, `ANSWER_PHONE_CALLS`, `READ_PHONE_NUMBERS`,
`RECEIVE_SMS`, `READ_SMS`, `CAMERA`, `RECORD_AUDIO`, `POST_NOTIFICATIONS`, vibration,
wake lock, foreground service, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`,
`BIND_NOTIFICATION_LISTENER_SERVICE`, `WRITE_SETTINGS`, `DEVICE_POWER`,
`INTERACT_ACROSS_USERS`, `SCHEDULE_EXACT_ALARM`, internet, storage (legacy).
This confirms the app is a phone-side bridge for calls/SMS/notifications, a recorder, a
camera remote, and a background sync service.

### 1.4 Vendor SDK API surface (AAR class names, grouped) `[SDK]`

- `com.oudmon.ble.base.bluetooth.BleOperateManager` — `manualModeHeart/BP/Hrv/SpO2/Pressure`,
  `addOutDeviceListener`, `removeOthersListener`, connection state.
- `com.oudmon.ble.base.communication.CommandHandle` — `executeReqCmd(req, callback)`,
  `executeReqCmdNoCallback`, `addNotifyListener`.
- `com.oudmon.ble.base.communication.req.*` — 60+ request/response command pairs:
  `SetTimeReq`, `TimeFormatReq`, `DeviceSupportReq`, `BatterySavingReq`, `BindAncsReq`,
  `SetANCSReq`, `DndReq`, `FindDeviceReq`, `HeartRateSettingReq`, `StartHeartRateReq`,
  `StopHeartRateReq`, `RealTimeHeartRate`, `HRVReq`, `HrvSettingReq`,
  `BloodOxygenSettingReq`, `BpSettingReq`, `PressureReq`, `PressureSettingReq`,
  `SugarLipidsSettingReq`, `ReadHeartRateReq`, `ReadSleepDetailsReq`, `ReadAlarmReq`,
  `SetAlarmReq`, `ReadDrinkAlarmReq`, `SetDrinkAlarmReq`, `SetSitLongReq`,
  `ReadBandSportReq`, `ReadDetailSportDataReq`, `ReadTotalSportDataReq`, `TargetSettingReq`,
  `MenstruationReq`, `MuslimReq`, `MuslimTargetReq`, `AgpsReq`, `CameraReq`,
  `MusicSwitchReq`, `NotificationEventNotifyReq`, `TouchControlReq`, `PalmScreenReq`,
  `DialIndexReq`, `PhoneIdReq`, `PhoneSportReq`, `DisplayClock/Time/Style/OrientationReq`,
  `BrightnessSettingsReq`, `DegreeSwitchReq`, `WeatherForecastReq`, `AppRevisionReq`,
  `BluetoothCloseReq`, `BluetoothEnableReq`, `SimpleKeyPowerOffReq`, `RestoreKeyReq`,
  `PushMsgUintReq`, `MixtureReq`, `IntellReq`.
- `LargeDataHandler` — bulk transfer: `syncBloodOxygenWithCallback`,
  `syncSleepList(new/old callbacks)`, `syncIntervalHeartRateWithCallback`,
  `readAlarmWithCallback`, `writeAlarm`, `syncContactMore`, QR-code and Wi-Fi-record
  responses, interval SpO₂/temperature entities.
- `FileHandle` / `RecordHandle(V2)` / `DfuHandle` — file transfer, watchface/OTA streaming,
  recording download and PCM/Opus/Speex decoding, Wi-Fi transfer sessions, progress
  callbacks, resume state.
- `SportPlusHandle` — `syncSportPlus`, `cmdSummary`, `SportPlusType`, `SportTypeConstants`.
- `communication.sport.*` — `SportLocation`, `SportPlusData`, `SportPlusEntity`.
- `responseImpl.*Listener` — device/ sport notify, camera notify, music command, phone
  notify, package-length listeners (band → phone events).
- `util.MessPushUtil.pushMsg(type, text)` — notification/SMS push to band.
- `recording.*` — 40 classes for recording import (Wi-Fi connection gate, retry policy,
  quota sessions, Opus→PCM decoder, storage/share policies).
- `com.realsil.sdk.bbpro.*` / `com.jieli.jl_audio_decode.*` / `org.jvcompress.*` —
  Realtek BLE audio (ANC, equalizer, hearing, spatial audio, keymapping, multilink, OTA),
  Jieli audio decode, LZO compression. These are audio-device SDKs bundled in the AAR;
  they map to `action_support_audio` features.
- `com.oudmon.ble.base.communication.rsp.HealthEcgRsp` — raw ECG packet response.

### 1.5 Screen/flow inventory (activity names only — no visual reference) `[D]`

197 activities/services/receivers. Grouped:
- **Connect/device:** `DeviceBindActivity`, `DeviceConnectWarmingActivity`, `DeviceFirmwareUpdateActivity`, `ChinaDeviceFirmwareUpdateActivity`, `WatchFileDismissActivity`, `MoreSettingActivity`, `HealthyCheckActivity`, `BandRevisionActivity`, `HeartDetectionActivity`, `AppLockActivity`, `LoadingActivity`.
- **Health home:** `HeartActivity`, `HeartRateGuideActivity`, `HeartRateDataDetailActivity`, `ExerciseHeartGuideActivity`, `AppHeartDetailActivity`, `HrvActivity` + guides/details, `BloodOxygenActivity` + guide/detail, `BloodPressureActivity` + guide/detail/manual detail + `BloodPressureSettingActivity`, `BloodSugarActivity` + guide/detail, `BodyBatteryActivity` + guide/more/week-month, `TemperatureActivity` + guide/detail, `RingPressureActivity` + detail, `RingUltraVioletActivity` + detail, `SleepActivity`, `StepActivity`, `OneKeyCheckActivity`.
- **Sport/GPS:** `SportActivity`, `SportPrepareActivity`, `SportGoActivity`, `SportGoWithTypeActivity`, `SportRunningActivity`, `SportDetailCalorieActivity`, `SportDetailDistanceActivity`, `GpsActivity`, `GpsPrepareActivity`, `GpsRunActivity`, `GpsMapActivity`, `GpsHistoryActivity`, `TrackingService`.
- **Notifications/phone bridge:** `MessagePushActivity`, `OtherSoftwareActivity`, `SmsReceiver`, `XPhoneStateReceiver`, `MyNotificationService`, `MyFirebaseMessagingService`, `QuickSmsActivity`, `QuickSmsInputActivity`, `CallForwardingActivity`, `CallPhoneNumberInputActivity`, `ContactActivity`, `ContactSelectActivity`, `DisturbActivity`, `AiReminderActivity`, `DrinkActivity`, `LongSitActivity`.
- **Device controls/media:** `CameraActivity`, `PhotoPickerActivity`, `ImageRoomInActivity`, `MusicManagerActivity`, `MusicSelectActivity`, `MyMenuMusicActivity`, `JieLiMusicManagerActivity`, `JieLiBleMusicManagerActivity`, `AlbumActivity`, `AlbumToDeviceActivity`, `EbookManagerActivity`, `EbookSelectActivity`, `CardActivity`, `ECardListActivity`, `ECardGuideActivity`, `PlayFileActivity`, `RecordListActivity`, `RecordingList*Activity`, `FileTranscriptionActivity`.
- **ECG:** `EcgGuideActivity`, `EcgGuideMeasureActivity`, `EcgActivity`, `EcgListActivity`, `EcgDetailActivity`, `EcgRiskAnalysisActivity` + risk models (6 dimensions, ~30 condition labels, radar/segmented views, raw-log export).
- **Weight loss / women's health:** 10 `ReduceFat*Activity`, `MenstruationActivity`, `MenstruationSettingActivity`.
- **Watchface/theming:** `ThemeListActivity`, `ThemeDetailActivity`, `WatchFaceInstallActivity`, `WallpaperDetailActivity`, `DiyWatchFaceSettingActivity`, `SkinSelectActivity`, `DragSelectActivity` (home card ordering).
- **Social/music/prayer:** ~18 Friends/Lover activities (ranking, invites, likes, memorial days, QR code, LoverHealth, LoverSpace), ~25 Muslim/Quran activities (prayer times, Qibla direction, goals, praise, 99 names, Quran chapters/collections), `ConstellationFortuneActivity`, `QcChatActivity`, `ChatSettingActivity`.
- **Meetings:** `MeetingRecordingActivity`, `MeetingDetailActivity`, `MeetingEditActivity`, `MeetingMinuteActivity`, `AudioDetailImportActivity`, `AudioTextEditActivity`, `LocalAudioActivity`, `FileTranscriptionHelpActivity`, quota/delete activities.
- **Integrations/account:** `LoginActivity`, `RegisterActivity`, `ForgetPwdActivity`, `FirstProfileActivity`, `UserProfileActivity`, `GoalSettingActivity`, `ThirdPathSyncActivity` (Google Fit), `StravaCallbackActivity`, `AiHealthAnalysis*Activity` (history/result/V2), `FeedbackActivity`, `WebActivity` (privacy), `GuideActivity`, background-running guides.

### 1.6 APK assets `[A]`

`quran.json` (117 KB — Quran text bundled), `anlaName.json` (13 KB — 99 names),
`assets/skins/{blue,night,pink}.skin` (~27 MB total — theme/skin packs),
`assets/dist/` (Vue-based H5 report/marketplace, Vant UI) — confirms local prayer content,
theme packs, and an embedded web view for reports/marketplace pages.

### 1.7 Verified BLE facts to reuse `[B]`

NUS service `6e400001…`, write `6e400002`, notify `6e400003`; SPP service `de5bf72a…`,
notify/write `de5bf729` (SpO₂/sleep); frame CRC = `sum(bytes[0..14]) & 0xFF`; live HR in
byte 3, RRI in bytes 6–7; ignore HR-history frames with index `0x0d`/`0x0e` in PPG parsing;
call `stopHr()` after live streaming before bulk sync.

---

## 2. How to read each feature row

- **Data** — what the feature produces/persists.
- **Flow** — the user journey (screen names in *our* app: Today, Insights, Track, Band,
  Settings, Detail; "Detail" means a pushed sub-page using the existing detail scaffold).
- **BLE/SDK** — likely commands / data path, inferred from SDK class names and verified
  protocol facts. Exact opcodes are the other agents' remit; this column is a build target.
- **Surface** — which of our screens hosts it (no competitor UI copied).
- **Priority** — P0/P1/P2/P3 build order. **All rows are in scope** (full parity).
- **Approach** — `Dart` (pure Dart/Flutter plugins), `MChannel` (MethodChannel wrapper over
  vendor AAR / native SDK), `Native` (custom native plugin), `Cloud` (HTTP API), or a
  combination. Details in §5.

---

## 3. Feature catalog

### G0 — Foundation: connection, sync, settings, device info (P0)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-001 | Scan & discover band | name, MAC, RSSI | Settings/Band → Add band → scan list → tap | `BleOperateManager` scan; Android BLE scan | Band, Settings | P0 | Dart (`flutter_blue_plus`) |
| F-002 | Pair / bind / reconnect / unbind | bond state, last MAC | Band → Connect; auto-reconnect on launch | `DeviceBindActivity`, `BindAncsReq`, `DeviceManager` | Band | P0 | Dart |
| F-003 | Capability negotiation | bitmask of ~90 flags (§1.2) | On connect, before showing features | `DeviceSupportReq` → `DeviceSupportFunctionRsp`; `action_*` flags | Band, Settings (feature gating) | P0 | Dart |
| F-004 | Set/Read device time + 24 h format | epoch, timezone, format | On connect (automatic); Settings → Clock | `SetTimeReq`, `TimeFormatReq` | Settings → Device | P0 | Dart |
| F-005 | Battery level + charging state | %, charging bool, low-battery alert | Band card; notification on low | `SimpleKeyReq(CMD_GET_DEVICE_ELECTRICITY_VALUE)`, `BatteryRsp`, `DeviceNotifyRsp.TYPE_BATTERY`, `Action_batteryLow` | Band, Today | P0 | Dart |
| F-006 | Firmware/version info | firmware, hardware version | Band → Device info | `AppRevisionReq`, `FirmwareVersionEvent` | Band | P0 | Dart |
| F-007 | Manual Sync (all metrics) | HR, steps, sleep, SpO₂, BP, HRV, temp, stress, sport, glucose, body battery | Today → Sync; or Band → Sync now | `LargeDataHandler` + `Read*Req` + `FileHandle` bulk paths, sequence/resume | Today, Band | P0 | Dart |
| F-008 | Auto-sync + incremental cursors | last-sync ID per metric | Settings → Band → Auto sync | `sync_entity`, `Action_lastTenMinSyncTime`, `Action_LAST_TOADY_UPLOAD_STEP*`, WorkManager-equivalent | Settings | P0 | Dart + native scheduler plugin |
| F-009 | Cached/offline data + "Synced x min ago" | local DB + timestamps | Every screen when disconnected | local DB (`drift`/`Isar`) | All | P0 | Dart |
| F-010 | Live HR streaming | HR bpm, RRI | Today → live tile; Detail → real-time | `RealTimeHeartRate`, `Start/StopHeartRateReq`, notify `PpgDataRspCmd`; call `stopHr()` | Today, Detail | P0 | Dart |
| F-011 | HR history sync (interval) | buckets + values | Detail → HR → history | `ReadHeartRateReq`, `heart_rate_detail`, interval HR callback | Insights, Detail | P0 | Dart |
| F-012 | Today steps/distance/calories | step, distance, kcal, active time | Today tile; Detail → Steps | `SimpleKeyReq(CMD_GET_STEP_TODAY)`, `step_total`, `step_detail` | Today, Insights, Detail | P0 | Dart |
| F-013 | Sleep sessions (both protocols) | total/deep/light/REM/awake, nap, timeline | Today tile; Detail → Sleep | `ReadSleepDetailsReq`, `LargeDataHandler.syncSleepList` (new + old callbacks), `SleepNewProtoResp`, `Action_newSleepProtocol` | Today, Insights, Detail | P0 | Dart |
| F-014 | Goals/targets | steps, kcal, distance, sport min, sleep min | Settings → Band → Goals; Detail → goal line | `TargetSettingReq` read/write, `target_entity`, `Action_CustomTarget` | Settings, Today, Detail | P0 | Dart |
| F-015 | Profile (sex, age, height, weight, BP base, HR max) | user profile | Settings → Profile (onboarding step) | `TimeFormatReq.getWriteInstance(...)` (carries profile), `UserProfileRsp`, `user` table | Settings | P0 | Dart |
| F-016 | Find band (haptic burst) | command ack | Band → Find band | `FindDeviceReq` | Band | P0 | Dart |
| F-017 | HR high/low alerts | threshold + alert event | Settings → Band → HR alerts; alert → notification → Detail | `HeartRateSettingReq(enable, low, high, interval)`, `DeviceNotifyRsp.TYPE_HEART_RATE`, local notification | Settings, Detail | P0 | Dart + local notifications plugin |
| F-018 | Haptics/vibration on phone actions | command ack | Settings → Haptics; used by Find/HR alerts | `CMD_MOTOR_CHECK_VIBRATION`, `CHECK_VIBRATOR`/`DISABLE_VIBRATOR` strings | Settings | P0 | Dart |

### G1 — Health metrics beyond the core (P1)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-101 | SpO₂ history + interval SpO₂ | min/max arrays per day, interval readings, on/off + interval setting | Insights → SpO₂; Detail; Settings → Health | `LargeDataHandler.syncBloodOxygenWithCallback`, `IntervalBloodOxygenEntity`, `BloodOxygenSettingReq`, SPP frames `[B]` | Insights, Detail, Settings | P1 | Dart |
| F-102 | SpO₂ spot measurement | single value | Detail → SpO₂ → Measure | `BleOperateManager.manualModeSpO2`, `Start/Stop Blood Oxygen PPG` | Detail | P1 | Dart |
| F-103 | Blood pressure history + manual entry | SBP/DBP, location, avg/min/max | Insights → BP; Detail; Track → Add BP | `LargeDataHandler` BP sync, `BpDataRsp`, `blood_pressure(_manual)`, `BpSettingReq` | Insights, Track, Detail | P1 | Dart |
| F-104 | BP spot measurement + calibration | SBP/DBP | Detail → BP → Measure (guide first) | `manualModeBP`, `BpReadConformReq`, `BloodPressureSettingActivity` | Detail | P1 | Dart |
| F-105 | HRV history + manual entry | HRV ms, RRI blocks | Insights → HRV; Detail | `hrv_detail`, `hrv_manual`, `HRVReq`, `HrvSettingReq`, RRI block index/sync strings | Insights, Track, Detail | P1 | Dart |
| F-106 | HRV spot measurement | HRV ms | Detail → HRV → Measure | `manualModeHrv` | Detail | P1 | Dart |
| F-107 | Temperature (continuous + one-shot) | °C/°F, min/max, series + once | Insights → Temperature; Track → Add temp | `FileHandle.startObtainTemperatureSeries/Once`, `TemperatureHandle`, `dfu_temperature`, `DegreeSwitchReq` | Insights, Track, Detail | P1 | Dart |
| F-108 | Stress ("pressure") + interval + manual | 0–100 stress value, interval, settings | Today/Insights → Stress; Track → Add; Settings → interval | `PressureReq`, `PressureSettingReq`, `manualModePressure`, `pressure_detail(_manual)`, `IntervalHeartRate`-style callback | Today, Insights, Track, Settings | P1 | Dart |
| F-109 | Blood glucose + continuous glucose | device glucose, app glucose, continuous min/max per hour | Insights → Glucose; Track → Add | `SugarLipidsSettingReq`, `blood_sugar`, `app_sugar`, `app_continuous_sugar`, `BLOOD_GLUCOSE` notify | Insights, Track, Detail | P1 | Dart |
| F-110 | Body battery (derived energy) | value, consume/charge, recovery rate, HR/HRV inputs, state/confidence, hourly inputs | Insights → Body battery; Detail → day/week/month; guide | `body_battery` table, no direct BLE command — computed from sleep+HR+HRV; `action_support_body_battery` | Insights, Detail | P1 | Dart (re-implement algorithm) |
| F-111 | One-key health check | chained HR + SpO₂ + BP + HRV + stress measurements | Today → One-key check → results | `ACTION_OneKeySupport`, `MessPushUtil`-style orchestration, sequential `manualMode*` calls | Today, Detail | P1 | Dart |
| F-112 | Health settings / measurement intervals | enable + interval per metric | Settings → Health | `HeartRateSettingReq`, `BloodOxygenSettingReq`, `PressureSettingReq`, `HrvSettingReq`, `SugarLipidsSettingReq` | Settings | P1 | Dart |
| F-113 | Wear / sensor calibration | calibration state, start/result | Settings → Band → Calibrate sensors | `BandRevisionActivity`, `HeartDetectionActivity`, `ear_stud_revision_step_*`, vendor calibration commands | Settings | P1 | Dart (if opcode known) / MChannel |
| F-114 | PPG raw stream + RRI blocks | PPG samples, RRI block index/data | Detail → Sensor data (advanced) | `PpgDataRspCmd`, `rri_block*`, `Heart Rate PPG`, `Start/Stop Blood Oxygen PPG` | Detail (advanced) | P1 | Dart |
| F-115 | Menstruation cycle tracking | period start/end/duration, alarms | Track → Cycle; reminders | `menstruation` table, `MenstruationReq`, `MenstruationDataRsp`, "Menstruation is N days away" | Track, Settings | P1 | Dart |

### G2 — ECG and diagnostics (P2, with P1 data-acquisition parts)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-201 | ECG measurement guide + posture check | guide steps, contact-on-back variant | Detail → ECG → Guide → Measure | `action_support_ecg`, `action_ecg_contact_on_back`, `ecg_measure_*` strings, `HealthEcgRsp` | Detail | P2 | Dart + MChannel (see §5) |
| F-202 | ECG waveform capture & display | waveform JSON, sample rate, avg HR, device HR samples/packets | Detail → ECG → Measure → waveform → save | `qc_ecg_entity`, `ecg_data_raw`, `ecg_show_raw_waveform`, `HealthEcgRsp` | Detail | P2 | Dart + MChannel |
| F-203 | ECG parameters (QTC, RMSSD, SDNN, PNN20, QRS/ST) | derived metrics + reference ranges | Detail → ECG → Result | `ecg_measurement_analysis` (qtc, rmssd, waveform_json, risk_state), `EcgMetricsCalculator` | Detail | P2 | Dart (documented as derived) / MChannel for vendor algorithm |
| F-204 | ECG history list, calendar, detail, share | records by date, raw-log export | Detail → ECG → History → record | `EcgListActivity`, `EcgCalendarMonthView`, `ecg_raw_log_export`, export dir | Detail | P2 | Dart |
| F-205 | ECG risk analysis (6 dimensions) | arrhythmia, atherosclerosis, coronary, fatigue, myocardial, stress risk; ~30 condition labels; 4 levels | Detail → ECG → Risk analysis (inputs: age, BP, glucose, sample rate) | `ecg_risk_analysis_cache`, `EcgRiskReport`, `provider_mode` = demo/estimated/unavailable, `rule_version` | Detail | P2 | Cloud/MChannel — **high risk**, see §5 |
| F-206 | ECG measurement failure states | not worn, not calibrated, charging, electrode hint | during measurement | `ecg_measure_failed*`, `ecg_measure_not_worn`, `ecg_measure_charging` | Detail | P2 | Dart |

### G3 — Activity, sport, GPS (P0 track logging; P2 band sport/GPS)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-301 | Manual workout logging (generic) | type, duration, distance, kcal | Track → Add data → Workout → Recent entries | local DB | Track | P0 | Dart |
| F-302 | Band sport records (auto-detected + started) | sport type, start, duration, distance, calories, steps, HR series, HR interval | Track → Workouts → record detail (calorie/distance breakdown) | `ReadBandSportReq`, `ReadDetailSportDataReq`, `ReadTotalSportDataReq`, `SportPlusHandle.syncSportPlus/cmdSummary`, `sport_plus_detail`, `PhoneSportReq`, `Action_appSupportStartSport` | Track, Detail | P2 | Dart |
| F-303 | 176 coded sport types | numeric type → label | Track → Add → pick sport; sport record detail | `SportTypeCatalog` IDs 4–238, `sport_type_names.xml`, `SportTypeConstants` | Track, Detail | P2 | Dart (static map, Appendix A) |
| F-304 | Start/stop sport from phone | live duration, HR, distance, steps, kcal; min-duration guard | Track → Start workout → pick type → Running → Stop | `PhoneSportReq`, `DeviceNotifyRsp.TYPE_SPORT_RECORD`, `sport_notify_data`, `sport_duration_too_short` | Track | P2 | Dart |
| F-305 | GPS run tracking (phone GPS) | lat/lon points, duration, distance, calorie | Track → Run → Prepare → Run → Map → Save → History | `GpsActivity` flow, `gps_detail`, `TrackingService` foreground service, `AgpsReq` (A-GPS warming), `Action_Gps_Warming` | Track, Detail | P2 | Dart + native foreground-service plugin |
| F-306 | Band GPS + location-time sync | GPS fix from band, location/time | automatic when supported | `Action_GPSSupport`, `Action_gpsLocationTime`, `Action_Action_gpsPermission` | Band, Detail | P2 | Dart |
| F-307 | Strava export (OAuth + TCX + retry queue) | athlete id, upload id, activity id, TCX points | Settings → Integrations → Strava → Connect; export GPS session | `StravaCallbackActivity`, `com.strava` scheme, `strava_gps_export`, `strava_sync_task`, TCX tags `<TotalTimeSeconds><DistanceMeters>` | Settings, Detail | P2 | Dart (OAuth via custom scheme plugin) + Cloud |
| F-308 | Google Fit / Health Connect sync | steps, HR, sleep etc. | Settings → Integrations → Google Fit | `ThirdPathSyncActivity`, `Action_GoogleFit`, `GoogleFitDataBean`, `com.google.*` health record types | Settings | P2 | Native plugin (Health Connect) / HealthKit on iOS |
| F-309 | Reduce-fat / weight program | weight, goal, plan, images, calorie goal | Track → Weight → plan → add record → compare/progress | `reduce_fat_detail`, 10 `ReduceFat*Activity`, `action_support_reduce_fat`, AI analysis | Track, Detail | P2 | Dart (+ Cloud for generated plans/images) |

### G4 — Notifications, calls, SMS (P1)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-401 | Android notification listener → band | package, title, text, time; per-app switch | Settings → Notifications → enable access → per-app toggles | `MyNotificationService` (BIND_NOTIFICATION_LISTENER_SERVICE), `MessPushUtil.pushMsg(type,text)`, `MessagePushBean`, `message_push` table, `PushMsgUintReq`, `ACTION_supportNotification`, `Action_MessagePushDeviceSupport`, `Action_otherSoftwarePush` | Settings, Band | P1 | **Native plugin** (§5) |
| F-402 | Incoming call alert on band | caller number/name, state | phone rings → band haptic → user answers/declines on band if supported | `XPhoneStateReceiver`, `ACTION_supportCallReminder`, `SetANCSReq.setCall`, `PhoneNotifyRsp` | Band, Settings | P1 | **Native plugin** |
| F-403 | SMS alert + quick replies | SMS text, quick-reply template list | SMS arrives → band alert → select quick text → send | `SmsReceiver`, `Action_smsQuickText`, `QuickSmsActivity`, `SetANCSReq.setSms` | Settings, Detail | P1 | **Native plugin** |
| F-404 | Quick SMS text management | templates | Settings → Notifications → Quick replies → add/edit | `Action_smsQuickText` string | Settings | P1 | Dart (storage) + native for send |
| F-405 | Call forwarding setup | forwarding number | Settings → Notifications → Call forwarding | `CallForwardingActivity`, `Action_forwardPhoneNumber`, `CALL_PHONE` permission | Settings | P1 | Native plugin (telephony) |
| F-406 | Contacts sync to band | name, phone number | Settings → Contacts → select → sync | `LargeDataHandler.syncContactMore`, `ContactBean`, `contact_entity`, `Action_MaxContacts`, `Action_SupportContact` | Settings | P1 | Dart + contacts plugin |
| F-407 | Per-app push switches (WeChat, QQ, Facebook, WhatsApp, Twitter, Skype, Line, LinkedIn, Instagram, TIM, Snapchat, other) | bitmask per app | Settings → Notifications → app list | `SetANCSReq` bit layout documented in `Test.kt`, `ReadANCSRsp` via `SimpleKeyReq(CMD_GET_ANCS_ON_OFF)` | Settings | P1 | Dart |
| F-408 | ANCS bind | bind state | first notification setup | `BindAncsReq`, `ReadANCSRsp` | Settings | P1 | Dart |
| F-409 | Do-not-disturb / quiet hours | enable, start/end time, manual DND | Settings → Notifications → Quiet hours | `DndReq` read/write, `Action_manualDND`, `Action_disturbFlag`, `DisturbActivity` | Settings | P1 | Dart |
| F-410 | Custom notification light & vibration patterns | priority, mode, loop count, active duration, pause duration | Settings → Notifications → Alert style | `NotificationEventNotifyReq.getCustomLightInstance/getCustomVibrationInstance`, `NotificationEventOptions` | Settings | P1 | Dart |
| F-411 | HR alert local notification with tap-through | reading, tap → HR detail | Alert fires → local notification → Detail | `qc_text_0030`, local notification plugin | Detail, Today | P0 | Dart + local notifications |
| F-412 | Firebase/push messages (server-originated) | remote payload | cloud push → app → band | `MyFirebaseMessagingService`, `Action_PENDING_PUSH_*` | Settings | P2 | Native plugin/FCM |
| F-413 | Background-running / battery optimisation guide | onboarding state | Settings → Help → Background sync | `BackgroundRunningGuideOneActivity`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `Action_warming*` | Settings | P1 | Dart + native (ignore-battery-optimizations intent) |

### G5 — Reminders and device configuration (P1/P2)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-501 | Alarms on band | index, hour, minute, repeat mask | Settings → Band → Alarms → add/edit/read/delete | `SetAlarmReq`, `ReadAlarmReq`, `AlarmEntity`, `LargeDataHandler.readAlarmWithCallback/writeAlarm`, `AlarmNewEntity`, `ACTION_supportAlarm` | Settings | P1 | Dart |
| F-502 | Sedentary reminder | start/end time, days mask, interval minutes, on/off | Settings → Band → Sedentary | `SetSitLongReq(StartEndTimeEntity, days, interval)`, `ReadSitLongRsp`, `LongSitResp`, `ACTION_supportLongSit` | Settings | P1 | Dart |
| F-503 | Drink-water reminder | time, days mask, on/off | Settings → Band → Drink → log intake | `SetDrinkAlarmReq`, `ReadDrinkAlarmReq`, `DrinkBean`, `ACTION_supportDrink` | Settings, Track | P1 | Dart |
| F-504 | AI reminders | reminder config | Settings → Band → Smart reminders | `AiReminderActivity`, `ACTION_DISABLE_SMART_REMINDER` | Settings | P2 | Dart |
| F-505 | Band display settings | clock style, time/date, orientation, brightness, screen-on time | Settings → Band → Display | `DisplayClockReq`, `DisplayTimeReq`, `DisplayStyleReq`, `DisplayOrientationReq`, `BrightnessSettingsReq`, `PalmScreenReq` (raise-to-wake, left-hand, brightness, schedule) | Settings | P2 | Dart |
| F-506 | Battery saving mode | on/off | Settings → Band → Battery saver | `BatterySavingReq` read/write | Settings | P1 | Dart |
| F-507 | Touch/gesture configuration | AA action type, BB function type, CC gesture type, DD strength/auto-sleep, EE touch state | Settings → Band → Touch & gestures → read/set | `TouchControlReq`, `TouchControlResp`, `TouchGestureActivity` | Settings | P2 | Dart |
| F-508 | Units & language | °C/°F, 12/24 h, device language | Settings → Band → Units | `DegreeSwitchReq`, `TimeFormatReq`, `Action_Language_Curr`, `action_use_24_hour_format` | Settings | P1 | Dart |
| F-509 | Water/sleep/mindfulness manual logging | entry value, timestamp | Track → Add data → Water/Sleep/Mindfulness | local DB | Track | P0 | Dart |

### G6 — Device maintenance, OTA, files (P2)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-601 | Firmware OTA (BLE + vendor DFU) | firmware binary, progress, CRC, result | Band → Firmware update → pick file → install → progress → done | `OtaActivity`, `DfuHandle`, `SwitchOTARsp`, `FirmwareOtaResp`, `dfuFileCrc16`, `AU_MMI_OTA_OVER_BLE_START`, `sppOtaSupported`, OkDownload | Band, Settings | P2 | **MChannel** (vendor DFU) / native DFU plugin |
| F-602 | Watchface marketplace + install | face name, preview, bin URL, price, install state | Settings → Band → Watchfaces → browse → install → set | `watch_face(_index)`, `pay_watch_face`, `DialIndexReq`, `FileHandle.TypeMarketWatchFace`, `executeFilePrepare/executeFileInit`, H5 market in `assets/dist` | Settings | P2 | Dart + Cloud; transfer MChannel |
| F-603 | Custom watchface (DIY) | elements x/y, image, HD version | Settings → Band → Watchfaces → Custom → editor | `custom_face`, `CustomWatchFaceEntity`, `DiyWatchFaceSettingActivity` | Settings | P2 | Dart + MChannel |
| F-604 | Device themes / wallpapers / avatars / skins | theme name, bin, preview, type | Settings → Band → Appearance → theme/wallpaper | `watch_theme_face`, `watch_wallpaper_face`, `Action_deviceThemeSupport/WallpaperSupport/AvatarSupport`, `.skin` assets | Settings | P2 | Dart + MChannel |
| F-605 | Resource update (files to device) | resource file names, transfer result | Settings → Band → Resources → get names → select → update | `ResourceUpdateActivity`, `FileHandle` file types | Settings | P2 | MChannel |
| F-606 | Device power controls | ack | Settings → Band → Advanced → reboot/shutdown/close BT/restore factory (confirmation) | `SimpleKeyPowerOffReq`, `BluetoothCloseReq`, `RestoreKeyReq`, `high_risk_*` strings | Settings | P2 | Dart |
| F-607 | Unbind / forget device | ack | Band → Unbind | `DeviceBindActivity`, unbind command | Band | P1 | Dart |
| F-608 | Bug report / diagnostics log | BLE log, device logs | Settings → About → Diagnostics → collect/export | `BluetoothLogManager`, `BleLogPanelController`, `getDeviceLog` strings | Settings | P2 | Dart |
| F-609 | Feedback submission | type, content | Settings → Feedback | `feedback` table, `FeedbackActivity/SubmitActivity` | Settings | P3 | Cloud |

### G7 — Media, camera, audio recording (P2/P3)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-701 | Camera remote (band triggers phone shutter) | action events (enter/exit, take photo) | Settings → Band → Camera control → start; band button → phone camera | `CameraReq(ACTION_INTO_CAMARA_UI)`, `CameraNotifyRsp`, `InnerCameraNotifyListener`, `CameraActivity`, `ACTION_not_support_take_photo` | Settings, Track | P2 | Dart + camera plugin + native notify listener |
| F-702 | Music control from band | play/pause/next/prev, volume | band gesture → phone music; Settings → Music | `MusicSwitchReq`, `MusicCommandRsp`, `MusicCommandListener`, `Action_musicSupport` | Settings | P2 | Dart + native media-session plugin |
| F-703 | Jieli/Realtek BLE audio + lyrics | audio stream, lyrics, EQ/ANC | Settings → Band → Audio | `Action_JieLiMusic`, `JieLiBleMusicManagerActivity`, `com.realsil.sdk.bbpro.*`, `qring_sdk` .so decoders | Settings | P3 | **MChannel** (vendor AAR) |
| F-704 | Upload music/album/ebook to band | file, playlist, book | Settings → Band → Media → select → transfer | `music_to_device`, `song_menu`, `ebook_entity`, `AlbumToDeviceActivity`, `FileHandle` | Settings | P3 | MChannel + Dart file picker |
| F-705 | Device audio recording + list/play/delete | audio file, duration, metadata | Track → Recordings → list → play/share/delete | `RecordListActivity`, `PlayFileActivity`, `RecordHandle(V2)`, `FileHandle` | Track | P2 | **MChannel** |
| F-706 | Wi-Fi recording import (fast transfer) | device Wi-Fi SSID/password/IP/port, file list | Track → Recordings → Import → connect device Wi-Fi → download | `RecordingPcmImportManager`, `RecordingWifiConnector`, `NEARBY_WIFI_DEVICES`, `Action_support_wifi_import`, `Action_device_wifi_*` | Track | P2 | Native plugin (Wi-Fi) + MChannel |
| F-707 | Audio transcription / meeting minutes | transcript JSON, summary, todo, mind map, quota | Track → Meetings → record → transcribe → summary | `action_support_meeting_record`, `meeting_entity`, `audio_file_entity`, Microsoft Cognitive Services, quota tables | Track, Detail | P3 | Native + Cloud |

### G8 — Social, companion, content (P3)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-801 | Friends: add, invite, ranking, step list, likes | friend profile, steps, likes, push messages | Insights/Track → Friends → invite/rank/like | `action_support_friends`, ~18 Friend* activities, `customer_praise_entity`, `action_new_praise` | Insights, Detail | P3 | Cloud (HTTP) |
| F-802 | Lover/couple: invite, certificate, shared space, health, memorial | pair state, messages, memorial dates | Settings/Insights → Lover → invite → space/health | `action_support_lover`, `Lover*Activity`, `action_lover_interactive_count`, `Action_LOVER_REMINDER_MODE` | Insights, Settings | P3 | Cloud |
| F-803 | Praise / likes | praise count, history | Friends/Lover → praise | `customer_praise_entity`, `praise_count` | Detail | P3 | Cloud |
| F-804 | QR code pairing / sharing | QR payload | Friends → My QR / Scan | `MyQrCodeActivity`, `QRCodeScanActivity` | Settings | P3 | Dart (QR plugin) |
| F-805 | Constellation/horoscope fortune | daily/weekly/monthly scores, lucky colour/number, best match | Settings → Horoscope | `ConstellationFortuneActivity`, `action_constellation_*` strings | Settings | P3 | Cloud |
| F-806 | AI health analysis (server-side) | score, content, language, date range | Insights → AI analysis → history/result | `ai_analyze_entity`, `action_ai_analyze`, `AiHealthAnalysis*Activity` | Insights, Detail | P3 | Cloud |
| F-807 | In-app chat / customer service | messages | Settings → Support → Chat | `QcChatActivity`, `Action_supportCs`, `Action_csChatLogin` | Settings | P3 | Cloud |
| F-808 | Account: login/register/profile, app lock | uid, nick, avatar, goals, PIN/biometric state | Settings → Account | `Login/Register/UserProfile/FirstProfileActivity`, `AppLockActivity` | Settings | P3 | Cloud + biometric plugin |
| F-809 | Home card ordering (drag) | ordered card IDs | Today → Edit → reorder tiles | `DragSelectActivity`, `ItemEntity` | Today | P3 | Dart |

### G9 — Prayer / Quran / Islamic features (P3)

| ID | Feature | Data | Flow | BLE/SDK | Surface | Pri | Approach |
|---|---|---|---|---|---|---|---|
| F-901 | Prayer times + calculation method | times per day, calculation type, offsets | Track → Prayer → times | `muslim_detail(_total)`, `MuslimActivity`, `MuslimCalculateTypeActivity`, `PrayDirectionActivity`, `highLatitudeRule`, `prayerAdjustments` | Track, Detail | P3 | Dart (prayer-time algorithm) |
| F-902 | Prayer counting / goals on band | counts by interval + daily total, custom goal | Track → Prayer → count → sync | `MuslimReq`, `MuslimTargetReq`, `MuslimRsp`, `Action_muslimUserTarget`, `Action_muslimNotification` | Track | P3 | Dart |
| F-903 | Worship-time reminders | worship time, advance time, offset, selected/reminded | Track → Prayer → reminders | `worship_time_entity`, `MuslimRemindActivity`, `MuslimTimerSettingActivity` | Track, Settings | P3 | Dart + local notifications |
| F-904 | Qibla direction | bearing | Track → Prayer → Direction | `PrayDirectionActivity`, `Action_last_pray_location` | Track | P3 | Dart (compass plugin) |
| F-905 | Quran reader with bookmark/collection | chapters, zh/en/ar text, favourites | Track → Quran → chapter → bookmark | `quran_entity`, `quran.json`, `QuranActivity`, `QuranChapterList/DetailActivity`, `QuranCollectionListActivity` | Track, Detail | P3 | Dart (bundled JSON) |
| F-906 | 99 Names of Allah + collection | arabic/chinese/english names, index, favourite | Track → Names → list/detail | `anla_name_entity`, `anlaName.json`, `AnlaName*Activity` | Track, Detail | P3 | Dart |
| F-907 | Tasbeeh / praise counter with haptics | count | Track → Prayer → counter | `CustomerPraiseHistoryActivity`, `action_new_praise`, vibration settings | Track | P3 | Dart |

---

## 4. Priority master table

| Priority | Features (IDs) | Definition of done for the milestone |
|---|---|---|
| **P0** | F-001…F-018, F-301, F-509, F-411 | Connect → read capabilities → live HR → sync steps/sleep/HR → battery → goals → local cache → manual workout/water logging → HR alert notification. |
| **P1** | F-101…F-115, F-401…F-413, F-501…F-503, F-506, F-508, F-607 | Every health metric can be measured/spot-read, synced, charted and manually logged; notifications/calls/SMS reach the band with per-app control; alarms/sedentary/drink reminders; units; unbind. |
| **P2** | F-201…F-206, F-302…F-308, F-309, F-412, F-504…F-507, F-601…F-608, F-701…F-706 | ECG, full sport catalog + GPS + Strava/Health Connect, OTA/watchfaces/themes, touch config, media/camera/recordings. |
| **P3** | F-609, F-703, F-707, F-801…F-809, F-901…F-907 | Social/couple, AI analysis, horoscope, account/chat, prayer/Quran, meeting transcription. |

**FULL PARITY** = all of P0–P3 shipped and verified on the real Galaxy S25 with the band
worn. P3 items are late in build order only; they are not cancelled.

---

## 5. Flutter feasibility and concrete approach

### 5.1 Decision rules

| Approach | Use when |
|---|---|
| **Dart** | BLE frames/commands are known or can be reverse engineered; data is local; UI/charts/storage; HTTP APIs. Prefer `flutter_blue_plus` (or `react-native-ble-plx` equivalent), `drift`/`Isar`, `flutter_local_notifications`, `CustomPainter`. |
| **MChannel** (MethodChannel over vendor AAR) | Vendor algorithms/DFU/file transfer/codecs are needed *and* the AAR is legally usable. Wrap `CommandHandle`, `LargeDataHandler`, `FileHandle`, `DfuHandle`, `SportPlusHandle` in a Kotlin plugin exposing a narrow Dart API (`Future<Result>` + `Stream<Event>`). |
| **Native** (custom plugin) | OS APIs with no Flutter equivalent: `NotificationListenerService`, telephony/SMS, Wi-Fi association, Health Connect, foreground location service, exact alarms, companion-device pairing, Android TV/wearable APIs. |
| **Cloud** | Server-backed features (Strava, AI analysis, social, transcription, watchface marketplace, horoscope). Implement HTTP in Dart; only OAuth callback / FCM need native shims. |

### 5.2 High-risk / impossible-in-pure-Dart features

| Feature(s) | Why pure Dart is impossible/high-risk | Concrete approach |
|---|---|---|
| Notification listener (F-401) | `NotificationListenerService` is an Android service class with a manifest binding and a system settings intent; no Flutter plugin can receive notification text otherwise. iOS offers no equivalent general notification read access. | **Native Kotlin plugin** `notification_bridge`: declares `BIND_NOTIFICATION_LISTENER_SERVICE`, `onNotificationPosted` → `EventChannel` stream `{package, title, text, postedAt}`; Dart does all filtering/storage on-device (matches our privacy principle). iOS: `UNUserNotificationCenter` delegate / Notification Service Extension for *our own* notifications only; document the platform gap explicitly. |
| Call/SMS bridge (F-402–F-405) | `PhoneStateListener`/`TelephonyCallback`, `SMS_RECEIVED`, `ANSWER_PHONE_CALLS`, call log need native; Play Store restricts SMS/call-log permissions (declaration + eligibility). | **Native plugin** `phone_bridge` with `EventChannel` for call state and SMS; use `SetANCSReq`/`MessPushUtil` equivalent (Dart BLE) to push to band. Ship a permission-rationale screen; if Play policy blocks, keep feature behind an explicit "advanced" opt-in and disclose. |
| ECG risk analysis (F-205) | Vendor computes 6-dimension risk server-side with `rule_version`, `provider_mode` (demo/estimated/unavailable), age/BP/glucose inputs; exact parity requires their algorithm/service. Also medical-claim/regulatory risk. | **MChannel** to vendor AAR if licensed; otherwise implement _waveform + HR/RMSSD/SDNN/QTc_ in Dart, label derived values clearly ("estimated", matching the vendor's own `provider_mode=estimated`) and never present as diagnosis. `ecg_risk_disclaimer` string must be surfaced. |
| ECG raw acquisition (F-201–F-204) | `HealthEcgRsp` framing and electrode posture may live only in the AAR. | First attempt pure Dart from captured SPP/NUS frames (other agents are RE-ing this); if framing/CRC cannot be recovered, **MChannel** wrapper around `HealthEcgRsp` parsing only. |
| OTA / watchface file transfer (F-601–F-605) | Large-binary transfer with resume, CRC, device reboot handoff; vendor uses `DfuHandle`/`FileHandle` + native libs + OkDownload. High brick risk. | **MChannel** wrapper around vendor `DfuHandle`/`FileHandle`; keep download in Dart (HTTP) and hand the local path to native. Add battery ≥30 % guard and resume UI. |
| Audio recording import / Opus/Speex decode / Wi-Fi import (F-705–F-706, F-703) | Native `.so` decoders in AAR; `NEARBY_WIFI_DEVICES` association; Android Wi-Fi APIs are native-only. | **MChannel** over `RecordingPcmImportManager`/`OpusToPcmDecoder` + **Native** Wi-Fi plugin; Dart handles list/play/share UI. |
| Health Connect / Google Fit (F-308) | Kotlin/Java API; iOS = HealthKit. | **Native plugin** with Dart facade; map to our metric models. |
| GPS background tracking (F-305) | Foreground service + exact location updates need native. | `geolocator` + **Native** foreground-service plugin (or `flutter_foreground_task`); A-GPS injection via BLE in Dart. |
| Wear calibration (F-113) | Vendor-specific command sequence; wrong sequence can corrupt sensor baseline. | **MChannel** preferred; Dart only if opcode sequence is recovered and validated on hardware. |
| Camera / media keys (F-701–F-702) | CameraX + media session callbacks from band need native listeners. | **Native** plugin for camera/media session; BLE commands in Dart. |
| Strava OAuth callback (F-307) | OAuth redirect needs a registered Android scheme/callback activity. | **Native** shim with `com.strava` intent-filter or `flutter_web_auth_2`; TCX generation + upload queue in pure Dart. |
| Alarm scheduling while app closed (F-501–F-504, F-903) | Exact alarms/background work need native scheduling. | `flutter_local_notifications` (timezone) + `android_alarm_manager_plus`/WorkManager plugin; band alarms themselves are BLE-only (Dart). |
| Biometric app lock (F-808) | `local_auth` plugin suffices; no custom native needed. | Dart plugin. |
| Meeting transcription (F-707) | Audio capture + streaming to speech service, quota ledger. | **Native** audio capture + **Cloud** speech API; Dart UI and quota state. |

### 5.3 Platform gaps to disclose (not solvable on iOS)

- General notification access / SMS / call log: Android-only. iOS builds must show a
  clearly disabled "Not available on iOS" state rather than fake data (product principle §2).
- Wi-Fi recording import, A-GPS injection, band OEM DFU: Android-only where the vendor
  AAR is Android.
- Health Connect → HealthKit, Strava/Google Fit sign-in → ASWebAuthenticationSession:
  implement platform-specific equivalents behind one Dart interface.

### 5.4 Data model guidance (maps 1:1 to the Room inventory)

`MetricSample(deviceId, type, at, value, unit, source=device|manual|app|derived,
syncedAt)`, `DailyTotal(deviceId, date, type, value, extras)`, `SleepSession(...stages,
nap)`, `EcgRecord(...waveformJson, sampleRate, deviceHeartSamples, analysisJson,
riskJson)`, `SportSession(...type, pointsJson, hrSeries)`, `Reminder(...repeatMask)`,
`DeviceSetting(mac, action, json)`, `SyncCursor(deviceId, action, lastId)`,
`NotificationRule(package, enabled)`, `WatchFaceAsset(...)`, `Meeting(...)`,
`StravaTask(...status, attempts, nextAttemptAt)`. Keep `source` and `syncedAt` on every
sample so the Detail screen can satisfy the "honest data" principle.

---

## 6. Mapping features to our six UI surfaces

| Our surface | Hosts (feature IDs) |
|---|---|
| **Today** | F-005 battery, F-010 live HR, F-012 steps, F-013 sleep, F-014 goal line, F-007 sync action, F-016 find, F-017 alerts, F-108 stress tile, F-110 body battery tile, F-111 one-key check, F-809 card order. |
| **Insights** | F-011 HR trends, F-012 steps, F-013 sleep, F-101 SpO₂, F-103 BP, F-105 HRV, F-107 temp, F-108 stress, F-109 glucose, F-110 body battery, F-801 friends, F-802 lover, F-806 AI analysis. Range Day/Week/Month (already built). |
| **Track** | F-301 workout, F-503 water, F-509 sleep/mindfulness, F-302 sport records, F-305 GPS runs, F-309 weight, F-103/F-105/F-107/F-108 manual entries, F-705 recordings, F-707 meetings, F-901–F-907 prayer/Quran. |
| **Band** | F-001–F-008 connection/caps/firmware/battery/sync, F-016 find, F-607 unbind, F-601 OTA entry, F-113 calibration entry, F-402 call alert status. |
| **Settings** | F-014 goals, F-015 profile, F-017 HR alerts, F-018 haptics, F-008 auto-sync, F-101…F-112 health settings, F-401…F-413 notification/call/SMS, F-501…F-508 reminders/device config, F-601…F-609 maintenance/feedback, F-307/F-308 integrations, F-808 account, F-804 QR. |
| **Detail** (pushed sub-pages) | All metric details incl. F-201…F-206 ECG flow, F-303 sport detail, F-202 waveform, F-707 meeting detail, F-905/F-906 content detail; every Detail shows source + last sync + record count per `PRODUCT.md` §2 Flow C. |

No new top-level tabs are required: all 90+ features nest under the existing six surfaces
via grouped rows and Detail sub-pages. A searchable "Band features" index in Settings is
recommended once P2 begins, to keep navigation depth manageable.

---

## 7. Build-order roadmap

| Milestone | Scope | Exit criteria (on real Galaxy S25 + worn band) |
|---|---|---|
| **M0 — Transport & truth** (P0) | F-001…F-009; data model; local cache; capability gating | Scan→connect→read caps→battery+firmware; all P0 metrics sync and survive app restart; offline shows cached values, never fake zeros. |
| **M1 — Daily value** (P0) | F-010…F-018, F-301, F-509, F-411 | Live HR updates; HR history, steps, sleep charts; goals editable on band; HR alert fires and deep-links to Detail; workout/water entries persist. |
| **M2 — Health breadth** (P1) | F-101…F-115 | Every P1 metric: spot measure, sync, chart, manual entry, interval settings; body battery matches vendor algorithm documented in code; both sleep protocols handled. |
| **M3 — Phone bridge** (P1) | F-401…F-413, F-501…F-503, F-506, F-508, F-607 | Native notification/call/SMS plugins installed; notification text stays on-device; per-app toggles; alarms/sedentary/drink write to band; quiet hours; units; unbind. |
| **M4 — Sport, GPS, integrations** (P2) | F-302…F-309, F-412 | 176 sport types mapped; band sport records + phone-started workouts; GPS run + map + history; Strava TCX export with retry; Health Connect sync; weight program. |
| **M5 — Diagnostics & device care** (P2) | F-113, F-201…F-206, F-504…F-608 | ECG capture/waveform/parameters/history; risk analysis with honest `estimated/unavailable` states; touch config; OTA with progress + resume + battery guard; watchfaces/themes; power controls; diagnostics export. |
| **M6 — Media** (P2/P3) | F-701…F-706, F-707 | Camera remote, music control, recording list/play/import (MChannel), transcription pipeline with quota UI. |
| **M7 — Social & content** (P3) | F-609, F-703, F-801…F-809 | Friends/lover, QR, horoscope, AI analysis, chat, account, card reordering. |
| **M8 — Spiritual & final parity** (P3) | F-901…F-907 | Prayer times/counting/reminders/Qibla, Quran + 99 names readers, praise counter; full parity regression across all six surfaces, light + dark. |

**Parallel workstreams:** (a) protocol RE agent delivers opcodes before M0/M2; (b) SDK
wrapper agent delivers the MChannel plugin before M3/M5/M6; (c) Cloud/API agent delivers
Strava/AI/social/transcription endpoints before M4/M7.

---

## 8. Acceptance checklist (per feature family)

1. **No invented data** — every metric shows `—` when absent; manual/app/derived values
   are labelled with source; matches `PRODUCT.md` principle §2.
2. **Capability gating** — a feature hidden/disabled when its `action_*` flag is false,
   with an explanatory row in Settings, never a crash.
3. **Sync robustness** — interruption mid-bulk-transfer resumes from `sync_entity`
   cursor; BT-off mid-session falls back to cache with "Synced x min ago".
4. **Permission honesty** — each native permission has a rationale screen; denial
   disables only the affected feature; "Replay setup" re-requests.
5. **Notification privacy** — notification text never leaves the device except as an
   opaque push payload to the band; no analytics/Cloud logging of text.
6. **Medical honesty** — ECG/BP/glucose/body-battery screens show "reference only /
   not a medical device" copy where the vendor uses `*_disclaimer` / `reference_only_tip`.
7. **Verification** — `flutter analyze` clean; walk M0–M8 features on hardware in both
   themes; capture screenshots; check 44 pt targets, no clipped content behind tab bar,
   60 fps charts.

---

## Appendix A — 176 sport type IDs (vendor `SportTypeCatalog` `[SDK]`)

`4` Walk · `5` Rope skipping · `6` Swimming · `7` Run · `8` Hiking · `9` Cycling ·
`10` Other sports · `11` Swing · `20` Mountain climbing · `21` Badminton · `22` Yoga ·
`23` Aerobics · `24` Spinning bike · `25` Kayaking · `26` Elliptical machine ·
`27` Rowing machine · `28` PingPong · `29` Tennis · `30` Golf · `31` Basketball ·
`32` Football · `33` Volleyball · `34` Rock climbing · `35` Dance · `36` Roller skating ·
`40` Treadmill · `41` Indoor walking · `42` Trail running · `43` Walking ·
`44` Playground running · `45` Running for fat loss · `50` Outdoor cycling ·
`51` Indoor cycling · `52` Mountain biking · `53` BMX · `55` Swimming in the pool ·
`56` Outdoor swimming · `57` Fin swimming · `58` Synchronized swimming ·
`60` Outdoor hiking · `61` Orienteering · `62` Fishing · `63` Hunting · `64` Skateboard ·
`65` Parkour · `66` ATV · `67` Motocross · `68` Racing · `69` Hand crank ·
`70` Marathon · `71` Hurdle Race · `80` Stair Climber · `81` Stepper · `82` Mixed Aerobic ·
`83` Kickboxing · `84` Core training · `85` Cross-training · `86` Indoor fitness ·
`87` Group Gymnastics · `88` Strength training · `89` Interval training ·
`90` Free training · `91` Flexibility training · `92` Gymnastics · `93` Stretch ·
`94` Pilates · `95` Horizontal bar · `96` Double bars · `97` Battle Rope ·
`98` Fitness exercise · `99` Balance training · `100` Step training ·
`110` Square dance · `111` Ballroom Dance · `112` Belly dance · `113` Ballet ·
`114` Hip-hop · `115` Zumba · `116` Latin Dance · `117` Jazz Dance · `118` Hip-hop dance ·
`119` pole dance · `120` Break dance · `121` Folk Dance · `122` Music Dance ·
`123` Modern Dance · `124` Disco · `125` Tap dance · `126` Other dances ·
`130` Boxing · `131` Wrestling · `132` Martial Arts · `133` Tai Chi · `134` Muay Thai ·
`135` Judo · `136` Taekwondo · `137` Karate · `138` Free fight · `139` Swordsmanship ·
`140` jiu-jitsu · `141` Kendo · `142` Kendo · `150` Beach football ·
`151` Beach Volleyball · `152` Baseball · `153` Softball · `154` Football ·
`155` Hockey · `156` Squash · `157` Gateball · `158` Cricket · `159` Handball ·
`160` Bowling · `161` Polo · `162` Squash · `163` Billiards · `164` Takraw ball ·
`165` Dodgeball · `166` Water polo · `167` Puck · `168` Shuttlecock ·
`169` Indoor football · `170` Sandbag · `171` Bocce · `172` Palace Ball ·
`173` floor ball · `174` Australian Rules Football · `175` Pickball ·
`180` Outdoor boating · `181` Sailing · `182` Dragon Boat · `183` surfing ·
`184` Kitesurfing · `185` Paddle · `186` Paddleboard · `187` Indoor surfing ·
`188` rafting · `189` Snorkeling · `190` Snowboard · `191` Snowboard ·
`192` Alpine skiing · `193` Cross-country skiing · `194` Orienteering ·
`195` Bathathlon · `196` Outdoor Skating · `197` Indoor skating · `198` Curling ·
`199` Snowmobile · `200` Sleigh · `201` Snowmobile · `202` Snowshoeing ·
`210` Hula hoop · `211` frisbee · `212` Darts · `213` Kite flying · `214` tug of war ·
`215` Esports · `216` Wanderer · `217` Swing · `218` Shuffleboard ·
`219` Football · `220` Somatosensory game · `221` Bungee Jumping ·
`222` Parachuting · `223` Anusara · `224` Yin Yoga · `225` Pregnancy Yoga ·
`230` Chess · `231` Go · `232` Checkers · `233` Board Games · `234` Bridge ·
`235` Triathlon · `236` Archery · `237` Compound exercise · `238` Driving.

Store as a static `const Map<int, String>` in Dart; do not depend on the vendor strings
at runtime.

## Appendix B — Command-to-feature quick map `[SDK]`

| Command family | Features |
|---|---|
| `DeviceSupportReq` → `DeviceSupportFunctionRsp` | F-003 capability gating |
| `SetTimeReq`, `TimeFormatReq`, `UserProfileRsp` | F-004, F-015, F-508 |
| `SimpleKeyReq(CMD_GET_DEVICE_ELECTRICITY_VALUE)`, `BatteryRsp`, `DeviceNotifyRsp.TYPE_BATTERY` | F-005 |
| `AppRevisionReq`, `FirmwareVersionEvent` | F-006 |
| `LargeDataHandler.sync*`, `Read*Req`, `FileHandle.startObtain*` | F-007, F-008, F-011–F-107 |
| `RealTimeHeartRate`, `Start/StopHeartRateReq`, `PpgDataRspCmd` | F-010, F-114 |
| `HeartRateSettingReq`, `BloodOxygenSettingReq`, `PressureSettingReq`, `HrvSettingReq`, `SugarLipidsSettingReq` | F-017, F-101, F-108, F-112 |
| `manualModeHeart/BP/Hrv/SpO2/Pressure` | F-102, F-104, F-106, F-111 |
| `ReadSleepDetailsReq`, `SleepNewProtoResp`, `SleepAnalyzerUtils` | F-013 |
| `TargetSettingReq` | F-014 |
| `FindDeviceReq` | F-016 |
| `HealthEcgRsp`, `EcgMetricsCalculator`, `EcgRisk*` | F-201…F-205 |
| `SportPlusHandle`, `ReadBandSportReq`, `ReadDetailSportDataReq`, `PhoneSportReq` | F-302…F-304 |
| `AgpsReq`, `SportLocation` | F-305, F-306 |
| `SetANCSReq`, `BindAncsReq`, `SimpleKeyReq(CMD_GET_ANCS_ON_OFF)`, `MessPushUtil.pushMsg`, `PushMsgUintReq` | F-401, F-407, F-408 |
| `DndReq`, `NotificationEventNotifyReq`, `MusicSwitchReq` | F-409, F-410, F-702 |
| `SetAlarmReq`, `ReadAlarmReq`, `SetDrinkAlarmReq`, `ReadDrinkAlarmReq`, `SetSitLongReq`, `ReadSitLongRsp` | F-501…F-503 |
| `TouchControlReq`, `PalmScreenReq`, `Display*Req`, `BrightnessSettingsReq`, `DegreeSwitchReq`, `BatterySavingReq` | F-505…F-508 |
| `DialIndexReq`, `FileHandle` (market/custom faces), `DfuHandle`, `SwitchOTARsp` | F-601…F-605 |
| `SimpleKeyPowerOffReq`, `BluetoothCloseReq`, `RestoreKeyReq` | F-606 |
| `CameraReq`, `CameraNotifyRsp`, `MusicCommandRsp`, `PhoneNotifyRsp` | F-701, F-702, F-402 |
| `MenstruationReq`, `MuslimReq`, `MuslimTargetReq` | F-115, F-902 |
| `FileHandle.Type*`, `RecordHandle(V2)`, `RecordingPcmImportManager` | F-603…F-605, F-704…F-706 |

## Appendix C — Changes relative to `PRODUCT.md`

- §4b parity decision table now obsolete: "deliberately skip novelty features" → **all
  features in scope**, ordered P0–P3.
- SpO₂ is no longer "in Insights only": full spot-measure + interval + manual model added.
- "27 sport modes" corrected to **176** coded sport IDs.
- New feature groups not previously listed: body battery, glucose/continuous glucose,
  pressure/stress, UV, AI analysis, ECG risk (6 dimensions), wear calibration, PPG/RRI,
  one-key check, contacts/call-forwarding/quick-SMS, notification styling,
  touch/gesture config, power controls, recordings/Wi-Fi import, themes/wallpapers/avatars,
  friends/lover, prayer/Quran/99-names, menstruation, horoscope, account/chat/app lock,
  Google Fit/Health Connect, Strava, meeting transcription, home-card ordering.
