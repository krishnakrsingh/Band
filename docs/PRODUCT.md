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
Three pages: introduce H59; permissions (Bluetooth required; notification,
call/SMS, location optional; shared `PermissionActions`; Bluetooth / call & SMS /
notification access grant actions); find band. Skip / replay available.
Connect scans and selects the H59 automatically; no manual device list. Once
connected, initial history retrieval starts automatically.

### Daily connect + sync
Open Today → Band → Connect (or Connect from onboarding). Connecting pulls
available history automatically; no second Sync step is required. One shared
**Sync** action remains on Today + Band for refreshing. Cached data stays
visible when disconnected; sync failures are honest. Auto-sync optional;
interval configurable in Data (single source). Band time set automatically on
connect. Connected status on Today routes to Band; Connect/Disconnect lives
only on Band.

### Review today
Heart rate, steps, sleep, battery; sleep stages; steps highlight; past heart
rate; metric details; battery shown inline. Quick actions: Insights, Reminders,
Workout (Sport). Find band is on Band.

### Insights
One metric registry (`lib/metric_detail.dart`): heart rate, steps, sleep, SpO₂,
blood pressure, stress, HRV. Pills show the metrics the band's capability
bitmap confirms (core HR / steps / sleep before negotiation); the rest are named
in an honest "hidden until supported" footnote. Ranges per metric (hours, days
or nights), statistics (average, highest, lowest, total); the hero is the
current/latest value, never a duplicated average. **Explore** opens the one
shared metric detail page (`MetricDetailScreen`): hero value + unit, real
per-sample timestamp when the metric has one, its own range selector, trend
chart with real axis labels, statistics, details, capability-gated measurement
action and honest empty states. Sleep keeps its
specialized session/stage page but uses the same navigation conventions and
shared visual components. Optional AI report: consent + key + generate + saved
history + clear.

### Track
Today's steps, distance, calories, active minutes; heart rate; last night;
naps; **Workouts** (opens the canonical Sport screen; band workouts listed
there). No manual health logging. No artificial Explore hub.

### Sport
Choose the sport first (the picker sits above the timer), then start / stop;
the primary action disables while a start/stop frame is in flight so a double
tap cannot double-start or double-stop. Phone stopwatch; band session command
when connected; band workouts. Distance / calories / steps / route remain
blank unless a real source exists.

### Sleep
Sleep sessions; stage bars; totals; awake; efficiency; derived sleep score;
sleep goal; extra recovered details when supplied; sleep session navigation.

### Alarms
Up to 5 band alarm slots; time; repeat; enable; edit; delete; add. Writes when
connected; saved locally.

### Band
Connect / disconnect; name; connection; battery; charging; firmware; find band;
sync. **Manage band** rows own physical-device management:
**Reminders & alarms**, **Band controls**, **Power & diagnostics**.

### Reminders & alarms (`RemindersScreen`)
Master reminder switch + sedentary + drink + sit interval (all persisted) and
the single alarm editor (up to 5 slots). Effective band frames are
`master && individual`; disconnected edits persist; fresh links re-apply
reminder state + saved alarms + clear stale slots (protocol payloads remain
hardware-unverified / inferred). Only schedules actually exposed are shown.

### Band controls (`BandControlsScreen`)
Action button single / double / triple mappings, tap window + live burst readout,
band HR sampling interval + band-reported interval, firmware gesture (saved
intent, re-sent on connect), and the band call-button permission status.

### Power & diagnostics (`PowerDiagnosticsScreen`)
Separated by consequence: **Power** (battery saver — saved intent, no band
read-back), **Phone alerts** (find-phone test), **Diagnostics** (band,
firmware, connection, charge, last error, last band event), **Band actions**
(reboot, close Bluetooth), **Danger zone** (factory reset, red and
confirmed). The recovered sleep diagnostic stays on the Sleep page where the
read is useful.

### Permissions & Alerts (`PermissionsAlertsScreen`)
The ONE permissions destination, in five sections: (1) device permissions
(explainers + explicit-tap grant buttons), (2) phone notifications (band-alert
master + notification access + per-category buzz switches), (3) calls & SMS
grant status, (4) advanced Android access (app settings / notification access
are system settings, distinct from runtime permissions), (5) privacy notes.
Onboarding reuses the same explainers, grant buttons and actions inline.
Runtime-permission grant buttons are visually secondary to the one primary
action, and system-settings pages stay distinct from runtime permissions.
Only category type bytes ever reach the band. Quiet mode: suppress app
haptics, toasts and reminder sending; it does not disable band-side schedules
or incoming events.

### Data management (`DataScreen`)
Reached from Settings → Data & privacy. Auto-sync + interval; export JSON;
export CSV; import JSON; retention. AI-key/history are under AI. Confirm
replacement; confirm pruning. Sync + connection status are on Today / Band, not
duplicated here. Export copies to clipboard (not a share sheet or file) and
shows exactly one in-page confirmation; no duplicate toast/dialog. Import
invalid records skipped; nothing invented.

### Settings
Sections: Band (step goal, sleep goal, HR alerts, haptics); Notifications
(reminders, quiet mode); Data & privacy (data management, notification privacy,
replay setup, wipe); Alerts & permissions; AI; About (version, firmware).
Auto-sync + interval live under Data management; band HR sampling under Band
controls. Search filters individual rows and shows an honest no-results state.

## Not built
Watchface; OTA; brightness; camera; music; weather; contacts; ECG; phone GPS;
Health Connect; band file transfer; social / prayer; Strava; temperature;
blood sugar; UV; body battery; power-off (no verified opcode); medical
diagnosis. No feature pretends these exist.

## Current UX recommendation
See [`UX_AUDIT.md`](UX_AUDIT.md): current screens, duplicates, dead-ends,
misleading labels, jargon, smaller defects, and what remains to consolidate.
