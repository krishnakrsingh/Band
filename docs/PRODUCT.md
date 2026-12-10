# H59 — Product flows and shipped features

Companion app for the screenless H59 fitness band. Flutter + Cupertino.
Real band data only; missing readings render as `—`; nothing is invented.

## Principles

1. **The phone is the screen.** Every reading and control lives in the app.
2. **Honesty.** No fake numbers, no claim of band acknowledgement; unverified
   hardware behaviour is labelled.
3. **Privacy.** Notification text stays on-device; only category bytes reach
   the band; AI is opt-in and aggregated.
4. **Clarity.** One destination per job; no stale marketing or removed
   features.

## User flows

### Onboarding
Four pages: introduce H59; permissions (Bluetooth required; notification,
call/SMS, location optional); find band; ready. Skip / replay available.
Connect scans and selects the H59 automatically; no manual device list.

### Daily connect + sync
Open Today → Connect → Sync. Sync pulls available history. Cached data stays
visible when disconnected; sync failures are honest. Auto-sync optional;
interval configurable in Data. Band time set automatically on connect.

### Review today
Heart rate, steps, sleep, battery; sleep stages; steps highlight; past heart
rate; metric details; battery shown inline. Quick actions: Insights, Reminders,
Workout (Sport). Find band is on Band.

### Insights
Metric: heart rate / steps / sleep / SpO₂. Ranges per metric. Statistics:
average, highest, lowest, total. Vitals: SpO₂, blood pressure, stress, HRV;
measure when supported + connected; live / recorded labels; honest blanks.
Optional AI report: consent + key + generate + saved history + clear.

### Track
Today's steps, distance, calories, active minutes; heart rate; last night;
naps; sport sessions; band workouts. No manual health logging.

### Sport
Choose any unique band sport type; search; start / stop; phone stopwatch;
band session command when connected; band workouts. Distance / calories /
steps / route remain blank unless a real source exists.

### Sleep
Sleep sessions; stage bars; totals; awake; efficiency; derived sleep score;
sleep goal; extra recovered details when supplied; sleep session navigation.

### Alarms
Up to 5 band alarm slots; time; repeat; enable; edit; delete; add. Writes when
connected; saved locally.

### Band
Connect / disconnect; name; connection; battery; charging; firmware; last
error; last band event; find band; sync.

### Reminders / Device control
- Reminders master; alarms; sedentary; drink; quiet mode; schedules.
- Band HR sampling interval; band-reported interval; app heart-rate alert
  thresholds.
- Action button single / double / triple; actions; tap window; calls.
- Firmware gesture.
- Find phone test; find band.
- Battery saver; reboot; close Bluetooth; factory reset; confirmations.
- Calls: answer / reject from band when permission granted; incoming calls;
  SMS optional band alerts; quick call number configured per tap action.

### Alerts
Notification access; per-category band buzz; master; calls / SMS; permissions;
app haptics vs band haptics.

### Data
Sync; auto-sync; export JSON; export CSV; import JSON; retention;
AI-key/history are under AI. Confirm replacement; confirm pruning.
Copy export; import invalid records skipped; nothing invented.

### Settings
Step goal; auto sync; heart-rate alerts; phone haptics; quiet mode;
notifications; permissions; reminders; alerts; device control; AI; privacy;
replay setup; data wipe; version; firmware.

## Not built
Watchface; OTA; brightness; camera; music; weather; contacts; ECG; phone GPS;
Health Connect; band file transfer; social / prayer; Strava; temperature;
blood sugar; UV; body battery; power-off (no verified opcode); medical
diagnosis. No feature pretends these exist.

## Current UX recommendation
See [`UX_AUDIT.md`](UX_AUDIT.md): current screens, duplicates, dead-ends,
misleading labels, jargon, smaller defects, and what remains to consolidate.
