# Hardware verification gate (M0)

Status: **BLOCKED** — the physical Samsung S25 (`RZGL325K28P`) is not attached.
Only `emulator-5554` is available, and it has no H59 band. No claim of real
connectivity, sync, haptics or OTA can be made until this gate passes.

## What the user must do

1. Plug the Samsung S25 into the PC (USB data, not charge-only).
2. Keep the band worn and charged (>30% for any OTA test).
3. Turn OFF the QWatch Pro app / forget the band there if it is connected —
   the band talks to one phone at a time.
4. Confirm with `adb devices` that `RZGL325K28P` shows as `device`.

## Exact commands

```powershell
adb devices
$apk = 'C:\Users\krish\Downloads\band\build\app\outputs\flutter-apk\app-debug.apk'
adb -s RZGL325K28P install -r $apk
adb -s RZGL325K28P shell am force-stop com.h59.h59
adb -s RZGL325K28P logcat -c
adb -s RZGL325K28P shell am start -n com.h59.h59/.MainActivity
adb -s RZGL325K28P logcat -s "[FBP-Android]:V" flutter:V BLE:* BluetoothLog:V
```

## Verification checklist (all must pass)

| # | Case | Expected evidence |
|---|---|---|
| 1 | Bluetooth permission prompt | App requests `BLUETOOTH_SCAN`/`CONNECT` on first Connect |
| 2 | Scan finds the band | `[BLE]` log with adv name / RSSI; strongest device selected |
| 3 | Connect + GATT | `connect(license: nonprofit, mtu: 247)`, services discovered, NUS + SPP characteristics found |
| 4 | Capability response | real `action_*` flags parsed and stored; unsupported rows hidden |
| 5 | Live HR | HR changes while worn; RRI non-zero; battery opcode 0x03 does NOT swallow HR |
| 6 | stopHr discipline | `[BLE] TX` shows `stop` command before any sync; no foreign frames in history |
| 7 | HR history | 5-minute samples populate the Insights chart with real values |
| 8 | Steps | cmd 67 15-minute records aggregate into today's steps |
| 9 | Sleep | bc 0x27 blob yields light/deep/REM/awake and a start time |
| 10 | SpO₂ | bc 0x2A hourly min/max goes to `spo2`, never to `hrHistory` |
| 11 | Stress / HRV | cmd 55 / 57 slot history appears in Vitals detail |
| 12 | Spot measure | SpO₂/BP/stress on-demand returns median-summarised values |
| 13 | SPP routing | bc frames logged on `de5bf72a`, never on `6e400002` |
| 14 | CRC corruption | inject a bad frame in replay tool → dropped, resync recovers |
| 15 | Disconnect mid-sync | cached data stays visible; no crash; toast is honest |
| 16 | Haptics | notification event produces a band buzz (currently NO-OP until AAR bridge lands) |
| 17 | OTA | ≥30% battery guard, explicit confirm, progress events, no silent flash |
| 18 | Persistence | restart keeps settings, onboarding state, cached vitals, AI reports |

## Captured artifacts to commit

For every CRC family, save one golden frame hex string + parsed output into
`test/golden/` and reference it from a test. This resolves the three open
questions in `ROADMAP.md §1` (CRC polynomials, ECG command family, `0x54`
opcode collision). Until then every INFER payload stays labelled INFERRED.

## Honest statement

Without this gate, all hardware-facing features are **implemented but
unverified**; the app must not be described as "working with the band".
