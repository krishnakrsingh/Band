# QRing / QC Ring SDK PDFs — Extracted Protocol & API Reference

**Status:** Reverse-engineering reference, extracted verbatim from the two vendor PDFs in the project root.
**Output scope:** This document replaces guesswork with what the vendor actually documents. Where the vendor is silent, that is called out explicitly — do **not** assume a value.

---

## 0. CRITICAL SCOPE NOTE — read this first

The two source PDFs are **not raw wire-protocol specifications**. They are SDK integration guides generated from the vendor's `SDKSample` Android project. The wire protocol (BLE GATT UUIDs, opcode bytes, frame layout, CRC) is **hidden inside the closed-source AAR** (`qring_sdk_1.0.0.xx.aar`, package family `com.oudmon.ble.base.*`) and is **not published in either PDF**.

> "This guide is generated from the SDKSample project and is intended for external Android integrators." — EN p.1
> "本文档基于 SDKSample 项目整理，面向外部 Android 接入方。" — CN p.1

Direct answers to the extraction request:

| Requested item | Present in PDFs? | What is actually there |
|---|---|---|
| 1. BLE service/characteristic UUIDs | **NO — not a single UUID literal** | Only symbolic constants `Constants.CHAR_FIRMWARE_REVISION`, `Constants.CHAR_HW_REVISION` and callbacks `onCharacteristicRead(uuid,data)` / `onCharacteristicChange(address,uuid,data)`. |
| 2. Command byte tables (hex) | **Partially — no opcode table** | Symbolic `Constants.CMD_*` names only, with **no numeric values**. A few *parameter* hex values are given (see §3). |
| 3. Request/response frame formats, CRC/checksum | **NO frame layout, NO CRC rule anywhere** | Only a few **payload byte layouts** for device-initiated reports (§4.2). No packet header, length, opcode position, or checksum algorithm is documented. |
| 4. Data formats for HR/steps/sleep/SpO2/BP/ECG/HRV/temperature/battery/firmware | **Yes — field level only** (§7) | SDK object fields, types, ranges, units. **ECG has no data format** — only a capability flag `supportEcg`. |
| 5. Pairing/bonding/auth flow | **Flow yes, protocol no** (§6) | `supportBlePair` → `bleCreateBond()`, bind-success command, disconnect vs unbind semantics. **No PIN/key/exchange algorithm documented.** |
| 6. Haptics/vibrate/find-band/alarms/notifications | **Yes (§8)** | `FindDeviceReq()`, `NotificationEventNotifyReq` custom light/vibration with full parameter ranges, ANCS switches, `MessPushUtil.pushMsg`. **No alarm set/read command is documented** — only a `supportAlarm` capability flag. |
| 7. Sample code snippets | **Yes, extensively** (§13) | Kotlin snippets throughout; quoted below. |

**Implication for implementation:** these PDFs are sufficient to *use the vendor AAR*, and sufficient to reproduce *data interpretation and app-level behaviour*, but **insufficient to implement the BLE protocol from scratch**. To obtain opcodes/UUIDs/CRC you must decompile the AAR or sniff GATT traffic. This is marked as the top open gap in §15.

---

## 1. Source documents & extraction method

| Item | EN | CN |
|---|---|---|
| File | `sdk_ring_external_access_en.pdf` | `sdk_ring_external_access_cn.pdf` |
| Title | QRing Android SDK External Integration Guide | QRing Android SDK 外部接入文档 |
| Pages | 51 | 46 |
| Extracted characters | 86,264 | 58,971 |
| Embedded raster images | 0 | 0 |
| Content relationship | Superset (fuller tables & extra pages) | Translation; **no additional technical detail found** |

Extraction: `pymupdf 1.28.2`, `page.get_text("text")`. No OCR and no embedded images were needed; all tables are real text. Page numbers cited below are **PDF page numbers** (1-based), identical to the `===== PAGE n =====` markers in the extracted text.

The CN copy was checked specifically for "more detail" — it is a condensed translation. It has **no extra command tables**. The only material difference noticed: EN pp.48–51 contain a long sport-type constant table and the recording-PCM section in fuller form; CN p.45 mirrors it. Both agree on every numeric value that appears in both.

Vendor/product identifiers found in text: `qring_sdk_1.0.0.xx.aar`; sample path `D:\Project\Android\QRing_004\app\src\main\java\com\qcwireless\qcwatch\...`; SDK package `com.oudmon.ble.base.communication.sport.SportTypeConstants`, `com.oudmon.ble.base.recording`; Android SDK version mentioned explicitly: **1.0.0.53** (EN p.28, CN p.26). Device brand: QRing / 青橙 QRing / QC Wireless.

---

## 2. SDK architecture & connection lifecycle (the documented integration path)

### 2.1 Requirements & permissions (EN p.1, CN p.1)

> "Device: QC QRing wearable devices. Android: the legacy SDK document requires Android 5.0+ and Bluetooth 4.0+; the current Sample project uses minSdkVersion 26 . SDK file: app/libs/qring_sdk_1.0.0.xx.aar . Sample entry point: HomeActivity ."

Gradle:

```groovy
android { repositories { flatDir { dirs 'libs' } } }
dependencies { implementation(name: 'qring_sdk_1.0.0.xx', ext: 'aar') }
```

Manifest permissions: `BLUETOOTH`, `BLUETOOTH_ADMIN`, `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`, and for Android 12+ `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`, `BLUETOOTH_ADVERTISE`. Runtime Bluetooth + location permission must be granted before scanning.

> "The recording Opus decoder is packaged with the SDK AAR, so host applications do not need to add the jl_audio_decode AAR separately." — EN p.1

### 2.2 Required broadcast receivers (EN pp.2–4, CN pp.2–4)

`MyBluetoothReceiver extends QCBluetoothCallbackCloneReceiver` — **must be dynamically registered** in `Application.onCreate()` with `BleAction.getIntentFilter()` and `ContextCompat.RECEIVER_NOT_EXPORTED`.

Actions included in `BleAction.getIntentFilter()`:
`BLE_GATT_CONNECTED`, `BLE_GATT_DISCONNECTED`, `BLE_SERVICE_DISCOVERED`, `BLE_CHARACTERISTIC_READ`, `BLE_CHARACTERISTIC_CHANGED`, `BLE_DESCRIPTOR_WRITE`.

`BluetoothReceiver` — registered with `BleAction.getDeviceIntentFilter()` and `RECEIVER_EXPORTED`; listens to:
`BluetoothAdapter.ACTION_STATE_CHANGED`, `BluetoothDevice.ACTION_BOND_STATE_CHANGED`, `BluetoothDevice.ACTION_ACL_CONNECTED`, `BluetoothDevice.ACTION_ACL_DISCONNECTED`.

```kotlin
class MyApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        val sdkReceiver = MyBluetoothReceiver()
        ContextCompat.registerReceiver(applicationContext, sdkReceiver,
            BleAction.getIntentFilter(), ContextCompat.RECEIVER_NOT_EXPORTED)
        val deviceReceiver = BluetoothReceiver()
        ContextCompat.registerReceiver(applicationContext, deviceReceiver,
            BleAction.getDeviceIntentFilter(), ContextCompat.RECEIVER_EXPORTED)
        BleOperateManager.getInstance(this)
        BleOperateManager.getInstance().init()
    }
}
```

### 2.3 Mandatory initialisation order (EN pp.3–4, 51; CN pp.3–4, 46)

> "After onServiceDiscovered() is reached, request SetTimeReq and DeviceSupportReq.getReadInstance() first. Wait until SetTimeRsp / DeviceSupportFunctionRsp is returned and support capabilities are cached before syncing or querying health data such as steps, sleep, heart rate, blood oxygen, HRV, pressure, and temperature." — EN p.3

1. `onServiceDiscovered()` → call `LargeDataHandler.getInstance().initEnable()`.
2. Add a **short delay / serial queue** before sending commands — GATT/notify state is not ready immediately.
3. Send `SetTimeReq(1)` and `DeviceSupportReq.getReadInstance()` serially; cache both responses.
4. Only then sync/query health data. On no-response: **retry** per business retry count/interval; do not treat first no-response as "unsupported".
5. Before every command: check system Bluetooth is ON and SDK connection state (`@BleIsConnected` pre-check).

```kotlin
CommandHandle.getInstance().executeReqCmd(SetTimeReq(1), ICommandResponse<SetTimeRsp> { /* cache */ })
CommandHandle.getInstance().executeReqCmd(DeviceSupportReq.getReadInstance(),
    ICommandResponse<DeviceSupportFunctionRsp> { /* cache */ })
```

---

## 3. Command surface & every documented numeric constant

No opcode table exists. The vendor deliberately tells integrators to use SDK constants instead of literals:

> "SimpleKeyReq(command) — Byte; Constants.CMD_* — Sends a command that has no additional payload, such as bind success or battery query. Use an SDK constant rather than a literal value." — EN p.7

### 3.1 Symbolic `Constants.CMD_*` names (values NOT published)

| Constant | Purpose | Source |
|---|---|---|
| `Constants.CMD_BIND_SUCCESS` | Sent after successful connection | EN p.6 |
| `Constants.CMD_GET_DEVICE_ELECTRICITY_VALUE` | Battery query → `BatteryRsp` | EN pp.4, 8 |
| `Constants.CMD_GET_STEP_TODAY` | Today's steps → `TodaySportDataRsp` | EN p.9 |
| `Constants.CMD_GET_ANCS_ON_OFF` | Read ANCS switches → `ReadANCSRsp` | EN p.31 |
| `Constants.CMD_RE_BOOT` | Reboot device | EN p.37 |
| `Constants.CMD_RE_STORE` | Restore factory settings | EN p.37 |
| `Constants.CMD_TAKING_PICTURE` | Notify key for camera events | EN p.30 |

Other symbolic-only constants: `Constants.CHAR_FIRMWARE_REVISION`, `Constants.CHAR_HW_REVISION`; `ListenerKey.Heart`; `StartHeartRateReq.TYPE_*`, `StartHeartRateReq.ACTION_*`, `StartHeartRateReq.TYPE_One_lick_Measurement`; `SugarLipidsSettingReq.TYPE_TEMPERATURE / TYPE_RRI / TYPE_EMOTION`; `RealTimeHeartRate` action byte; `CameraReq.ACTION_*`; `CameraNotifyRsp.ACTION_*`; `NotificationEventNotifyReq` factories.

**Ambiguity (AMB-01):** none of the above have published byte values. `SimpleKeyReq` takes a `Byte`, so values are single-byte, but the numbers are unknown.

### 3.2 Published numeric / hex values (complete list)

| Context | Value(s) | Meaning | Source |
|---|---|---|---|
| `RealTimeHeartRate(type)` | `0x01` / `0x02` / `0x03` | start / stop / continue (prose also writes `1`, `2`, `3`) | EN pp.14–15; CN pp.13–14 |
| `SetTimeReq(language)` | `1` | Sample language value; "use the language value required by the product protocol" | EN pp.3, 5 |
| Sport listener key | `0x78` | `addSportDeviceListener(0x78, listener)` | EN pp.40–41 |
| `PhoneSportReq.getSportStatus(status, …)` | `1` / `2` / `3` / `4` / `6` | start / pause / continue / end / start-timestamp | EN pp.40–42 |
| `NotificationEventNotifyReq.getEventInstance` | `0..9` | event types (§8.4) | EN pp.33–34 |
| `MessPushUtil.pushMsg(type, …)` | `0x00,0x01,0x02,0x03,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0d,0x0e` | notification message types (§8.3) | EN pp.32–33 |
| Custom light `light` | `0/1/2/3` | NULL / Stop / Green / Red | EN p.34 |
| Custom vibration `vibration` | `0/1/2` | NULL / Stop / Start | EN p.34 |
| `priority`, `loopCount`, `activeDuration`, `pauseDuration` | `0..255`, `0..255`, `1..127`, `0..255` | single-byte protocol fields; durations in **100 ms** units | EN p.35 |
| `TouchControlReq.getWriteInstance(type, …)` | `9` / `0` | open / close function; `isTouch=true` touch, `false` gesture | EN pp.27–29 |
| Touch top-level `type` | `0` / `1` / `2` | normal touch / gesture / RT11 touch | EN p.28 |
| Touch `appType` | `0..10` | function map (§9.2) | EN p.29 |
| Touch `strength`, `sleepTime`, RT11 `state` | `1..10`, `1..5 min`, `0/1` | gesture strength, auto-sleep, awake/sleeping | EN p.28–29 |
| `BpSettingReq` sample interval | `60` min | legacy default measurement period | EN p.12 |
| `IntellReq` sample value | `5` | firmware-defined level | EN p.36 |
| `MuslimTargetReq` sample target | `33` | praise/count target | EN p.36 |
| `readUnsignedBigEndian` | — | big-endian unsigned decoder (§4.2) | EN p.42 |
| `DeviceNotifyRsp` `dataType` | see §11 | device report discriminators | EN pp.39–40 |
| `SportTypeConstants` | 4…238 | 176 sport types (§14) | EN pp.42–48 |
| Battery response | `0..100` | battery percentage | EN p.8 |
| `Sleep` stage `t` | `1..5` | deep/light/awake/REM/none (§7.2) | EN p.11 |
| Emotion `status` | `0..10` | emotion states (§7.11) | EN pp.20–21 |

**Ambiguity (AMB-02):** `MessPushUtil` type `0x04` and `0x0c` are absent from the list. ANCS advertises a TIM switch but no matching push type is documented.

---

## 4. Frames, checksums, raw payload layouts

### 4.1 Frame format / CRC — NOT DOCUMENTED

> No document section describes a packet header, start byte, length field, opcode byte position, sequence number, CRC, XOR, or checksum. Searched both EN and CN text for `CRC`, `checksum`, `校验`, `XOR`, `frame`, `帧` — no protocol-level hits.

All commands are issued through the SDK black box:

```kotlin
CommandHandle.getInstance().executeReqCmd(<Req>(), ICommandResponse<Rsp> { ... })
CommandHandle.getInstance().executeReqCmdNoCallback(<Req>())
CommandHandle.getInstance().addNotifyListener(<cmdId>, ICommandResponse<Rsp> { ... })
```

Therefore do not invent a frame format. Capture real BLE traffic / decompile the AAR if a native implementation is required.

### 4.2 Raw byte layouts that ARE documented

**(a) Sport real-time report — listener key `0x78`** (EN pp.41–42, CN pp.36–37). Minimum length **14 bytes**. Multi-byte fields are **unsigned big-endian**:

| `loadData` index | Width | Field | Notes |
|---|---:|---|---|
| `[1]` | 1 | sport state | device sport notification state |
| `[2..3]` | 2 | duration | seconds |
| `[4]` | 1 | heart rate | bpm |
| `[5..7]` | 3 | steps | unsigned |
| `[8..10]` | 3 | distance | metres; divide by 1000 for km |
| `[11..13]` | 3 | calorie | legacy app divides by 1000 for display |

> "if (data.size < 14) return; val status = readUnsignedBigEndian(data, 1, 1); val durationSeconds = readUnsignedBigEndian(data, 2, 2) ..." — EN p.41

Decoder supplied by the vendor:

```kotlin
private fun readUnsignedBigEndian(data: ByteArray, start: Int, length: Int): Int {
    var value = 0
    for (index in start until start + length) {
        value = (value shl 8) or (data[index].toInt() and 0xFF)
    }
    return value
}
```

**(b) Battery report** (EN p.39): `DeviceNotifyRsp.TYPE_BATTERY` → `loadData[1]` = battery level, `loadData[2]` = charging state; `DeviceNotifyRsp.CHARGE_STATUS_CHARGING` means charging.

**(c) General report rule** (EN p.40): check `status == BaseRspCmd.RESULT_OK` before parsing; `dataType` may be signed — compare `unsignedDataType` when value > `0x7f` (e.g. `0xD1`).

**(d) Legacy scalar encodings stated in text:** HRV and pressure legacy display values are **raw value / 10** (EN pp.16, 19); step detail uses 15-minute slots; calories are "small calories"; target calorie write sends displayed kcal **× 1000** (EN p.25); real-time sport calories are divided by 1000 in the sample display.

---

## 5. Capability discovery (must be cached before any data query)

### 5.1 `SetTimeRsp` capability fields (EN pp.5–6, CN pp.4–5)

| Field(s) | Type | Meaning |
|---|---|---|
| `mSupportTemperature`, `mSupportBloodOxygen`, `mSupportBloodPressure`, `mSupportPressure`, `mSupportHrv` | Boolean | health capability flags; prefer `supports*()` helpers where present |
| `mSupportPlate`, `mSupportCustomWallpaper`, `mMaxWatchFace` | Boolean, Int | built-in/custom watch face, max watch-face count |
| `mSupportMenstruation`, `mSupportFeature`, `mSupportOneKeyCheck`, `mSupportWeather`, `mNewSleepProtocol` | Boolean | cycle, fatigue, one-key check, weather, new-sleep-protocol |
| `mSupportContact`, `mMaxContacts`, `mSupportManualHeart`, `mSupportManualBloodOxygen`, `mSupportAppMeasure` | Boolean, Int | contacts + capacity; manual/App-started measurement. **Check `mSupportAppMeasure` before `RealTimeHeartRate`** |
| `mSupportECard`, `mSupportLocation`, `mMusicSupport`, `mEbookSupport`, `mSupportWeChat`, `mSupportAvatar` | Boolean | e-card, location, music, ebook, WeChat, avatar |
| `mSupportBloodSugar`, `bpSettingSupport`, `mYaWeiSupport`, `mSupportRecord`, `rtkMcu` | Boolean | blood sugar, BP settings, diastolic/systolic calculation, sport record, RTK MCU |

### 5.2 `DeviceSupportFunctionRsp` capability bitmap fields (EN pp.6–7, 36; CN pp.6–7, 32–33)

| Field group | Flags (all Boolean unless noted) | Meaning |
|---|---|---|
| Touch | `supportTouch`, `supportGesture`, `onlyTouch`, `tpSleep` | touch / gesture / touch-only / touch-panel sleep |
| Prayer | `supportMoslin`, `supportWorship`, `supportNewPraise`, `supportMoslinTouch` | Muslim/prayer/praise + touch control |
| System | `supportAPPRevision`, `supportBlePair`, `resumeServices` | app revision, **system BLE pairing**, service resume |
| Ring media | `supportRingMusic`, `supportRingVideo`, `supportRingEbook`, `supportRingCamera`, `supportRingPhoneCall`, `supportRingGame` | ring-side media/camera/call/game |
| Ring media touch | `supportRingMusicTouch`, `supportRingVideoTouch`, `supportRingEbookTouch`, `supportRingCameraTouch`, `supportRingPhoneCallTouch`, `supportRingGameTouch` | touch control for each |
| Health | `supportHeart`, `supportHeartTouch`, `supportIntervalHeartRate`, `supportIntervalHeartRateRemind`, `supportIntervalBloodOxygen`, `supportIntervalTemperature` | HR/touch, interval health measurement |
| Health 2 | `supportLongSit`, `supportDrink`, `supportSkinTemperature`, `supportNoSingleTemperature`, `supportEcg`, `supportEmotion` | sedentary, drink, skin temp, no-single-temp, **ECG**, emotion |
| Alerts | `supportNotification`, `supportCallReminder`, `supportRingGestureDND`, `supportDoNotDisturb`, `supportAlarm` | notification, call reminder, gesture DND, DND, **alarm** |
| Model/social | `supportRt11`, `deviceNoScreen`, `supportAiAnalyze`, `supportLoverSpace`, `supportFriends`, `supportLoverInteract`, `supportUltraviolet` | model/social/analysis/UV |
| Recording (EN p.49) | `supportAudio`, `supportWifiImport`, `supportAudioCoding`, `isOpusAudio` | recording import capabilities |

---

## 6. Pairing / bonding / connect / disconnect

Flow (EN pp.6–8):

1. Scan: `BleScannerHelper.getInstance().scanDevice(context, null, scanCallback)` — filters by device name, sorts by RSSI. `stopScan(context)`.
2. Connect: `BleOperateManager.getInstance().connectDirectly(address)` or `connectWithScan(address)`.
3. On connect success: `SimpleKeyReq(Constants.CMD_BIND_SUCCESS)`.
4. Read `DeviceSupportReq.getReadInstance()` → cache `supportBlePair`.
5. If `supportBlePair == true`: call `BleOperateManager.getInstance().bleCreateBond()` automatically; keep system bond-state receiver to react to success/cancel/failure. Manual entry: `HomeActivity.fivBtPair`.
6. Disconnect semantics:

| User action | `supportBlePair = true` | `supportBlePair = false` |
|---|---|---|
| "Disconnect" | `unBindDevice()` — disconnect **and** remove binding; refresh UI | `disconnect()` — close BLE connection only, keep binding |
| "Unbind" | `unBindDevice()` regardless of flag | `unBindDevice()` regardless of flag |

When Bluetooth is turned off: `setBluetoothTurnOff(false)` + `EventBus.post(BluetoothEvent(false))`.
When turned back on: `setBluetoothTurnOff(true)`, set `reConnectMac = DeviceManager.getInstance().deviceAddress`, `connectDirectly(...)`.

**Ambiguity (AMB-03):** No pairing PIN, passkey, OOB, key exchange, or authentication protocol is described; "supportBlePair" only selects Android system bonding vs not. No evidence of application-level crypto/auth in these PDFs.

---

## 7. Health & sensor data formats (field level)

### 7.1 Steps (EN pp.9–10)

`SimpleKeyReq(Constants.CMD_GET_STEP_TODAY)` → `TodaySportDataRsp`:

| Field | Type / unit | Meaning |
|---|---|---|
| `sportTotal.daysAgo`, `year`, `month`, `day` | Int | day offset (0 = today) and summary date |
| `totalSteps`, `runningSteps`, `calorie`, `walkDistance` | Int; steps, cal, m | daily total/running steps, small calories, distance |
| `sportDuration`, `sleepDuration` | Int, min | activity and sleep duration |

Detail: `ReadDetailSportDataReq(dayOffset 0..6, startIndex..endIndex 0..95)`; 96 slots × 15 min; minute-of-day = `timeIndex * 15`. Response `ReadDetailSportDataRsp.bleStepDetailses: List<BleStepDetails>` with `year/month/day/timeIndex`, `walkSteps`, `runSteps`, `distance`, `calorie`.

`ActivityScoreUtils.calculateActivityScore(steps, age)` → `Int 0..100`, age-banded, capped at 100; returns 0 if `steps <= 0` or `age <= 0`.

### 7.2 Sleep (EN pp.10–11)

`LargeDataHandler.getInstance().syncSleepList(0, ILargeDataSleepResponse, ILargeDataLaunchSleepResponse)` — two callbacks: "new sleep display data" and "new-protocol sleep data".

`SleepNewProtoResp`:

| Field | Type | Meaning |
|---|---|---|
| `dayIndex` | Int 0..6 | 0 today, 1 yesterday (device retention window) |
| `st`, `et` | Int, Unix seconds | main sleep start/end; convert to local only for display |
| `list` | `List<DetailBean>` | ordered main-sleep segments |
| `lunchBreak`, `lunchSt`, `lunchEt` | Boolean, Unix seconds | nap present + start/end |
| `DetailBean.d` | Int, min | segment duration |
| `DetailBean.t` | Int 1..5 | **1 deep, 2 light, 3 awake, 4 REM, 5 no sleep / not worn** |

`SleepDisplay`: `sleepEfficiency` 0..100 (0 when no valid sleep); `sleepScore` 0..100 computed by SDK.

`LongSitResp`: `index` (day offset, 0 today), `list` of `DetailBean(d, t)` where **t: 0 static (<30 steps/min), 1 sedentary triggered, 2 moving**.

### 7.3 Heart rate & real-time HR (EN pp.12–17)

Settings:
`HeartRateSettingReq.getReadInstance()` / `getWriteInstance(enable, interval[, startInterval, low, high[, mainSwitch]])`.
Example: `getWriteInstance(enable, 10, 10, 40, 110)` — interval 10, start interval 10, low 40, high 110.
Response `HeartRateSettingRsp`: `enable`, `heartInterval`, `startInterval`, `tooLowReminder`, `tooHighReminder`, `mainSwitch`.

> "Heart rate, blood pressure, blood oxygen, HRV, pressure, and temperature automatic-measurement settings can all be enabled or disabled with the enable parameter ... keep the other protocol-required fields, such as intervals, time windows, or reminder thresholds, even when disabling a setting." — EN p.12

**Real-time HR state machine — exact vendor algorithm (EN pp.13–14, 51):**

1. Guard: `if (!setTimeRsp.mSupportAppMeasure) return`.
2. `RealTimeHeartRate(0x01)` — start. First callback may have `heart = 0`; do not display until `heart > 0`.
3. Only **after start succeeds**, poll `RealTimeHeartRate(0x03)` via `Handler.postDelayed(..., 2_000L)`.
4. Display `rsp.heart` only when `status == RESULT_OK && heart > 0`.
5. Stop with `RealTimeHeartRate(0x02)` (`executeReqCmdNoCallback`) from `onPause`/`onDestroy`/stop button/timeout; remove callbacks to avoid background polling.

Also `StartHeartRateReq.getRealtimeHeartRate(action)` with `ACTION_*` constants (values not published); `RealTimeHeartRateRsp.heart: Int`.

Manual measurement: `BleOperateManager.manualModeHeart({ rsp -> rsp.value }, false)`, `manualModeSpO2(...)`, `manualModePressure(callback, isStop)`.

History: `ReadHeartRateReq(utcTime: Long Unix seconds)` → `ReadHeartRateRsp(dayIndex, mUtcTime, interval, range, endFlag, mHeartRateArray, array)` — legacy compact and minute-indexed arrays; map indexes to time using returned `interval`.

### 7.4 PPG / RRI raw data (EN pp.12–13, 15–18)

`manualModeHeartRateRawData(callback, 25, false)` / `manualModeBloodOxygenRawData(callback, 25, false)`; third arg `true` stops. `manualModeHeartPPG(...)` / `manualModeBloodOxygenPPG(...)` return PPG fields together with the manual result.

`StartHeartRateReq.getSimpleReq(type[, sampleRate])` with `TYPE_*`; one-key measurement uses `StartHeartRateReq.TYPE_One_lick_Measurement` → `StopHeartRateRsp` with `heart, hrv, bloodOxygen, stress, temperature`.

`StartHeartRateRsp` / `StopHeartRateRsp` fields (EN p.16):

| Field | Description |
|---|---|
| `type`, `errCode` (0 = normal), `value`, `sbp`, `dbp` | measurement type, status, generic value, BP values |
| `ppgCount`, `greenLightPpgL/H`, `redLightPpgL/H`, `infraredPpgL/H` | raw PPG sequence + low/high words per channel |
| `xL/xH`, `yL/yH`, `zL/zH` | accelerometer axes, low/high words |
| `heartRate`, `bloodOxygen`, `rri`, `heart`, `hrv`, `stress`, `temperature`, `intervalTemperature` | mode-specific calculated values — read only fields applicable to `type` |
| `greenLightPpg`, `redLightPpg`, `infraredPpg` (Long, `StopHeartRateRsp` only) | combined raw channels |

RRI block sync: `RRI_BLOCK_COUNT = 40`, `RRI_BLOCK_SIZE = 4096 bytes`, `RRI_FRAGMENT_REQUEST_LEN = 1000 bytes`; `syncRriBlockList(address, cb)` → `RriBlockDescription(blockId, startMinuteSec, endMinuteSec)`; `syncRriBlock(address, blockId, cb)` → `rawBytes` + `RriMinuteData(minuteStartSec, rri)`. **Never hard-code block IDs.**

### 7.5 Blood pressure (EN pp.12, 16, 19)

`BpSettingReq.getReadInstance()` / `getWriteInstance(enable, StartEndTimeEntity(9,0,18,0), 60)` — time window 09:00–18:00, period 60 min (legacy default).
`BpReadConformReq(confirm: Boolean)` — confirms timed BP sync; confirmed records may be deleted by device.
`ReadPressureReq(utcTime)` → `ReadBlePressureRsp.valueList[]` with `time` (Unix s), `dbp`, `sbp` (mmHg).
`BpDataRsp`: `bpDataEntity.year`, `mouth` [sic], `day`, `timeDelay`, `bpValues` (each with minute-of-day + value).
Retention: 7 days, **reports only once**.

### 7.6 SpO₂ / blood oxygen (EN pp.12, 15)

`BloodOxygenSettingReq.getReadInstance()` / `getWriteInstance(enable, 2.toByte())` — interval byte (sample 2).
`manualModeSpO2`; raw `manualModeBloodOxygenRawData(..., 25, false)` → `redLightPpg`, `infraredPpg`, `bloodOxygen`.
`StartHeartRateRsp.bloodOxygen`; `StopHeartRateRsp.bloodOxygen`.
Retention: SpO₂ 3 days; one-minute SpO₂ 7 days.

### 7.7 HRV (EN pp.15–16)

`HrvSettingReq.getReadInstance()` / `getWriteInstance(enable)` (+ optional interval).
`HRVReq(dayOffset: Byte 0..6)` → `HRVRsp(offset, endFlag, hrvArray: ByteArray, range, today)`.
> "Legacy display values are raw value divided by 10 ." — EN p.16

Retention: 7 days.

### 7.8 Pressure / stress (EN pp.18–19)

`PressureSettingReq.getReadInstance()` / `getWriteInstance(enable[, interval])`.
`PressureSettingRsp`: `enable`, `minInterval`, `interval`, `intervalSettingSupported`.
Interval candidates **5/10/15/20/30/60 min**, filtered by `minInterval`; fall back to `minInterval` if all candidates are smaller. Compatibility path: `cacheIntervalSettings(minInterval, interval)` before building request, then `clearCachedIntervalSettings()` immediately after `getWriteInstance(enable)`.

`PressureReq(dayOffset 0..6)` → `PressureRsp(offset, endFlag, pressureArray: ByteArray, range, today)`; legacy display = raw/10.
Queries: `getTodayPressure`, `getPressure(dayIndex)`, `getPressures(0, 7)`.
Manual: `manualModePressure(callback, isStop)` — `false` start, `true` stop → `StartHeartRateRsp.getValue()`.

### 7.9 Temperature (EN pp.12, 15, 17, 23–24)

Settings via `SugarLipidsSettingReq.getReadTemperatureInstance()` / `getWriteTemperatureInstance(enable[, interval])`; low-level `getReadInstance(type)` / `getWriteInstance(type, enable, value[, interval])` with `TYPE_TEMPERATURE`, `TYPE_RRI`, `TYPE_EMOTION`.
`BloodSugarLipidsSettingRsp`: `type`, `enable`, `value`, `startInterval`, `interval`, `read` flag, `rriAutoMeasureEnable` — interpret value fields according to `type`.
Queries: `getTodayTemperature(callback)`, `getTemperature(dayIndex)`, `getTemperatures(0,7)`.
`DegreeSwitchReq.getWriteInstance(enable, celsius)` — temperature display + °C/°F.
Retention: temperature 7 days, one-minute temperature 7 days, **three-value temperature** 7 days, **manual body temperature stored in App only** (not fetched from device), blood glucose 7 days.

### 7.10 ECG (EN p.7 only)

Only `DeviceSupportFunctionRsp.supportEcg` is documented. **No ECG setting, command, waveform format, or result field appears in either PDF.** Marked as gap AMB-06.

### 7.11 Emotion (EN pp.20–21)

`SugarLipidsSettingReq.getReadEmotionInstance()` / `getWriteEmotionInstance(enable)`.
`getEmotion(dayIndex)` / `getEmotions(0,7)` → `EmotionRsp(offset, endFlag, range, today, emotionArray: ByteArray, valueList[].value/status)`.

| status | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| meaning | null | excited | happy | pleased | calm | nervous | confused | challenged | uncomfortable | sad | anxious |

### 7.12 Sport records (EN pp.21–23)

`getSport(dayIndex)` / `getSports(0,7)` → `SportPlusEntity`:

| Field | Type / unit | Field | Type / unit |
|---|---|---|---|
| `mSportType` | Int index | `mRateMax` | bpm |
| `mStartTime` | Unix s | `mElevation` | Int, cm |
| `mDuration` | Int, s | `mUphill` | Int, cm |
| `mDistance` | Int, m | `mDownhill` | Int, cm |
| `mCalories` | Float, small cal | `mStepRate` | steps/min |
| `mSpeedAvg` | Int, cm/s | `mSportCount` | Int |
| `mSpeedMax` | Int, cm/s | `steps` | Int |
| `mRateAvg` | bpm | `mLocations` | `List<SportLocation>` |
| `mRateMin` | bpm | `SportLocation.mRateReal` | bpm |

Retention: latest 7 records (by count).

### 7.13 Battery & firmware (EN p.8)

- Battery query: `SimpleKeyReq(Constants.CMD_GET_DEVICE_ELECTRICITY_VALUE)` → `BatteryRsp.batteryValue 0..100`, `isCharging` Boolean. Also live report `TYPE_BATTERY` (§4.2b).
- Firmware/hardware version: **not a command** — read GATT characteristics via `QCBluetoothCallbackCloneReceiver.onCharacteristicRead(uuid, data)`, cached from `Constants.CHAR_FIRMWARE_REVISION` and `Constants.CHAR_HW_REVISION`. No UUID values published; no version string encoding documented.

### 7.14 Device-side retention windows (EN pp.23–24, CN pp.21–22)

| Data | Window | Data | Window |
|---|---|---|---|
| Activity steps | 7 days | Blood oxygen | 3 days |
| Sleep | 7 days | One-minute blood oxygen | 7 days |
| Sport records | latest 7 records | HRV | 7 days |
| Heart rate | 7 days | Blood pressure | 7 days (reports only once) |
| One-minute heart rate | 3 days | Temperature | 7 days |
| Pressure | 7 days | One-minute temperature | 7 days |
| Manual body temperature | App only | Three-value temperature | 7 days |
| Blood glucose | 7 days | | |

> "The actual synced result still depends on device firmware, device capability, and the API response." — EN p.23

---

## 8. Haptics / find-band / light / vibration / alarms / notifications

### 8.1 Find device (EN p.8)

```kotlin
CommandHandle.getInstance().executeReqCmd(FindDeviceReq()) { }
```
No parameters, no duration/intensity documented.

### 8.2 ANCS notification switches (EN pp.31–32)

```kotlin
val req = SetANCSReq().apply { setCall(true); setSms(true); setQq(true); setWechat(true) }
CommandHandle.getInstance().executeReqCmd(req) { /* status == RESULT_OK */ }
CommandHandle.getInstance().executeReqCmd(SimpleKeyReq(Constants.CMD_GET_ANCS_ON_OFF),
    ICommandResponse<ReadANCSRsp> { /* isCall, isSms, isWechat */ })
```

`SetANCSReq`: named setters per app — call, SMS, QQ, WeChat, Facebook, WhatsApp, Twitter, Skype, Line, LinkedIn, Instagram, TIM, Snapchat, others; `setAllOpen()` opens all. Low-level form `SetANCSReq(stateMask: Short, ancsMask: Short)` — two Short bitmasks; **bit positions not published** (AMB-04).
`ReadANCSRsp`: `stateMask`, `ancsMask` (Short) + decoded booleans for the same app list.

### 8.3 Real notification forwarding (EN pp.32–33)

Declare `MyNotificationService : NotificationListenerService` with `BIND_NOTIFICATION_LISTENER_SERVICE`, then `MessPushUtil.pushMsg(type, "your message")`.

| `type` | Meaning | `type` | Meaning |
|---|---|---|---|
| `0x00` | Incoming call | `0x08` | Skype |
| `0x01` | SMS | `0x09` | Line |
| `0x02` | QQ | `0x0a` | LinkedIn |
| `0x03` | WeChat | `0x0b` | Instagram |
| `0x05` | Facebook | `0x0d` | Snapchat |
| `0x06` | WhatsApp | `0x0e` | Other notification |
| `0x07` | Twitter | | |

Low-level: `PushMsgUintReq(type: Byte, messageId: Int, length: Int, payload: ByteArray)` — prefer `MessPushUtil` so encoding/fragmentation stay consistent. **No encoding (charset) or fragmentation algorithm documented** (AMB-05).

### 8.4 Notification events, custom light, custom vibration (EN pp.33–35)

```kotlin
NotificationEventNotifyReq.getEventInstance(eventType)
NotificationEventNotifyReq.getCustomLightInstance(priority, light, loopCount, activeDuration, pauseDuration)
NotificationEventNotifyReq.getCustomVibrationInstance(priority, vibration, loopCount, activeDuration, pauseDuration)
```

**Event types:** 0 NULL · 1 double-click button · 2 pairing · 3 "miss you" · 4 "love you" · 5 "need you" · 6 sad · 7 love-letter · 8 custom light notification · 9 custom vibration notification.
**Light:** 0 NULL · 1 Stop · 2 Green · 3 Red.
**Vibration:** 0 NULL · 1 Stop · 2 Start.

| Parameter | Range | Unit / notes | Sample presets |
|---|---|---|---|
| `priority` | 0..255 | single-byte; larger = higher priority | 0/1/3/5/10 |
| `loopCount` | 0..255 | single-byte | 1/3/5/10 |
| `activeDuration` | 1..127 | **100 ms** units; light-on or vibration duration | 1/5/10/20/50/127 |
| `pauseDuration` | 0..255 | **100 ms** units; single-byte | 0/5/10/20/50 |

### 8.5 DND, music switch, alarms (EN pp.35–36)

`DndReq.getWriteInstance(true, StartEndTimeEntity(22, 0, 7, 0))` — overnight 22:00–07:00 supported by compatible firmware. `MusicSwitchReq.getReadInstance()/getWriteInstance(enable)`; extended firmware form `getNewWriteInstance(enable, firstValue, secondValue, text)` (product-specific).
**Alarms:** only the capability flag `DeviceSupportFunctionRsp.supportAlarm` is documented — no alarm command, no alarm data format, no setter/getter in either PDF (AMB-06).

---

## 9. Display, touch, device settings, targets, profile

### 9.1 Display (EN pp.26–28)

`BrightnessSettingsReq`, `DisplayClockReq(enable)`, `DisplayOrientationReq(firstFlag, secondFlag)`, `DisplayStyleReq(style)`, `DisplayTimeReq(startHour, startMinute, endHour, endMinute, duration)` (+ `getWriteInstanceNew(..., enable)`, `getDeleteInstance()`), `DialIndexReq(index)`, `PalmScreenReq` (`getReadInstance`, `getRingReadInstance`, `getWriteInstance(enable, left)`), `TouchControlReq`.
`PalmScreenRsp`: `enable`, `left`, `needPalm`, `screenLight`, `maxLight`, `dnd`, `start`, `end`.

### 9.2 Touch / gesture / RT11 (EN pp.27–29)

Capability gates: touch → `supportTouch`; gesture → `supportGesture`; RT11 → `supportRt11 && tpSleep`.
`TouchControlReq.getReadInstance(isTouch)`, `getWriteInstance(type, isTouch, strength[, sleepTime])`, `getWriteTpSleepInstance(appType, state)`.
Convention: `type = 9` opens, `0` closes; `isTouch = true` touch / `false` gesture; `strength` 1..10; `sleepTime` 1..5 min; RT11 `state` 0 awake / 1 sleeping.
`TouchControlResp`: `isRead()`, `isTouch()`, `getAppType()`, `getStrength()`, `getSleepTime()`, `isTouchSleep()`.

| `appType` | Function | `appType` | Function |
|---:|---|---:|---|
| 0 | Close | 6 | Phone-call control |
| 1 | HID music control | 7 | Game control |
| 2 | HID short-video control | 8 | Manual heart-rate measurement |
| 3 | Muslim/praise counter | 9 | Touch event report |
| 4 | HID e-book control | 10 | Lover interaction report |
| 5 | Camera control | | |

### 9.3 Device settings, camera, wear calibration (EN pp.30–31)

`DegreeSwitchReq(enable, celsius)`, `BatterySavingReq(enable)`.
Camera: `CameraReq(CameraReq.ACTION_INTO_CAMARA_UI | ACTION_KEEP_SCREEN_ON | ACTION_FINISH)`; observe via `addNotifyListener(Constants.CMD_TAKING_PICTURE.toInt(), ...)` → `CameraNotifyRsp.ACTION_TAKE_PHOTO` / `ACTION_FINISH` (also `ACTION_INTO_CAMERA_UI`).
Wear calibration: `BleOperateManager.ringCalibration(true, listener)` / `(false, null)`; use when HR cannot be measured or values appear with no finger worn.

### 9.4 Targets, time format, PhoneId (EN pp.24–26)

`TargetSettingReq.getWriteInstance(8000, 500, 3000, 60, 600)` = steps, calorie, distance(m), sport minutes, sleep minutes. Legacy protocol sends displayed kcal × 1000.
`TimeFormatReq.getWriteInstance(true, 0, 0, 30, 170, 65, 115, 75, 160)` — 24-hour flag + profile fields (sex, age, height, weight, stride, …); `TimeFormatRsp.is24`, `metric`.
`PhoneIdReq.getWriteInstance("123456789123")` (12 digits) / `getReadInstance()` → `PhoneIdRsp.userId`.

---

## 10. Advanced, high-risk operations, OTA, recording

- Capability read: `DeviceSupportReq.getReadInstance()` (cache).
- `AgpsReq.getWriteInstance(true)`; `IntellReq.getWriteInstance(true, 5.toByte())`; `MuslimReq.getWriteInstance(true)` / `MuslimReq(dayOffset)`; `MuslimTargetReq(33)`.
- High risk (require second confirmation): `BleOperateManager.shutdown()`; `RestoreKeyReq(Constants.CMD_RE_BOOT)`; `RestoreKeyReq(Constants.CMD_RE_STORE)`; `BluetoothCloseReq.getWriteInstance()`. Legacy `BluetoothEnableReq.getWriteInstance(enable: Int 0/1)`.
- OTA: select `.bin` → validate path → DFU handler → progress/success/failure; task chain supports `dfu(...)` step.
- One-click measurement: `StartHeartRateReq.getSimpleReq(StartHeartRateReq.TYPE_One_lick_Measurement)` → `heart, hrv, bloodOxygen, stress, temperature`.
- Contacts: `LargeDataHandler.getInstance().syncContactMore(list) { }`. Watch faces/FileHandle: `executeFilePrepare(path)`, `initRegister()`, `cmdFileInit(fileName)`, `onProgress`, `onComplete`, `onActionResult`.
- Recording import: `com.oudmon.ble.base.recording.RecordingPcmImportManager(context, deviceAddress, deviceName, support, listener)`; `RecordingPcmImportListener` → `onRecordingsChanged`, `onImportStarted(recording, RecordingPcmFormat)`, `onPcmData(recording, ByteArray)`, `onImportProgress`, `onImportCompleted`, `onError`. Capability fields: `supportAudio`, `supportWifiImport`, `supportAudioCoding`, `isOpusAudio`. `RecordingPcmFormat`: sample rate, channels, bit depth. Device count changes via `DeviceNotifyRsp.TYPE_RECORD_FILE_COUNT` + `RecordingFileCountNotifyParser.parse(response)` → `manager.loadRecordings()` (defer while busy via `pendingRecordingFileCountRefresh` until `onBusyChanged(false)`). Android 13+ Wi-Fi import needs `NEARBY_WIFI_DEVICES`; Android 10–12 needs fine location; no `RECORD_AUDIO` needed. SDK does **not** return local paths, provide FileProvider, delete host files, or supply a WAV writer — that is host business.

---

## 11. Device-initiated reports (`DeviceNotifyRsp`)

Register: `BleOperateManager.getInstance().addOutDeviceListener(ListenerKey.Heart, myDeviceNotifyListener)`; remove with `removeNotifyListener(ListenerKey.Heart)`.

| Constant | `dataType` | Meaning |
|---|---:|---|
| `TYPE_HEART_RATE` | 1 | Heart-rate change |
| `TYPE_BLOOD_PRESSURE` | 2 | Blood-pressure change |
| `TYPE_BLOOD_OXYGEN` | 3 | Blood-oxygen change |
| `TYPE_STEP` | 4 | Step-detail change |
| `TYPE_BODY_TEMPERATURE` | 5 | Temperature change |
| `TYPE_SPORT_RECORD` | 7 | New sport record |
| `TYPE_BATTERY` | 12 / `0x0c` | Battery / charging state |
| `TYPE_STEP_CALORIE_DISTANCE` | 18 / `0x12` | Real-time steps, calories, distance |
| `TYPE_EMOTION` | 21 / `0x15` | Emotion state change |
| `TYPE_MUSLIM_TASBIH_CLICK` | 37 / `0x25` | Muslim/praise real-time count |
| `TYPE_CUSTOM_BUTTON_FUNCTION` | 45 / `0x2d` | Custom touch event |
| `TYPE_AUTO_HEART_RATE_ALARM` | 58 / `0x3A` | HR high/low alert |
| `TYPE_RECORD_FILE_COUNT` | 209 / `0xD1` | Recording file count changed |

Fields: `dataType` / `unsignedDataType` (signed/unsigned Int), `loadData: ByteArray`, inherited `status`. Ignore payloads whose status != `RESULT_OK`; use `unsignedDataType` for values > `0x7f`.

---

## 12. App-started sport mode (legacy)

`PhoneSportReq.getSportStatus(status, sportType)` with `sportType` from `SportTypeConstants`; listener key `0x78` (layout §4.2a). `AppSportRsp.gpsStatus` = device sport state; `AppSportRsp.timeStamp` = Unix seconds when `gpsStatus == 6`. Status: 1 start, 2 pause, 3 continue, 4 end, 6 timestamp. Sample asks for confirmation if duration < 1 minute but still sends stop on confirm.

---

## 13. Key sample code snippets (quoted)

**Connect + capability + pairing (EN p.6):**
```kotlin
CommandHandle.getInstance().executeReqCmd(SimpleKeyReq(Constants.CMD_BIND_SUCCESS), null)
CommandHandle.getInstance().executeReqCmd(DeviceSupportReq.getReadInstance(),
    ICommandResponse<DeviceSupportFunctionRsp> { rsp ->
        DeviceFunctionSupport.instance.updateFrom(rsp)
        if (rsp.supportBlePair) BleOperateManager.getInstance().bleCreateBond()
    })
```

**Today's steps + score (EN pp.9–10):**
```kotlin
CommandHandle.getInstance().executeReqCmd(SimpleKeyReq(Constants.CMD_GET_STEP_TODAY),
    ICommandResponse<TodaySportDataRsp> { rsp ->
        if (rsp.status == BaseRspCmd.RESULT_OK) {
            val score = ActivityScoreUtils.calculateActivityScore(rsp.sportTotal.totalSteps, age)
        }
    })
```

**Real-time HR (EN p.14):**
```kotlin
CommandHandle.getInstance().executeReqCmd(RealTimeHeartRate(0x01),
    ICommandResponse<RealTimeHeartRateRsp> { rsp ->
        val ok = rsp != null && rsp.status == BaseRspCmd.RESULT_OK
        if (ok && rsp.heart > 0) tvCurrHeart.text = rsp.heart.toString()
        if (ok) handler.postDelayed(continueRealtimeHeartRateTask, 2_000L)
    })
// 0x03 to continue (poll 2 s), 0x02 to stop via executeReqCmdNoCallback
```

**Custom vibration (EN p.34):**
```kotlin
CommandHandle.getInstance().executeReqCmd(
    NotificationEventNotifyReq.getCustomVibrationInstance(
        priority, vibration, loopCount, activeDuration, pauseDuration)) { }
```

**Sport listener parse (EN p.41):**
```kotlin
val data = resultEntity.loadData ?: return
if (data.size < 14) return
val status = readUnsignedBigEndian(data, 1, 1)
val durationSeconds = readUnsignedBigEndian(data, 2, 2)
val heartRate = readUnsignedBigEndian(data, 4, 1)
val steps = readUnsignedBigEndian(data, 5, 3)
val distanceMeters = readUnsignedBigEndian(data, 8, 3)
val calorie = readUnsignedBigEndian(data, 11, 3)
```

No other protocol-level snippets exist; the rest are SDK API calls listed in earlier sections.

---

## 14. Sport type constants (all 176, EN pp.42–48)

| SDK constant (`SportTypeConstants.*`) | Value | English name |
|---|---:|---|
| `SPORT_TYPE_WALK` | 4 | Walk |
| `SPORT_TYPE_ROPE_SKIPPING` | 5 | Rope skipping |
| `SPORT_TYPE_SWIMMING` | 6 | Swimming |
| `SPORT_TYPE_RUN` | 7 | Run |
| `SPORT_TYPE_HIKING` | 8 | Hiking |
| `SPORT_TYPE_CYCLING` | 9 | Cycling |
| `SPORT_TYPE_OTHER_SPORTS` | 10 | Other sports |
| `SPORT_TYPE_SWING` | 11 | Swing |
| `SPORT_TYPE_MOUNTAIN_CLIMBING` | 20 | Mountain climbing |
| `SPORT_TYPE_BADMINTON` | 21 | Badminton |
| `SPORT_TYPE_YOGA` | 22 | Yoga |
| `SPORT_TYPE_AEROBICS` | 23 | Aerobics |
| `SPORT_TYPE_SPINNING_BIKE` | 24 | Spinning bike |
| `SPORT_TYPE_KAYAKING` | 25 | Kayaking |
| `SPORT_TYPE_ELLIPTICAL_MACHINE` | 26 | Elliptical machine |
| `SPORT_TYPE_ROWING_MACHINE` | 27 | Rowing machine |
| `SPORT_TYPE_PINGPONG` | 28 | PingPong |
| `SPORT_TYPE_TENNIS` | 29 | Tennis |
| `SPORT_TYPE_GOLF` | 30 | Golf |
| `SPORT_TYPE_BASKETBALL` | 31 | Basketball |
| `SPORT_TYPE_SOCCER` | 32 | Football |
| `SPORT_TYPE_VOLLEYBALL` | 33 | Volleyball |
| `SPORT_TYPE_ROCK_CLIMBING` | 34 | Rock climbing |
| `SPORT_TYPE_DANCE` | 35 | Dance |
| `SPORT_TYPE_ROLLER_SKATING` | 36 | Roller skating |
| `SPORT_TYPE_TREADMILL` | 40 | Treadmill |
| `SPORT_TYPE_INDOOR_WALKING` | 41 | Indoor walking |
| `SPORT_TYPE_TRAIL_RUNNING` | 42 | Trail running |
| `SPORT_TYPE_WALKING` | 43 | Walking |
| `SPORT_TYPE_PLAYGROUND_RUNNING` | 44 | Playground running |
| `SPORT_TYPE_RUNNING_FOR_FAT_LOSS` | 45 | Running for fat loss |
| `SPORT_TYPE_OUTDOOR_CYCLING` | 50 | Outdoor cycling |
| `SPORT_TYPE_INDOOR_CYCLING` | 51 | Indoor cycling |
| `SPORT_TYPE_MOUNTAIN_BIKING` | 52 | Mountain biking |
| `SPORT_TYPE_BMX` | 53 | BMX |
| `SPORT_TYPE_SWIMMING_IN_THE_POOL` | 55 | Swimming in the pool |
| `SPORT_TYPE_OUTDOOR_SWIMMING` | 56 | Outdoor swimming |
| `SPORT_TYPE_FIN_SWIMMING` | 57 | Fin swimming |
| `SPORT_TYPE_SYNCHRONIZED_SWIMMING` | 58 | Synchronized swimming |
| `SPORT_TYPE_OUTDOOR_HIKING` | 60 | Outdoor hiking |
| `SPORT_TYPE_ORIENTEERING` | 61 | Orienteering |
| `SPORT_TYPE_FISHING` | 62 | Fishing |
| `SPORT_TYPE_HUNTING` | 63 | Hunting |
| `SPORT_TYPE_SKATEBOARD` | 64 | Skateboard |
| `SPORT_TYPE_PARKOUR` | 65 | Parkour |
| `SPORT_TYPE_ATV` | 66 | ATV |
| `SPORT_TYPE_MOTOCROSS` | 67 | Motocross |
| `SPORT_TYPE_RACING` | 68 | Racing |
| `SPORT_TYPE_HAND_CRANK` | 69 | Hand crank |
| `SPORT_TYPE_MARATHON` | 70 | Marathon |
| `SPORT_TYPE_HURDLE_RACE` | 71 | Hurdle Race |
| `SPORT_TYPE_STAIR_CLIMBER` | 80 | Stair Climber |
| `SPORT_TYPE_STEPPER` | 81 | Stepper |
| `SPORT_TYPE_MIXED_AEROBIC` | 82 | Mixed Aerobic |
| `SPORT_TYPE_KICKBOXING` | 83 | Kickboxing |
| `SPORT_TYPE_CORE_TRAINING` | 84 | Core training |
| `SPORT_TYPE_CROSS_TRAINING` | 85 | Cross-training |
| `SPORT_TYPE_INDOOR_FITNESS` | 86 | Indoor fitness |
| `SPORT_TYPE_GROUP_GYMNASTICS` | 87 | Group Gymnastics |
| `SPORT_TYPE_STRENGTH_TRAINING` | 88 | Strength training |
| `SPORT_TYPE_INTERVAL_TRAINING` | 89 | Interval training |
| `SPORT_TYPE_FREE_TRAINING` | 90 | Free training |
| `SPORT_TYPE_FLEXIBILITY_TRAINING` | 91 | Flexibility training |
| `SPORT_TYPE_GYMNASTICS` | 92 | Gymnastics |
| `SPORT_TYPE_STRETCH` | 93 | Stretch |
| `SPORT_TYPE_PILATES` | 94 | Pilates |
| `SPORT_TYPE_HORIZONTAL_BAR` | 95 | Horizontal bar |
| `SPORT_TYPE_DOUBLE_BARS` | 96 | Double bars |
| `SPORT_TYPE_BATTLE_ROPE` | 97 | Battle Rope |
| `SPORT_TYPE_FITNESS_EXERCISE` | 98 | Fitness exercise |
| `SPORT_TYPE_BALANCE_TRAINING` | 99 | Balance training |
| `SPORT_TYPE_STEP_TRAINING` | 100 | Step training |
| `SPORT_TYPE_SQUARE_DANCE` | 110 | Square dance |
| `SPORT_TYPE_BALLROOM_DANCE` | 111 | Ballroom Dance |
| `SPORT_TYPE_BELLY_DANCE` | 112 | Belly dance |
| `SPORT_TYPE_BALLET` | 113 | Ballet |
| `SPORT_TYPE_HIP_HOP` | 114 | Hip-hop |
| `SPORT_TYPE_ZUMBA` | 115 | Zumba |
| `SPORT_TYPE_LATIN_DANCE` | 116 | Latin Dance |
| `SPORT_TYPE_JAZZ_DANCE` | 117 | Jazz Dance |
| `SPORT_TYPE_HIP_HOP_DANCE` | 118 | Hip-hop dance |
| `SPORT_TYPE_POLE_DANCE` | 119 | pole dance |
| `SPORT_TYPE_BREAK_DANCE` | 120 | Break dance |
| `SPORT_TYPE_FOLK_DANCE` | 121 | Folk Dance |
| `SPORT_TYPE_MUSIC_DANCE` | 122 | Music Dance |
| `SPORT_TYPE_MODERN_DANCE` | 123 | Modern Dance |
| `SPORT_TYPE_DISCO` | 124 | Disco |
| `SPORT_TYPE_TAP_DANCE` | 125 | Tap dance |
| `SPORT_TYPE_OTHER_DANCES` | 126 | Other dances |
| `SPORT_TYPE_BOXING` | 130 | Boxing |
| `SPORT_TYPE_WRESTLING` | 131 | Wrestling |
| `SPORT_TYPE_MARTIAL_ARTS` | 132 | Martial Arts |
| `SPORT_TYPE_TAI_CHI` | 133 | Tai Chi |
| `SPORT_TYPE_MUAY_THAI` | 134 | Muay Thai |
| `SPORT_TYPE_JUDO` | 135 | Judo |
| `SPORT_TYPE_TAEKWONDO` | 136 | Taekwondo |
| `SPORT_TYPE_KARATE` | 137 | Karate |
| `SPORT_TYPE_FREE_FIGHT` | 138 | Free fight |
| `SPORT_TYPE_SWORDSMANSHIP` | 139 | Swordsmanship |
| `SPORT_TYPE_JIU_JITSU` | 140 | jiu-jitsu |
| `SPORT_TYPE_FENCING_141` | 141 | Kendo |
| `SPORT_TYPE_FENCING_142` | 142 | Kendo |
| `SPORT_TYPE_BEACH_FOOTBALL` | 150 | Beach football |
| `SPORT_TYPE_BEACH_VOLLEYBALL` | 151 | Beach Volleyball |
| `SPORT_TYPE_BASEBALL` | 152 | Baseball |
| `SPORT_TYPE_SOFTBALL` | 153 | Softball |
| `SPORT_TYPE_RUGBY` | 154 | Football |
| `SPORT_TYPE_HOCKEY` | 155 | Hockey |
| `SPORT_TYPE_SQUASH` | 156 | Squash |
| `SPORT_TYPE_GATEBALL` | 157 | Gateball |
| `SPORT_TYPE_CRICKET` | 158 | Cricket |
| `SPORT_TYPE_HANDBALL` | 159 | Handball |
| `SPORT_TYPE_BOWLING` | 160 | Bowling |
| `SPORT_TYPE_POLO` | 161 | Polo |
| `SPORT_TYPE_RACQUETBALL` | 162 | Squash |
| `SPORT_TYPE_BILLIARDS` | 163 | Billiards |
| `SPORT_TYPE_TAKRAW_BALL` | 164 | Takraw ball |
| `SPORT_TYPE_DODGEBALL` | 165 | Dodgeball |
| `SPORT_TYPE_WATER_POLO` | 166 | Water polo |
| `SPORT_TYPE_PUCK` | 167 | Puck |
| `SPORT_TYPE_SHUTTLECOCK` | 168 | Shuttlecock |
| `SPORT_TYPE_INDOOR_FOOTBALL` | 169 | Indoor football |
| `SPORT_TYPE_SANDBAG` | 170 | Sandbag |
| `SPORT_TYPE_BOCCE` | 171 | Bocce |
| `SPORT_TYPE_PALACE_BALL` | 172 | Palace Ball |
| `SPORT_TYPE_FLOOR_BALL` | 173 | floor ball |
| `SPORT_TYPE_AUSTRALIAN_RULES_FOOTBALL` | 174 | Australian Rules Football |
| `SPORT_TYPE_PICKBALL` | 175 | Pickball |
| `SPORT_TYPE_OUTDOOR_BOATING` | 180 | Outdoor boating |
| `SPORT_TYPE_SAILING` | 181 | Sailing |
| `SPORT_TYPE_DRAGON_BOAT` | 182 | Dragon Boat |
| `SPORT_TYPE_SURFING` | 183 | surfing |
| `SPORT_TYPE_KITESURFING` | 184 | Kitesurfing |
| `SPORT_TYPE_PADDLE` | 185 | Paddle |
| `SPORT_TYPE_PADDLEBOARD` | 186 | Paddleboard |
| `SPORT_TYPE_INDOOR_SURFING` | 187 | Indoor surfing |
| `SPORT_TYPE_RAFTING` | 188 | rafting |
| `SPORT_TYPE_SNORKELING` | 189 | Snorkeling |
| `SPORT_TYPE_SKIING` | 190 | Snowboard |
| `SPORT_TYPE_SNOWBOARDING` | 191 | Snowboard |
| `SPORT_TYPE_ALPINE_SKIING` | 192 | Alpine skiing |
| `SPORT_TYPE_CROSS_COUNTRY_SKIING` | 193 | Cross-country skiing |
| `SPORT_TYPE_SKI_ORIENTEERING` | 194 | Orienteering |
| `SPORT_TYPE_BATHATHLON` | 195 | Bathathlon |
| `SPORT_TYPE_OUTDOOR_SKATING` | 196 | Outdoor Skating |
| `SPORT_TYPE_INDOOR_SKATING` | 197 | Indoor skating |
| `SPORT_TYPE_CURLING` | 198 | Curling |
| `SPORT_TYPE_BOBSLEIGH` | 199 | Snowmobile |
| `SPORT_TYPE_SLEIGH` | 200 | Sleigh |
| `SPORT_TYPE_SNOWMOBILE` | 201 | Snowmobile |
| `SPORT_TYPE_SNOWSHOEING` | 202 | Snowshoeing |
| `SPORT_TYPE_HULA_HOOP` | 210 | Hula hoop |
| `SPORT_TYPE_FRISBEE` | 211 | frisbee |
| `SPORT_TYPE_DARTS` | 212 | Darts |
| `SPORT_TYPE_KITE_FLYING` | 213 | Kite flying |
| `SPORT_TYPE_TUG_OF_WAR` | 214 | tug of war |
| `SPORT_TYPE_ESPORTS` | 215 | Esports |
| `SPORT_TYPE_WANDERER` | 216 | Wanderer |
| `SPORT_TYPE_SWING_SET` | 217 | Swing |
| `SPORT_TYPE_SHUFFLEBOARD` | 218 | Shuffleboard |
| `SPORT_TYPE_TABLE_FOOTBALL` | 219 | Football |
| `SPORT_TYPE_SOMATOSENSORY_GAME` | 220 | Somatosensory game |
| `SPORT_TYPE_BUNGEE_JUMPING` | 221 | Bungee Jumping |
| `SPORT_TYPE_PARACHUTING` | 222 | Parachuting |
| `SPORT_TYPE_ANUSARA` | 223 | Anusara |
| `SPORT_TYPE_YIN_YOGA` | 224 | Yin Yoga |
| `SPORT_TYPE_PREGNANCY_YOGA` | 225 | Pregnancy Yoga |
| `SPORT_TYPE_CHESS` | 230 | Chess |
| `SPORT_TYPE_GO` | 231 | Go |
| `SPORT_TYPE_CHECKERS` | 232 | Checkers |
| `SPORT_TYPE_BOARD_GAMES` | 233 | Board Games |
| `SPORT_TYPE_BRIDGE` | 234 | Bridge |
| `SPORT_TYPE_TRIATHLON` | 235 | Triathlon |
| `SPORT_TYPE_ARCHERY` | 236 | Archery |
| `SPORT_TYPE_COMPOUND_EXERCISE` | 237 | Compound exercise |
| `SPORT_TYPE_DRIVING` | 238 | Driving Field |

---

## 15. Ambiguities, gaps & recommended next steps

### Explicitly missing from both PDFs

| ID | Gap | Consequence |
|---|---|---|
| AMB-01 | All `Constants.CMD_*` byte values unknown | Cannot build a command without the AAR or a traffic capture |
| AMB-02 | Message push types `0x04`, `0x0c` absent; TIM switch has no documented push type | Unknown app mapping |
| AMB-03 | No pairing PIN/passkey/key-exchange/auth description | Pairing is Android system bond only, per docs |
| AMB-04 | ANCS `stateMask`/`ancsMask` Short bit positions not published | Cannot build raw masks; use named setters |
| AMB-05 | Push message charset/encoding and fragmentation algorithm not documented | Cannot reproduce `PushMsgUintReq` payload byte-for-byte |
| AMB-06 | **ECG and alarm commands/formats entirely absent** (only capability flags `supportEcg`, `supportAlarm`) | Cannot implement ECG or alarm features from these PDFs |
| AMB-07 | No GATT service/characteristic UUIDs; no frame layout; no CRC/checksum | No from-scratch BLE implementation possible |
| AMB-08 | Firmware/hardware version string encoding unknown | Cannot parse raw characteristic bytes |
| AMB-09 | `FindDeviceReq` duration/intensity, `ringCalibration` protocol details unknown | Haptics patterns not reproducible |
| AMB-10 | `SimpleKeyReq` is typed `Byte` but no endianness/frame context given | Values must be recovered externally |
| AMB-11 | Docs repeatedly warn GATT/notify may not be ready after `onServiceDiscovered()`; prescribed remedy is delay/queue + retry, not a fixed wait value | No deterministic timing constant published |

### Conflicting / suspicious wording to verify against real firmware

- `DeviceSupportFunctionRsp.supportMoslin` vs `supportMuslin` (EN p.36 code comment) — spelling inconsistency.
- `appType`: doc says "`type = 9` opens, `0` closes" but elsewhere uses `appType` for the same values; the two namings are used interchangeably (EN pp.27–29).
- `SportTypeConstants.SPORT_TYPE_SOCCER` = 32 labelled "Football", `SPORT_TYPE_INDOOR_FOOTBALL` = 169 also "Football"; `SPORT_TYPE_TABLE_FOOTBALL` = 219 "Football"; `SPORT_TYPE_FENCING_141/142` both "Kendo" (EN p.44) — likely translation quirks, values are what matter.
- `SleepNewProtoResp.DetailBean.t` uses 3 = awake while `LongSitResp.DetailBean.t` uses 1 = sedentary-triggered — different enums, do not conflate.
- `BpDataRsp.bpDataEntity.mouth` is the vendor's spelling of month.
- CN version omits several English pages and abbreviates tables; where they differ, **EN is the superset**.

### Recommended next step for a native implementation

1. Obtain/decompile `qring_sdk_1.0.0.xx.aar` (look for `Constants.CMD_*`, `Constants.CHAR_*`, `com.oudmon.ble.base` command classes) to recover opcode bytes, UUIDs and any CRC routine.
2. Capture GATT traffic (nRF Sniffer / Android HCI snoop) during: connect → bind success → `SetTimeReq` → `DeviceSupportReq` → `SimpleKeyReq(CMD_GET_STEP_TODAY)` → `FindDeviceReq` → custom vibration. Map request bytes to the SDK calls documented here.
3. Re-verify every `dataType` in §11 and the `0x78` sport layout against captured notifications.
4. Continue to treat this document as the authoritative **semantic** spec (data meanings, state machines, ranges, retention windows); treat decompiled/captured values as the authoritative **wire** spec.

---

## 16. Integration recommendations (vendor's own closing list, EN p.51 / CN p.46)

> "After onServiceDiscovered() , request SetTimeReq and DeviceSupportReq.getReadInstance() first. After SetTimeRsp / DeviceSupportFunctionRsp is returned and support capabilities are cached, then sync or query health data."
> "Before executing each feature entry, check that system Bluetooth is enabled and the device is connected. If Bluetooth is off, prompt the user to turn it on instead of sending commands."
> "Keep second confirmation for restore-factory, close-Bluetooth, shutdown, and reboot operations."
> "Separate 'notification switch settings' from 'real notification forwarding'. ANCS controls switches; MessPushUtil.pushMsg sends the actual message content."
> "For large-data sync, file transfer, DFU, and task chains, implement timeout, failure, and cleanup logic."

---

*End of extracted specification. No application source files were modified.*
