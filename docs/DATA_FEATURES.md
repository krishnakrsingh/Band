# Data features — current state (26 Nov 2026)

> **07 Dec 2026:** the slop audit removed watch-only and generic-phone features
> (watchfaces/OTA, brightness/camera/music/weather/contacts, ECG, phone-GPS runs,
> Health Connect, band file transfer) and merged Data management into the Data
> screen. Entries below that describe them are historical; see HANDOVER.md and
> REALNESS.md for the current state.


Everything in this file is local and explicit: no background upload, no account,
no automatic Strava/Health Connect sync. Implementation: `lib/data_features.dart`,
`lib/features.dart:2223-2574`, `lib/main.dart:171-199`.

## Export

`HealthExporter` (`data_features.dart:55-150`) is pure: it takes `Vitals` and
returns strings/bytes without touching the filesystem.

- `buildExportFilename` produces `h59-health-<UTC stamp>.<ext>`
  (`:41-52`).
- `exportJson`/`exportJsonBytes` write schema version **2**, the marker
  `h59.health-export`, UTC timestamps, HR history **and timestamped HR
  samples**, per-day steps/active minutes/distance/calories, sleep sessions,
  SpO₂ series, stress/HRV series and slots, blood pressure, per-day HR,
  band workouts and naps, plus device info.
- `exportCsv`/`exportCsvBytes` emit `steps`, `hr`, `sleep`, `spo2`, `stress`,
  `hrv`, `bloodPressure`, `workout` and `nap` sections. `hrHistory` has no
  per-sample clock in the app model, so HR rows use a zero-based index instead
  of invented times; series rows use their real index/hour/slot.
- All instants are UTC ISO-8601 and each section is hand-written JSON, not
  code-generated (`:58-64`).

The UI has no file picker/channel: `DataManagementScreen` shows a filename and
preview and calls `onExport`; the shell copies the payload to the clipboard and
shows "Copied … to clipboard" (`data_features.dart:764-768`,
`main.dart:187-194`).

## Import

`HealthImporter.importBytes/importJson` (`:198-360`) is strict:

- wrong marker, newer-than-known `schemaVersion`, or a wrong container type
  fails the whole import with `ImportFailure`; v1 exports remain importable;
- invalid individual HR/day/sleep records are skipped and reported as
  `ImportSuccess.warnings`, never replaced with fabricated values (`:233-360`);
- inconsistent sleep stage durations and inverted intervals are rejected
  (`:314-317`);
- the result is a fresh `Vitals` built only from file contents; missing sections
  stay empty.

`AppShell` wires a successful import to `store.replaceVitals`, which persists it
immediately (`main.dart:195-199`, `store.dart:640-646`). The import dialog
accepts pasted JSON (`data_features.dart:1053-1100`).

## Gemini-ready summary and report cache

- `AiSummaryBuilder` (`data_features.dart:429-565`) refuses to build while its
  `enabled` flag is false (`:437-442`), maps `Vitals` to per-day `AiSamples`
  (`:468-564`) using only aggregates (daily steps, calories, distances, sleep
  stage totals, HR/SpO₂/stress/HRV slots, BP). No BLE bytes, device id or
  profile fields are included (`:422-428`).
- Timestamps for slot families are an **ordering device** anchored at
  `lastSyncAt`, not a claim about measurement time (`:527-540`); a note distinguishes real `awake` minutes from missing stage data; `SleepSession.awakeMinutes` is summed from stage-5 slices when present
  (`:519-524`, `lib/models.dart`, `docs/REALNESS.md`).
- `buildAiSummary` in `protocol.dart:1313` produces the 7-day detail + older
  rollup string; the prompt is passed to `GeminiHealthAi.analyze` as `summary`
  (`data_features.dart:409-410`, `ai.dart:300-304,312`).
- `AiReportStore` (`data_features.dart:667-757`) keeps up to 20 reports with
  `savedAt` UTC stamps, optional SharedPreferences backing, and memory-only
  degradation on storage failure. Corrupt blobs are discarded (`:688-715`).

## Health Connect (opt-in, write-only)

`HealthConnectApi` (`health_connect.dart:377-492`) checks availability and
permissions, then writes only rows produced by the pure mapping
`buildHealthConnectRecords` (`:243`): zeros are skipped, HR history without
timestamps is never written, and a partial permission grant counts as denial.
The Data screen exposes a single "Export to Health Connect" button and shows
the acknowledged row count (`features.dart:2252-2282`). The manifest requests
only `WRITE_*` Health Connect permissions
(`android/app/src/main/AndroidManifest.xml:25-30`). No on-device export has
been recorded in the hardware gate.

## Not implemented

- **Strava**: the row reads "Not connected" and the button answers "Strava
  sign-in is not configured in this build" (`features.dart:2528-2546`).
- **ECG acquisition**: guide/result/history UI exists but no transport is
  supplied; the default control throws `UnsupportedError`
  (`ecg.dart:54-55,251-284`).
- **Social/prayer/community content**: no implementation exists in `lib/`.

## Privacy

Health data stays on this device by default (`features.dart:2564-2569`). It
leaves only through (a) an explicit clipboard export, (b) an explicit Health
Connect export, or (c) an opt-in Gemini report containing aggregated numbers
(`features.dart:2725-2747`, `ai.dart:231-235`). Notification bridging never
carries message text (`push.dart:6-7,28-32`).
