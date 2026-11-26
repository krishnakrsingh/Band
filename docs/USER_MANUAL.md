# H59 Companion App — User Manual

Version 1.0.0 (build 1). Applies to the Flutter app in this repository.

> **Read this first.** This manual describes the app as it actually is in this
> build, not as a finished product. Many surfaces are present but are *not
> connected to the band*. Items are labelled:
>
> - **[WORKS]** — implemented end-to-end in this build.
> - **[PARTIAL]** — the UI and some logic exist, but key parts are not wired or
>   only partly wired.
> - **[STUB]** — a visible control that does not perform the action in this
>   build. It tells you so when you tap it.
>
> No value is invented by the app. Where a reading is not available you will see
> a muted dash `—`, never a fake zero.

---

## 1. What the app is

H59 is the companion app for the **H59 screenless fitness band**. The band has no
display, so this phone app is where every reading, chart and control lives.

The app:

- connects to the band over Bluetooth Low Energy (BLE) **[WORKS]**;
- shows live heart rate and band battery while connected **[WORKS]**;
- syncs heart-rate history, steps, sleep and SpO₂ from the band **[PARTIAL — see
  §16]**;
- charts those metrics on Today and Insights **[WORKS]**;
- exposes controls for alarms, sport sessions, sleep stages, vitals, device
  settings, data export/import and an optional AI report;
- keeps data on the phone by default.

It uses an Apple-inspired (Cupertino) interface with a floating pill tab bar at
the bottom. Five tabs: **Today, Insights, Track, Band, Settings**.

Platforms: Android (primary; Samsung Galaxy S25 / Android 17 is the reference
device) and iOS. The notification/call/SMS bridge is **Android-only**; on iOS it
silently does nothing.

---

## 2. First run and onboarding

On first launch the app shows a four-step welcome flow instead of the main tabs.

1. **Meet your H59** — explains the band: heart rate, steps, sleep and silent
   haptics.
2. **A few permissions** — explains that Bluetooth is required and that
   notification access is optional; states that notification text never leaves
   the phone.
3. **Find your band** — asks you to keep the band nearby and charged; shows a
   spinner and the text *"Scanning for H59…"*. **[STUB — this is a visual only;
   onboarding does not start a scan or open any OS permission dialog.]**
4. **You're ready** — *"Connect once, and every sync afterwards is a single tap
   away."*

Controls:

- **Continue** (bottom) — advances a page; on the last page the label is
  **Get started**.
- **Skip** (top right) — ends onboarding immediately.

Tapping Get started or Skip saves the onboarded flag and opens the main app.
Onboarding is only shown once; to see it again go to
**Settings → Privacy → Replay setup** (this resets the flag).

A fuller permission explainer is available at any time under
**Settings → Advanced → Permissions guide**. It lists seven items — Bluetooth
(Required), Notifications, Calls, SMS, Location, Contacts, Nearby devices
(all Optional) — each with a plain-language reason. Denying an optional
permission only disables that feature. See §7 and §12 for what is actually
wired.

---

## 3. Connecting the band

### 3.1 Connect

There are two places to connect:

- **Today** — the **Connect** text button in the top-right of the nav bar
  (top-left of the action row).
- **Band** tab — the large **Connect band** button in the status card.

Flow:

1. Tap **Connect**. The label changes to **Connecting**.
2. The app scans for ~15 seconds for devices advertising the H59/NUS service
   (`6e40fff0…`). It automatically picks the device with the strongest signal;
   there is **no device list and no name filter** in this build.
3. On connect the app sets the band clock, requests battery level and today's
   steps, then starts live heart-rate streaming.
4. The label becomes **Connected** (or **Disconnect** on the Band tab) and the
   connection pip on the Band tab turns green.

If it fails, a toast appears: **"No band found — showing saved data"**,
**"Scan failed: …"** or **"Connect failed: …"**. Saved data stays visible. See
§13.

### 3.2 Disconnect

Tap **Connected** on Today or **Disconnect** on the Band tab. Live HR streaming
stops first, then the BLE link is closed.

### 3.3 Sync

Tap **Sync** on Today, Insights, Band or the Vitals/Sleep detail screens, or
**Sync now** on the Data screen **[PARTIAL]**.

- The label changes to **Syncing**.
- The app stops live HR, binds the bulk channel, then requests HR history,
  steps, sleep history and SpO₂ history.
- On success: a toast reports how many NUS history families actually arrived
  (e.g. **"4/5 NUS history families received this sync"**), the last-sync
  timestamp updates, and the snapshot is saved locally.
- On failure: toast **"Sync failed — showing saved data"**; cached values stay
  on screen.

### 3.4 Find the band

**Track → Explore → Find band.** Tap **Find band** for a pulsing-ring animation
and a phone haptic. The message says *"Locate signal sent to the band"* when
connected, but in this build no locate frame is actually sent from this screen
**[PARTIAL]**. The phone vibration is real. A verified locate frame exists in the
device-control layer but is not wired to the transport in this build.

---

## 4. The five tabs

### 4.1 Today

The home screen. Its top-right nav action row holds **Connect / Connected /
Connecting** followed by **Sync / Syncing**.

- **Favorites** — four tinted cards in a 2×2 grid. Tap any card to open its
  metric detail screen.
  - **Heart rate** — current bpm, resting HR, small sparkline.
  - **Steps** — today's steps against your daily goal, weekly sparkline.
  - **Sleep** — last night's duration.
  - **Battery** — band charge %, with "charging" when applicable.
  - The small **Edit** label in the section header is decorative in this build
    **[STUB]**.
- **Highlights** — a plain-language headline (for example *"A good night of
  sleep"*) plus a 7-day step bar chart with a goal line and day letters.
- **Quick actions**
  - **Insights** — switches to the Insights tab.
  - **Reminders** — switches to the Settings tab.
  - **Focus** — opens a dialog describing a 25-minute focus session; **Start**
    only shows a "Focus session started" toast **[STUB — no timer and no
    silencing is implemented]**.
  - **Workout** — shows a "Workout saved" toast **[STUB — no entry is recorded]**.
- A centred footer shows the last-sync time, e.g. *"Synced 12 min ago"* or
  *"Never synced"*.

### 4.2 Insights

Top-right nav action: **Sync**.

- **Metric segmented control**: Heart / Steps / Sleep / SpO₂.
- **Range segmented control**: D / W / M. **[PARTIAL — the control changes the
  x-axis labels, but the underlying series is the same stored data; there is no
  separate day/week/month aggregation.]**
- A trend chart, a big average figure, and a **Statistics** section with
  Average, Highest, Lowest and Total.
- An **Insight** card with a generic plain-language sentence.
- **Intelligence → AI health report** — opens the opt-in AI report dialog (§10).
  Shows *"Analysing…"* while running.
- Note: when a series is empty, the Heart and SpO₂ charts fall back to fixed
  placeholder series so the chart is not blank. These are **not real readings**
  and must not be interpreted as data.

### 4.3 Track

Three groups:

- **Add data** — Workout, Sleep, Water, Mindfulness. All four currently do the
  same thing: show a "Workout saved" toast **[STUB — no entries are stored]**.
- **Recent entries** — illustrative rows (Evening walk, Sleep, Resting heart
  rate). The Sleep and resting-HR values come from the store; the walk row is a
  fixed example.
- **Explore** — pushes dedicated screens:
  - **Sleep detail** (§9)
  - **Sport** (§8)
  - **Activity rings**
  - **Alarms**
  - **All vitals**
  - **Find band** (§3.4)
  - **Data & sync** (§11)

**Activity rings** shows Move = steps vs your daily goal, Exercise = active
minutes vs a 30-minute target, Stand = `—` (the band does not report stand
hours). Calories are never invented.

### 4.4 Band

- Top-right nav action: **Sync**.
- Status card: band name, connection pip, battery ring, and a text line
  (*"Charging now"*, *"Battery reported by the band"* or *"Waiting for battery
  level"*), plus the **Connect band / Disconnect** button.
- **Device information**: Firmware, Connection (Active/Inactive), Charge.
  Firmware stays `—` in this build; it is not read from the band **[PARTIAL]**.
- **What the band does**: live heart rate, silent haptics, on-device privacy.
- Footer: *"H59 is screenless. Every reading and control lives here on your
  phone."*

### 4.5 Settings

- Profile header (a fixed name "Krish" and "Personal health profile").
- **Band**
  - **Daily step goal** — slider, 1,000–30,000 steps. Persisted.
  - **Auto sync** — switch, *"Sync when the band reconnects"*. Persisted.
    **[STUB — the preference is stored but does not trigger syncing; sync is
    manual.]**
  - **Heart rate alerts** — switch, *"Notify me outside my usual range"*.
    Persisted. **[STUB — no alert notification is generated.]**
  - **Haptics** — switch, *"Soft taps on actions"*. **[WORKS — controls the
    phone's `selectionClick` haptic on taps.]**
- **Notifications**
  - **Reminders** — switch, *"Gentle movement nudges"*. Persisted.
    **[STUB — no nudges are scheduled.]**
  - **Quiet hours** — switch, *"Pause nudges overnight"*. Persisted.
    **[STUB — no scheduling; DND state is read natively to suppress haptics on
    Android, see §7.]**
- **Appearance** — segmented control: System / Light / Dark. Default is Light.
  (Known quirk: selecting System reverts to Light after a restart — see §16.)
- **Privacy**
  - **On-device processing** — informational row.
  - **Replay setup** — shows the welcome flow again.
- **About** — Version `1.0.0`, Firmware (same value as the Band tab).
- **Advanced**
  - **Device settings** — intervals, reminders, power, calibration (§12.1).
  - **AI insights** — opt-in Gemini 3 report (§10).
  - **Data management** — export, import, AI report history (§11).
  - **Device control** — OTA, watchfaces, music, camera, power (§12.2).
  - **Notification access** — opens the system notification-access settings
    page on Android **[WORKS]**; does nothing on iOS.
  - **Permissions guide** — the seven-item explainer from §2.

---

## 5. Pushed screens — health and activity

### 5.1 Metric detail

Opened by tapping a Favorites card on Today. Shows the current value and unit,
a full-width trend chart, and a **Details** section: Source (`H59 Band`), Last
sync and Records. The Battery detail chart uses a fixed placeholder series
**[PARTIAL — not a real battery history]**.

### 5.2 All vitals

A scrollable pill selector with nine metrics: Heart rate, SpO₂, Blood pressure,
Stress, HRV, Temperature, Body battery, UV, Glucose.

- Only **Heart rate** and **SpO₂** have values from the store [PARTIAL].
- The other seven show `—`. For HRV, a raw RRI millisecond value is shown when
  available, clearly labelled *"not an HRV score"*.
- Trend, Details (source, last sync, records, measurement) and a disclaimer on
  BP, temperature and glucose: *"Reference only — this band is not a medical
  device."*

### 5.3 Sleep

See §9.

### 5.4 Sport

See §8.

### 5.5 Alarms

Add, edit and delete alarms stored **on this phone only** **[STUB — they are
not written to the band]**.

- Tap **Add** (top right) or **Add alarm** to open the editor.
- Editor: hour picker (0–23), minute picker (0–59), seven day-of-week toggle
  buttons (M…S), an **Enabled** switch, and **Save / Cancel / Delete**.
- Repeat labels: Once, Every day, Weekdays, Weekends, or a list of days.
- Footer: *"Alarms are held on this phone in this build. Writing them to the
  band requires the connected device protocol."*

A separate, partially working alarm frame builder is available under
**Device control → Reminders** (§12.2).

---

## 6. Haptics, notifications and calls

### 6.1 Phone haptics **[WORKS]**

The **Haptics** switch in Settings → Band controls a short `selectionClick`
vibration on meaningful taps throughout the app. Find band also fires the phone
haptic.

### 6.2 Band haptics from notifications, calls and SMS **[PARTIAL / STUB]**

The Android app contains a native capture bridge that is deliberately
privacy-safe:

- An Android **notification listener** detects that an alert arrived and emits
  only metadata (kind, category label, timestamp, DND state) — **never the
  notification text, title or raw package name**.
- A **phone-state receiver** detects ringing / offhook / idle state — it never
  reads the caller number.
- An **SMS receiver** only checks that an SMS event occurred; it never reads
  message text.
- Only a constant payload (`"h59"`) is defined for the band's haptic bridge.

**Important:** the app installs `QrBandHapticBridge`, which calls the vendor
SDK's `MessPushUtil.pushMsg` with the constant payload. On-wrist delivery has
not yet been observed in a hardware session, so the app reports
**"Notification received — band buzz not confirmed"** rather than claiming a
buzz happened. **[IMPLEMENTED, DELIVERY UNVERIFIED]**

Other honest limitations:

- **Answering or rejecting a call from the band is not implemented.**
- Runtime permission requests for phone, SMS and posting notifications are
  **not wired into the Dart UI** in this build. Notification access is the only
  permission you can open from the app (Settings → Advanced → Notification
  access). Grant runtime permissions in Android Settings if the system asks.
- Android work profiles ignore notification listeners; OEM "sleeping app"
  policies (e.g. Samsung One UI) can stop capture. Battery-optimisation
  exemption is not wired.
- iOS has no general notification-listener equivalent; this feature is
  Android-only.

### 6.3 Do not disturb

The native listener reads the phone's DND state (`dnd` in the metadata event)
and suppresses haptics while DND is active. The **Quiet hours** switch in
Settings is a separate, unwired preference.

---

## 7. Sport tracking

Two entry points:

- **Today → Quick actions → Workout** — currently only a toast **[STUB]**.
- **Track → Explore → Sport** — the real session screen **[PARTIAL]**.

On the **Sport** screen:

1. **Session** — shows a large elapsed timer and a status line
   (*Ready / Recording / Finished · <sport>*).
2. **Start session** / **Stop session** — the timer uses the phone clock and is
   real. Stopping shows a summary and a "Workout stopped" toast.
3. **Setup → Sport type** — opens a picker with **all 176 coded sport IDs**
   (Walk, Run, Cycling, Swimming, Yoga, …), shown as `id · label`.
4. **GPS** — fixed row: *"No fix"*, *"Phone location tracking is not enabled in
   this build"* **[STUB]**.
5. **Heart rate** — live bpm while connected.
6. **Summary / Recorded values** — Duration is real; **Distance, Calories,
   Steps and Route are `—`**.

Footnote: *"Elapsed time comes from the phone clock and is real. Distance,
calories, steps and route stay blank until a sensor or GPS source is
connected."*

---

## 8. Sleep

Opened from **Track → Explore → Sleep detail** (or via the Sleep card on Today,
which opens the simpler metric detail screen).

- When more than one night is stored, a pill selector across the top chooses
  the night (e.g. "Mon 23").
- A large duration figure and the night's start/end times.
- A stacked colour timeline bar for deep / light / REM, with a legend.
- **Stages**: Light (derived as total − deep − REM), Deep, REM, Awake (`—`,
  *"Not reported by this band"*), Total.
- **Quality**: Efficiency and Sleep score are `—` with explanatory subtitles
  **[STUB — the band does not report awake time and no score is derived]**.
- **Naps**: *"No naps recorded"* and an **Add nap** button. With no callback
  wired, it shows a dialog saying manual nap logging is not connected to the
  band protocol in this build **[STUB]**.

---

## 9. AI report (opt-in)

Two places offer an AI report. **Nothing is sent unless you explicitly opt in.**

1. **Insights → Intelligence → AI health report.** Tapping this is the opt-in.
   It builds a short summary from stored aggregates — 7-day average steps,
   steps today, resting and current HR, SpO₂, last sleep duration, battery —
   and sends it to Google Gemini. A dialog shows either a headline plus
   suggestions, or **AI unavailable** with a message. This report is *not*
   saved to history.
2. **Settings → Advanced → AI insights.** A dedicated screen with an
   **Enable AI insights** switch, a **Generate report / Enable & generate**
   button, and a Report section containing a headline, full analysis, numbered
   suggestions and a generation timestamp. Failure states are shown inline.

Privacy controls shown on the AI screen:

- *What is sent*: **Aggregated** — only aggregated numbers, no raw sensor
  samples.
- *Where it is processed*: **On request** — a report is generated only when you
  tap the button; there is no background analysis.
- Footer: AI output is general wellbeing information, **not a diagnosis or
  medical advice**.

Failure messages you may see: *"AI unavailable — check API key"* (missing,
invalid or unauthorised key), *"model not found"*, *"too many requests"*,
*"Gemini is busy"*, *"no network connection"*, or *"AI analysis cancelled"*.

> **Current build note:** the API key shipped with the project is rejected by
> Google (`API_KEY_INVALID`). The app degrades gracefully and shows the
> "check API key" message. A valid key must be supplied at build time
> (`--dart-define=GEMINI_API_KEY=…`) with the Generative Language API enabled
> and billing active. A valid key can be entered in Settings → Advanced → Data
> management → **Gemini API key**; it is stored on this device only.

**AI report history** (Settings → Advanced → Data management) is populated by
both generation paths and cached under `h59.aiReports`, so it survives a restart.
Reports can be opened or cleared there. Generation still needs a valid key.

---

## 10. Export and import

### 10.1 Settings → Advanced → Data management **[PARTIAL]**

- **Export → Export JSON** / **Export CSV** — generates a versioned document
  (schema version 1, marker `h59.health-export`, UTC timestamps) and shows an
  *"Export ready"* dialog with the filename and a preview of the first 240
  characters. CSV contains `steps`, `hr` and `sleep` sections. The export is
  copied to the clipboard so it can be pasted into a file or another app.
- **Import → Import JSON** — opens a dialog where you paste a previously
  exported JSON document. The strict parser checks the marker and schema,
  skips invalid individual records with warnings, and never invents values.
  It reports e.g. *"Imported 7 days, 60 HR samples, 7 sleep sessions"*. The
  imported data replaces the visible vitals immediately and is persisted.
- **AI report history** — list of saved reports (§9), with a **Clear saved AI
  reports** button.
- **Privacy** section repeats: opt-in only, aggregated data only, exports and
  reports stay local unless you share them.

### 10.2 Track → Explore → Data & sync **[PARTIAL]**

- **Sync** section: last sync, **Auto sync** switch, incremental cursor `—`,
  pending changes `—`, **Sync now** button.
- **History** rows � *Export history* and *Import history* open Data management (�10.1).
- **Retention** � Forever / 1 year / 90 days; the choice is persisted and the cache is pruned at startup and on change.
- **Integrations** � **Health Connect** has a working opt-in Export button (write-only, device-unverified); **Strava** still reports "not configured in this build".

---

## 11. Device controls

There are two different screens. Device control writes real frames when a band
is connected; device settings is mostly a local surface with some verified
frames (alarm, time format, find band). There is no band-side acknowledgement
for these opcodes, so a successful toast means "GATT write accepted".

### 11.1 Settings → Advanced → Device settings **[PARTIAL / STUB]**

A local-only settings surface. Everything shown here is held in the screen's
memory; the footer says *"Controls are local in this build. Values are not
written to the band until the device protocol is connected."*

- **Heart rate** — measurement-interval slider (1–60 s), High/Low alert values
  `—`, **Heart rate alerts** switch (bound to the persisted preference).
- **Reminders** — Sedentary switch + sit-interval slider (15–180 min), Drink
  switch, Drink times `—`.
- **Display** — brightness slider, 12/24-hour time-format segmented control,
  "24-hour clock on band" switch.
- **Touch & gestures** — Button action picker (None, Raise to wake, Flashlight,
  Start workout, Find phone), Strength `—`.
- **Calibration** — opens a dialog: *"Wear calibration needs the band protocol
  and a connected device. Nothing was changed."* **[STUB]**
- **Power** — Battery saver switch; Reboot band, Shut down, Close Bluetooth all
  ask for confirmation then report *"<action> is not available in this build"*
  **[STUB]**.
- **Factory reset** — confirmation dialog explicitly says *"No reset is
  performed in this build"* **[STUB]**.

### 11.2 Settings → Advanced → Device control **[PARTIAL]**

This screen builds real protocol frames from recovered command keys. `AppShell`
supplies an `onCommand` callback that calls `store.sendRaw`, so connected rows
write to the band; a "Sent:" toast appears only when the GATT write was
accepted. Rows still labelled "not available in this build" are genuine stubs.

Groups: **Clock & display** (set band time, 24-hour clock, brightness),
**Locate & media** (find band, camera shutter, music enable/play-pause/next/
previous/volume), **Notifications** (Allow message text opt-in, message field,
Push SMS alert), **Reminders** (set/clear alarm slot 1, sedentary, drink),
**Heart rate** (sampling interval, high/low alerts 50–120 bpm), **Touch &
gestures**, **Weather & contacts**, **Firmware update (OTA)**, **Watchfaces**,
**Power**.

Honesty rules implemented here:

- Message text is only encoded after **Allow message text** is on; contacts
  only after **Allow contact sync** is on, and quick-SMS text has its own
  opt-in. Nothing is encoded silently.
- **Power off** is a **[STUB]**: no wire opcode was recovered; the dialog says
  nothing will be sent.
- **OTA** uses a stub platform: starting it reports *"not yet connected — the
  vendor DFU MethodChannel is not wired"*. There is a 30% battery guard in the
  manager. **[STUB]**
- **Watchfaces** uses a stub platform: *"not yet connected — watchface files
  need the vendor MethodChannel"*. **[STUB]**
- Weather and contacts payload layouts are **inferred** from the vendor SDK and
  need one device-in-the-loop capture before being trusted. Reboot, factory
  reset, find band, alarms and HR interval use verified frames.

---

## 12. Troubleshooting

**No band found.** The app scans for about 15 seconds and looks for the H59
NUS service. It auto-selects the strongest signal; there is no list to choose
from.

- Keep the band within a metre, charged and not asleep.
- Move other H59 bands / BLE devices away so the strongest signal is yours.
- Tap **Connect** again. The toast *"No band found — showing saved data"* means
  cached readings remain on screen; nothing is lost.

**Bluetooth is off or permission missing.** You will see *"Scan failed: …"*.

- Turn on Bluetooth.
- On Android 12+, grant **Nearby devices** (Bluetooth scan/connect) to H59 in
  Android Settings. The app does not show its own runtime-permission dialogs in
  this build.
- BLE is required hardware (`android.hardware.bluetooth_le`). On iOS the same
  connect flow applies but there is no notification bridge.

**Permissions / notification access.**

- The onboarding permission page and the Permissions guide are **explanatory
  only**; they do not request OS permissions.
- To let alerts reach the phone-side bridge, use
  **Settings → Advanced → Notification access**, which opens the system
  notification-access page for H59. This is a special-access setting, not a
  normal runtime permission.
- Phone/SMS/post-notification runtime grants are not requested by the app UI in
  this build; grant them in Android Settings if needed.
- Denying optional permissions only disables those features. Work profiles and
  OEM battery policies can block the listener.

**Sync failures.** *"Sync failed — showing saved data"*.

- Check that the Band tab shows **Connected**; reconnect if needed.
- Keep the band close and charged during sync. Sync temporarily stops live HR
  before requesting bulk data; a dropped link interrupts it.
- Tap **Sync** again. The previous snapshot stays visible throughout.

**AI unavailable.** Check the message: for key/permission errors supply a
valid GEMINI_API_KEY with billing enabled; for model errors try another Gemini
3 model; for "no network" check connectivity. See §9.

**Empty charts or dashes.** With no band connected and no cached data, values
are honest `—` dashes. A few charts (Insights Heart/SpO₂, Battery detail) use
fixed placeholder series to avoid a blank graph — these are not readings (§4.2,
§5.1).

**App sleeps in the background (Android).** Samsung One UI may stop the process.
Battery-optimisation exemption is not wired; if capture stops, reopen the app.

---

## 13. Privacy statement — what leaves the phone

**Stays on the phone by default**

- All health data (heart rate, steps, sleep, SpO₂, battery, last-sync time) —
  stored locally in `SharedPreferences` under `h59.health` after each sync.
- All settings (step goal, haptics, auto sync, sync interval, retention, HR
  alerts, reminders, quiet hours, onboarded flag) under `h59.settings`.
- Exports are generated locally and copied to the clipboard on request. AI
  reports are cached under `h59.aiReports` and survive a restart.
- Notification text, SMS text and caller numbers are **never read into the
  app's data model**. The SMS receiver only checks for the presence of the
  `"pdus"` extra; the call receiver never reads `EXTRA_INCOMING_NUMBER`; the
  listener never reads titles or bodies. The only payload defined for the band
  haptic bridge is the constant `"h59"`.

**Leaves the phone only when you opt in**

- The **AI report** sends a short string of *aggregated* numbers (average/today
  steps, resting and current HR, SpO₂, last sleep duration, battery) to Google's
  Generative Language API over HTTPS, with the API key in the `x-goog-api-key`
  header. No raw sensor samples, device identifiers or profile fields are
  sent. There is no background or automatic analysis.
- Exports leave the phone **only if you share the generated text yourself**;
  the app does not upload or transmit them.
- Strava, social, cloud sync and other integrations are stubs and transmit nothing; Health Connect export runs only when you tap Export.
  and transmit nothing.

**Permissions declared by the app (Android manifest):** Bluetooth
scan/connect/advertise, fine and coarse location plus foreground-service location for GPS tracking, POST_NOTIFICATIONS
(	he app's own notifications), READ_PHONE_STATE, RECEIVE_SMS, SEND_SMS,
ACCESS_NOTIFICATION_POLICY, VIBRATE, RECEIVE_BOOT_COMPLETED. It deliberately
does **not** declare READ_SMS, READ_CALL_LOG or CALL_PHONE.

Data cannot be recovered by H59 support from this build; there is no account or
server component for health data.

---

## 14. Known limitations and stubs (honest list)

1. **Band haptics** from notifications / calls / SMS are wired to the vendor SDK with a constant payload, but on-wrist delivery is not yet verified; the app says "band buzz not confirmed". Answer/reject call from band is not implemented.
2. **Onboarding "Scanning for H59�"** is an informational step; discovery runs from the Band tab.
3. **Auto sync** pulls history periodically while connected. Reminders, Quiet hours and HR alerts are persisted switches without notification enforcement.
4. **Sport** is a local stopwatch that writes a real WorkoutLog entry; it has no band or GPS metrics.
5. **Sleep** stage bars are the band's recorded sequence. Awake minutes and efficiency appear when reported; sleep score is not. Naps are logged manually in Track.
6. **Vitals**: HR, SpO2, BP, stress and HRV have real readings; temperature, body battery, UV and glucose show `�`. RRI is shown raw, not an HRV score.
7. **Alarms** are written to the band when connected; offline alarms are shown on the phone only and are labelled as such.
8. **Device settings controls** (brightness, intervals, display, touch, power, calibration, factory reset) are local/stub; power off has no recovered wire opcode.
9. **Device control** writes real frames when connected, but these opcodes have no band-side acknowledgement. OTA/watchface bridges are registered and fail closed until verified; weather and contacts payloads are inferred.
10. **Export** copies JSON/CSV to the clipboard; **Import** applies and persists the data; **AI report history** is durable.
11. **Health Connect** export is implemented but device-unverified; **Strava** is a "Not connected" stub. ECG, GPS runs, Strava, OTA/watchface marketplace, meetings, prayer/Quran/social, and call answer/reject are **not implemented**.
12. **AI** needs a valid, billable GEMINI_API_KEY; the provided key is rejected. Both generation paths save their report to durable history.
13. **Firmware** is not read from the band and remains `�`.
14. **Sync** reports how many NUS history families actually arrived instead of claiming blanket success; the bc (SpO2/sleep) families arrive on a separate channel.
15. **Discovery** matches the band's `H59_*` advertised name or the bound MAC, with auto-reconnect on launch.
16. The interface is always a white canvas with black text; colour is reserved for health data. There is no appearance setting.
17. Empty charts show `�` or "No data yet"; no placeholder series are fabricated.
18. A real-device hardware pass is recorded in `HARDWARE_GATE.md`; live optical HR lock, spot medians, haptics and OTA remain unverified.

---

## 15. Quick reference — where to find things

| Task | Where |
|---|---|
| Connect / disconnect | Today (top-right) or Band tab |
| Sync | Today, Insights, Band, Vitals/Sleep detail, Data & sync |
| Change step goal, haptics, HR alerts | Settings → Band |
| Appearance (System/Light/Dark) | Settings → Appearance |
| Notification access | Settings → Advanced → Notification access |
| Permission explanations | Settings → Advanced → Permissions guide |
| Replay welcome flow | Settings → Privacy → Replay setup |
| Sleep stages | Track → Explore → Sleep detail |
| 176 sport modes / session timer | Track → Explore → Sport |
| Activity rings | Track → Explore → Activity rings |
| Alarms (local) | Track → Explore → Alarms |
| All vitals | Track → Explore → All vitals |
| Find band | Track → Explore → Find band |
| Export / import | Settings → Advanced → Data management |
| AI report | Insights → Intelligence, or Settings → Advanced → AI insights |
| Device settings (local) | Settings → Advanced → Device settings |
| Device control / OTA / watchfaces | Settings → Advanced → Device control |
| Health Connect (wired, unverified) / Strava (stub) | Track → Explore → Data & sync |
