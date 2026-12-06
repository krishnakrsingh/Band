# HANDOVER — H59 band companion app (`com.h59.h59`)

**Read this first.** Repo root: `C:\Users\krish\Downloads\band`. Flutter app + native
Kotlin plugins, targeting the H59 smart band (`H59_BA06`) over BLE. Working dir is a
git repo; all work is committed (see `git log`).

## Objective (from the user)
Make every user flow of the app work end-to-end with the best UX, verified on the real
phone (`RZGL325K28P`) + band (`H59_BA06`), with **strict honesty**: no fabricated data,
real command output as evidence, unverified items explicitly labeled. Latest scope
directive: **"add all relevant features, not the bullshit ones"** — port sport history,
nap protocol, call answer/reject, file transfer, verify band features; skip cloud/content
filler (meetings, prayer/Quran, horoscope/chat/e-card/app-lock, Strava cloud, OTA,
notification-text push, cloud AI, unknown-sensor vitals). **The user is currently NOT
connecting the phone** — verify on VM (analyze/tests/build); on-air checks wait for the
phone to be re-plugged.

## Current state (7 Dec 2026) — all green
```
flutter analyze --no-pub   → No issues found!
flutter test --no-pub      → 227 tests, All tests passed!  (28 files in test/)
flutter build apk --debug --no-pub → √ Built build\app\outputs\flutter-apk\app-debug.apk
```
Docs: `docs/TEST_PLAN.md` (counts), `docs/REALNESS.md` (verified vs unverified list —
read this before claiming anything), `docs/RE_H59_PROTOCOL.md` (wire protocol RE notes),
`docs/DECOMPILE_QWATCH_APP.md` (vendor gap analysis), `docs/evidence/h59_onair_2026-12-06.md`
(on-air logcat proof).

## Architecture in one paragraph
- `lib/protocol.dart` — pure wire protocol: 16-byte NUS frames (CRC8 = sum(b[0..14])&0xFF at
  b[15], cmd = b[0]&0x7F), bc/SPP frames (`BC|type|len u16LE|crc16-modbus(body) u16LE|body`),
  all parsers/builders, sport-plus (bc 0x41/0x43→0x42/0x44/0x45), naps (bc 0x3E),
  call notify (cmd 0x11), file transfer frames (bc 49/50/51), LZO is in `lib/lzo.dart`.
- `lib/ble.dart` — `BandSource` interface + `BleBandSource` (flutter_blue_plus), exports
  `file_transfer.dart`. `_onFrame`/`_onBc` route everything into `BandReading`s.
- `lib/store.dart` — `AppStore` (ChangeNotifier), persistence via `lib/persistence.dart`,
  sync, live HR, alerts, call actions, file transfer.
- `lib/screens.dart` / `lib/features.dart` / `lib/device_features.dart` — Cupertino UI
  (Today / Insights / Track / Band / Settings tabs).
- Native: `android/app/src/main/kotlin/com/h59/h59/` — `MainActivity.kt` registers
  `push/NotificationPushPlugin`, `ota/DfuPlugin`, `watchface/WatchfacePlugin`,
  `gps/GpsPlugin`, `health/HealthConnectPlugin`, `call/CallControlPlugin`
  (channel `com.h59.h59/callcontrol`), `files/FilePickPlugin` (channel
  `com.h59.h59/filepick`, SAF picker, result via `MainActivity.onActivityResult`).

## Key frame facts (verified / recovered)
- ACK header `0xA3 0xEE`; find band cmd 0x50 `[0x55,0xAA]`; alarms cmd 0x23
  `[slot,en,bcd(h),bcd(m),7 week-bits]` + CRC8 (hardware ACKed); sport session cmd 0x77
  `[sub,type]` sub 1/2/3/4; DEVICE_NOTIFY cmd 0x73 `[type,…]`; PHONE_NOTIFY cmd 0x11
  action byte (1=reject, 3=answer, 4=reject, 5=end); live HR cmd 105 (byte3 bpm when
  30–220 else RRI-median fallback `60000/median(last 8 RRIs)`); history cmd 21/22.
- bc channel: sleep req `bcFrame(0x27,[days,1])` → 0x27 + **0x3E naps (ON-AIR VERIFIED)**;
  sport-plus req `bcFrame(0x41, le32(0))` → **0x42 (ON-AIR VERIFIED, count=0 on H59)**;
  files: 49 init / 50 LZO pockets (≤1024 B, 240-byte BLE chunks) / 51 end.
- Vendor QWatch Pro (`com.qcwireless.qcwatch`) steals the GATT link — always
  `adb shell am force-stop com.qcwireless.qcwatch` before using our app on the phone.

## Verified on air (6 Dec 2026, see docs/evidence/)
bc 0x3E naps=1 (3×), bc 0x27 sleep 2 nights, bc 0x41→0x42 sessions=0, live HR cmd-105
polls with RRI, connect handshake, alarms ACK (0xA3 0xEE) earlier session, band alert
rules screen persisted on device.

## NOT yet verified on air (phone currently disconnected)
cmd 0x77 ACK/effect (start a sport session from Sport screen, watch `TX [119,…]`),
bc 0x44/0x45 (needs a real band-recorded workout then sync), bc 49/50/51 file acceptance,
cmd 0x11 button press, find-band buzz, SpO₂ spot, weather (0x1A), contacts (0x29),
watchface apply/delete (0x75/0x3A), GPS run, auto-reconnect on air, alarm firing at set time.

## When the phone IS connected — verification recipe
```
adb devices                                   # RZGL325K28P must show
adb install -r build\app\outputs\flutter-apk\app-debug.apk
adb shell am force-stop com.qcwireless.qcwatch
adb shell cmd bluetooth_manager enable        # if BT off
adb logcat -c
adb shell am start -n com.h59.h59/.MainActivity
adb shell input tap 930 178                   # Sync button on Today (1080x2400 screen)
Start-Sleep -Seconds 50; adb logcat -d > sync.log   # grep 'I flutter' for BC/TX rows
adb shell screencap -p /sdcard/s.png; adb pull /sdcard/s.png s.png   # read with image tool
```
Screenshots are 1080×2400 (shown at 540×1200 → halve coords ×2). `uiautomator dump`
fails during animations. PowerShell harness quirks: no `&&`/`||`/`??`/`2>/dev/null`/`&`-bg;
write scripts to .ps1 files; use edit/write tools for file edits (Get-Content mangles UTF-8).

## User-provided items still pending (ask the user)
Gemini API key + proxy (AI reports), release keystore (currently debug-signed),
R8/minify decision, CI/secrets, `allowBackup=false`, `networkSecurityConfig`,
`License.commercial`, Play store declarations, privacy policy/LICENSE.

## Conventions to keep
- Never fabricate band data; empty states say why honestly ("band sent none / unverified").
- Toasts say "sent", never "done/installed" (no band-side ACK observable for most cmds).
- Only notification CATEGORY bytes reach the band; message text never leaves the phone.
- Tests: fakes `implements BandSource` must override every interface member (incl.
  `syncSportPlus`, `sendFile`) — see `test/call_control_test.dart` for the pattern.
- New protocol code must come with golden-frame tests pinned to vendor AAR bytes.
- Decompile recipe: `cmd /c "<jadx>\bin\jadx.bat" -j 4 -d <out> <apk-or-jar>`;
  AAR = zip (copy to .zip for Expand-Archive) or feed `classes.jar` directly.
  Decompiled vendor sources live in temp: `C:\Users\krish\AppData\Local\Temp\opencode\qring_sdk_src`
  and `qcwatch_src` (may be wiped — re-derive from `android/app/libs/qring_sdk_1.0.0.60.aar`
  and QWatch Pro APK if gone).
