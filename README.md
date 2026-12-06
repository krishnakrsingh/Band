# H59 Ã¢â‚¬â€ Flutter companion app (current state)

A Flutter companion for the screenless **H59 / Colmi / QWatch Pro** fitness band.
It talks to the band over real BLE, decodes the recovered wire protocol, and
shows health data on a borderless white canvas: **black text and buttons,
colour reserved for health data** (`lib/main.dart:64-87`, `lib/ui.dart:8-9`,
`lib/theme.dart:16-60`). The app is Android-only in practice; the native
plugins are registered in
`android/app/src/main/kotlin/com/h59/h59/MainActivity.kt:11-39`.

**Size:** see `lib/` and `test/`.
`flutter test --no-pub` runs **227 tests, all passing** (28 files);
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
  (`lib/ble.dart:22-45,483-494`), on-demand SpOÃ¢â€šâ€š/BP/stress/HRV measurement
  (`lib/ble.dart:649-698`), notification/call/SMS Ã¢â€ â€™ band haptics
  (`lib/push.dart:171-180`, `lib/main.dart:132-135`), OTA/DFU and watchface
  transfer (`lib/device_features.dart:780-1140`,
  `android/app/src/main/kotlin/com/h59/h59/ota/DfuPlugin.kt:43`,
  `android/app/src/main/kotlin/com/h59/h59/watchface/WatchfacePlugin.kt:38`),
  and 24 h SpOÃ¢â€šâ€š history (`docs/HARDWARE_GATE.md:97-102`).
- **Gemini health report needs a valid, API-enabled key**; with no key the
  client fails explicitly instead of inventing a report (`lib/ai.dart:315-327`,
  `lib/ai.dart:553-562`).
- **Not implemented in this build:** Strava sign-in (the button says so,
  `lib/features.dart:2528-2546`), ECG acquisition Ã¢â‚¬â€ only the guide/UI exists
  and the default control throws `UnsupportedError` (`lib/ecg.dart:54-55,251-284`,
  reached from `lib/features.dart:521-527`), and social/prayer/community content
  (no implementation in `lib/`).

See [docs/FEATURE_COVERAGE.md](docs/FEATURE_COVERAGE.md) for the full
feature-by-feature status table and [docs/ROADMAP.md](docs/ROADMAP.md) for
historical remaining-work planning.

## Build and test

Verified toolchain: **Flutter 3.35.7** (Dart 3.9.2) and **JDK 17**
(`java -version` reports OpenJDK 17.0.21 here). The Android build uses the
Gradle wrapper (8.12) and the vendored SDK AAR at
`android/app/libs/qring_sdk_1.0.0.60.aar` Ã¢â‚¬â€ both are required build inputs.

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

Two supported paths (both feed `AiConfig`, `lib/ai.dart:129-152`):

1. **Build-time dart-define:**
   `flutter run --dart-define=GEMINI_API_KEY=<key>` or
   `flutter build apk --debug --dart-define=GEMINI_API_KEY=<key>`
   (`lib/ai.dart:149`).
2. **On the device:** Settings/Data Ã¢â€ â€™ "Gemini API key" (`lib/features.dart:2550-2555`);
   the dialog stores it through `AppPersistence.saveApiKey`
   (`lib/features.dart:2286-2325`, `lib/persistence.dart:290,315`) and startup
   copies it into `AiConfig` (`lib/main.dart:61-62`).

Nothing is sent until the user switches **Enable AI insights** on
(`lib/features.dart:2725-2735`, `lib/ai.dart:315-320`). The default model is
`gemini-3-flash` (`lib/ai.dart:130`); the key travels in the
`x-goog-api-key` header, never in a URL (`lib/ai.dart:339-347`), and the app
declares `INTERNET` permission for this opt-in path
(`android/app/src/main/AndroidManifest.xml:2-3`). See
[docs/AI_INTEGRATION.md](docs/AI_INTEGRATION.md) for the full contract.

## Charts and visual language

Charts are **bar graphs**, not smooth interpolations: sleep stages are drawn as
coloured horizontal/level bars from real stage slices
(`lib/features.dart:719,880-929`); HR, SpOÃ¢â€šâ€š, stress and HRV trends use
`BarChart`, one bar per real sample with an honest empty state
(`lib/ui.dart:384-479`, `lib/features.dart:440-459`, `lib/screens.dart:531-537,1449`).
Steps use rounded bars with a dashed goal line (`lib/ui.dart:549-610`); metric
tiles have small `SparkBars` (`lib/ui.dart:265-292`). A line-chart primitive
still exists (`lib/ui.dart:333`) and is used only for the activity-rings step
trend (`lib/features.dart:2973-2985`).

## Current-state documentation

- [USER_MANUAL.md](docs/USER_MANUAL.md) Ã¢â‚¬â€ every shipped screen and flow.
- [ARCHITECTURE.md](docs/ARCHITECTURE.md) Ã¢â‚¬â€ layers, class map, data flow, native bridges.
- [API_REFERENCE.md](docs/API_REFERENCE.md) Ã¢â‚¬â€ public Dart API index.
- [TEST_PLAN.md](docs/TEST_PLAN.md) Ã¢â‚¬â€ what the 122 tests cover and what still needs hardware.
- [PERSISTENCE.md](docs/PERSISTENCE.md) Ã¢â‚¬â€ on-disk keys, schema, cache, retention.
- [DATA_FEATURES.md](docs/DATA_FEATURES.md) Ã¢â‚¬â€ export/import, Health Connect, report cache.
- [AI_INTEGRATION.md](docs/AI_INTEGRATION.md) Ã¢â‚¬â€ opt-in Gemini contract and failures.
- [FEATURE_COVERAGE.md](docs/FEATURE_COVERAGE.md) Ã¢â‚¬â€ status of every feature family.

The reverse-engineering notes (`docs/RE_*.md`), critiques, reviews, work logs,
`docs/HARDWARE_GATE.md`, and `docs/ROADMAP.md` are **historical records** and
may describe older states; they are kept as evidence and are not rewritten here.
