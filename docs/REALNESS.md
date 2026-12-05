# Realness patch — what changed + what is still honestly not real

This documents the tested "everything absolutely real" pass. It does **not**
claim hardware verification; on-wrist behavior is not verifiable in this
environment. `flutter test --no-pub` → **122 passed**; `flutter analyze
--no-pub` → **no issues**. Additive, no schema destructive changes.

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

### Real HR scan interval
- `AppStore.hrIntervalMin` + `setHrIntervalMin`, **MINUTES 1–60**, persisted
  (`hrIntervalMin`), applied, sends verified **cmd 0x16/22 `[2,1,N]`**;
  **no hardcoded-5 override** on live-HR start; no silent local-only control;
  `DeviceSettingsScreen` real. (GATT acceptance ≠ on-wrist; verified key +
  payload, **on-wrist effect unverified**.)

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
  **Sleep screen `_SliderRow` UI** (60..1440, honest "not band-synced");
  **local, NOT band-synced; no recovered `TargetSettingReq` for sleep**.
- **Nap**: manual only (`LogKind.sleep`, `_addNap`, clearly "not a band
  reading"); **no recovered band-nap protocol ingested; nothing invented.**

### Device control no longer fake
- `DeviceSettingsScreen`: every wired control sends a real frame; `main` wires
  `onPowerCommand` (`reboot`, `closeBluetooth`, `powerOff` honest-throw) +
  `onFactoryReset`; no silent no-op; inferred payloads labeled;
  `powerOff` still honest `UnsupportedError` (no recovered opcode);
  removed false "mirrors phone format". (`DeviceControlScreen` already real.)

### reminders / quiet hours not theater
- `setReminders` sends inferred band sedentary + drink reminders (cmd 0x25/0x27,
  hardware-unverified) + app effect; `quietHours` suppresses app haptics +
  reminder sending; honest labels; no invented scheduling/notification plugin.

### Removed fake
- `AppStore.addDemoWorkout` removed; hardcoded `Text('Krish')` removed;
  broken `U+FFFD`/`0xB7` byte fixed; dead/stale claims corrected.

## Historical docs reconciliation

`docs/REALNESS.md` + updated `docs/FEATURE_COVERAGE.md` are current. Older
`docs/CRITIQUE_*`, `docs/ROADMAP`, `docs/FEATURE_PARITY`, `docs/RE_*`,
`docs/FEATURES_BUILT`, `docs/WORK_*`, `docs/FLUTTER_BLE_PLAN`,
`docs/NOTIFICATION_PUSH_PLAN`, `docs/UI_STRATEGY`, `docs/COMPETITIVE`,
`docs/PRODUCT` are **kept unchanged as historical evidence** and may describe
older states (e.g. `addDemoWorkout`, hardcoded `Krish`, local-only controls,
`Sleep score kNoData`, `awake not reported`, `hrHistory no clock`, `only day 0`,
`not yet connected` stubs, `ProtocolConfidence` tiers). Where they conflict
with code, **code wins**. `docs/PERSISTENCE.md`/`docs/DATA_FEATURES.md`/
`docs/API_REFERENCE.md`/`docs/USER_MANUAL.md`/`docs/TEST_PLAN.md` base keys
remain; new additive keys/methods are listed here + in `FEATURE_COVERAGE.md`.
`schemaVersion` stays 1 (additive); nothing destructive; no migration removes
old data; unknown/newer schema on disk → clear (not crash).

## Still honestly NOT real (irreducible here)

- **No connected band/Android device** → verified code + unit/golden tests,
  NOT on-wrist. Inferred payloads (`ProtocolConfidence.inferred`) + unverified
  (live-HR lock, spot, `setHrInterval`, band alerts, sedentary/drink,
  brightness, 24h, touch, battery-saver, OTA, watchface, haptics, 24h SpO₂)
  remain labeled. `sendRaw`=GATT acceptance, `sent≠done`.
- **Band sends only what it sends**: no temperature/glucose/UV/body-battery/
  firmware/sleep-score/resting-HR; `restingHr=0`, `firmware='—'`,
  `kNoData`; no invented samples. **Gaps mean no data.**
- **No unrecovered opcodes invented / hardware verification blocked**:
  `powerOff` throw; `readSleepDetails` uses recovered cmd-13 (not a recovered
  `ReadSleepDetailsReq`); `SleepNewProtoResp`/`action_newSleepProtocol`
  unrecovered; sleep goal `TargetSettingReq` NOT recovered/synced; band-nap
  not ingested; sleep score derived-not-band; **no connected band/Android
  device → not on-wrist verified**; no invented opcodes. ECG acquisition
  `UnsupportedError` (QTc null; no clinical); `readSleepDetails` uses recovered
  cmd-13 + `parseCmd13Sleep`, NOT a recovered `ReadSleepDetailsReq`; vendor
  `SleepNewProtoResp` / `action_newSleepProtocol` second sleep protocol NOT
  recovered/ported (bc-0x27 + cmd-13 only); band-nap protocol not ingested
  (manual); app sleep goal NOT `TargetSettingReq`-synced; no native
  notification scheduling; no sleep-score
  *band* source. **No Strava.** OTA/watchface native ordered but unverified +
  honest stubs. Health Connect opt-in write-only (no hardware capture).
  GPS native + real math (not hardware-verified here). AI opt-in aggregate-only
  (no live network test; can't fabricate output).
- `docs/` historical critiques/roadmaps may describe older states; current
  truth = code + this + `FEATURE_COVERAGE.md` + `HARDWARE_GATE.md`. Older
  `docs/CRITIQUE_*` referencing `addDemoWorkout`/hardcoded `Krish` are stale.
