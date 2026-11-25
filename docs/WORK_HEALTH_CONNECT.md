# Work: opt-in Android Health Connect export

**Status:** code delivered in the files this work unit owns; **native merge and
device verification are still outstanding**. This document is the merge sheet.

Files added (no existing app file was modified by this work unit):

- `lib/health_connect.dart` — facade + pure mapping
- `android/app/src/main/kotlin/com/h59/h59/health/HealthConnectPlugin.kt`
- `android/app/src/main/kotlin/com/h59/h59/health/HealthConnectRationaleActivity.kt`
- `test/health_connect_test.dart`
- `docs/WORK_HEALTH_CONNECT.md` (this file)

---

## 1. What the feature does

When the user **explicitly opts in**, `HealthConnectApi.writeVitals(vitals)`
writes only band readings that actually exist:

| Dart source | Health Connect record | Permission string |
|---|---|---|
| `DayRecord.steps` (or `Vitals.steps` when no day reports steps) | `StepsRecord` | `android.permission.health.WRITE_STEPS` |
| `DayRecord.distanceKm > 0` | `DistanceRecord` (`Length.meters`) | `android.permission.health.WRITE_DISTANCE` |
| `DayRecord.activeMinutes > 0` | `ExerciseSessionRecord` (`EXERCISE_TYPE_OTHER_WORKOUT`) | `android.permission.health.WRITE_EXERCISE_TIME` |
| `Vitals.heartRate > 0` + `lastSyncAt` | `HeartRateRecord` (one sample) | `android.permission.health.WRITE_HEART_RATE` |
| `SleepSession` | `SleepSessionRecord` with deep/rem/light stages | `android.permission.health.WRITE_SLEEP` |

Non-goals, deliberately enforced in code:

- **No reads** from Health Connect. Only WRITE permissions are requested.
- **No fabrication.** `0` means "no reading" → the row is not created.
  `hrHistory` is not written because it has no per-sample timestamps.
- **No notification text, SMS body, caller number, contact or package name**
  is ever passed to the plugin.
- **No fake success.** The Dart facade compares the native `written` count to
  the rows it sent; a mismatch is a `HealthConnectFailure.writeFailed` error.
  Native insert failures and revoked permissions are typed `PlatformException`s
  that never crash the app.

Daily totals use the band's reporting day as their validity interval (capped at
the real `lastSyncAt`), because the band gives totals without in-day timing.
The exercise session carries a note saying exactly that. Sleep stages are laid
out from the reported deep/REM minutes; the remainder is light sleep, and no
AWAKE stage is invented.

---

## 2. Gradle merge (`android/app/build.gradle.kts`)

Health Connect `connect-client:1.1.0` needs **compileSdk 36 and AGP 8.9.1+**.
This project already has both: Flutter 3.35.7 sets `flutter.compileSdkVersion =
36` and `android/settings.gradle.kts` pins AGP `8.9.1`. The brief's "compileSdk
35" is below the stable SDK requirement; if you intentionally pin compileSdk to
35, use `1.1.0-rc03` and expect to adapt `Metadata.autoRecorded` /
`STAGE_TYPE_*` calls — this plugin was written against **1.1.0 stable**.

The library's minimum SDK is 26, so raise `minSdk` (currently
`flutter.minSdkVersion == 24`):

```kotlin
    defaultConfig {
        applicationId = "com.h59.h59"
        minSdk = maxOf(flutter.minSdkVersion, 26)   // ADD / CHANGE THIS LINE
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
```

Add the two dependency lines to the existing `dependencies` block (keep the
vendor AAR line):

```kotlin
dependencies {
    implementation(files("libs/qring_sdk_1.0.0.60.aar"))
    implementation("androidx.health.connect:connect-client:1.1.0")          // ADD
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.1") // ADD
}
```

`kotlinx-coroutines-android` is required for the suspend `getGrantedPermissions`
and `insertRecords` calls; declaring it explicitly avoids relying on a
transitive version.

---

## 3. AndroidManifest.xml merge

Add these permissions next to the existing `<uses-permission>` tags (top level
of `<manifest>`, before `<application>`):

```xml
    <!-- Opt-in Health Connect export (write-only; no READ permissions). -->
    <uses-permission android:name="android.permission.health.WRITE_STEPS" />
    <uses-permission android:name="android.permission.health.WRITE_DISTANCE" />
    <uses-permission android:name="android.permission.health.WRITE_EXERCISE_TIME" />
    <uses-permission android:name="android.permission.health.WRITE_HEART_RATE" />
    <uses-permission android:name="android.permission.health.WRITE_SLEEP" />
```

Add Health Connect package visibility to the **existing** `<queries>` element:

```xml
    <queries>
        ... existing entries ...
        <package android:name="com.google.android.apps.healthdata" />
    </queries>
```

Without this, `HealthConnectClient.getSdkStatus()` can report unavailable on
Android 11+ because of package-visibility restrictions.

Add the rationale surface inside `<application>` (the Kotlin class is already
in the folder this work unit owns):

```xml
        <!-- Health Connect "privacy policy" link, Android 13 and below. -->
        <activity
            android:name=".health.HealthConnectRationaleActivity"
            android:exported="true"
            android:label="Health Connect privacy">
            <intent-filter>
                <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE" />
            </intent-filter>
        </activity>

        <!-- Same rationale, Android 14+ platform Health Connect. -->
        <activity-alias
            android:name=".health.ViewPermissionUsageActivity"
            android:exported="true"
            android:targetActivity=".health.HealthConnectRationaleActivity"
            android:permission="android.permission.START_VIEW_PERMISSION_USAGE">
            <intent-filter>
                <action android:name="android.intent.action.VIEW_PERMISSION_USAGE" />
                <category android:name="android.intent.category.HEALTH_PERMISSIONS" />
            </intent-filter>
        </activity-alias>
```

Optional (only if you want Health Connect to launch your onboarding): add an
`androidx.health.ACTION_SHOW_ONBOARDING` activity + alias. The app already has
its own onboarding, so this merge sheet omits it.

Play Console note: when you publish, declare write access for Steps, Distance,
ExerciseTime, HeartRate and Sleep in the Health apps declaration form and keep
the rationale text above identical to the submitted privacy policy.

---

## 4. Native registration (`android/app/src/main/kotlin/com/h59/h59/MainActivity.kt`)

Add the import and the registration guard inside `configureFlutterEngine`:

```kotlin
import com.h59.h59.health.HealthConnectPlugin
```

```kotlin
        if (!flutterEngine.plugins.has(HealthConnectPlugin::class.java)) {
            flutterEngine.plugins.add(HealthConnectPlugin())
        }
```

The channel name is `com.h59.h59/health_connect` on both sides. Without this
registration every Dart call fails closed with
`HealthConnectFailure.pluginMissing`.

---

## 5. Dart wiring (`lib/main.dart`)

Add the import:

```dart
import 'health_connect.dart';
```

**The one-line wiring call**, placed in the user's explicit opt-in action (for
example an "Export to Health Connect" row you add to `DataScreen`/settings):

```dart
await HealthConnectApi.writeVitals(store.vitals);
```

Guard it with the user's persisted opt-in boolean (owned by you) and with the
API's own state checks; never call it automatically on startup or after sync:

```dart
if (await HealthConnectApi.isAvailable()) {
  if (!await HealthConnectApi.hasPermissions()) {
    await HealthConnectApi.requestPermissions();
  }
  final result = await HealthConnectApi.writeVitals(store.vitals);
  store.showMessage('Exported ${result.written} records to Health Connect');
}
```

Wrap the block in `on HealthConnectException catch (e)` and show
`e.message`; never show a success toast when an exception was thrown. On
non-Android builds `isAvailable()`/`hasPermissions()` return `false` and
`writeVitals()` throws `unavailable` — nothing is sent.

Public API:

- `Future<bool> HealthConnectApi.isAvailable()`
- `Future<bool> HealthConnectApi.hasPermissions()`
- `Future<bool> HealthConnectApi.requestPermissions()`
- `Future<HealthConnectWriteResult> HealthConnectApi.writeVitals(Vitals vitals)`
- Pure logic: `List<HcRecord> buildHealthConnectRecords(Vitals vitals, {DateTime? now})`
- Typed errors: `HealthConnectFailure` / `HealthConnectException`

Native error codes → Dart reasons:

| Native code | Dart reason |
|---|---|
| `HC_UNAVAILABLE`, `HC_UPDATE_NEEDED` | `unavailable`, `updateNeeded` |
| `HC_PERMISSION_DENIED` | `permissionDenied` |
| `HC_NO_ACTIVITY`, `HC_NO_CONTEXT` | `noActivity` |
| `HC_BUSY` | `busy` |
| `HC_BAD_ARGS`, `HC_BAD_RECORD` | `invalidData` |
| `HC_WRITE_FAILED` | `writeFailed` |
| anything else / missing plugin | `unknown`, `pluginMissing` |

---

## 6. Verification performed here

- `flutter test --no-pub test/health_connect_test.dart` — 14/14 pass. The new
  tests cover pure mapping only (no MethodChannel mocks, no Android required):
  zero-value skipping, per-day rows, window capping, dedupe, HR timestamp
  requirement, sleep staging, future-day skipping, and wire-map shape.
- `./gradlew :app:compileDebugKotlin` — **passed** in a throwaway copy of the
  project with exactly the §2–§4 snippets applied (compileSdk 36 / AGP 8.9.1 /
  minSdk 26 / `connect-client:1.1.0` / coroutines 1.10.1). The two Kotlin
  warnings in that build come from unrelated pre-existing files.
- `flutter analyze --no-pub` — **No issues found** at final verification
  (the new Dart files produce no diagnostics).
- `flutter test --no-pub` — **All tests passed** at final verification,
  including all 14 tests in `test/health_connect_test.dart`.

## 7. Still unverified (must be checked after merge)

1. **Final in-repo build** — Kotlin compilation was verified in a throwaway
   copy, but the real `build.gradle.kts` / manifest / `MainActivity.kt` were not
   modified by this work unit. Run a full `flutter build apk --debug` in the
   real project after applying §2–§4.
2. **On-device Health Connect flow** — permission dialog, actual `insertRecords`
   result, Android 13 APK vs Android 14+ platform Health Connect, and
   `SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED` handling are not verified without
   a physical device.
3. **Data correctness on hardware** — the band must genuinely populate
   `Vitals.days`, `Vitals.sleep`, `Vitals.steps`, `Vitals.heartRate` and
   `lastSyncAt` for this export to contain real rows; the current app's BLE sync
   routing is owned by another agent. If those fields are empty, the export
   truthfully writes nothing.
4. **Play Console declaration / privacy-policy parity** — not checked here.
5. **Duplicate-write behaviour** — repeated exports create new rows for the
   same intervals (no `clientRecordId` dedupe). Health Connect aggregates steps
   across sources; if repeated exports are observed to double-count, add stable
   `clientRecordId`s in a follow-up. No data is invented either way.
