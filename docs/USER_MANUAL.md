# User manual — current shipped UI

**Date:** 10 Dec 2026
Legend: **[REAL]** implemented locally / reads real band data;
**[PARTIAL]** implemented but band-side effect or payload needs hardware
verification; **[UNVERIFIED]** sent but not confirmed on hardware.
Unknown readings show `—`; nothing is invented.

## Today
- **Heart rate** — live only when transport locks; otherwise latest recorded;
  detail + past-day readings.
- **Steps** — current-day band total; goal; history; distance / calories /
  active on Track.
- **Sleep** — last sleep; duration; stages; detail.
- **Battery** — current level + charging; shown inline; no fabricated history.
- **Highlights** — last-night sleep or recent steps.
- **Connect / Disconnect**, **Sync**.
- **Quick actions:** Insights; Reminders; Workout (Sport).

## Insights
- **Heart rate / Steps / Sleep / SpO₂** with per-metric ranges.
- Statistics: average / highest / lowest / total.
- Honest no-data states.
- **Vitals:** SpO₂; blood pressure; stress; HRV; HR; measure when supported;
  source; last sync; recorded series.
- **AI insights:** opt-in; key; generate; aggregated data only; report;
  recommendations; generated time; saved history; clear. No medical diagnosis.

## Track
- **Today from your band:** steps; distance; calories; active minutes.
- **Heart rate:** latest; today's range; resting.
- **Sleep:** last night; stages; naps.
- **Sport**; **band workouts**; read-only band-derived history.
- **Data:** export / import / retention (also reached from Settings recommended
  target; currently under Track in shipped navigation).

## Band
- Name; Connected / Not connected / Connecting; battery; charging; firmware;
  last error; last band event; Connect / Disconnect; Sync; **Find band**.

## Sleep
- Session picker; stage bar; light / deep / REM / awake; totals; efficiency;
  derived sleep score; sleep goal; extra sleep details (unverified); honest
  empty state.

## Sport
- Unique sport-type picker + search; start / stop; elapsed phone stopwatch;
  band session status; band workouts; honest blank distance / calories / steps /
  route.

## Alarms
- Add / edit / delete; time; repeat; enabled; up to 5 slots; writes when
  connected; saved on phone.

## Reminders & Device control
- **Reminders** master; alarms; sedentary reminder + interval; drink reminder;
  **Quiet mode**; permissions.
- **Action button:** single / double / triple; Band default; Nothing; Camera
  app; Manual heart rate; Flashlight; Play / pause; Open app; Emergency call;
  tap window; live press status.
- **Calls:** answer / reject from band; permission.
- **Heart rate:** sampling interval; apply; band-reported interval.
- **Firmware gesture** + apply.
- **Find phone** test; find band.
- **Power:** battery saver; reboot; close Bluetooth; factory reset; confirm
  factory reset.
- **Clock:** band time set automatically on connect.
- **Power-off** not offered; no verified opcode.

## Alerts
- Buzz the band for alerts; notification access; calls; SMS; send SMS where
  granted; per-category push rules; call & SMS access; grant location etc.
- Only category byte reaches band. Notification text stays on phone.
- SMS quick reply sends SMS you type, if permission granted.

## Data
- Sync status; auto-sync; sync every off / 15 min / 1h / 4h.
- **Copy JSON**; **Copy CSV**; **Import JSON**; confirm replace-all;
  invalid records skipped; retention Forever / 1 year / 90 days; confirm
  shortening; clear local data + band binding + AI key + consent (under
  Settings Privacy); AI key + history under AI.

## Settings
- Daily step goal; auto sync; heart-rate alerts + low / high; phone haptics;
  reminders; quiet mode; notifications; permissions; band control; band
  alerts; AI; privacy; replay setup; delete all phone data; version; firmware;
  search settings + no-results.
- Band-side vs phone-side effects are labelled; hardware-unverified controls
  say so.

## Privacy
- No notification content leaves phone; no fabricated data; local health
  storage; explicit exports; optional aggregated Gemini; no upload to H59
  servers; band binding; AI consent; clear history; wipe local data.
- Screenless H59: no watchface / OTA / ECG / GPS / camera / music / weather /
  contacts / temperature / glucose / UV / body-battery.

## First run / support
Connect once; sync; optional permissions; replay setup; last error; sent ≠
band-confirmed; honest unverified status.
