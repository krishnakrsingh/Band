# H59 — Flutter companion app

Apple-inspired, **borderless** companion app for the H59 / Colmi / QWatch Pro
fitness band. White canvas, black buttons and text, colour reserved for data.

## Start here

- [USER_MANUAL.md](docs/USER_MANUAL.md) — every screen and flow, with honest `[WORKS]` / `[PARTIAL]` / `[STUB]` labels.
- [ARCHITECTURE.md](docs/ARCHITECTURE.md) — layers, class map, sequence diagrams.
- [API_REFERENCE.md](docs/API_REFERENCE.md) — every public Dart class.
- [PRODUCT.md](docs/PRODUCT.md) — flows and original feature inventory.
- [FEATURE_PARITY.md](docs/FEATURE_PARITY.md) / [FEATURE_COVERAGE.md](docs/FEATURE_COVERAGE.md) — parity target and where each feature lives.
- [UI_STRATEGY.md](docs/UI_STRATEGY.md) — the design spec (borderless white/black).
- [TEST_PLAN.md](docs/TEST_PLAN.md) — QA matrix and missing tests.
- [ROADMAP.md](docs/ROADMAP.md) — M0–M11 remaining work.
- [HARDWARE_GATE.md](docs/HARDWARE_GATE.md) — **partial pass**: core telemetry verified on the S25; live HR lock, spot measures, haptics and OTA still pending.

## Reverse-engineering sources (all local)

`RE_H59_PROTOCOL.md` (old working app's JS bundle), `RE_VENDOR_SDK.md`
(vendor AAR + sample), `RE_QWATCH_PROTOCOL.md` (QWatch Pro APK via REA/jadx),
`RE_SDK_PDF.md`, `PORT_OPENH59.md` (OpenH59 `band.py` → Dart).

Critiques that drove the latest fixes: `CRITIQUE_UI.md`, `CRITIQUE_CODE.md`,
`CRITIQUE_PROTOCOL.md`, `CRITIQUE_FEATURES.md`, `CRITIQUE_PRIVACY.md`,
`CRITIQUE_BUILD.md`. Work logs: `WORK_*.md`.

## Layout

```
lib/
  main.dart           app, theme, tab shell, routing
  theme.dart          design tokens
  ui.dart             borderless primitives + custom charts
  models.dart         Vitals / DayRecord / SleepSession
  store.dart          single state holder
  screens.dart        Today, Insights, Track, Band, Settings, detail
  onboarding.dart     first-run flow
  ble.dart            real BLE transport (NUS + SPP/bc)
  protocol.dart       exact OpenH59 wire protocol + parsers
  push.dart           notification/call/SMS metadata bridge
  persistence.dart    settings + vitals cache
  ai.dart             opt-in Gemini 3 health report
  logging.dart        real manual entries
  ecg.dart            ECG UI + honest risk states
  gps_tracking.dart   GPS maths + TCX
  features.dart       10+ feature screens
  device_features.dart device controls, OTA, watchfaces
  data_features.dart  export/import, AI report history
assets/fonts/InterVariable.ttf
docs/                 all documentation
```

## Build

Verified toolchain: Flutter **3.35.7**, Dart 3.9.2, Gradle 8.12 (local cache),
AGP 8.9.1, JDK 17 configured via `flutter config --jdk-dir`.

```powershell
$env:Path = 'C:\src\flutter\bin;' + $env:Path
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
adb -s <device> install -r build\app\outputs\flutter-apk\app-debug.apk
```

## Honest status

The UI direction is met and verified on-screen. The protocol layer is a tested
port of a working client. Core telemetry was verified on the S25 on 26 Nov (steps, HR history, sleep,
stress, HRV, battery). Live optical HR lock, spot measurements, on-wrist haptics
and OTA/watchface remain unverified; see `HARDWARE_GATE.md`. Several features remain stubs — see `CRITIQUE_FEATURES.md` and
`FEATURE_COVERAGE.md` — including ECG acquisition, native OTA/watchface
transfer, Health Connect, Strava, call answer/reject, GPS foreground service,
and social/prayer content. Do not describe the app as "working with the band"
until `HARDWARE_GATE.md` passes.
