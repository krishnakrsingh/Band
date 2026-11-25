# Work record — ECG acquisition UI (#20) and GPS run tracking UI (#16)

**Scope owned by this work:** `lib/ecg.dart`, `lib/gps_tracking.dart`,
`lib/features.dart` (two additive constructor parameters only), and this file.
No pub dependencies added. No native code, permissions, MethodChannel or BLE
command was added: hardware acquisition remains an injected responsibility.

**Date:** 2026-11-23. **Flutter:** 3.35.7 (`C:\src\flutter\bin`).

---

## 1. Exact protocol facts used

All facts below are taken from the reverse-engineering documents in `docs/`;
none were guessed. Confidence tags are the documents' own tags.

### 1.1 ECG

| Fact | Value | Confidence / source |
|---|---|---|
| QRing vendor ECG command constants | `CMD_HEALTH_ECG_START = 0x6C`, `CMD_HEALTH_ECG_DATA = 0x6D`, `CMD_HEALTH_PPG_DATA = 0x6E`, `CMD_ECG_STATUS_DATA = 0x6F`, `CMD_ECG_MEASURE_TIME = 0x70` | HIGH, `javap -constants` of shipped AAR — `RE_VENDOR_SDK.md` §4.5 |
| Capability flag | `action_support_ecg`; posture variant `action_ecg_contact_on_back` | DEX string/capability flag — `FEATURE_PARITY.md` §1.2, F-201 |
| Device-initiated notification | type `63` = ECG lead | HIGH, `DeviceNotifyRsp.TYPE_*` — `RE_VENDOR_SDK.md` §5.8 |
| Raw ECG carrier | `com.oudmon.ble...rsp.HealthEcgRsp` | SDK API inventory — `FEATURE_PARITY.md` §1.4 |
| **Protocol conflict** | QWatch Pro firmware drives ECG with command `0x78` (start / status / stop), while the vendor command table assigns `0x78` to `CMD_PHONE_SPORT_N0TIFY` | HIGH, decompiled `EcgActivity.M/i0`, `K9.i/j`, `O6.k.a` — `RE_QWATCH_PROTOCOL.md` §4; vendor table `RE_VENDOR_SDK.md` §4.5 |
| Vendor analysis schema (reference only, not implemented) | `":measurement-3/schema-1/window-500-30500/display-1/qrs-fallback/native-nn-hrv-7-count2-st-candidate-qtc-4-heart-rr-8-st-2:"` | HIGH, Room schema string — `RE_QWATCH_PROTOCOL.md` §6 |
| Risk provider modes and rule version | vendor uses `provider_mode = demo/estimated/unavailable` + `rule_version` + `ecg_risk_disclaimer`; parity guidance says label derived values "estimated", never a clinical result | `FEATURE_PARITY.md` §5.2 and F-205 |
| Failure states to surface | not worn, not calibrated, charging, electrode hint | `ecg_measure_failed*`, `ecg_measure_not_worn`, `ecg_measure_charging` — `FEATURE_PARITY.md` F-206 |

The command bytes above are exposed as documented constants in `lib/ecg.dart`
(`kEcgVendorStartCommand` … `kEcgVendorMeasureTimeCommand`, `kEcgQwatchCommand`,
`kEcgCapabilityFlag`). **They are never written to the radio by this work.**
Because `0x78` is ambiguous across firmware generations, no ECG opcode is sent
until a protocol-generation check exists.

### 1.2 GPS

| Fact | Value | Confidence / source |
|---|---|---|
| QWatch Pro GPS activities | `GpsActivity`, `GpsPrepareActivity`, `GpsRunActivity`, `GpsMapActivity`, `GpsHistoryActivity`, foreground `TrackingService` | HIGH, DEX activity inventory — `RE_QWATCH_PROTOCOL.md` §6; `FEATURE_PARITY.md` §1.5 |
| Storage / export | `gps_detail`, `strava_gps_export`, `StravaGpsTrack`, `StravaPoint` | HIGH, Room schema + classes — `FEATURE_PARITY.md` §1.1, `RE_QWATCH_PROTOCOL.md` §8 |
| TCX export | `<?xml version="1.0" encoding="UTF-8"?><TrainingCenterDatabase … Sport="Running">` | HIGH, DEX string — `RE_QWATCH_PROTOCOL.md` §8 / F-307 |
| Vendor GPS command | `CMD_GPS_ONLINE / CMD_CLOSE_BLUE_TOOTH = 0x54` | HIGH — `RE_VENDOR_SDK.md` §4.5 |
| Device notify type | `32` = GPS | HIGH — `RE_VENDOR_SDK.md` §5.8 |
| Large-data action | `ACTION_Location_Protocol = 32 (0x20)` | HIGH — `RE_VENDOR_SDK.md` §3.5 |
| Capability flag | `Action_GPSSupport` (+ `Action_gpsLocationTime`, `Action_Gps_Warming`) | `FEATURE_PARITY.md` §1.2 |
| Native dependency | foreground location service + permission grant; pure Dart cannot provide background fixes | `FEATURE_PARITY.md` §5.2, F-305 |

Constants are exposed in `lib/gps_tracking.dart` as `kGpsVendorOnlineCommand`,
`kGpsDeviceNotifyType`, `kGpsLocationAction`, `kGpsCapabilityFlag`. No command is
sent and no permission is requested.

---

## 2. Real vs honest stub

### 2.1 `lib/ecg.dart`

| API | Status | What actually happens |
|---|---|---|
| `EcgSession` | **Real (model)** | Immutable recording: samples (mV), sample rate, duration, nullable QTC/RMSSD/SDNN, risk, rule version, source. Missing values stay `null`/`—`; no zero is fabricated. |
| `EcgDerivedMetrics.fromRrIntervalsMs` | **Real (pure maths)** | Computes RMSSD (`sqrt(mean(ΔRR²))`) and SDNN (`sqrt(mean((RR−mean)²))`) from supplied R–R intervals. QTc deliberately stays `null`: a validated QT interval is not available, so no clinical-looking number is invented. |
| `EcgWaveformPainter` / `EcgWaveform` | **Real (rendering)** | `CustomPainter` draws a gridded polyline from the supplied samples; shows "No waveform captured" when fewer than two samples exist. |
| `EcgGuideScreen` | **Real UI / stub acquisition** | Wear/calibrate/still/electrode instructions, capability warning when `action_support_ecg` is absent, "not a medical device" disclaimer, no clinical claims. Buttons navigate to measure/history. |
| `EcgMeasureScreen` | **Real UI / stub transport** | Start/stop through injected `Future<void> Function(bool start)`; accumulates samples from an injected `Stream<List<double>>`; progress = captured samples ÷ (rate × target seconds), so it is 0 without samples. Default control throws `UnsupportedError('ECG unavailable on this band/firmware')`; default stream is empty. Failures are shown inline, never swallowed. |
| `EcgResultScreen` | **Real UI / stub risk engine** | Waveform + derived values (blank when unavailable); risk label can only be `'estimated'` or `'unavailable'`; shows `rule_version`, source and the disclaimer. No diagnosis, no clinical score, no 6-dimension risk report. |
| `EcgHistoryScreen` | **Real UI / in-memory** | Lists sessions supplied by the caller; empty state is explicit. No persistence layer added. |

Risk state is an enum with exactly two values (`EcgRiskStatus.estimated`,
`EcgRiskStatus.unavailable`) and `ecgRiskLabel` maps only to the two literal
strings. There is no code path that can render a diagnosis or a numeric risk.

### 2.2 `lib/gps_tracking.dart`

| API | Status | What actually happens |
|---|---|---|
| `GpsPoint`, `GpsTrack` | **Real (model)** | Timestamped positions; immutable track with point list, start/end, duration. |
| `haversineMeters` | **Real (pure maths)** | Great-circle distance, Earth radius 6 371 000 m, `asin(sqrt(h))` with clamped argument. |
| `GpsTrack.distanceMeters` / `paceSecondsPerKm` | **Real (derived)** | Summed Haversine segments and duration ÷ distance; `null` pace when < 1 m or no elapsed time. |
| `gpsTrackToTcx` / `exportTcx` | **Real (export)** | Garmin `TrainingCenterDatabase` TCX string with `Sport="Running"`, UTC `<Id>`, `<Lap StartTime>`, `<TotalTimeSeconds>`, `<DistanceMeters>` and one `<Trackpoint>` per injected point; empty tracks produce a valid zero-valued document. |
| `GpsTrackingScreen` | **Real UI / stub location source** | Start/stop/pause/resume driven by the phone clock and an injected `Stream<GpsPoint?>`; live distance/pace from real points only; history list; TCX preview dialog. Default stream emits nothing and the screen states `GPS requires location permission / native service`. No permission request, no foreground service, no band GPS command, no map tile or calorie estimate. |

`null` stream events mean "no fix" and are ignored rather than plotted at
(0, 0). Nothing is invented to make a route look complete.

### 2.3 `lib/features.dart`

Additive-only: `VitalsDetailScreen({..., onOpenEcg})` and
`SportScreen({..., onOpenGps})`. Both parameters are optional `VoidCallback`s.
Existing constructors (`VitalsDetailScreen(store:, initialIndex:)`,
`SportScreen(store:)`) still compile unchanged. When a callback is omitted the
screens push `EcgGuideScreen` / `GpsTrackingScreen` directly, so the link works
even before the host app routes it. The old "Phone location tracking is not
enabled in this build" row now opens the honest GPS screen instead.

---

## 3. Verification

Commands were run in `C:\Users\krish\Downloads\band` with
`$env:Path='C:\src\flutter\bin;'+$env:Path`.

### 3.1 Targeted static analysis of the three owned files

```
$ flutter analyze lib/ecg.dart lib/gps_tracking.dart lib/features.dart
Analyzing 3 items...
No issues found! (ran in 4.0s)
```

### 3.2 Test suite

```
$ flutter test
...
00:00 +40: All tests passed!
```

40/40 pass (existing parser/JSON/smoke tests; none of them exercise the new
screens — see Limitations).

### 3.3 Repository-wide analysis — honest status

`flutter analyze` was **not clean at the time of this work** because other
files are being edited concurrently by other agents; none of those files are in
this work's write scope. Observed outputs in sequence:

1. `lib/logging.dart` errors (`use_of_void_result`, `unchecked_use_of_nullable_value`) — fixed by another agent during this work.
2. `lib/screens.dart` — five `Undefined name 'onFeature'` errors at lines 910, 917, 924, 931, 939 — fixed by another agent during this work.
3. Final observed run still reported, in files owned by others:
   `lib/ble.dart:88` info `unnecessary_getters_setters`;
   `lib/ble.dart:105` error missing `BandSource` implementations;
   `lib/ble.dart:146,147` unused fields;
   `lib/device_features.dart:627,664` errors missing `DfuPlatform.cancel`.

   ```
   $ flutter analyze
   Analyzing band...
      info - Unnecessary use of getter and setter to wrap a field - lib\ble.dart:88:15 - unnecessary_getters_setters
     error - Missing concrete implementations ... - lib\ble.dart:105:7 - non_abstract_class_inherits_abstract_member
   warning - The value of the field '_measuringRtype' isn't used - lib\ble.dart:146:8 - unused_field
   warning - The value of the field '_measureSamples' isn't used - lib\ble.dart:147:30 - unused_field
     error - Missing concrete implementation of 'abstract class DfuPlatform.cancel' - lib\device_features.dart:627:7 - non_abstract_class_inherits_abstract_member
     error - Missing concrete implementation of 'abstract class DfuPlatform.cancel' - lib\device_features.dart:664:7 - non_abstract_class_inherits_abstract_member
   6 issues found. (ran in 4.0s)
   ```

None of those issues is in `ecg.dart`, `gps_tracking.dart` or `features.dart`;
the targeted analysis in §3.1 is the evidence for the files owned here.

Final observed repository-wide run (later in this work, while other agents
continued editing) was down to four issues, all still outside the write scope:

```
$ flutter analyze
Analyzing band...

   info - Unnecessary use of getter and setter to wrap a field - lib\ble.dart:88:15 - unnecessary_getters_setters
  error - Missing concrete implementations of 'getter abstract class BandSource._preferredDeviceId', 'getter abstract class BandSource.preferredDeviceId', 'setter abstract class BandSource._preferredDeviceId', and 'setter abstract class BandSource.preferredDeviceId' - lib\ble.dart:105:7 - non_abstract_class_inherits_abstract_member
  error - Missing concrete implementation of 'abstract class DfuPlatform.cancel' - lib\device_features.dart:627:7 - non_abstract_class_inherits_abstract_member
  error - Missing concrete implementations of 'abstract class WatchfacePlatform.cancel', 'abstract class WatchfacePlatform.install', and 'getter abstract class WatchfacePlatform.events' - lib\device_features.dart:992:7 - non_abstract_class_inherits_abstract_member

4 issues found. (ran in 14.6s)

Exit code: 1
```

Targeted re-analysis after that run was still clean:

```
$ flutter analyze lib/ecg.dart lib/gps_tracking.dart lib/features.dart
Analyzing 3 items...
No issues found! (ran in 5.2s)
```

---

## 4. Limitations / not verified

- **No hardware-in-the-loop run.** ECG opcode generation (`0x6C…0x70` vs the
  conflicting `0x78`), `HealthEcgRsp` framing, sample rate and electrode posture
  still need a real band. This work only builds the UI and the injection seams.
- **No native location service or permission flow.** GPS draws only points
  actually injected; background tracking, A-GPS warming and map display remain
  unimplemented (F-305 partial, F-306 absent).
- **No persistence** for ECG sessions or GPS tracks beyond the lifetime of the
  screen; history lists are in-memory.
- **QTc is intentionally unimplemented.** A real QT measurement requires a
  validated algorithm/regulatory review; the field stays `null`.
- **No new tests were added** because the write scope excludes `test/`. The
  pure-Dart Haversine, TCX and RMSSD/SDNN functions are deterministic and
  unit-testable once a test file can be added.

**VERDICT: PASS** for the scoped deliverables (three owned files analyze clean,
40/40 tests green, documentation complete); repository-wide `flutter analyze`
remains RED for unrelated concurrent edits in `ble.dart` / `device_features.dart`.
