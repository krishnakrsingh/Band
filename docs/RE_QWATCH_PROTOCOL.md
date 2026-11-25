# QWatch Pro (com.qcwireless.qcwatch) — BLE Protocol & Vendor SDK Reverse-Engineering Spec

**Status:** implementation-ready findings with explicit confidence levels. UI/visual design was **not** used as a reference; this document covers protocol, commands, and features only.

**Artifact:** `C:\Users\krish\AppData\Local\Temp\qwatchpro.apk`
**SHA-256:** `7af7ab53ffae0435b368ee0de23ff0f7be138f54718b643a9a68480ede2ef94e`
**Size:** 98,334,217 bytes
**Analysis date:** 2026-11-23

---

## 0. Methodology and confidence scale

Four independent techniques were used and cross-checked:

| Technique | What it contributed |
|---|---|
| REA 6.10.1 / JADX headless 0.7.1 (`inspect-android-package`, `inspect-android-class`, `inspect-android-method`, `search-android-classes`) | Decompiled Java / smali for exact UUIDs, framing, CRC, vendor constants |
| Custom Python DEX parser (`dexparse.py`, `strrefs.py`, `statics.py`, `staticvals.py`, `disasm.py`) | Class/method inventory, string→class mapping, static field values, independent verification |
| DEX string scanning (MUTF-8 aware) + regex UUID/keyword extraction | All UUIDs, hex command IDs, debug log tags, feature strings |
| `aapt dump badging` / `xmltree` / `resources` | Manifest declarations, permissions, services, activities |

**Confidence levels**
- **HIGH** — decompiled method body or manifest declaration directly observed; value quoted verbatim.
- **MEDIUM** — string constants + call-site/class correlation; strong but not a decompiled assignment.
- **LOW** — inferred from naming or third-party convention; needs device-side validation.
- **NOT FOUND** — explicitly searched for and absent.

**Obfuscation naming note.** The app is R8/ProGuard-obfuscated. DEX descriptors use `L<pkg>/<Class>;`; JADX drops the leading `L` and replaces `/` with `.`:
`LO6/b;` → `O6.b`, `LJ6/a;` → `J6.a`, `Lyb/M;` → `Lyb.M`. This mapping was verified against REA `search-android-classes` (`O6.a … O6.n` all resolve; `LO6` does not). Both forms are given below.

---

## 1. Artifact identity and architecture

### 1.1 Identity (HIGH)

REA `inspect-android-package` → `get_app_info` (verbatim):

```json
{"package":"com.qcwireless.qcwatch","version_name":"1.0.3.61","version_code":"237",
 "min_sdk":"26","target_sdk":"36", ...}
```

- `aapt dump badging`: `package: name='com.qcwireless.qcwatch' versionCode='237' versionName='1.0.3.61' platformBuildVersionName='16' platformBuildVersionCode='36' compileSdkVersion='36'`
- DEX: `classes.dex` 12,169,084 B and `classes2.dex` 6,829,208 B; JADX reports **9,146 classes**, 2,251 resources.
- Native libraries: 66 `.so` files across `arm64-v8a`, `armeabi-v7a`, `x86`, `x86_64`.

### 1.2 Layered architecture (HIGH)

1. **App layer** — obfuscated single/double-letter packages: `J6` (BLE manager + GATT callbacks + response dispatcher), `O6` (packet builder, parsers, OTA), `S0`, `Lyb`, `LEa`, `e8`, `K9`, `N9`, `a7`, `qf`, `C3`, `Z6`, `V6`.
2. **Internal BLE abstraction** — broadcast-action based. Decompiled `J6.a.onCharacteristicChanged` and `J6.j.onReceive` reference actions:
   - `com.qc.pro.sdk.ble.gatt_connected`
   - `com.qc.pro.sdk.ble.gatt_disconnected`
   - `com.qc.pro.sdk.ble.service_discovered`
   - `com.qc.pro.sdk.ble.characteristic_read`
   - `com.qc.pro.characteristic_changed_qc`
   - `com.qc.pro.characteristic_write_qc`
   - `com.qc.pro.sdk.ble.BLE_NO_CALLBACK`
   - `com.qc.pro.sdk.ble.BLE_STATUS`, `com.qc.pro.sdk.ble.start_connect`
   No literal `com/qc/pro/sdk/ble` classes exist in the DEX (NOT FOUND) — this is an in-app broadcast namespace, not a shipped library.
3. **Vendor SDK (intact, not obfuscated)** — `com.realsil.sdk.*`:
   - `com.realsil.sdk.bbpro.core.protocol` (CommandContract, EventContract, Contract)
   - `com.realsil.sdk.bbpro.core.transportlayer` (TransportLayer, Command, AckPacket, TransportLayerPacket, DefaultDataParser, GattTransportLayer, SppTransportLayer)
   - `com.realsil.sdk.bbpro.core.gatt.GattTransportConnParams`
   - `com.realsil.sdk.bbpro.core.peripheral` / `core.spp` / `vendor`
   - `com.realsil.sdk.core.bluetooth.scanner`, `com.realsil.sdk.audioconnect.localplayback`
   - `com.realsil.sdk.bbpro.model.MotoInfo` (haptics/motor telemetry)
   - JNI: `libDspConfig.so`, vendor GATT/SPP via RealSil core.
   This is the **Realtek RealSil "BeePro / Bumblebee" SDK**, consistent with `RTK_VENDOR_SPP_UUID` and `connectRtkSPP`.
4. **Third-party SDKs observed** — Baidu Location (`com.baidu.location`, `liblocSDK8b.so`), Amap indoor positioning (`libindoor.so`), Microsoft Cognitive Services Speech, Google Play Services (Fitness/Maps/Auth/Location), Firebase Cloud Messaging, AndroidX Work. An additional obfuscated `com.smartapp.b.*` package is present.

**Vendor package names to look for in a reimplementation:** `com.realsil.sdk.bbpro`, `com.realsil.sdk.core`, `com.qc.pro.sdk.ble` (broadcast namespace only), `qring` (NOT FOUND as a package — only `0newiqr3mini0` and related obfuscated strings).

---

## 2. BLE transport and GATT UUIDs

### 2.1 App-level UUID constants — `O6.b` (`LO6/b;`) HIGH

REA `inspect-android-method O6.b <clinit>` returned smali (fell back from Java) with exact assignments:

| JADX field (raw) | UUID | Interpretation |
|---|---|---|
| `f5802a` (`a`) | `6e40fff0-b5a3-f393-e0a9-e50e24dcca9e` | Proprietary Nordic-UART-style **service** UUID (custom 0xFFF0 variant) |
| `f5803b` (`b`) | `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | NUS **TX / notify** characteristic |
| `f5804c` (`c`) | `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | NUS **RX / write** characteristic |
| `f5805d` (`d`) | `00002902-0000-1000-8000-00805F9B34FB` | Client Characteristic Configuration Descriptor |
| `f5806e` (`e`) | `0000180A-0000-1000-8000-00805F9B34FB` | Device Information Service |
| `f5807f` (`f`) | `00002A26-0000-1000-8000-00805F9B34FB` | Firmware Revision String |
| `f5808g` (`g`) | `00002A27-0000-1000-8000-00805F9B34FB` | Hardware Revision String |
| (`h` in JADX summary) | `de5bf728-d711-4e47-af26-65e3012a5dc7` | Proprietary service/characteristic (assigned to `O6.b.h`) |
| (`i` in JADX summary) | `de5bf72a-d711-4e47-af26-65e3012a5dc7` | Proprietary characteristic (assigned to `O6.b.i`) |
| not stored in `O6.b` | `00002A28-0000-1000-8000-00805F9B34FB` | Software Revision String (loaded in `<clinit>`, not stored in a field per smali) |
| not stored in `O6.b` but stored in `O6.n.h` | `de5bf729-d711-4e47-af26-65e3012a5dc7` | Proprietary notify characteristic |

Independent DEX disassembly of `LO6/b;.<clinit>` reproduced the same 11 `const-string`/`sput` pairs (smali `sput-object v0, LO6/b;->a:Ljava/util/UUID;` …), plus `const/16 v0, 0x10` → field `j` and `0x80` → field `k` (likely 16-byte UUID length / MTU-related limits; **LOW** confidence on meaning).

`O6.n.<clinit>` (`LO6/n;`) decompiled smali:
```
sput-object v0, LO6/n;->g:Ljava/util/UUID;   // de5bf728-d711-4e47-af26-65e3012a5dc7
sput-object v0, LO6/n;->h:Ljava/util/UUID;   // de5bf729-d711-4e47-af26-65e3012a5dc7
const-string v0, "de5bf72a-d711-4e47-af26-65e3012a5dc7"   // not stored
```
This is the parser-side UUID set for the proprietary service.

### 2.2 Alternate / legacy service UUID — `S0.b` (`LS0/b;`) MEDIUM

`S0.b.d(b7.e)` is the only reference to:
```
0000fee7-0000-1000-8000-00805f9b34fb
```
(DEX string→class mapping: `'0000fee7-...'` → `LS0/b; -> d`, independently confirmed by both Python `strrefs.py` and REA class inventory.) This is likely a legacy/alternate watch service used during scanning or a different device generation. Also present in the DEX string pool: `0000fff6-0000-1000-8000-00805f9b34fb`, mapped to `com.realsil.sdk.core.bluetooth.scanner.ExtendedBluetoothDevice.<clinit>` (MEDIUM — likely a scan filter, not a watch service).

### 2.3 Vendor GATT / SPP UUIDs — RealSil SDK (HIGH)

From DEX static-value extraction (verified by REA class summaries where available):

| Class / field | Value |
|---|---|
| `com.realsil.sdk.bbpro.core.gatt.GattTransportConnParams.f` | `000002FD-3C17-D293-8E48-14FE2E4DA212` |
| `GattTransportConnParams.g` | `64771` = `0xFD03` (characteristic ID) |
| `GattTransportConnParams.h` | `64772` = `0xFD04` (characteristic ID) |
| `com.realsil.sdk.bbpro.core.spp.SppTransportConnParams.RTK_VENDOR_SPP_UUID` | `6A24EEAB-4B65-4693-986B-3C26C352264F` |
| `SppTransportConnParams.VENDOR_SPP_UUID` | `6A24EEAB-4B65-4693-986B-3C26C352264F` |
| `SppTransportConnParams.WELL_KNOWN_SPP_UUID` | `00001101-0000-1000-8000-00805F9B34FB` |
| `com.realsil.sdk.core.bluetooth.connection.legacy.SppConnParameters.VENDOR_SPP_UUID` | `6A24EEAB-4B65-4693-986B-3C26C352264F` |
| `com.realsil.sdk.bbpro.core.peripheral.ConnectionParameters.VENDOR_SPP_UUID` | `6A24EEAB-4B65-4693-986B-3C26C352264F` |
| `LL6/e;` (obfuscated app constant) | `6A24EEAB-4B65-4693-986B-3C26C352264F` |

Other 16-bit UUIDs found in the string pool (MEDIUM — Android/BT stack or scan filters, not watch services): `0000000f-...` (battery service 0x180F written incorrectly), `00001101`, `00001105`, `00001108`, `0000110A`–`0000110F`, `00001112`, `00001115`, `00001116`, `0000111E`, `0000111F`, `00001124`, `0000112E`, `0000112F`, `00001132`, `00001133`, `00001134`, `00001812`, `FE010000-1234-5678-ABCD-00805F9B34FB`, `FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF`, `258EAFA5-E914-47DA-95CA-C5AB0DC85B11` (WebRTC DTLS).

### 2.4 Connection flow (HIGH for fragments)

- `J6.c` (`BleBaseControl`) logs `---------------【开始GATT连接】--------------`, `--扫连` (scan-connect), `--直连` (direct connect), `initTheCharacteristic: can't find service uuid=`, `正在连接手表，等系统回调`, `bluetooth unavailable`.
- `J6.f` (`BleOperateManager`) logs `SPP device is empty`, `SPP 连接失败`, `---------connectRtkSPP`, `createBond`, `是否配对成功：`, `配对失败：`.
- After GATT connect, a device-info response (`cmd = 0x2E`, §4) yields the MAC and name, then `O6.m.a` calls `J6.f.f4082u.f(bluetoothDevice)` to establish **RTK SPP** (`connectRtkSPP`) — verbatim decompiled evidence in §4.
- Packet writes use `a7.f` request objects with UUID fields, `writeCharacteristic`, and an MTU/chunking loop (§3.3).

**Device name / manufacturer ID:** no hardcoded device-name prefix or manufacturer company ID was found (NOT FOUND). The device name is read from the 0x2E response payload (§4).

---

## 3. Packet framing, CRC, and callbacks

### 3.1 Outbound packet builder (HIGH — decompiled Java)

Both `O6.d.a(int, byte[])` (`LO6/d;`) and `O6.n.a(int, byte[])` (`LO6/n;`) contain byte-identical code:

```java
public static byte[] a(int i2, byte[] bArr) {
    byte[] bArr2 = new byte[(bArr == null ? 0 : bArr.length) + 6];
    bArr2[0] = -68;                       // 0xBC  — start-of-frame
    bArr2[1] = (byte) i2;                 // command ID
    if (bArr == null || bArr.length <= 0) {
        bArr2[4] = -1;                    // 0xFF
        bArr2[5] = -1;                    // 0xFF
        return bArr2;
    }
    System.arraycopy(qf.b.F((short) bArr.length), 0, bArr2, 2, 2);          // length, uint16 LE
    System.arraycopy(qf.b.F((short) C3.c.c(bArr)), 0, bArr2, 4, 2);         // CRC16, uint16 LE
    System.arraycopy(bArr, 0, bArr2, 6, bArr.length);                       // payload
    return bArr2;
}
```

**Wire format (6-byte header):**

```
offset  size  meaning
0       1     0xBC  (start byte)
1       1     command / response ID
2       2     payload length, little-endian uint16
4       2     CRC16 of payload only, little-endian uint16
6       N     payload
```
For an empty payload the builder returns `BC <cmd> 00 00 FF FF` (length stays 0, CRC bytes forced to 0xFF). Implication for a reimplementation: **do not** validate the CRC field on zero-length responses.

### 3.2 CRC16 algorithm (HIGH — decompiled Java)

`C3.c.c(byte[])` (`LC3/c;`), verbatim:

```java
public static int c(byte[] bArr) {
    if (bArr.length == 0) {
        return LocalPlaybackTransferEngine.MAX_SEQUENCE_NUMBER;   // 65535
    }
    int i2 = 65535;                                              // init 0xFFFF
    for (byte b10 : bArr) {
        i2 ^= b10 & 255;
        for (int i3 = 0; i3 < 8; i3++) {
            i2 = (i2 & 1) != 0 ? (i2 >> 1) ^ 40961 : i2 >> 1;     // 0x8408 reflected poly
        }
    }
    return i2 & LocalPlaybackTransferEngine.MAX_SEQUENCE_NUMBER;  // & 0xFFFF, no final XOR
}
```
Parameters: **init `0xFFFF`, reflected polynomial `0x8408` (0x1021 reversed), refin/refout true, xorout `0x0000`, empty input → `0xFFFF`.** `MAX_SEQUENCE_NUMBER` was independently extracted from `LocalPlaybackTransferEngine` static values as `65535`.

### 3.3 Receive path and validation (HIGH for flow, MEDIUM for detail)

- `J6.a.onCharacteristicChanged` (decompiled): gets `characteristic.getValue()`, logs `qf.b.l(...)` (hex) as `device->app：`, broadcasts `com.qc.pro.characteristic_changed_qc` with extras `ADDRESS`, `CHARACTER_UUID`, `VALUE`, then calls `fVar.f4090i.j(value)` — the packet analyzer (`O6.n` / `J6.h`).
- `J6.j.onReceive` (decompiled, smali fallback) validates incoming frames. Verbatim smali sequence:
  ```
  invoke-static {v2}, LV6/a;->g([B)Z      // frame sanity / length check
  move-result v0
  if-eqz v0, :cond_270
  invoke-static {v2}, LV6/a;->c([B)I      // extract command/type from frame
  ```
  and rejection branches:
  ```
  const-string v2, "event=response_rejected reason=crc_mismatch"
  const-string v2, "event=response_rejected reason=packet_length_mismatch"
  ```
  Corroborating strings in `J6.j`: `event=response_parse_start response=`, `event=response_parse_complete needNext=`, `event=response_parse_failed error=`, `event=response_lookup key=0x3c dispatchKey=`, `hasCallback=`, `callbackId=`, `mapHit=`, `event=response_dispatch callbackId=`, `event=response_not_dispatched reason=callback_or_response_missing`.
- Callback registry: `J6.k.a` is an `android.util.SparseArray`; responses are dispatched through interface `O6.e.a(X6.c)` and the entry deleted after delivery. Request side uses callback key `0x3C` (`event=command_request key=0x3c`, `event=command_submit key=0x3c`).
- OTA send path (`O6.d.e`) splits each framed packet into `f5816c`-sized chunks (MTU-derived), wraps each in `a7.f` request with `f9063d` = chunk and sends via `J6.f.f4082u`.

**Response-frame sanity check (HIGH — decompiled `V6.a.g` / `V6.a.c`).** The inbound path in `J6.j` calls `V6.a.g(byte[])` before parsing:

```java
public static boolean g(byte[] bArr) {
    return bArr != null && bArr.length >= 3
        && (bArr[0] & Mmi.BBPro.AU_MMI_RWS_ENGAGED_COUNT) == 59   // mask = 0x7F (127)
        && (bArr[2] & 255) == 3;
}
```
`AU_MMI_RWS_ENGAGED_COUNT` was extracted from DEX static values as **127 (`0x7F`)**, so a valid response has `(byte0 & 0x7F) == 0x3B` (i.e. byte0 is `0x3B` or `0xBB`) and `byte2 == 0x03`. Note this differs from the outbound start byte `0xBC` — the response side uses a distinct sync/flag convention.

`V6.a.c(byte[])` derives the callback-map key:
```java
int i3 = bArr[0] & (~O6.b.f5811k);      // f5811k = 0x80 -> clear bit 7
if (!g(bArr)) return i3;
byte b10 = bArr[1];
if (b10 == 2 && bArr.length >= 4) i2 = (bArr[3] & 255) << 24;
return ((b10 & 255) << 8) | 196667 | i2;   // 196667 = 0x0003003B
```
`Z6.a.d(byte[])` (decompiled) confirms little-endian integer decoding for 1/2/3/4-byte fields (e.g. 2 bytes → `b[0] | (b[1] << 8)`), which is what `O6.k.a` uses for the 0x91 length check.

### 3.4 Vendor transport framing (HIGH for constants, MEDIUM for layout)

RealSil BeePro transport (independent of the 0xBC watch framing):

| Class / field | Value |
|---|---|
| `com.realsil.sdk.bbpro.core.transportlayer.TransportLayerPacket.SYNC_WORD` | `-86` = **`0xAA`** |
| `TransportLayerPacket.HEADER_LENGTH` | `4` |
| `com.realsil.sdk.bbpro.core.protocol.CommandContract.HEADER_LENGTH` | `4` |

Command opcodes from `CommandContract` (static values, HIGH):

| Name | Value (hex) |
|---|---|
| `CMD_ACK` | 0 (`0x00`) |
| `CMD_MMI` | 4 (`0x04`) |
| `CMD_TONE_GEN` | 8 (`0x08`) |
| `CMD_INFO_REQ` | 12 (`0x0C`) |
| `CMD_SET_CONFIGURATION` | 18 (`0x12`) |
| `CMD_GET_LANGUAGE` | 21 (`0x15`) |
| `CMD_SET_LANGUAGE` | 22 (`0x16`) |
| `CMD_GET_CFG_SETTINGS` | 23 (`0x17`) |
| `CMD_GET_STATUS` | 24 (`0x18`) |
| `CMD_GET_LE_ADDR` / `CMD_LE_GET_ADDR` | 261 (`0x105`) |
| `CMD_DSP_GET_PARAM` | 515 (`0x203`) |
| `CMD_GET_PACKAGE_ID` | 783 (`0x30F`) |
| `PARAM_TYPE_CAPABILITY` | 1 |

`CommandContract` methods decompiled (HIGH):

```java
// buildPacket(int) — opcode serialised little-endian, NOT the whole frame
public static byte[] buildPacket(int i2) {
    return new byte[]{(byte)(i2 & 255), (byte)((i2 >> 8) & 255)};
}

// buildPacket(int, byte[]) — @Deprecated; opcode(LE) + payload
public static byte[] buildPacket(int i2, byte[] bArr) {
    int length = bArr != null ? bArr.length : 0;
    byte[] out = new byte[length + 2];
    out[0] = (byte)(i2 & 255);
    out[1] = (byte)((i2 >> 8) & 255);
    if (length > 0) System.arraycopy(bArr, 0, out, 2, length);
    return out;
}
```
The vendor 4-byte `HEADER_LENGTH` is consumed by `TransportLayer`/`GattTransportLayer`, not by this helper. Other methods: `buildPacket(int, byte): byte[]`, `builderCmdMmiPacket(byte): byte[]`, `reqCmdInfo(byte): byte[]`.

`Contract.CMD_SET_VERSION` values (protocol-generation negotiation; HIGH): `BASE=0`, `V0_1=1`, `V1_0=256`, `V1_1=257`, `V1_2=258`, `V1_3=259`, `V1_4=260`, `V1_5=261`, `V1_6=262`, `V1_7=263`.

`EventContract`: `EVENT_ACK=512 (0x200)`, `EVENT_REPORT_PROMPT_LANGUAGE=1`, `EVENT_REPORT_PACKAGE_ID=2`, `EVENT_REPORT_STATUS=4`, `EVENT_LE_ADDR=535 (0x217)`, `EVENT_INFO_REQ` (value not decoded by the static-value extractor — MEDIUM), `EVENT_REPORT_CFG_SETTINGS` (not decoded).

`AckPacket` statuses (HIGH): `ACK_STATUS_COMPLETE=0`, `DISALLOW=1`, `UNKNOWN_COMMAND=2`, `PARAMETERS_ERROR=3`, `BUSY=4`, `PROCESS_FAIL=5`; `CMD_SET_STATUS_*` codes 6–18 including `GATT=17`, `GATT_ERROR=18`.

`Command` write types (HIGH): `WRITE_TYPE_NO_RESPONSE=1`, `WRITE_TYPE_DEFAULT/WITH_RESPONSE/WITH_RESPONSE_ACK=2`, `WRITE_TYPE_WITH_RESPONSE_EVENT=3`.

Vendor operation IDs — `com.realsil.sdk.bbpro.vendor.VendorConstants$Operation` (HIGH; relevant subset):

| Decimal value | Constant | Feature |
|---:|---|---|
| 1 | `SET_FIND_ME_STATE` | **find device** |
| 4 | `SET_VOLUME` | volume |
| 6 | `ENABLE_VIBRATOR` | **haptics on** |
| 7 | `DISABLE_VIBRATOR` | haptics off |
| 8 | `TOGGLE_VIBRATOR_AND_VP` | haptics + voice prompt |
| 9 | `STOP_VIBRATOR` | stop haptics |
| 10 | `GET_VIBRATOR_STATUS` | haptics status |
| 11 | `CHECK_VIBRATOR` | haptics check |
| 12 / 13 | `GET_/SET_VIBRATOR_MODE_PARAMETERS` | haptics tuning |
| 14 | `SET_ANC_STATE` | ANC |
| 16–20 | `GET_SUPPORTED_MMI_LIST` … `SET_KEY_MMI_MAP` | key mapping |
| 21–22 | `GET_ANC_STATE`, `GET_ANC_BASIC_INFO` | ANC |
| 23 | `GET_NAME` | name |
| 24 | `GET_LE_ADDR` | LE address |
| 25 | `GET_OTA_DEVICE_INFO` | **OTA device info** |
| 26 | `SET_CONFIGURATION` | config |
| 29 | `SET_MMI` | MMI |
| 30 | `GET_INFO_REQ` | info |
| 31 | `GET_STATUS` | status |
| 33 | `TOGGLE_LLAPT` | low-latency |
| 34 | `GET_PACKAGE_ID` | package ID |
| 39 / 41 | `GET_APT_VOLUME`, `GET_APT_VOLUME_STATUS` | APT volume |
| 63 | `GET_FW_VERSION` | **firmware version** |
| 68 | `GET_CHARGING_CASE_INFO` | charging case |
| 69 / 70 | `SET_LANGUAGE` / `GET_LANGUAGE` | language |

> Values above are the exact decimal integers recovered from `VendorConstants$Operation` static field values. Convert to hex locally if needed; do not rely on a second-hand conversion.

Other vendor constants: `GetFwVersionReq.TYPE_PRIMARY_FW_VERSION=0`, `TYPE_SECONDARY_FW_VERSION=1`, `TYPE_OTA_PRIMARY_FW_VERSION=2`, `TYPE_OTA_SECONDARY_FW_VERSION=3`, `TYPE_PRIMARY_UI_OTA_VERSION=4`, `TYPE_SECONDARY_UI_OTA_VERSION=5`; `VendorConstants.BtConnectStatus`: `A2DP=1`, `AVRCP=2`, `HFHS=4`, `VENDOR=8`, `SPP=16`, `IAP=32`, `PBAP=64`.

---

## 4. Command IDs observed in the app protocol

These come from debug strings and decompiled handlers; the 0xBC framing in §3.1 applies to all of them unless noted.

| ID (hex) | Direction / meaning | Evidence | Conf. |
|---|---|---|---|
| `0x2E` (46) | **Device identity response**: MAC + name; triggers RTK SPP connect | `O6.m.a(int,byte[])`: `if (i2 == 46) { ... Arrays.copyOfRange(bArr, 6, 12) ... Arrays.copyOfRange(bArr, 13, bArr[12] + 13) ... b3.b.D("---------connectRtkSPP"); J6.f.f4082u.f(bluetoothDeviceN); }` | HIGH |
| `0x2A` (42) | **Hourly steps sync request** | `Le8/B.f`: `"stage=sync_request source=device_hourly cmd=0x2A trace="` | HIGH |
| `0x49` (73) | **Device manual / manual blood-oxygen source sync** | `O6.i.a`: `" cmd=0x49 bytes="`; `Le8/w.m`: `" cmd=0x49 offset="`, `"stage=sync_request source=device_manual cmd=0x49 trace="` | HIGH |
| `0x6A` (106) | Command with `type`/`value` (device setting; see `HeartActivity.N`, `Lia/g.a`) | `"command=0x6a type=0x01 value="`, `"command=0x6a elapsedMs="` | MEDIUM |
| `0x78` (120) | **ECG measurement** start/status/stop | `EcgActivity.M`: `"stage=measurement_start command=0x78 generation="`; `K9.j.run`: `"stage=sample_timeout command=0x78"`; `K9.i.a`: `"stage=status_packet command=0x78"`; `EcgActivity.i0`: `"stage=stop_requested command=0x78"`; `O6.k.a`: `"stage=stop_response command=0x78"` | HIGH |
| `0x3C` (60) | **Callback key**, not a device opcode | `O6.a.m`: `"event=command_request key=0x3c"`; `J6.j.onReceive`: `"event=response_lookup key=0x3c"` | HIGH |
| `0x40` (64) | **Device notify data type** — blood oxygen measurement | `da/l.b`: `"[DEBUG-BO-MEASURE] device_notify dataType=0x40 value="`; `BloodOxygenActivity.onMessageEvent`: `"device_event dataType=0x40 value="` | HIGH |
| `0x80` (128) | **File-name listing response** (recording transfer) | `Lyb/M.b`: `"0x80 onFileNames session="`, `"send 0x80 start list request session="`, `b8/c0.i`: `"getAllFileConfig register 0x80 callback session="` | HIGH |
| `0x81` (129) | **Action result** (file transfer) | `Lyb/M.d`: `"0x81 action result session="`, `"RecondHandle record memo 0x81 action result="` | HIGH |
| `0x91` (145) | **Read file count** (request/response) | `Lyb/N.A0`: `"0x91 read file count requested, bleConnected="`; `O6.k.a`: decompiled `if (i2 == -111 && bArr.length >= 7 && Z6.a.d(Arrays.copyOfRange(bArr, 2, 4)) == 1) { pVar.f2481b = bArr[6] & 255; }` then `"0x91 read file count response fileCount="` | HIGH |
| `0xD1` (209) | **Notify registration / file-count notification** | `LEa/h` (JADX name to confirm): `"0xD1 listener registered"`, `"0xD1 listener removed"`, `"0xD1 notify received payloadSize="`, `"0xD1 notify parsed fileCount="`, `"0xD1 notify ignored: parse failed, expectedType=0xD1"` | HIGH |
| `0x03` (3) | OTA data chunk command | `O6.d.e`: `byte[] bArrA = a(3, bArr2);` where `bArr2` = 2-byte chunk index + 1024-byte firmware chunk | HIGH |
| `0x00` / `0x01` | Vendor `CMD_ACK` / `PARAM_TYPE_CAPABILITY` | §3.4 | HIGH |

**0x91 payload decoding (HIGH).** In `O6.k.a`, the callback receives the full frame (`bArr`), checks `bArr[2..3]` parsed as int == 1 (the 16-bit length field = one payload byte), then reads `bArr[6]` as the file count. This independently confirms the 6-byte header layout in §3.1.

---

## 5. OTA / firmware update

**HIGH** — decompiled `O6.d.b(String)` and `O6.d.e()`:

1. `b(String path)` opens the firmware file with `RandomAccessFile(path, "r")`.
   - Rejects files larger than **12,288,000 bytes** (`0xBB8000`, ~11.7 MiB) and logs a size-rejection message (JADX renders the Chinese literal as mojibake; exact text not independently recovered).
   - Reads the whole file into `f5814a`.
   - Computes an 8-bit additive checksum: `f5818e = sum of (byte & 0xFF)` truncated to `short`.
   - Computes CRC16 via `C3.c.c(bytes)` → `f5819f`.
   - Logs `"dfuFileChecksum: " + (int)f5818e + ", dfuFileCrc16: " + (int)f5819f`.
   - Strings from the same method: `"OTA升级调试--"`, `"选择升级文件："`, `"文件不存在！"`, `"start cal check sum.. dataSize="`, `"  readSize="`.
2. `e()` sends the image:
   - Chunk size constant = **`EqConstants.CodeIndex.REALTIME_EQ_2` = 1024** (extracted from `com.realsil.sdk.bbpro.equalizer.EqConstants$CodeIndex`; REA `inspect-android-class` confirmed value).
   - Each chunk: 2-byte little-endian chunk index (`qf.b.F((short)(f5820g + 1))`) followed by up to 1024 data bytes.
   - Wrapped with `a(3, chunk)` → 0xBC frame with command `0x03`.
   - Split into MTU-sized BLE writes (`f5816c`), each wrapped in `a7.f` with `f9064e=true`, `f9056a=true` (write-with-response / needs-callback flags).
   - Log: `"sendPocketToBle: bigPocket=" + qf.b.l(bArrA)`.
3. OTA-related app classes (HIGH, manifest/class inventory):
   - `com.qcwireless.qcwatch.ui.device.dfu.DeviceFirmwareUpdateActivity`
   - `com.qcwireless.qcwatch.ui.device.dfu.ChinaDeviceFirmwareUpdateActivity`
   - `com.qcwireless.qcwatch.ui.device.dfu.WatchFileDismissActivity`
   - `com.qcwireless.qcwatch.ui.base.bean.response.device.FirmwareOtaResp`
   - Vendor: `INDICATOR_SPP_OTA_DEVICE_INFO`, `MOBILE_FOTA`, `GET_OTA_DEVICE_INFO`, `TYPE_OTA_*`.

---

## 6. Protocol parsers / feature-to-class map

Names below are JADX names; DEX descriptors can be derived by prefixing `L` and replacing `.` with `/`. Confidence is HIGH where a decompiled parser/handler exists, MEDIUM where only string/class correlation was possible.

| Feature | Parser / dispatcher classes and evidence | Storage / notes |
|---|---|---|
| **Steps** | `O6.i`-family, `e8.B.f` (`0x2A` hourly sync), `BleStepDetails`, `BleStepTotal`, `ha/j0`, `ha/k0`, `ha/q0` (`"---sync auto temp"`, `"---sync single check temp"`, `"---sync today temp"`), `Le8/O0.p` (`"-sync heart date"`) | `step_*` tables, `sport_plus_detail` |
| **Heart rate** | `O6.i.a` (0x49 manual wire rows, `units=minute:value`, `row`, `rowStart`, `rows`, `minute`, `value`), `O6.h` (`"continue/end syncIntervalHeartRateWithCallback"`), `com.qcwireless.qcwatch.ui.home.heart.HeartActivity.N` (0x6a), `e8/b`, `Lab/i.p` (hrv SQL) | `heart_rate_detail`, `app_heart`, `manual_heart_entity`; fields `heartPoints`, `heartRateSamples`, `firmwareHeartRateIntervals` |
| **Sleep** | `ha/h0.a` (`"1111开始同步Hrv详情"` — HRV detail), `ha/j0`, `ha/k0`, `ha/q0`; `DeviceSetting.newSleepProtocol`, `lunchSleep` | `sleep_detail`, `sleep_new_protocol`, `sleep_lunch_protocol`, `sleep_total`; fields `deepSleep`, `lightSleep`, `rapidSleep`, `awakeSleep`, `mainSleepRecovery` |
| **SpO₂ / blood oxygen** | `O6.i.a` (0x49), `da/l.b` (0x40 device notify), `BloodOxygenActivity.onMessageEvent`, `LK9/p1`, `LK9/y1.l` | `blood_oxygen`, `blood_oxygen_manual`; fields `BloodOxygenSource`, `packetPoints`, `packetChecks` |
| **Blood pressure** | `com.qcwireless.qcwatch.ui.home.bp.*`, `BloodPressureSettingActivity`, `ManualBloodPressureDetailActivity`, `Action_SupportHeart`-style capability flags | `bp_*` tables |
| **ECG** | `O6.g.a(ILF)` (`MergePaths` obfuscation collision but registered in parser set), `K9.i` / `K9.j` / `K9.k`, `EcgActivity.M/i0`, `EcgDeviceHeartPacket`, `EcgDeviceHeartSample`, `EcgDeviceHeartSummary`, `EcgHeartPacketCheck`, `EcgMeasurementWaveform`, `EcgMeasurementAnalysis`, `s7/e` (export), `h6/b` (raw log) | `qc_ecg_entity` with `device_heart_samples`, `raw_device_heart_packets`, `sample_rate_hz`; schema string `":measurement-3/schema-1/window-500-30500/display-1/qrs-fallback/native-nn-hrv-7-count2-st-candidate-qtc-4-heart-rr-8-st-2:"` → on-device ECG analysis pipeline (`K9/y1.i`) |
| **HRV** | `Lab/i.p` (`SELECT * FROM hrv_detail ...`), `K9/r0`, `LD9/l`, `LD9/p`, `DeviceFunctionList.supportHrv`, `OneKeySupport.supportHrv`, `Action_hrvSupport` | `hrv_detail`, `hrv_manual`, `avg_hrv`, `hrv_points_json`, `hrvBaseline`, `hrvInterval`, `hrvEvidence` |
| **Temperature** | `android.support.v4.media.session.a.k/l` (DEX obfuscation collision — this class implements `"=========================== ParseTemperature Start/End ==="` and `ParseTemperatureOnce`), `LT1/c.j` (`mTemperatureOnceReceivedFinished`), `TemperatureActivity` | `temperature_entity`, `app_temperature`; `BODY_TEMPERATURE`, `Action_temperature`, `Action_warmingBatteryAllow`, `Action_warmingBatteryWhite` |
| **Body battery / battery** | `J6.j` (callback family `BatteryCharge`, `[DEBUG-battery-charge] response_raw`, `notify_raw`, `callback_dispatch`), `x8/r`, `LD9/x`, `BatteryChrgTracker`, `BatteryNotLowTracker` | `body_battery`, `pre_sleep_battery`, `post_main_sleep_battery`, `last_valid_battery`, `requires_battery_not_low`; `ACTION_WRIST_SCREEN_LOW_BATTERY_RESTRICTED` |
| **GPS / sports** | `com.qcwireless.qcwatch.ui.home.gps.*`, `GpsRunActivity`, `GpsMapActivity`, `GpsPrepareActivity`, `ui.home.gps.service.TrackingService`, `O6.n.m(double,double,String)` (likely GPS point push), `StravaGpsTrack`, `StravaPoint` | `gps_detail`, `strava_gps_export`, `SportPlusDetail`, `sport_plus_detail`, `ACTION_appSupportStartSport`, `getSportFlag`, `getSportType` |
| **Firmware / OTA** | `O6.d`, `Companion` vendor classes | §5 |
| **Haptics / find-device** | RealSil `MotoInfo` (`vibrateOnTime`, `vibrateOffTime`, `vibrateCount`, `vibrationStatus`), `VendorConstants.Operation.ENABLE_VIBRATOR` etc., `CHECK_VIBRATOR`, `CMD_MOTOR_CHECK_VIBRATION`/`STOP` (in `com.realsil.sdk.bbpro.vendor.a.processAckPacket`), `SET_FIND_ME_STATE=1` | App strings `CHECK_VIBRATOR`, `DISABLE_VIBRATOR`, `ENABLE_VIBRATOR`, `GET_VIBRATOR_MODE_PARAMETERS`, `GET_VIBRATOR_STATUS`, `INDICATOR_VIBRATION_STATUS` |
| **Alarms / reminders** | `com.qcwireless.qcwatch.ui.base.bean.device.AlarmBean`, `p1/b` (AndroidX Work alarm scheduler), `Action_supportAlarm`, `ACTION_supportAlarm`, `alarm1`, `alarm2`, `alarmList`, `alarmMin`, `alarmInfo` table | WorkManager `alarmInfo`/`SystemIdInfo` migration |
| **Notification push** | `com.qcwireless.qcwatch.ui.device.push.service.MyNotificationService` — manifest: `android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE"`, intent-filter `android.service.notification.NotificationListenerService`; `SmsReceiver`, `XPhoneStateReceiver`, `MyFirebaseMessagingService`, `MessagePushActivity`, `OtherSoftwareActivity`, `QuickSmsActivity` | FULL notification access, SMS, call log, contacts |
| **Recording / Wi-Fi transfer** | `Lyb.M`, `Lyb.N`, `Lyb.E`, `Lyb.D`, `O6.k`, `LEa/h`; 0x80/0x81/0x91/0xD1 commands; `open transfer mode session=`, `connect device wifi session=`, `192.168.0.1`, `opus:` | recording import/export, device AP connection |
| **Watch faces / themes** | `ui.plate.*`, `watch_face`, `watch_theme_face`, `watch_wallpaper_face`, `DiyWatchFaceSettingBean`, `Action_deviceThemeSupport`, `Action_deviceWallpaperSupport`, `Action_maxWatchFace` | downloadable faces/wallpapers |
| **Contacts / calls / music / camera** | `ui.device.contact.*`, `ui.device.forward.*`, `ui.device.music.*` (incl. `JieLiBleMusicManagerActivity`), `ui.device.camera.*`, `O6.l.a` (`"下发完了联系人"` = contacts sent) | phone-book sync, call forwarding, music control, remote camera |
| **AI / misc health** | `AiHealthAnalysis*Activity`, `body_battery`, ultraviolet, pressure, menstruation, Muslim/prayer, reduce-fat | server-side analysis endpoints |

---

## 7. Sync and live streaming

### 7.1 Historical sync (HIGH)
- Command `0x2A` is explicitly labelled `sync_request source=device_hourly` (`e8/B.f`).
- Command `0x49` is `sync_request source=device_manual` (`Le8/w.m`) and `O6.i.a` decodes minute/value rows.
- Sync families identified by log strings: `---sync heart date`, `-sync hrv date`, `-sync pressure date`, `-sync muslim date`, `-sync ultraViolet date`, `---sync auto temp`, `---sync single check temp`, `---sync today temp`, `syncHistorySleepDetail`, `Type_Sync_HistorySleep`, `开始同步运动详情`, `运动同步结束`.
- `J6.j` response dispatcher + callback registry handles multi-packet responses: `event=response_parse_complete needNext=` indicates chained packets; `O6.l` uses a `LinkedList` accumulator (`f5835a`), `O6.k`/`O6.i` are per-command handlers.
- Database tables are keyed by `device_address` + `date_str`/`unix_time`, with `sync`, `last_sync_time`, `isUploadServer` columns — consistent with batch synchronization to watch followed by server upload.
- Decompiled `O6.n.e(int, byte[], int, int, int, e8.p1)` shows the per-record wire layout for this sync family: a 2-byte field at payload offset 2, a 2-byte minute-span at offset 4, then **pairs of bytes** at offset 6+ interpreted as `(minute, value)` (`"units=minute:value"` from `O6.i`), accumulating `iA += value` and setting `start = end - (total * 60)`. It recurses while `offset + length < totalLength`, i.e. multiple records are chained in one response. `qf.b.F(short)` was decompiled to `new byte[]{(byte)(s & 255), (byte)((s >> 8) & 255)}` — confirming little-endian 16-bit fields throughout.

### 7.2 Live streaming (HIGH for mechanisms)
- BLE notifications arrive via `J6.a.onCharacteristicChanged` → broadcast + `O6.n.j(byte[])`.
- `O6.n` exposes typed streaming sinks: `e(..., e8.p1)`, `f(..., Ba.a)`, `g(..., N9.x, ArrayList)`, `j(K9.k)`, `k(int,int,int,R6.a)`, `l(P6.b)`, `m(double,double,String)`, `h(byte)`, `i(String)`. These are the live-data callbacks for ECG samples, heart rate, GPS, and settings.
- `O6.h` implements interval heart-rate sync with callback (`syncIntervalHeartRateWithCallback`, start/continue/end).
- `O6.i` handles manual measurements (0x49) with per-row callbacks and byte-offset tracing.
- `EcgActivity` + `K9.i/j` implement an ECG measurement session with start/status/stop/timeouts (0x78) and raw packet checks (`EcgHeartPacketCheck`, `raw_device_heart_packets`, `sample_rate_hz`).

---

## 8. Feature list implied by code (protocol/feature scope only)

**Confirmed by classes/strings/manifest (HIGH):** heart rate (incl. interval sync, manual), steps (hourly + daily), sleep (new protocol + nap/lunch), SpO₂ (device + manual), blood pressure (device + manual), ECG (single-lead waveform, on-device analysis schema, arrhythmia risk), HRV (detail + manual + baseline), body temperature (+ warming flags), body battery, pressure, UV, menstruation, Muslim/prayer times, GPS run tracking with Baidu/Amap/Google location, 27-sport-mode-style sport tracking (`SportPlusDetail`, `getSportFlag`, `ACTION_appSupportStartSport`), OTA firmware update, notification listener push, SMS/call forwarding, contact import, music control (incl. JieLi BLE music), remote camera, album/photo transfer, e-card, ebook, recording/meeting transcription (Azure Speech), watch-face/theme/wallpaper market, alarms/reminders (WorkManager), find-device and vibration (RealSil vendor ops), Strava and Google Fit third-party sync.

**Specifically for Strava (HIGH):** package `com.qcwireless.qcwatch.ui.mine.thirdSync.strava` contains `StravaActivityPayload`, `StravaActivityResponse`, `StravaAthlete`, `StravaCallbackActivity`, `StravaConnection`, `StravaCredentialStore`, `StravaGpsTimerEvent`, `StravaGpsTrack`, `StravaHeartRateSample`, `StravaPendingAuth`, `StravaPoint`, `StravaRevokeRequest/Response`, `StravaSyncSelection`, `StravaSyncWorker`, `StravaTokenResponse`, `StravaUploadResponse`; `strava_gps_export` table; TCX export string `<?xml version="1.0" encoding="UTF-8"?><TrainingCenterDatabase ... Sport="Running">`.

**Given in the task and corroborated:** 27 sport modes (the enum itself is in obfuscated/resource form — MEDIUM on exact count from static analysis), Strava (HIGH), OTA (HIGH), notification listener (HIGH).

---

## 9. Implementation checklist / open questions

**Ready to implement from this spec**
1. BLE scan/connect using UUIDs in §2; subscribe to `de5bf729`/NUS TX with CCCD `00002902`; write to `de5bf72a`/NUS RX.
2. Build 0xBC frames with the §3.1 layout and §3.2 CRC16; parse responses with header-offset 6.
3. Use command IDs in §4 (0x2E identity, 0x2A steps, 0x49 manual, 0x78 ECG, 0x80/0x81/0x91/0xD1 file transfer).
4. OTA: §5 (12,288,000-byte cap, additive checksum + CRC16, 1024-byte chunks, cmd 0x03).
5. Vendor/RealSil path: §3.4 for alternate GATT service `000002FD-…` with characteristics `0xFD03/0xFD04`, SPP UUID, opcode table.

**Needs device-side or further static validation (LOW / NOT FOUND)**
- Exact composition of the RealSil 4-byte transport header beyond the recovered `SYNC_WORD=0xAA` / `HEADER_LENGTH=4` and LE opcode serialization — `TransportLayerPacket` constructor only initializes fields; `GattTransportLayer`/`SppTransportLayer` framing still needs a targeted decompile.
- Whether `0000fee7` is a legacy service or a scan filter, and on which device generation.
- Manufacturer company ID for advertised manufacturer-specific data (NOT FOUND hardcoded).
- Hardcoded advertised device-name prefix (NOT FOUND; name comes from 0x2E response).
- Meaning of `O6.b.j=0x10` and `O6.b.k=0x80` constants.
- Exact semantic meaning of `0x6A` type/value pairs (likely device settings).
- Full enumeration of sport-mode IDs.

---

## 10. Evidence index

All analysis artifacts are in `C:\Users\krish\AppData\Local\Temp\qw_re\`:

- `pkg_rea.json`, `rea_pkg_parsed.txt` — REA `inspect-android-package` evidence
- `manifest.xmltree.txt` — `aapt dump xmltree` (notification listener at lines 808–820)
- `scan_out.txt` — DEX string / UUID scan
- `classes.dex.classes.txt`, `classes2.dex.classes.txt` — complete class/method inventories
- `an2.txt`, `allstr_proto.txt`, `allstr_more.txt`, `cmdrefs.txt`, `cmdstrings.txt` — string→class mappings
- `rsvals.txt`, `statics.py`, `staticvals.py` — vendor protocol constants
- `cls2_*.json`, `m3_*.json`, `m4_*.json`, `m5_*.json`, `m6_*.json` — REA decompilation evidence
- `m3_*.txt`, `m4_*.txt`, `m5_*.txt`, `m6_*.txt` — extracted method bodies (readable): `m4_C3_c__c.txt` (CRC16), `m3_O6_d__a.txt` (framing), `m3_O6_m__a.txt` (0x2E identity), `m5_V6_a__g.txt`/`m5_V6_a__c.txt` (response validator), `m6_*buildPacket*.txt` (vendor opcode LE)
- `jadx-headless-mcp-0.7.1-all.jar` — REA provider JAR; SHA-256 verified as `6e5eacf500b64292bfb73c49797c1958f6ee44646e43e868039ae7feb573ff75`

**VERDICT: PASS** — protocol, framing, CRC, UUIDs, command IDs, vendor SDK integration, and feature scope recovered from multiple independent techniques; remaining uncertain items are explicitly marked above.
