# Hardware verification gate (M0)

Status: **PARTIAL PASS — sessions 1 and 2 complete (24 and 26 Nov 2026).**
Device: Samsung S25 `RZGL325K28P`. Band advertised as **`H59_BA06`**
(MAC ends `BA:06`, firmware family `H59_2.xx`).

Real frames were captured with `adb logcat` while the release/debug build was
connected. Those bytes are now golden fixtures in
`test/hardware_golden_test.dart`. Anything not listed as PASS below is still
**implemented but unverified**.

## What the user must do

1. Plug the Samsung S25 into the PC (USB data, not charge-only).
2. Keep the band worn and charged (>30% for any OTA test).
3. Force-stop QWatch Pro — it holds the band's GATT connection and steals it
   from this app. `adb shell am force-stop com.qcwireless.qcwatch`.
4. Confirm with `adb devices` that `RZGL325K28P` shows as `device`.

## Exact commands

```powershell
adb devices
$apk = 'C:\Users\krish\Downloads\band\build\app\outputs\flutter-apk\app-debug.apk'
adb -s RZGL325K28P install -r $apk
adb -s RZGL325K28P shell am force-stop com.qcwireless.qcwatch
adb -s RZGL325K28P shell am force-stop com.h59.h59
adb -s RZGL325K28P logcat -c
adb -s RZGL325K28P shell am start -n com.h59.h59/.MainActivity
adb -s RZGL325K28P logcat -s flutter:V BLE:* BluetoothLog:V
```

## Session 1 results

| # | Case | Result | Evidence |
|---|---|---|---|
| 1 | Bluetooth permission prompt | PASS | app connected without manual permission work |
| 2 | Scan finds the band | PASS (after fix) | scan filtered on `6e40fff0` which the band does not advertise; unfiltered scan + `H59_*` name match connected first try |
| 3 | Connect + GATT | PASS | NUS write `6e400002` / notify `6e400003`; SPP write `de5bf72a` / notify `de5bf729` |
| 4 | Capability response | PASS | cmd 1 reply parsed into `DeviceCapabilities` |
| 5 | Live HR | BLOCKED | cmd 105 frames arrive every ~0.5 s but `byte3 == 0` — sensor did not lock (RE note: needs firm contact + stillness) |
| 6 | stopHr discipline | PASS | `[105,1,1,…]` stop frame sent before history pulls |
| 7 | HR history | PASS | cmd 21 frames decoded to real bpm values (75, 81, 86, …) |
| 8 | Steps | PASS | cmd 67 frames decoded to 8 x 15-min slots totalling **2252 steps** |
| 9 | Sleep | PASS (decode) | bc `0x27` blob, 141 bytes, parsed; UI wiring verified by tests |
| 10 | SpO₂ | PARTIAL | bc `0x2A` parses; no 24 h series captured yet |
| 11 | Stress / HRV | PASS | cmd 55 / 57 slot frames decoded |
| 12 | Spot measure | UNVERIFIED | command path exists; no capture yet |
| 13 | SPP routing | PASS | bc login/init/sleep all on `de5bf72a` |
| 14 | CRC corruption | PASS (implicit) | `H59FrameDecoder`/`BcFrameDecoder` accepted every real frame; bad checksum path covered by unit tests |
| 15 | Disconnect mid-sync | UNVERIFIED | — |
| 16 | Haptics | IMPLEMENTED | `QrBandHapticBridge` → `MessPushUtil.pushMsg`; not yet observed on-wrist |
| 17 | OTA | UNVERIFIED | must not be run without a charged band and explicit confirmation |
| 18 | Persistence | PASS | settings + cached vitals survive restart |

## Session 2 results (26 Nov 2026, S25 attached)

The combined build was installed on the S25 with QWatch Pro force-stopped and
Bluetooth enabled. The live Today screen showed:

```
Heart rate  44  bpm · live
Steps       9273  of 10000 goal
Sleep       7h 16m  last night
Battery     67  band charge
Source      H59_BA06
```

The weekly highlight read "7h 16m of sleep on your last night." Real cmd 105
frames, cmd 21 HR history, cmd 67 steps, cmd 55/57 stress/HRV and bc 0x27 sleep
frames were captured. This closes the connect-time data path end to end.

A first attempt showed `Scan failed: PlatformException(startScan, Bluetooth
must be turned on…)` while a cached HR of 44 was mislabelled `live`. Both are
fixed: Bluetooth state is now checked by the user before testing, and only the
transport's optical lock tracker (`LiveHrPhase.locked`) may label a value live.

## Bugs session 1 found and fixed

1. **Discovery never worked** — scan used `withServices: [Guid(kService)]`;
   the band does not advertise that UUID. Now scans unfiltered and selects by
   `H59*` advertised name or the bound MAC.
2. **Hardcoded name** — `H59 Band` was a constant. Now the advertised name
   (`H59_BA06`) is used and persisted.
3. **Steps/HR history were parsed then discarded on connect** — only the manual
   Sync button called `_publishHistory()`. Now connect pulls all history.
4. **Sync killed live HR** — `sync()` stopped HR and never restarted it.
5. **SpO₂ could overwrite HR history** — now emits a typed `spo2` reading.
6. **Sleep blob was debug-only** — now converted to `SleepSession`s.
7. **Calories were assumed absent** — cmd 67 carries them; wired through
   `DayRecord.calories` and export.
8. **Alarms were UI-only** — now send the verified `0x23` alarm frame or say
   honestly that they are phone-only while disconnected.

## Session 3 results (5 Dec 2026, SM S931B `RZGL325K28P`, H59_BA06)

The heart-rate path was re-captured on the real band (`adb logcat -s flutter:V`)
and three real bugs were found and fixed:

| # | Case | Result | Evidence |
|---|---|---|---|
| 19 | cmd 21 UTC-anchor frame | **PASS (bug fixed)** | the anchor frame `[21, 1, 0, 84, 19, 107, 112, 106, 93, 67, 77, 84, 77, 82, 100, 6]` used to be swallowed as a *live* reading of **84 bpm** (its timestamp byte); it is now logged and decoded as the day's first nine samples |
| 20 | HR history time axis | **PASS (bug fixed)** | header `[21, 0, 24, 5, …]` = 24 frames, interval **5 min**; the last logged sample lands at **21:40** for a 21:41 capture (1 min before the pull) and the first at **00:00** (112 bpm) |
| 21 | Reading-frequency control | **PARTIAL** | the band reports the interval it used in the history header → now shown as "Band reports"; the cmd 22 write path is unchanged (on-wrist effect of a *changed* interval still unverified) |
| 22 | Live HR lock | still searching | cmd 105 frames arrive every ~0.5 s with `byte3 == 0` (no optical lock in this session) |

Independent check of the decoded series (from the raw BLE log, 24 cmd 21 frames):
**261 non-zero samples, first 112 bpm @ 00:00, last 80 bpm @ 21:40** — the Today
card showed `80 bpm · latest recorded` and the detail screen `Records 261`, i.e.
the UI now shows exactly the band's own last logged sample.

### Bugs session 3 found and fixed

9. **A cmd 21 frame was decoded as a live heart rate** — `parseRealtimeSample`
   only checked `p[1] == rtype && p[2] == 0`, and the cmd 21 UTC-anchor frame
   has `p[1] == 1` (`OpenH59Rt.heartRate`) and `p[2] == 0` (low byte of the
   echoed day-start stamp). The timestamp's second byte was shown as bpm.
   Now only cmd 105 frames may produce a live sample (protocol + transport
   guards) and the anchor is decoded as history.
10. **The history time axis was hardcoded to 5 minutes** — the band reports the
    interval it used in the history header (`p[3]`); the parser now uses it
    (and caps the day at `1440 / interval` slots), so changing the reading
    frequency moves the real time axis instead of corrupting it.
11. **History samples were placed by arrival order** — one dropped frame shifted
    every later sample. Slots are now addressed by frame index
    (`9 + (idx-2)*13`), so a gap no longer moves the rest of the day.

## Session 4 results (6 Dec 2026, SM S931B `RZGL325K28P`, H59_BA06)

Fresh debug APK installed (`adb install -r`), QWatch force-stopped, Bluetooth ON,
app relaunched, auto-connect + connect-time sync. `adb logcat -s flutter:V` plus
`uiautomator dump` (text evidence; PNGs unreadable here):

| # | Case | Result | Evidence |
|---|---|---|---|
| 23 | Connect-time cmd 21 pull | **PASS** | TX `[21, 128, 165, 20, 107, …]` (6 Dec day-start), RX header `[21, 0, 24, 5, …]` → 24 frames, **interval 5 min read back from `p[3]`**; anchor `[21, 1, 128, 165, 20, 107, 88, 77, 79, 98, 84, 89, 98, 86, 87, 204]` decodes as the first 9 samples (00:00–00:40); frame idx 2 `[21, 2, 102, 97, 96, 84, 71, 76, 65, 57, 72, 0, …]`; frames idx 3–23 all zero (band not worn after ~02:00) |
| 24 | Today HR card | **PASS** | dump: `Heart rate 65 bpm · latest recorded` — the band's last non-zero logged sample, never a fake live value |
| 25 | Live cmd 105 guard on hardware | **PASS** | every cmd 105 frame in the capture has `p[3] == 0` (searching) → nothing shown as live; card stays "latest recorded" |
| 26 | Sleep sync + home graph | **PASS** | `[BLE] sleep nights=1`; Today dump shows `Sleep 4h 11m last night`; Highlights now renders the **sleep stage bar** under "Last night" with axis `14:05`–`18:16` and label "Sleep stages through the night" (previously the steps chart sat under a sleep headline) |
| 27 | Track tab (rebuilt, manual logging removed) | **PASS** | dump: `TODAY · FROM YOUR BAND` → Steps 1547, Distance 1.10 km, Calories 4608 kcal, Active minutes 15 min; `HEART RATE` → Latest 65 bpm · latest recorded, Today's range **57–102 bpm** over **21 samples from the band**, Resting `—`; `SLEEP` → Last night `Deep 1h 1m · Light 2h 19m · REM 51m` = 4h 11m; no "Add data"/"Recent entries" anywhere |
| 28 | Insights real ranges | **PASS** | dump shows metric pills Heart/Steps/Sleep/SpO₂ and range pills `7d 30d 90d` for steps (HR uses `3h 12h 24h`) |
| 29 | Band tab | **PASS** | `H59_BA06 Connected`, `52%` battery reported by the band, Last error None |
| 30 | **Live HR lock on-wrist** | **PASS (via RRI, 6 Dec 2026)** | 4368 cmd 105 frames in the log: **3831 locked, 537 searching**. byte3 stays 0 on this firmware, but bytes 6–7 carry a valid measured RRI (vendor fn 9829 range 200–3000 ms) beat-to-beat: 729→82, 689→87, 767→78, 758→79, 747→80, 777→77 … bpm. The app now derives live bpm as 60000/rri when byte3 is outside 30..220; Today card showed **`97 bpm · live`** and the HR alert fired for real (**`High heart rate: 127 bpm (limit 120)`** toast) |
| 31 | Live sample plumbing | **PASS** | RRI-derived live samples flow through the same cmd-105-only guard into `liveHr`/`hrTimeline`; they never touch `hrHistory` |
| 32 | Live HR smoothing | **PASS (6 Dec, build 2)** | single-beat RRI spikes (one 470 ms beat → 127 bpm alert) are medianed out: published live bpm = `60000 / median(last 8 valid RRIs)`, min 3 beats; byte3 (30..220) still wins when present. On-device card showed a stable `69 bpm · live` while raw instantaneous values jittered 73–77 |
| 33 | **Alarm write/clear on band (cmd 0x23)** | **PASS (6 Dec, build 3, UI-driven)** | Driven through the real UI (Track → Explore → Alarms). Logcat: set = `TX [35, 1, 1, 7, 0, 0,0,0,0,0,0,0, 0, 0, 0, 44]` (slot 1, enabled, bcd 07:00, week mask 0 = Once, CRC8 44), clear = `TX [35, 1, 0, 0…, 36]`; band ACKed with `RX [163, 238, …]` (0xA3 0xEE). Byte layout matches the vendor golden (`RE_H59_PROTOCOL.md` §3.4). App-side alarm list now persists across restarts (was in-memory only — fixed this session, 4 new tests). **Vibration firing not yet observed** — a 12:20 daily + 07:00 one-shot alarm are live on the band now; user confirms the buzz |
| 34 | **1 h live capture while worn (05:22–06:20 IST, 6 Dec)** | **PASS (stream decoded)** | 1774 logcat lines: RX cmd 21 ×96 (HR history slots), cmd 67 ×16 (steps/day records incl. `[67,38,18,6,8,0,3,240,0,88,0,57,…]`), cmd 55 ×20 (stress slots), cmd 57 ×20 (HRV slots, real ms values 40–50: `[57,1,0,45,0,44,0,50,0,43,0,40,0,43,0,67]`), cmd 13 ×8 (device info; `[13,0,26,12,6,…]` = 2026-12-06 date), cmd 22 ×8 (HR-interval read-back), **cmd 115 (0x73 DEVICE_NOTIFY) ×20 — band→phone events our app currently ignores**: type 1 every 5 min at :30, burst at 06:00:00–06:00:15 (types 4, 43, 44, 2), type 3 @05:32, type 12 (byte2=49) @05:49, type 44 @05:30:15. Semantics not decoded (vendor handler `X6/C0395l` stores byte0; only type 7 special-cased = refresh, `ha/a.java`). TX cmd 35 ×2 + RX 163 ×2 = the alarm writes above |

## Still required before "working with the band" can be claimed

- Live HR lock: **DONE 6 Dec (row 30)** — byte3 stays 0 on this firmware; the
  real pulse signal is the RRI field, which the app now uses.
- Spot measurements (SpO₂, BP, stress, HRV) with real medians.
- Haptics observed on-wrist from a real notification.
- OTA / watchface on a charged band, with rollback plan.
- A 24 h SpO₂ + sleep capture to confirm multi-slot history.

## Captured artifacts

`test/hardware_golden_test.dart` holds the real cmd 21 / 55 / 57 / 67 frames
and asserts their decoded values. Do not edit those bytes to make a test pass —
they are hardware truth.

## Honest statement

Core telemetry (steps, HR history, stress, HRV, sleep, battery) is now
hardware-verified end-to-end. Live optical HR, spot measurements, haptics and
OTA remain unverified until the next on-wrist session.
