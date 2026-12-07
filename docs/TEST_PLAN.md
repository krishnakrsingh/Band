# Test plan — current state (07 Dec 2026)

## How to run

```powershell
flutter analyze --no-pub     # No issues found!
flutter test --no-pub        # 207 tests, All tests passed!
```

Both commands were run after the slop-audit removal phases (watch/display stack,
GPS run, Health Connect, file transfer, duplicate device screen, push rewire,
Data merge, Vitals capability gating) and after the action-button / phone-camera
change. The test count is **207 tests across 29 files**; the exact count is
emitted by `flutter test --no-pub` and changes as tests are added/removed.

`--no-pub` avoids a network fetch; dependencies are pinned in `pubspec.lock`.

## Coverage by file

| Test file | What is verified |
|---|---|
| `protocol_test.dart` | CRC/checksum and BCD/LE helpers; exact NUS and bc frame bytes; split-notification resync; capability bitmap and battery; realtime HR/SpO₂/stress/BP; HR/steps/stress/HRV/SpO₂/sleep parsers; model conversions. |
| `hardware_golden_test.dart` | Real captured cmd 67 steps, no-data marker, cmd 21 HR history, cmd 55/57 stress/HRV, day aggregation, live-frame HR gate — decoded from real bytes. |
| `hr_truth_test.dart` | Heart-rate truth regressions from the real 5 Dec capture: cmd 21 anchor never decodes as live HR; the band-reported interval drives the history axis; dropped frames don't shift samples; live samples stay out of `hrHistory`; canonical timeline merge; Insights HR window. |
| `transport_features_test.dart` | Capability gate refuses unknown/unsupported actions; capability request and unbind frames; device id persistence/auto-reconnect; HR alert thresholds; snapshot round-trip. |
| `vitals_gating_test.dart` | The Vitals selector offers only metrics the band's capability bitmap reports, and names the hidden ones. |
| `data_features_test.dart` | Versioned JSON/CSV export with UTC stamps; filename sanitising; strict import (bad rows skipped with warnings); `AiSummaryBuilder` opt-in gate; `AiReportStore` history, corrupt blobs, memory fallback and SharedPreferences-backed restart. |
| `data_screen_test.dart` | The single Data screen: sync hero, retention, and merged export/import rows. |
| `persisted_ai_consent_test.dart` | AI opt-in consent survives a restart and defaults to off. |
| `band_push_bridge_test.dart` | Only a push category byte is ever sent, only when the native event says buzz; no category → nothing; the 0x72 frame carries the type byte alone. |
| `band_actions_test.dart` | Band events: find-phone on/off, touch-gesture kind + app state, camera realtime, cmd 0x02 camera action decode; action-1 bursts open the phone camera app while actions 2/3 are ignored; store dispatch to the native find-phone/action-button channels; quick call; manual-HR gesture measures once and only while connected. |
| `band_taps_test.dart` | Action-button burst counting: single/double/triple, >3 = triple, window boundary, two decode paths count one press, per-press count/gap, action encode/decode and labels. |
| `push_rules_test.dart` | Band-alerts rules screen: master switch, notification-access row and one switch per category through the injectable gateway. |
| `device_notify_test.dart` | DEVICE_NOTIFY (0x73) decode from captured frames; store toast / quiet-hours behaviour. |
| `call_control_test.dart` | Band call control: cmd 0x11 action mapping, 0x73 type 6 gesture, `BleBandSource` routing, store → `CallControlApi` with honest toasts. |
| `sport_plus_test.dart` | Sport-plus history: bc 0x41/0x43 golden requests, summary TLV parse, layout/details parse, collector flow, Sport screen workout list. |
| `sport_session_test.dart` | Band sport session cmd 0x77 golden frames; start/stop only when connected. |
| `nap_protocol_test.dart` | Nap/lunch-sleep bc 0x3E body parse (single + multi-day, truncation safety), Track rows, honest empty state. |
| `spo2_hr_test.dart` | bc 0x2A hourly maxima; store keeps spot and series separate from `hrHistory`; searching/lock/stop transitions. |
| `robustness_test.dart` | Sleep stage order/awake minutes and persistence; sync failures surface `lastError`; transport errors become toasts; stale errors cleared on connect; `sendRaw` acceptance; widget tests for AI report caching, live-store export, sleep stage bar graph. |
| `alarms_persistence_test.dart` | Alarm list survives a restart. |
| `reconnect_backoff_test.dart` | Exponential reconnect policy (5 s → 60 s cap) and reset. |
| `lifecycle_resume_test.dart` | Sync on resume only when connected and auto-sync is on. |
| `real_data_test.dart` | End-to-end store behaviour with a capturing source on realistic readings. |
| `flow_fixes_test.dart` | Regression fixes for navigation/data flow. |
| `today_screen_test.dart` | Today Highlights: sleep header gets the real stage bar; falls back to the steps chart. |
| `track_screen_test.dart` | Track page honest empty state, band-derived values, no manual logging UI. |
| `wipe_all_data_test.dart` | "Delete all data on this phone" confirm/cancel behaviour and in-memory reset. |
| `widget_test.dart` | App smoke test. |

## What the tests deliberately do *not* claim

- **Hardware-in-the-loop is not automated.** Golden tests assert parsers against
  bytes captured with `adb logcat`; they do not connect to a band. The on-device
  matrix is in [HARDWARE_GATE.md](HARDWARE_GATE.md) and is still partly unverified.
- **No live Gemini network test.** `lib/ai.dart` is exercised through typed
  failure paths; a real key and endpoint are required for an end-to-end report.
- **No push buzz test on hardware.** The native decision (`buzz` flag) and the
  Dart frame are unit-tested; the band's actual buzz is unverified.

## Adding tests

Keep new tests deterministic and offline: inject fake `BandSource` /
`AiReportStorage` / HTTP clients rather than opening sockets or GATT. Preserve
the golden byte arrays in `test/hardware_golden_test.dart` — they are hardware
truth, not fixtures to tune until green (`docs/HARDWARE_GATE.md:104-108`).
