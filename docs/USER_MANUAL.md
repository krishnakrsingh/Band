# User manual — current state (26 Nov 2026)

> **07 Dec 2026:** the slop audit removed watch-only and generic-phone features
> (watchfaces/OTA, brightness/camera/music/weather/contacts, ECG, phone-GPS runs,
> Health Connect, band file transfer) and merged Data management into the Data
> screen. Entries below that describe them are historical; see HANDOVER.md and
> REALNESS.md for the current state.


This manual describes what the shipped UI actually does. Labels mean:

- **[WORKS]** — implemented in code and unit/widget-tested or trivially local.
- **[PARTIAL]** — implemented, but a dependency or hardware behaviour is still
  unverified; see [HARDWARE_GATE.md](HARDWARE_GATE.md) for the real evidence.
- **[NOT IMPLEMENTED]** — the UI deliberately says it cannot do the thing.

A white canvas with black text/buttons is enforced in `lib/main.dart:64-87`;
colour appears only on health data (`lib/ui.dart:8-9`).

## First run

**[WORKS] Onboarding** — four pages (intro, permissions, find band, ready) with
Skip/Continue/Get started (`lib/onboarding.dart:25-65,72-127`). The completion
flag is persisted and gates the app shell (`lib/main.dart:88-93`,
`lib/persistence.dart:289,314`). "Replay setup" in Settings restores the flow
(`lib/screens.dart:1257-1263`).

## Today tab

**[WORKS] Reading the day** — steps, HR, sleep, battery, weekly step bars with
a dashed goal line, and a weekly highlight (`lib/screens.dart:36-95,237`;
`lib/ui.dart:549-610`). Missing data renders as `—`, never a fabricated value
(`lib/screens.dart:14-15`). A cached HR is labelled "latest recorded"; only a
real optical lock from the transport may say "live"
(`lib/screens.dart:65-77`, `lib/ble.dart:22-45`).

**[PARTIAL] Connect / Sync** — Connect scans unfiltered and selects by
advertised name or bound MAC (`lib/ble.dart:253-374`); Sync pulls all history
families and restarts live HR afterwards (`lib/ble.dart:542-575`). The toast
reports how many NUS families actually arrived (`lib/ble.dart:582-598`).
Connection, history decode, steps, sleep, battery and live HR are
hardware-verified (`docs/HARDWARE_GATE.md`). If the link drops after a real
session with the bound band, the app auto-reconnects with exponential backoff
(5 s → 10 s → 20 s → 40 s → 60 s cap, `ReconnectBackoff` in `lib/ble.dart`)
and toasts "Band disconnected — retrying in N s"; a manual Disconnect or
Unbind disables it. Auto-reconnect is policy-tested
(`test/reconnect_backoff_test.dart`) but the on-air retry loop itself has not
been watched on hardware (phone dropped off USB mid-session).

**[WORKS] Focus timer** — a local 25-minute countdown with Start/Stop; it
explicitly says it does not mute notifications or control the band
(`lib/main.dart:218-288`).

**[WORKS] Metric detail** — tapping a metric opens `DetailScreen` with one bar
per real sample and honest empty state (`lib/main.dart:147-153`,
`lib/screens.dart:1369-1450`). Battery has no history: the screen says so
(`lib/screens.dart:1415-1419,1440-1444`).

## Insights tab

**[WORKS] Sampled-metric charts** — HR, SpO₂, stress, HRV etc. use `BarChart`,
one bar per real reading, with D/W/M segmentation, average/high/low statistics
and a count-based insight line (`lib/screens.dart:506-561`, `lib/features.dart:446-459`).
HR/SpO₂/stress/HRV bars come from real history slots (`lib/store.dart:270-287`).

**[PARTIAL] AI health report** — the opt-in switch is off by default
(`lib/features.dart:2725-2735`). Generate uses the aggregated 7-day + older
summary (`lib/features.dart:2677-2681`) and saves a returned report to durable
history (`lib/features.dart:2692-2699`, `lib/data_features.dart:667-757`).
Requires a valid Gemini API key configured as described in the README
(`lib/ai.dart:315-327`); without it, the UI reports unavailability rather than
a made-up report (`lib/ai.dart:98-121`).

## Track tab

**[REMOVED 06 Dec 2026] Manual logging** — the old add-workout/water/sleep/
mindfulness dialogs and "Recent entries" list are deleted together with
`lib/logging.dart`. The tab is now read-only and band-derived: today's
steps/distance/calories/active minutes, heart rate (latest + today's real
range + resting) and last night's sleep, plus Explore shortcuts. There is
deliberately no way to type a health value into the app.

**[PARTIAL] Sport screen** — all 176 vendor sport types and start/stop UI exist
(`lib/features.dart:932-1128`), but the GPS hook is labelled "GPS placeholder"
(`lib/features.dart:1339`).

## Band tab

**[PARTIAL] Device status and control** — advertised name, connection state,
battery ring, firmware, last error, and Connect/Disconnect/Sync buttons are
real (`lib/screens.dart:990-1106`). The "silent haptics" description is a
feature statement, not proof: the native SMS/call/notification bridge exists
(`lib/push.dart:171-180`) but on-wrist buzzing has not been observed
(`docs/HARDWARE_GATE.md:52,100`).

## Settings tab

**[WORKS] Settings** — step goal slider, auto sync, HR alerts (in-app toast +
alert stream, no native notification plugin), haptics, reminders, quiet hours,
replay onboarding, version/firmware rows and Advanced entry points
(`lib/screens.dart:1151-1325`, `lib/store.dart:412-496`). Values are persisted
(`lib/persistence.dart:302-319`).

Advanced destinations (`lib/main.dart:155-212`):

- **[WORKS] Device settings** — intervals, reminders, power/calibration rows
  (`lib/features.dart:1905-2221`).
- **[PARTIAL] Vitals detail** — history and charts; "Measure … now" is
  capability-gated and returns only real samples
  (`lib/features.dart:317-479`, `lib/ble.dart:649-698`). Spot measurements are
  unverified on hardware (`docs/HARDWARE_GATE.md:48,99`).
- **[WORKS] Sleep detail** — stage bars from the real `0x27` slices, with day
  navigation (`lib/features.dart:570-929`). Decode is hardware-verified
  (`docs/HARDWARE_GATE.md:45,69-71`).
- **[PARTIAL] Alarms** — five slots; writes the verified `0x23` frame only when
  connected, otherwise says "Shown here only — connect the band to write it"
  (`lib/features.dart:1387-1470`; `docs/HARDWARE_GATE.md:92-93`).
- **[PARTIAL] Find band** — sends the recovered `0x50` locate frame and reports
  "Locate signal sent" only on GATT-write acceptance; disconnected runs only
  fire the phone haptic (`lib/features.dart:1750-1763`, `lib/device_features.dart:58-60`).
- **[PARTIAL] Activity rings** — Move/Exercise come from steps and active
  minutes; Stand stays blank because the band does not report stand hours
  (`lib/features.dart:2852-2993`).
- **[PARTIAL] Device control** — OTA and watchface operations use the native
  plugins registered in `MainActivity.kt:19-26` with explicit progress and
  cancellation; the Dart stubs refuse to guess when native is absent
  (`lib/device_features.dart:627-661,995-1016`). Neither has been run against a
  charged band (`docs/HARDWARE_GATE.md:53,101`).
- **[PARTIAL] GPS tracking** — user-started foreground service preferred, with
  a "Dart-only (no background)" fallback label; permission denial fails closed
  (`lib/gps_tracking.dart:12-56,214-299`, `android/app/src/main/kotlin/com/h59/h59/gps/GpsForegroundService.kt:28`).
- **[WORKS] Data management** — export/import JSON and report history
  (`lib/data_features.dart:768-1050`); export copies a filename + payload to
  the clipboard and import accepts pasted JSON (`lib/main.dart:187-199`).
- **[PARTIAL] Health Connect** — explicit "Export to Health Connect" only;
  write-only, no reads (`lib/features.dart:2252-2282`,
  `lib/health_connect.dart:377-492`).
- **[NOT IMPLEMENTED] Strava** — the row says "Not connected" and the button
  says sign-in is not configured (`lib/features.dart:2528-2546`).
- **[NOT IMPLEMENTED] ECG acquisition** — the guide screens exist and explain
  prerequisites, but the default start/stop callback throws
  `UnsupportedError('ECG unavailable on this band/firmware')`
  (`lib/ecg.dart:54-55,251-284`, reached from `lib/features.dart:521-527`).
- **[WORKS] Permissions guide** — explains Bluetooth, notifications, calls and
  location (`lib/features.dart:3058-3072`).

## Privacy notes

Notification/call/SMS bridging sends only a type byte and a constant payload —
no message text, caller numbers or package names (`lib/push.dart:6-7,28-32`).
Health data stays on-device unless the user explicitly exports it or enables
the Gemini report (`lib/features.dart:2564-2569`, `lib/ai.dart:231-235`).
