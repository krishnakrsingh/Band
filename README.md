# H59 Band Companion

A Flutter companion app for the screenless **H59** smart band (`H59_BA06`),
connected over BLE. It shows real band-derived data; it never fabricates health
readings.

**New agent? Start with [`docs/HANDOVER.md`](docs/HANDOVER.md).**
Follow [`AGENTS.md`](AGENTS.md) for repository rules.

## Build and test

Required by the repository: Flutter 3.35.7 / Dart 3.9.2 / JDK 17.

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Install on a connected device:

```powershell
adb devices
adb -s <device> install -r build\app\outputs\flutter-apk\app-debug.apk
adb shell am force-stop com.qcwireless.qcwatch
```

The vendor app holds the band's GATT connection; stop it before testing.

## Product shape

Five tabs:

- **Today** — heart rate, steps, sleep, battery, highlights, quick actions.
- **Insights** — heart rate / steps / sleep / SpO₂, ranges, statistics,
  optional Gemini report.
- **Track** — band-derived activity, sleep, sport, naps, band workouts.
- **Band** — connection, battery, firmware, find band, last events.
- **Settings** — band and app controls, reminders, alerts, permissions,
  privacy, data, AI, about.

Additional pushed pages include sleep, sport, alarms, vitals, device control,
data, AI, permissions and push rules. See [`docs/UX_AUDIT.md`](docs/UX_AUDIT.md)
for the current audit and a recommended consolidation.

## Privacy and honesty

- Unknown data renders as `—`; nothing is invented.
- Only notification **category bytes** go to the band; message text, titles,
  senders and package names stay on the phone.
- `sendRaw` means the phone's BLE stack accepted a write, **not** band-side
  acknowledgement; toasts say "sent", never "done".
- AI insights are opt-in. Gemini receives aggregated health data, never raw
  sensor samples or notification text. Requires a valid Gemini API key
  (`GEMINI_API_KEY`, or **Settings → AI → Gemini API key**).
- The screenless H59 has no watchface, OTA, camera, ECG, GPS, music, weather,
  contacts, temperature, blood-sugar, UV or body-battery feature.

## Documentation

See [`docs/README.md`](docs/README.md).

Honesty ledger: [`docs/REALNESS.md`](docs/REALNESS.md).
Protocol reverse engineering: `docs/RE_*.md`.
