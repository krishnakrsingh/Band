# CRITIQUE_CODE.md — Senior engineer code review

Scope: all `lib/*.dart` (16 files) and all `android/app/src/main/kotlin/com/h59/h59/**/*.kt` (13 files).
No source was modified. This is a correctness review, not a style review.

## Bottom line

This is a **beautifully written dead app**. The UI, theme, protocol port, persistence and Kotlin
push bridge are genuinely good work. The *data path* is not: the BLE transport systematically
discards or corrupts every frame it receives, and the "transport abstraction" is a facade with a
wrongly-shaped `BandReading`. With `demoMode = false` hard-coded in `main.dart:39`, the app spends
16 seconds scanning, connects, and then shows stale demo/cache data forever while pretending to
be live.

**Overall score: 4 / 10.** Raise to 8 by implementing the `BandReading` → `Vitals` bridge and
fixing the two protocol dispatch bugs below; everything else is polish.

---

## P0 — Ship blockers (core feature is non-functional)

### P0-1. Every NUS frame is misparsed as a battery reply; live heart rate can never arrive
**Location:** `lib/protocol.dart:476-480` (`parseBattery`), `lib/ble.dart:267-281` (`_onFrame`)

`parseBattery()` checks only `p.length >= 3`. Every H59 frame is a 16-byte packet, so it
**always** returns a `BatteryStatus`. `_onFrame` calls it first and `return`s immediately.

Failure scenario: band sends realtime HR frame `69 01 00 4A ...`. `parseBatteryResponse` returns
`BatteryStatus(level: p[1] = 1, charging: p[2] != 0 = false)`. `_readings` gets
`BandReading(battery: 1)`, the `return` at `ble.dart:272` prevents `parseRealtimeResponse` from
ever running. The HR tile never updates, and `Vitals.battery` is stomped to `1%` on every beat.
Battery replies and HR replies are indistinguishable by the current parser.

**Exact fix:**
1. In `protocol.dart:477`, add the opcode guard: `if (p.length < 3 || p[0] != cmdBatteryH59) return null;`.
2. In `ble.dart:267`, dispatch on `f[0]` explicitly:
   `if (f[0] == cmdBatteryH59) { ... } else if (f[0] == cmdRealtimeH59) { ... } else { debugPrint(...) }`.
3. Add a regression test: feed a captured 16-byte HR frame to `BleBandSource._onFrame` and assert
   `reading.heartRate != null && reading.battery == null`.

### P0-2. `sync()` requests history but never parses it; SpO2 values are written into HR history
**Location:** `lib/ble.dart:245-255` (`sync`), `lib/ble.dart:283-296` (`_onBc`), `lib/store.dart:116-129` (`_onReading`)

`sync()` writes `requestHrHistory`, `requestSteps`, `requestSleepHistory`, `requestSpo2History`,
sleep-nights request, then waits 1200 ms and returns. The replies arrive as notifications, but:

- NUS replies (cmd 21 HR history, cmd 67 steps, cmd 13 sleep) hit the broken `_onFrame` above →
  discarded/misparsed as battery. `parseHrHistory`, `parseStepsHistory`, `parseSleepHistory` are
  **never called anywhere in the app** (only defined in `protocol.dart`).
- bc 0x2A SpO2 replies are parsed correctly in `_onBc` but then emitted as
  `BandReading(hrBatch: hours.map((h) => h.max).toList())` (`ble.dart:289-290`).
- `AppStore._onReading` line 127 does `_vitals.hrHistory = reading.hrBatch!` → **SpO2 percentages
  overwrite the heart-rate trace**. A SpO2 of 98 becomes a "98 bpm HR sample."
- bc 0x27 sleep nights are parsed into `nights` and then only `debugPrint`ed (`ble.dart:293-296`).
- `BandReading.steps` and `BandReading.firmware` exist (`ble.dart:35-36`) but `_onReading` never
  reads them.

Failure scenario: user taps Sync; toast says "Sync complete"; `lastSyncAt` and the cache are
updated with the *old* vitals; all charts remain demo data; HR history becomes SpO2 values.

**Exact fix:**
1. Rename `BandReading.hrBatch` → `spo2Values` (or add `spo2`) and add
   `List<StepSample>? stepsBatch`, `List<SleepDetail>? sleepNights`, `List<HrSample>? hrBatch`
   to `BandReading`.
2. In `_onFrame`, route cmd 21/67/13 frames to `parseHrHistoryResponse` / `parseStepsResponse` /
   `parseSleepHistoryResponse` (accumulate multi-packet sub-frames before parsing) and emit them
   as one `BandReading`.
3. In `_onBc`, emit SpO2 as `spo2Values` and sleep nights as `sleepNights`.
4. In `store._onReading`, write each field to its matching `Vitals` member:
   `spo2`, `days` (via `toDayRecords`), `sleep` (via `toSleepSession`), `hrHistory`.
5. Only set `lastSyncAt` / toast "Sync complete" after at least one real data batch has been
   applied; otherwise keep "No new data received" so the UI does not lie.

### P0-3. bc/SPP channel frames are written to the NUS characteristic
**Location:** `lib/ble.dart:17, 173-192, 207-212, 247-249`

`kSppWrite = 'de5bf72a-...'` is declared but **never used** (grep confirms a single occurrence).
Service discovery looks only for `_tx` (6e400002), `_rx` (6e400003), `_sppRx` (de5bf729).
`_send()` always writes to `_tx`. `sync()` sends `_protocol.bindBcChannel()` and
`requestSpo2History()` (bc frames) through `_send()` → the NUS RX characteristic.

Failure scenario: the bc login/init handshake never reaches the bc channel, so SpO2, sleep-nights,
contacts and watchface transfers can never work even after P0-2 is fixed.

**Exact fix:** discover `_sppWrite` by `c.uuid.str.toLowerCase().replaceAll('-','').endsWith(
kSppWrite.replaceAll('-',''))`; add `_sendBc(Uint8List bytes)` that writes to `_sppWrite`;
route every `bcFrame(...)` output through `_sendBc` in `sync()`, `ContactsSync` and
`WatchfaceManager` callbacks. Guard `_sendBc` with a clear error if `_sppWrite == null` rather
than silently succeeding.

---

## P1 — Serious correctness / feature-dead bugs

### P1-1. `Vitals.lastSleep` returns the *oldest* night
**Location:** `lib/models.dart:69` (`sleep.first`), `lib/models.dart:101-114` (`buildDemoVitals`)

`buildDemoVitals` appends nights oldest→newest (`i=0` is 6 days ago, `i=6` is today), so
`sleep.first` is six nights ago. TodayScreen (`screens.dart:155-201`), DetailScreen
(`screens.dart:1102-1108`), TrackScreen, AI summaries and SleepDetailScreen all label it
"last night". Real `parseSleepBlob` order is not guaranteed either.

**Fix:** `SleepSession? get lastSleep => sleep.isEmpty ? null :
sleep.reduce((a,b) => !a.start.isBefore(b.start) ? a : b);` (or `sleep.last` after sorting by
`start` on ingest). Add a test with 7 nights.

### P1-2. AI is completely unwired; consent and key are fabricated, full prompt is dead code
**Location:** `lib/screens.dart:294-309`, `lib/features.dart:2216-2233`, `lib/data_features.dart:424-444`, `lib/persistence.dart:203,216`, `lib/protocol.dart:1188`

- `InsightsScreen._openAiReport` calls `_ai.config.enable()` unconditionally — no consent gate,
  and `AiConfig()` reads only the `GEMINI_API_KEY` dart-define.
- `persistence.apiKey` / `saveApiKey` and `selectedDeviceId` exist but are **never read or written
  by any caller** (grep-confirmed). A runtime-entered key is impossible.
- The 300-line Italian `buildAiSummary` port in `protocol.dart` and `AiSummaryBuilder` in
  `data_features.dart` are **never called from any screen**. Instead a 7-line ad-hoc summary is
  sent, so none of the intended 6-month aggregation/percentile logic runs.
- `AiInsightsScreen` uses `GeminiHealthAiService()` with a fresh `AiConfig()`; the "Enable AI
  insights" toggle is local state and is not persisted.

**Fix:** inject one `AiConfig` from `AppPersistence` at app start (`apiKey = persistence.apiKey`,
`enabled` only after `persistence` opt-in flag is added); build the summary with
`AiSummaryBuilder(enabled: true).buildPrompt(vitals)`; route both screens through the same
`HealthAiService`; persist the opt-in; remove the bypass in `_openAiReport`.

### P1-3. Import and report history are functional dead ends from the host screen
**Location:** `lib/main.dart:137-146`, `lib/data_features.dart:729-747, 803-819, 631-633`

`_openFeature` constructs:
- `DataManagementScreen(vitals: widget.store.vitals, reportStore: _reportStore)` with no
  `onImported`, `onExport`, `onMessage`. `_import()` calls `widget.onImported?.call(vitals)` →
  no-op, so an imported file is parsed, validated, reported as "Imported 7 days…", then
  **thrown away**. Export similarly has no filesystem/share callback.
- `AiReportStore()` is created with the default `MemoryAiReportStorage`, so history is lost on
  restart; and **no screen ever calls `reportStore.save(...)`**, so "AI report history" is always
  empty.

**Fix:** wire `onImported: (v) => widget.store.replaceVitals(v)` (add that method to `AppStore`,
rebuild cached lists and `persistVitals()`), `onExport` to a share/save-files plugin, and
`SharedPreferencesAiReportStorage` from the already-initialised `AppPersistence`. Call
`reportStore.save(report)` whenever a `HealthReport` is produced.

### P1-4. `autoSync` is a pure UI toggle
**Location:** `lib/store.dart:91, 205`; `connect()`/`sync()` at `131-184`

`_autoSync` is loaded, saved and displayed but never consulted. "Sync when the band reconnects"
never happens. **Fix:** in `_onStatus`, when state transitions to `connected` and `_autoSync` is
true, call `sync()` (guard with a "already synced this session" flag to avoid loops).

### P1-5. Detail screens hard-code placeholders where the protocol already has the data
**Location:** `lib/features.dart:344-362` (Vitals), `596-623` (Sleep), `1105-1122` (Sport),
`lib/protocol.dart:412-444, 381-389, 721-782`

- `parseSleepBlob` produces `awake` segments and `SleepDetail.totals()` includes `awake`, but
  `Vitals`/`PersistedSleep` have no awake field and SleepDetailScreen shows "Awake: Not reported
  by this band" and "Efficiency: Requires awake time from the band" — both are now false.
- `StepSample` carries `calories` and `distanceMeters`; `toDayRecords` computes `distanceKm` and
  active minutes, but `activeMinutes` is never persisted into `Vitals`/screens consistently and
  SportScreen shows `kNoData` for distance/calories/steps.
- `SlotSample` (stress/HRV) and `parseCapabilities` temperature are never surfaced;
  VitalsDetailScreen returns `kNoData` for indices 2..8 by design.

These are honest placeholders today, but they will need real edits when real data lands. See the
transport assessment below. **Fix:** extend `Vitals` + `HealthSnapshot` with `awakeMinutes`,
`stress`, `hrv`, `temperature`, `calories`; populate them in `store._onReading`; remove the
hard-coded `kNoData` branches and the misleading footnotes.

### P1-6. `BleBandSource.connect()` returns after a fixed 16 s and fires `_connect` unawaited
**Location:** `lib/ble.dart:116-144`

On the first scan result the callback does `scanSub?.cancel(); _device = ...; _connect(device);`
without `await`; `connect()` then sleeps 16 s unconditionally. If the band is found at t=1 s and
connected at t=3 s, the UI still shows "Connecting" until t=16 s. If discovery fails, `_connect`
catches internally and the outer `connect()` still waits the full 16 s. Worse, `_device` is set in
the callback, so the fallback branch at 125-135 is effectively unreachable after any result.

**Fix:** capture the chosen device in a completer; `await _connect(device)` directly from the
callback path (or return a `Future` from a scan helper and await it), remove the hard-coded 16 s
delay, and keep only the 15 s scan timeout as the error path.

---

## P2 — Real but lower-impact

| # | Location | Failure scenario | Exact fix |
|---|----------|------------------|-----------|
| P2-1 | `lib/onboarding.dart:16` | `PageController` is created and never disposed; leaks a controller + page-scroll listener per onboarding replay ("Replay setup"). | Add `@override void dispose(){ _controller.dispose(); super.dispose(); }`. |
| P2-2 | `lib/features.dart:38-39` | `_minutesLabel(82)` renders `"1h 82m"` instead of `"1h 22m"`; appears in Sleep stages and AI report sleep times. | Use `minutes.remainder(60).toString().padLeft(2,'0')`. |
| P2-3 | `lib/protocol.dart:235-258` | `BcFrameDecoder.add` locks onto the first `0xBC` byte; if its length field is corrupt, it waits for up to 70 000 bytes and then clears the buffer, discarding valid frames that follow. No resynchronisation to a later magic byte. | When `len`/CRC looks implausible, search `_buf` for the **next** `bcMagic` (`indexOf(bcMagic, 1)`) and resume there instead of waiting. |
| P2-4 | `lib/main.dart:53-75` | `store.notifyListeners()` on every 5 s HR reading rebuilds the entire `CupertinoApp` (new theme, new `Navigator`), not just the affected screen. | Move `AnimatedBuilder` inside `home:` (or use a `ValueListenableBuilder` for `appearance`/`onboarded` only) so theme changes rebuild the app but data ticks rebuild only leaf widgets. |
| P2-5 | `lib/device_features.dart:885-889`, `1164-1208` | `OtaManager.dispose()` closes its broadcast controller, but `DeviceControlScreen.dispose()` only cancels `_otaSub` and never calls `_ota.dispose()`. A real injected manager leaks its controller across route pushes. | Call `_ota.dispose()` in `_DeviceControlScreenState.dispose()` (only when the manager was locally created, to avoid disposing an injected shared instance). |
| P2-6 | `lib/store.dart:169` | `persistVitals()` is called without `await` inside `sync()`; a subsequent `clearAll()`/hot restart can race the write. | `await persistVitals();` before clearing `_syncing`. |
| P2-7 | `push/CategoryPrefs.kt:11-19` + `lib/push.dart:194` | Defaults exclude TWITTER/SKYPE/LINE/LINKEDIN/INSTAGRAM/TIM/SNAPCHAT/PHONE_ACTION, and `PushApi.setCategoryEnabled` is never called from Dart (grep-confirmed), so these notifications never buzz even with access granted. | Add those types to `DEFAULT_ENABLED`, or expose a Settings UI that calls `setCategoryEnabled`. |
| P2-8 | `lib/push.dart:128-226` | `PushApi.status()`, `hasNotificationAccess()`, `sendQuickReply()` are implemented on both sides but never invoked by the UI; the Permissions screen is static text. | Either wire them into `OnboardingPermissionsScreen` / a new Notifications settings section, or delete the dead surface. |
| P2-9 | `lib/protocol.dart:463-474` | `parseCapabilities` is internally inconsistent: `temperature` uses `b[0]==1`, `sleep` uses `b[8]==1`, but spo2/bp/stress/hrv use bit masks at bytes 3/13. At least one interpretation is wrong; the result is unused so it has not been caught. | Re-derive against `band.py` `set_time` response and add a fixture test with a real captured response before using it to gate UI. |
| P2-10 | `lib/ble.dart:299-310` | `dispose()` closes `_status`/`_readings` while `_connSub`/notification callbacks may still fire during the un-awaited `_device?.disconnect()`; a late `_readings.add` throws `StateError: Cannot add after close`. | `await _device?.disconnect()` in an async teardown, cancel all subs first, then close controllers last; wrap `add` in `if (!_readings.isClosed)`. |
| P2-11 | `lib/store.dart:26,57` | `persistence.loadHealthData()` is called twice in the constructor and the cached `HealthSnapshot` is rebuilt field-by-field (risking drift when fields are added). | Call once and add a `HealthSnapshot.toVitals()` factory. |
| P2-12 | Kotlin `NotificationPushPlugin.kt:48-50` | `onDetachedFromEngine` nulls `appContext` but leaves the EventChannel sink attached; events emitted during engine teardown land in the 128-entry `PushEventBus` buffer and replay into the next engine with stale timestamps. | Call `PushEventBus.detach()` and clear both channel handlers in `onDetachedFromEngine`. |

### Kotlin channel audit
Dart `com.h59.h59/push` and `com.h59.h59/push_events` **match** `NotificationPushPlugin.METHOD_CHANNEL`
/ `EVENT_CHANNEL` exactly; `MainActivity` registers the plugin once with a `plugins.has` guard.
No mismatch there. The `h59/dfu`, `h59/dfu/progress` and `h59/watchface` channels in
`device_features.dart` have **no Kotlin implementation at all** (no plugin class, no registration);
they fail through `MissingPluginException` into the honest "not yet connected" stubs. That is safe
but means the whole OTA/watchface family cannot function.

---

## Is the transport abstraction actually clean?

**No — it is a clean-looking interface around an incomplete contract.**

What is good:
- `BandSource` (`ble.dart:47-56`) is a narrow, async, transport-agnostic seam with broadcast
  streams; `AppStore` only knows that interface and never imports `flutter_blue_plus`.
- `protocol.dart` is genuinely pure Dart and transport-agnostic — a strong, testable boundary.
- `BandReading` uses `null` for "no new value" (`ble.dart:27`), which is the right honesty policy.
- Kotlin keeps notification text out of the process — the privacy design is sound.

What is wrong:
1. **The contract is shaped for the demo, not the hardware.** `BandReading` carries
   `heartRate/rriMs/battery/charging/hrBatch/steps/firmware`; the UI needs daily step records,
   staged sleep, SpO2, stress, HRV, temperature, calories and capabilities. Fields are missing,
   and the one that exists (`hrBatch`) is semantically **wrong** (it holds SpO2 maxima).
2. **`sync()` is a fire-and-forget command burst with no response correlation.** There is no
   request/response ID, no frame accumulation, no completion signal. "Sync complete" is a timer,
   not a fact. A real abstraction must expose either a `Future<SyncResult>` from the source or a
   typed `BandReading` per decoded history batch.
3. **The source owns parsing, but parses almost nothing.** `protocol.dart` has complete parsers
   for HR history, steps, sleep and SpO2; `ble.dart` calls only `parseBattery` and
   `parseRealtimeSample`. The abstraction is therefore not "replaceable" — swapping in a mock
   source that emits `BandReading` still cannot populate half the UI.
4. **Lifecycle asymmetry.** `AppStore.dispose()` calls `_source?.dispose()`, but `startLiveHr` /
   `stopHr` are on `BandSource` and unused by the store; haptics/streaming are started implicitly
   inside `_connect`. There is no explicit "streaming" state the UI can reason about.
5. **Demo and real logic are fused in `AppStore`.** The fake ticker lives in the same class as
   real status handling; `demoMode` is a compile-time const in `main.dart`. This is why a stale
   demo `Vitals` object keeps the UI looking alive when the hardware path is broken.

### Will screens need changes when real data arrives?

**Some will, many won't.** Be precise about this:

- **No changes needed** (they read `store.vitals` generically and will light up once
  `store._onReading` is correct): `TodayScreen`, `InsightsScreen` charts, `BandScreen` (battery),
  `ActivityRingsScreen`, `DetailScreen` (HR/steps/sleep), `TrackScreen` "Recent entries".
- **Changes required:**
  - `VitalsDetailScreen` (`features.dart:344-362`): hardcoded `kNoData` for BP, stress, HRV,
    temperature, body battery, UV, glucose — needs new `Vitals` fields and branches.
  - `SleepDetailScreen` (`features.dart:596-623`): awake/efficiency/score are hard-coded dashes;
    the bc sleep blob actually yields awake minutes, so both model and screen need editing.
  - `SportScreen` (`features.dart:1105-1122`): distance/calories/steps are hard-coded `kNoData`
    even though `StepSample` provides calories and distance.
  - `AiInsightsScreen` / `InsightsScreen._openAiReport` (`features.dart:2255-2274`,
    `screens.dart:296-305`): currently build their own tiny summaries instead of using
    `AiSummaryBuilder`.
  - `DataScreen` / `DataManagementScreen`: export/import and retention controls are placeholders
    with no host callbacks.
  - `DeviceSettingsScreen` / `DeviceControlScreen`: all sliders write local state only; their
    `onPowerCommand` / `onCommand` callbacks are null from `main.dart`.

If you fix P0-1..3 and extend `BandReading`/`Vitals`, the *majority* of the UI becomes real without
touching a widget. The screens listed above are the deliberate "honest placeholder" tax that must
still be paid.

---

## Ranked fix order

1. P0-1 battery/HR dispatch (one-line guard + opcode switch). Do this first; it unblocks all HR UI.
2. P0-2 complete the `BandReading` → `Vitals` bridge; remove the SpO2→HR overwrite.
3. P0-3 discover and use `_sppWrite` for all bc frames.
4. P1-1 `lastSleep`; P1-2 AI wiring/consent; P1-3 import/report wiring; P1-4 auto-sync.
5. P1-5 extend models and remove placeholders; P1-6 fix connect timing.
6. P2 items as cleanup, with P2-1/P2-2/P2-3 being cheap and high value.

Blunt verdict: the protocol and UI work is 8/10; the integration that makes it a *product* is 1/10.
Do not ship until P0-1 and P0-2 are fixed and a real band-in-the-loop capture proves a Sync tap
changes the numbers on screen.
