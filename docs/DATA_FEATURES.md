# Data features — current state

**Date:** 10 Dec 2026
Canonical docs for export / import / retention / saved AI reports. No cloud;
nothing invented.

## Export

- **Copy JSON** — versioned JSON, `schemaVersion`, `kind`, UTC timestamps;
  full supported vitals, history, sleep stage slices, SpO₂ / stress / HRV,
  blood pressure, day HR, workouts, naps; unknown fields remain absent /
  honestly empty, not fabricated.
- **Copy CSV** — supported day / HR / sleep / SpO₂ / stress / HRV / BP /
  workout / nap sections; real timestamps or honest slot keys; no invented
  timestamps.
- Filename `h59-health-<UTC-stamp>.json|csv`.
- Current app wiring copies content to clipboard; UI says copy, not share.
- Exports are explicit. Saved AI reports are not exported as band health data.

## Import

- JSON only.
- Strict root / `kind` / supported `schemaVersion`; malformed JSON fails;
  malformed individual records are skipped with warnings; nothing invalid is
  replaced with invented values; older supported schemas accepted; newer
  schemas refused.
- **Replace-all confirmation** states that currently saved phone health data
  will be replaced; cannot be undone.
- `replaceVitals` called only after explicit import + confirmation.
- Invalid imports never partially invent missing data.

## Retention

- Options: Forever / 1 year / 90 days.
- `setRetentionDays` + `pruneHealthData`.
- Confirmation when shortening retention before old records are removed.
- Persisted retention days are converted to pill index correctly.
- Unknown / invalid persisted retention falls back safely.
- No retention pruning implies band-side deletion; phone cache only.

## AI report history

- `AiReportStore`, `SavedAiReport`, `HealthReport`.
- Generated on explicit request only; aggregated data only; no raw sensor
  samples; no notification content.
- Saved history newest first; open report; quick summary; full analysis;
  recommendations; generated / saved timestamps; clear with confirmation;
  max history; durable SharedPreferences when injected; corrupt entries
  discarded; memory fallback.
- AI key + consent + history + generate are on **AI insights**; key is never
  re-displayed after entry or logged; API key sent only to Gemini for explicit
  AI action; consent revocation clears saved health-derived reports.
- AI output is general wellbeing information, not diagnosis or medical advice.

## Full data wipe

Settings → Delete all data on this phone: synced health, settings, saved AI
key + consent, band binding, saved AI reports; confirmation; band itself
keeps its own data / alarms; replay onboarding. `wipeAllData` + `onDataWiped`.

## Verification

Run `flutter test test/data_features_test.dart test/data_screen_test.dart`
plus full `flutter analyze --no-pub` / `flutter test --no-pub`. Flutter SDK
was unavailable in this documentation session.
