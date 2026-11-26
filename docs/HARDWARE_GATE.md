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

## Still required before "working with the band" can be claimed

- Live HR lock (wear the band snug; retry logic exists; needs a capture with
  `byte3 != 0`).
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
