# Real BLE wiring plan — H59 Flutter companion

**Status:** implementation-ready plan. No application source was modified while producing this document.
**Target file to create:** `lib/ble.dart` (plus small, explicitly-listed additions to `lib/store.dart` / `lib/models.dart`).
**Scope:** scan → connect → discover NUS + SPP → subscribe → parse frames → feed `AppStore`. No screen changes required.

---

## 0. Verified build / version constraints on this machine

All values below were read from disk or from the local toolchain, not assumed.

| Item | Verified value | Source / note |
|---|---|---|
| Flutter | `3.50.1` stable, framework revision `ae9b586f34` (2026-11-18) | `flutter --version` |
| Dart | `3.14.0` | `flutter --version`; DevTools 2.61.0 |
| Flutter SDK path | `C:\src\flutter\bin\flutter.bat` | env / config |
| JDK | Microsoft OpenJDK `17.0.21.0.2` (build `17.0.21.0.2+1-LTS`), path `C:\Program Files\Microsoft\jdk-17.0.21.21-hotspot` | `flutter config --jdk-dir='C:\Program Files\Microsoft\jdk-17.0.21.21-hotspot'`; `java -version` |
| Gradle wrapper | `gradle-9.2.0-bin.zip` (pinned) | `android/gradle/wrapper/gradle-wrapper.properties` line 5 |
| Gradle dist cache | `C:\Users\krish\.gradle\wrapper\dists\gradle-9.2.0-bin` (present) | directory listing; also `gradle-7.5.1-bin`, `8.10.2-*`, `8.11.1-all`, `8.12-bin`, `9.5.0-all` |
| AGP | **`com.android.application` version `9.0.0`** | `android/settings.gradle.kts` line 22 ⚠️ see discrepancy note |
| Kotlin Gradle plugin | `org.jetbrains.kotlin.android` `2.4.20` | `android/settings.gradle.kts` line 23 |
| Flutter plugin loader | `dev.flutter.flutter-plugin-loader` `1.0.0` | `android/settings.gradle.kts` line 21 |
| Android SDK | `C:\Users\krish\AppData\Local\Android\Sdk` (local.properties uses lower-case `sdk` spelling, same dir) | `android/local.properties` |
| Java/Kotlin target | `JavaVersion.VERSION_17`, `JvmTarget.JVM_17` | `android/app/build.gradle.kts` |
| minSdk | `flutter.minSdkVersion` = **24** | `C:\src\flutter\packages\flutter_tools\lib\src\android\gradle_utils.dart:58` (`const minSdkVersionInt = 24`) |
| Real device | `RZGL325K28P` (adb `device`) | `adb devices` |
| Emulator | `emulator-5554` (UI smoke tests only; no real BLE) | `adb devices` |
| pubspec SDK constraint | `sdk: '>=3.4.0 <4.0.0'` | `pubspec.yaml` |
| Dependency | `flutter_blue_plus: ^2.3.15` → **2.3.15**; transitive `flutter_blue_plus_android` **9.0.5**, `flutter_blue_plus_platform_interface` **9.0.4**, darwin/linux 9.0.5, web 9.0.4, winrt 0.0.23 | `pubspec.lock`, pub cache dirs |
| Plugin cache | `C:\Users\krish\AppData\Local\Pub\Cache\hosted\pub.dev\flutter_blue_plus-2.3.15\` | `flutter pub cache path` / directory listing |
| Only known-good build command | `flutter build apk --debug --android-skip-build-dependency-validation --suppress-analytics` | per task brief; produce `build\app\outputs\flutter-apk\app-debug.apk` |

**⚠️ Discrepancy to resolve before relying on it:** the task brief says AGP was downgraded to **9.2.0**, but the on-disk `android/settings.gradle.kts` declares `id("com.android.application") version "9.0.0" apply false`. The wrapper *is* 9.2.0. Treat AGP **9.0.0** as the actual value; if you change it, verify the build again with the exact flags above.

**Do not** revert the wrapper to `gradle-9.5.0-all` (download measured at ~27 KB/s). **Do not** drop the two build flags — plain `flutter build apk` / plain `flutter run` have not been proven to work here. For `flutter run`, use the equivalent `--android-skip-build-dependency-validation --suppress-analytics` flags.

---

## 1. Exact `flutter_blue_plus` 2.3.15 API reference (quoted from source)

Import with `import 'package:flutter_blue_plus/flutter_blue_plus.dart';`. The barrel re-exports only `DeviceIdentifier, Guid, LogLevel, PhySupport` from the platform interface; everything else below comes from the `part` files.

### 1.1 Enums and constants

```dart
// lib/src/bluetooth_utils.dart
enum BluetoothAdapterState { unknown, unavailable, unauthorized, turningOn, on, turningOff, off }
enum BluetoothConnectionState { disconnected, connected }
enum ConnectionPriority { balanced, high, lowPower }

// flutter_blue_plus_platform_interface .../src/log_level.dart
enum LogLevel { none, error, warning, info, debug, verbose }

// lib/src/bluetooth_device.dart
enum License { nonprofit, free /* deprecated */, commercial }

// lib/src/flutter_blue_plus.dart
enum OperationQueueMode { global, perDevice }
class AndroidScanMode {
  const AndroidScanMode(this.value);
  static const lowPower = AndroidScanMode(0);
  static const balanced = AndroidScanMode(1);
  static const lowLatency = AndroidScanMode(2);      // default for startScan
  static const opportunistic = AndroidScanMode(-1);
  final int value;
}
```

`License.nonprofit` is required for personal/educational/nonprofit use; commercial use requires the paid `License.commercial`. `connect()` will not work without passing one of them.

`Guid` accepts 16-, 32-, or 128-bit hex strings (hyphens stripped; `_checkLen` allows 2, 4 or 16 bytes):

```dart
// platform interface .../src/guid.dart
Guid(String input);            // e.g. Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e')
Guid.fromBytes(this.bytes);
String get str128;             // canonical lowercase 128-bit form
```

Prefer **full 128-bit strings** for the custom UUIDs so there is no ambiguity when matching discovered characteristics.

### 1.2 Logging

```dart
// lib/src/flutter_blue_plus.dart:449
static Future<void> setLogLevel(LogLevel level, {bool color = true}) async { ... }

// :101
static Stream<String> get logs => FlutterBluePlusPlatform.logs;
```

Call `await FlutterBluePlus.setLogLevel(LogLevel.verbose);` **before any other BLE call**. `color: false` is useful in adb logcat. Android log tag is `[FBP-Android]` (`FlutterBluePlusPlugin.java:89`).

### 1.3 Scanning

```dart
// lib/src/flutter_blue_plus.dart:269
static Future<void> startScan({
  List<Guid> withServices = const [],
  List<String> withRemoteIds = const [],
  List<String> withNames = const [],
  List<String> withKeywords = const [],
  List<MsdFilter> withMsd = const [],
  List<ServiceDataFilter> withServiceData = const [],
  Duration? timeout,
  Duration? removeIfGone,
  bool continuousUpdates = false,
  int continuousDivisor = 1,
  bool oneByOne = false,
  bool androidLegacy = false,
  AndroidScanMode androidScanMode = AndroidScanMode.lowLatency,
  bool androidUsesFineLocation = false,
  bool androidCheckLocationServices = true,
  List<Guid> webOptionalServices = const [],
}) async { ... }

// :412
static Future<void> stopScan() async { ... }

// :83, :88, :77, :71, :74
static Stream<List<ScanResult>> get scanResults => _scanResults.stream;   // re-emits previous results
static Stream<List<ScanResult>> get onScanResults { ... }                 // skips stale results
static List<ScanResult> get lastScanResults => _scanResults.latestValue;
static Stream<bool> get isScanning => _isScanning.stream;
static bool get isScanningNow => _isScanning.latestValue;

// :444
static void cancelWhenScanComplete(StreamSubscription subscription) { ... }
```

`ScanResult` (`:729`) fields: `final BluetoothDevice device; final AdvertisementData advertisementData; final int rssi; final DateTime timeStamp;`
`AdvertisementData` (`:766`): `advName`, `connectable`, `manufacturerData`, `serviceData`, `serviceUuids`, `rssi` via the enclosing result; `advName` is what to match for "H59".

⚠️ Filters are **OR**-combined (`withServices` *or* `withNames`), and `withKeywords` is not combinable with other filters on Android. `withRemoteIds` on Android takes the 48-bit MAC (e.g. `06:E5:28:3B:FD:E0`), on iOS a 128-bit UUID.

⚠️ `androidCheckLocationServices` defaults to `true`: the Android plugin errors with `"Location services are required for Bluetooth scan"` when location is off (plugin lines 511–514). Because our manifest declares `neverForLocation`, pass **`androidCheckLocationServices: false`** and `androidUsesFineLocation: false`.

### 1.4 Device: connect, state, services, MTU, disconnect

```dart
// lib/src/bluetooth_device.dart:106
Future<void> connect({
  required License license,
  Duration timeout = const Duration(seconds: 35),
  int? mtu = 512,                 // Android: requests MTU immediately after connect
  bool autoConnect = false,
}) async { ... }
// assert: (mtu == null) || !autoConnect  -> autoConnect requires mtu:null + manual requestMtu()

// :207
Future<void> disconnect({int timeout = 35, bool queue = true, int androidDelay = 2000}) async { ... }

// :262
Future<List<BluetoothService>> discoverServices({bool subscribeToServicesChanged = true, int timeout = 15}) async { ... }

// :48 (cached; empty until discoverServices has run after THIS connection)
List<BluetoothService> get servicesList { ... }

// :329
Stream<BluetoothConnectionState> get connectionState { ... }   // emits current value immediately
bool get isConnected { ... }                                   // :84
bool get isDisconnected => isConnected == false;

// :343 / :351 / :414
int get mtuNow { ... }                                         // default 23
Stream<int> get mtu { ... }                                    // emits current value immediately
Future<int> requestMtu(int desiredMtu, {double predelay = 0.35, int timeout = 15}) async { ... }  // Android only

// :66
void cancelWhenDisconnected(StreamSubscription subscription, {bool next = false, bool delayed = false}) { ... }

// :370
Future<int> readRssi({int timeout = 15}) async { ... }
```

`discoverServices()` **must be re-called after every connection**. `requestMtu` has a built-in 350 ms `predelay` to avoid the race where a peripheral auto-updates MTU and then `discoverServices` times out; passing `mtu:` to `connect()` uses that path. Keep `androidDelay = 2000` on disconnect (Android connect/disconnect race workaround, Google issue 37121040).

### 1.5 Service and characteristic

```dart
// lib/src/bluetooth_service.dart:7
class BluetoothService {
  final DeviceIdentifier remoteId;
  final Guid? primaryServiceUuid;
  final Guid serviceUuid;
  final List<BluetoothCharacteristic> characteristics;   // <- use this
  Guid get uuid => serviceUuid;
  bool get isPrimary => primaryServiceUuid == null;
}

// lib/src/bluetooth_characteristic.dart:9
class BluetoothCharacteristic {
  final Guid serviceUuid;
  final Guid characteristicUuid;
  Guid get uuid => characteristicUuid;
  BluetoothDevice get device => BluetoothDevice(remoteId: remoteId);
  CharacteristicProperties get properties { ... }        // .write, .writeWithoutResponse, .notify, .indicate
  List<BluetoothDescriptor> get descriptors { ... }
  bool get isNotifying { ... }                           // :110
  List<int> get lastValue { ... }                        // :73

  // :256
  Future<bool> setNotifyValue(bool notify, {int timeout = 15, bool forceIndications = false}) async { ... }

  // :99
  Stream<List<int>> get onValueReceived => ...;          // notifications + reads, no initial re-emit

  // :83
  Stream<List<int>> get lastValueStream => ...;          // reads/writes/notifications + initial value

  // :337 / :339  (DEPRECATED — do not use in new code)
  // Stream<List<int>> get value => lastValueStream;
  // Stream<List<int>> get onValueChangedStream => onValueReceived;

  // :189
  Future<void> write(List<int> value,
      {bool withoutResponse = false, bool allowLongWrite = false, int timeout = 15}) async { ... }

  // :123
  Future<List<int>> read({int timeout = 15}) async { ... }
}
```

Notes:
- `write(withoutResponse: true)` still waits for the platform write callback in this version (lines 233–239), so commands are ordered; use `properties.writeWithoutResponse` to decide the flag, otherwise `withoutResponse: false`. `allowLongWrite` can only be `true` together with a *with-response* write.
- `setNotifyValue(true)` returns `true` and writes the CCCD (`00002902-0000-1000-8000-00805f9b34fb`); `isNotifying` reflects the CCCD bits.
- `onValueReceived` is the correct stream for live frames; `lastValueStream` re-emits cached values and will replay stale frames on reconnect — avoid it for frame ingestion.

### 1.6 Global adapter helpers (useful for error states)

```dart
static Future<bool> get isSupported async { ... }
static Stream<BluetoothAdapterState> get adapterState async* { ... }
static BluetoothAdapterState get adapterStateNow { ... }
static List<BluetoothDevice> get connectedDevices { ... }
```

### 1.7 License / license ping

`flutter_blue_plus_android` applies `license_ping.gradle`. Keep `License.nonprofit` for this personal/educational project; a commercial build would need a purchased license key.

---

## 2. Android permissions — required state and exact edits

### 2.1 Rules by API level

| API | Permissions needed | Rationale |
|---|---|---|
| ≤ 30 (Android 11 and below) | `BLUETOOTH`, `BLUETOOTH_ADMIN`, `ACCESS_FINE_LOCATION` | Legacy BLE scan requires location permission + location services ON |
| ≥ 31 (Android 12+, "Nearby devices") | `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE` | Scan / GATT connect / (advertise only if acting as peripheral) |
| ≥ 31 with `neverForLocation` on `BLUETOOTH_SCAN` | no location permission needed | Valid only if the app does **not** derive physical location from BLE beacons |

Also declare `<uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />` so the app is only offered to BLE-capable devices.

### 2.2 Current manifest — already correct

`android/app/src/main/AndroidManifest.xml` **already contains all of the above** (lines 2–9):

```xml
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
<uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />
```

**Exact edits needed: none** for permissions. Keep `neverForLocation` and keep `ACCESS_FINE_LOCATION` capped at 30. `BLUETOOTH_ADVERTISE` is unnecessary for a central-only app but harmless; leave it to avoid churn.

The plugin itself intentionally ships an empty manifest:
`flutter_blue_plus_android-9.0.5/android/src/main/AndroidManifest.xml` says *"we intentionally leave this blank because android bluetooth permissions are complicated and always changing"*. The app must declare them — it does.

If a future requirement needs location from advertisement data: remove `android:usesPermissionFlags="neverForLocation"`, extend `ACCESS_FINE_LOCATION` to all SDKs, pass `androidUsesFineLocation: true` and `androidCheckLocationServices: true` to `startScan`, and add a location-service check in the UI.

### 2.3 Runtime permission behaviour (no Dart permission plugin needed)

From `FlutterBluePlusPlugin.java`:

- `startScan` (lines 495–539) calls `ensurePermissions([...])` with `BLUETOOTH_SCAN` + `BLUETOOTH_CONNECT` on API 31+ (and `ACCESS_FINE_LOCATION` only if `androidUsesFineLocation`); on ≤30 it requests `ACCESS_FINE_LOCATION`. It uses `ActivityCompat.requestPermissions(...)` (line 1588). It also checks location services first if `androidCheckLocationServices` is true.
- `connect`, `read`, `write`, `setNotifyValue`, `getAdapterName`, `turnOn` request `BLUETOOTH_CONNECT` on API 31+ (lines 383–493, 664, 702).
- Therefore: **do not add `permission_handler`**; just handle the resulting `FlutterBluePlusException` / error result by showing a toast and leaving cached UI data intact (PRODUCT.md flow B failure rule).

### 2.4 Gradle / minSdk

- No Gradle edits needed. `android/app/build.gradle.kts:22` uses `minSdk = flutter.minSdkVersion` → **24** on Flutter 3.50.1, which is ≥ the plugin's `minSdkVersion 21` (`flutter_blue_plus_android/android/build.gradle:20`) and above the API 21 BLE floor.
- `compileSdk = flutter.compileSdkVersion`, `targetSdk = flutter.targetSdkVersion` — leave as-is.
- Only if you see `uses-sdk:minSdkVersion 24 cannot be smaller than version X declared in library ...` would you hard-code `minSdk = X`. For this dependency set it should not occur.
- **Do not touch** `android/gradle/wrapper/gradle-wrapper.properties` (9.2.0-bin) or AGP without re-running the exact build command.

---

## 3. Protocol facts — what is verified, what must be captured

From `docs/PRODUCT.md` §5 ("verified on hardware previously"), lines 250–256:

| Fact | Value |
|---|---|
| NUS service | `6e400001-b5a3-f393-e0a9-e50e24dcca9e` (short `6e400001…`) |
| NUS write characteristic | `6e400002…` |
| NUS notify characteristic | `6e400003…` |
| SPP service | `de5bf72a…` |
| SPP write / notify characteristic | `de5bf729…` (SpO₂ / sleep / bulk data) |
| Frame CRC | `sum(bytes[0..14]) & 0xFF` → implies a **16-byte frame**, CRC in `bytes[15]` |
| Live HR | `bytes[3]` |
| RRI | `bytes[6..7]` (assume little-endian 16-bit ms until confirmed on hardware) |
| HR-history frame index | `0x0d` / `0x0e` — ignore in PPG parsing |
| Streaming lifecycle | must call `stopHr()` after live streaming |

Additional facts from the vendor docs (`sdk_ring_external_access_en.pdf`, pages 13–15, 30) that corroborate behaviour:

- Real-time HR is command `RealTimeHeartRate(0x01)` = start, `0x02` = stop, `0x03` = continue/refresh; poll `0x03` every 2 s while measuring; the first response may have `heart = 0`, so do not treat it as failure; always send `0x02` on pause/stop/timeout.
- Battery notify: `DeviceNotifyRsp.TYPE_BATTERY` with `loadData[1]` = level, `loadData[2]` = charging state (`CHARGE_STATUS_CHARGING`).
- `LargeDataHandler` is the vendor bulk-transfer mechanism (HR history, sleep, RRI blocks, SpO₂); live notify frames must never be appended into those transfers.

**Not documented anywhere in this workspace:** the exact raw request bytes for start/stop HR, the exact frame-type/index byte offsets, and the battery frame's type code. These are marked as `TODO(capture)` in the design and must be filled in during the raw-dump step (§6, steps 4–6). Capture recipe:

1. `qring_sdk_1.0.0.60.aar` (project root) contains `classes.jar` with `RealTimeHeartRate` and `LargeDataHandler` classes (verified by scanning the archive). Decompile with `jadx`: `unzip -p qring_sdk_1.0.0.60.aar classes.jar > classes.jar`, then `jadx -d out classes.jar` and inspect `com.oudmon.ble.base.communication.*` request builders for the byte layout.
2. The old sample app in `SDKSample.zip` logs every SDK call under logcat tag **`BluetoothLog`** (`BluetoothLogManager.kt:22`, `BluetoothLogAspect.kt`). Its release APK is inside the zip at `app/release/app-release.apk`. Install it on `RZGL325K28P`, start/stop live HR, and run `adb -s RZGL325K28P logcat -v time -s BluetoothLog:V` to capture request/response parameters.
3. Cross-check by logging raw notify hex from `lib/ble.dart` itself (`FlutterBluePlus.logs` + direct `debugPrint` of `bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join()`).

---

## 4. `lib/ble.dart` design

### 4.1 Goal and integration contract

Screens call only `store.connect()`, `store.disconnect()`, `store.sync()` and read `store.vitals.*` (verified in `lib/screens.dart`: lines 68–86, 661–667, and the card readers). Therefore **the screens do not change**. We introduce a transport interface with two implementations:

```
BandSource (abstract)
 ├─ DemoSource      -> keeps today's 3-second random ticker (dev/emulator)
 └─ BleBandSource   -> new lib/ble.dart, real hardware
```

`AppStore` gains an optional `BandSource? source`; when a source is injected, the demo ticker is not started and demo vitals are not seeded (honest-data principle). The store subscribes to `source.status` and `source.readings` and maps them onto the existing `Vitals`/flags. Everything public on `AppStore` keeps its current signature.

### 4.2 Public types (sketch; all in `lib/ble.dart`)

```dart
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

enum BandLinkState { idle, scanning, connecting, connected, disconnecting, error }

class BandStatus {
  final BandLinkState state;
  final String? detail;               // e.g. 'Permission denied', 'Adapter off'
  const BandStatus(this.state, [this.detail]);
}

/// One decoded reading. Null fields mean "no new value" (never invent data).
class BandReading {
  final int? heartRate;               // bpm
  final int? rriMs;                   // bytes[6..7], little-endian
  final int? battery;                 // percent
  final bool? charging;
  final List<int>? hrBatch;           // HR-history samples from a sync
  const BandReading({this.heartRate, this.rriMs, this.battery,
                     this.charging, this.hrBatch});
}

abstract class BandSource {
  Stream<BandStatus> get status;
  Stream<BandReading> get readings;
  Future<void> connect();
  Future<void> disconnect();
  Future<void> startLiveHr();
  Future<void> stopHr();              // must be called before any bulk sync / disconnect
  Future<void> sync();
  void dispose();
}
```

`DemoSource` is a ~25-line class that wraps the existing `_tick()` logic behind the same interface (kept in `store.dart` or moved to `ble.dart` — preference: keep it in `store.dart` to avoid touching screens).

### 4.3 Constants and characteristic lookup

```dart
const nusService  = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
const nusWrite    = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const nusNotify   = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
const sppService  = 'de5bf72a-....';   // TODO(capture): full 128-bit string from dump
const sppWrite    = 'de5bf729-....';   // TODO(capture)
const sppNotify   = 'de5bf729-....';   // TODO(capture): may share UUID with write

// Also match by 16-bit prefix as a fallback (Guid.str returns '6e400001' etc.)
BluetoothCharacteristic? _chr(List<BluetoothService> services, String uuid) {
  for (final s in services) {
    for (final c in s.characteristics) {
      if (c.uuid.str128 == uuid.toLowerCase() || c.uuid.str == uuid) return c;
    }
  }
  return null;
}
```

`TODO(capture)` items are the only unknowns; everything else is implementable now.

### 4.4 Connection state machine (exact FBP call order)

```
dispose/ctor:
  await FlutterBluePlus.setLogLevel(LogLevel.verbose, color: false);  // once, first
  FlutterBluePlus.logs.listen((l) => debugPrint('[FBP] $l'));

connect():
  if (_state != idle/error) return;
  _emit(BandLinkState.scanning);
  await FlutterBluePlus.startScan(
    withNames: const ['H59', 'H59 Band'],  // OR fallback: withServices: [Guid(nusService)]
    timeout: const Duration(seconds: 15),
    androidUsesFineLocation: false,
    androidCheckLocationServices: false,   // REQUIRED because manifest uses neverForLocation
    androidScanMode: AndroidScanMode.lowLatency,
  );
  final sub = FlutterBluePlus.onScanResults.listen((results) {
    // pick highest rssi with matching advName/platformName; then cancel + stopScan + connect
  });
  // also guard with the timeout above; always FlutterBluePlus.stopScan() in finally

_connect(BluetoothDevice d):
  _emit(connecting);
  await d.connect(license: License.nonprofit, mtu: 247, timeout: const Duration(seconds: 35));
  d.connectionState.listen(...)                       // cancelWhenDisconnected(sub, delayed: true)
     -> on disconnected: stopHr(), cancel notify subs, clear decoder buffers, _emit(idle), store shows cached data
  final services = await d.discoverServices();        // MANDATORY after EVERY connection
  final nusTx = _chr(services, nusWrite);
  final nusRx = _chr(services, nusNotify);
  final sppTx = _chr(services, sppWrite);
  final sppRx = _chr(services, sppNotify);
  if (nusTx == null || nusRx == null) throw StateError('NUS characteristics not found');
  // choose write type from properties
  final nusWithoutResponse = nusTx.properties.writeWithoutResponse;
  await nusRx.setNotifyValue(true);
  if (sppRx != null) await sppRx.setNotifyValue(true);
  final nusSub = nusRx.onValueReceived.listen(_decoder.add, onError: _onFrameError);
  d.cancelWhenDisconnected(nusSub, delayed: true);
  final sppSub = sppRx?.onValueReceived.listen(_decoder.add, onError: _onFrameError);
  if (sppSub != null) d.cancelWhenDisconnected(sppSub, delayed: true);
  await startLiveHr();
  _emit(connected);

disconnect():
  await stopHr();                 // order matters: stop streaming BEFORE GATT disconnect
  await d.disconnect();           // keep androidDelay default 2000
  // connectionState listener performs final cleanup
```

MTU: `connect(mtu: 247)` is the Android-safe path (512 is the FBP default but the link often negotiates 247). Observe `device.mtu` stream for the actual value; chunk writes to ≤ `mtuNow - 3` bytes. Short HR commands never need chunking. Never combine `autoConnect: true` with `mtu:` (FBP assert).

### 4.5 Frame decoder — CRC, routing, reassembly

```dart
class FrameValidator {
  static const frameLen = 16;
  static int crc(List<int> b) => b.length < frameLen
      ? -1
      : b.sublist(0, 15).fold(0, (s, x) => (s + x) & 0xFF);
  static bool isValid(List<int> b) => b.length >= frameLen && crc(b) == b[15];
}

class FrameStreamDecoder {
  final List<int> _buf = <int>[];
  void add(List<int> chunk) {
    _buf.addAll(chunk);
    while (_buf.length >= 16) {
      final frame = Uint8List.fromList(_buf.sublist(0, 16));
      _buf.removeRange(0, 16);
      if (!FrameValidator.isValid(frame)) {
        debugPrint('[BLE] CRC drop: ${_hex(frame)} expected ${FrameValidator.crc(frame)} got ${frame[15]}');
        _resync();                 // see below
        continue;
      }
      _dispatch(frame);
    }
    if (_buf.length > 16 * 64) _buf.clear();   // guard against unbounded growth
  }
}
```

- A single notification may contain **multiple concatenated 16-byte frames** (especially bulk transfers with MTU 247) — the `while` loop handles that.
- CRC above is the **only** integrity gate. Never route a frame that fails it.
- `_resync()`: on CRC failure, scan forward one byte at a time for the next 16-byte window whose CRC matches; discard bytes before it. This recovers from truncated/merged notifications without guessing frame boundaries.
- Byte positions (until capture confirms the type/index byte):
  - `heartRate = frame[3]` (ignore 0 — first real-time response can be 0).
  - `rriMs = frame[6] | (frame[7] << 8)` (little-endian).
  - `index = frame[kIndexByte]` with `const kIndexByte = 1; // TODO(capture)`. Route `0x0d`/`0x0e` to the HR-history parser and **never** to the PPG/live-RRI parser.
  - `battery`/`charging` frame: route by `frame[kTypeByte]` once captured; hint from PDF: level and charge flag are adjacent payload bytes.
- Unknown frame types → `debugPrint` hex + CRC, don't feed the store. This makes the first hardware session self-documenting.

### 4.6 Feeding `AppStore` (minimal, screen-free changes)

In `AppStore`, add an optional source and keep the existing API:

```dart
AppStore({BandSource? source, bool demo = true}) {
  _source = source;
  if (source == null && demo) _vitals = buildDemoVitals();
  if (source == null) _ticker = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
  _source?.status.listen(_onStatus);
  _source?.readings.listen(_onReading);
}

void _onStatus(BandStatus s) {
  _connecting = s.state == BandLinkState.scanning || s.state == BandLinkState.connecting;
  _connected  = s.state == BandLinkState.connected;
  if (s.detail != null) _toast = s.detail;
  _emit();
}

void _onReading(BandReading r) {
  if (r.heartRate != null && r.heartRate! > 0) {
    _vitals.heartRate = r.heartRate!.toDouble();
    _vitals.hrHistory = <int>[..._vitals.hrHistory, r.heartRate!.round()]
        .take(120).toList(growable: false);
  }
  if (r.rriMs != null) _vitals.latestRriMs = r.rriMs;      // new field, see below
  if (r.battery != null) _vitals.battery = r.battery!;
  if (r.charging != null) _vitals.charging = r.charging!;
  if (r.hrBatch != null) _vitals.hrHistory = r.hrBatch!;   // from sync
  _emit();
}
```

`connect()` / `disconnect()` / `sync()` become:

```dart
Future<void> connect() async {
  if (_connected || _connecting) return;
  tap();
  _connecting = true; _emit();
  if (_source != null) { await _source!.connect(); return; }   // status stream flips flags
  ...existing demo path...
}

Future<void> disconnect() async {
  tap();
  if (_source != null) { await _source!.disconnect(); return; }
  ...existing demo path...
}

Future<void> sync() async {
  if (_syncing) return;
  tap(); _syncing = true; _toast = null; _emit();
  if (_source != null) {
    try {
      await _source!.sync();                 // source calls stopHr() first
      _vitals.lastSyncAt = DateTime.now();
      _toast = 'Sync complete';
    } catch (e) {
      _toast = 'Sync failed — showing saved data';
    } finally { _syncing = false; _emit(); }
    return;
  }
  ...existing demo path...
}
```

`models.dart` addition (one field, no UI break):

```dart
class Vitals {
  int? latestRriMs;   // nullable: "no reading" stays a dash
  // optional if you want history: List<int> rriHistory = <int>[];
}
```

`main.dart` wiring (single line, no screen changes):

```dart
final AppStore store = AppStore(source: BleBandSource());  // or AppStore() for demo
```

Recommended rollout: keep `AppStore()` (demo) as default in `main.dart` and expose BLE via a build-time flag or a Settings toggle until step 6 of §6 passes on the real phone.

### 4.7 Error handling and cleanup checklist

- Wrap each FBP call in try/catch; map `FlutterBluePlusException` (`platform`, `function`, `code`, `description`) to a user-facing toast; log full `toString()` via `debugPrint`.
- Adapter off / unsupported: check `FlutterBluePlus.adapterStateNow` and `isSupported` before scanning; offer "Turn on Bluetooth" (`FlutterBluePlus.turnOn()`) only if user opts in.
- Scan timeout with no match: `stopScan()`, `BandStatus(error, 'Band not found')`, no fake data.
- Characteristic not found after discovery: disconnect and report; do **not** silently continue with partial subscriptions.
- `dispose()`: `stopHr()`, cancel stream subscriptions, `FlutterBluePlus.stopScan()` if `isScanningNow`, then `disconnect()`. FBP cancels device subscriptions on disconnect via `cancelWhenDisconnected`; still cancel yours explicitly in `dispose()`.
- Store keeps cached vitals on any error (PRODUCT.md Flow B failure rule).

---

## 5. Known pitfalls from the old app (and the mitigations this plan enforces)

1. **HR-history frames with index `0x0d` / `0x0e` must be ignored in PPG parsing** — they are history records multiplexed onto the same notify characteristic, not PPG/live samples. Feeding them into the live RRI/PPG path produces bogus intervals and desynchronised sequence numbers.
   *Mitigation:* frame decoder routes by index byte before any HR/RRI interpretation; those two indices go only to `hrBatch`; unknown indices are logged, never guessed.

2. **Must call `stopHr()` after live streaming** — the band keeps emitting live frames otherwise. Those frames then land in the bulk-transfer buffer.
   *Mitigation:* `stopHr()` in `disconnect()`, at the start of `sync()`, in the connection-state `disconnected` handler, on app lifecycle pause, and in `dispose()`; always in a `finally` so exceptions cannot skip it. Mirror the vendor `RealTimeHeartRate(0x02)` stop plus a short (300–500 ms) quiet/drain window before starting `sync`.

3. **LargeData appending foreign frames** — even after `stopHr()`, in-flight live frames can arrive after a bulk transfer starts; the old app appended them to `LargeDataHandler` payloads, corrupting length/CRC and therefore HR history, sleep, RRI and SpO₂ sync.
   *Mitigation:* single-frame-type dispatch; a `_syncing` gate that drops (or separately queues) live frames during bulk transfer; CRC validation **before** append; expected total length from the transfer header; reset the assembly buffer on timeout, CRC mismatch, or transfer-id change; never append a frame whose index/type does not match the active transfer.

4. **First real-time HR response can be 0** — do not treat it as failure; poll `0x03` every 2 s (vendor PDF page 13) and only display `heart > 0`.

5. **`scanResults` re-emits previous results** on re-listen. Use `FlutterBluePlus.onScanResults` (or start a fresh scan) so stale devices do not reappear.

6. **`discoverServices()` must be re-run after every reconnection**; never cache `BluetoothService` objects across connections. `servicesList` is empty otherwise.

7. **Deprecated FBP APIs:** `characteristic.value` and `onValueChangedStream` are deprecated — use `onValueReceived` / `lastValueStream`. `FlutterBluePlus.instance`, `.state`, `.scan()` etc. are removed/deprecated.

8. **Location check default:** with `neverForLocation` in the manifest, `startScan` still fails if `androidCheckLocationServices` is left at its `true` default and the phone has location off. Pass `false`.

9. **MTU race:** don't call `requestMtu` manually immediately after connect; `connect(mtu: 247)` goes through FBP's protected path. If you must call it manually, keep `predelay: 0.35`. `autoConnect` and `mtu` are mutually exclusive.

10. **Android disconnect race:** keep `disconnect()`'s `androidDelay: 2000`; setting 0 can strand a GATT connection.

11. **Honest data:** if a real `BandSource` is active, do not seed `buildDemoVitals()`. Zero/dash is correct until the first real frame arrives (PRODUCT.md principle 2).

---

## 6. Step-by-step implementation order (with acceptance criteria)

| # | Step | Acceptance |
|---|---|---|
| 0 | Baseline: run the exact build command, install on `RZGL325K28P`, confirm the current demo app launches. | APK produced at `build\app\outputs\flutter-apk\app-debug.apk`; app opens. |
| 1 | Create `lib/ble.dart` containing only constants, `BandStatus`, `BandReading`, `BandSource`, and a `FrameValidator` with unit-testable `crc()`. Add a small test in `test/` for CRC and 16-byte framing. | `flutter test` passes (or at minimum `flutter analyze` is clean for the new file). |
| 2 | Implement `BleBandSource` scan + status emission only (no connect). Wire `AppStore` with optional source behind a temporary flag. | Logcat shows the band's `advName`, MAC and RSSI; scan stops after 15 s; flags show "scanning" then idle. |
| 3 | Add connect → discover → characteristic dump. Log every service/UUID/properties and the negotiated MTU. No writes yet. | Log lists NUS `6e400001/2/3` and SPP `de5bf72a/729`; `mtu` stream emits a value ≥ 23; disconnect cleanly reconnects on second attempt (proves re-discovery). |
| 4 | Subscribe to `nusNotify.onValueReceived` / `sppNotify.onValueReceived`; log raw hex + CRC for 30 s while wearing the band and moving. | Frames with valid CRC appear; identify which byte is the frame type/index, which is battery type; fill all `TODO(capture)` constants. |
| 5 | Recover start/stop command bytes via the AAR / `BluetoothLog` capture recipe in §3. Add `HrCommands.start()` and `HrCommands.stop()` using the property-aware `write()`. | Sending start produces live frames; sending stop makes them cease within ~1 s. |
| 6 | Implement `FrameStreamDecoder` routing: HR byte 3, RRI bytes 6–7, index `0x0d`/`0x0e` → history, battery → store. Feed `AppStore`. | Today card HR changes with movement; `latestRriMs` updates; battery shows a real percent; no bogus values when stopped. |
| 7 | Implement `stopHr()` enforcement and the `_syncing` gate; add HR-history batch parsing into `hrBatch`. | Starting sync while live HR is on does not corrupt the batch; repeated sync twice in a row produces identical history length. |
| 8 | Error paths: permission denial, adapter off, no device found, characteristic missing, disconnect mid-stream. | Each shows the specified toast and leaves cached data visible; no unhandled exceptions in logcat. |
| 9 | Enable the real source in `main.dart` (or behind the Settings toggle); remove the temporary flag; final `dispose()` audit. | Full Flow B from PRODUCT.md works end-to-end on `RZGL325K28P`; emulator still shows demo UI without crashing. |
| 10 | Final build with the exact flags and install. | Step 7 verification commands all pass. |

---

## 7. Verification commands (PowerShell, from `C:\Users\krish\Downloads\band`)

```powershell
# 1. Build — only known-good invocation on this machine
& "C:\src\flutter\bin\flutter.bat" build apk --debug --android-skip-build-dependency-validation --suppress-analytics

# 2. Install on the real phone
$adb = "C:\Users\krish\AppData\Local\Android\Sdk\platform-tools\adb.exe"
& $adb devices
& $adb -s RZGL325K28P install -r "C:\Users\krish\Downloads\band\build\app\outputs\flutter-apk\app-debug.apk"

# 3. Clear then watch logs (FBP Android tag is [FBP-Android]; Dart debugPrint -> flutter tag)
& $adb -s RZGL325K28P logcat -c
& $adb -s RZGL325K28P logcat -v time -s "[FBP-Android]:V" flutter:V BluetoothLog:V

# 4. Permission state / manual grant if a prompt was dismissed
& $adb -s RZGL325K28P shell dumpsys package com.h59.h59 | Select-String -Pattern "BLUETOOTH|Location"
& $adb -s RZGL325K28P shell pm grant com.h59.h59 android.permission.BLUETOOTH_SCAN
& $adb -s RZGL325K28P shell pm grant com.h59.h59 android.permission.BLUETOOTH_CONNECT

# 5. Location services (only relevant if you undo neverForLocation)
& $adb -s RZGL325K28P shell settings get secure location_mode

# 6. Emulator smoke test (UI only — no real BLE there)
& $adb -s emulator-5554 install -r "C:\Users\krish\Downloads\band\build\app\outputs\flutter-apk\app-debug.apk"

# 7. Optional static check (no source changes)
& "C:\src\flutter\bin\flutter.bat" analyze
& "C:\src\flutter\bin\flutter.bat" test
```

While capturing raw frames, `lib/ble.dart` should additionally `debugPrint('[BLE] ${_hex(frame)} crc=${FrameValidator.crc(frame)}')` so every frame is grep-able in the `flutter` log stream.

---

## 8. Open items requiring hardware capture (do not guess)

1. Full 128-bit strings for `de5bf72a…` / `de5bf729…`.
2. Raw byte sequences for start HR, stop HR (`stopHr()`), continue HR, and any battery/status request.
3. Frame type byte offset and the exact battery/charging frame type code (PDF hints at adjacent payload bytes for `TYPE_BATTERY`).
4. Confirm RRI byte order (assumed little-endian) and unit (assumed ms).
5. Confirm whether SPP notify and write share UUID `de5bf729` or are distinct.
6. AGP discrepancy: brief says 9.2.0, file says 9.0.0 — confirm intended value before any Gradle change.
