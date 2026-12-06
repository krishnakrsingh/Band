# H59 Ã¢â‚¬â€ Flutter companion app (current state)

A Flutter companion for the screenless **H59 / Colmi / QWatch Pro** fitness ring.
It talks to the band over real BLE, decodes the recovered wire protocol, and
shows health data on a borderless white canvas: **black text and buttons,
colour reserved for health data** (`lib/main.dart`, `lib/ui.dart`,
`lib/theme.dart`). The app is Android-only in practice; the native
plugins are registered in
`android/app/src/main/kotlin/com/h59/h59/MainActivity.kt`.

**Size:** see `lib/` and `test/`.
`flutter test --no-pub` runs **180 tests, all passing** (26 files);
`flutter analyze --no-pub` reports **no issues** (verified 7 Dec 2026).

> **New agent? Start with [docs/HANDOVER.md](docs/HANDOVER.md)** (also summarized
> in [AGENTS.md](AGENTS.md)): objective, architecture, verified-vs-unverified lists,
> on-air verification recipe, pending user inputs.

## Honest status (7 Dec 2026)

The real hardware evidence lives in **[docs/HARDWARE_GATE.md](docs/HARDWARE_GATE.md)**,
not in this README. Its captured bytes are golden fixtures in
`test/hardware_golden_test.dart:15-91`.

- **Hardware-verified on the S25:** connect/GATT, capability response, HR
  history, steps + calories, stress, HRV, sleep decode, battery, SPP routing,
  persistence, and cached-vitals UI (`docs/HARDWARE_GATE.md:35-54,56-76,112-114`).
- **Implemented but unverified on wrist:** optical live-HR lock
  (`lib/ble.dart`), on-demand SpO₂/BP/stress/HRV measurement, notification
  category → band buzz (`lib/push.dart` `BandPushBridge`,
  `lib/device_features.dart` `notifyCategory`), and 24 h SpO₂ history
  (`docs/HARDWARE_GATE.md:97-102`).
- **Gemini health report needs a valid, API-enabled key**; with no key the
  client fails explicitly instead of inventing a report (`lib/ai.dart`).
- **Deliberately not built:** watch-only features for a screenless ring
  (watchfaces, OTA/DFU, brightness, camera, music, weather, contacts), ECG,
  phone-GPS runs, Health Connect export, band file transfer, and
  social/prayer/community content. The 7 Dec 2026 slop audit removed them; see
  [docs/HANDOVER.md](docs/HANDOVER.md) and [docs/REALNESS.md](docs/REALNESS.md).
- **Not implemented in this build:** Strava sign-in (the button says so).

See [docs/FEATURE_COVERAGE.md](docs/FEATURE_COVERAGE.md) for the full
feature-by-feature status table and [docs/ROADMAP.md](docs/ROADMAP.md) for
historical remaining-work planning.

## Build and test

Verified toolchain: **Flutter 3.35.7** (Dart 3.9.2) and **JDK 17**
(`java -version` reports OpenJDK 17.0.21 here). The Android build uses the
Gradle wrapper (8.12); the vendor AAR is no longer a build input.

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug
```

Install on a connected device (use the serial from `adb devices`; the hardware
gate used `RZGL325K28P`):

```powershell
adb devices
adb -s <device> install -r build\app\outputs\flutter-apk\app-debug.apk
```

Force-stop the vendor app before testing Ã¢â‚¬â€ it holds the band's GATT
connection. The exact session commands are in `docs/HARDWARE_GATE.md:20-31`.

## Configure GEMINI_API_KEY

Two supported paths (both feed `AiConfig`, `lib/ai.dart`):

1. **Build-time dart-define:**
   `flutter run --dart-define=GEMINI_API_KEY=<key>` or
   `flutter build apk --debug --dart-define=GEMINI_API_KEY=<key>`.
2. **On the device:** Data → "Gemini API key"; the dialog stores it through
   `AppPersistence.saveApiKey` and startup copies it into `AiConfig`
   (`lib/main.dart`).

Nothing is sent until the user switches **Enable AI insights** on
(`lib/ai.dart`). The default model is `gemini-3-flash`; the key travels in the
`x-goog-api-key` header, never in a URL, and the app declares `INTERNET`
permission for this opt-in path. See
[docs/AI_INTEGRATION.md](docs/AI_INTEGRATION.md) for the full contract.

## Charts and visual language

Charts are **bar graphs**, not smooth interpolations: sleep stages are drawn as
coloured horizontal/level bars from real stage slices
(`lib/features.dart`); HR, SpO₂, stress and HRV trends use
`BarChart`, one bar per real sample with an honest empty state
(`lib/ui.dart`, `lib/features.dart`, `lib/screens.dart`).
Steps use rounded bars with a dashed goal line (`lib/ui.dart`); metric
tiles have small `SparkBars` (`lib/ui.dart`).

## Current-state documentation

- [USER_MANUAL.md](docs/USER_MANUAL.md) Ã¢â‚¬â€ every shipped screen and flow.
- [ARCHITECTURE.md](docs/ARCHITECTURE.md) Ã¢â‚¬â€ layers, class map, data flow, native bridges.
- [API_REFERENCE.md](docs/API_REFERENCE.md) Ã¢â‚¬â€ public Dart API index.
- [TEST_PLAN.md](docs/TEST_PLAN.md) Ã¢â‚¬â€ what the 180 tests cover and what still needs hardware.
- [PERSISTENCE.md](docs/PERSISTENCE.md) Ã¢â‚¬â€ on-disk keys, schema, cache, retention.
- [DATA_FEATURES.md](docs/DATA_FEATURES.md) Ã¢â‚¬â€ export/import and report cache.
- [AI_INTEGRATION.md](docs/AI_INTEGRATION.md) Ã¢â‚¬â€ opt-in Gemini contract and failures.
- [FEATURE_COVERAGE.md](docs/FEATURE_COVERAGE.md) Ã¢â‚¬â€ status of every feature family.

The reverse-engineering notes (`docs/RE_*.md`), critiques, reviews, work logs,
`docs/HARDWARE_GATE.md`, and `docs/ROADMAP.md` are **historical records** and
may describe older states; they are kept as evidence and are not rewritten here.
