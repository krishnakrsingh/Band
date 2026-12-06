# QWatch Pro (com.qcwireless.qcwatch) — full decompile + gap analysis (06 Dec 2026)

The band ships with the vendor's **QWatch Pro** app. This document is a fresh,
complete decompile of the installed APK and maps everything it contains against
what our Flutter app (`lib/`) actually implements — i.e. **what is missing or
broken in our app**, with evidence.

## 0. How this was produced

```powershell
adb shell pm path com.qcwireless.qcwatch        # -> /data/app/.../base.apk (98 MB)
adb pull <that path> qcwatch_base.apk
jadx -j 4 -d qcwatch_src qcwatch_base.apk        # jadx 1.5.3, Java 17
# -> 9,129 .java files, 19 classes with decode errors (obfuscated junk), resources decoded
```

Durable evidence copied into `docs/evidence/qcwatch/`: decoded
`AndroidManifest.xml`, `res/values/strings.xml`, and `QcDatabase_Impl.java`
(the Room schema — the single best feature inventory in the app).
Full tree was in `%TEMP%\opencode\qcwatch_src` at decompile time.

## 1. Architecture (what the app really is)

- **Hybrid WebView app.** The UI is an H5 bundle in `assets/dist/`
  (`index.html` + `static/js/*.js` chunks, vant UI). ~420 activities, most of
  them obfuscated (`com.smartapp.a/b.*`) thin shells hosting the web app.
- **Native shell** `com.qcwireless.qcwatch.*`: Room database (`QcDatabase`),
  Retrofit API layer, push, GPS service, ECG, watchface market, meetings, etc.
- **Bundled vendor/native libs**: `com.jieli.*` (JieLi — the band's SoC vendor:
  DFU/OTA, on-band music, Bluetooth audio), `com.realsil.*`, `com.baidu.location`
  (Baidu positioning), Firebase (push), WorkManager, CameraX, Glide, Lottie.
- **BLE protocol logic** lives in the H5/JS layer + SDK — already reverse
  engineered into `docs/RE_H59_PROTOCOL.md` (opcodes, frame layouts, the
  `parsePpg` cross-talk bug, LargeData 0xBC framing, CRC8/CRC16). Our
  `lib/protocol.dart` is a Dart port of that with the bugs fixed.

## 2. Manifest inventory (decoded AndroidManifest.xml)

- **Permissions**: full telephony/SMS stack (`READ_SMS`, `RECEIVE_SMS`,
  `READ_CALL_LOG`, `ANSWER_PHONE_CALLS`, `READ_PHONE_STATE`, `CALL_PHONE`),
  `READ/WRITE_CONTACTS`, `CAMERA`, `RECORD_AUDIO`, both location modes +
  `FOREGROUND_SERVICE_LOCATION`, `FLASHLIGHT`, `POST_NOTIFICATIONS`,
  `RECEIVE_BOOT_COMPLETED`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`,
  `WRITE_SETTINGS`, `KILL_BACKGROUND_PROCESSES`, `READ_MEDIA_AUDIO`, Wi-Fi
  state, BLE trio.
- **Services**: `ui.home.gps.service.TrackingService` (foreground GPS track),
  `ui.device.push.service.MyNotificationService` bound with
  **`BIND_NOTIFICATION_LISTENER_SERVICE`**, `ui.device.push.service.MyFirebaseMessagingService`,
  `com.baidu.location.f`, WorkManager/Firebase/CameraX services.
- **Receivers**: `ui.device.push.call.XPhoneStateReceiver` (calls),
  `ui.device.push.message.SmsReceiver` (SMS), `NetWorkStateReceiver`, boot
  receivers.
- **420 activities**, e.g. ECG (guide/measure/list/detail/**risk analysis**),
  meetings/recordings/transcription (`ui.mt.*`), watchface market + themes +
  wallpapers (`ui.plate.*`, `ui.device.theme.*`), album-to-device, music-to-device
  (`ui.device.music.*` incl. JieLi variants), ebook, records playback, Strava
  callback, Google Fit sync, constellation/horoscope, e-card, customer chat.

## 3. Feature inventory (Room schema, QcDatabase_Impl.java:832)

50 tables. Grouped:

- **Core health**: `step_detail`, `step_total`, `sleep_detail`, `sleep_total`,
  `sleep_new_protocol`, `sleep_lunch_protocol` (**nap protocol**),
  `heart_rate_detail`, `manual_heart_entity`, `blood_oxygen`,
  `blood_oxygen_manual`, `blood_pressure`, `blood_pressure_manual`,
  `hrv_detail`, `hrv_manual`, `pressure_detail`, `pressure_manual` (stress),
  `temperature_entity`, `ultra_violet_detail`, `blood_sugar`,
  `app_continuous_sugar`, `body_battery`, `sport_plus_detail`, `gps_detail`.
- **Device**: `device_setting`, `watch_face`, `watch_face_index`,
  `custom_face`, `pay_watch_face`, `watch_theme_face`, `watch_wallpaper_face`,
  `music_to_device`, `song_menu`, `ebook_entity`, `audio_file_entity`,
  `contact_entity`, `message_push` (per-app notification rules), `feedback`.
- **Social/AI/content**: `ai_analyze_entity`, `meeting_entity`,
  `transcription_daily_usage`, `transcription_quota_session`, `qc_ecg_entity`,
  `ecg_measurement_analysis`, `ecg_risk_analysis_cache`, `strava_sync_task`,
  `strava_gps_export`, `menstruation`, `reduce_fat_detail`, `target_entity`,
  `worship_time_entity`, `quran_entity`, `anla_name_entity`, `muslim_total`,
  `muslim_detail`, `customer_praise_entity`, `app_heart`, `app_sugar`,
  `app_temperature`.

## 4. Cloud endpoints found in code

- App API: `api2.qcwxkjvip.com` (customer chat image upload, etc.); account/key
  via `KeyRequest`.
- OSS buckets: `qcwxwatchface.oss-cn-hangzhou.aliyuncs.com` (watchface market),
  `qcwx.oss-us-west-1.aliyuncs.com` (QR/e-card/guides).
- Third-party: Strava OAuth (`StravaCallbackActivity`), Google Fit.
- Assets shipped in the APK: `assets/skins/*.skin` (watchface skins),
  `assets/quran.json`, `assets/anlaName.json` (99 names).

## 5. Gap table — vendor feature vs our Flutter app

Status: **DONE** = implemented + tested in `lib/`; **PARTIAL** = exists but
incomplete; **MISSING** = nothing in our app. Hardware-verified items are in
`docs/HARDWARE_GATE.md`.

| Vendor feature (evidence) | Our status | Notes |
|---|---|---|
| BLE connect/scan/capabilities, NUS+SPP | **DONE** | hardware-verified |
| Live HR | **DONE** | cmd 105 only; byte3 else RRI fallback + median-of-8 smoothing; verified live on-wrist (`69 bpm · live`) |
| HR history cmd 21 (+interval read-back) | **DONE** | band-reported interval drives the time axis; per-day pull |
| Steps/calories/distance/active min cmd 67 | **DONE** | day records |
| Sleep bc 0x27 + nights + stages | **DONE** | stage graph on Today + detail |
| SpO₂ hourly bc 0x2A | **DONE** | series + spot |
| Stress cmd 55 / HRV cmd 57 | **DONE** | slot history |
| Battery, set time, unbind-stop frames | **DONE** | |
| HR logging interval cmd 22 + read-back | **DONE** | persisted, clamped 1–60; on-wrist effect of *changing* it unverified |
| Find band (haptic) | **DONE** | cmd 80 |
| Sedentary/drink reminders → band (cmd 0x25/0x27) | **DONE** | wired to reminders toggle |
| Alarms on band | **DONE (write path hardware-verified 6 Dec)** | cmd 0x23 frames `[slot, enabled, bcd(h), bcd(m), 7 day-bits]` + clear, byte-matched to vendor golden; band ACKs (0xA3 0xEE); app-side list persisted. Vendor `AlarmBean(id, minutesOfDay, label, enabled, weekMask, …)` maps 1:1. Vibration firing itself pending user confirmation; band read-back of slots not implemented |
| Push notifications → band (`message_push` per-app rules, NotificationListener) | **PARTIAL → rules UI DONE 6 Dec** | native listener + `PackageTypeMapper` + `CategoryPrefs` existed; added native `getCategories` reader + Dart `PushApi.categories()` + new **Band alerts** screen (Settings → Band alerts) with master switch, notification-access row and 15 per-category switches. Verified ON-DEVICE 6 Dec 13:53: screen renders native defaults, toggling Twitter wrote `cat_7=true` to `h59_push_prefs.xml`. Deliberately NOT copied: pushing notification *text* to the band (vendor `PushMsgUintReq` 0x72 does) — only the category type byte is sent; text never leaves the phone |
| Calls/SMS content to band | **PARTIAL → band-button call control ADDED 7 Dec** | `XPhoneStateReceiver`/`SmsReceiver` equivalent = our push plugin. Band→phone call events: **cmd 0x11 `PhoneNotifyRsp`** (AAR `BeanFactory` case 17; action byte, `isReject()==1`; `Mmi` 3=answer/4=reject/5=end) + 0x73 touch-gesture type 6 (`TOUCH_GESTURE_STATE_ANSWER_CALL`). Ported: `parsePhoneNotifyAction`/`phoneCallAction` (`lib/protocol.dart`), routed in `ble.dart` → `BandReading.callAction` → native `CallControlPlugin` (`com.h59.h59/callcontrol`, TelecomManager answer/endCall gated on `ANSWER_PHONE_CALLS`, added to manifest; UI row on Device → Calls opens app settings to grant). Tests: `test/call_control_test.dart` (7). Real button press on air NOT yet observed (phone disconnected) |
| Export/import, Health Connect write | **DONE** | JSON/CSV + HC mapping |
| AI health analysis | **DONE (local)** | Gemini, consent-gated; vendor uses server `ai_analyze_entity` — we deliberately don't send data off-device |
| Sport: 176 types | **PARTIAL → session control + history sync ADDED 6 Dec** | 176-type picker + phone stopwatch existed. Band session = **cmd 0x77** (`Mmi.AU_MMI_RWS_POWER_OFF`=119), payload `[sub, sportType]`, sub 1=start/2=pause/3=resume/4=stop (`V6.a` in `SportRunningActivity`); wired into SportScreen ("ACK not decoded yet" labeled honestly). **Workout history (`sport_plus_detail`) recovered from the bundled vendor AAR** (`qring_sdk_1.0.0.60.aar` → `SportPlusHandle`): summary req `bcFrame(0x41, le32(0))`, detail req `bcFrame(0x43, [type, le32(start)])`, responses bc 0x42/0x44/0x45 — implemented in `lib/protocol.dart` (`buildSportSummaryRequest`/`buildSportDetailRequest`/`parseSportSummaryBody`/`parseSportLayoutBody`/`parseSportDetailsBody`/`SportPlusSync`), transported in `lib/ble.dart` (`syncSportPlus()`), surfaced on the Sport screen ("Workouts on your band"), persisted. Tests: `test/sport_plus_test.dart` + golden frames. **On-air VERIFIED 6 Dec 19:26 IST**: our app sent `BC 41 04 00 00 24 00…` (bc 0x41, le32(0)) and the H59 answered **bc 0x42 with a 1-byte body (count=0)** — the sport-plus channel works on the H59; the band simply has 0 stored workouts, so the UI honestly shows the empty state. cmd-0x77 session ACK still unobserved on air. GPS run screen + native service exist, on-device run unverified |
| GPS track logging (TrackingService) | **MISSING** | foreground service + TCX; vendor has full `gps_detail` |
| Watchfaces/themes/wallpapers/market (`watch_face*`, `custom_face`, OSS market) | **MISSING** | incl. paid faces (`pay_watch_face`) |
| Firmware OTA / DFU (JieLi `DfuHandle`, `FirmwareOtaResp`) | **MISSING** | high brick risk; needs native Jieli SDK or recovered DFU protocol |
| On-band music / ebook / album (`music_to_device`, `ebook_entity`, `audio_file_entity`) | **DONE in code 7 Dec (on-air unverified)** | Generic file send recovered from the AAR's `FileHandle` on the **bc channel**: bc **49** init `[1][le32(total)][nameLen][name utf8]`, bc **50** data `[le16(idx 1-based)][lzo1x(chunk ≤1024)]` (frame split into 240-byte BLE writes like the vendor's `BleDataBean`), bc **51** end (empty body, crc=0xFFFF). LZO1X-1 ported pure-Dart (`lib/lzo.dart`), pinned byte-for-byte against the AAR's own `MiniLZO.lzo1x_1_compress` vectors (`test/file_transfer_test.dart`). Transport `BleBandSource.sendFile`, UI "Send file to band" on Device screen with SAF picker (`FilePickPlugin.kt`, channel `com.h59.h59/filepick`) + honest "sent, install not confirmed" wording. Whether the H59 accepts bc 49/50/51 for music/ebook is UNVERIFIED on air. (The RealSil `LocalPlaybackTransferEngine` path used by QWatch for song lists is NOT ported — proprietary engine, no hardware to verify against.) |
| Meetings/transcription (`meeting_entity`, quotas) | **MISSING** | cloud speech |
| ECG acquisition + risk analysis (`qc_ecg_entity`, `ecg_risk_analysis_cache`) | **PARTIAL** | Dart maths (RMSSD/SDNN) done, labelled derived; no sample transport |
| Contacts → band (`contact_entity`) | **MISSING** | |
| Weather push | **MISSING** | `WeatherResp` |
| Women's health / menstruation, blood sugar, temperature, UV, body battery, reduce-fat, ring pressure | **MISSING** | respective tables above |
| Prayer/Quran/99 names (`quran_entity`, `worship_time_entity`, `muslim_*`, assets/quran.json) | **MISSING** | |
| Strava / Google Fit sync | **MISSING** (HC done instead) | `strava_sync_task` |
| Horoscope, chat/CS, e-card, app lock | **MISSING** | `ConstellationFortuneActivity`, `QcChatActivity`, `ECardGuideActivity`, `AppLockActivity` |
| Nap protocol (`sleep_lunch_protocol`) | **DONE + ON-AIR VERIFIED 6 Dec** | recovered from the bundled vendor AAR (`LargeDataHandler`, `ACTION_New_Sleep_Protocol_Lunch` = bc 0x3E, sent with the normal bc-0x27 sleep request): body `[totalDay][dayIndex][dayLength][startMin u16][endMin u16][(stage,min)…]`. Ported as `parseSleepLunchBody` (`lib/protocol.dart`), routed in `ble.dart` `_onBc`, surfaced as "Nap" rows on Track → Sleep, persisted. Nap stage-type map NOT decoded (raw bytes kept). Tests: `test/nap_protocol_test.dart`. **On air 6 Dec 19:18:06 and 19:25:42/19:26:41 IST: logcat shows `BC type=0x3e bytes=11` → `naps=1` on every sync** — the H59 really sends nap frames |

## 6. Vendor bugs we must NOT copy (already documented, fixed in our port)

From `docs/RE_H59_PROTOCOL.md` §7: `parsePpg` accepting non-0x69 frames
(cmd-21 indices 13/14 cross-talk → garbage HR/SpO₂), LargeData appending
foreign frames when its buffer is non-empty, `stopHr()` never called before
LargeData sync. Our `lib/protocol.dart` + `lib/ble.dart` guard all three
(regression tests in `test/hr_truth_test.dart`, `test/hardware_golden_test.dart`).

## 6b. DEVICE_NOTIFY (cmd 0x73) — decoded event map

The band pushes unsolicited events on 0x73 (the app never sends it). Vendor
payload byte k = our frame byte k+1. Handler chain: `Bf/l.java` (case 115/120)
→ `X6/C0395l` (stores type) → `da/l.java` / `e9/c.java` / `ha/a.java`.

| type | meaning (vendor code) | payload |
|---|---|---|
| 1 | HR data changed on band (fires at the HR logging interval) | — |
| 2 | blood pressure measured | — |
| 3 | SpO₂ sync start | — |
| 4 / 11 / 13 | generic/home sync triggers | — |
| 5 | temperature measured | — |
| 7 | generic UI refresh (`ha/a.java`) | — |
| 9 | generic event (posted as-is) | — |
| **12** | **battery/charge** | `[2]`=level %, `[3]`=charging |
| 16 | settings changed on band → app re-sends cmd 22 | — |
| 37 | 4-byte int event (posted to two event buses) | `[2..5]` LE int |
| 48 | couple-watch double-click button | — |
| **49** | **band-side HIGH HR alert** ("heart rate too high (currently: N)") | `[2]`=bpm |
| **50 / 51** | **drink-water / sedentary reminder fired on band** | — |
| 52 | misc coroutine action | — |
| **55** | **live HR report** | `[2]`=bpm |
| 56 | 2-byte "praise" event | `[2..3]` |
| **58** | **heart warning: low/high** | `[2]`=1 low/2 high, `[3]`=bpm |
| **64** | **SpO₂ report** | `[2]`=% |
| 43 / 44 | **not handled natively** — seen in the hourly burst; semantics unverified | — |

Observed live on H59_BA06 (6 Dec, logcat): type 1 every 5 min at :30; type 12
`[115,12,49,0,…]`; hour-boundary burst 06:00:00–06:00:15 with types 4, 43, 44, 2.
Our app (`lib/protocol.dart` `parseDeviceNotify`) decodes this map and routes
battery/HR/SpO₂ reports into readings; alerts and reminders are logged.

## 7. What this means for us (priority order)

1. **Alarms → band write verification** — DONE 6 Dec (write/clear ACKed; firing
   pending the 12:20 buzz). Next: **surface cmd 0x73 events in the UI** —
   battery/HR/SpO₂ reports already flow into readings; band-side HR alerts
   (49/58) and reminder events (50/51) are decoded but only logged.
2. **Per-app notification rules** — DONE 6 Dec (Band alerts screen, on-device
   verified). Remaining: pushing notification *text* to the band via 0x72
   (`message_push` frames) — deliberately NOT implemented (privacy: text stays
   on the phone; only the category byte is sent).
3. **Band sport sessions** — cmd 0x77 start/pause/resume/stop DONE 6 Dec;
   `sport_plus_detail` history sync DONE 6 Dec (bc 0x41/0x43 → 0x42/0x44/0x45,
   from the vendor AAR's `SportPlusHandle`). Both **on-air unverified** (phone
   off adb). Next: verify on device when it reconnects.
4. **GPS foreground service + TCX export** (pure native plugin, no band needed).
5. **Watchface install** (file transfer framing, no market) — medium risk.
6. **OTA/DFU** — only with the Jieli path or recovered DFU protocol + rollback;
   brick risk.
7. Everything in the MISSING rows above is product-scope, not protocol-blocked;
   the vendor DB table names give us the exact data models to mirror.
