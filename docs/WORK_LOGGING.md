# Build-order item #7 — real manual logging

**Owner scope:** only `lib/logging.dart` (new) and `lib/screens.dart` were edited.
`store.dart`, `models.dart`, `features.dart`, `main.dart` and `persistence.dart`
were read for APIs and left untouched.

## What changed

### `lib/logging.dart` (new)

- `LogKind` enum: `workout`, `water`, `sleep`, `mindfulness`, with stable wire
  names (`wireName`) and a tolerant `fromWire` decoder.
- `LogEntry`: immutable record with `id`, `kind`, `at` (event time), `title`,
  `value`, `unit`, `note`, plus explicit `toJson()` / `fromJson()`.
- `WorkoutLog`: in-memory, newest-first log with `add`, `remove`, `clear`,
  `entries`, `recent(limit)`, and a **versioned** JSON schema
  (`logSchemaVersion = 1`) via `toJson()` / `encode()` / `factory decode()`.
  Malformed blobs, corrupt rows, unknown kinds and future schema versions are
  discarded instead of crashing.
- `WorkoutLog.shared` is the process-wide instance used by the UI.
- Imports are limited to `dart:core` and `dart:convert`, so the model is
  testable without Flutter.

### `lib/screens.dart`

- `TrackScreen` is now a `StatefulWidget`. Each of the four **Add data** rows
  opens a real `CupertinoAlertDialog` (via `showCupertinoDialog`) with title,
  numeric value/duration, unit and note fields, inline validation
  (> 0 required), and a Cancel/Add action. Saving calls `WorkoutLog.shared.add`.
- **Recent entries** now renders only real entries from `WorkoutLog`, newest
  first, with a timestamp/note subtitle and both swipe-to-delete
  (`Dismissible`) and a trailing 44pt delete button. Empty state:
  **"No entries yet — add one above"**. No hard-coded "Evening walk" remains.
- The former band-sourced rows moved to a separate honest **From your band**
  section, using real `store.vitals` values and `—` when absent.
- Fabricated chart series removed: the Insights HR and SpO₂ fallbacks
  (`[60, 62, …]`, `[97, 98, …]`) are gone; SpO₂ renders an empty series until a
  real series exists. Insights **Statistics** shows an explicit "No data yet"
  row instead of zeros when there are no records.
- Battery detail no longer substitutes `[0, 0]` (or `[78, 80, 79, 82]`) for a
  missing series: it shows an honest explanation that only the current level
  is available, and `—` when no level has been reported. The "Source" row now
  uses the real `vitals.deviceName`.
- Navigation icons in Track are monochrome (`IosColor.label(context)`);
  `iconWash` overrides are gone. Colour remains only on entry-kind data icons
  and charts. All layout still uses `IosPage` / `IosSection` / `IosRow` /
  `IosButton` on the borderless canvas.

## Verification (exact output)

Scoped analysis of the two owned files:

```
$ flutter analyze lib\logging.dart lib\screens.dart
Analyzing 2 items...                                            
No issues found! (ran in 2.9s)
```

Full test suite:

```
$ flutter test
00:00 +40: All tests passed!
```

JSON round-trip / delete / corrupt-input checks, run with a throwaway script
outside the repo against `lib/logging.dart`:

```
PASS starts empty
PASS two entries stored
PASS newest first
PASS note survives add
PASS versioned json
PASS roundtrip count
PASS roundtrip order
PASS roundtrip fields
PASS bad blob degrades
PASS future schema rejected
PASS delete works
PASS one entry left
PASS clear works
```

`flutter analyze` over the **whole repo** was also run as a final check. It is
not green because of two issues in `lib/ble.dart`, a file owned by another
agent and edited concurrently:

```
$ flutter analyze
Analyzing band...                                               

   info - Unnecessary use of getter and setter to wrap a field - lib\ble.dart:88:15 - unnecessary_getters_setters
  error - Missing concrete implementations of 'getter abstract class BandSource._preferredDeviceId', 'getter abstract class BandSource.preferredDeviceId', 'setter abstract class BandSource._preferredDeviceId', and 'setter abstract class BandSource.preferredDeviceId' - lib\ble.dart:105:7 - non_abstract_class_inherits_abstract_member

2 issues found. (ran in 5.9s)
```

Neither issue is in `logging.dart` or `screens.dart`; the scoped analysis above
is clean. Re-run the full analyze once the `ble.dart` owner lands their change.

## Known limits / handoff notes

- Entries live in `WorkoutLog.shared` for the app session and expose a
  versioned JSON codec. Wiring that codec into `AppPersistence` would require
  editing `persistence.dart`, which is outside this task's ownership.
- `TodayScreen`'s "Workout" quick action still calls the `onWorkout` callback
  supplied by `main.dart` (`store.addDemoWorkout`, a "Workout saved" toast).
  Rewiring that callback belongs to whoever owns `main.dart`/`store.dart`.
