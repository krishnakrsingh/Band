# Handover — H59 band companion

**Repo:** `C:\Users\krish\Downloads\Band`
**Product:** Flutter + native Kotlin app `com.h59.h59` for screenless H59
(`H59_BA06`) over BLE.
**Date:** 10 Dec 2026

Read [`AGENTS.md`](../AGENTS.md) first. Docs map: [`docs/README.md`](README.md).

## Objective

Make shipped user flows work end-to-end on real phone + band with strict
honesty. No fabricated band data. Unverified claims must be labelled. The band
is screenless: no watchface, OTA, ECG, GPS, camera, speaker, temperature or
GPS features.

## Verification

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Baseline recorded in `AGENTS.md`: analyze clean / 227 tests / debug APK,
repo-specific re-verification required after changes. **Not re-run in the
current UX/docs session: no Flutter or Dart SDK is installed.** Do not claim
green until all three commands pass on Flutter 3.35.7.

On-air checks require phone + band. Stop `com.qcwireless.qcwatch` first
(single-central BLE).

```powershell
adb devices
adb shell am force-stop com.qcwireless.qcwatch
adb shell cmd bluetooth_manager enable
adb install -r build\app\outputs\flutter-apk\app-debug.apk
```

## Architecture

- `lib/protocol.dart` — 16-byte NUS frames; CRC8 = sum(bytes[0..14]) & 0xFF;
  bc/SPP `BC|type|len u16LE|crc16-modbus(body)|body`; parsers/builders;
  capability bitmap; sleep / sport-plus / naps; call frames.
- `lib/ble.dart` — `BandSource`, `BleBandSource`; scan/connect; NUS + SPP;
  history; live HR; measurements; frame routing.
- `lib/store.dart` — `AppStore`; state; persistence; sync; alerts; call
  actions; `supports()`; raw commands.
- `lib/screens.dart`, `lib/features.dart`, `lib/device_features.dart`,
  `lib/data_features.dart`, `lib/onboarding.dart`, `lib/ui.dart`,
  `lib/theme.dart` — Cupertino UI.
- `lib/push.dart` — notification listener facade; `BandPushBridge`.
- `lib/ai.dart`, `lib/data_features.dart` — opt-in Gemini; aggregated prompt;
  saved reports; export/import.
- Native `android/app/src/main/kotlin/com/h59/h59/` — notification listener,
  call control, find-phone, action button, camera/flashlight/media helpers.

Current UI consolidation audit: [`UX_AUDIT.md`](UX_AUDIT.md).

## Honesty contract

1. Never fabricate band data. Missing values render `—`; empty states say why.
2. Toasts say **sent**, never done/installed/confirmed.
3. `sendRaw` = phone GATT write accepted, not band acknowledgement.
4. Only notification **category bytes** go to the band. No message text, title,
   sender, caller number, package name, or content.
5. Features not verified on hardware are explicitly labelled. Inferred protocol
   payloads are not presented as verified.
6. Sleep score, if shown, is derived in-app, not band-reported.
7. HR "live" requires `LiveHrPhase.locked`; cached values say latest recorded.
8. AI is opt-in; aggregated only; no raw sensor samples; no notification text.

## Verified / unverified

Current truth: code + [`REALNESS.md`](REALNESS.md). Historical critiques,
reviews, roadmaps, stale plans and removed-feature work logs were removed;
Git history retains them.

Evidence currently checked in under `docs/evidence/` may contain historical
on-air logs. Do not claim verification from a deleted or missing artifact.

## Pending user inputs

Gemini API key + optional proxy; release keystore (currently debug-signed);
R8/minify decision; CI/secrets; backup policy; network security configuration;
license; privacy policy; Play Store declarations; real-device screenshots and
on-air verification for inferred / unverified controls.
