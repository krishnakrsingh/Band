# H59 — Flows & Features

Companion app for the H59 screenless fitness band.
Platform: Flutter. UI: Apple-inspired Cupertino. Target: Samsung Galaxy S25 (Android 17) and iOS.

---

## 1. Product principles

1. **The phone is the screen.** The band has no display — every reading, control and
   confirmation must be legible here.
2. **Honest data.** Never invent a value. When no reading exists, show a muted dash,
   not a fake number. Demo data is only for UI development and is clearly a stub.
3. **Quiet by default.** Accent colour is used for meaning (selection, status, trend),
   never as decoration. No ads, no banners, no gamified streaks.
4. **Fast to the value.** Connecting and syncing are one tap away from the first screen.
5. **Private.** Notification text is processed on-device; it never leaves the phone.

---

## 2. User flows

### Flow A — First launch / onboarding
```
Launch
  → Welcome (what the band does: HR, steps, sleep, haptics)
  → Permissions (Bluetooth scan/connect; notification access — optional)
  → Discovery (scan for H59, show signal/name)
  → Connect (pair, read firmware + battery)
  → Done (Today dashboard populated)
```
Exit points: "Not now" skips notification access; connection can be retried.
Re-entry: Settings → Replay setup.

### Flow B — Daily connect & sync
```
Open app (Today)
  → tap Connect  → BLE scan → connect → read live HR + battery
  → tap Sync     → pull HR history, daily steps, sleep sessions
  → Today cards and charts refresh → "Synced x min ago"
```
Failure: toast "Sync failed — showing saved data". Cached data stays visible.

### Flow C — Review today
```
Today
  → Favorites: heart rate, steps, sleep, battery (2×2 tinted cards)
  → Highlights: plain-language headline + weekly step chart
  → tap a card → metric detail (chart, stats, source, last sync)
```

### Flow D — Explore trends
```
Insights
  → choose metric: Heart rate / Steps / Sleep / SpO₂
  → choose range: Day / Week / Month
  → chart + Average / Highest / Lowest / Total
  → read contextual insight
```

### Flow E — Log an entry
```
Track → Add data
  → Workout / Sleep / Water / Mindfulness
  → entry appears in Recent entries
```

### Flow F — Configure the band
```
Settings → Band
  → set daily step goal (slider)
  → auto sync, HR alerts, haptics (switches)
Settings → Notifications
  → reminders, quiet hours
Settings → Appearance
  → System / Light / Dark
```

### Flow G — Find the band
```
Band → Connect band
  → connected → optional "Find band" haptic burst
  → battery ring, firmware, connection state visible
```

### Flow H — Alert handling
```
Band reports HR outside configured range (when HR alerts on)
  → local notification with reading
  → tap notification → open metric detail
```

---

## 3. Feature inventory

### Onboarding
- 4-step guided flow with progress indicator.
- Bluetooth permission explanation and request.
- Optional notification-access request with clear "why we ask".
- Device discovery with name and signal strength.
- "Not now" escape hatch; replayable from Settings.

### Today
- Nav-bar actions: Connect / Connected, Sync / Syncing.
- Four pinned metric tiles: heart rate, steps, sleep, battery.
- Mini sparklines inside tiles.
- Highlights headline + 7-day step bar chart with goal line.
- Quick actions: Insights, Reminders, Focus, Workout.
- Last-sync timestamp.

### Insights
- Metric segmented control (4 metrics).
- Range segmented control (Day / Week / Month).
- Smooth trend chart with gradient fill.
- Statistics: average, high, low, total.
- Contextual, plain-language insight card.

### Track
- Log: Workout, Sleep, Water, Mindfulness.
- Recent entries list with values.

### Band
- Status card: name, connection pip, battery ring.
- Primary Connect / Disconnect action.
- Device information: firmware, connection, charge.
- Capabilities: live HR, silent haptics, on-device privacy.

### Settings
- Profile header.
- Band: step-goal slider, auto sync, HR alerts, haptics.
- Notifications: reminders, quiet hours.
- Appearance: System / Light / Dark.
- Privacy: on-device processing note, replay setup.
- About: version, firmware.

### Metric detail
- Large current value with unit.
- Full-width trend chart.
- Details: source, last sync, record count.

---

## 4. Status of features

| Feature | UI | Real hardware |
|---|---|---|
| Onboarding flow | Built | Needs BLE wiring |
| Today dashboard | Built | Demo data; needs BLE wiring |
| Insights | Built | Demo data; needs BLE wiring |
| Track | Built | Local stub |
| Band screen | Built | Demo battery; needs BLE wiring |
| Settings | Built | Persisted in memory only |
| Detail screens | Built | Demo data |
| **BLE transport (NUS/SPP)** | — | **Not ported yet** |
| **Notification bridge** | — | **Not ported yet** |

The UI layer is intentionally transport-agnostic: wiring the real band
does not require changing any screen.

---

## 4b. Reverse-engineered competitor feature map (features only — UI deliberately not referenced)

Source: installed APK `com.qcwireless.qcwatch` pulled from the real phone (93.8 MB).
Method: static analysis of DEX strings, manifest components and Room database
schema. No UI reference was used.

### Health data types (Room tables found)
`heart_rate_detail`, `hrv_detail`, `hrv_manual`, `manual_heart_entity`,
`blood_oxygen`, `blood_oxygen_manual`, `blood_pressure`, `blood_pressure_manual`,
`blood_sugar`, `app_continuous_sugar`, `app_sugar`, `app_heart`,
`app_temperature`, `body_temperature`, `pressure_detail`, `pressure_manual`,
`stress`, `menstruation`, `reduce_fat_detail`, `gps_detail`, `sleep`,
`ecg_measurement_analysis`, `ecg_risk_analysis_cache`, `qc_ecg_entity`,
`ai_analyze_entity`, `muslim_detail`, `muslim_total`.

### Capability flags found in DEX
`action_supportheart`, `action_supportsleep`, `action_hrvsupport`,
`action_pressuresupport`, `action_bloodsugarsupport`, `action_temperature`,
`action_support_ecg`, `action_ecg_contact_on_back`, `action_support_body_battery`,
`action_support_ultra_violet`, `action_support_reduce_fat`, `action_support_audio`,
`action_support_muslim`, `action_support_wifi_import`, `action_supportcallreminder`,
`action_supportnotification`, `action_supportalarm`, `action_supportdrink`,
`action_smsquicktext`, `action_gpssupport`, `action_gpslocationtime`,
`action_musicsupport`, `action_deviceavatarsupport`, `action_devicethemesupport`,
`action_devicewallpapersupport`, `action_watchfaceapiflag`, `action_maxwatchface`,
`action_newsleepprotocol`, `action_ai_analyze`, `action_support_analyze`,
`action_support_meeting_record`, `action_support_friends`, `action_support_lover`,
`action_last_step`, `action_batterylow`, `action_batterywarmingopen`,
`action_not_support_take_photo`, `action_screenband`, `action_binddevice`,
`action_devicemodel`, `action_messagepushdevicesupport`.

### Sport modes found
Walking, Running, Cycling, Swimming, Yoga, Badminton, Basketball, Boxing,
Circuit training, Dancing, Elliptical, Golf, Hiking, Hockey, Interval training,
Jump rope, Kettlebell training, Meditation, Guided breathing, Rowing, Rugby,
Skating, Skiing, Strength training, Table tennis, Tennis, Volleyball.

### Integration / platform signals
- Strava callback activity (third-party sync).
- Notification listener service; call and SMS receivers; quick reply texts.
- Firebase messaging + push.
- OkDownload (OTA firmware / watchface downloads).
- Camera and music control from band; find-band; alarms; sedentary reminder.
- Microsoft Cognitive Services (speech).
- Wi-Fi import, device wallpapers/themes/avatars, watchface marketplace.

### Our parity decision

| Feature group | Our status | Priority |
|---|---|---|
| Steps, HR, sleep, battery | UI built, BLE pending | P0 |
| SpO₂, BP, HRV, temperature, stress | SpO₂ in Insights; rest not modelled | P1 |
| 27 sport modes | Generic workout logging | P2 |
| Call / SMS / notification push | Permission flow only | P1 |
| ECG, blood sugar, body battery, UV | Not modelled | P2 |
| Strava, Apple Health | Not ported | P2 |
| OTA firmware / watchfaces | Not ported | P2 |
| Social (friends/lover), prayer, meeting record | Not modelled | P3 |

**Strategy:** match what matters for daily use — call/SMS/notification push,
SpO₂, reliable auto-sync — but win on clarity, speed and honesty of the interface.
We deliberately skip novelty features that add clutter.

### On full reverse engineering
The `morluto/rea` repo is an MCP toolkit for deep binary analysis. It can recover
implementation detail (protocols, algorithms), but requires MCP registration +
agent restart, and native analysis needs Ghidra/Hopper/IDA. For a **feature
inventory**, the static DEX/schema pass above is sufficient and already done.
If protocol-level detail is needed later, REA is the right next step.

---

## 5. Testing plan (real device)

Device: Samsung SM-S931B (Galaxy S25), Android 17, band worn by tester.
Emulator: `Medium_Phone_API_37.0`, used for fast UI iteration only.

1. Install debug APK on the real phone via `adb install -r`.
2. Verify onboarding → permissions → discovery finds the worn band.
3. Connect, confirm live HR updates while moving.
4. Trigger a haptic from the app and confirm the band buzzes.
5. Sync and confirm HR history, steps and sleep populate.
6. Walk through all five tabs and every detail screen; capture screenshots.
7. Toggle dark mode in Settings and re-check every screen.
8. Disable Bluetooth mid-session and confirm graceful fallback to cached data.
9. Check scroll performance and that the floating tab bar never clips content.

BLE protocol facts to port (verified on hardware previously):
- NUS service `6e400001…`, write `6e400002`, notify `6e400003`.
- SPP service `de5bf72a…`, notify/write `de5bf729` (SpO₂ / sleep).
- Frame CRC = `sum(bytes[0..14]) & 0xFF`.
- Live HR = byte 3; RRI = bytes 6–7.
- Ignore HR-history frames with index `0x0d` / `0x0e` in PPG parsing.
- Must call `stopHr()` after live streaming to avoid foreign frames in bulk data.
