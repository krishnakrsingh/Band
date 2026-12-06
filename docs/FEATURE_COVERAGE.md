# Feature coverage — current state (26 Nov 2026)

> **07 Dec 2026:** the slop audit removed watch-only and generic-phone features
> (watchfaces/OTA, brightness/camera/music/weather/contacts, ECG, phone-GPS runs,
> Health Connect, band file transfer) and merged Data management into the Data
> screen. Entries below that describe them are historical; see HANDOVER.md and
> REALNESS.md for the current state.


Legend: **Present** = implemented in shipped Dart/native code; **Hardware** =
result from the real-band sessions in [HARDWARE_GATE.md](HARDWARE_GATE.md);
**Unverified** = code exists but no on-wrist capture; **Absent** = deliberately
not implemented (the UI says so). Historical critiques/roadmaps may describe
older states and are not rewritten.

| Feature family | Code status | Hardware status | Evidence |
|---|---|---|---|
| BLE scan/connect, GATT NUS + SPP | Present | **Pass** (session 1 + 2) | `lib/ble.dart:13-18,253-374,376-455`; `docs/HARDWARE_GATE.md:37-39,56-71` |
| Capability bitmap from cmd 1 | Present | **Pass** | `lib/protocol.dart:331-419`, `lib/ble.dart:729-736`; `docs/HARDWARE_GATE.md:40` |
| HR history (cmd 21) | Present | **Pass** (real bpm values) | `lib/protocol.dart:979,1005`, `lib/ble.dart:600-605`; `docs/HARDWARE_GATE.md:43,69-71` |
| Steps + calories (cmd 67) | Present | **Pass** (2252 steps in capture) | `lib/protocol.dart:464-472,1024`, `lib/ble.dart:606-624`; `docs/HARDWARE_GATE.md:44,90-91` |
| Stress + HRV history (cmd 55/57) | Present | **Pass** | `lib/ble.dart:625-636`; `docs/HARDWARE_GATE.md:47` |
| Sleep stages (bc 0x27) + bar graph | Present | **Pass (decode + UI wiring)** | `lib/protocol.dart:494-525,1039`, `lib/features.dart:719,880-929`; `docs/HARDWARE_GATE.md:45,69-71` |
| Sleep `awakeMinutes` + stage persistence/export | Present | real stage-5; no false claim | `lib/models.dart`, `lib/data_features.dart`, `lib/persistence.dart`; `docs/REALNESS.md` |
| `readSleepDetails` (cmd-13) | Present (recoverable-only, flagged) | NOT `ReadSleepDetailsReq`; unverified | `lib/ble.dart`, `lib/protocol.dart parseCmd13Sleep`; `docs/REALNESS.md` |
| Sleep score | **Derived in-app**, not band-reported | `SleepSession.sleepScore`, `sleepScoreIsDerived` | `lib/models.dart`, `docs/REALNESS.md` |
| App-side sleep goal | Present | **local, NOT `TargetSettingReq`-synced** | `lib/store.dart sleepGoalMinutes`, `lib/persistence.dart`, Sleep `_SliderRow`; `docs/REALNESS.md` |
| Nap ingestion | **Manual only** | no recovered band-nap `sleep_lunch_protocol` | `lib/logging.dart`, Sleep; `docs/REALNESS.md` |
| Vendor second sleep protocol | **Absent** | `SleepNewProtoResp`/`action_newSleepProtocol` not recovered; bc-0x27 + cmd-13 only | `docs/FEATURE_PARITY.md` (historical); `docs/REALNESS.md` |
| Past-day HR + timestamped HR + no-compaction | Present | `hrSamples`, `dayHr`, `includeGaps`, `stressSlots`/`hrvSlots`, `spo2*WithGaps`; `hrHistory` back-compat | `lib/protocol.dart`, `lib/ble.dart`, `lib/models.dart`, `lib/persistence.dart`, `lib/ui.dart`; `docs/REALNESS.md` |
| Real HR scan interval (cmd 0x16/22) | Present | persisted minutes; verified key; on-wrist unverified | `lib/store.dart`, `lib/ble.dart`, `lib/features.dart`; `docs/REALNESS.md` |
| SpO₂ hourly history (bc 0x2A) | Present | **Partial** (parses; no 24 h capture) | `lib/ble.dart:61-69,781-786`; `docs/HARDWARE_GATE.md:46,102` |
| Battery + charging (cmd 3) | Present | **Pass** | `lib/ble.dart:751-757`, `lib/screens.dart:990-1106`; `docs/HARDWARE_GATE.md:54,59-67` |
| Settings + cached vitals across restart | Present | **Pass** | `lib/persistence.dart:234-438`, `lib/store.dart:29-99`; `docs/HARDWARE_GATE.md:54` |
| Optical live-HR lock (cmd 105) | Present | **Unverified / blocked** (byte3 == 0 in session 1) | `lib/ble.dart:22-45,483-494,758-772`; `docs/HARDWARE_GATE.md:41,97-98` |
| Spot measures (SpO₂, BP, stress, HRV) | Present, capability-gated | **Unverified** | `lib/ble.dart:649-698`, `lib/store.dart:546-581`; `docs/HARDWARE_GATE.md:48,99` |
| Notification/call/SMS → band haptics | Present (metadata only) | **Unverified on wrist** | `lib/push.dart:6-7,28-32,105-226`, `lib/main.dart:132-135`; `docs/HARDWARE_GATE.md:52,100` |
| OTA / DFU | Present (native plugin + manager) | **Unverified** (needs charged band) | `lib/device_features.dart:537-930`, `android/app/src/main/kotlin/com/h59/h59/ota/DfuPlugin.kt:43`; `docs/HARDWARE_GATE.md:53,101` |
| Watchfaces | Present (native plugin + manager) | **Unverified** | `lib/device_features.dart:935-1145`, `android/app/src/main/kotlin/com/h59/h59/watchface/WatchfacePlugin.kt:38`; `docs/HARDWARE_GATE.md:53,101` |
| Alarms (0x23) | Present | Write path implemented; on-wrist effect not in gate | `lib/features.dart:1387-1470`, `lib/device_features.dart:45`; `docs/HARDWARE_GATE.md:92-93` |
| Find band (0x50) | Present | GATT acceptance only, not on-wrist buzz | `lib/features.dart:1750-1763`, `lib/device_features.dart:58-60` |
| Manual workout/water/sleep/mindfulness log | Present | Local, no hardware dependency | `lib/logging.dart:7-189`, `lib/screens.dart:616-750` |
| Export/import JSON + CSV | Present | Local, no hardware dependency | `lib/data_features.dart:35-360`, `lib/main.dart:187-199` |
| Health Connect (write-only, opt-in) | Present | Pure mapping tested; no native write capture | `lib/health_connect.dart:243,377-492`, `lib/features.dart:2252-2282` |
| GPS tracking + TCX export | Present (native foreground service preferred) | No on-device run recorded in gate | `lib/gps_tracking.dart:12-56,96-299,411`, `android/app/src/main/kotlin/com/h59/h59/gps/GpsForegroundService.kt:28` |
| Gemini 3 health report | Present (opt-in, needs valid key) | Not a hardware feature; no live network test | `lib/ai.dart:129-372`, `lib/features.dart:2672-2845` |
| Sleep/HR/SpO₂/stress/HRV charts | Present as **bar graphs** | Uses real decoded series | `lib/ui.dart:265-292,386-479,549-610`, `lib/features.dart:446-451,719,880-929`, `lib/screens.dart:531-537,1449` |
| Strava upload | **Absent** | — | `lib/features.dart:2528-2546` ("Sign-in is not configured in this build") |
| ECG acquisition | **Absent** (guide UI only) | — | `lib/ecg.dart:54-55,251-284`, `lib/features.dart:521-527` |
| Social / prayer / community content | **Absent** | — | no implementation in `lib/` |
| Demo data | Source-less fallback only | Not used by shipped app (`demoMode = false`) | `lib/main.dart:55-60`, `lib/store.dart:76-81,400-410`, `lib/models.dart:169-221` |

## What "working with the band" still requires

`docs/HARDWARE_GATE.md:95-114` lists the remaining captures: a real
`byte3 != 0` live-HR frame, spot measurements with real medians, an observed
on-wrist haptic from a notification, OTA/watchface on a charged band with a
rollback plan, and a 24 h SpO₂ + sleep capture. Until those pass, describe core
telemetry as hardware-verified and the rest as implemented-but-unverified.
