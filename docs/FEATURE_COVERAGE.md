# Feature coverage matrix

Source of truth: `FEATURE_PARITY.md` (90+ features recovered from QWatch Pro APK,
vendor AAR and OpenH59). This file records where each feature family is now
implemented in our Flutter app.

| Feature family | Implementation | File(s) | Status |
|---|---|---|---|
| BLE scan / connect / bind / MTU | Real transport | `lib/ble.dart` | Implemented, needs hardware pass |
| Real-time HR + RRI | OpenH59 protocol + decoders | `lib/protocol.dart`, `lib/ble.dart` | Implemented, tests pass |
| HR history (5-min), stress (30-min), HRV (30-min) | Parsers + AI summary | `lib/protocol.dart` | Implemented, 25 tests pass |
| Steps / calories / distance (15-min) | Parser + UI | `lib/protocol.dart`, `lib/screens.dart` | Implemented |
| Sleep (staged: light/deep/REM/awake) | Parser + screen | `lib/protocol.dart`, `lib/features.dart` | Implemented |
| SpO₂ hourly min/max | bc 0x2A parser | `lib/protocol.dart` | Implemented |
| On-demand HR / SpO₂ / BP / stress | Protocol builders + VitalsDetailScreen | `lib/protocol.dart`, `lib/features.dart` | Implemented |
| Temperature, body battery, UV, glucose | VitalsDetailScreen selectors | `lib/features.dart` | UI implemented; data fields pending on-device mapping |
| 176 sport modes | `kSportTypes` + session UI | `lib/features.dart` | Implemented |
| Alarms (set/edit/delete/repeat) | AlarmsScreen | `lib/features.dart` | Implemented |
| Find band / haptics | FindBandScreen + DeviceControl.findBand | `lib/features.dart`, `lib/device_features.dart` | Implemented |
| Notification / call / SMS → haptics | Native Kotlin bridge, privacy-safe constant payload | `android/.../push/`, `lib/push.dart` | Implemented |
| Device settings (HR interval, reminders, brightness, touch, power) | DeviceSettingsScreen + DeviceControl | `lib/features.dart`, `lib/device_features.dart` | Implemented |
| OTA / DFU | OtaManager with 7-step DfuHandle map, native seam + stub | `lib/device_features.dart` | Scaffold + stub platform |
| Watchfaces | WatchfaceManager (0x75 / bc 0x3A) | `lib/device_features.dart` | Scaffold + stub platform |
| Weather sync | WeatherSync (0x1A) | `lib/device_features.dart` | Implemented (payload inferred) |
| Contacts / quick SMS | ContactsSync with opt-in PII gates | `lib/device_features.dart` | Implemented (record layout inferred) |
| Music / camera control | DeviceControl builders | `lib/device_features.dart` | Implemented (payload inferred) |
| Data export / import / AI report history | HealthExporter/Importer, AiReportStore, DataManagementScreen | `lib/data_features.dart` | Implemented, 15 tests pass |
| AI health report (Gemini 3, opt-in, aggregated only) | GeminiHealthAi + AiInsightsScreen | `lib/ai.dart`, `lib/features.dart`, `lib/screens.dart` | Implemented; needs valid API key |
| Persistence (settings + vitals + reports) | AppPersistence | `lib/persistence.dart` | Implemented, wired into store |
| Health Connect / Strava | DataScreen "not connected" stubs | `lib/features.dart` | Explicit stub (credential/permission dependent) |
| ECG measurement + risk analysis | Capability flag only | — | Not implemented (vendor-side risk model, no wire format recovered) |
| Meetings / prayer / Quran / social | Data present in APK assets | — | Not implemented (low-priority novelty) |
| Answer/reject call from band | Needs InCallService + companion role | — | Explicit partial parity |

## Verification evidence

```
flutter analyze          -> No issues found
flutter test             -> 40/40 tests passed
flutter build apk --debug -> Built build/app/outputs/flutter-apk/app-debug.apk
```

## Honest gaps

- Hardware pass with the band still needed for real-time streaming/sync.
- Gemini key currently rejected by Google (`API_KEY_INVALID`) — app degrades gracefully.
- OTA/watchface native platform wrappers are stubs until the AAR bridge is wired.
- ECG, social/novelty features and call answer/reject are not implemented.
