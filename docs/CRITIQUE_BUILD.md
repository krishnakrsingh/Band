# Build & Release Critique — H59 Flutter Companion

**Reviewer stance:** build/release critic. No application source was modified.
**Scope inspected:** `pubspec.yaml`, `pubspec.lock`, `android/app/build.gradle.kts`,
`android/settings.gradle.kts`, `android/build.gradle.kts`,
`android/gradle/wrapper/gradle-wrapper.properties`, `android/gradle.properties`,
`android/local.properties`, both manifest source sets + main manifest,
`analysis_options.yaml`, `lib/main.dart`, `lib/ble.dart`, `lib/ai.dart`,
`lib/onboarding.dart`, native push Kotlin sources, README, and all of `docs/`.

---

## 0. Verdict

**Release readiness: 3 / 10.**

This is a well-structured **debug prototype**, not a releasable Android app. It builds
and analyzes cleanly on the machine it was developed on, but it cannot go to a store
or even be handed to a third party as a release artifact: release is signed with the
**public debug key**, the release manifest **forgets `INTERNET`** so the headline AI
feature is dead in release builds, the native permission bridge **never asks for its
runtime permissions**, and the build documentation is **fiction** — it describes a
toolchain and Gradle versions that are not on disk.

The code quality and privacy engineering in `lib/` and the Kotlin bridge are genuinely
good. The release engineering around them is not.

### What I actually verified (not what the docs claim)

```
flutter --version  -> Flutter 3.35.7 • stable • revision adc9010625 • Dart 3.9.2
java -version      -> OpenJDK 17.0.21.0.2+1-LTS (Microsoft)
flutter analyze    -> No issues found!
flutter build apk --debug --suppress-analytics
                   -> √ Built build\app\outputs\flutter-apk\app-debug.apk  (11.7 s)
```

So: **plain `flutter build apk --debug` works**. The documented claim that only
`--android-skip-build-dependency-validation --suppress-analytics` is known-good is
stale and misleading. `--suppress-analytics` only silences Flutter CLI telemetry;
`--android-skip-build-dependency-validation` suppresses a version-mismatch warning and
is unnecessary with the currently pinned template versions.

Effective SDK levels come from Flutter 3.35.7 (`gradle_utils.dart`):
`minSdk 24`, `targetSdk 36`, `compileSdk 36`, NDK `27.0.12077973`.
Gradle wrapper `8.12-bin`, AGP `8.9.1`, Kotlin `2.1.0`, JVM target `11` are exactly
Flutter 3.35.7's template defaults — internally coherent.

---

## 1. Release blockers (fix before any artifact leaves the building)

### B1 — Release is signed with the debug keystore
`android/app/build.gradle.kts:33-39`:

```kotlin
release {
    // TODO: Add your own signing config ...
    signingConfig = signingConfigs.getByName("debug")
}
```

The Android debug keystore is public and its password is `android`. Anyone can sign an
APK with the same certificate, which means they can overwrite installations of your
app on user devices and impersonate you in the Play App Signing flow. The TODO comment
is still there because nobody did it. **Hard blocker.**

### B2 — Release APK has no `INTERNET` permission
`INTERNET` appears only in `android/app/src/debug/AndroidManifest.xml:6` and
`android/app/src/profile/AndroidManifest.xml:6`. It is **absent from**
`android/app/src/main/AndroidManifest.xml`. `lib/ai.dart:346` sends requests via
`package:http` to the Gemini endpoint, and `pubspec.yaml:14` declares `http`.

Result: in a release build every network call fails with a socket/permission error.
The AI insights feature — the thing the docs market as the headline feature — works in
debug and silently fails in release. Add `<uses-permission android:name="android.permission.INTERNET"/>`
to the **main** manifest. **Hard blocker.**

### B3 — Build docs describe a different, nonexistent project
`docs/FLUTTER_BLE_PLAN.md:9-36` and `README.md:34` claim:

| Doc claim | Reality on disk |
|---|---|
| Flutter 3.50.1 / Dart 3.14.0 / revision `ae9b586f34` | Flutter 3.35.7 / Dart 3.9.2 / revision `adc9010625` (matches `.metadata`) |
| Gradle wrapper `9.2.0-bin` | `8.12-bin` |
| AGP `9.0.0` (with a self-contradicting "downgraded to 9.2.0" note) | `8.9.1` |
| Kotlin plugin `2.4.20` | `2.1.0` |
| JVM target `17` / `JvmTarget.JVM_17` | `VERSION_11` / `VERSION_11.toString()` |
| "Only known-good build command" needs two special flags | Plain `flutter build apk --debug` succeeds |

`docs/PUSH_IMPLEMENTATION.md:86-95` also asserts that the build requires a temporary,
reverted patch to `permission_handler_android-14.1.1` because it asks for `compileSdk
37`. That dependency is **not in `pubspec.yaml` or `pubspec.lock` at all**. The whole
paragraph is obsolete. This is not a nit: a new engineer following these docs will
"fix" working pins into broken ones and chase a dependency that does not exist. Treat
every version number in `FLUTTER_BLE_PLAN.md` §0 as wrong until re-measured.

### B4 — `local.properties` is machine-specific and is not gitignored
`android/local.properties` ships with:

```
sdk.dir=C:\\Users\\krish\\AppData\\Local\\Android\\sdk
flutter.sdk=C:\\src\\flutter
flutter.versionName=1.0.0
flutter.versionCode=1
```

`.gitignore` does **not** list `android/local.properties`. On a clean machine,
`settings.gradle.kts:4-9` reads `flutter.sdk` from this file and `includeBuild()`s a
path that does not exist → Gradle fails before any task runs. Flutter normally
regenerates this file, but shipping it is wrong and actively breaks direct
`./gradlew` use. Add `android/local.properties` to `.gitignore` and delete the file
from the tree. The hardcoded `flutter.versionName/Code` are also stale copies of
`pubspec.yaml:4` and will drift on the first version bump.

### B5 — Native push permissions are declared but never requested
`android/app/src/main/AndroidManifest.xml:11-18` declares `POST_NOTIFICATIONS`,
`READ_PHONE_STATE`, `RECEIVE_SMS`, `SEND_SMS`, `ACCESS_NOTIFICATION_POLICY`,
`RECEIVE_BOOT_COMPLETED`. `PushPermissions.kt` only *checks* grant state;
`docs/PUSH_IMPLEMENTATION.md:72-76` openly admits "the runtime grant must still be
requested from Dart (`Permission.sms`) — that UI lives in files I do not own, so it is
not wired here." But `permission_handler` is not a dependency and there is no
`requestPermissions` call anywhere in `lib/` or `android/`. `lib/onboarding.dart:27-34`
only *talks* about permissions; it requests nothing.

Consequences on Android 12–16: the notification listener service stays off until the
user manually enables it in system Settings; `CallMonitor` and `SmsReceiver` never get
their dangerous permissions; the feature advertised in `FEATURE_COVERAGE.md:20`
("Implemented") is non-functional out of the box. Google Play will also demand a
sensitive-permissions declaration for SMS/call/notification access, with a privacy
policy URL — none of that exists here.

---

## 2. High-severity concerns

### H1 — BLE permission correctness (Android 12–16): manifest is mostly right
Credit where due, the manifest is thoughtfully written:

- `BLUETOOTH` / `BLUETOOTH_ADMIN` capped at `maxSdkVersion="30"` — correct.
- `ACCESS_FINE_LOCATION` capped at `maxSdkVersion="30"` — correct.
- `BLUETOOTH_SCAN` with `usesPermissionFlags="neverForLocation"` — correct, and matches
  `ble.dart:112-113` (`androidUsesFineLocation: false`,
  `androidCheckLocationServices: false`).
- `BLUETOOTH_CONNECT` present — correct.
- `BIND_NOTIFICATION_LISTENER_SERVICE` correctly enforced on the `<service>` rather
  than declared as a `uses-permission` — correct and unusually well understood.
- All receivers/services have `android:exported="false"` — correct for API 31+.

`flutter_blue_plus_android` **does** request BLE runtime permissions itself
(`FlutterBluePlusPlugin.java:1588` → `ActivityCompat.requestPermissions`), so no
`permission_handler` is needed for scanning. Good call in `FLUTTER_BLE_PLAN.md:284`.

Remaining issues:
- `BLUETOOTH_ADVERTISE` (manifest line 6) is declared but no advertising API is used in
  `ble.dart`. Remove it — unnecessary permission surface on Android 12+.
- `android.hardware.bluetooth_le` is `required="true"`, which filters the app out of
  the Play Store for devices without BLE. Fine for this product, intentional or not.
- There is no handling of a user *denying* `BLUETOOTH_SCAN`/`CONNECT`; `ble.dart:136-138`
  just emits `Scan failed: $e`. The onboarding step says "A few permissions" but never
  prepares the user for the system dialog that fires later on `connect()`.
- If the vendor AAR is ever wired in, its sample targets `minSdk 26` while this build
  uses `minSdk 24` (from Flutter 3.35.7). That mismatch will resurface.

### H2 — No R8/ProGuard configuration
There is no `android/app/proguard-rules.pro`, no `minifyEnabled`, no `shrinkResources`
in `release {}`. Release is currently unminified, which is *safe but bloated*. The
danger is the next step: `docs/RE_VENDOR_SDK.md:88` notes the vendor AAR ships
`proguard.txt` with `com.realsil.sdk.**` keep rules, and the AAR uses JNI symbols
(`Java_com_realsil_sdk_bbpro_DspConfig_*`) reached reflectively. Enabling
`minifyEnabled true` without verifying consumer rules will silently break haptics/OTA.
Add explicit keep rules for any integrated AAR and for `com.h59.h59.push.**` channels
before turning shrinking on. Also note the root `qring_sdk_1.0.0.60.aar` is **not**
referenced by any Gradle file and `BandHapticBridge` is still `NoOp` — so today there
is nothing to keep, just dead weight (see M2).

### H3 — Versioning is placeholder-grade
`pubspec.yaml:4` = `1.0.0+1`, `build.gradle.kts:29-30` reads `flutter.versionCode` /
`flutter.versionName`, and `local.properties:4-5` hardcodes `1.0.0` / `1`. There is no
CI, no version bump script, no changelog, and no `versionName` strategy. Set a real
`versionName` (e.g. `0.1.0` for a first test build) and bump `versionCode` for every
upload. The competitor observed in `RE_QWATCH_PROTOCOL.md:45` is at `1.0.3.61` / 237 —
this project is claiming "1.0.0" with zero hardware verification
(`FEATURE_COVERAGE.md:45`: "Hardware pass with the band still needed").

### H4 — App id is the untouched template placeholder
`build.gradle.kts:23-24`:

```kotlin
// TODO: Specify your own unique Application ID ...
applicationId = "com.h59.h59"
```

`com.h59.h59` is not a reverse-DNS name under a domain you demonstrably control, and
both the TODO and the neighbouring "You can update the following values" boilerplate
are still present. This is immutable after the first Play upload. Decide now.

---

## 3. Medium / low findings

### M1 — Analytics and the "analytics prompt"
- **There is no analytics/telemetry SDK.** No Firebase, no `firebase_analytics`, no
  crash reporting in `pubspec.yaml` or `pubspec.lock`. Good — keep it that way. The
  `--suppress-analytics` flag in the docs is about *Flutter CLI* telemetry, not app
  analytics, and is not a privacy feature.
- **There is no analytics consent prompt.** The only gate in the app is the Gemini
  AI opt-in (`AiConfig.enabled` defaults to `false`, `features.dart:2196-2197` sets it
  via `HealthAiService.setEnabled`). That is defensible.
- **The AI/analytics story has three real problems:**
  1. `docs/AI_INTEGRATION.md:29` and `FEATURE_COVERAGE.md:46` admit the API key is
     rejected with `API_KEY_INVALID`. The release build cannot be given a working key
     without out-of-band coordination. Build script must accept
     `--dart-define=GEMINI_API_KEY=...` from a secret store, never from the repo.
  2. The prompt in `lib/protocol.dart:1059` is a **verbatim port of the competitor's
     `index.php` Italian medical prompt** ("SEI UN MEDICO", §`test/data_features_test.dart:220`),
     with aggregated health data appended. Shipping competitor-derived copy and
     dispensing AI "medical" output without a disclaimer is a legal/regulatory risk,
     not an engineering detail. Add "not medical advice" framing and review the text.
  3. No rate limiting, budget cap, or key rotation is documented. A public release
     with an embedded key is an open billing endpoint.

### M2 — Stale / generated / non-shipping content
No classic "backup" or "reverse dump" directories exist **inside** this tree (I
checked for `backup|dump|old|copy|temp|reverse|javap|vendor|sample|archive`); the RE
dumps referenced in docs live in `C:\Users\krish\AppData\Local\Temp\vendor\` and are
**not present here**, so several docs point at files a new machine will never have.

What *is* in the tree and should not ship:

| Path | Why |
|---|---|
| `android/local.properties` | Absolute user/SDK paths; regenerate per machine. Gitignore it. |
| `build/` (entire tree, incl. `app-debug.apk`, `.cxx`, Kotlin caches) | Generated artifacts; already in `.gitignore` but physically present. |
| `.dart_tool/`, `.flutter-plugins-dependencies` | Generated; gitignored; delete in packaging step. |
| `.idea/`, `h59.iml`, `android/h59_android.iml` | IDE metadata; gitignored but present. |
| `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java` | Generated by Flutter; a stale checked-in copy can desync when plugins change. Delete; let the tool generate it. |
| `qring_sdk_1.0.0.60.aar` (2.9 MB) | Not referenced by any Gradle file; bridge is `NoOp`. Dead weight + unexamined redistribution/licensing. |
| `SDKSample.zip` (8.3 MB), `sdk_ring_external_access_{en,cn}.pdf` (2.5 MB) | Reverse-engineering reference material, not app assets. Move to a separate research repo/`docs/refs/`, exclude from release packaging. |
| `docs/RE_*.md`, `docs/PORT_OPENH59.md` | Useful, but reference external dumps not in this repo. Either vendor the evidence or mark them as historical notes. |

### M3 — Removed dependency leftovers
`permission_handler` is gone from `pubspec.yaml` and `pubspec.lock` (verified), but
`docs/NOTIFICATION_PUSH_PLAN.md:110,644,806` and `docs/PUSH_IMPLEMENTATION.md:72-76,88-95`
still instruct the reader to call `Permission.sms` / `Permission.phone` and describe a
cached `permission_handler_android-14.1.1` build failure. These docs contradict
`FLUTTER_BLE_PLAN.md:284` ("do not add permission_handler"). Decide: either add
`permission_handler` back (and pin a version that works with `compileSdk 36` — 14.1.1
asked for 37), or rewrite the push plan to state that grants are intentionally
manual/system-settings-driven. Do not leave both stories live.

### M4 — Gradle hygiene
- `android/gradle.properties:1` sets `-Xmx8G -XX:MaxMetaspaceSize=4G`. On a typical
  8 GB laptop this will fail or thrash. Use `-Xmx2g -XX:MaxMetaspaceSize=1g` and let CI
  override.
- `android.enableJetifier=true` is legacy; all deps are AndroidX. It slows builds for
  no benefit. Remove it.
- SDK levels (`flutter.minSdkVersion`, `flutter.compileSdkVersion`,
  `flutter.targetSdkVersion`) are *derived from whatever Flutter is installed*.
  `pubspec.yaml:7` allows Dart `>=3.4.0 <4.0.0`, spanning many Flutter releases that
  inject different SDK levels. Pin explicit `minSdk = 24`, `compileSdk = 36`,
  `targetSdk = 36`, `ndkVersion = "27.0.12077973"` — or pin Flutter with FVM and say so.
- `flutter-plugin-loader 1.0.0` is fine; just don't let anyone "update" it to the
  fictional 9.x values in the plan doc.

### M5 — Misc
- No `res/values/strings.xml`; the listener label is a literal
  `android:label="H59 band notifications"` (`PUSH_IMPLEMENTATION.md:64-67` admits this).
  Cosmetic, but it blocks localization and lint cleanliness.
- `debugShowCheckedModeBanner: false` in `main.dart:57` is fine for release but hides
  the debug indicator in debug builds — minor.
- `License.nonprofit` in `ble.dart:152`: fine for personal/educational use; FBP requires
  a paid `License.commercial` for a commercial product. Confirm the intended
  distribution before release.
- No `android/app/src/release/` manifest variant; release inherits the main manifest,
  which is where B2 must be fixed.

---

## 4. Exact cleanup steps (do these in order)

1. **Ignore machine state.** Add to `.gitignore`:
   ```
   android/local.properties
   **/.gradle/
   ```
   Then delete `android/local.properties`, `build/`, `.dart_tool/`,
   `.flutter-plugins-dependencies`, `.idea/`, `h59.iml`, `android/h59_android.iml`.
2. **Fix the release manifest.** Add to `android/app/src/main/AndroidManifest.xml`
   inside `<manifest>`:
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   ```
   Remove the unused `BLUETOOTH_ADVERTISE` line unless advertising is implemented.
3. **Add release signing.** Create `android/key.properties` (gitignored) with
   `storePassword`, `keyPassword`, `keyAlias`, `storeFile=../upload-keystore.jks`.
   Generate the keystore with `keytool -genkey -v -keystore android/app/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`.
   In `android/app/build.gradle.kts`, add a `signingConfigs { create("release") { ... } }`
   block before `buildTypes` and set `release { signingConfig = signingConfigs.getByName("release") }`.
   Enrol in Play App Signing and keep the upload key out of the repo.
4. **Pin the environment, not the mythology.** Correct `README.md:34` and
   `docs/FLUTTER_BLE_PLAN.md:9-36` to the measured values: Flutter 3.35.7 / Dart 3.9.2 /
   JDK 17 / Gradle 8.12 / AGP 8.9.1 / Kotlin 2.1.0 / JVM 11 / minSdk 24 / compileSdk 36 /
   targetSdk 36 / NDK 27.0.12077973. Delete the "only known-good command" and the
   `permission_handler_android` patch paragraph. Replace the self-contradictory AGP note
   with a single authoritative value.
5. **Resolve the permission story.** Either add `permission_handler` at a version
   compatible with compileSdk 36 and request `PHONE`/`SMS`/`NOTIFICATION` in a user
   gesture from `OnboardingPermissionsScreen`, or document that the user must enable
   notification access manually and remove the dead SMS/call bridges from a release
   build. Do not ship declared-but-never-requested dangerous permissions without a
   Play data-safety declaration.
6. **Set identity and version.** Replace `applicationId = "com.h59.h59"` with your
   owned reverse-DNS id; remove the three template TODO/comment blocks in
   `build.gradle.kts:23-26,35-36`. Set a real `versionName` and increment `versionCode`
   in `pubspec.yaml`.
7. **De-scope the research artifacts.** Move the AAR/ZIP/PDFs and `docs/RE_*.md` out of
   the release tree. If the AAR is ever wired in, add consumer keep rules and test R8.
8. **Tame Gradle memory.** `android/gradle.properties`: `-Xmx2g`,
   `-XX:MaxMetaspaceSize=1g`; remove `android.enableJetifier=true`.
9. **Add a release gate.** Make `flutter analyze`, `flutter test`, a debug build, and a
   signed release build + `apksigner verify` + `aapt dump badging` assertion part of a
   CI job that runs on a clean checkout. No release without it.

---

## 5. Reproducible build script (clean machine)

**Prerequisites to install once:** Flutter **3.35.7 stable** (revision `adc9010625`),
JDK **17** (Microsoft OpenJDK 17.0.21.0.2+1-LTS works), Android SDK Platform **36**,
Build-Tools **36.x**, NDK **27.0.12077973**, platform-tools (`adb`, `apksigner`).

```powershell
# build_release.ps1 — run from a FRESH clone of this directory
$ErrorActionPreference = 'Stop'
Set-Location 'C:\path\to\band'

# 0. Verify the toolchain before blaming the code
flutter --version                      # expect 3.35.7 / Dart 3.9.2 / adc9010625
flutter config --jdk-dir='C:\Program Files\Microsoft\jdk-17.0.21.21-hotspot'
flutter doctor -v                      # Android SDK + NDK 27.0.12077973 must be green

# 1. Clean generated state (local.properties is regenerated by Flutter — do NOT ship it)
Remove-Item -Recurse -Force build, .dart_tool -ErrorAction SilentlyContinue
Remove-Item -Force android\local.properties -ErrorAction SilentlyContinue

# 2. Dependencies and static gates
flutter pub get
flutter analyze                        # currently clean
flutter test                           # expect 40/40 per FEATURE_COVERAGE.md

# 3. Debug smoke build (proven to work with plain command)
flutter build apk --debug --suppress-analytics

# 4. Release build. The API key comes from the environment/secret store, NEVER the repo.
if (-not $env:GEMINI_API_KEY) { throw 'GEMINI_API_KEY is not set' }
flutter build apk --release --dart-define=GEMINI_API_KEY=$env:GEMINI_API_KEY --suppress-analytics

$apk = 'build\app\outputs\flutter-apk\app-release.apk'

# 5. Verify the artifact (adjust build-tools version to what you installed)
$bt = "$env:ANDROID_HOME\build-tools\36.0.0"
& "$bt\aapt.exe" dump badging $apk | Select-String "package:|sdkVersion:|uses-permission: name='android.permission.INTERNET'"
& "$bt\apksigner.bat" verify --print-certs $apk     # MUST show YOUR upload cert, never CERT.DSA with debug subject CN=Android Debug

# 6. Device smoke test
adb install -r $apk
# Manually verify: launch -> onboarding -> Today -> AI opt-in -> Gemini response
```

**Do not** copy `local.properties` from another machine, do not pass
`--android-skip-build-dependency-validation` as a permanent workaround, and do not
build release without step 3 (signing) and step 5 (certificate check).

---

## 6. Score breakdown

| Area | Score | Note |
|---|---|---|
| Debug build reproducibility on this machine | 8/10 | Verified: analyze clean, plain debug build succeeds. |
| Reproducibility on a clean machine | 3/10 | Blocked by shipped `local.properties` and fictional docs. |
| Release signing / store readiness | 0/10 | Debug key, placeholder app id, no version strategy. |
| Manifest / permission correctness | 5/10 | BLE manifest is excellent; INTERNET missing in release; push perms never requested. |
| Shrinking / R8 | 2/10 | Not configured; vendor keep rules absent. |
| Analytics / privacy | 6/10 | No telemetry SDK, real opt-in gate; but invalid key, competitor-derived medical prompt, no cost controls. |
| Documentation accuracy | 1/10 | Every toolchain number wrong; obsolete dependency instructions. |

**Overall: 3/10.** Fix B1–B5 and this becomes a credible 6–7/10 internal test build.
Until then, the only honest artifact this repository can produce is the debug APK it
already produced.
