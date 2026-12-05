# Test plan — current state (26 Nov 2026)

## How to run

```powershell
flutter analyze --no-pub     # No issues found!
flutter test --no-pub        # 122 tests, All tests passed!
```

Both commands were run at HEAD before this document was written. The test
count is **115 tests across 11 files**; the exact count is emitted by
`flutter test --no-pub` and changes as tests are added/removed.

`--no-pub` avoids a network fetch; dependencies are pinned in `pubspec.lock`.

## Coverage by file

| Test file | Tests | What is verified |
|---|---:|---|
| `test/protocol_test.dart` | 24 | CRC/checksum and BCD/LE helpers; exact NUS and bc frame bytes; split-notification resync; capability bitmap and battery; realtime HR/SpO₂/stress/BP; HR/steps/stress/HRV/SpO₂/sleep parsers; model conversions; AI summary shape. |
| `test/data_features_test.dart` | 16 | Versioned JSON/CSV export with UTC stamps; filename sanitising; strict import (wrong marker/version fails, bad rows skipped with warnings); `AiSummaryBuilder` opt-in gate and prompt families; `AiReportStore` history, corrupt blobs, memory fallback and SharedPreferences-backed restart. |
| `test/health_connect_test.dart` | 15 | Pure `Vitals → Health Connect rows` mapping: stable record ids, zero values skipped, day windows capped, duplicate dates not summed, no timestamp-less `hrHistory`, stage layout, offset seconds. |
| `test/robustness_test.dart` | 13 | Sleep stage order/awake minutes and persistence round-trip; sync failures surface `lastError`; transport errors become toasts; stale errors cleared on connect; configurable/periodic sync; `sendRaw` write acceptance; widget tests for AI report caching, live-store export, sleep stage bar graph, and "cached HR is not live". |
| `test/gps_service_test.dart` | 11 | Native fix parsing (including integer coords and null optional fields); invalid maps never become `(0,0)`; native source wins; Dart-only label never claims background recording; permission/notification denials fail closed. |
| `test/transport_features_test.dart` | 10 | Capability gate refuses unknown/unsupported actions; explicit capability request and safe unbind frames; device id persistence/auto-reconnect; HR alert thresholds; capability-gated spot measurement; stress/HRV history; snapshot round-trip; connect-time history. |
| `test/ecg_gps_test.dart` | 8 | ECG maths: empty intervals yield no values, RMSSD/SDNN computed, QTc stays `null`, risk defaults to `unavailable`; GPS Haversine distance, zero pace on identical points, two-point track, valid empty TCX. |
| `test/spo2_hr_test.dart` | 6 | bc `0x2A` hourly maxima + single max; all-zero hour map yields no reading; store keeps spot and series separate from `hrHistory`; `byte3 == 0` stays "searching"; lock/stop transitions; phase status is not a toast. |
| `test/hardware_golden_test.dart` | 6 | Real captured cmd 67 steps (2252), no-data marker, cmd 21 HR history, cmd 55/57 stress/HRV, day aggregation, and live-frame HR gate — decoded from real bytes in `test/hardware_golden_test.dart:15-91`. |
| `test/logging_test.dart` | 5 | Manual log: honest empty state, newest-first ordering/removal, title fallback, versioned JSON round-trip, corrupt blob/future schema degrade to empty. |
| `test/widget_test.dart` | 1 | App smoke test. |
| **Total** | **122** | |

## What the tests deliberately do *not* claim

- **Hardware-in-the-loop is not automated.** The golden tests in
  `test/hardware_golden_test.dart` assert parsers against bytes captured with
  `adb logcat`; they do not connect to a band. The on-device matrix (live HR
  optical lock, spot measurements, haptics, OTA/watchface, 24 h SpO₂) is in
  [HARDWARE_GATE.md](HARDWARE_GATE.md) and is still partly unverified.
- **No live Gemini network test.** `lib/ai.dart` is exercised through typed
  failure paths; a real key, billing and an endpoint call are required for an
  end-to-end report (`lib/ai.dart:315-327,553-580`).
- **No native write test.** Health Connect tests cover pure mapping only
  (`lib/health_connect.dart:243`); native acknowledgement happens in
  `HealthConnectPlugin.kt:49`.
- **No ECG acquisition test.** The maths is tested; the app supplies no sample
  transport (`lib/ecg.dart:54-55,251-284`).
- **No Strava/social flow exists to test** (`lib/features.dart:2528-2546`).

## Adding tests

Keep new tests deterministic and offline: inject fake `BandSource` /
`AiReportStorage` / HTTP clients rather than opening sockets or GATT. Preserve
the golden byte arrays in `test/hardware_golden_test.dart` — they are hardware
truth, not fixtures to tune until green (`docs/HARDWARE_GATE.md:104-108`).
