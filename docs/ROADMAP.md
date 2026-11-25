# ROADMAP — QWatch Pro feature parity, then beyond

**Status:** aggressive, concrete build plan. Authoritative target: `docs/FEATURE_PARITY.md`
(all P0–P3 rows). Current state: `docs/FEATURE_COVERAGE.md`. This document is a
**plan only** — no app source was modified to produce it.

**Evidence tags** (inherited from the RE docs): `[B]` verified on hardware / working
Python client · `[HIGH]` decompiled or manifest fact · `[MED]` strong bytecode
correlation · `[LOW]` inferred · `[INFERRED]` key verified, payload not · `[STUB]`
no wire command known · `[GAP]` must be recovered before coding.

**Non-negotiable principles** (from `PRODUCT.md` §2 and `FEATURE_PARITY.md` §8):
never invent data (`—` when absent), capability-gate every feature, resume
interrupted syncs, surface permission rationales, keep notification text on-device,
label every derived/medical value (`estimated`, `reference only / not a medical
device`). A stub that says "not wired" beats a fake success. **This roadmap
preserves that rule while deleting the stubs.**

---

## 0. Baseline — what is already banked

`FEATURE_COVERAGE.md` + a grep of `lib/` show the following. Everything below is
**verification/hardening work**, not greenfield:

| Area | Present | File(s) | Residual work |
|---|---|---|---|
| BLE scan/connect/bind/MTU, NUS + SPP framing, CRC8/CRC16, decoders | Real transport | `lib/ble.dart`, `lib/protocol.dart` | hardware pass on Galaxy S25 |
| Live HR/RRI, HR/stress/HRV/steps history, staged sleep, SpO₂ bc 0x2A | Parsers + AI summary, 25 tests | `lib/protocol.dart` | capture golden vectors, both sleep protocols |
| 176 sport types, alarms, find-band, device settings, reminders | UI + builders | `lib/features.dart`, `lib/device_features.dart` | verdicts on INFERRED payloads |
| Notification/call/SMS → band haptics, metadata-only privacy | Native Kotlin bridge | `android/.../push/`, `lib/push.dart` | answer/reject (gap G4) |
| OTA state machine, DFU 7-step seam, watchface seam | Stub platform by default | `lib/device_features.dart:536–1010` | native wrapper (gaps G5/G6); `main.dart:148` passes no managers |
| Weather key 0x1A, contacts, music/camera | Builders, INFERRED payloads | `lib/device_features.dart:404–470` | payload confirmation (gap G8) |
| Export/import, AI prompt/report cache | 15 tests | `lib/data_features.dart`, `lib/lib/ai.dart` | valid Gemini key (currently `API_KEY_INVALID`) |
| Health Connect / Strava | Explicit stubs | `lib/features.dart:2087–2136` | gaps G2/G3 |
| ECG / social / prayer / call answer / iOS | Absent | — | gaps G1/G9/G4/G10 |

**Verification baseline to preserve:** `flutter analyze` clean in owned files,
`flutter test` 40/40, `flutter build apk --debug` succeeds (per `FEATURE_COVERAGE.md`).
Note `PORT_OPENH59.md` and `DATA_FEATURES.md` report pre-existing analyzer errors in
sibling files (`store.dart`, `features.dart`, `main.dart`, `screens.dart`) from
concurrent work — **M0 owns getting the whole tree clean**.

---

## 1. The three permanent open questions (resolve in M0, before any gap work)

These are contradictions between recovered docs. Every gap charter below assumes M0
has settled them; do not code around them.

1. **CRC family.** `PORT_OPENH59.md` uses CRC16/Modbus poly `0xA001`; `RE_H59_PROTOCOL.md`
   §8.3 uses CCITT-FALSE poly `0x1021` MSB-first; `RE_QWATCH_PROTOCOL.md` §3.2 uses
   reflected `0x8408`. These are three different algorithms. **Action:** capture one
   real `0xBC` frame per transport (NUS large data, SPP `de5bf729`, OTA chunk cmd
   `0x03`) and commit golden vectors with the exact poly for each. Do not assume one
   CRC fits all.
2. **ECG command family.** Vendor AAR exposes `CMD_HEALTH_ECG_START=0x6C`,
   `DATA=0x6D`, `PPG=0x6E`, `STATUS=0x6F`, `MEASURE_TIME=0x70` (`RE_VENDOR_SDK.md` §4.5),
   but the shipped QWatch app uses `0x78` for ECG start/status/stop
   (`RE_QWATCH_PROTOCOL.md` §4 `[HIGH]`). **Action:** decide per firmware generation;
   never send both blindly.
3. **INFERRED payload ledger.** `DEVICE_FEATURES.md` §1–§3 marks brightness, battery
   saver, sedentary, drink, touch, music, ANCS push text, weather and contact records
   as INFERRED. **Action:** run one device-in-the-loop capture per command; upgrade
   each to VERIFIED or mark it `unsupported` in the capability sheet. A wrong
   `0x54` is especially dangerous: it is both `CMD_GPS_ONLINE` and
   `CMD_CLOSE_BLUE_TOOTH` (`RE_VENDOR_SDK.md` §4.5).

---

## 2. Milestones M0–M10

Schedule is aggressive and assumes three parallel workstreams: **(P)** protocol/RE +
hardware rig, **(N)** native/Kotlin + AAR, **(C)** cloud/Dart UI. Person-days are
`optimistic–expected`, additive within a stream, parallel across streams.

### M0 — Truth base, harness and full-tree green *(workstream P; 6–9 d; blocks all others)*
- Build a capture/replay rig: BLE sniffer or Android HCI snoop + a Dart frame-replay
  test tool; commit golden vectors for every `[B]`/`[HIGH]` fact used later.
- Settle §1 open questions; write the verdicts into `docs/RE_QWATCH_PROTOCOL.md`,
  `docs/RE_H59_PROTOCOL.md`, `docs/DEVICE_FEATURES.md`.
- Fix the pre-existing analyzer errors in `store.dart`/`features.dart`/`main.dart`/
  `screens.dart` so *whole-project* `flutter analyze` is clean; keep 40/40 tests green.
- Add a capability-gating matrix test: every `action_*` flag maps to a UI gate.
- **Exit criteria:** `flutter analyze` → no issues project-wide; `flutter test` → all
  green; ≥1 captured real frame for each CRC family with committed golden vectors;
  all three §1 verdicts recorded; every INFERRED command has a capture schedule.
- **Depends on:** nothing. **Kill criteria:** no band on site → freeze all gap work,
  ship honest stubs only.

### M1 — ECG capture + risk, honestly labelled *(gap G1; P+N; 12–20 d)*
- Feature IDs F-201…F-206. Wire waveform acquisition, derived metrics, history,
  and a 6-dimension risk report with `provider_mode` and disclaimers.
- **Exit criteria:** with `action_support_ecg` true, guide→measure→waveform→result→
  history works on hardware; sample rate + QTC/RMSSD/SDNN computed from captured
  frames; risk screen shows `estimated` or `unavailable` (never a diagnosis) and
  surfaces `ecg_risk_disclaimer`; failure states (not worn, charging, not calibrated)
  are tested; `ecg_risk_analysis_cache` keyed by fingerprint + `rule_version`.
- **Depends on:** M0 (CRC + ECG command-family verdict). **Risk:** high.

### M2 — Weather payload confirmation *(gap G8; P; 2–4 d)*
- Close the last INFERRED payload in `WeatherSync`; add 4-day forecast with verified
  condition-code ↔ icon mapping and signed temperatures.
- **Exit criteria:** real band accepts 0x1A frame and displays correct date,
  condition, min/max and UV; golden vector committed; `DEVICE_FEATURES.md` §2
  changed INFERRED → VERIFIED (or the field offsets corrected).
- **Depends on:** M0. **Risk:** low. Cheapest credibility win — do it first if the rig is ready.

### M3 — GPS run tracking *(gap G7; P+N; 8–13 d)*
- Feature IDs F-302…F-306. Phone-GPS foreground tracking, route map/history, sport
  start/stop from phone, A-GPS warming, band GPS where supported.
- **Exit criteria:** 10-minute run records real lat/lon, distance, duration, HR;
  route survives app restart and export; all GPS rows replace `kNoData` with real
  values or `—`; background permission denial degrades to foreground-only with an
  explanation; no `0x54` command sent until M0 resolves its collision.
- **Depends on:** M0; shares models with M4 (Strava). **Risk:** medium-high.

### M4 — Strava OAuth + TCX export *(gap G3; N+C; 7–12 d)*
- Feature ID F-307. OAuth PKCE flow, token storage, activity selection, TCX writer,
  retry queue (`strava_sync_task`), connect/disconnect UI.
- **Exit criteria:** connect → upload a GPS run → verify activity appears on Strava
  with correct time/distance/points; token refresh works; retry after 429/network
  failure resumes from the queue; no client secret in the shipped binary.
- **Depends on:** M3 for tracks; M0 for credential hygiene. **Risk:** medium.

### M5 — Health Connect sync *(gap G2; N+C; 6–10 d)*
- Feature ID F-308. Native Health Connect facade + Dart mapping for steps, HR,
  sleep, weight and workouts; replace the `lib/features.dart` stub with real state.
- **Exit criteria:** on API 34+ (or installed HC), grant READ/WRITE → our recorded
  steps/HR/sleep appear in Health Connect and vice versa; dedupe by source+timestamp;
  denial leaves the row "Not connected" with rationale, no crash, no fake data;
  privacy policy + Play data-safety declaration published.
- **Depends on:** M0; iOS counterpart deferred to M10. **Risk:** medium.

### M6 — Phone bridge: call answer/reject *(gap G4; N; 10–16 d)*
- Feature F-402 completion. `InCallService`, companion-role flow, accept/decline
  commands from band, permission rationale, Play policy disclosure.
- **Exit criteria:** ringing → band haptic → band button → call answered/rejected on
  a real device with companion role granted; state echoed back over `PushEvent`;
  if role/permission denied the app still vibrates and shows an explicit
  "answering not available" state; no SMS/call-log content ever leaves the device.
- **Depends on:** M0; existing `lib/push.dart` + `android/.../push/`. **Risk:** high.

### M7 — OTA native wrapper *(gap G5; N; 10–16 d)*
- Feature F-601. Wire `DfuPlatform` to vendor `DfuHandle`; flash a real binary with
  progress, resume, CRC/size checks and reconnect on the SPP DFU profile.
- **Exit criteria:** flash a known-good firmware on a spare band at ≥30 % battery;
  progress streams to UI; interruption resumes; bad file rejected *before* switchToOta;
  `endAndRelease()` runs on every failure path; brick-recovery documented. No OTA is
  attempted on a device whose M0 CRC/OTA verdict is missing.
- **Depends on:** M0; AAR licence (§G5). **Risk:** very high (brick).

### M8 — Watchface file transfer *(gap G6; N+C; 8–13 d)*
- Features F-602…F-605. Wire `WatchfacePlatform` to `FileHandle`; list/apply/delete,
  custom face assets, themes/wallpapers gated by capability flags.
- **Exit criteria:** a bundled face installs and applies on hardware; delete is
  confirmed and reversible by re-apply; marketplace rows show real assets or
  "not configured"; large-data transfer survives a dropped connection via cursor;
  no 0x3A payload invented — M0 verdict required first.
- **Depends on:** M0, shared AAR plugin from M7. **Risk:** medium-high.

### M9 — Social + prayer/content *(gap G9; C + cloud; 14–24 d)*
- Features F-609, F-703, F-801…F-809, F-901…F-907. Ship offline-first prayer/Quran/
  tasbeeh before any server-backed social feature behind a feature flag.
- **Exit criteria:** prayer times computed for ≥3 calculation methods with offsets;
  Qibla, Quran reader (zh/en/ar) and 99 names read from bundled JSON with bookmarks;
  tasbeeh count + haptics sync to band (`0x7A`/`0x7B`, type-37 notify); friends/lover/
  QR/horoscope/AI/chat show real data when the backend exists, explicit disabled
  states when it does not; every Detail page shows source + last sync + count.
- **Depends on:** M0 (capability bits), backend credentials for social only. **Risk:**
  low for local content, high for social.

### M10 — iOS support *(gap G10; N+C; 16–26 d)*
- Platform parity where possible, **explicit disabled states** where iOS forbids it.
- **Exit criteria:** iOS build installs; BLE core metrics work via the same Dart
  protocol layer; HealthKit sync and ASWebAuthenticationSession Strava sign-in work,
  with errors handled;
  notification access / SMS / call answer / Wi-Fi import / A-GPS / AAR-DFU rows
  show "Not available on iOS" — never fabricated data; UI passes the same 44 pt /
  no-clipping / 60 fps / light+dark checks as Android.
- **Depends on:** M1–M9 feature semantics frozen. **Risk:** high scope.

### M11 — Quality hardening (consumes `CRITIQUE_*.md` when they appear)
See §4. **Trigger-based:** this milestone opens on the first `docs/CRITIQUE_*.md`
and re-opens for every new one. As of this document's creation, **no
`CRITIQUE_*.md` exists** (verified by glob) — the slot is reserved, not invented.

---

## 3. Gap charters — the ten remaining gaps in detail

Each charter has the six requested fields. Files named are *where the work will go*;
this document does not create or edit them.

### G1 — ECG risk analysis (F-201…F-205)
- **What to build:** (a) ECG acquisition session — guide → posture check (incl.
  `action_ecg_contact_on_back` variant) → waveform capture → derived metrics
  (QTC, RMSSD, SDNN, PNN20, QRS/ST) → history/calendar/raw-log export; (b) 6-dimension
  risk report (arrhythmia, atherosclerosis, coronary, fatigue, myocardial, stress;
  ~30 labels, 4 levels) with age/BP/glucose inputs, `provider_mode` ∈ demo/estimated/
  unavailable, `rule_version`, and a cached report keyed by fingerprint. Never present
  as diagnosis.
- **Files to touch:** `lib/protocol.dart` (0x78 builders/parsers, 0x6C–0x70 alternative,
  capability bit `a[9]&0x02`), new `lib/ecg.dart`, new `lib/ecg_screen.dart`,
  `lib/models.dart` (`EcgRecord`), `lib/persistence.dart` (or new `EcgStore`),
  `lib/main.dart` (wire), `lib/features.dart` (Detail entry), `pubspec.yaml` if a
  plugin is added; optional native `android/.../ecg/EcgPlugin.kt`.
- **Recovered protocol facts:** `EcgActivity.M` / `K9.i/j/k` → 0x78 start/status/stop
  `[HIGH]` (`RE_QWATCH_PROTOCOL.md` §4); analysis schema string
  `":measurement-3/schema-1/window-500-30500/.../qtc-4-heart-rr-8-st-2:"` → on-device
  pipeline `K9/y1.i` `[HIGH]` (§6); `qc_ecg_entity`, `ecg_measurement_analysis`,
  `ecg_risk_analysis_cache` + `rule_version`/`provider_mode` (FEATURE_PARITY §1.1,
  F-205); `HealthEcgRsp` raw packet (§1.4); `a[9]&0x02 → supportEcg` `[HIGH]`
  (`RE_H59_PROTOCOL.md` §5.5); `ACTION_support_ecg`, `action_ecg_contact_on_back`
  (FEATURE_PARITY §1.2). PDFs document **no** ECG format (AMB-06) — APK RE is the only source.
- **Dependencies / credentials:** licence to use vendor `EcgMetricsCalculator`/
  `EcgRisk*` from the AAR; otherwise pure-Dart derived metrics only. No API key
  unless the risk model is server-hosted (then a signed endpoint + medical disclaimer
  review). Regulatory/legal sign-off for any risk language.
- **Risk:** **High** — two competing command families (§1.2), medical-claim liability,
  vendor algorithm secrecy. Mitigation: `estimated/unavailable` labels, disclaimers,
  AAR path only if licensed, no fallback that silently guesses a risk score.
- **Effort:** 12–20 person-days (capture 3–5, waveform+metrics 4–7, risk UI+cache 3–5,
  legal/test 2–3).

### G2 — Health Connect (F-308)
- **What to build:** a native Kotlin Health Connect plugin with a Dart facade; map
  our `Vitals`/`DayRecord`/`SleepSession` to Health Record types (Steps, HeartRate,
  SleepSession, Weight, ExerciseSession) and read back with dedupe. Replace the
  `lib/features.dart:2091–2113` stub. Keep one Dart interface so iOS HealthKit can
  implement the same contract (G10).
- **Files to touch:** new `lib/integrations/health_connect.dart`; new
  `android/app/src/main/kotlin/com/h59/h59/health/HealthConnectPlugin.kt`;
  `android/app/src/main/AndroidManifest.xml` (`android.permission.health.READ_*`/
  `WRITE_*`, `<queries>` for `com.google.android.apps.healthdata`); `lib/features.dart`;
  `lib/models.dart`; `lib/main.dart`; `docs/FEATURE_COVERAGE.md`.
- **Recovered protocol facts:** F-308 names `ThirdPathSyncActivity`, `Action_GoogleFit`,
  `GoogleFitDataBean` and `com.google.*` health record types (FEATURE_PARITY §5.2);
  QWatch shipped Google Fit, which is now superseded by Health Connect on API 34+ —
  keep the same metric set, change only the transport. `Action_GoogleFit` capability
  flag (§1.2) gates the row.
- **Dependencies / credentials:** Android 14+ or Health Connect APK; Play Console
  health-data declaration + privacy policy; no API key; HealthKit entitlement later.
- **Risk:** **Medium** — permission-declaration rejection, duplicate/double-counted
  records, OEM HC availability. Mitigation: dedupe on `(source, timestamp)`, dry-run
  writes in debug, explicit "not connected" on denial.
- **Effort:** 6–10 person-days.

### G3 — Strava OAuth (F-307)
- **What to build:** OAuth 2.0 **PKCE** authorize flow via registered redirect,
  encrypted token store + refresh, activity picker, TCX 1.1 generator from GPS points
  (`<TrainingCenterDatabase ... Sport="Running">`, `<TotalTimeSeconds>`,
  `<DistanceMeters>`, trackpoints with time/lat/lon/elevation/HR), upload queue with
  backoff (`strava_sync_task`), connect/disconnect UI replacing
  `lib/features.dart:2114–2136`.
- **Files to touch:** new `lib/integrations/strava.dart`, `lib/integrations/tcx.dart`,
  new `lib/models.dart` types (`StravaTask`, `GpsTrack`), new
  `android/.../strava/StravaCallbackActivity.kt` + manifest intent-filter/`<queries>`;
  `lib/features.dart`; `lib/persistence.dart`; `lib/main.dart`.
- **Recovered protocol facts:** `StravaCallbackActivity`, `com.strava` scheme,
  `strava_gps_export`, `strava_sync_task`, TCX tags `[HIGH]` (FEATURE_PARITY F-307;
  `RE_QWATCH_PROTOCOL.md` §8 lists the full `com.qcwireless.qcwatch.ui.mine.thirdSync.strava`
  class inventory — `StravaCredentialStore`, `StravaTokenResponse`, `StravaUploadResponse`,
  `StravaSyncWorker`, `StravaPoint`, `StravaHeartRateSample`); `gps_detail` schema
  (FEATURE_PARITY §1.1).
- **Dependencies / credentials:** Strava API client ID + **server-held** client secret,
  registered redirect URI (e.g. `h59://strava/callback`), verified app ownership;
  rate limits 100 req/15 min and 1000/day → queue must back off. No secret in binary.
- **Risk:** **Medium** — redirect/intent hijack, secret leakage, TCX schema rejection,
  rate limiting. Mitigation: PKCE, server-side token exchange, golden TCX against a
  known-good sample, exponential backoff.
- **Effort:** 7–12 person-days.

### G4 — Call answer / reject from band (F-402 completion)
- **What to build:** an Android `InCallService` + companion-device role flow; accept/
  decline event from band (existing ANCS/call haptic path) mapped to native
  `answerRingingCall()` / `endCall()`; state echo to Dart via `PushEvent`;
  permission-rationale + "answering unavailable" screens. SMS quick-reply and
  call-forwarding (F-403…F-405) ride the same plugin.
- **Files to touch:** new `android/.../push/InCallService.kt`, new
  `android/.../push/CallControlPlugin.kt`; edit
  `android/.../push/XPhoneStateReceiver.kt`, `android/.../push/CallMonitor.kt`,
  `android/app/src/main/AndroidManifest.xml` (BIND_INCALL_SERVICE,
  `ANSWER_PHONE_CALLS`, companion-role intent; note the manifest currently omits
  `ANSWER_PHONE_CALLS`/`READ_CALL_LOG` deliberately) and `MainActivity.kt` (role
  request); `lib/push.dart` (add `answerCall`/`rejectCall`, state values);
  `lib/features.dart` (Settings/Band rows); `lib/main.dart`.
- **Recovered protocol facts:** `XPhoneStateReceiver`, `ACTION_supportCallReminder`,
  `SetANCSReq.setCall`, `PhoneNotifyRsp` (FEATURE_PARITY F-402); `MessPushUtil.pushMsg`
  call type `0x00` and `PushMsgUintReq` key `0x72` (`RE_SDK_PDF.md` §8.3;
  `lib/push.dart:9` already has `PushType.call = 0x00`); `SetANCSReq` named setters —
  **do not hand-build masks**, bit positions are unpublished (AMB-04); `DeviceNotifyRsp`
  `unsignedDataType` rule (`RE_SDK_PDF.md` §11).
- **Dependencies / credentials:** Play Store declaration for `ANSWER_PHONE_CALLS` and
  companion role; Android 12+ `ROLE_COMPANION_DEVICE`; no API key. OEM dialer testing
  matrix (Samsung One UI is the reference device).
- **Risk:** **High** — Play policy eligibility, companion-role grant flow, OEM
  differences, call-state races, restricted-permission removal. Mitigation: opt-in
  "advanced" toggle, graceful haptic-only fallback, never log number/text.
- **Effort:** 10–16 person-days.

### G5 — OTA native wrapper (F-601)
- **What to build:** a Kotlin plugin wrapping vendor `DfuHandle` behind the existing
  `DfuPlatform` seam; register the SDK's `QCBluetoothCallbackCloneReceiver` in
  `Application.onCreate()`; reconnect on the SPP DFU profile after `switchToOta`;
  stream progress over `EventChannel('h59/dfu/progress')`; keep the 30 % battery
  guard, size/CRC checks, resume, force flag, and `endAndRelease()` cleanup.
- **Files to touch:** new `android/.../dfu/DfuPlugin.kt`, new
  `android/app/src/main/kotlin/com/h59/h59/H59Application.kt` (or `MainActivity.kt`
  if no Application class exists), `android/app/build.gradle` (flatDir AAR dep),
  `lib/main.dart:148` (**pass `MethodChannelDfuPlatform()` into `DeviceControlScreen`**),
  `lib/device_features.dart:536–880` (seam already correct; no logic rewrite needed),
  `docs/DEVICE_FEATURES.md` §4.
- **Recovered protocol facts:** exact 7-step map is already implemented in
  `lib/device_features.dart:665–673` (`dfu.initCallback` → `switchToOta` → `checkFile`
  → `start` → `sendPacket` → `check` → `endAndRelease`) from `DfuHandle` signatures
  `[HIGH]` (`RE_VENDOR_SDK.md` §3.6); `SERIAL_PORT_SERVICE=de5bf728…`, write
  `…72a`, notify `…729` (§4.1); OTA chunks = 2-byte LE index + 1024 bytes in a 0xBC
  frame cmd `0x03`, 12,288,000-byte cap, additive checksum + CRC16 (`RE_QWATCH_PROTOCOL.md`
  §5 `[HIGH]`); `SwitchOTARsp`, `dfuFileCrc16`, `AU_MMI_OTA_OVER_BLE_START`,
  `sppOtaSupported` (FEATURE_PARITY §5.2); `LargeDataHandler.initEnable()` must run
  in `onServiceDiscovered()` (`RE_VENDOR_SDK.md` §5.2).
- **Dependencies / credentials:** **legal right to ship `qring_sdk_1.0.0.60.aar`**
  (present at repo root, 3 MB); a spare test band; firmware binaries from vendor;
  no API key. Manufacturer permission if branded firmware is redistributed.
- **Risk:** **Very high** — brick, bootloader handoff, CRC family conflict (§1.1),
  AAR redistribution. Mitigation: battery ≥30 % + file-size/CRC preflight, resume
  from chunk index, never guess a DFU opcode, test only on a spare unit first.
- **Effort:** 10–16 person-days (native 6–9, verification 3–5, legal/test 1–2).

### G6 — Watchface file transfer (F-602…F-605)
- **What to build:** wire `WatchfacePlatform` to `FileHandle`; list/apply/delete
  market + custom faces, DIY face image transfer, themes/wallpapers gated by
  capability; download assets in Dart (HTTP + cache) and hand a local path to native;
  resume/cancel large-data transfer with a cursor.
- **Files to touch:** new `android/.../watchface/FileTransferPlugin.kt` (or fold into
  the G5 AAR plugin), `lib/device_features.dart:892–1010` (seam exists),
  `lib/main.dart:148` (pass `MethodChannelWatchfacePlatform()`), `lib/features.dart`
  (browse/install UI), new `lib/models.dart` `WatchFaceAsset`, `pubspec.yaml` (bundle
  face assets), `docs/DEVICE_FEATURES.md` §5.
- **Recovered protocol facts:** `DialIndexReq` key `0x75` `[HIGH]`
  (`RE_VENDOR_SDK.md` §4.5); `ACTION_Custom_WatchFace=58 (0x3A)` and `bcFrame()`
  `0xBC|action|len(u16 LE)|crc16(u16 LE)|body` `[HIGH]` (§3.5, §4.3);
  `FileHandle.executeFilePrepare/executeFileInit/cmdFileInit/start/cmdSendPacket/
  endAndRelease/customizeWatchFace` `[HIGH]` (§3.6); `FileHandle.TypeMarketWatchFace`;
  `Action_deviceThemeSupport/WallpaperSupport/AvatarSupport`, `Action_maxWatchFace`
  (FEATURE_PARITY §1.2); `SetTimeRsp.mMaxWatchFace`, `mSupportCustomWallpaper`
  (`RE_SDK_PDF.md` §5.1). Payloads remain **INFERRED** until M0 captures them.
- **Dependencies / credentials:** marketplace backend URLs/auth **or** ship a curated
  bundled catalogue (recommended first increment); AAR licence from G5; asset
  licensing for third-party faces.
- **Risk:** **Medium-high** — INFERRED payload offsets, large-data resume, destructive
  apply/delete, device reboot mid-transfer. Mitigation: confirmation dialogs already
  in `DeviceControlScreen`, golden capture before enabling, bundle-only first.
- **Effort:** 8–13 person-days.

### G7 — GPS run tracking (F-302…F-306)
- **What to build:** foreground location service, live run screen (duration/distance/
  pace/HR), route map, history + detail, phone-started sport via `PhoneSportReq`,
  band sport-record sync, A-GPS warming, band-GPS flag handling.
- **Files to touch:** new `lib/gps.dart`, `lib/features.dart:740–1135` (replace every
  `kNoData`/`GPS placeholder` row), `lib/models.dart` (`GpsTrack`, `SportSession`),
  `lib/persistence.dart`, new
  `android/.../gps/TrackingForegroundService.kt` + manifest
  (`FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`),
  `pubspec.yaml` (`geolocator`, `flutter_foreground_task`), `lib/main.dart`.
- **Recovered protocol facts:** `GpsActivity`/`GpsRunActivity`/`GpsMapActivity`/
  `TrackingService` flow, `gps_detail` table (FEATURE_PARITY F-305); `AgpsReq`,
  `Action_GPSSupport`, `Action_gpsLocationTime`, `Action_Action_gpsPermission`,
  `Action_Gps_Warming` (§1.2, §5.2); `O6.n.m(double,double,String)` likely GPS point
  push and `ACTION_Location_Protocol=32 (0x20)` `[HIGH]`
  (`RE_QWATCH_PROTOCOL.md` §6; `RE_VENDOR_SDK.md` §3.5); `PhoneSportReq` statuses
  1/2/3/4/6 and listener key `0x78` with **big-endian** duration/steps/distance/
  calorie layout (`RE_SDK_PDF.md` §12, §4.2a); `CMD_AGPS_SWITCH=0x30` and the
  `0x54` collision (§1.3 above) — resolve before sending.
- **Dependencies / credentials:** Play declarations for foreground/background
  location; location rationale UI; **no map API key required** if using an offline/
  OSM renderer (AMap/Baidu would need keys — avoid); A-GPS injection needs network.
- **Risk:** **Medium-high** — battery, background permission denial, `0x54` opcode
  collision, band-GPS firmware variance. Mitigation: foreground service + notification,
  pause on no movement, opt-in background, fail to phone-GPS-only.
- **Effort:** 8–13 person-days.

### G8 — Weather payload confirmation (F weather, `WeatherSync`)
- **What to build:** device-in-the-loop capture of `CMD_SEND_WEATHER_FORECAST`, confirm
  the 7-byte payload field order, signed temperature encoding, condition-code → icon
  map and UV range; update `buildForecast()` to emit up to 4 verified day frames;
  commit golden tests and flip the confidence tag to VERIFIED.
- **Files to touch:** `lib/device_features.dart:404–470`, new
  `test/weather_golden_test.dart`, `docs/DEVICE_FEATURES.md` §2,
  `lib/features.dart` (optional live forecast UI), capture tool under `tools/`.
- **Recovered protocol facts:** key `0x1A` `[HIGH]` (`RE_VENDOR_SDK.md` §4.5 —
  `CMD_SEND_WEATHER_FORECAST`, `req_keys.txt` line 258); `WeatherForecastReq.WeatherForecastBuilder`
  and `WeatherForecastRsp` (§3.3); `SetTimeRsp.mSupportWeather` capability
  (`RE_SDK_PDF.md` §5.1); 16-byte NUS frame with CRC8 `sum(bytes[0..14]) & 0xFF`
  `[B]` (`PORT_OPENH59.md`); current payload `[2, month(BCD), day(BCD), conditionCode,
  minTemp(i8), maxTemp(i8), uv]` is **INFERRED** (`DEVICE_FEATURES.md` §2).
- **Dependencies / credentials:** none for the wire capture; a forecast source for
  live data (Open-Meteo needs no key, or a provider key) and the band on the bench.
- **Risk:** **Low** — a wrong payload at worst shows wrong weather. Mitigation:
  capture before changing offsets; keep the existing honest "not wired" UI until verified.
- **Effort:** 1–2 d capture + 1–2 d code/test = 2–4 person-days. **Do this first — highest
  confidence-per-day in the roadmap.**

### G9 — Social + prayer / Quran features (F-801…F-809, F-901…F-907)
- **What to build:** two increments. **(a) Local/offline first:** prayer times +
  calculation methods/offsets, Qibla, worship reminders, prayer counting/goals synced
  to band, Quran reader with bookmarks (zh/en/ar), 99 Names, tasbeeh with haptics,
  home-card ordering. **(b) Server-backed, feature-flagged:** friends/lover/praise/
  QR pairing/horoscope/AI analysis/chat/account/app lock.
- **Files to touch:** new `lib/prayer.dart`, `lib/social.dart`, new screen files,
  `lib/models.dart`, `lib/persistence.dart`, `lib/features.dart`, `lib/main.dart`,
  `assets/quran.json`, `assets/anla_name.json`, `pubspec.yaml` (asset declarations);
  new Dart HTTP client for cloud features.
- **Recovered protocol facts:** capability flags `action_support_muslim`,
  `Action_muslimNotification`, `Action_muslimUserTarget`,
  `Action_Action_muslimDefaultTarget`, `Action_last_pray_location`,
  `action_support_friends`, `action_support_lover`, `action_new_praise`,
  `action_lover_interactive_count` (FEATURE_PARITY §1.2); `CMD_MUSLIM_DATA=0x7A`,
  `CMD_MUSLIM_GOAL_DATA=0x7B`, `CMD_AGPS_SWITCH=0x30` (`RE_VENDOR_SDK.md` §4.5);
  `MuslimReq`, `MuslimTargetReq`, `IntellReq`, `MuslimTargetReq(33)` (`RE_SDK_PDF.md` §10);
  `DeviceNotifyRsp.TYPE_MUSLIM_TASBIH_CLICK=37` (§11) and touch `appType=3` = praise
  counter (§9.2); tables `muslim_detail(_total)`, `worship_time_entity`, `quran_entity`,
  `anla_name_entity`, `customer_praise_entity` (FEATURE_PARITY §1.1); bundled APK assets
  `quran.json` (117 KB) + `anlaName.json` (13 KB) (§1.6); `supportMoslin`,
  `supportWorship`, `supportNewPraise` (`RE_SDK_PDF.md` §5.2).
- **Dependencies / credentials:** location permission (prayer times/Qibla, no key);
  licensed Quran translations with attribution; backend API keys + account system +
  moderation for friends/lover/chat/horoscope/AI; feature flag to disable all cloud
  rows when unconfigured.
- **Risk:** **Local low / social high** — calculation-method correctness (unit-test
  against known prayer-time vectors), content licensing, privacy/moderation, server
  availability. Mitigation: unit-tested algorithm, ship offline increment first, cloud
  behind explicit opt-in flag with honest disabled state.
- **Effort:** local prayer/Quran/tasbeeh 6–10 d; social 10–20 d; total 14–24 person-days.

### G10 — iOS support (F-001…F-009 core + platform-matched equivalents)
- **What to build:** iOS target using the same pure-Dart `protocol.dart`/`ble.dart`
  core; native HealthKit facade behind the G2 Dart interface;
  `ASWebAuthenticationSession` Strava flow; explicit "Not available on iOS" states
  for Android-only rows (general notification listener, SMS, call log/call answer,
  Wi-Fi import, A-GPS injection, vendor AAR DFU, touch-only OEM commands).
- **Files to touch:** `ios/Runner/Info.plist` (`NSBluetoothAlwaysUsageDescription`,
  `NSLocationWhenInUseUsageDescription`, `NSHealthShareUsageDescription`,
  `NSHealthUpdateUsageDescription`, URL scheme), `ios/Runner/AppDelegate.swift`,
  new `ios/Runner/HealthKitBridge.swift`, new `ios/Runner/StravaAuth.swift`,
  new `lib/platform_capabilities.dart`, `lib/push.dart` (`isSupported` already false
  on iOS — render the disabled state), `lib/features.dart` (replace all stubs),
  `lib/main.dart`, `pubspec.yaml`.
- **Recovered protocol facts:** the BLE/protocol layer is transport-neutral and
  already portable — NUS/SPP UUIDs, 16-byte CRC8 frame, `bcFrame`, all parsers
  (`PORT_OPENH59.md` §"what is implemented"); platform gap list is enumerated in
  `FEATURE_PARITY.md` §5.3 and §5.2 table; capability-gating + "never fake data"
  rules in §8.1. iOS substitutes: HealthKit ↔ Health Connect,
  `ASWebAuthenticationSession` ↔ Strava custom scheme, `UNUserNotificationCenter`
  delegate for **our own** notifications only.
- **Dependencies / credentials:** Apple Developer account, HealthKit entitlement,
  App Store privacy/nutrition labels, iOS Strava client ID + redirect, review notes
  explaining disabled rows; no access to Android AAR features.
- **Risk:** **High** — scope, App Store review, Android-only features cannot be
  matched. Mitigation: freeze feature semantics at M9; define "parity where the OS
  permits, honest disclosure elsewhere" as the acceptance bar, not feature count.
- **Effort:** 16–26 person-days.

---

## 4. M11 — Quality hardening (consumes `CRITIQUE_*.md` when they appear)

**Status:** armed, waiting. No `docs/CRITIQUE_*.md` exists at time of writing
(glob verified). Do not fabricate findings. The moment one appears:

1. **Ingest** — read every `docs/CRITIQUE_*.md` in one pass; tag each finding
   correctness / privacy / medical / UX / architecture / test-coverage; assign an
   owner and a severity P0–P3. Publish a triage table in this document.
2. **Fix or waive, never ignore** — P0/P1 fixed in the same sprint; P2 scheduled;
   P3 waived only with a written rationale + named owner + review date. No silent
   closure, no "won't fix" without a reason.
3. **Regression lock** — every fixed finding gets a test (unit, golden-frame, or
   widget) so it cannot return. Re-run `flutter analyze`, `flutter test`,
   `flutter build apk --debug` and the iOS build.
4. **Re-verify on hardware** — walk M0–M10 exit criteria again in light/dark, both
   themes, 44 pt targets, no clipped content behind the tab bar, 60 fps charts.
5. **Re-sync the truth docs** — update `FEATURE_COVERAGE.md`, `DEVICE_FEATURES.md`
   confidence tags, `DATA_FEATURES.md` and this roadmap's exit-criteria status.
6. **Exit criteria:** zero open P0/P1 critic findings; every waived finding has a
   written rationale and owner; whole-tree `flutter analyze` clean; full test suite
   green; both platform builds succeed; hardware walkthrough signed off; coverage
   doc matches observed behaviour. Re-open for each new `CRITIQUE_*.md`.

---

## 5. Definition of done — the whole product (one page)

**Product is done when all of the following are true and demonstrable on the real
Galaxy S25 with the band worn, plus the iOS reference device:**

1. **Parity matrix closed** — every F-ID in `FEATURE_PARITY.md` P0–P3 is either
   shipped and walking, or has a written, user-visible platform/permission reason
   for being disabled. No silent omissions; `FEATURE_COVERAGE.md` matches reality.
2. **No invented data** — absent metrics show `—`; manual/app/derived values carry a
   source label; every Detail page shows source, last-sync time and record count.
3. **Capability gating** — every `action_*` flag gates its feature; unsupported rows
   explain why; nothing crashes on a missing flag.
4. **Sync robustness** — every bulk transfer resumes from a cursor after BT-off or
   app kill; disconnected screens show cached values with "Synced x min ago".
5. **Permission honesty** — each native permission has a rationale screen; denial
   disables only the affected feature; "Replay setup" re-requests; no permission is
   requested for a feature that isn't wired.
6. **Privacy** — notification/SMS/call text never leaves the device except as the
   opaque constant push payload to the band; no analytics/Cloud logging of text;
   opt-in gates for contacts, AI and cloud features are off by default.
7. **Medical honesty** — ECG/BP/glucose/body-battery screens show reference-only /
   not-a-medical-device copy; ECG risk is `estimated`/`unavailable`, never a diagnosis.
8. **Ten gap charters closed** — G1–G10 each meet its milestone exit criteria; the
   three §1 contradictions have recorded verdicts and golden vectors.
9. **Native seams replaced** — OTA, watchface, Health Connect, Strava, GPS and call
   control use real implementations; no `Stub*`/`MissingPluginException` path remains
   on a supported platform.
10. **Quality hardening green** — all `CRITIQUE_*.md` findings triaged; zero open
    P0/P1; waivers documented; regression tests in place (M11 exit criteria met).
11. **Engineering gates** — whole-tree `flutter analyze` clean; full `flutter test`
    green; Android and iOS release builds succeed; no secrets in the binary.
12. **UX gates** — all six surfaces (Today, Insights, Track, Band, Settings, Detail)
    walked light + dark, 44 pt targets, 60 fps charts, no clipped content, M0–M10
    exit criteria signed off by the product owner.
