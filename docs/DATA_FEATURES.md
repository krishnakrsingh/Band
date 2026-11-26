# Data import/export and AI summary pipeline

**Status:** implemented and unit-tested. Only `lib/data_features.dart`,
`test/data_features_test.dart` and this document were added; no sibling file was
modified.

This completes the data/AI feature family by connecting the pieces already
shipped in `models.dart`, `protocol.dart`, `ai.dart` and `persistence.dart`:

| Existing piece | New consumer |
| --- | --- |
| `Vitals` / `DayRecord` / `SleepSession` (`models.dart`) | `HealthExporter`, `HealthImporter`, `AiSummaryBuilder` |
| `AiSamples` / `AiSummary` / `buildAiSummary()` (`protocol.dart`) | `AiSummaryBuilder.build()` |
| `GeminiHealthAi.analyze(String summary)` (`ai.dart`) | The string returned by `AiSummaryBuilder.buildPrompt()` |
| `HealthReport` (`ai.dart`) | `AiReportStore` / `SavedAiReport` |
| `AppPersistence` pattern (`persistence.dart`) | `AiReportStorage` seam + `SharedPreferencesAiReportStorage` |
| `IosPage` / `IosSection` / `IosRow` / `IosButton` (`ui.dart`) | `DataManagementScreen` |

---

## 1. Export — `HealthExporter`

Pure functions, no platform I/O:

```dart
const exporter = HealthExporter();

final json = exporter.exportJson(vitals);
final jsonBytes = exporter.exportJsonBytes(vitals);
final csv = exporter.exportCsv(vitals);
final filename = exporter.buildExportFilename('json'); // h59-health-…Z.json
```

- The JSON root carries `schemaVersion: 1`, `kind: 'h59.health-export'` and an
  `exportedAt` UTC ISO-8601 string. `lastSyncAt`, day dates and sleep
  start/end are also written with `.toUtc().toIso8601String()`.
- All fields are written explicitly (no `toJson` code generation), matching the
  `persistence.dart` house style.
- The CSV has three sections in one document: `steps` (date UTC, steps, active
  minutes, km), `hr` (zero-based index, bpm) and `sleep` (start/end UTC, total,
  deep, REM, light). `Vitals.hrHistory` has no per-sample clock, so HR rows use
  an index rather than inventing a timestamp; every real instant is UTC.
- `buildExportFilename({extension, now})` produces a safe, UTC-stamped name.

## 2. Import — `HealthImporter`

```dart
final result = const HealthImporter().importJson(fileContents);
switch (result) {
  case ImportSuccess(:final vitals, :final warnings):
    // vitals contains ONLY what the file actually held.
  case ImportFailure(:final message):
    // Show the message; never fall back to fabricated data.
}
```

- **Fails the whole import** for: non-JSON / non-object input, a wrong `kind`,
  a missing/unknown/newer `schemaVersion`, or a `hrHistory`/`days`/`sleep`
  field with the wrong container type.
- **Skips and warns** for individual bad records (invalid date, negative
  steps, inconsistent sleep stages, non-numeric HR sample). Missing scalar
  fields stay at their honest `Vitals` defaults (`0`, empty lists, `null`); no
  plausible-looking value is synthesised.

## 3. AI prompt adaptation — `AiSummaryBuilder`

```dart
final builder = AiSummaryBuilder(enabled: optedIn); // opt-in gate
final result = builder.build(vitals, notes: personalNotes);
switch (result) {
  case AiPromptReady(:final prompt):
    final aiResult = await gemini.analyzeSafe(prompt);
  case AiPromptBlocked(:final reason):
    // Nothing was processed and nothing was sent.
}
```

- `samplesFromVitals()` maps our flat `Vitals` shape onto protocol.dart's
  per-day `AiSamples`: day steps → `StepSample`, sleep sessions → light/deep/REM
  `SleepSegment`s, `hrHistory` → consecutive five-minute slots ending at
  `lastSyncAt` (the existing robust aggregation code then computes daily
  5th/95th-percentile edges). Calories and awake time are not reported by the
  band and are explicitly called out in a generated personal note.
- `buildAiSummary()` then emits the verbatim Italian prompt: 6-month period
  roll-up, **last 7 days in full CSV detail**, **older days as a lighter daily
  recap**, and personal notes. `AiSummary.recentDays` / `.olderDays` report the
  split.
- `buildPrompt()` is a convenience that throws if the opt-in gate is closed.
  The returned string is the `summary` argument for `GeminiHealthAi`, which
  wraps it in its own wellbeing-only prompt (`ai.dart` `buildHealthPrompt`).
  Only aggregates leave the device; no BLE bytes, device IDs or profile data.

## 4. Report cache — `AiReportStore`

```dart
final store = AiReportStore(
  storage: SharedPreferencesAiReportStorage(prefs), // omit => memory-only
);
await store.init();
await store.save(report);
final latest = store.latest;
final history = store.history; // newest first, capped at maxHistory (20)
```

- `SavedAiReport` wraps a `HealthReport` with its own `savedAt` (UTC) and has a
  strict reader that refuses incomplete blobs.
- `AiReportStorage` is a tiny interface (`load`/`save`/`clear`). The default
  `MemoryAiReportStorage` is the in-memory fallback; the app injects `SharedPreferencesAiReportStorage`; inject
  `SharedPreferencesAiReportStorage` for real survival across restarts. It uses
  a dedicated `h59.aiReports` key so it cannot clash with `AppPersistence`'s
  `h59.settings` / `h59.health`. `AppPersistence` has no generic blob API and
  is a sibling-owned file, so it was not modified.
- Corrupt JSON, storage failures and malformed entries degrade gracefully —
  nothing throws out of `init`, `save`, `reload` or `clear`.

## 5. UI — `DataManagementScreen`

Borderless white/black surface built only from `IosPage`, `IosSection`,
`IosRow`, `IosButton` and Cupertino dialogs:

- **Export** — "Export JSON" and "Export CSV" prepare a stamped file, optionally
  hand `(filename, content)` to `onExport`, and show a preview dialog.
- **Import** — "Import JSON" opens a paste dialog; the strict importer either
  calls `onImported(vitals)` or shows the failure reason inline.
- **AI report history** — newest-first rows with timestamp + quick summary;
  tapping opens the full report.
- **Privacy** — explicit opt-in, aggregated-data-only and on-device statements.

The screen is self-contained and needs no file picker; the host app decides what
`onExport`/`onImported` do with the payload.

## 6. Verification

```powershell
$env:Path='C:\src\flutter\bin;'+$env:Path
flutter analyze lib/data_features.dart test/data_features_test.dart
flutter test test/data_features_test.dart
```

Actual results (Flutter 3.35.7):

```
flutter analyze lib/data_features.dart test/data_features_test.dart
  No issues found! (ran in 14.9s)

flutter test test/data_features_test.dart
  00:00 +15: All tests passed!
```

A full-project `flutter analyze` still reports **pre-existing** issues in the
sibling-owned `lib/device_features.dart` (an abstract-member error at line 623
and informational lint hints). That file is outside this task's scope and was
not modified; neither new file contributes any analyzer issue.
