# Work log — build-order items #17 (native OTA/DFU) and #18 (watchface transfer)

Scope owner: `android/app/src/main/kotlin/com/h59/h59/ota/**` (new),
`android/app/src/main/kotlin/com/h59/h59/watchface/**` (new), `MainActivity.kt`,
`android/app/build.gradle.kts` (AAR dependency only), `lib/device_features.dart`,
and this document. No other files were modified.

---

## 1. What changed

| File | Change |
|---|---|
| `android/app/libs/qring_sdk_1.0.0.60.aar` | Project-local copy of the vendor AAR (3,042,508 bytes). No absolute paths. |
| `android/app/build.gradle.kts` | Added `dependencies { implementation(files("libs/qring_sdk_1.0.0.60.aar")) }`. |
| `android/app/.../ota/DfuPlugin.kt` | New. `MethodChannel("h59/dfu")` + `EventChannel("h59/dfu/progress")` over `DfuHandle`. |
| `android/app/.../watchface/WatchfacePlugin.kt` | New. `MethodChannel("h59/watchface")` + `EventChannel("h59/watchface/progress")` over `FileHandle` / `DialIndexReq`. |
| `android/app/.../MainActivity.kt` | Registers both plugins once per Flutter engine, alongside the existing push plugin. |
| `lib/device_features.dart` | `OtaManager` now defaults to `MethodChannelDfuPlatform`; `WatchfaceManager` to `MethodChannelWatchfacePlatform`. Both keep `MissingPluginException` → stub-message fallback. Added explicit confirm payload, native cancel hooks, watchface `install`/`events`, and native-list decoding. |

The public APIs used by `DeviceControlScreen` (`OtaManager.start(path, {batteryPercent, force})`,
`OtaManager.cancel()`, `WatchfaceManager.list()/apply()/delete()`, `DfuPlatform`,
`WatchfacePlatform`, `DfuResult`, `WatchfaceResult`) are unchanged in signature.

---

## 2. AAR evidence (exact `javap -public -constants` output)

Tool: `C:\Program Files\Android\Android Studio\jbr\bin\javap.exe`, classpath
`C:\Users\krish\AppData\Local\Temp\vendor\aar\classes.jar`. The project AAR's
`classes.jar` was extracted and hash-compared against that file:

```
project AAR classes.jar: 81CFA696C0E349B464C710951C946ADDFB671A0F39168FDD856325E33640E1AF
temp classes.jar:        81CFA696C0E349B464C710951C946ADDFB671A0F39168FDD856325E33640E1AF
MATCH: True
```

Verified signatures used by the plugins:

```
public class com.oudmon.ble.base.communication.DfuHandle {
  public static final long DFU_NO_WAIT_WRITE_INTERVAL_MS = 10l;
  public static final int RSP_OK = 0;
  public static final int RSP_DATA_SIZE = 1;
  public static final int RSP_DATA_CONTENT = 2;
  public static final int RSP_CMD_STATUS = 3;
  public static final int RSP_CMD_FORMAT = 4;
  public static final int RSP_INNER = 5;
  public static final int RSP_LOW_BATTERY = 6;
  public static com.oudmon.ble.base.communication.DfuHandle getInstance();
  public void initCallback();
  public void initCallback(boolean);
  public void initCallback(java.lang.String);
  public void switchToOta(com.oudmon.ble.base.communication.ICommandResponse<...SwitchOTARsp>);
  public void switchToOta(com.oudmon.ble.base.communication.DfuHandle$IOpResult);
  public boolean checkFile(java.lang.String);
  public void start(com.oudmon.ble.base.communication.DfuHandle$IOpResult);
  public void start(com.oudmon.ble.base.communication.DfuHandle$IOpResult, boolean);
  public void init();
  public void init(boolean);
  public void sendPacket();
  public void check();
  public void endAndRelease();
}
public interface com.oudmon.ble.base.communication.DfuHandle$IOpResult {
  public abstract void onActionResult(int, int);
  public abstract void onProgress(int);
}
```

`javap -c -p` confirmed:
- `switchToOta(IOpResult)` sends `SimpleKeyReq(15)` (0x0F) and its lambda reports
  `onActionResult(15, rsp.status)` — this is how the native step 2 waits.
- The authoritative transfer loop is callback-driven, exactly as the vendor
  sample `OtaActivity.kt` shows:
  `type 1 → init()`, `type 2 → sendPacket()`, `type 3 → check()`,
  `type 4 → endAndRelease()`, `errCode != RSP_OK → abort`.
- `checkTheData()` validates large-data responses with
  `CRC16.calcCrc16(payload)`; `resolveDfuChunkLength()` clamps packet length to
  20…244 bytes. The plugin adds its own 1024-byte-chunked Modbus CRC16
  pre-flight on the firmware file and reports `crc16`/`chunks` in `checkFile`.

Watchface side:

```
public class com.oudmon.ble.base.communication.file.FileHandle {
  public static final int TypeMarketWatchFace = 1;
  public static final int TypeDiyWatchFace = 2;
  public static final int TypeDismissFile = 3;
  public static final int TypeOtaFile = 4;
  public static ...FileHandle getInstance();
  public void initRegister();
  public void registerCallback(...ICallback);
  public void unregisterCallback(...ICallback);
  public boolean checkFile(java.lang.String);
  public boolean executeFilePrepare(java.lang.String);
  public void executeFileInit(java.lang.String, int);
  public void executeFileDelete(java.lang.String);
  public void cmdFileInit(java.lang.String);
  public void start();
  public void cmdSendPacket();
  public void endAndRelease();
}
public class com.oudmon.ble.base.communication.file.SimpleCallback implements ICallback { ... }
public class com.oudmon.ble.base.communication.req.DialIndexReq extends MixtureReq {
  public static DialIndexReq getReadInstance();
  public static DialIndexReq getWriteInstance(int);
}
public static final byte CMD_GET_DEVICE_ELECTRICITY_VALUE = 3;   // Constants
public static final byte TO_OTA = 15;                            // Constants
```

`javap -c -p` on `FileHandle.executeFileDelete` shows header action `57 (0x39)`
with the UTF-8 file name; custom watchface writes use the 0x3A large-data
family with sub-type `0x36` (vendor sample `Test.kt:238`). `DialIndexReq` is the
verified key-0x75 command read/write path.

---

## 3. Channel contract

### `h59/dfu` (MethodChannel)

| Method | Argument | Native action |
|---|---|---|
| `dfu.initCallback` | `{path:String, confirm:true, minBatteryPercent:int}` | Confirmation guard, vendor-ready guard, battery read + 30 % floor, `DfuHandle.initCallback()`. |
| `dfu.switchToOta` | — | `DfuHandle.switchToOta(IOpResult)`, waits for type 15 (15 s timeout). |
| `dfu.checkFile` | firmware path `String` | 1024-byte-chunk CRC16 pre-flight + `DfuHandle.checkFile(path)`; returns `crc16`, `chunks`, `bytes`. |
| `dfu.start` | `{force:bool, confirm:true}` | `DfuHandle.start(cb, force)`; callback drives remaining steps. |
| `dfu.sendPacket` | — | Waits for callback-driven transfer completion (timeout scales with chunk count). |
| `dfu.check` | — | Reports device verification result. |
| `dfu.endAndRelease` | — | `DfuHandle.endAndRelease()` + clears callbacks. |
| `dfu.cancel` | — | Aborts futures, releases, emits canceled. |

Typed errors: `OTA_NOT_CONFIRMED`, `OTA_FILE_INVALID`, `OTA_VENDOR_NOT_READY`,
`OTA_BATTERY_UNKNOWN`, `OTA_LOW_BATTERY`, `OTA_TIMEOUT`, `OTA_FAILED`,
`OTA_CANCELED`, `OTA_NOT_PREPARED`.

### `h59/dfu/progress` (EventChannel)

`{state:int, step:int, percent:int, message:String}` where the integer ordinals
match the Dart `OtaState` / `DfuStep` enums (documented in `DfuPlugin.kt`).

### `h59/watchface` / `h59/watchface/progress`

`watchface.list` → `{ok, value:[{id,name,installed}], message}`;
`watchface.apply(index)` and `watchface.delete(id)` → `{ok, value:true, message}`;
`watchface.install(path)` → transfers a local file with progress events
`{percent, message}`; `watchface.cancel` → releases. Errors are typed
(`WATCHFACE_VENDOR_NOT_READY`, `WATCHFACE_TIMEOUT`, `WATCHFACE_FILE_INVALID`, …).
`list` must run before `delete` because the vendor delete API needs the on-band
file name, not an index.

---

## 4. Safety model (no silent flashing)

1. **Explicit confirmation:** Dart's `_startOta()` shows a destructive
   confirmation dialog before calling `OtaManager.start()`. The native plugin
   independently refuses `dfu.initCallback` and `dfu.start` unless a
   `confirm: true` argument is present.
2. **Battery guard:** both Dart (`OtaManager.minBatteryPercent`, default 30) and
   native (`DfuPlugin.MIN_BATTERY_PERCENT`) enforce ≥ 30 %. Native reads the
   actual band battery via `SimpleKeyReq(0x03)` → `BatteryRsp`; an unreadable
   battery fails closed (`OTA_BATTERY_UNKNOWN`).
3. **Vendor link guard:** `BleOperateManager.getInstance()` must exist and be
   connected; otherwise every method returns a typed error and changes nothing.
4. **File guard:** path must exist, be readable, non-empty and ≤ 12 MiB
   (`DfuHandle.checkFile`'s own limit), then pass the vendor check.
5. **Failure cleanup:** any error or cancellation calls `endAndRelease()` and
   clears callbacks, so the SDK is never left mid-transfer.
6. **Cancellable waits:** native `sendPacket`, `switchToOta`, `list`, `delete`
   and `install` observe completion through `CompletableFuture.whenComplete`
   plus a scheduled timeout task; they never block Flutter's platform thread,
   so a queued `dfu.cancel` / `watchface.cancel` can always be delivered.

A completed-transfer record survives `endAndRelease()` so Dart's subsequent
`dfu.check` / `dfu.endAndRelease` steps can read the final outcome instead of
seeing "no active transfer".

---

## 5. Verification

Final commands run in this session (exact output):

```
$ flutter analyze
Analyzing band...
No issues found! (ran in 3.4s)
```

```
$ flutter build apk --debug
Running Gradle task 'assembleDebug'...                             18.2s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```

Native-only compile (independently proving AAR resolution and both Kotlin
plugins; re-run after the non-blocking wait refactor):

```
$ gradlew :app:compileDebugKotlin --no-daemon
> Task :app:compileDebugKotlin UP-TO-DATE
BUILD SUCCESSFUL in 47s
54 actionable tasks: 5 executed, 49 up-to-date
```

Intermediate failures (for transparency): the first two `flutter analyze` runs
surfaced missing `cancel`/`install`/`events` implementations in the two stub
classes (fixed with explicit `@override`s, since Dart does not inherit concrete
abstract-class members through `implements`) and transient errors in
`lib/ble.dart` / `lib/store.dart` that were being edited concurrently by
another session. The final runs above are clean.

---

## 6. Honest limitations / remaining work (hardware-in-the-loop)

- The app currently uses `flutter_blue_plus` directly and has **no** custom
  `Application` registering `QCBluetoothCallbackCloneReceiver` or calling
  `BleOperateManager.getInstance(app).init()`. Therefore the vendor SDK's own
  BLE link is not established in this build, and every DFU/watchface call will
  return `OTA_VENDOR_NOT_READY` / `WATCHFACE_VENDOR_NOT_READY` rather than
  touching hardware. This is deliberate (fail closed). Wiring the vendor
  receiver + SDK connection is a separate build-order item; until then the
  channels are implemented but not end-to-end usable.
- `DfuHandle.switchToOta` is a distinct step because the 7-step contract
  requires it; the vendor sample's `OtaActivity` does not call it explicitly
  (`DfuHandle.start` sends its own header). Whether both are needed on this
  exact firmware needs one device-in-the-loop run.
- The native "wait for transfer completion" step relies on the callback
  sequence proven from the sample and bytecode. Transfer timeouts are
  generous but must be validated on a real band.
- `DeviceControlScreen`'s "Apply face" / "Delete custom face" rows still call
  the pure-Dart frame builders through `_send(onCommand)`, and `main.dart`
  currently passes no `onCommand`. The native `watchface.apply`/`delete` channel
  is ready, but routing those rows to it (and adding a watchface catalog UI) is
  a UI follow-up outside the owned files.
- No firmware picker is wired in `DeviceControlScreen`; the path is still a
  text field. Adding a system file picker is a UI follow-up, not a blocker for
  this channel work.
- No file was recorded as "flashed" in this session; no hardware was available.
