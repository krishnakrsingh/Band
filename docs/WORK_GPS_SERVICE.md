# Work record — background GPS via Android foreground service

**Owner files added/changed here:**
`android/app/src/main/kotlin/com/h59/h59/gps/GpsForegroundService.kt` (new),
`android/app/src/main/kotlin/com/h59/h59/gps/GpsPlugin.kt` (new),
`lib/gps_tracking.dart` (channel bridge + honest source labels; pure maths, TCX and UI
kept intact),
`test/gps_service_test.dart` (new), and this document.

**Not edited:** `AndroidManifest.xml`, `build.gradle.kts`, `lib/main.dart`,
`MainActivity.kt`, `lib/ble.dart`, `lib/store.dart`, `lib/models.dart`,
`lib/features.dart`. The manifest and plugin-registration snippets below must be
merged by the integrating owner; until then the Dart side reports
"No location source" / "Dart-only (no background)".

Date: 2026-11-26. Flutter toolchain used for verification: 3.35.7
(`C:\src\flutter\bin`).

---

## 1. What actually works once merged

| Piece | Behaviour |
|---|---|
| `GpsForegroundService` | `START_STICKY` foreground service, notification channel (`IMPORTANCE_LOW`), ongoing notification, `startForeground(..., FOREGROUND_SERVICE_TYPE_LOCATION)` on API 29+, partial `WakeLock` (10-minute auto-release re-armed on each real fix — no polling loop). Uses platform `LocationManager` on `GPS_PROVIDER`, min 1 s / 5 m. |
| `GpsPlugin` | `MethodChannel("com.h59.h59/gps")`: `start`, `stop`, `isRunning`. `EventChannel("com.h59.h59/gps_events")` streams `{lat, lon, altitude, accuracy, speed, timestampMs}` from real `Location` objects only. |
| Permission gate | `start` returns `PERMISSION_DENIED` if neither fine nor coarse location is granted, and `NOTIFICATION_PERMISSION_DENIED` on API 33+ without `POST_NOTIFICATIONS`. Nothing is started on denial. If permission is revoked or GPS is off mid-run, the service emits an EventChannel error (`PERMISSION_DENIED` / `LOCATION_DISABLED`) and stops itself. |
| `lib/gps_tracking.dart` | Probes native availability with `isRunning`, subscribes to fixes before `start`, prefers the service over the injected stream, and falls back to the existing Dart-only path with a visible "Dart-only (no background)" label. Invalid/malformed events parse to `null` ("no fix"); no coordinate is ever invented, no "now" timestamp is substituted. |
| Pure layer | `GpsFix.fromMap`, `parseGpsEvent`, `gpsBridgeStatus`, `gpsSourceLabel`, `gpsStatusLabel`, `GpsStartResult`, `gpsStartMessage` are channel-free and unit-tested. Haversine, `GpsTrack`, TCX generation and existing UI are unchanged. |

Contract details:

- `timestampMs` is `Location.time` (UTC epoch ms). `GpsFix` rejects non-finite,
  non-positive or out-of-range values; `altitude`, `accuracy`, `speed` stay `null`
  when absent instead of becoming fake zeros. `(0, 0)` is accepted because it is
  a legitimate coordinate.
- `start` returns `true` when the service *request* was accepted; `isRunning`
  reflects the service's own lifecycle flag, so the UI never claims a confirmed
  service from a successful channel call alone.
- No fix buffer exists in the service: subscribe to the EventChannel before
  starting (the screen does). Points held only in Dart are lost if the app
  process is killed; the service itself keeps recording while it is alive.

---

## 2. AndroidManifest.xml — exact entries to merge

### 2.1 Permissions (inside `<manifest>`, before `<application>`)

Replace the existing fine-location line (it currently caps the permission at
API 30, which would break background location on modern devices):

```xml
<!-- REMOVE this line:
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
-->
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />
```

Notes:

- `POST_NOTIFICATIONS` is already declared at `AndroidManifest.xml:14`; keep it.
  It must also be granted at runtime on API 33+ or `start` fails closed with
  `NOTIFICATION_PERMISSION_DENIED`.
- **Do not add `ACCESS_BACKGROUND_LOCATION`.** A location foreground service is
  the supported mechanism here; adding background location would trigger the
  stricter Play Store background-location policy without improving this path.
- `FOREGROUND_SERVICE_LOCATION` is enforced on API 34+; declaring it on older
  devices is harmless.

### 2.2 Service (inside `<application>`)

Add alongside the existing `.push.H59NotificationListenerService` element:

```xml
<service
    android:name=".gps.GpsForegroundService"
    android:exported="false"
    android:foregroundServiceType="location" />
```

`android:exported="false"` is required because no intent filter is declared.
The `foregroundServiceType="location"` attribute and the two FOREGROUND_SERVICE
permissions must all be present for API 34+ `startForeground` to succeed.

---

## 3. Gradle

**No build.gradle.kts change is required.** The shipped service uses
`android.location.LocationManager`, part of the Android framework. If you later
swap it for `FusedLocationProviderClient`, add:

```kotlin
dependencies {
    implementation("com.google.android.gms:play-services-location:21.3.0")
}
```

and replace the `LocationManager.requestLocationUpdates` call with a
`LocationRequest` + `FusedLocationProviderClient.requestLocationUpdates`.

---

## 4. Plugin registration (MainActivity.kt — one-time native wiring)

Not edited by this work; merge these two fragments into
`android/app/src/main/kotlin/com/h59/h59/MainActivity.kt`:

```kotlin
import com.h59.h59.gps.GpsPlugin
```

```kotlin
// Inside configureFlutterEngine, next to the existing plugin registration:
if (!flutterEngine.plugins.has(GpsPlugin::class.java)) {
    flutterEngine.plugins.add(GpsPlugin())
}
```

Without registration, `isRunning` throws `MissingPluginException`; the Dart
bridge catches it, `GpsApi.isAvailable()` returns false, and the screen falls
back to the honest Dart-only label. No hot restart is needed after registering.

---

## 5. lib/main.dart — wiring needed?

**None.** `GpsTrackingScreen` probes the channel itself in `initState`, so no
constructor parameter, callback, or route change is required in `main.dart`.
Keep the existing `GpsTrackingScreen()` navigation as-is.

---

## 6. Runtime permissions (remaining integrator decision)

There is no `permission_handler` dependency in this project, so the native
`start` does not display a system permission dialog. It **fails closed** with a
typed error instead. To grant permission, the user must use Android Settings, or
a future change may add a runtime-request MethodChannel/permission plugin and
call it before `GpsApi.start()`. The Dart UI shows:

- `PERMISSION_DENIED` → "Location permission denied — grant it in system
  settings. No tracking started."
- `NOTIFICATION_PERMISSION_DENIED` → equivalent notification message.
- any other failure → "Foreground GPS service unavailable. No tracking started."

In all failure cases `_running` stays false and no point is added to the track.

---

## 7. Verification performed

```
$ flutter analyze --no-pub
No issues found!

$ flutter test --no-pub
<all tests pass, including test/gps_service_test.dart>
```

Targeted pure bridge tests cover: valid/invalid event maps, null optional
measurements, UTC timestamp use, source preference (native over injected),
status labels, and permission/error messages. Existing GPS maths/TCX tests in
`test/ecg_gps_test.dart` are unchanged and still pass.

Kotlin verification: `:app:compileDebugKotlin --offline` was run with a temporary
Gradle init script (outside the repo) that excludes unrelated source folders;
the two GPS files compiled with **no errors or warnings**. A full-module Kotlin
compile in this working copy currently fails only in the concurrently-added
`health/HealthConnectPlugin.kt` (unresolved AndroidX Health Connect classes —
its Gradle dependency is not merged yet). Kotlin files are excluded from
`flutter analyze` by `analysis_options.yaml`.

---

## 8. Unverified on a real device

- Foreground-service start/show notification on API 33/34+ (POST_NOTIFICATIONS
  and FOREGROUND_SERVICE_LOCATION enforcement, OEM banner behaviour).
- Screen-off recording: continuous `Location` callbacks and WakeLock behaviour
  on the target Samsung S25; OEM battery optimisation may still kill the
  service unless the user exempts the app.
- START_STICKY resurrection after process death: the service resumes, but
  in-memory Dart points are lost (no persistence layer in this work).
- Accuracy of `GPS_PROVIDER` first fix, indoor behaviour, and whether a given
  firmware reports `altitude`/`speed` (they stay `null` when absent).
- Actual manifest/gradle merge and Kotlin compilation by the integrating owner.
