# Realness patch — what changed + what is still honestly not real

Historical realness patches are retained below. **Current reconciliation +
clean doc map:** see bottom + [`docs/README.md`](README.md).

This documents tested "everything absolutely real" passes. It separates what
was verified on the real phone/band from what is still unverified. Current
verification is in [`TEST_PLAN.md`](TEST_PLAN.md); no test count or green
claim is carried forward without re-running.

## 10 Dec 2026 — UI accent + duplicate-hero fix (APK rebuilt; on-air pending)

- **Duplicate-hero crash fixed:** all five tabs live in one route subtree
  (`IndexedStack`), so five `CupertinoSliverNavigationBar`s shared the default
  nav-bar Hero tag and any push threw "multiple heroes that share the same
  tag". `IosPage` now sets `transitionBetweenRoutes: false`, which removes the
  nav-bar Hero entirely. Seen live in device logs on 09 Dec; fix verified by
  analyze/tests, **not yet re-run on air**.
- **UI accent:** forced-light canvas kept, but the accent is now iOS blue
  (tab selection, switches/sliders, `IosButton`, theme `primaryColor`, nav
  back buttons, dialog defaults) and settings/list rows render coloured icon
  tiles. HR alert sliders are red, step goal blue. The old "colour reserved
  for data only" footnote was removed; bare glyph colour still marks data.
- **On-device evidence (09 Dec, debug APK on SM S931B):** GATT connected
  (MTU 247), services discovered, notifications enabled, real frames decoded
  (sleep nights=4, naps=1, device name). This is connect+decode evidence, not
  control verification.
- Re-verified on Flutter 3.35.7 after these edits: `flutter analyze --no-pub`
  → **No issues found!**; `flutter test --no-pub` → **all 207 tests passed**.
  `flutter build apk --debug` → **Built `build/app/outputs/flutter-apk/app-debug.apk`**
  (Gradle 8.12 template; the sandbox needed a javaagent workaround for a broken
  `NetworkInterface.getAll` in the VM — sandbox-only, not app code).

## 09 Dec 2026 — audit fixes (Flutter verification; native build check pending)

This pass changed source. **Flutter 3.35.7** (matching `.metadata`, channel
stable), `flutter analyze --no-pub` and `flutter test --no-pub` were re-run
after the edits: **No issues found!** / **all 207 tests passed**. An Android
debug APK build was started against the checked-in Gradle template; see the
build result. **No on-wrist/on-air verification was done.** The temporary SDK
used for checks lives outside the repo.

Fixed in this pass:

- **Release honesty/config:** BLE connect uses `License.commercial` (override
  with `--dart-define=FBP_NONPROFIT=true` only if true); release signing reads
  `android/key.properties` when present (debug fallback only for local runs);
  app label is `H59 Band`.
- **Backup/privacy:** `allowBackup=false` plus legacy/API-31 extraction rules
  exclude SharedPreferences and files, so cached health data and the Gemini key
  no longer go to cloud backup or device transfer. **At-rest encryption is
  implemented in code:** `SecureStorePlugin` uses Android Keystore AES-256/GCM;
  only ciphertext is kept in a private `h59_secure` preference. Legacy plaintext
  `apiKey` entries are migrated and removed; `_settings` no longer contains the
  key when secure storage is active. Other platforms retain legacy storage.
  **Native compilation, migration, key-invalidation and real-device Keystore
  behavior are not verified.** Non-Android fallback remains unencrypted.
- **Runtime permissions:** `requestPhonePermissions` native method + buttons on
  the ONE Permissions & Alerts screen (and the same inline actions in
  onboarding) request `READ_PHONE_STATE`, `RECEIVE_SMS`, `SEND_SMS` and
  (API 26+) `ANSWER_PHONE_CALLS`. The old copy claiming Android asks "at the
  moment it is needed" was false and is gone. Notification-listener access
  remains a system-Settings grant, visibly separate from runtime permissions.
- **Saved intent vs confirmed state:** battery saver and firmware gesture are
  now persisted and re-sent on each fresh link. The band never acknowledges
  these opcodes, so the UI says "saved intent, no band read-back" and never
  presents them as confirmed hardware state. Find-phone is a running test, not
  a preference, and stays transient; the sit-interval draft is transient over
  the persisted value.
- **Sync truth:** `lastSyncAt` moves only when the transport reports that real
  history arrived (`lastSyncHadData`); an empty sync says so and does not claim
  success. The Sync buttons require a live connection; a tap while
  disconnected says to connect rather than claiming sync.
- **Transport:** failed connects disconnect and clear GATT/service state;
  scan waits only while scanning (16 s cap); `_historyFrames` keeps history
  opcodes only (live HR/0x73/battery no longer accumulate); sync pauses the
  local HR timer without disabling band HR logging, and restarts it only on a
  live link; sport-plus detail truncation is reported.
- **Data loss:** partial day/sleep syncs merge by date/night instead of
  replacing the cache; malformed `readDayHr`/`readIntList` values are skipped,
  never zero-filled.
- **Settings consistency:** Device-control HR alerts use the persisted
  `hrLow`/`hrHigh` and share one protocol builder with the store; reminder
  frames use the same builders (no duplicated literals).
- **Export:** JSON schema is now **v2** and carries HR samples, SpO₂ series,
  stress/HRV series and slots, BP, per-day HR, workouts and naps; CSV gains
  spo2/stress/hrv/bp/workout/nap rows. The importer still accepts v1 and
  refuses unknown versions.
- **UX/honesty:** onboarding no longer shows a fake "Scanning…" spinner;
  destructive dialogs are only red for destructive actions; AI per-tap consent
  restores the previous config instead of clobbering the persisted opt-in;
  Gemini responses that are non-JSON, unparseable, or missing the required
  fields are rejected instead of being shown as a health report;
  wipe disconnects the band and clears the in-memory API key; Settings reads a
  single app-version constant.

Still unverified / not done: no on-air retest of any of the above; API-key
at-rest encryption; a real release keystore; Play/privacy declarations; the
account-deletion + policy questionnaire items already listed in
`docs/HANDOVER.md`.

## 08 Dec 2026 — tap bursts verified on air; firmware press-rate limit measured

Controlled on-air session (band `H59_BA06`, phone `RZGL325K28P`, app debug build
with raw cmd-0x02 logging). Every press reached the phone as its own
`[BLE] 0x02 raw [2, 1, 0, …] action=1` frame:

| presses | measured gaps | burst the phone ran | action |
| --- | --- | --- | --- |
| 1 | – | `burst=single` | torch on (device log `torch=true`) |
| 2 | 1331 ms | `burst=double` | torch off |
| 3 | 778, 839 ms | `burst=triple` | torch off |
| 5 | 761, 1602, 2220, 1757 ms | five singles | torch toggled each |

Each burst fired **exactly one** action — a double tap no longer runs the
single mapping and no burst fired twice (`H59ActionButton: torch=…` once per
burst).

**Honest limit — the firmware drops fast presses.** During the same session
three intentional fast double taps plus a deliberate double produced **zero**
cmd 0x02 frames, while heartbeat frames kept arriving on the same connection
(link alive). Across every capture, the fastest press-to-press gap that ever
arrived was 662 ms. So the button firmware reports nothing for presses faster
than roughly 0.6 s: a fast double tap reaches the phone as a single press or not
at all, and **no phone-side window can recover it**. This is reported in the UI;
double/triple work when pressed deliberately, about 1 s apart.

Consequence: the persisted tap window default is now **1.5 s** (measured
presses arrived 0.66–1.33 s apart); a shorter window split real double taps, a
2.0 s window merged three ordinary presses into a triple and made every single
tap wait two seconds.

Still unverified after this session: launching the phone camera app from a band
tap, `openApp` other than the observed `com.openai.chatgpt`/`com.instagram.android`
launches, and the `quickCall` dialer intent (observed earlier on 07 Dec only as
the ACTION_DIAL path). Long press and motion gestures: still no distinct frame.

## 07 Dec 2026 — action button, tap window, phone camera app

The band button is now a configurable action button. The H59 sends exactly one
frame per physical press (60 s on-air capture: 11 frames, all cmd 0x02 action 1),
so the phone counts presses itself and runs a user-mapped action per burst.

- **Mappings**: single/double/triple tap → band default, nothing, camera app,
  manual heart rate, flashlight, play/pause, launch an installed app, or call a
  saved number. Stored in settings and editable in Device control → Action
  button. Single tap defaults to the band's own gesture (the verified camera
  flow); multi-tap defaults to nothing; the emergency call is never a default.
- **Tap window**: the burst boundary is configurable 0.4–2.0 s (default 1.5 s
  since 08 Dec, see the section above) and persisted. Presses are counted per
  cmd-0x02 action-1 frame — on-air gaps of 662–1331 ms each produced a separate
  frame — while the 0x73 type-40 "touch" frame is only a mirror of the same
  press on the bulk channel, used for the gesture label and never for the count,
  so rapid taps are not merged and not doubled. **Honest limit:** presses faster
  than about 0.6 s produced no frame at all in the 08 Dec capture, so the
  firmware drops them and no phone-side window can split them again. The phone
  logs every press (`[TAP] press=N gap=…ms`), names the recognised burst in a
  toast, and shows the last burst, press count, largest gap and action in Device
  control. A single tap fires only after the window closes; that delay is
  unavoidable without a count from the firmware.
- **Camera**: the in-app camera page, its `CameraCaptureActivity`, the
  `com.h59.h59/camera` channel and the CAMERA permission were **removed**. The
  camera action now launches the phone's own camera app (still-image intent,
  fallback camera category). The app no longer writes cmd 0x02 actions 4/6 and
  ignores band actions 2/3: the system camera owns preview and shutter, so
  remote shutter from the band is **not supported**.
- **Manual heart rate** (gesture appType 8) and **find phone** (type 62) are
  unchanged.
- **Still not supported**: long press and IMU/motion gestures. The capture
  showed no distinct long-press frame and no motion frames, so none are offered.

Tests: `test/band_taps_test.dart` (burst counting, dedupe, window, gaps) and
`test/band_actions_test.dart` (mapping dispatch, camera-app launch, quick call).

Verified on air earlier on 07 Dec (evidence
`docs/evidence/h59_onair_2026-12-07_band_actions.md`): the **now-removed**
in-app camera page opened and wrote a real 4080×3060 JPEG to `Pictures/H59`, and
find-phone played a real audio track and released it. A single band press was
later observed driving the mapped flashlight action
(`[TAP] burst=single … action=flashlight`, `H59ActionButton: torch=true`).
The phone-camera-app launch itself is built and unit-tested but **not yet
verified on air**; band-initiated type 40 gestures and type 62 find-phone remain
unobserved.## 07 Dec 2026 — slop audit removals (supersedes later claims)

The H59 is a screenless band, so watch-only and generic-phone features were
removed rather than kept as dead UI. Sections below that describe them are
historical. Removed, each phase green (analyze / tests / APK build):

- **Watch/display stack**: brightness, 24-hour clock, music control, weather +
  contacts sync, watchface manager and OTA/DFU manager (Dart and native
  `DfuPlugin`/`WatchfacePlugin`).
- **ECG** (`lib/ecg.dart`, Vitals entry), **phone-GPS run tracking**
  (`lib/gps_tracking.dart`, `GpsForegroundService`), **Health Connect export**
  (Dart API + native plugin + dependency), **band file transfer**
  (bc 49/50/51, LZO, SAF `FilePickPlugin`).
- **Duplicate `DeviceSettingsScreen`**: the second "Device" page with local-only
  toggles; `DeviceControlScreen` sends the real frames.
- **Vendor AAR and haptic bridge**: the push category byte is now written by
  `BandPushBridge` over our own BLE link (`DeviceControl.notifyCategory`,
  cmd 0x72, category byte only). The vendor SDK init, `H59Application`, the
  `qring_sdk_1.0.0.60.aar` dependency and the AAR file itself are gone.
- **Data management screen** merged into the single Data screen.

Still kept on purpose: Gemini AI (opt-in), mirrored vendor sport catalog
(`kSportTypes` + `kUniqueSportIds`, `kSportTypeCount` computed; raw vendor has
176 ids, shipped picker de-duplicates display names), alarms, call
answer/reject, sport-plus history, naps, push rules.

The Vitals selector now follows the band's capability bitmap
(`AppStore.supports`): metrics the band does not report are hidden and named,
and placeholder metrics with no decoder (temperature, body battery, UV,
glucose) were removed.

## Real (implemented + tested)

### HR graph timing / no fabrication
- Protocol already produced real `HrSample.time`; previously discarded. Now
  **per-point timestamped `Vitals.hrSamples` (`TimedReading`)** populated from
  real `HrSample`, live `DateTime.now()`, persisted + restored; **no invented
  spacing**; `parseHrHistory(includeGaps)` + no-compaction; `hrHistory`
  retained for back-compat.
- **Live vs history split**: `Vitals.liveHr` (real cmd-105, `DateTime.now()`)
  separate from `hrSamples` history + `hrHistory`; combined only for real
  aggregation; not merged destructively; `hrHistory` retained for back-compat.
- `AiSummaryBuilder.samplesFromVitals` uses **real `hrSamples`+`liveHr` timestamps**
  when present; the "consecutive 5-min ending at lastSyncAt" reconstruction is
  **fallback only** when no timestamped samples exist (older cache), clearly
  not a claim of measurement time.
- `BarChart` `times` + `showValueTime` renders **per-bar value + real time**;
  optional `fixedMin/fixedMax` gives **absolute** bar-height scaling (HR uses
  0..220 bpm) so flat series aren't shrunk; no invented time labels.
  `DetailScreen` HR uses `hrSamples`. (Default per-slice min/max scaling kept
  for other charts.)

### Heart-rate truth pass (real capture 5 Dec 2026)

The HR path was re-audited against a real cmd 21/105 capture on `H59_BA06`
(`SM S931B`, `RZGL325K28P`). Three real bugs, all fixed:

- **A cmd 21 frame was decoded as a LIVE heart rate.** The cmd 21 UTC-anchor
  frame has `p[1] == 1` (`OpenH59Rt.heartRate`) and `p[2] == 0` (low byte of
  the echoed day-start stamp `1796428800` → bytes `[0, 84, 19, 107]`), so
  `parseRealtimeSample` accepted it and showed the timestamp's second byte as
  **84 bpm**. It was even invisible in the logs (accepted frames are not
  logged). Now only cmd 105 frames can produce a live sample (guards in
  `protocol.dart` + `ble.dart`); the anchor is decoded as the day's first nine
  history samples (`[21, 1, 0, 84, 19, 107, 112, 106, 93, 67, 77, 84, 77, 82,
  100, 6]` → 112, 106, 93, 67, 77, 84, 77, 82, 100 bpm at 00:00–00:40).
- **The history time axis was hardcoded to 5 minutes.** The band reports the
  interval it used in the history header (`p[3]`; real capture: `5`). The
  parser now uses the reported interval for the slot spacing and caps the day
  at `1440 / interval` slots, so the reading-frequency control and the graph
  agree instead of contradicting each other.
- **History samples were placed by arrival order.** A dropped frame shifted
  every later sample (the anchor frame was missing from the first capture, so
  the whole day was 9 slots early). Slots are now addressed by frame index
  (`9 + (idx-2)*13`), so gaps no longer move the rest of the day.

Consequences for the app:

- `Vitals.hrTimeline` is the ONE canonical series (real timestamped history +
  real live samples, chronological, `value > 0`). Today, Insights, the Vitals
  screen and the detail screen all use it; no screen keeps a private,
  differently-shaped HR list.
- Live cmd 105 samples are no longer appended to `Vitals.hrHistory` (that list
  is the band's logged history; mixing live samples into it made "latest
  recorded" and the graph disagree with the band).
- **Live HR on this firmware comes from the RRI field, not byte3.** On-wrist
  captures (6 Dec 2026, band worn) show cmd 105 frames with `byte3 == 0` while
  bytes 6–7 stream a valid measured beat interval (vendor fn 9829 validity
  `200 < rri < 3000` ms). `parseRealtimeSample` now returns byte3 when it is
  in 30..220 (vendor fn 9828), else `60000 / rri` when the RRI is valid, else
  null ("searching" — nothing invented). Hardware-verified: 3831 of 4368
  frames locked, Today card showed `97 bpm · live`, and a real high-HR alert
  fired (`127 bpm`, limit 120). Golden bytes unchanged; only the decode gained
  the vendor's own RRI fallback.
- **Band alarms persist on the phone now** (`h59.settings` `alarms` list via
  `AppPersistence.saveAlarms/loadAlarms`, restored in `AlarmsScreen`). They
  were in-memory only before 06 Dec — a restart silently lost them. The band
  remains the source of truth once written; read-back of the band's slots is
  still not implemented and is never faked. Hardware-verified write/clear
  frames + band ACK: see `HARDWARE_GATE.md` row 33.
- **Band-side sport sessions (cmd 0x77) are wired.** Frame layout recovered
  from the QWatch decompile (`SportRunningActivity` → `V6.a(sub, sportType)`,
  MMI key 0x77; sub 1/2/3/4 = start/pause/resume/stop; type ids from the
  vendor sport-type catalog, already mirrored as `kSportTypes`). SportScreen
  sends start when a session starts *while connected* and stop on stop, and
  labels the state "Sent · ACK not decoded yet" — the band's ACK/response to
  0x77 has still NOT been observed on air (no sport session was started on the
  phone during the 6 Dec window). Golden frames pinned in
  `test/sport_session_test.dart`; `sport_plus_detail` history sync is
  implemented AND channel-verified on air (see below).
- **Sport-plus workout history (`sport_plus_detail`) is implemented end-to-end
  in code**: protocol recovered from the bundled vendor AAR
  (`qring_sdk_1.0.0.60.aar` → `SportPlusHandle`), requests bc `0x41`/`0x43`,
  responses bc `0x42`/`0x44`/`0x45`, parsed in `lib/protocol.dart`, pulled by
  `BleBandSource.syncSportPlus()` during every sync, shown under "Workouts on
  your band" on the Sport screen and persisted. Tests pin the vendor byte
  layout (`test/sport_plus_test.dart`, 9 tests). **ON-AIR VERIFIED 6 Dec 2026
  ~19:26 IST**: a live sync sent `BC 41 04 00 …` (bc 0x41, le32(0)) and the
  H59 answered `BC type=0x42 bytes=1` → `sport-plus sessions=0` (logcat). The
  sport-plus channel works on the H59; the band simply stores 0 workouts, so
  the Sport screen honestly shows the empty state. The 0x44/0x45 detail path
  would be proven on air by recording a workout (cmd 0x77) and re-syncing.
- **Naps (lunch-sleep, bc 0x3E) are decoded, shown, and ON-AIR VERIFIED**: the
  band sends bc-0x3E frames with the normal sleep response; logcat 6 Dec
  19:18:06 / 19:25:42 / 19:26:41 IST shows `BC type=0x3e bytes=11` →
  `naps=1` on every sync. `parseSleepLunchBody` mirrors the vendor AAR's
  `LargeDataHandler.parseDaySleepLunch`, rows render on Track → Sleep,
  persisted. Nap stage-type bytes are kept raw (map not decoded). 5 tests in
  `test/nap_protocol_test.dart`.
- **Band-button call answer/reject is implemented** (7 Dec): cmd 0x11
  `PhoneNotifyRsp` (action 1 = reject; Mmi 3/4/5 = answer/reject/end) and 0x73
  type 6 → `BandReading.callAction` → native `CallControlPlugin`
  (TelecomManager, `ANSWER_PHONE_CALLS` in manifest; Device → Calls row opens
  app settings to grant). 7 tests in `test/call_control_test.dart`. A real
  button press on air is NOT yet captured.
- **File transfer to the band (music/ebook) is implemented** (7 Dec): bc 49
  init / bc 50 LZO1X-1 pockets (≤1024 B, 240-byte BLE chunks) / bc 51 end,
  recovered from the AAR's `FileHandle`; pure-Dart LZO pinned to the AAR's own
  `MiniLZO` vectors; SAF picker (`FilePickPlugin.kt`); Device → Files section;
  honest "sent, install not confirmed" wording. 19 tests in
  `test/file_transfer_test.dart`. **On-air acceptance on the H59 UNVERIFIED**.
- **Band alerts rules screen exists and is on-device verified**
  (Settings → Alerts & permissions, `PermissionsAlertsScreen` in
  `lib/features.dart`, gateway seam `PushRulesGateway`/`NativePushGateway` in
  `lib/push.dart`): master
  switch (native start/stop), notification-access row with honest
  Granted/Needed state, and 15 per-category switches read from and written to
  native `CategoryPrefs` via a new `getCategories` channel method
  (`NotificationPushPlugin.kt`). Verified on the phone 6 Dec 13:53 IST:
  defaults rendered from native prefs, toggling Twitter persisted
  `cat_7=true` in `h59_push_prefs.xml` (read back via `run-as`). Privacy
  stance kept: only the category type byte reaches the band — notification
  text/titles/senders/package names never leave the phone; the vendor's
  text-push (0x72 `PushMsgUintReq`) is deliberately not wired.
  Tests: `test/push_rules_test.dart` (5).
- **Data screen redesigned for readability** (`lib/features.dart`
  `DataScreen`, tested in `test/data_screen_test.dart`): a hero card at the top
  shows band name, live connection dot/state, "Last synced …" and sync itself
  remains on Today / Band (no duplicate Data Sync); the auto-sync toggle and interval pills
  (Off/15 min/1 hour/4 hours) sit in one section; retention got its own section
  with pills and lost the redundant "Selected:" line; the misleading
  "Incremental cursor — / Pending changes —" rows are gone and their honesty
  ("per-metric cursors not tracked yet, nothing is queued for upload") moved
  into the footnote. On-device screenshot of the new layout pending — phone
  dropped off adb (CM_PROB_PHANTOM) right after the build.
- **DEVICE_NOTIFY (cmd 0x73) is decoded and partially wired.** The band pushes
  unsolicited events on 0x73; the full type map was recovered from QWatch Pro
  (`da/l.java`, `e9/c.java` — see `RE_H59_PROTOCOL.md` §3 and
  `DECOMPILE_QWATCH_APP.md` §6b). `parseDeviceNotify` (`lib/protocol.dart`)
  decodes it; `ble.dart` routes battery (12), live HR report (55) and SpO₂
  report (64) into `BandReading`s, and logs band-side HR alerts (49/58) and
  reminder events (50/51). 0x73 never touches the cmd-105-only live-HR lock.
  Types 43/44 (hourly burst) remain unverified — kept raw, never guessed.
  Band-side alerts/reminders (49/58/50/51) are surfaced in the UI as a toast +
  a "Last band event" row on the Band tab (`AppStore.lastBandEvent`); quiet
  hours suppress the toast but still record the event. Tests:
  `test/device_notify_test.dart` (real captured frames + vendor layout +
  store-level toast/quiet-hours behaviour).
- **"Delete all data on this phone" exists and is honest about scope**
  (Settings → Privacy, `lib/screens.dart` + `AppStore.wipeAllData`): a confirm
  dialog states that everything on the *phone* is wiped (health cache,
  settings, AI key + consent, saved alarms, band binding) and that the
  *band* keeps its own data and alarms (clearing those needs a live link).
  `persistence.clearAll()` removes the settings/health/version/AI-reports
  keys (and the legacy `manualLog` blob); the store resets in-memory state to
  defaults, nulls the transport's preferred id (no auto-reconnect after a
  wipe), and fires `onAiConsentRevoked` so cached AI reports are cleared.
  Tested in `test/wipe_all_data_test.dart` (incl. Cancel wipes nothing).
- **Auto-reconnect with backoff** (`lib/ble.dart`): if the link to the bound
  band drops after a real session, the app retries automatically with
  exponential backoff (5 s → 10 s → 20 s → 40 s → 60 s cap, `ReconnectBackoff`)
  and toasts "Band disconnected — retrying in N s". Manual Disconnect/Unbind
  disables it. Policy unit-tested (`test/reconnect_backoff_test.dart`); the
  on-air retry loop itself is NOT yet hardware-watched.
- **Sync on app resume** (`lib/main.dart`, `WidgetsBindingObserver`): returning
  to the foreground pulls a fresh sync only when connected AND auto-sync is on
  (manual mode is respected). Pausing deliberately keeps live HR streaming so
  background HR alerts keep firing; the band logs history on its own
  regardless. Tested in `test/lifecycle_resume_test.dart`.
- **Live HR is smoothed, not raw.** A single RRI is one beat interval and
  jitters (a 470 ms beat reads as 127 bpm). `LiveHrSmoother`
  (`lib/protocol.dart`) publishes byte3 when valid, else `60000 / median` of
  the last 8 valid RRIs (min 3 beats before publishing) — every value in the
  window is a real band measurement; the median just rejects one bad beat.
  Verified on device 6 Dec: stable `69 bpm · live` where instantaneous values
  swung 73–77. Tests: `LiveHrSmoother` group in `test/hr_truth_test.dart`.
- Insights ranges are explicit and real: `3h / 12h / 24h` for heart rate (a
  real time window over the real timestamps), `7d / 30d / 90d` for steps,
  `7n / 30n / 90n` for sleep nights, `6h / 12h / 24h` for SpO₂. The old
  `D / W / M` control meant "40 / 7 / 30 records" whatever the metric.
- `lastSyncAt` now follows the DATA the band sent: the connect-time history
  pull refreshes it, so fresh data is no longer labelled "7 h ago".
- The band's own read-back of its logging interval is shown in Device
  settings ("Band reports", from the cmd 21 header) next to the control that
  writes it (cmd 22).

### Real HR scan interval
- `AppStore.hrIntervalMin` + `setHrIntervalMin`, **MINUTES 1–60 (presets 5/10/15/30/60, default 10)**, persisted
  (`hrIntervalMin`), applied, sends verified **cmd 0x16/22 `[2,1,N]`**;
  **no hardcoded-5 override** on live-HR start; no silent local-only control;
  `DeviceSettingsScreen` real. (GATT acceptance ≠ on-wrist; verified key +
  payload, **on-wrist effect unverified**.)

### Track page: manual logging removed (06 Dec 2026)

The manual-log flow ("Add data" dialogs for workout/sleep/water/mindfulness,
"Recent entries", the "Add nap" button, the Sport stopwatch's
"saved to Track") is **deleted**, not hidden: `lib/logging.dart` and
`test/logging_test.dart` are gone, `main.dart` no longer loads the legacy
`manualLog` blob (still wiped by `clearAll`), and `persistence.dart` no
longer exposes it. The Track tab is now a read-only, band-derived page:
"Today · from your band" (steps / distance / calories / active minutes from
the band's day records), "Heart rate" (latest live-or-recorded from the
canonical `hrTimeline`, today's real min–max range with the real sample
count, resting HR), "Sleep" (last band session with stage summary, links to
the stage detail), plus canonical shortcuts; artificial Explore was removed.
Empty states are
honest ("No band data yet — connect and sync from the Band tab"), and a
footnote states there is no manual logging. Regressions:
`test/track_screen_test.dart` (3 widget tests). Verified: analyze clean,
142/142 tests, debug APK builds, and on-device (6 Dec, H59_BA06) the Track
tab shows exactly the band's steps/distance/calories/active minutes, HR
latest + today's real 57–102 bpm range over 21 samples, and the 4h 11m sleep
session — no manual-entry UI anywhere (on-air session 4, 6 Dec 2026).

### Home-page sleep graph (06 Dec 2026, hardware-verified)

The Today Highlights section used to switch its header to "Last night" while
still drawing the 7-day **steps** chart underneath. Now, when the band
reported a sleep session, Highlights renders the real **stage bar** (shared
`SleepStageBar` / `SleepStageBarsPainter` in `lib/ui.dart`, also used by the
sleep detail screen) with start/end clock labels; without sleep it keeps the
steps week chart. Verified on device: `uiautomator dump` shows "Last night" +
stage axis `14:05`–`18:16` + "Sleep stages through the night".
Regressions: `test/today_screen_test.dart` (2 widget tests).

### Real past-day HR
- `BleBandSource.requestHrDay(day)` cmd-21 `day`, separate capture; `Vitals
  .dayHr` per-day local-midnight key; `AppStore.requestHrDay`; persisted;
  `h59BandTimestampForDay`; nothing fabricated. (Per-point time inside a past
  day is reconstructible from real base + 5-min spacing; no invented samples.)

### SpO₂ / stress / HRV realness
- `parseSpo2History(includeGaps)` + real `hour`; **hourly MIN + MAX**
  (`spo2MinSeries` parallel `spo2Series`); `spo2HourKeys`; existing
  `spo2Series` contract preserved. `spo2` = max of measured maxima (honest).
- `parseSlotHistory(includeGaps)` + real `slot` keys; `stressSlots`, `hrvSlots`
  (cmd 55/57); persisted; no-compaction. **No-compaction + real timestamps
  applied app-wide**: app `_decodePublishedHistory` `includeGaps`; SpO₂
  `spo2SeriesWithGaps`/`spo2MinSeriesWithGaps` + `spo2HourKeys` (nonzero
  contract preserved; **stored + persisted + restored**; `samplesFromVitals`
  prefers no-compaction full-day arrays); `hrSamples` full slots + `hrBatch`
  nonzero back-compat + `liveHr` split; `hrHistory` retained back-compat;
  `samplesFromVitals` uses real slot keys + real base, reconstruction fallback
  only; `hrSamples` no-gap entries `value=0` honest.

### Sleep realness
- `SleepSession.awakeMinutes` (real stage-5; 0 not fabricated) + `asleepMinutes`.
- stage-5 **not dropped**; **stages survive persistence + export/import**;
  `HealthExporter` emits `stages` + `awakeMinutes`; `HealthImporter` reads;
  CSV adds awake; AI `samplesFromVitals` includes `awake`; **removed false
  "Awake-sleep minutes are not reported by this band"**; honest note.
- `Sleep score` **clearly-labeled DERIVED**, not band-reported (`sleepScore`,
  `sleepScoreIsDerived`); false "and score" / "not reported" copy corrected.
- `parseCmd13Sleep` best-effort **vendor cmd-13** port using
  `docs/RE_H59_PROTOCOL.md` map (1=deep 2=light 3=awake 4=REM; merge; cap
  600), **flagged**, does not override bc-0x27, honestly NOT hardware-verified;
  raw cmd-13 `SleepDayRaw` still also retained.
- `readSleepDetails` (recoverable-only): `BleBandSource.readSleepDetails` sends
  verified cmd-13 + `parseSleepHistory` + `parseCmd13Sleep` + `toSleepSession`,
  emits `BandReading.cmd13Sleep`, `Vitals.cmd13Sleep`, `AppStore.readSleepDetails`;
  SEPARATE + flagged + unverified; **no recovered `ReadSleepDetailsReq` invented**.
- **App-side sleep goal**: `AppStore.sleepGoalMinutes` + `setSleepGoalMinutes`
  (clamp 60..1440) + `AppPersistence.sleepGoalMinutes/saveSleepGoalMinutes`;
  **Settings `SliderRow` UI** (60..1440, honest "not band-synced");
  **local, NOT band-synced; no recovered `TargetSettingReq` for sleep**.
- **Nap**: current shipped Track shows band-recorded naps from verified bc-0x3E
  where supplied; no manual nap logging; absent data renders honest empty
  states; nothing is invented. Older manual-nap claims are historical.

### Device control no longer fake
- `DeviceSettingsScreen`: every wired control sends a real frame; `main` wires
  `onPowerCommand` (`reboot`, `closeBluetooth`, `powerOff` honest-throw) +
  `onFactoryReset`; no silent no-op; inferred payloads labeled;
  `powerOff` still honest `UnsupportedError` (no recovered opcode);
  removed false "mirrors phone format". (`DeviceControlScreen` already real.)

### reminders / quiet hours not theater
- `setReminders`, `setSedentaryReminder`, `setDrinkReminder`,
  `setSitIntervalMinutes` share persisted state; sedentary + drink + sit
  interval + master compose effective inferred band reminders (cmd 0x25/0x27,
  hardware-unverified); `quietHours` (shown as Quiet mode) suppresses app
  haptics, toasts + reminder sending only; it does not disable band-side
  schedules or incoming events; honest labels; no invented scheduling or
  notification plugin. Fresh links reapply reminders + saved alarms + battery
  saver + firmware gesture; stale alarm slots are cleared; reconnect
  application is idempotent.
- **Device management destinations:** one oversized device-control page was
  split into real destinations (Reminders & alarms, Band controls, Power &
  diagnostics) on the Band tab; no reminder/command logic was duplicated, and
  the protocol builders stay in `device_features.dart`.

### Removed fake
- `AppStore.addDemoWorkout` removed; hardcoded `Text('Krish')` removed;
  broken `U+FFFD`/`0xB7` byte fixed; dead/stale claims corrected.

## Historical docs reconciliation

**Current truth = shipped code + this `REALNESS.md`.**

- [`PRODUCT.md`](PRODUCT.md) / [`USER_MANUAL.md`](USER_MANUAL.md) — shipped
  features / flows.
- [`ARCHITECTURE.md`](ARCHITECTURE.md) — current layers.
- [`UX_AUDIT.md`](UX_AUDIT.md) — UI audit + partial implementation status.
- [`DATA_FEATURES.md`](DATA_FEATURES.md),
  [`PERSISTENCE.md`](PERSISTENCE.md),
  [`API_REFERENCE.md`](API_REFERENCE.md),
  [`DEVICE_FEATURES.md`](DEVICE_FEATURES.md),
  [`TEST_PLAN.md`](TEST_PLAN.md) — subsystem references.
- `docs/RE_*.md` + [`PORT_OPENH59.md`](PORT_OPENH59.md) — protocol reverse
  engineering; code + verified status wins; reverse-engineering notes may
  include removed features or artifacts not shipped.

Old critiques, review rounds, roadmaps, feature-parity inventories, work logs,
implementation-ready plans, removed-feature docs and stale hardware drafts
were removed on 10 Dec 2026; Git history retains them. Pre-existing uncommitted
deletions elsewhere in `docs/` are not restored. `schemaVersion` stays additive
where applicable; no migration removes old data; unknown/newer schema on disk
must not crash; nothing destructive happens silently.

## Still honestly NOT real (irreducible here)

- **No connected band/Android device in this session** → verified code +
  unit/golden tests only, NOT fresh on-wrist verification. Previously verified
  on-air items are historical evidence; newly changed UX has no hardware test.
- **Inferred payloads + unverified:** live-HR lock, spot measures, HR interval,
  band alerts, sedentary / drink, touch, battery-saver, haptics, 24h SpO₂,
  push category buzz, reminders, sport-session effects, and other flagged
  commands remain labelled. `sendRaw`=GATT acceptance, `sent≠done`.
- **Band sends only what it sends:** no temperature / glucose / UV /
  body-battery / sleep-score / resting-HR invention. Firmware shown only when
  reported; resting HR only when reported; unknown renders `—`. Gaps mean no
  data. Sleep score is derived-not-band; sleep goal not band-synced.
- **No unrecovered opcodes invented:** no power-off; no guessed protocol; no
  band-nap protocol invention; no claims of band confirmation. AI opt-in
  aggregate-only; no live network test; no fabricated output.
