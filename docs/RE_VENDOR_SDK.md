# QRing Vendor SDK — Reverse-Engineered API & Protocol Reference

**Purpose:** make the QC/QRing wearable SDK usable from Flutter, either through a
MethodChannel wrapper around the AAR or through a pure-Dart reimplementation of
the BLE protocol.

**Artifacts analysed (no app source was modified):**

| Item | Path / detail |
|---|---|
| AAR | `C:\Users\krish\AppData\Local\Temp\vendor\aar\` (extracted from `qring_sdk.aar`) |
| Primary classes | `classes.jar` (1.46 MB, 1148 entries) |
| Bundled helper JARs | `libs\rtk-core-1.7.11.jar`, `rtk-bbpro-core-1.9.4.jar`, `rtk-audioconnect-localplayback-1.0.9.jar` |
| Native libs | `jni\<abi>\libDspConfig.so`, `libcbuf.so`, `libst_opus.so`, `libst_speex.so`, `libjl_opus.so`, `libjl_speex.so` (arm64-v8a, armeabi-v7a, x86, x86_64) |
| Sample app | `C:\Users\krish\AppData\Local\Temp\vendor\sample\` (Kotlin, version `1.0.0.60`, minSdk 26, targetSdk 35) |
| Vendor guide | `sdk_ring_external_access_en.pdf` (51 pp.) and `..._cn.pdf` (46 pp.) in the project root — text extracted with PyMuPDF |

**Confidence legend used throughout:**

- **HIGH** — directly read from vendor source-of-truth (PDF guide, sample source, or `javap` bytecode of the shipped AAR).
- **MEDIUM** — derived from bytecode/disassembly without dynamic verification (e.g. inferred packet layouts).
- **LOW** — inferred from naming/strings only; needs on-device confirmation.

---

## 1. Executive summary

1. The band-facing SDK is the package **`com.oudmon.ble`** inside `classes.jar`. The
   `com.realsil.*` and `com.jieli.*` packages are **RTK TWS-earbud** support
   (EQ, ANC, SPP music, Opus/Speex decoding) bundled into the same AAR; they are
   **not** needed for band control. (HIGH — `jar tf`, `proguard.txt`, JNI symbol scan)
2. The vendor **shipped an integration guide in the workspace** that documents
   initialization, connection, every feature family, parameter ranges, capability
   flags, notification types and retention windows. It is the single most useful
   artifact and is quoted extensively below. (HIGH)
3. The wire protocol is simple and fully recoverable from bytecode:
   - **BLE GATT service `6e40fff0-b5a3-f393-e0a9-e50e24dcca9e`**, write characteristic
     `6e400002-...`, notify characteristic `6e400003-...`, CCCD `00002902-...`.
   - Every short command/response is a **fixed 16-byte packet**: byte 0 = command
     (+ error bit `0x80`), bytes 1–14 = payload, byte 15 = 8-bit sum checksum. (HIGH)
   - Bulk ("large data") transfers use a second serial-port GATT profile
     (`de5bf728-…`) with a **6-byte header** `0xBC | action | len16-LE | crc16-LE`
     followed by payload; CRC16 is Modbus-style (`0xFFFF` init, `0xA001` poly). (HIGH)
4. **Recommendation:** implement a **hybrid**. Port scan/connect/GATT, the fixed
   16-byte command framing, capability reads, settings, simple health queries and
   device notifications to **pure Dart + flutter_blue_plus**. Keep an **Android
   MethodChannel wrapper around the AAR** for (a) large-data history sync, (b) DFU,
   (c) device recording PCM/Wi-Fi import, (d) task chains/timeouts. No JNI code is
   needed for the band. (HIGH — see §9 for full reasoning.)

---

## 2. Anatomy of the AAR

### 2.1 Packages in `classes.jar`

```
com.oudmon.ble.base.*        <- THE BAND SDK (scan, BLE, commands, health data, recordings)
com.realsil.sdk.core.*       <- RTK BLE/SPP transport for TWS earbuds (from rtk-core jar)
com.realsil.sdk.bbpro.*      <- RTK BeePro protocol: EQ/ANC/APT/Voice Prompt… (rtk-bbpro-core jar)
com.realsil.customer.audioconnect.localplayback.*  <- RTK local playback (third jar)
com.jieli.jl_audio_decode.*  <- Jieli Opus/Speex PCM decoder wrappers
org.jvcompress.*             <- LZO decompression helper
```

`AndroidManifest.xml` (verbatim, HIGH):

```xml
<manifest package="com.oudmon.ble">
  <uses-sdk android:minSdkVersion="21" />
  <uses-permission android:name="android.permission.BLUETOOTH" />
  <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" />
  <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
  <uses-permission android:name="android.permission.CHANGE_NETWORK_STATE" />
  <uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
  <uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
  <uses-permission android:name="android.permission.INTERNET" />
  <uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES"
                   android:usesPermissionFlags="neverForLocation" />
</manifest>
```

Note the AAR **does not** declare BLUETOOTH_SCAN/CONNECT or location permissions —
the host app must declare them (the sample declares `BLUETOOTH_SCAN`,
`BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE`, `ACCESS_FINE/COARSE/BACKGROUND_LOCATION`,
`NEARBY_WIFI_DEVICES`, etc.). (HIGH)

`proguard.txt` keeps `com.realsil.sdk.core.**`, `com.realsil.sdk.bbpro.core.**`,
`DspConfig` native methods, `VendorModelClient`, authentication classes, etc. —
again RTK-oriented. There are **no keep rules for `com.oudmon.ble`**, consistent
with it being plain Java/Kotlin with no reflection-based public API. (HIGH)

### 2.2 Native `.so` files — JNI evidence

Full ASCII/JNI symbol scan of all ABIs produced exactly these exported JNI names (HIGH):

```
Java_com_realsil_sdk_bbpro_DspConfig_getMessage
Java_com_realsil_sdk_bbpro_DspConfig_calculateEq
Java_com_realsil_sdk_bbpro_DspConfig_parseEq
Java_com_realsil_sdk_bbpro_DspConfig_correctGains
Java_com_realsil_sdk_bbpro_DspConfig_authen
Java_com_realsil_sdk_bbpro_DspConfig_calculateShareKey
Java_com_realsil_sdk_bbpro_DspConfig_wrapperAuthData
Java_com_realsil_sdk_bbpro_DspConfig_encryptAuthData(+Test/Test2)
Java_com_realsil_sdk_bbpro_DspConfig_verifyEncryptData
```

Other native evidence:

| Library | Interesting strings | Purpose |
|---|---|---|
| `libDspConfig.so` | `AES128_ECB/CBC/CMAC`, `AES_CTR_iv_gen_rtk`, `generate_bind_pub_key`, `uECC_make_key`, `generate_bind_share_key`, `RtkDspConfig V2.3`, `Java_com_realsil_sdk_bbpro_DspConfig_*` | RTK TWS authentication (ECC + AES) and EQ coefficient maths — **earbuds only** |
| `libcbuf.so` | `cbuf_is_write_able` | circular buffer helper for audio streams |
| `libst_opus.so` / `libst_speex.so` | full upstream `opus_*` / `speex_*` symbols, `encoder=Lavc59.21.100 libopus`, `speex-1.2.0` | stock codecs |
| `libjl_opus.so` / `libjl_speex.so` | `create_opus_manager`, `decode_opus_stream`, `encode_opus_stream`, `transcode_ogg_opus_*`, `speex_decoder_run`, `com/jieli/jl_audio_decode/opus/OpusManager` (JNI registered dynamically, no `Java_*` strings visible) | Jieli recording decode (Opus/Speex → PCM) |

**Conclusion:** no native code participates in the band's command/health protocol.
The `.so` files only matter for RTK earbud features and for decoding device
recordings (which the SDK already converts to PCM for Dart). (HIGH)

---

## 3. Public API surface (band control)

All signatures below are literal `javap -public` output from `classes.jar`.

### 3.1 Entry points / connection

```java
// com.oudmon.ble.base.bluetooth.BleOperateManager extends HandlerThread implements IBleListener
public static BleOperateManager getInstance(android.app.Application);
public static BleOperateManager getInstance();
public void setApplication(android.app.Application);
public synchronized void init();
public void connectDirectly(String mac);
public void connectWithScan(String mac);
public void disconnect();
public void unBindDevice();
public void setReConnectMac(String mac);
public String getReConnectMac();
public boolean isConnected();
public void bleCreateBond();
public void setBluetoothTurnOff(boolean);
public void setNeedConnect(boolean);
public void shutdown();
public void setBleLogEnabled(boolean);
public void setCallback(OnGattEventCallback);
public void setRequestEventCallback(RequestEventCallback);
public boolean execute(BaseRequest);
public boolean executeNoWait(BaseRequest);
// device-initiated notifications:
public boolean addNotifyListener(int key, ICommandResponse);
public void removeNotifyListener(int key);
public void addOutDeviceListener(int key, ICommandResponse);
public void removeOutDeviceListener(int key);
public void addSportDeviceListener(int key, ICommandResponse);
public void removeSportDeviceListener(int key);
public void addOutCameraListener(ICommandResponse<CameraNotifyRsp>);
public void removeOutCameraListener();
// manual measurements:
public void manualModeHeart(ICommandResponse<StartHeartRateRsp>, boolean isStop);
public void manualModeSpO2(...);
public void manualModeBP(...);
public void manualModePressure(...);
public void manualModeHrv(...);
public void manualTemperature(...);
public void manualThreeTemperature(...);
public void manualModeHeartRateRawData(ICommandResponse<StopHeartRateRsp>, int seconds, boolean isStop);
public void manualModeBloodOxygenRawData(...);
public void manualModeHeartPPG(...); public void manualModeBloodOxygenPPG(...);
public void oneClickMeasurement(...); public void startOneKey(int,int,ICommandResponse<StartCalcDataRsp>);
public void ringCalibration(boolean, ICommandResponse<AppRevisionResp>);
public static int createFatigueValue(int, int);
public static String summarizeHealthData(Object);
// health query helpers (see §3.4)
public void getTodayHeartRate(HealthDataCallback<ReadHeartRateRsp>);
...
```

```java
// com.oudmon.ble.base.bluetooth.BleBaseControl  (low-level GATT + bond handling)
public static BleBaseControl getInstance();
public static BleBaseControl getInstance(Context);
public boolean connect(String address);
public void disconnectDevice(String address);
public void disconnectDeviceKeepBond(String address);
public void unBondedDevice(String address);
public void unBindDevice(String address);
public void createBondBlueTooth(BluetoothDevice);
public boolean classicBluetoothScan();
public BluetoothGattCharacteristic findTheGattCharacteristic(UUID service, UUID characteristic);
public void setNeedReconnect(boolean);
public boolean isConnecting();
```

```java
// com.oudmon.ble.base.bluetooth.DeviceManager  (singleton record of connected device)
public static DeviceManager getInstance();
public String getDeviceName();  public void setDeviceName(String);
public String getDeviceAddress(); public void setDeviceAddress(String);
public void reSet();
```

```java
// com.oudmon.ble.base.scan.BleScannerHelper
public static BleScannerHelper getInstance();
public void scanDevice(Context, UUID serviceUuidOrNull, ScanWrapperCallback callback);
public void stopScan(Context);
public boolean scanTheDevice(Context, String mac, OnTheScanResult callback);
public void reSetCallback();
public int getTimeOut(); public void setTimeOut(int);   // default 12000 ms
public static final String[] sFILTER_PREFIX;
```

`sFILTER_PREFIX` from `static {}` (HIGH):
`T80, T90, T91, T93, T95, TW68, S9, C60, C66, C67, C68, C80, C86, C88, C96, wxb_w4`.
An additional name-prefix check in bytecode accepts `O_`, `o_`, `Q_`, `q_`, `R3L`, `QC`, `qc`, `Wa`.

`ScanWrapperCallback` methods (from sample usage): `onStart()`, `onStop()`,
`onLeScan(BluetoothDevice, int rssi, byte[] scanRecord)`, `onParsedData(BluetoothDevice, ScanRecord)`,
`onBatchScanResults(List<ScanResult>)`, `onScanFailed(int)`.

### 3.2 Sending commands

```java
// com.oudmon.ble.base.communication.CommandHandle
public static CommandHandle getInstance();
public <T extends BaseRspCmd> LocalWriteRequest<T> createWriteRequest(BaseReqCmd);
public ReadRequest getReadHwRequest();   // FW revision characteristic
public ReadRequest getReadFmRequest();   // HW revision characteristic
public void executeReqCmd(BaseReqCmd, ICommandResponse<T> callback); // callback may be null
public void executeReqCmdNoCallback(BaseReqCmd);
public void execReadCmd(ReadRequest);

// com.oudmon.ble.base.communication.ICommandResponse<T extends BaseRspCmd>
void onDataResponse(T rsp);   // Java SAM; Kotlin lambda `ICommandResponse<Rsp> { ... }`

// com.oudmon.ble.base.communication.req.BaseReqCmd
public byte getKey(); public int getNotifyKey();
public byte[] getData();  // builds the 16-byte packet incl. checksum
public BleTaskCompletionMode getCompletionMode();

// com.oudmon.ble.base.communication.rsp.BaseRspCmd
public static final int RESULT_OK = 0;
public abstract boolean acceptData(byte[] payloadWithoutFlagAndChecksum);
public int getStatus(); public int getCmdType();
```

Most setting requests extend `MixtureReq`, which places a **sub-command byte in
payload byte 0** (read variants typically `1`, write variants `2`/`3`). Observed
constructor keys (HIGH, bytecode): `HeartRateSettingReq`/`TimeFormatReq` = 0x16/0x0A,
`BloodOxygenSettingReq` = 0x2C, `PressureSettingReq` = 0x36,
`SugarLipidsSettingReq` = 0x3A, `DeviceSupportReq` = 0x3C,
`TouchControlReq` = 0x3B, `NotificationEventNotifyReq` = 0x51,
`RealTimeHeartRate` = 0x1E, `StartHeartRateReq` = 0x69,
`SetANCSReq`/`PushMsgUintReq` = 0x60/0x72, `PhoneSportReq` = 0x77.
**Quirk:** `PalmScreenReq` extends `MixtureReq` with key `5` (`CMD_FANWAN`), not 0x0A. (HIGH)

### 3.3 Request/response factory reference (most relevant)

`(R)` = read factory, `(W)` = write factory. Full signatures are in the AAR; the
table records the ones the sample/vendor guide actually use. (HIGH — PDF §§4–13
+ `javap`)

| Request class | Factories used by sample | Response / notes |
|---|---|---|
| `SetTimeReq` | `new SetTimeReq(int language)` (sample uses 1 and 0) | `SetTimeRsp` — capability bitmap; send first |
| `DeviceSupportReq` | `getReadInstance()` | `DeviceSupportFunctionRsp` — 50+ capability booleans |
| `SimpleKeyReq` | `new SimpleKeyReq(byte command)` | e.g. `BatteryRsp`, `TodaySportDataRsp`, `ReadANCSRsp` |
| `FindDeviceReq` | `new FindDeviceReq()` | — |
| `HeartRateSettingReq` | `getReadInstance()`, `getWriteInstance(boolean, int[, int,int,int[,boolean]])` | `HeartRateSettingRsp` (`enable`, `heartInterval`, `tooLowReminder`, `tooHighReminder`) |
| `BloodOxygenSettingReq` | `getReadInstance()`, `getWriteInstance(boolean[, byte interval])` | `BloodOxygenSettingRsp` |
| `BpSettingReq` | `getReadInstance()`, `getWriteInstance(boolean, StartEndTimeEntity, int)` | `BpSettingRsp` |
| `HrvSettingReq` | `getReadInstance()`, `getWriteInstance(boolean[, int])` | `HRVSettingRsp` |
| `PressureSettingReq` | `getReadInstance()`, `getWriteInstance(boolean[, int])`, `cacheIntervalSettings(...)`, `clearCachedIntervalSettings()` | `PressureSettingRsp` (`isIntervalSettingSupported()`, `getMinInterval()`) |
| `SugarLipidsSettingReq` | `getReadTemperatureInstance()`, `getWriteTemperatureInstance(boolean[,int])`, `getReadRriInstance()`, `getWriteRriInstance(boolean)`, `getReadEmotionInstance()`, `getWriteEmotionInstance(boolean)`; types `TYPE_TEMPERATURE=3`, `TYPE_RRI=4`, `TYPE_EMOTION=5` | `BloodSugarLipidsSettingRsp` |
| `StartHeartRateReq` | `getSimpleReq(byte type[, int sampleRate])`, `getRealtimeHeartRate(byte action)`; types 1=HR,2=BP,3=SpO2,4=fatigue,5=one-click health,6=realtime HR,8=pressure,10=HRV,11=temperature,12=one-click,13=HR raw,14=SpO2 raw,15=three-value temp | `StartHeartRateRsp`, `StopHeartRateRsp` |
| `RealTimeHeartRate` | `new RealTimeHeartRate(int type)` — `0x01` start, `0x02` stop, `0x03` continue | `RealTimeHeartRateRsp.heart` (poll every 2 s) |
| `ReadDetailSportDataReq` | `new ReadDetailSportDataReq(dayOffset, startIndex, endIndex)` — 0..6 days, 0..95 slots | `ReadDetailSportDataRsp` |
| `HRVReq` / `PressureReq` / `MuslimReq` | `new HRVReq(byte dayOffset)` etc. | `HRVRsp`, `PressureRsp`, `MuslimRsp` |
| `TargetSettingReq` | `getReadInstance()`, `getWriteInstance(step, calorie, distance[, sportMinute, sleepMinute])` | `TargetSettingRsp` |
| `TimeFormatReq` | `getReadInstance()`, `getWriteInstance(is24Hour, sex, age, height, weight, stride, ...)` | `TimeFormatRsp` (`is24`, `metric`) |
| `PhoneIdReq` | `getReadInstance()`, `getWriteInstance(String userId)` | `PhoneIdRsp` |
| `BrightnessSettingsReq`, `DisplayClockReq`, `DisplayOrientationReq`, `DisplayStyleReq`, `DisplayTimeReq`, `DialIndexReq`, `PalmScreenReq` | `getReadInstance()` / `getWriteInstance(...)` | corresponding `*Rsp` |
| `TouchControlReq` | `getReadInstance(boolean isTouch)`, `getWriteInstance(int appType, boolean isTouch, int strength[, int sleepTime])`, `getWriteTpSleepInstance(int appType, int state)` | `TouchControlResp` |
| `DegreeSwitchReq`, `BatterySavingReq`, `CameraReq`, `RestoreKeyReq`, `BluetoothCloseReq` | see §5.8 / §5.9 | `SimpleStatusRsp` etc. |
| `SetANCSReq` | `new SetANCSReq()` + `setCall/setSms/setQq/setWechat/...`, `setAllOpen()` | `ReadANCSRsp` (via `CMD_GET_ANCS_ON_OFF`) |
| `MessPushUtil` | `pushMsg(int type, String message)` | uses `PushMsgUintReq` internally |
| `NotificationEventNotifyReq` | `getEventInstance(int eventType)`, `getCustomLightInstance(priority, light, loopCount, activeDuration, pauseDuration)`, `getCustomVibrationInstance(...)` | — |
| `DndReq`, `MusicSwitchReq` | `getReadInstance()`, `getWriteInstance(boolean[, ...])` | `DndRsp`, `MusicSwitchRsp` |
| `AgpsReq`, `IntellReq`, `MuslimReq`, `MuslimTargetReq` | see PDF §10.2 | various |
| `WeatherForecastReq` | builder `WeatherForecastReq.WeatherForecastBuilder` | `WeatherForecastRsp` |

### 3.4 Health query API on `BleOperateManager` (verbatim signatures)

```java
public String  getTodayStepTotal(HealthDataCallback<BleStepTotal>);
public void    getTodayStepDetail(HealthDataCallback<List<BleStepDetails>>);
public void    getStepDetail(int dayOffset, HealthDataCallback<List<BleStepDetails>>);
public void    getStepDetails(int startDay, int count, HealthDataCallback<List<DayIndexedData<List<BleStepDetails>>>>);
public void    getTodayHeartRate(HealthDataCallback<ReadHeartRateRsp>);
public void    getHeartRate(int dayIndex, HealthDataCallback<ReadHeartRateRsp>);
public void    getHeartRates(int startDay, int count, HealthDataCallback<List<DayIndexedData<ReadHeartRateRsp>>>);
public void    getTodayBloodPressure(HealthDataCallback<List<BlePressure>>);
public void    getBloodPressure(int dayIndex, ...); public void getBloodPressures(int, int, ...);
public void    getTodayPressure(HealthDataCallback<PressureRsp>);
public void    getPressure(int dayIndex, ...); public void getPressures(int, int, ...);
public void    getTodayEmotion(HealthDataCallback<EmotionRsp>);
public void    getEmotion(int, ...); public void getEmotions(int, int, ...);
public void    getTodayHrv(HealthDataCallback<HRVRsp>);
public void    getHrv(int, ...); public void getHrvs(int, int, ...);
public String  getTodayBloodOxygen(HealthDataCallback<BloodOxygenEntity>);
public String  getBloodOxygen(int, ...); public String getBloodOxygens(int, int, ...);
public String  getTodayTemperature/getTemperature/getTemperatures(... IntervalTemperatureEntity ...);
public String  getTodayThreeTemperature/getThreeTemperature/getThreeTemperatures(...);
public String  getTodaySleep/getSleep/getSleeps(... SleepDisplay ...);
public String  getTodaySport/getSport/getSports(... List<SportPlusEntity> ...);
public String  getTodayManualHeartRate/getManualHeartRate/getManualHeartRates(...);
public String  getTodayManualBloodOxygen/getManualBloodOxygen/getManualBloodOxygens(...);
// RRI (large-data backed):
public String  getRriBlockList(HealthDataCallback<List<RriBlockDescription>>);
public String  getRriBlock(int blockId, HealthDataCallback<List<RriMinuteData>>);
public String  getRriHistory(long, HealthDataCallback<List<RriMinuteData>>);
public String  readRriAutoMeasure(ICommandResponse<BloodSugarLipidsSettingRsp>);
public String  setRriAutoMeasure(boolean, ICommandResponse<BloodSugarLipidsSettingRsp>);
public String  readEmotionAutoMeasure(...); public String setEmotionAutoMeasure(boolean, ...);
// Task-chain engine (newer SDK):
public TaskChainBuilder newTaskChain();
public String submitCommandTask(String id, BaseReqCmd, ICommandResponse<T>);
public String submitManagedTask(String id, BleTaskCategory, BleTaskCompletionMode, long, String, TaskAction[, Runnable]);
public void cancelCurrentTask(); public void clearPendingTasks();
public void cancelTaskChain(String id); public String getActiveTaskId();
public boolean isTaskActive(String id);
```

`HealthDataCallback<T>` has one method `onDataResponse(T)`; `DayIndexedData<T>`
carries the day index plus data. (HIGH)

Device-side retention (PDF §6.8, HIGH): steps 7 d, sleep 7 d, sport records
latest 7, heart rate 7 d, **one-minute HR 3 d**, pressure 7 d, blood oxygen
3 d, **one-minute SpO2 7 d**, HRV 7 d, BP 7 d, temperature 7 d, one-minute
temperature 7 d, three-value temperature 7 d, blood glucose 7 d.

### 3.5 Large data / bulk transfer

```java
public class LargeDataHandler {
  public static LargeDataHandler getInstance();
  public void initEnable();          // MUST be called in onServiceDiscovered()
  public void disEnable();
  public void syncSleepList(int dayOffset, ILargeDataSleepResponse, ILargeDataLaunchSleepResponse);
  public void syncBloodOxygen(...); public void syncBloodOxygenWithCallback(...);
  public void syncIntervalHeartRateWithCallback(...);
  public void syncIntervalBloodOxygenWithCallback(...);
  public void syncIntervalTemperatureWithCallback(...);
  public void syncIntervalThreeTemperatureWithCallback(int, IIntervalTemperatureCallback);
  public void syncTemperatureHistory(String mac, int, IIntervalTemperatureCallback);
  public void syncOtherDataPressure(String mac, long utc, int, IOtherDataPressureResponse);
  public void syncOtherDataEmotion(String mac, long utc, int, IOtherDataEmotionResponse);
  public void syncRriBlockList(String mac, IRriBlockListCallback);
  public void syncRriBlock(String mac, int blockId, IRriBlockSyncCallback);
  public void syncManualHeartRateList(int, ILargeDataManualHeartRateResponse);
  public void syncManualBloodOxygenList(int, ILargeDataManualBloodOxygenResponse);
  public void syncLongSitList(int, ILargeSettingForLongDataResponse);
  public void readAlarm / writeAlarm / readCustomWatch / writeCustomWatch ...
  public void syncContact / syncContactMore / syncClassicBluetooth ...
  public void readWifiRecordFileCount(); public void openWifiRecordTransferMode();
  public void sendWifiRecordFileName(String); public void sendWifiRecordTransferComplete();
  public static byte[] hexStringToByteArray(String);
}
```

Action codes (HIGH, `javap -constants`): `ACTION_Blood_Oxygen=42(0x2A)`,
`ACTION_Interval_Blood_Oxygen=95(0x5F)`, `ACTION_Interval_Heart_Rate=117(0x75)`,
`ACTION_HR_RRI_DATA_READ=121(0x79)`, `ACTION_Temperature_History=37(0x25)`,
`ACTION_Interval_Three_Temperature=116(0x74)`, `ACTION_Interval_Temperature=119(0x77)`,
`ACTION_Alarm=44(0x2C)`, `ACTION_Custom_WatchFace=58(0x3A)`,
`ACTION_New_Sleep_Protocol=39(0x27)`, `ACTION_New_Sleep_Protocol_Lunch=62(0x3E)`,
`ACTION_ManualHeartRate_Protocol=40(0x28)`, `ACTION_BT_MAC_Protocol=46(0x2E)`,
`ACTION_E_CARD_Protocol=47(0x2F)`, `ACTION_Location_Protocol=32(0x20)`,
`ACTION_Contacts_New=41(0x29)`, `ACTION_Contact=45(0x2D)`,
`ACTION_Manual_Oxygen=73(0x49)`, `ACTION_WIFI_RECORD_TRANSFER=-111(0x91)`,
`ACTION_LONG_SIT=91(0x5B)`, `ACTION_OTHER_DATA=123(0x7B)`.
Constants: `RRI_BLOCK_SIZE=4096`, `RRI_BLOCK_COUNT=40`, `RRI_FRAGMENT_REQUEST_LEN=1000`.
`JPackageManager.getLength()` defaults to **20** and is updated from the device
via `PackageLengthRsp.mData` (`CMD_PACKAGE_LENGTH`). (HIGH)

### 3.6 DFU / file transfer / recordings (MethodChannel candidates)

```java
DfuHandle: getInstance(), initCallback([boolean|String]),
  switchToOta(ICommandResponse<SwitchOTARsp>|IOpResult),
  checkFile(String), start(IOpResult[, boolean force]), init([boolean]),
  sendPacket(), check(), endAndRelease()
  // UUIDs SERIAL_PORT_SERVICE / ..._WRITE / ..._NOTIFY, DFU_NO_WAIT_WRITE_INTERVAL_MS

FileHandle: getInstance(), initRegister([String]), registerCallback(ICallback),
  unregisterCallback(ICallback), executeFilePrepare(String path),
  executeFileInit(String,int), cmdFileInit(String name), start(),
  executeMusicSend(boolean,int,int,String), cmdSendPacket(), endAndRelease(),
  customizeWatchFace(Bitmap,int,int,SimpleCallback)

RecordHandleV2: getInstance(), initRegister(), registerCallback(IRecordCallback),
  start(int), readRecordFile(int,String), deleteRecordFile(int,String),
  deleteRecordFileById(int), deleteAllRecordFiles(), endAndRelease()

RecordingPcmImportManager(Context, String mac, String name, DeviceSupportFunctionRsp support,
                           RecordingPcmImportListener listener):
  loadRecordings(); importRecording(RecordingDeviceRecording);
  importRecordings(List, boolean); deleteDeviceRecording(...); release();
RecordingDeviceRecording: getId(), getFileName(), getSourceSizeBytes(),
  getDurationMillis(), getCreateTimeMillis(), getCodec(), getSampleRateHz(),
  getChannels(), getBitsPerSample(), getPcmFormat()
RecordingPcmImportListener callbacks: onRecordingsChanged(List),
  onImportStarted(rec, RecordingPcmFormat), onPcmData(rec, byte[]),
  onImportProgress(rec, int), onImportCompleted(rec), onError(rec, String, Throwable)
```

The guide explicitly states the SDK's contract is "import device recordings as
PCM streams" and that file ownership/WAV conversion/FileProvider belong to the
host app (PDF pp. 49–51, HIGH).

---

## 4. BLE UUIDs and packet formats (protocol)

### 4.1 GATT UUIDs — verbatim from `Constants.static {}` (HIGH)

```java
UUID_SERVICE          = 6e40fff0-b5a3-f393-e0a9-e50e24dcca9e   // Nordic UART-like
UUID_READ             = 6e400003-b5a3-f393-e0a9-e50e24dcca9e   // notify (device -> app)
UUID_WRITE            = 6e400002-b5a3-f393-e0a9-e50e24dcca9e   // write (app -> device)
GATT_NOTIFY_CONFIG    = 00002902-0000-1000-8000-00805f9b34fb   // CCCD
SERVICE_DEVICE_INFO   = 0000180A-0000-1000-8000-00805F9B34FB   // standard Device Information
CHAR_FIRMWARE_REVISION= 00002A26-0000-1000-8000-00805F9B34FB
CHAR_HW_REVISION      = 00002A27-0000-1000-8000-00805F9B34FB
CHAR_SOFTWARE_REVISION= 00002A28-0000-1000-8000-00805F9B34FB

SERIAL_PORT_SERVICE          = de5bf728-d711-4e47-af26-65e3012a5dc7
SERIAL_PORT_CHARACTER_NOTIFY = de5bf729-d711-4e47-af26-65e3012a5dc7
SERIAL_PORT_CHARACTER_WRITE  = de5bf72a-d711-4e47-af26-65e3012a5dc7
CMD_DATA_LENGTH = 16;  FLAG_MASK_ERROR = 0x80;  RSP_OK = 0;
```

`LargeDataHandler.initEnable()` sends an `EnableNotifyRequest` on the
`de5bf728…/de5bf729…` serial-port characteristic — this is a **second notification
subscription** required for bulk data, in addition to the `6e400003…` notify. (HIGH)

### 4.2 Fixed 16-byte command framing (HIGH — `BaseReqCmd.getData()`, `QCDataParser`)

Request built by `BaseReqCmd.getData()`:

```
offset  0    : key = command byte (see §4.5), may include 0x80 flag for notify-style requests
offset  1..14: 14 payload bytes from getSubData() (MixtureReq puts a sub-command at [1])
offset 15    : checksum = (sum of bytes 0..14) & 0xFF
```

`javap -c` evidence (verbatim):

```
0: getstatic Constants.CMD_DATA_LENGTH   // 16
6: aload_1; iconst_0; aload_0; getfield key; bastore
... System.arraycopy(getSubData(), 0, packet, 1, len)
... addCRC: sum bytes 0..(len-2); packet[len-1] = (byte)(sum & 0xFF)
```

Response parsing in `QCDataParser.checkCrc()` / `parserAndDispatchReqData()`:

```
checkCrc(data):
  sum = Σ data[i] for i in 0 .. data.length-2
  return (byte)sum == data[data.length-1]

parserAndDispatchReqData(data):
  flags   = data[0] & 0xFF
  cmd     = flags & ~FLAG_MASK_ERROR   // flags & 0x7F
  status  = flags &  FLAG_MASK_ERROR   // nonzero -> error
  payload = Arrays.copyOfRange(data, 1, data.length-1)   // 14 bytes
  rsp = BeanFactory.createBean(cmd, requestType)
  rsp.setCmdType(cmd); rsp.setStatus(status)
  if (rsp.acceptData(payload)) -> cache as partial response (max 5 s)
  else -> callback.onDataResponse(rsp)
```

Example packets (computed from the above, HIGH):

| Command | Hex packet (16 bytes) |
|---|---|
| `SimpleKeyReq(CMD_BIND_SUCCESS = 0x10)` | `10 00 00 00 00 00 00 00 00 00 00 00 00 00 00 10` |
| `SimpleKeyReq(CMD_GET_DEVICE_ELECTRICITY_VALUE = 0x03)` | `03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 03` |
| `RealTimeHeartRate(0x01)` start | `1E 01 00 00 00 00 00 00 00 00 00 00 00 00 00 1F` |
| `RealTimeHeartRate(0x02)` stop | `1E 02 00 … 00 20` |
| `StartHeartRateReq.getSimpleReq(TYPE_HEARTRATE=1)` | key `0x69`, payload `01 …` |

The parser distinguishes a *command response* from a *device notification* by
looking up the request map (`LocalWriteRequestConcurrentHashMap`) for the command
key; otherwise it tries the notify-listener `SparseArray`. Device-notify packets
use `BeanFactory.createBean(cmd, 0)`. Partial responses are cached per command for
5 s (`PENDING_RESPONSE_TIMEOUT_MS = 5000`) to support multi-packet replies. (HIGH)

`checkCrc` is called only when the notification length equals `CMD_DATA_LENGTH`
(16); shorter/longer notifications are treated as serial-port/large-data packets.
`isSerialPortPacket(uuid, data)` returns true when the UUID is
`de5bf729-…` and `data[0] == 0xBC`. (HIGH)

### 4.3 Large-data framing (HIGH — `LargeDataHandler.buildLargeDataPacket`, `largeDataPayloadStart`)

```
byte 0      = 0xBC
byte 1      = action code (see §3.5)
bytes 2..3  = payload length, little-endian (DataTransferUtils.shortToBytes)
bytes 4..5  = CRC16(payload), little-endian
bytes 6..N  = payload
```

CRC16 (`CRC16.calcCrc16`) — exact algorithm from bytecode:

```dart
int crc16(List<int> data) {
  var crc = 0xFFFF;
  const poly = 0xA001;
  for (final b in data) {
    crc ^= b & 0xFF;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ poly : crc >> 1;
    }
  }
  return crc & 0xFFFF;
}
```

Incoming large-data packets are accepted when `data[0] == 0xBC` and length >= 6;
payload starts at offset 6 (`largeDataPayloadStart`). Some payloads have their own
inner headers, e.g. RRI fragment: `payload[0]=2`, `payload[1]=blockId`,
`payload[2..3]=fragmentIndex`, `payload[4..5]=receivedLen`, `payload[6..7]=totalLen`,
then fragment bytes. (HIGH/MEDIUM — bytecode parse routine)

### 4.4 SDK broadcast actions (`BleAction`, HIGH)

```
com.qc.sdk.ble.not_supported / no_bt_adapter / status_abnormal
com.qc.sdk.ble.start_connect
com.qc.sdk.ble.gatt_connected / gatt_disconnected
com.qc.sdk.ble.service_discovered
com.qc.sdk.ble.characteristic_read
com.qc.sdk.ble.characteristic_notification_qc
com.qc.characteristic_write_qc
com.qc.characteristic_changed_qc
com.qc.sdk.ble.BLE_NO_CALLBACK
com.qc.sdk.ble.descriptor.write
extras: DEVICE, ADDRESS, CONNECTED, STATUS, CHARACTER_UUID, VALUE, DATA, PARSED
```

`QCBluetoothCallbackCloneReceiver` (base class the app must subclass) exposes
`connectStatue(BluetoothDevice, boolean)`, `onCharacteristicRead(String uuid, byte[] data)`,
`onServiceDiscovered()`, `onCommandSend(byte[])`,
`onCharacteristicChange(String address, String uuid, byte[] data)`,
`onDescriptorWrite(String, int)`. (HIGH)

### 4.5 Complete command byte table (HIGH — `Constants` with values from bytecode)

Signed Java `byte` values are converted here to unsigned hex.

| Constant | Value | Constant | Value |
|---|---|---|---|
| CMD_SET_DEVICE_TIME | 0x01 | CMD_BIND_SUCCESS | 0x10 |
| CMD_TAKING_PICTURE | 0x02 | CMD_DISPLAY_CLOCK | 0x12 |
| CMD_GET_DEVICE_ELECTRICITY_VALUE | 0x03 | CMD_DISPLAY_STYLE | 0x2A |
| CMD_SET_PHONE_OS | 0x04 | CMD_BP_TIMING_MONITOR_SWITCH | 0x0C |
| CMD_FANWAN | 0x05 | CMD_BP_TIMING_MONITOR_DATA | 0x0D |
| CMD_MUTE | 0x06 | CMD_BP_TIMING_MONITOR_CONFIRM | 0x0E |
| CMD_GET_STEP_TOTAL_SOMEDAY | 0x07 | CMD_HR_TIMING_MONITOR_SWITCH | 0x16 |
| CMD_RE_BOOT | 0x08 | CMD_ORIENTATION | 0x29 |
| CMD_INTELL | 0x09 | CMD_PHONE_NOTIFY | 0x11 |
| CMD_GET_TIME_SETTING | 0x0A | CMD_GET_SPORT | 0x13 |
| CMD_SET_ALARM_CLOCK | 0x23 | CMD_GET_BAND_PRESSURE | 0x14 |
| CMD_GET_ALARM_CLOCK | 0x24 | CMD_GET_HEART_RATE | 0x15 |
| CMD_SET_SIT_LONG | 0x25 | CMD_GET_PERSONALIZATION_SETTING | 0x17 |
| CMD_GET_SIT_LONG | 0x26 | CMD_GET_DEGREE_SWITCH | 0x19 |
| CMD_SET_DRINK_TIME | 0x27 | CMD_SEND_WEATHER_FORECAST | 0x1A |
| CMD_GET_DRINK_TIME | 0x28 | CMD_GET_BRIGHTNESS | 0x1B |
| CMD_TARGET_SETTING | 0x21 | CMD_GET_MUSIC_SWITCH | 0x1C |
| CMD_FIND_THE_PHONE | 0x22 | CMD_MUSIC_COMMAND | 0x1D |
| CMD_CALIBRATION_RATE | 0x20 | CMD_REAL_TIME_HEART_RATE | 0x1E |
| CMD_DISPLAY_TIME | 0x1F | CMD_AUTO_BLOOD_OXYGEN | 0x2C |
| CMD_PACKAGE_LENGTH | 0x2F | CMD_MENSTRUATION | 0x2B |
| CMD_AGPS_SWITCH | 0x30 | CMD_PRESSURE_SETTING | 0x36 |
| CMD_GET_STEP_SOMEDAY_DETAIL | 0x43 | CMD_PRESSURE | 0x37 |
| CMD_GET_SLEEP | 0x44 | CMD_HRV_ENABLE | 0x38 |
| CMD_QUERY_DATA_DISTRIBUTION | 0x46 | CMD_HRV | 0x39 |
| CMD_GET_STEP_TODAY | 0x48 | CMD_DEVICE_SUGAR_LIPIDS | 0x3A |
| CMD_ANTI_LOST_RATE | 0x50 | CMD_DEVICE_TOUCH | 0x3B |
| CMD_NOTIFICATION_EVENT_NOTIFY | 0x51 | CMD_DEVICE_FUNCTION_SUPPORT | 0x3C |
| CMD_SET_ANCS_ON_OFF | 0x60 | CMD_AUTO_TEMPERATURE | 0x74 |
| CMD_GET_ANCS_ON_OFF | 0x61 | CMD_DEVICE_DIAL_INDEX | 0x75 |
| CMD_START_HEART_RATE | 0x69 | CMD_DEVICE_BATTERY_SAVING | 0x76 |
| CMD_STOP_HEART_RATE | 0x6A | CMD_PHONE_SPORT | 0x77 |
| CMD_HEALTH_ECG_START | 0x6C | CMD_PHONE_SPORT_N0TIFY | 0x78 |
| CMD_HEALTH_ECG_DATA | 0x6D | CMD_MUSLIM_DATA | 0x7A |
| CMD_HEALTH_PPG_DATA | 0x6E | CMD_MUSLIM_GOAL_DATA | 0x7B |
| CMD_ECG_STATUS_DATA | 0x6F | CMD_USER_ID | 0x7C |
| CMD_ECG_MEASURE_TIME | 0x70 | CMD_GPS_ONLINE / CMD_CLOSE_BLUE_TOOTH | 0x54 |
| CMD_MSG_NOTIFY / CMD_PUSH_MSG | 0x72 | CMD_TUNE_TIME_DIRECT / CMD_DEVICE_NOTIFY | 0x73 |
| CMD_TUNE_TIME_INVERSE | 0x74 | CMD_MSG_GET_HW_AND_FW_VERSION | 0x93 |
| CMD_DEVICE_REVISION | 0xA1 | TO_OTA | 0x0F |
| CMD_TEST_OPEN | 0xC9 | CMD_TEST_CLOSE | 0xCA |
| CMD_RE_STORE | 0xFF | Intell_time | 0x05 |

Other `Constants`: `STRING_LIMITE=64`, `BAND_PRESSURE_COUNT=50`.

---

## 5. Exact usage examples (from sample app and vendor guide)

### 5.1 Application initialization — `app/src/main/java/.../app/MyApplication.kt` (verbatim, HIGH)

```kotlin
override fun onCreate() {
    super.onCreate()
    application = this
    initXLog()
    AndroidNetworking.initialize(applicationContext)
    MMKVManager.initialize(this)

    val intentFilter = BleAction.getIntentFilter()
    val myBleReceiver = MyBluetoothReceiver()
    registerInAppReceiver(myBleReceiver, intentFilter)   // RECEIVER_NOT_EXPORTED
    initBle()
}

fun initBle() {
    BleOperateManager.getInstance(this)
    BleOperateManager.getInstance().init()
    BleOperateManager.getInstance().isBleLogEnabled = BuildConfig.DEBUG
    val deviceFilter: IntentFilter = BleAction.getDeviceIntentFilter()
    val deviceReceiver = BluetoothReceiver()
    registerExportReceiver(deviceReceiver, deviceFilter)  // RECEIVER_EXPORTED
    CONTEXT = applicationContext
}
```

> Vendor guide p. 2: *"MyBluetoothReceiver is important. It extends the SDK
> QCBluetoothCallbackCloneReceiver and receives BLE callbacks that the SDK sends
> as app-scoped broadcasts. External apps must register it dynamically in
> Application.onCreate(), otherwise connection, service-discovery, characteristic
> read/change, and descriptor callbacks will not be received."* (HIGH)

### 5.2 Service-discovered receiver — `recevier/MyBluetoothReceiver.kt` (verbatim, HIGH)

```kotlin
class MyBluetoothReceiver : QCBluetoothCallbackCloneReceiver() {
    override fun connectStatue(device: BluetoothDevice?, connected: Boolean) {
        if (device != null && connected) {
            if (device.name != null) DeviceManager.getInstance().deviceName = device.name
            DeviceManager.getInstance().deviceAddress = device.address
            MMKVManager.saveLastConnectedDeviceMac(device.address)
        } else {
            EventBus.getDefault().post(BluetoothEvent(false))
        }
    }

    override fun onServiceDiscovered() {
        Log.d("BleTTest", "onServiceDiscovered BLE_SERVICE_DISCOVERED")
        LargeDataHandler.getInstance().initEnable()      // <— required for bulk data
        EventBus.getDefault().post(BluetoothEvent(true))
    }

    override fun onCharacteristicRead(uuid: String?, data: ByteArray?) {
        if (uuid != null && data != null) {
            val version = String(data, Charsets.UTF_8)
            when (uuid) {
                Constants.CHAR_FIRMWARE_REVISION.toString() -> { /* cache firmware */ }
                Constants.CHAR_HW_REVISION.toString()       -> { /* cache hardware */ }
            }
        }
    }
}
```

> Vendor guide p. 3: *"After onServiceDiscovered() is reached, request SetTimeReq
> and DeviceSupportReq.getReadInstance() first. Wait until SetTimeRsp /
> DeviceSupportFunctionRsp is returned and support capabilities are cached before
> syncing or querying health data … Do not send commands immediately and
> continuously right after onServiceDiscovered() … Add a short delay or use a
> serial task queue …"* (HIGH)

### 5.3 Scan — `activity/DeviceBindActivity.kt` (verbatim, HIGH)

```kotlin
BleScannerHelper.getInstance().reSetCallback()
if (!BluetoothUtils.isEnabledBluetooth(this@DeviceBindActivity)) {
    startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), 300)
} else {
    scanSize = 0
    BleScannerHelper.getInstance()
        .scanDevice(this@DeviceBindActivity, null, bleScanCallback)
    myHandler.removeCallbacks(runnable)
    myHandler.postDelayed(runnable, 15 * 1000)   // stop after 15 s
}

inner class BleCallback : ScanWrapperCallback {
    override fun onLeScan(device: BluetoothDevice?, rssi: Int, scanRecord: ByteArray?) {
        if (device != null && !device.name.isNullOrEmpty()) {
            val smartWatch = SmartWatch(device.name, device.address, rssi)
            if (!allDeviceList.contains(smartWatch)) {
                allDeviceList.add(smartWatch)
                allDeviceList.sortByDescending { it.rssi }
                filterDeviceList(binding.etFilter.text.toString())
                if (scanSize > 30) BleScannerHelper.getInstance().stopScan(this@DeviceBindActivity)
            }
        }
    }
}
```

### 5.4 Connect / bind / disconnect — `activity/HomeActivity.kt` + guide §4 (HIGH)

```kotlin
// reconnect using cached MAC
val deviceMac = HomeDeviceMac.resolve(DeviceManager.getInstance().deviceAddress,
                                      MMKVManager.getLastConnectedDeviceMac())
if (deviceMac.hasValue) {
    DeviceManager.getInstance().deviceAddress = deviceMac.value
    BleOperateManager.getInstance().connectDirectly(deviceMac.value)
}

// after connection event (HomeActivity.onMessageEvent):
CommandHandle.getInstance()
    .executeReqCmd(SetTimeReq(0), ICommandResponse<SetTimeRsp> { SetTime.instance.updateFrom(it) })
CommandHandle.getInstance()
    .executeReqCmd(DeviceSupportReq.getReadInstance(),
        ICommandResponse<DeviceSupportFunctionRsp> {
            if (it.supportBlePair) BleOperateManager.getInstance().bleCreateBond()
            DeviceFunctionSupport.instance.updateFrom(it)
        })

// after successful connection, send bind command (guide p. 6 / DeviceBindActivity.onDestroy):
CommandHandle.getInstance().executeReqCmd(SimpleKeyReq(Constants.CMD_BIND_SUCCESS), null)

// disconnect policy depends on supportBlePair:
if (DeviceFunctionSupport.instance.supportBlePair) BleOperateManager.getInstance().unBindDevice()
else BleOperateManager.getInstance().disconnect()

// find device:
CommandHandle.getInstance().executeReqCmd(FindDeviceReq()) { }
```

### 5.5 Capability cache — `activity/BaseFunctionActivity.kt` (verbatim, HIGH)

```kotlin
@BleIsConnected
protected fun refreshSupportCache() {
    commandHandle.executeReqCmd(DeviceSupportReq.getReadInstance(),
        ICommandResponse<DeviceSupportFunctionRsp> { rsp ->
            if (rsp.status == BaseRspCmd.RESULT_OK) deviceSupport.updateFrom(rsp)
        })
    commandHandle.executeReqCmd(SetTimeReq(0),
        ICommandResponse<SetTimeRsp> { rsp ->
            if (rsp.status == BaseRspCmd.RESULT_OK) setTimeCache.updateFrom(rsp)
        })
}
```

`SetTimeRsp` capability flags (HIGH): `mSupportTemperature`, `mSupportBloodOxygen`,
`mSupportBloodPressure`, `mSupportPressure`, `mSupportHrv`, `mSupportPlate`,
`mSupportCustomWallpaper`, `mMaxWatchFace`, `mSupportMenstruation`, `mSupportFeature`,
`mSupportOneKeyCheck`, `mSupportWeather`, `mNewSleepProtocol`, `mSupportContact`,
`mMaxContacts`, `mSupportManualHeart`, `mSupportManualBloodOxygen`,
`mSupportAppMeasure`, `mSupportECard`, `mSupportLocation`, `mMusicSupport`,
`mEbookSupport`, `mSupportWeChat`, `mSupportAvatar`, `mSupportBloodSugar`,
`bpSettingSupport`, `mYaWeiSupport`, `mSupportRecord`, `rtkMcu`.
`DeviceSupportFunctionRsp` adds 50+ flags including `supportBlePair`, `supportTouch`,
`supportGesture`, `tpSleep`, `supportRt11`, `supportAudio`, `supportWifiImport`,
`supportAudioCoding`, `isOpusAudio`. (HIGH)

### 5.6 Battery / steps / settings — vendor guide (HIGH)

```kotlin
CommandHandle.getInstance().executeReqCmd(
    SimpleKeyReq(Constants.CMD_GET_DEVICE_ELECTRICITY_VALUE),
    ICommandResponse<BatteryRsp> { rsp ->
        val battery = rsp.batteryValue      // 0..100
        val charging = rsp.isCharging
    })

CommandHandle.getInstance().executeReqCmd(
    SimpleKeyReq(Constants.CMD_GET_STEP_TODAY),
    ICommandResponse<TodaySportDataRsp> { rsp ->
        // rsp.totalSteps, rsp.calorie, rsp.walkDistance, rsp.sportDuration
    })

CommandHandle.getInstance().executeReqCmd(
    HeartRateSettingReq.getWriteInstance(true, 10, 10, 40, 110)) // enable, interval, start, low, high
CommandHandle.getInstance().executeReqCmd(BloodOxygenSettingReq.getWriteInstance(true, 2.toByte()))
CommandHandle.getInstance().executeReqCmd(PressureSettingReq.getWriteInstance(enable))
CommandHandle.getInstance().executeReqCmd(SugarLipidsSettingReq.getWriteTemperatureInstance(true, 2))
```

### 5.7 Real-time heart rate state machine — vendor guide p. 13–14 (HIGH)

```kotlin
const val ACTION_START = 0x01
const val ACTION_STOP = 0x02
const val ACTION_CONTINUE = 0x03   // HeartRateRealtimeMeasure.kt, verbatim

// start, only if SetTimeRsp.mSupportAppMeasure == true:
executeReqCmd(RealTimeHeartRate(0x01)) { rsp ->
    if (rsp.status == BaseRspCmd.RESULT_OK && rsp.heart > 0) showHeart(rsp.heart)
    handler.postDelayed(continueTask, 2_000L)     // poll every 2 seconds
}
// continue:
executeReqCmd(RealTimeHeartRate(0x03)) { ... }
// stop (onPause/onDestroy/timeout):
executeReqCmdNoCallback(RealTimeHeartRate(0x02))
```

> Vendor note: *"the first callback after start may return heart=0 or no valid
> heart-rate value, so do not request only once and do not wait too long before
> continuing."* (HIGH)

### 5.8 Device-initiated reports — vendor guide §12 (HIGH)

```kotlin
BleOperateManager.getInstance().addOutDeviceListener(ListenerKey.Heart, myDeviceNotifyListener)
override fun onDataResponse(resultEntity: DeviceNotifyRsp?) {
    if (resultEntity?.status != BaseRspCmd.RESULT_OK) return
    when (resultEntity.unsignedDataType) {          // use unsigned for values > 0x7f
        DeviceNotifyRsp.TYPE_BATTERY -> { /* loadData[1]=level, [2]=charging state */ }
        DeviceNotifyRsp.TYPE_STEP_CALORIE_DISTANCE -> { /* 0x12 */ }
        DeviceNotifyRsp.TYPE_EMOTION -> { /* 0x15 */ }
        DeviceNotifyRsp.TYPE_RECORD_FILE_COUNT -> { /* 0xD1 */ }
    }
}
BleOperateManager.getInstance().removeNotifyListener(ListenerKey.Heart)  // cleanup
```

`DeviceNotifyRsp.TYPE_*` constants (HIGH, full list from javap): 1 heart rate,
2 BP, 3 SpO2, 4 step, 5 body temperature, 6 sleep, 7 sport record, 8 alarm,
9 DND, 10 recording, 11 time format, 12 battery, 13 blood glucose, 14 watch face,
15 battery saving, 16 target, 17 raise wrist, 18 step/calorie/distance, 19 blood
lipids, 20 uric acid, 21 emotion, 32 GPS, 33 stock, 34 GPT status, 35 theme,
36 operation button, 37 Muslim tasbih click, 38 camera realtime, 39 auto temperature,
40 touch/gesture switch, 41 game event, 42 touch sleep, 43 HRV, 44 pressure,
45 custom button, 46 ultraviolet, 47 SOS, 48 couple event, 49 sport HR warning,
50 drink water, 51 sedentary, 52 alarm reminder, 53 activity sleep, 54 HR wear
status, 55 HR measure result, 56 Muslim custom data, 57 menstruation reminder,
58 auto HR alarm, 59 auto temperature minute, 60 couple detail, 61 high temperature
alarm, 62 ring find phone, 63 ECG lead, 207 audio play, 208 Wi-Fi OTA progress,
209 record file count. `CHARGE_STATUS_CHARGING=1`, `HAND_WEAR_LEFT=1`, `HAND_WEAR_RIGHT=2`.

Sport notification payload decode (`SportRecordActivity.kt` verbatim, HIGH) — note
`addSportDeviceListener(0x78, listener)` and big-endian fields:

```kotlin
private const val SPORT_NOTIFY_TYPE = 0x78
if (data.size < 14) return
val status          = readUnsignedBigEndian(data, 1, 1)
val durationSeconds = readUnsignedBigEndian(data, 2, 2)
val heartRate       = readUnsignedBigEndian(data, 4, 1)
val steps           = readUnsignedBigEndian(data, 5, 3)
val distanceMeters  = readUnsignedBigEndian(data, 8, 3)
val calorie         = readUnsignedBigEndian(data, 11, 3)
private fun readUnsignedBigEndian(data: ByteArray, start: Int, length: Int): Int {
    var value = 0
    for (index in start until start + length) value = (value shl 8) or (data[index].toInt() and 0xFF)
    return value
}
```

Sport type constants (HIGH — `SportTypeConstants`, PDF pp. 42–48) include
`WALK=4`, `ROPE_SKIPPING=5`, `SWIMMING=6`, `RUN=7`, `HIKING=8`, `CYCLING=9`,
`YOGA=22`, `TREADMILL=40`, `BASKETBALL=31`, `SQUARE_DANCE=110`, `BOXING=130`,
`MARATHON=70`, … ~200 values; use the SDK constant rather than literals.

### 5.9 High-risk operations and notifications — guide §§9–10 (HIGH)

```kotlin
BleOperateManager.getInstance().shutdown()
CommandHandle.getInstance().executeReqCmd(RestoreKeyReq(Constants.CMD_RE_BOOT), null)
CommandHandle.getInstance().executeReqCmd(RestoreKeyReq(Constants.CMD_RE_STORE), null)
CommandHandle.getInstance().executeReqCmd(BluetoothCloseReq.getWriteInstance(), null)

val req = SetANCSReq().apply { setCall(true); setSms(true); setQq(true); setWechat(true) }
CommandHandle.getInstance().executeReqCmd(req) { /* rsp.status == RESULT_OK */ }
MessPushUtil.pushMsg(type, "your message")   // type: 0 call, 1 SMS, 2 QQ, 3 WeChat, 5 FB, ...
CommandHandle.getInstance().executeReqCmd(
    NotificationEventNotifyReq.getCustomLightInstance(priority, light, loopCount, activeDuration, pauseDuration))
```

Custom notification ranges (HIGH): `priority` 0–255, `loopCount` 0–255,
`activeDuration` 1–127 in 100 ms units, `pauseDuration` 0–255 in 100 ms units;
light: 1 stop, 2 green, 3 red; vibration: 1 stop, 2 start.

### 5.10 Recording import — guide pp. 49–51 (HIGH)

```kotlin
val manager = RecordingPcmImportManager(context = activity, deviceAddress = deviceAddress,
    deviceName = deviceName,
    support = DeviceSupportFunctionRsp().apply {
        supportAudio = cached.supportAudio
        supportWifiImport = cached.supportWifiImport
        supportAudioCoding = cached.supportAudioCoding
        isOpusAudio = cached.isOpusAudio
    },
    listener = object : RecordingPcmImportListener {
        override fun onRecordingsChanged(list: List<RecordingDeviceRecording>) { /* UI */ }
        override fun onImportStarted(rec: RecordingDeviceRecording, format: RecordingPcmFormat) { /* open PCM sink */ }
        override fun onPcmData(rec: RecordingDeviceRecording, data: ByteArray) { /* write bytes */ }
        override fun onImportProgress(rec: RecordingDeviceRecording, percent: Int) { }
        override fun onImportCompleted(rec: RecordingDeviceRecording) { /* close */ }
        override fun onError(rec: RecordingDeviceRecording?, message: String, cause: Throwable?) { }
    })
manager.loadRecordings()
manager.importRecording(recording)
manager.release()
```

---

## 6. Data structures / packet parsing details

- **Steps detail**: `ReadDetailSportDataReq(dayOffset 0..6, startIndex 0..95, endIndex 0..95)` —
  15-minute slots; `BleStepDetails.timeIndex * 15` = minute of day. (HIGH)
- **Sleep**: `SleepNewProtoResp`: `st`/`et` Unix seconds, `lunchSt`/`lunchEt`,
  `list` of `DetailBean{d=durationMin, t=1 deep|2 light|3 awake|4 REM|5 not worn}`.
  `SleepDisplay.getSleepEfficiency()` / `getSleepScore()` 0..100. (HIGH)
- **HRV / pressure**: legacy display values are raw ÷ 10. (HIGH)
- **Emotion** (`EmotionRsp`): `status` 0..10 → 0 null, 1 excited, 2 happy, 3 pleased,
  4 calm, 5 nervous, 6 confused, 7 challenged, 8 uncomfortable, 9 sad, 10 anxious. (HIGH)
- **PPG raw data** (`StartHeartRateRsp` / `StopHeartRateRsp`): `ppgCount`,
  `greenLightPpgL/H`, `redLightPpgL/H`, `infraredPpgL/H`, accelerometer `xL/xH, yL/yH, zL/zH`;
  combined `greenLightPpg`, `redLightPpg`, `infraredPpg` as `Long`. (HIGH)
- **Sport record** (`SportPlusEntity`): `mSportType`, `mStartTime` (Unix s),
  `mDuration` (s), `mDistance` (m), `mCalories` (small cal), `mSpeedAvg`/`mSpeedMax`
  (cm/s), `mRateAvg`/`mRateMin`/`mRateMax`, `mElevation`/`mUphill`/`mDownhill` (cm),
  `mStepRate`, `mStepCount`, `mLocations` (`SportLocation.mRateReal`). (HIGH)

---

## 7. Evidence index / how this was derived

| Source | Location | What it proved |
|---|---|---|
| Vendor guide EN (51 pp.) | `sdk_ring_external_access_en.pdf` → extracted to `C:\Users\krish\AppData\Local\Temp\vendor\sdk_ring_external_access_en.txt` | Init sequence, receivers, all feature usage, ranges, retention, recommendations |
| `jar tf classes.jar` | `…\vendor\classes_list.txt` | Package structure (1148 entries) |
| `javap -p/-c/-constants` | `…\vendor\javap_all.txt`, `javap_c.txt`, `javap_reqrsp.txt`, `req_keys.txt` | Full signatures, UUIDs, command bytes, framing, CRC, capability flags, action codes |
| Sample Kotlin sources | `…\sample\app\src\main\java\com\qcwireless\sdksample\` | Exact integration code (init, scan, connect, cache, sport decode) |
| `AndroidManifest.xml`, `proguard.txt` | `…\vendor\aar\` | Permissions; RTK keep rules |
| Binary string scan (Python regex over all `.so`) | `…\vendor\so_strings.txt` | JNI exports, codec/crypto libraries, no band-protocol native code |

Limitations / LOW-confidence areas:

- Exact byte layouts of individual 14-byte payloads were not exhaustively
  decompiled for every request; the PDF documents parameters but not always byte
  offsets. Where needed, use the AAR's `getSubData()`/`acceptData()` bytecode per
  class as the authority (e.g. `javap -c -p <req class>`).
- Large-data multi-packet sequencing, task-chain timing and Wi-Fi recording import
  were not dynamically traced on a real band; treat ported implementations as
  needing device-in-the-loop verification.
- The Chinese PDF was not diffed line-by-line against the English one (same
  structure, 46 vs 51 pages); English was used as primary.

---

## 8. Flutter integration options

### 8.1 What can be ported to pure Dart (`flutter_blue_plus`)

| Feature | Why it's feasible | Confidence |
|---|---|---|
| Scan by name prefix / service UUID | `BleScannerHelper` wraps standard BLE scan; prefixes and UUIDs known | HIGH |
| Connect, disconnect, unbind, bond | Standard GATT + Android bond APIs; `flutter_blue_plus` can do connect/discoverServices; bond should be invoked via a tiny platform channel (`createBond` is not exposed by FBP) | HIGH |
| GATT subscribe/write on `6e40fff0…` | UUIDs and CCCD known; notify/subscribe standard | HIGH |
| 16-byte command framing + checksum + flag parsing | Fully recovered from bytecode; trivial Dart | HIGH |
| Capability reads (`SetTimeReq`, `DeviceSupportReq`) + gating | Request keys, response flags and factory parameters documented | HIGH |
| Settings read/write (HR, SpO2, BP, HRV, pressure, temp, DND, music, brightness, display, touch, goals, profile, PhoneId) | Same fixed framing; parameter semantics documented in PDF | HIGH (byte offsets of payloads should be verified per class) |
| Battery / steps / simple history queries | `SimpleKeyReq` + query requests; response field semantics documented | MEDIUM–HIGH |
| Real-time HR polling state machine | Documented exactly (0x01/0x03/0x02, 2 s) | HIGH |
| Device-notify dispatch (`DeviceNotifyRsp`) via notify characteristic | 16-byte responses + type constants + `loadData` semantics documented | HIGH |
| BLE-side recording import if device supports classic BLE transfer | Framing known but Opus/Speex decode would require Dart codecs; defer to wrapper | LOW |

A minimal Dart core would look like:

```dart
const svc = '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e';
const writeChar = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const notifyChar = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

Uint8List frame(int cmd, {List<int> payload = const []}) {
  final p = Uint8List(16);
  p[0] = cmd & 0xff;
  for (var i = 0; i < payload.length && i < 14; i++) p[i + 1] = payload[i] & 0xff;
  var sum = 0;
  for (var i = 0; i < 15; i++) sum += p[i];
  p[15] = sum & 0xff;
  return p;
}

({int cmd, int status, Uint8List payload}) parse(Uint8List p) {
  var sum = 0;
  for (var i = 0; i < p.length - 1; i++) sum += p[i];
  if ((sum & 0xff) != p.last) throw FormatException('bad checksum');
  return (cmd: p[0] & 0x7f, status: p[0] & 0x80,
          payload: Uint8List.sublistView(p, 1, p.length - 1));
}
```

### 8.2 What should stay behind a MethodChannel wrapper around the AAR

| Feature | Reason | Confidence |
|---|---|---|
| **Large-data sync** (sleep, SpO2 history, HRV, temperature series, RRI blocks, alarms, contacts, watch faces, Wi-Fi records) | Second serial-port profile, negotiated MTU (`CMD_PACKAGE_LENGTH`, default 20), 0xBC/CRC16 framing, per-feature inner headers and 5-second partial-response state machine, managed timeouts. Reimplementing all parsers in Dart is high-risk. | HIGH |
| **Task chain / batch sync / retry engine** (`newTaskChain()`, `submitManagedTask`, task categories, no-packet timeouts) | Subtle reliability logic encoded across ~200 inner classes; wiring is already validated by the vendor. | HIGH |
| **DFU / OTA** (`DfuHandle`) | Firmware update is safety-critical; wrapper gives proven flow + progress callbacks. | HIGH |
| **Device recording import** (`RecordingPcmImportManager`) | BLE/Wi-Fi transport selection, retries, Opus/Speex decode via JNI, file handling — all inside SDK; Dart would need codec ports and Wi-Fi network binding. | HIGH |
| **RTK earbud features** (EQ/ANC/voice prompts/bind auth) — only if product needs them | Requires `libDspConfig.so` JNI with ECC/AES; not expressible in Dart. | HIGH |
| **Android system pairing** (`bleCreateBond`, bond-state receivers) | Android-specific APIs not covered by FBP. | HIGH |

### 8.3 Suggested architecture

1. **Dart plugin** `qring_band` with two implementations behind one abstract API:
   - `PureDartQringPlatform` — FBP + the framing code above; handles scan, connect,
     capabilities, settings, battery/steps, realtime HR, notify dispatch.
   - `MethodChannelQringPlatform` — forwards method names (`init`, `scan`, `connect`,
     `executeReq`, `syncLargeData`, `startDfu`, `importRecordings`, …) to a thin
     Kotlin `QringPlugin` that holds singletons from §3 and returns
     `Map/String/Uint8List` results. Register `MyBluetoothReceiver` in
     `Application.onCreate()` exactly as in §5.1 (HIGH — critical).
2. Route events (connection state, device notify packets, sync progress) from the
   Kotlin receiver back to Dart over an `EventChannel`; keep the same `TYPE_*`
   constants.
3. Start with the MethodChannel path for end-to-end validation, then move features
   to the pure-Dart path one at a time, comparing packet logs
   (`Constants.setPacketLogEnabled(true)` / `BleOperateManager.setBleLogEnabled(true)`).
4. **Do not** try to wrap `com.oudmon.ble.base.bluetooth.BleBaseControl` GATT
   handling in JNI — there are no native band APIs; a Kotlin channel is sufficient.

---

## 9. Concrete recommendation (one paragraph)

**Ship a MethodChannel wrapper now for parity with the vendor sample; in parallel,
port the small-command protocol to Dart.** The recovered framing (16-byte +
checksum, 0xBC/CRC16 bulk framing), UUIDs, command table and capability flags are
stable enough to implement ~70% of day-to-day band features (scan/connect, time
sync, settings, realtime HR, battery/steps, notification reports) directly with
`flutter_blue_plus`. Keep the AAR behind the channel for large-data history sync,
DFU, task chains and recording import until those Dart parsers exist and are
validated against a real device. Native `.so` code is irrelevant to band control,
so no JNI work is required. (HIGH)
