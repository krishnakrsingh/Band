# Additional Feature Screens — Built

Implementation of the "additional feature screens" batch that moves the Flutter
companion toward full QWatch Pro feature parity. This document records exactly
what was added, where, and how it was verified.

## Files touched

| File | Change |
|---|---|
| `lib/features.dart` | **New.** All 10 screens, the 176-entry sport catalog, the AI service interface/stub/adapter, and supporting painters/rows. |
| `docs/FEATURES_BUILT.md` | **New.** This report. |

No other file was modified. No new dependencies were added.

## Screens / features implemented

All screens live in `lib/features.dart`, use the existing `IosPage`,
`IosSection`, `IosRow`, `IosButton`, `TrendChart` and `MetricCard` widgets from
`lib/ui.dart`, take `required AppStore store`, and follow the borderless
white/black direction (black text and buttons; colour reserved for charts,
rings and data glyphs). Missing data is always rendered as `—`, never a
fabricated zero.

### 1. `VitalsDetailScreen` (StatefulWidget)
- Scrollable pill/segmented selector over nine metrics: Heart rate, SpO₂,
  blood pressure, stress, HRV, temperature, body battery, UV, glucose.
- `MetricCard` hero with real current value where the store has one (HR from
  `vitals.heartRate`, SpO₂ from `vitals.spo2`); all other metrics show `—`.
- `TrendChart` for HR history; an explicit "No data recorded for …" panel for
  metrics with no series.
- Details section: source, last sync (relative), record count, measurement
  availability, plus the raw RRI row for HRV clearly labelled as *not* an HRV
  score.
- "Reference only — not a medical device" disclaimer on BP, temperature and
  glucose.

### 2. `SleepDetailScreen` (StatefulWidget)
- Session selector across multiple nights (date pills).
- Stage breakdown: light (derived), deep, REM, awake (`—`, not reported), total.
- Custom-painter stacked timeline bar for deep / light / REM with a colour
  legend.
- Efficiency and sleep score shown as `—` with explanatory subtitles.
- Naps: **removed (06 Dec 2026)** with the manual-logging strip — the band
  logs sleep automatically and the app no longer keeps a hand-logged nap
  list. The footnote states no band-nap protocol is ingested.

### 3. `SportScreen` (StatefulWidget)
- `kSportTypes`: a `const Map<int, String>` containing **all 176** coded sport
  IDs from FEATURE_PARITY.md Appendix A (verified count = 176).
- Sport picker via `CupertinoPicker` showing every ID and label.
- Start/stop session driven by the phone clock (`Timer`), so elapsed duration
  is real; stop produces an in-screen summary.
- GPS placeholder row ("No fix" / tracking not enabled in this build).
- Live HR row from the store; distance, calories, steps and route stay `—`.
- Footnote explaining that only elapsed time is real.

### 4. `AlarmsScreen` (StatefulWidget)
- Add, edit and delete alarms.
- `_AlarmEditor` modal with two `CupertinoPicker`s (hour 0–23, minute 0–59),
  seven day-of-week toggle buttons with a repeat bitmask, an enabled
  `CupertinoSwitch`, and Save / Cancel / Delete.
- Repeat labels ("Once", "Every day", "Weekdays", "Weekends", or a day list).
- Honest note that alarms are local until written to the band.

### 5. `FindBandScreen` (StatefulWidget)
- "Find band" action calls `store.tap()` for the real phone haptic, with a
  `SingleTickerProviderStateMixin` animation controller driving concentric
  pulse rings (`CustomPainter`).
- Feedback copy distinguishes a sent locate signal from "band not connected —
  only the phone haptic fired".
- Connection status row and a haptics switch bound to `store.haptics`.

### 6. `DeviceSettingsScreen` (StatefulWidget)
- Heart-rate measurement interval slider, high/low alert values (`—`), and
  HR alerts bound to `store.hrAlerts`.
- Sedentary and drink reminders with switches and a sit-interval slider.
- Brightness slider, 12/24-hour segmented time format, and a separate
  "24-hour clock on band" switch.
- Touch/gesture configuration via `CupertinoPicker` (5 actions).
- Battery saver, wear/sensor calibration entry, and power controls (reboot,
  shutdown, close Bluetooth) with confirmation dialogs.
- Factory reset behind a confirmation dialog; confirm reports "not available
  in this build" unless an `onFactoryReset` callback is provided.
- Optional `onPowerCommand` / `onFactoryReset` callbacks let the parent wire
  real device commands.

### 7. `DataScreen` (StatefulWidget)
- Sync status (last sync, auto-sync switch, incremental cursor `—`, pending
  changes `—`) and a "Sync now" `IosButton`.
- History export/import rows with optional `onExport` / `onImport` callbacks
  and honest "needs a destination/source" messages otherwise.
- Retention segmented control (Forever / 1 year / 90 days).
- Health Connect and Strava rows permanently labelled "Not connected" with
  explicit "not available / not configured in this build" connect messages.
- Privacy footnote: data stays on-device by default.

### 8. `AiInsightsScreen` (StatefulWidget)
- Opt-in switch; nothing is analysed before the user enables it.
- Builds a summary from **only** real store values (HR, resting HR, steps,
  average steps, last night's sleep, SpO₂, battery) — no invented numbers.
- Loading indicator, report headline/detail/recommendations, and an honest
  unavailable state.
- Abstract `HealthAiService` interface (`analyze`, `setEnabled`) plus:
  - `StubHealthAiService` — safe default, never calls the network, always
    returns an honest unavailable outcome.
  - `GeminiHealthAiService` — adapter over the real `GeminiHealthAi` in
    `lib/ai.dart`, mapping `AiSuccess` / `AiUnavailable` to `HealthAiOutcome`.
    Inject with `AiInsightsScreen(store: store, service: GeminiHealthAiService())`.
- "General wellbeing information, not a diagnosis" disclaimer.

### 9. `ActivityRingsScreen` (StatelessWidget)
- Apple-style concentric move / exercise / stand rings via a `CustomPainter`
  (`_ActivityRingsPainter`), with rounded stroke caps and grey tracks.
- Move = steps vs `store.stepGoal` (real); Exercise = active minutes vs a
  30-minute target (real when available); Stand = `—` (band does not report
  stand hours).
- `MetricCard`s and a `TrendChart` for weekly steps; footnote explains each
  ring's source so nothing is implied to be calorie data.

### 10. `OnboardingPermissionsScreen` (StatelessWidget)
- Explainer rows for Bluetooth (Required), Notifications, Calls, SMS,
  Location, Contacts and Nearby devices/Wi-Fi (all Optional), each with a
  privacy-focused rationale.
- "Continue" invokes `onContinue` when supplied, otherwise
  `store.finishOnboarding()`.
- Footnote: denying an optional permission only disables that feature.

## Integration note

Per the task boundary, only `lib/features.dart` was edited. The parent session
must add navigation entries (e.g. `CupertinoPageRoute` pushes from Band,
Settings, Today, Track or the onboarding flow) to reach these screens. Each
screen's constructor is self-contained: pass `store: store` and, where useful,
the documented optional callbacks.

## Verification

- Command: `flutter analyze` with
  `$env:Path='C:\src\flutter\bin;'+$env:Path` from the project root.
- Result: **No issues found!** (clean; 0 errors, 0 warnings, 0 lints).
- Static checks: 10 screen classes declared; `kSportTypes` contains exactly
  176 entries matching FEATURE_PARITY.md Appendix A.
- No new packages were added to `pubspec.yaml`; only existing
  `flutter/cupertino`, `models.dart`, `store.dart`, `theme.dart`, `ui.dart`
  and `ai.dart` are imported.
