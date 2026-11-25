# Work log — hourly SpO₂ series and honest live-HR state

Date: 26 Nov 2026. Scope: only `lib/ble.dart`, `lib/models.dart`, `lib/store.dart`,
`lib/features.dart` and the new `test/spo2_hr_test.dart`. No protocol bytes,
Android files, `main.dart` or `screens.dart` were changed by this work.

## 1. Hourly SpO₂ series (bc 0x2A)

- `lib/ble.dart`
  - `BandReading` gained `List<int>? spo2Series` (hourly maxima). Existing
    `spo2` (single value) is untouched.
  - New top-level `spo2ReadingFromBcBody()` decodes a bc body via the existing
    `OpenH59Protocol.parseSpo2Response` and returns one reading carrying both
    the series and the existing single max. `_onBc` now calls it for type
    `0x2A`; an empty frame yields no reading. This helper exists so the decode
    is unit-testable without a BLE radio.
  - No SpO₂ value is ever placed in `hrBatch` or `hrHistory`.
- `lib/models.dart`
  - `Vitals` gained `List<int> spo2Series`, defaulting to an empty list. Demo
    vitals deliberately do **not** populate it (no fabricated series).
- `lib/store.dart`
  - `AppStore._onReading` copies a non-empty `reading.spo2Series` into
    `vitals.spo2Series` and leaves the existing `reading.spo2` spot path and
    `hrHistory` untouched.
- `lib/features.dart`
  - `VitalsDetailScreen._series` case 1 (SpO₂) now returns `vitals.spo2Series`;
    the SpO₂ Trend chart and "Records" count therefore use the real hourly
    series. A footnote states these are hourly maxima from bc 0x2A, with
    missing hours left blank rather than interpolated.
  - The chart's point count follows the real series length; with no series the
    existing honest "No data recorded for spo₂" placeholder remains.
- The on-demand `measure(OpenH59Rt.spo2)` path and its toast label are unchanged.

## 2. Live-HR honesty (cmd 105, "aggancio ballerino")

- `lib/ble.dart`
  - New `LiveHrPhase { idle, searching, locked }` and `LiveHrLockTracker`.
    Only real cmd 105 heart-rate replies with a usable byte3 can move the
    tracker to `locked`; a byte3 == 0 frame moves it to `searching`. Changes
    are published once, not on every ~0.5 s frame.
  - `BandStatus` carries `liveHrPhase` alongside its `detail` string. Details
    are `"Searching for pulse"` and `"Live HR locked"` respectively.
  - `startLiveHr()` reports `searching` before the first frame, keeps the
    existing 5-second retry timer verbatim, and `stopHr()`/disconnect reset
    the tracker to `idle`. No bpm is invented from stored history.
- `lib/store.dart`
  - `AppStore` exposes `liveHrPhase` and `liveHrStatus`. Live-HR phase
    details update state only (they are not converted into toasts); other
    status details keep the existing toast behaviour.
- `lib/features.dart`
  - Vitals HR metric is labelled `bpm · latest today` whenever the optical
    sensor has not locked, plus a "Live HR" detail row showing the honest
    phase. The Sport screen's HR row uses the same conditional label, and the
    AI prompt text says "Latest stored heart rate" when not live.

## Tests (`test/spo2_hr_test.dart`, 6 cases)

- bc 0x2A body from the byte-for-byte verified APPUNTI-TECNICI.md example,
  framed with `bcFrame` and decoded by `BcFrameDecoder(verifyCrc: true)`:
  10 hourly maxima, single max 99, no HR batch. All-zero hours yield no
  reading.
- Store round-trip: the series reaches `Vitals` without touching `hrHistory`;
  a spot SpO₂ result updates only the scalar; an HR batch updates only
  `hrHistory`.
- The two cmd 105 frames copied verbatim from `test/hardware_golden_test.dart`
  (real `H59_BA06` captures: byte3 == 0 and byte3 == 72) drive the lock
  tracker: zero stays `searching` without repeat churn, 72 locks once,
  `reset()` returns to `idle`.
- Store status: phase details set `liveHrStatus` without fake toasts; ordinary
  details still produce a toast.

## Verification

- `flutter analyze --no-pub` → No issues found.
- `flutter test --no-pub` → 99/99 tests passed (includes the new file and the
  untouched golden hardware frames).

## Still unverified on hardware

- No 24 h bc 0x2A capture exists yet (HARDWARE_GATE case 10). The SpO₂ test
  fixture is the protocol-documentation example, not a real frame; a real
  multi-hour series from the band must be captured before the chart can be
  called hardware-verified.
- No cmd 105 capture with byte3 != 0 has been obtained (HARDWARE_GATE case 5).
  The `locked` frame in the golden test is the real zero frame with byte3
  edited to 72, so the transition logic is unit-tested but the real lock
  sequence on-wrist is not verified.
- `Vitals.spo2Series` is in-memory only: `AppPersistence`/`HealthSnapshot`
  are outside this work's file scope, so the series is re-fetched on the next
  sync rather than restored from cache.
- Widget-level rendering of the new chart was not exercised by a widget test;
  the assertion is at the store/Vitals boundary and the UI reads that field.
- `lib/screens.dart` (~line 1388) still labels any non-zero HR as
  `bpm right now` even before the optical lock; that file is outside this
  task's ownership and was left unchanged. The Today card (~line 72) already
  uses the honest `bpm · latest today` fallback label.

## Follow-up by the coordinator (same day)

- The two notes above about persistence and `screens.dart` are resolved:
  `spo2Series` is now a field of `HealthSnapshot` and round-trips through
  `AppPersistence`, and `AppStore` restores it into `Vitals` on startup and
  includes it in each debounced persist. `transport_features_test.dart`
  asserts the round-trip.
- `lib/screens.dart:1388` already labels HR `bpm right now` **only** when
  `v.heartRate > 0`, which now implies an optical lock; otherwise it says
  `bpm · latest today`. No change was needed.
- `data_features.dart` export/import now carries `DayRecord.calories`, which
  comes from the real cmd 67 frames.
