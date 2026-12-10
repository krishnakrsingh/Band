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
- **Connected / Not connected** shortcut to **Band**; **Sync**.
- **Connect / Disconnect** itself lives only on **Band**.
- **Quick actions:** Insights; Reminders; Workout (Sport).

## Insights
- **Heart rate / Steps / Sleep / SpO₂ / Blood pressure / Stress / HRV** pills,
  gated by the band's capability bitmap (core HR / steps / sleep always;
  optional metrics hidden until reported, and named in a footnote).
- Per-metric ranges; statistics average / highest / lowest / total; honest
  no-data states.
- **Explore** opens the one shared metric detail page: current value + unit,
  measurement time / source, trend chart, statistics, details, measure action
  when the band supports it. **Sleep** opens its specialized sleep page instead.
- **AI insights:** opt-in; key; generate; aggregated data only; report;
  recommendations; generated time; saved history; clear. No medical diagnosis.

## Track
- **Today from your band:** steps; distance; calories; active minutes.
- **Heart rate:** latest; today's range; resting.
- **Sleep:** last night; stages; naps.
- **Workouts:** opens Sport (band workouts are listed there).
- Read-only band-derived history; no manual logging.

## Band
- Name; Connected / Not connected / Connecting; battery; charging; firmware;
  Connect / Disconnect; Sync; **Find band**.
- **Manage band:** Reminders & alarms; Band controls; Power & diagnostics.

## Sleep
- Session picker; one stage bar; one set of light / deep / REM / awake + total;
  efficiency; derived sleep score; extra sleep details (unverified); honest
  empty state. Sleep goal is in Settings.

## Sport
- Pick the sport first, then start / stop; the button disables while a start or
  stop is in flight. Elapsed phone stopwatch; band session status; band
  workouts; honest blank distance / calories / steps / route.

## Alarms
- Add / edit / delete; time; repeat; enabled; up to 5 slots; writes when
  connected; saved on phone.

## Reminders & alarms
- **Reminders** master; sedentary reminder + sit interval; drink reminder;
  **Alarms** (up to 5 slots; add / edit / delete; time; repeat; enabled).
- Settings are saved on the phone; re-sent when the band reconnects. Reminder
  payloads are inferred / hardware-unverified: the app confirms the write was
  sent, not that the band scheduled or buzzed.

## Band controls
- **Action button:** single / double / triple; Band default; Nothing; Camera
  app; Manual heart rate; Flashlight; Play / pause; Open app; Emergency call;
  tap window; live press status.
- **Heart rate:** sampling interval; apply; band-reported interval.
- **Firmware gesture** + apply; saved on phone, re-sent on connect; no read-back.
- **Band call button:** answer / reject permission status.

## Power & diagnostics
- **Power:** battery saver (saved intent, re-sent on connect; no band read-back).
- **Phone alerts:** find-phone test. **Find band** is on the Band tab.
- **Diagnostics:** band; firmware; connection; charge; last error; last band
  event.
- **Band actions:** reboot; close Bluetooth.
- **Danger zone:** factory reset (red, confirmed). **Power-off** is not offered;
  no verified opcode.
- **Clock:** band time is set automatically on connect.

## Permissions & Alerts
- The ONE permissions destination: what we ask for; explicit grant buttons
  (Bluetooth; call & SMS; notification access).
- **Phone notifications:** buzz the band for alerts; notification access;
  one switch per category.
- **Calls & SMS** grant status; **Privacy** (notification content stays on the
  phone, AI is opt-in, rules are local); **Advanced Android access** (system
  settings pages, distinct from runtime permissions); **Band call button**
  status.
- Only the category byte reaches the band. Notification text stays on the phone.
- SMS quick reply is not offered in this build; incoming SMS text is not read.
- Onboarding shows the same explainers and grant actions inline.

## Data management
- Reached from **Settings → Data & privacy**.
- Sync status on Today / Band; auto-sync; sync every off / 15 min / 1h / 4h.
- **Copy JSON**; **Copy CSV**; **Import JSON**; confirm replace-all;
  invalid records skipped; retention Forever / 1 year / 90 days; confirm
  shortening; AI key + history under AI. Copying shows one in-page confirmation
  (no file is written).
- Delete all phone data (health data, settings, AI key + consent, band binding)
  is under Settings → Data & privacy.

## Settings
- **Band:** daily step goal; sleep goal; heart-rate alerts + thresholds; phone
  haptics.
- **Notifications:** reminders; quiet mode.
- **Data & privacy:** data management; notification privacy; replay setup;
  delete all phone data.
- **Alerts & permissions:** the canonical permissions destination.
- **AI:** AI insights. **About:** version; firmware.
- Search filters individual rows and shows a no-results message.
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
