# HANDOVER — H59 band companion app (`com.h59.h59`)

**Read this first.** Repo root: `C:\Users\krish\Downloads\band`. Flutter app + native
Kotlin plugins, targeting the screenless H59 smart band (`H59_BA06`) over BLE. Working
dir is a git repo; all work is committed (see `git log`).

## Objective (from the user)
Make every user flow of the app work end-to-end with the best UX, verified on the real
phone (`RZGL325K28P`) + band (`H59_BA06`), with **strict honesty**: no fabricated data,
real command output as evidence, unverified items explicitly labeled. The H59 is a
**screenless band** (no display, speaker, camera, ECG or GPS), so watch-only features
are deliberately not built. On-air checks need the phone connected; stop
`com.qcwireless.qcwatch` first because the band is single-central. Without the phone,
verify on VM (analyze/tests/build).

## Current state (8 Dec 2026) — all green
```
flutter analyze --no-pub   → No issues found!
flutter test --no-pub      → 207 tests, All tests passed!  (29 files in test/)
flutter build apk --debug --no-pub → √ Built build\app\outputs\flutter-apk\app-debug.apk
```
**09 Dec 2026 audit pass — Flutter re-verified.** A batch of static fixes
landed (see the top section of `docs/REALNESS.md`): permissions wiring, sync
truth, connect cleanup, frame retention, export v2, release signing/backup
config, onboarding/UX honesty. **Flutter 3.35.7 (matching `.metadata`):**
`flutter analyze --no-pub` → no issues; `flutter test --no-pub` → **207 tests,
all passed**. An Android debug APK build against the checked-in Gradle template
is pending in this environment. No on-air retest. Re-run all three commands on
your machine before treating the tree as green.
**Local build environment caveat (8 Dec 2026).** This machine's Android NDK installs
are damaged: `ndk\27.0.12077973\build\cmake\` is missing every packaged support file
(`abis.cmake`, `platforms.cmake`, `flags.cmake`, `hooks/*`), which made AGP's empty
native-plugin CMake stub fail with `CMAKE_C_COMPILER not set, after EnableLanguage`.
Builds work again only because a hand-written, machine-local
`…\ndk\27.0.12077973\build\cmake\android.toolchain.cmake` now just seeds
`CMAKE_ANDROID_ARCH_ABI` / `CMAKE_ANDROID_NDK` and lets CMake's built-in Android
support pick the NDK clang wrappers. That file is **outside the repo** and is not a
real NDK toolchain — reinstall the NDK (SDK Manager) to get the vendor files back
before trusting native builds on another machine.

Docs: `docs/TEST_PLAN.md` (counts), `docs/REALNESS.md` (verified vs unverified list —
read this before claiming anything), `docs/RE_H59_PROTOCOL.md` (wire protocol RE notes),
`docs/evidence/h59_onair_2026-12-06.md` (on-air logcat proof).

## Slop audit (7 Dec 2026) — what was removed
The app had been built from QWatch Pro's *watch* feature list. Five removal phases
kept analyze/tests/build green after each phase:

1. Dead audit table (`ProtocolConfidence`/`DeviceFeatureSpec`), Activity Rings screen,
   the ECG stack, and permission rows that said "not implemented".
2. Duplicate `DeviceSettingsScreen` (a second "Device" page with local-only toggles);
   `DeviceControlScreen` already sends the real frames.
3. Watch/display stack: brightness, 24-hour clock, music control,
   weather + contacts sync, watchface and OTA managers, and native `DfuPlugin` /
   `WatchfacePlugin`.
4. Phone-GPS run subsystem (Dart screen + `GpsForegroundService` + manifest entries).
5. Health Connect export (Dart API + native plugin + dependency).
6. Band file transfer (bc 49/50/51), pure-Dart LZO and the SAF `FilePickPlugin`.
7. Push rewire: notification category bytes now go to the band over our own BLE link
   (`BandPushBridge` → `DeviceControl.notifyCategory`); the vendor AAR, its init in
   `H59Application`, and the dead `BandHapticBridge` were deleted.
8. Merged Data management into the single Data screen (sync, export/import,
   retention, AI report history).

Not removed (kept on purpose): the Gemini AI feature, the 176-sport catalog, alarms,
call answer/reject, sport-plus history, naps, push rules.

Band-side actions added after the audit: find-my-phone (0x73 type 62 → native
ringtone + vibration), the action button (one cmd 0x02 action-1 frame per press;
on air 08 Dec single/double/triple bursts each resolved correctly and ran their
own mapping — measured press gaps 662–1331 ms; presses faster than ~0.6 s
produce **no** frame at all, so fast double taps are a firmware limit;
single/double/triple tap → band default, phone
camera app, flashlight, play/pause, installed app, quick call; tap window
0.4–2.0 s, default 1.5 s), manual heart rate (gesture appType 8
→ one spot measurement), and gesture handling (0x73 type 40) with a named
touch-config picker. The camera action now launches the phone's own camera app;
the in-app camera page (`CameraCaptureActivity`, `com.h59.h59/camera`, CAMERA
permission) was removed on 7 Dec at the user's request. Tests:
`test/band_taps_test.dart`, `test/band_actions_test.dart`,
`test/devicectl_picker_test.dart`. Device control has a **Phone alerts → Test
find-phone alert** row so the alert can be checked without the band.

Verified on the phone (07 Dec, `docs/evidence/h59_onair_2026-12-07_band_actions.md`):
a single band press drove the mapped flashlight
(`[TAP] burst=single … action=flashlight`, `H59ActionButton: torch=true`); earlier
the now-removed in-app camera page wrote a real 4080×3060 JPEG to
`Pictures/H59`; find-phone played a real audio track. The phone-camera-app launch
is unit-tested but not yet verified on air. Everything that the band has to
*initiate* (type 40 gestures, type 62 find-phone) is still unverified.

Current size: `lib/` 18 files / ~14.5k Dart lines; native Kotlin 15 files / ~917 lines.

## Architecture in one paragraph
- `lib/protocol.dart` — pure wire protocol: 16-byte NUS frames (CRC8 = sum(b[0..14])&0xFF
  at b[15], cmd = b[0]&0x7F), bc/SPP frames (`BC|type|len u16LE|crc16-modbus(body)
  u16LE|body`), all parsers/builders, sport-plus (bc 0x41/0x43→0x42/0x44/0x45), naps
  (bc 0x3E), call notify (cmd 0x11), capability bitmap.
- `lib/ble.dart` — `BandSource` interface + `BleBandSource` (flutter_blue_plus).
  `_onFrame`/`_onBc` route everything into `BandReading`s.
- `lib/store.dart` — `AppStore` (ChangeNotifier), persistence via `lib/persistence.dart`,
  sync, live HR, alerts, call actions, `supports()` capability gate.
- `lib/screens.dart` / `lib/features.dart` / `lib/device_features.dart` / `lib/data_features.dart`
  — Cupertino UI (Today / Insights / Track / Band / Settings tabs).
- `lib/push.dart` — Dart facade over the native notification listener + `BandPushBridge`
  (the only path that writes a notification category to the band).
- Native: `android/app/src/main/kotlin/com/h59/h59/` — `MainActivity.kt` registers
  `push/NotificationPushPlugin` and `call/CallControlPlugin`
  (channel `com.h59.h59/callcontrol`).

## Key frame facts (verified / recovered)
- ACK header `0xA3 0xEE`; find band cmd 0x50 `[0x55,0xAA]`; alarms cmd 0x23
  `[slot,en,bcd(h),bcd(m),7 week-bits]` + CRC8 (hardware ACKed); sport session cmd 0x77
  `[sub,type]` sub 1/2/3/4; DEVICE_NOTIFY cmd 0x73 `[type,…]`; PHONE_NOTIFY cmd 0x11
  action byte (1=reject, 3=answer, 4=reject, 5=end); live HR cmd 105 (byte3 bpm when
  30–220 else RRI-median fallback `60000/median(last 8 RRIs)`); history cmd 21/22.
- Push to band: cmd 0x72 with the category byte alone (`notifyCategory`). Key verified,
  single-byte payload inferred; on-air buzz unverified.
- bc channel: sleep req `bcFrame(0x27,[days,1])` → 0x27 + **0x3E naps (ON-AIR VERIFIED)**;
  sport-plus req `bcFrame(0x41, le32(0))` → **0x42 (ON-AIR VERIFIED, count=0 on H59)**.
- Vendor QWatch Pro (`com.qcwireless.qcwatch`) steals the GATT link — always
  `adb shell am force-stop com.qcwireless.qcwatch` before using our app on the phone.

## Verified on air (6 Dec 2026, see docs/evidence/)
bc 0x3E naps=1 (3×), bc 0x27 sleep 2 nights, bc 0x41→0x42 sessions=0, live HR cmd-105
polls with RRI, connect handshake, alarms ACK (0xA3 0xEE) earlier session, band alert
rules screen persisted on device.

## Verified on air (7 Dec 2026, docs/evidence/h59_onair_2026-12-07.md)
Post-audit build installed: connect + capability response + sleep/naps/stress/live HR
sync. Push category byte written over our own BLE link (`TX [114, 14, …]`, no vendor
AAR in the APK); the band's actual buzz is not confirmable from the phone.

## NOT yet verified on air (phone currently disconnected)
cmd 0x77 ACK/effect, bc 0x44/0x45 (needs a recorded workout), cmd 0x11 button press,
find-band buzz, SpO₂ spot, auto-reconnect, alarm firing, and the band buzz for the
push category frame.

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
  `syncSportPlus`, `measure`) — see `test/vitals_gating_test.dart` for a minimal fake.
- New protocol code must come with golden-frame tests pinned to vendor bytes.
- Decompile recipe: `cmd /c "<jadx>\bin\jadx.bat" -j 4 -d <out> <apk-or-jar>`.
  The vendor AAR is no longer bundled; decompiled sources may still exist in temp:
  `C:\Users\krish\AppData\Local\Temp\opencode\qring_sdk_src` and `qcwatch_src`
  (re-derive from the QWatch Pro APK if wiped).
