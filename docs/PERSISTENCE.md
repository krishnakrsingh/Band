# Persistence — current state (26 Nov 2026)

All durable app state is local Android SharedPreferences. There is no server,
no account, and no automatic cloud sync. The code is in `lib/persistence.dart`
with integration in `lib/main.dart`, `lib/store.dart` and
`lib/data_features.dart`. (`lib/logging.dart` was deleted on 06 Dec 2026 with
the manual-logging strip.)

## Keys and schema

| Key | Content |
|---|---|
| `h59.settings` | JSON map of settings (below), including `schemaVersion`. |
| `h59.health` | `HealthSnapshot` JSON blob (cached vitals), including `schemaVersion`. |
| `h59.schemaVersion` | Integer version key used for migration checks. |
| `h59.aiReports` | JSON array of cached Gemini reports (separate from settings/health). |

`persistenceSchemaVersion = 1` (`lib/persistence.dart:9`), exposed as
`AppPersistence.schemaVersion` (`:252`). The version is written into both JSON
blobs (`:179-201,374-380`) and checked on load (`:392-415`). A stored version
newer than this build causes `clearAll()` of our own keys; an older version goes
through `_migrate`, currently a no-op because there have been no breaking
changes (`:417-438`). Purely additive fields are read with safe defaults
(`:452-515`).

## Settings (`lib/persistence.dart:276-319`)

| Setting | Default | Notes |
|---|---|---|
| `stepGoal` | 10000 | Store clamps to 1000–30000 (`store.dart:412-416`). |
| `haptics` | true | UI tap feedback; band haptics unverified. |
| `autoSync` | true | Periodic pull only while connected (`store.dart:102-114`). |
| `syncIntervalMinutes` | 15 | 0 disables the timer (`store.dart:104-107`). |
| `retentionDays` | 0 | 0 = keep forever; applied to cached days/sleep. |
| `hrAlerts` | false | In-app alert stream + toast; no native notification plugin. |
| `hrLow`, `hrHigh` | 50, 120 | Clamped to 30…219 (`store.dart:483-493`). |
| `reminders`, `quietHours` | true, false | Reminder master + quiet mode (suppresses app haptics/toasts/reminder sends). |
| `sedentaryReminder`, `drinkReminder`, `sitIntervalMinutes` | true, true, 60 | Effective band frames are `master && individual`; interval clamped 15–180. Re-sent on reconnect. |
| `batterySaver`, `touchAppType` | false, 9 | Saved intent for band-side settings with **no band read-back**; re-sent on each fresh link, never shown as confirmed hardware state. |
| `hrIntervalMin`, `tapWindowMs`, `tapActions`, `alarms` | 5, 1500, defaults, [] | Band HR sampling, tap-burst window, action mappings and the app-side alarm copy. |
| `onboarded` | false | First-run gate (`main.dart:88-93`). |
| `apiKey` | '' | Gemini key; never displayed after entry (`features.dart:2284-2325`). |
| `selectedDeviceId`, `deviceName` | '', '' | Bound MAC and advertised name for auto-reconnect (`store.dart:85-96`). |
| `manualLog` | *(legacy, unread)* | Old `WorkoutLog` JSON from before 06 Dec 2026; never read or written anymore, removed by `clearAll()` with the settings blob. |

Every setter writes the in-memory map first and then best-effort persists the
whole settings blob (`:369-390`). `clearAll()` removes only the three keys owned
by `AppPersistence` (`:350-365`).

## Health cache

`HealthSnapshot` (`:127-225`) stores heart rate, steps, battery/charging,
`lastSyncAt`, `hrHistory`, per-day `PersistedDay` (including calories), staged
`PersistedSleep` sessions, single SpO₂, stress/HRV/spot values, and the hourly
`spo2Series`. Enums, lists and dates are written as explicit JSON; readers
skip malformed records instead of crashing (`:491-515`).

- On startup `main()` awaits `AppPersistence.init()` before launching
  (`main.dart:20-31`); the legacy `manualLog` blob is no longer restored.
- `AppStore` hydrates cached data into `Vitals`, including sleep stage slices
  (`store.dart:29-74`), and applies retention on launch (`:98-99`).
- Incoming history bursts are batched with an 800 ms debounce before disk write
  (`store.dart:297-307`); `sync()` persists the final snapshot explicitly
  (`store.dart:372-390`).
- `saveHealthData()` replaces the whole blob; `loadHealthData()` returns the
  in-memory snapshot loaded at init (`:323-330`).

## Retention

`AppPersistence.pruneHealthData(days)` deletes cached day and sleep records
older than `now - days` and returns the number actually removed
(`:332-348`). `AppStore.pruneHealthData` calls it and refreshes the in-memory
day/sleep lists immediately (`store.dart:426-460`); 0 means keep everything.

## Degraded storage

`init()` catches platform failures: when SharedPreferences is unavailable, it
sets `_prefs = null` and keeps defaults in memory, marking `usingFallback = true`
(`:254-272`). Writes then no-op on disk but keep the session correct
(`:382-390`). This is why unit tests can construct the store without a plugin.

## Manual log (removed) and AI reports

- The manual log (`WorkoutLog`, `lib/logging.dart`) was **removed on
  06 Dec 2026** with the Track-page rebuild; nothing reads or writes the
  `manualLog` key anymore and `clearAll()` still deletes it.
- `AiReportStore` keeps up to 20 newest-first reports in memory, backed by the
  `h59.aiReports` SharedPreferences string when initialized with
  `SharedPreferencesAiReportStorage` (`data_features.dart:644-757`). The app
  injects that storage at startup using the initialized prefs
  (`main.dart:118-122`). Corrupt blobs are discarded; storage errors never
  propagate to the caller.

## Export/import is a different schema

Health export uses its own marker/version (`healthExportSchemaVersion = 1`,
`healthExportKind = 'h59.health-export'`, `data_features.dart:35-39`) and is
**explicit only**: JSON/CSV is generated in memory and handed to the UI via a
clipboard callback (`main.dart:187-199`). Import validates the marker and
version and never invents values for missing sections
(`data_features.dart:189-360`).
