# Notification / call push to band — implementation plan

**Status:** implementation-ready design, no app source changed.
**Target:** full feature parity with QWatch Pro (`com.qcwireless.qcwatch`) for the
`action_supportnotification` / `action_supportcallreminder` / `action_smsquicktext` family.
**Device under test:** Samsung SM-S931B (Galaxy S25), Android 17 (API 37 per project docs),
plus emulator `Medium_Phone_API_37.0`.
**Scope:** Android only. iOS has no notification-listener equivalent; call detection uses
CallKit via third-party packages and is out of scope here (see §11).

## 0. Confidence legend

| Tag | Meaning |
|---|---|
| **H** | Verified directly in this workspace (`classes.jar` via `javap`, `SDKSample.zip` source, `_en.txt` SDK guide) or in current official Android/Flutter docs. |
| **M** | Standard, well-documented platform behaviour but OEM/ROM/firmware dependent — must be exercised on the S25. |
| **L** | Inference from static analysis; needs a hardware experiment before committing. |

Every claim below carries one of these tags.

---

## 1. Key finding: the vendor AAR *is* the QWatch transport, but it is not the listener

`C:\Users\krish\AppData\Local\Temp\vendor\aar\classes.jar` (same AAR family as
`qring_sdk_1.0.0.60.aar` in the project root) contains the exact command objects the
competitor uses. This was verified with `jar tf` / `javap -p -c`:

| Class (verified) | What it proves | Confidence |
|---|---|---|
| `com.oudmon.ble.base.util.MessPushUtil.pushMsg(int, String)` | The public "push a notification to the band" entry point. Bytecode shows: UTF-8 encode → truncate to 128 chars → chunk into 11-byte fragments → `PushMsgUintReq(type, chunkIndex, chunkCount, bytes)` → `CommandHandle.executeReqCmd`. **It transmits the String bytes over BLE to the band.** | H |
| `com.oudmon.ble.base.communication.req.PushMsgUintReq(byte type, int messageId, int length, byte[] payload)` | Key `0x72` = 114. Type constants: `TYPE_PHONE_RING`, `TYPE_SMS`, `TYPE_QQ`, `TYPE_WECHAT`, `TYPE_PHONE_ACTION`, `TYPE_FACEBOOK`, `TYPE_WHATSAPP`, `TYPE_TWITTER`, `TYPE_SKYPE`, `TYPE_Line`. | H |
| `com.oudmon.ble.base.communication.req.SetANCSReq` | Per-app switches: `setCall/setSms/setQq/setWechat/setFacebook/setWhatsapp/setTwitter/setSkype/setLine/setLinkedin/setInstagram/setTim/setSnapchat/setOther`, plus `setAllOpen()` and low-level `(stateMask, ancsMask)` constructor. | H |
| `com.oudmon.ble.base.communication.rsp.ReadANCSRsp` | Readback: `isCall/isSms/isQq/isWechat/...`. Read with `SimpleKeyReq(Constants.CMD_GET_ANCS_ON_OFF)`. | H |
| `com.oudmon.ble.base.communication.entity.MessagePushBean(message, time)` | Storage model for pushed messages. | H |
| `com.oudmon.ble.base.communication.req.NotificationEventNotifyReq` | `getEventInstance(eventType)`, `getCustomLightInstance(...)`, `getCustomVibrationInstance(priority, vibration, loopCount, activeDuration, pauseDuration)`; vibration values 0 none / 1 stop / 2 start; duration unit = 100 ms. | H |
| `com.oudmon.ble.base.communication.req.DndReq` / `rsp.DndRsp` | Device-side DND read/write, e.g. `DndReq.getWriteInstance(true, StartEndTimeEntity(22,0,7,0))`. | H |
| `com.oudmon.ble.base.communication.rsp.DeviceSupportFunctionRsp` | Capability flags `supportNotification`, `supportCallReminder`, `supportDoNotDisturb`, `supportRingPhoneCall`, `deviceNoScreen`. These are the BLE-side equivalents of the DEX flags in `docs/PRODUCT.md` §4b. | H |
| `com.oudmon.ble.base.communication.rsp.PhoneNotifyRsp` / `responseImpl.PhoneNotifyListener` | Band→phone control events (e.g. touch gesture `TOUCH_GESTURE_STATE_ANSWER_CALL`, reject). | H |

`SDKSample.zip` was extracted to `%TEMP%\opencode\sdksample` (read-only research; nothing
copied into the app). Its `MyNotificationService.kt` is a working reference:

```kotlin
// SDK sample, abridged — package -> push type mapping
if (packageName.contains("com.tencent.mobileqq")) type = 0x02
else if (packageName.contains("com.twitter"))     type = 0x07
else if (packageName.contains("com.facebook"))    type = 0x05
else if (packageName.contains("com.whatsapp"))    type = 0x06
else if (packageName.contains("com.skype"))       type = 0x08
else if (packageName.contains("jp.naver.line"))   type = 0x09
else if (packageName.contains("com.linkedin.android"))  type = 0x0a
else if (packageName.contains("com.instagram.android")) type = 0x0b
if (type >= 0) MessPushUtil.pushMsg(type, "your message")
```

`_en.txt` §9 documents the same type table and the manifest declaration for the listener.
Sample `NotificationSettingActivity.kt` and `BaseFunctionActivity.kt` show ANCS/DND/vibration
configuration through `SetANCSReq`, `DndReq`, `NotificationEventNotifyReq`, gated on
`deviceSupport.supportNotification`.

**Therefore:** the AAR gives us the *last mile* (phone → band) but contains **no** Android
`NotificationListenerService`, no call receiver and no SMS receiver. The AAR manifest only
declares Bluetooth/network permissions. Those app-side components must be written here.
(H)

---

## 2. Privacy rule — non-negotiable

`docs/PRODUCT.md` line 17 and `lib/screens.dart:868` state: **"Notification text never leaves
this phone."** The existing onboarding copy (`lib/onboarding.dart:30-32`) repeats it.

Consequences for this feature:

1. **Never** pass `sbn.notification.tickerText`, `extras[EXTRA_TITLE]`, `EXTRA_TEXT`,
   `EXTRA_BIG_TEXT`, SMS body, caller number, or package name into `MessPushUtil.pushMsg`.
   §1 proves `pushMsg` UTF-8 encodes its `String` and writes those bytes to the BLE GATT
   characteristic — i.e. text *would* leave the phone. (H)
2. Pass only a **constant non-empty payload**, e.g. `private const val HAPTIC_PAYLOAD = "h59"`.
   It cannot be empty: `MessPushUtil.pushMsg` returns early for `null`/empty strings. (H)
3. The only data sent to the band is the **type byte** (call/SMS/QQ/WeChat/… ) and haptic
   parameters (priority/loop/duration). Type mapping is derived from `sbn.packageName`
   **on-device**, and the package name itself is never transmitted. (H)
4. Nothing is uploaded to Firebase/HTTP. The competitor has FCM, but our parity scope is the
   local band haptic path; FCM is not required to match `action_supportnotification`. (M)
5. Keep the event stream in Dart metadata-only as well (`kind`, `timestamp`, `source`); no
   title/body fields in the `EventChannel` payload, no logging of notification extras. (H)
6. SMS receiver should **not** call `Telephony.Sms.Intents.getMessagesFromIntent()` at all —
   checking `intent.hasExtra("pdus")` is enough to know an SMS arrived. That keeps message
   text out of our process memory entirely. (H)

Add a unit/widget assertion (or a code comment + lint rule) that `HAPTIC_PAYLOAD` is the only
argument to `pushMsg`.

---

## 3. Android API reference (verified)

| Need | API / component | Manifest / runtime requirement | Notes | Conf. |
|---|---|---|---|---|
| Read posted notifications | `NotificationListenerService` (`onNotificationPosted`, `onListenerConnected`) | `<service android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE" android:exported="false">` + intent-filter action `android.service.notification.NotificationListenerService`. **Do not** add `BIND_NOTIFICATION_LISTENER_SERVICE` as `<uses-permission>` — it is signature/privileged; it is enforced on the service element. | System binds it; no foreground service needed. Callbacks on main thread since API 24. Wait for `onListenerConnected()` before calling service methods. | H |
| Check grant | `NotificationManager.isNotificationListenerAccessGranted(ComponentName)` (API 27+) | — | Fallback for older: `Settings.Secure.getString(cr, "enabled_notification_listeners")` contains our flattened `ComponentName`. | H |
| Open grant UI | `Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS` (API 22+); `Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS` + `EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME` (API 30+) | `startActivity` from user gesture | Detail action lands directly on our app row on most OEMs — preferred on API 30+. Must handle `ActivityNotFoundException`. | H/M |
| Limit listener scope | `meta-data android.service.notification.default_filter_types = "conversations\|alerting"`, `disabled_filter_types = "ongoing\|silent"` | service meta-data | Reduces noise/callbacks; still requires user grant. Optional `ACTION_SETTINGS_HOME` (API 34) activity if we expose our own filter settings. | H |
| Post our own notifications (FGS, HR alerts) | `POST_NOTIFICATIONS` | `<uses-permission>` + runtime request on API 33+ | **Does not gate notification-listener access.** Denying it does not stop the listener, but it hides any foreground-service / HR-alert notification we post. | H |
| Incoming/outgoing call state | `TelephonyManager.ACTION_PHONE_STATE_CHANGED` (`android.intent.action.PHONE_STATE`) broadcast with `EXTRA_STATE` = RINGING/OFFHOOK/IDLE; or `TelephonyCallback.CallStateListener` (API 31+); or `TelecomManager.isInCall()` | `<uses-permission READ_PHONE_STATE>` + runtime grant. `READ_CALL_LOG` only needed for caller number (avoid; Play declaration). | `PhoneStateListener` deprecated at API 31. `TelephonyCallback` only reports telephony/mobile calls; `getCallState()` deprecated at 31 but still aggregates ConnectionService calls. Broadcast is the simplest cross-version route and still delivered on Android 16. | H |
| Ring / silence control from band | `TelecomManager.acceptRingingCall()` / `endCall()` require `ANSWER_PHONE_CALLS`, both **deprecated at API 29**; Google directs wearable companions to `InCallService` + `MANAGE_ONGOING_CALLS` + `CompanionDeviceManager` association. | `ANSWER_PHONE_CALLS` / `MANAGE_ONGOING_CALLS` (signature-ish gating) | **Do not promise answer/reject parity.** QWatch may rely on privileged OEM signing. Plan a degraded UX: band action launches the dialer (`ACTION_DIAL`) or shows a phone notification. | H/M |
| New SMS | `Telephony.Sms.Intents.SMS_RECEIVED_ACTION` (`android.provider.Telephony.SMS_RECEIVED`) with `"pdus"` extra; `Telephony.Sms.Intents.getMessagesFromIntent()` | `<uses-permission RECEIVE_SMS>` + runtime grant | Since Android 4.4 this non-abortable broadcast is delivered to **all** apps with `RECEIVE_SMS`; only `SMS_DELIVER` is default-SMS-app-only. SMS with an SMS-retriever hash is withheld from non-exempt apps (3 h delay) — irrelevant to haptics. We are not the default SMS app. | H |
| Send quick reply | `SmsManager.getDefault().sendTextMessage(...)` with `SEND_SMS` | `<uses-permission SEND_SMS>` + runtime grant | Non-default apps may send via `SmsManager`; system writes the sent message to the provider. `READ_SMS` is **not** needed — do not declare it (Play declaration surface). `Permission.sms` in `permission_handler` requests SEND_SMS + RECEIVE_SMS + READ_SMS *that are declared*, so omitting READ_SMS from the manifest keeps it out of the prompt. | H |
| Phone DND state | `NotificationManager.getCurrentInterruptionFilter()` | no permission to read | Use to suppress haptics when `!= INTERRUPTION_FILTER_ALL`. `ACCESS_NOTIFICATION_POLICY` is only required to *change* DND (and `Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS` to ask). | H |
| Band-side DND / quiet hours | `DndReq.getWriteInstance(enable, StartEndTimeEntity(...))`, `DndRsp` | BLE connection | Maps our existing `store.quietHours` toggle to device setting. | H |
| Capability gating | `DeviceSupportReq.getReadInstance()` → `DeviceSupportFunctionRsp.supportNotification / supportCallReminder / deviceNoScreen / supportDoNotDisturb` | BLE connection | Cache result; hide unsupported settings rows. Mirrors QWatch flags. | H |
| Startup after reboot | `RECEIVE_BOOT_COMPLETED` receiver calling `NotificationListenerService.requestRebind(ComponentName)` | `<uses-permission RECEIVE_BOOT_COMPLETED>` | Only works if the user previously granted listener access; `requestRebind` is the only safe call before `onListenerConnected()`. | H/M |
| OEM battery | Samsung One UI "sleeping apps" can stop the process | user guidance / optional `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Battery-optimization exemption has its own Play review; prefer an in-app instruction link and avoid the permission unless review fails on device. | M |

---

## 4. Flutter option analysis (2026)

### 4a. Existing pub packages

| Package | Verified facts | Fit | Conf. |
|---|---|---|---|
| `notification_listener_service` **1.0.0** (iheb.tech, verified publisher, MIT, Android-only, published ~5 months ago; changelog says "Added support for Android 14" in 0.3.3) | `NotificationListenerService.isPermissionGranted()`, `.requestPermission()`, `.notificationsStream`; event exposes `packageName`, `title`, `content`, `canReply`, `sendReply()`. README tells you to declare its service with **`android:exported="true"`**. | **Not recommended.** It exposes/returns full notification text (conflicts with our privacy rule unless we simply ignore those fields), it has no call/SMS support, its permission check is the legacy `Settings.Secure` string, no foreground-service type handling for API 34, and the exported service is an unnecessary attack surface. Could be used for a throwaway spike only. | H |
| `flutter_notification_listener` **1.4.0** / fork `flutter_notification_listener_plus` **1.4.0** | Runs a **foreground service** (`NotificationsHandlerService`) with `foregroundServiceType="specialUse"`, `FOREGROUND_SERVICE_SPECIAL_USE`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`; executes Dart callbacks in background. `plus` fixes API 33+ `RECEIVER_NOT_EXPORTED` crash and `vm:entry-point` issues. | **Not recommended.** An always-visible FGS notification is wrong for a quiet screenless-band companion; Play reviews the `specialUse` justification. Also gives us text we don't want. | H |
| `phone_state` **4.0.1** (needs Flutter ≥3.44 / Dart ≥3.12 — our `pubspec.yaml` declares Dart ≥3.4, so **version-incompatible** unless toolchain upgraded) | `TelephonyManager` on Android, `READ_PHONE_STATE` required, `READ_CALL_LOG` optional for number, stream only while Flutter engine alive. | Possible later, but no background guarantees and needs toolchain bump. | H |
| `flutter_phone_call_state`, `actual_phone_state`, `phone_state_handler`, `call_state_handler` 3.0.0 | Mostly `TelephonyManager`/`CallKit` streams needing the engine alive; `call_state_handler` polls `AudioManager.getMode()` (no permission, detects VoIP but not incoming VoIP ringing). | Useful as *reference implementations*, not as dependencies: we need native components alive when Flutter is not. | H |
| `phone_state_background` **0.0.4** | `PHONE_STATE` receiver + Dart background callback; 3 years old. | Too old; no maintenance signal. | H |

**Conclusion:** no single package covers listener + calls + SMS + app-specific protocol.
All viable packages work only while a Flutter engine/isolate is alive, which is exactly the
case that breaks notification push (the app is normally in the background). (H)

### 4b. Custom Kotlin plugin (recommended)

A tiny in-app plugin under `android/app/src/main/kotlin/com/h59/h59/push/` registered from
`MainActivity` gives us:

- **Native-first haptics:** the `NotificationListenerService` calls the SDK bridge directly.
  Band vibration works even when Flutter/Dart is not running. This is how QWatch behaves. (H/M)
- **Optional Dart mirror:** the same event is put on an `EventChannel` for the UI
  ("Last event: WhatsApp, 2 min ago") and for debugging. Events emitted while no subscriber
  is attached are buffered in a bounded queue and flushed when Dart binds. (H)
- Full control over privacy (constant payload), OEM quirks, and no third-party permission
  surface. (H)

Cost: ~7 small Kotlin files + manifest + a ~200-line Dart wrapper. (M)

### 4c. Vendor SDK AAR path

Wire `qring_sdk_1.0.0.60.aar` (or the Temp copy) into `android/app/libs/` with
`implementation(files("libs/qring_sdk_1.0.0.60.aar"))` and call
`MessPushUtil.pushMsg(type, HAPTIC_PAYLOAD)`, `SetANCSReq`, `DndReq`,
`NotificationEventNotifyReq` behind `BandHapticBridge`. The AAR does **not** supply the
listener/call/SMS receivers and its manifest declares no notification permissions. (H)

**Decision:** **Option 4b, with 4c behind an interface, staged.** Phase 1 can ship the native
capture + Dart mirror with a no-op bridge; Phase 2 flips the bridge to the AAR once BLE
transport is ported (product doc §4 says BLE transport is not ported yet).

---

## 5. Android manifest — exact entries

Apply to `android/app/src/main/AndroidManifest.xml` (currently 54 lines; the changes are
additive). Add `xmlns:tools` only if you need tools overrides; not required for these entries.

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- ... existing BLE permissions, keep them ... -->

    <!-- POST_NOTIFICATIONS: API 33+. Needed for OUR notifications/FGS, NOT for listener access. -->
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <!-- Call detection -->
    <uses-permission android:name="android.permission.READ_PHONE_STATE" />
    <!-- SMS haptic + quick reply. Deliberately NO READ_SMS, NO CALL_PHONE, NO READ_CALL_LOG. -->
    <uses-permission android:name="android.permission.RECEIVE_SMS" />
    <uses-permission android:name="android.permission.SEND_SMS" />
    <!-- Reading DND state; writing requires ACCESS_NOTIFICATION_POLICY (we only read). -->
    <uses-permission android:name="android.permission.ACCESS_NOTIFICATION_POLICY" />
    <uses-permission android:name="android.permission.VIBRATE" />
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
    <!-- Optional: only if you add an FGS in phase 2 -->
    <!-- <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
         <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE" /> -->
    <uses-feature android:name="android.hardware.telephony" android:required="false" />

    <application ...>
        <!-- ... existing MainActivity ... -->

        <service
            android:name=".push.H59NotificationListenerService"
            android:exported="false"
            android:label="@string/notification_access_label"
            android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE">
            <intent-filter>
                <action android:name="android.service.notification.NotificationListenerService" />
            </intent-filter>
            <meta-data
                android:name="android.service.notification.default_filter_types"
                android:value="conversations|alerting" />
            <meta-data
                android:name="android.service.notification.disabled_filter_types"
                android:value="ongoing|silent" />
        </service>

        <!-- Runtime receiver; works on all API levels with READ_PHONE_STATE. -->
        <receiver
            android:name=".push.XPhoneStateReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.PHONE_STATE" />
            </intent-filter>
        </receiver>

        <receiver
            android:name=".push.SmsReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.provider.Telephony.SMS_RECEIVED" />
            </intent-filter>
        </receiver>

        <receiver android:name=".push.BootReceiver" android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
            </intent-filter>
        </receiver>
    </application>

    <queries>
        <!-- existing PROCESS_TEXT block ... -->
        <intent>
            <action android:name="android.provider.Telephony.SMS_DELIVER" />
        </intent>
    </queries>
</manifest>
```

Notes:
- `android:exported="false"` on all our components. For dynamically registered receivers on
  API 34+, pass `ContextCompat.RECEIVER_NOT_EXPORTED` — we don't register any dynamically,
  so this is a non-issue. (H)
- `android:priority` on the SMS receiver is meaningless for modern SMS broadcast ordering;
  omitted. (H)
- Add `res/values/strings.xml` entry `<string name="notification_access_label">H59 band
  notifications</string>` — this is what the user sees in Settings → Notification access. (H)

---

## 6. Native skeleton (file paths under `android/app/src/main/kotlin/com/h59/h59/push/`)

All paths below are relative to `C:\Users\krish\Downloads\band\`. Package:
`com.h59.h59.push`. The Gradle setup already targets JVM 17 (`android/app/build.gradle.kts`).

### 6.1 `PushEventBus.kt` — process-local event fan-out

```kotlin
package com.h59.h59.push

import io.flutter.plugin.common.EventChannel
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicReference

object PushEventBus {
    private val sink = AtomicReference<EventChannel.EventSink?>(null)
    private val pending = ArrayDeque<Map<String, Any?>>()

    fun attach(s: EventChannel.EventSink) = synchronized(this) {
        sink.set(s)
        while (pending.isNotEmpty()) s.success(pending.removeFirst())
    }

    fun detach() { sink.set(null) }

    fun emit(event: Map<String, Any?>) = synchronized(this) {
        val s = sink.get()
        if (s == null) {
            if (pending.size >= 128) pending.removeFirst()  // bounded, metadata only
            pending.addLast(event)
        } else {
            s.success(event)
        }
    }
}
```

### 6.2 `BandHapticBridge.kt` — the one place that talks to the band

```kotlin
package com.h59.h59.push

object PushTypes {
    const val CALL: Int = 0x00
    const val SMS: Int = 0x01
    const val QQ: Int = 0x02
    const val WECHAT: Int = 0x03
    const val PHONE_ACTION: Int = 0x04
    const val FACEBOOK: Int = 0x05
    const val WHATSAPP: Int = 0x06
    const val TWITTER: Int = 0x07
    const val SKYPE: Int = 0x08
    const val LINE: Int = 0x09
    const val LINKEDIN: Int = 0x0a
    const val INSTAGRAM: Int = 0x0b
    const val TIM: Int = 0x0c
    const val SNAPCHAT: Int = 0x0d
    const val OTHER: Int = 0x0e
}

interface BandHapticBridge {
    fun push(type: Int)
    fun setCategoryEnabled(type: Int, enabled: Boolean)
}

object BandHaptics {
    @Volatile var impl: BandHapticBridge = NoOpBandHapticBridge
}

object NoOpBandHapticBridge : BandHapticBridge {
    override fun push(type: Int) = Unit
    override fun setCategoryEnabled(type: Int, enabled: Boolean) = Unit
}

// Phase 2 (after BLE AAR is wired) — confirm exact CommandHandle API against the AAR.
// class QrBandHapticBridge(private val app: Context) : BandHapticBridge {
//   companion object { private const val HAPTIC_PAYLOAD = "h59" } // NEVER notification text
//   override fun push(type: Int) = MessPushUtil.pushMsg(type, HAPTIC_PAYLOAD)
//   override fun setCategoryEnabled(type: Int, enabled: Boolean) {
//     val req = SetANCSReq().apply {
//       when (type) {
//         PushTypes.CALL -> setCall(enabled); PushTypes.SMS -> setSms(enabled)
//         PushTypes.QQ -> setQq(enabled);  PushTypes.WECHAT -> setWechat(enabled)
//         PushTypes.FACEBOOK -> setFacebook(enabled)
//         PushTypes.WHATSAPP -> setWhatsapp(enabled)
//         PushTypes.TWITTER -> setTwitter(enabled)
//         PushTypes.SKYPE -> setSkype(enabled)
//         PushTypes.LINE -> setLine(enabled)
//         PushTypes.LINKEDIN -> setLinkedin(enabled)
//         PushTypes.INSTAGRAM -> setInstagram(enabled)
//         PushTypes.TIM -> setTim(enabled)
//         PushTypes.SNAPCHAT -> setSnapchat(enabled)
//         else -> setOther(enabled)
//       }
//     }
//     CommandHandle.getInstance().executeReqCmd(req, object : ICommandResponse<BaseRspCmd> {
//       override fun onDataResponse(rsp: BaseRspCmd) = Unit
//     })
//   }
// }
```

`SetANCSReq`, `MessPushUtil`, `PushMsgUintReq`, `CommandHandle` names/signatures are verified
from the AAR (§1). The exact `ICommandResponse<T>` callback method signature should be
re-checked with `javap` when the AAR is integrated (M).

### 6.3 `H59NotificationListenerService.kt`

```kotlin
package com.h59.h59.push

import android.app.NotificationManager
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.LruCache

class H59NotificationListenerService : NotificationListenerService() {
    private val recent = object : LruCache<String, Long>(64)()

    override fun onCreate() {
        super.onCreate()
        CallMonitor.start(applicationContext)   // keep call detection alive while listener runs
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        PushEventBus.emit(mapOf("kind" to "listener", "state" to "connected",
                                "ts" to System.currentTimeMillis()))
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        PushEventBus.emit(mapOf("kind" to "listener", "state" to "disconnected",
                                "ts" to System.currentTimeMillis()))
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        super.onNotificationPosted(sbn)
        if (sbn.packageName == packageName) return           // ignore our own
        if (sbn.notification.flags and android.app.Notification.FLAG_GROUP_SUMMARY != 0) return
        if (sbn.isOngoing) return                            // calls handled by CallMonitor

        // DND: suppress haptic but still record metadata for the UI
        val dnd = (getSystemService(NotificationManager::class.java)
            ?.currentInterruptionFilter ?: NotificationManager.INTERRUPTION_FILTER_ALL) !=
            NotificationManager.INTERRUPTION_FILTER_ALL

        val key = sbn.key ?: "${sbn.packageName}:${sbn.id}"
        val stamp = sbn.postTime
        synchronized(recent) {
            val last = recent.get(key)
            if (last != null && stamp - last < 1_000L) return  // debounce reposts/updates
            recent.put(key, stamp)
        }

        val type = PackageTypeMapper.map(sbn.packageName)
        if (!CategoryPrefs.isEnabled(this, type)) return

        // NOTE: no title/body/ticker read here at all — privacy invariant (§2)
        PushEventBus.emit(mapOf(
            "kind" to "notification", "type" to type,
            "source" to sbn.packageName, "ts" to stamp, "dnd" to dnd
        ))
        if (!dnd) BandHaptics.impl.push(type)
    }
}
```

`PackageTypeMapper`, `CategoryPrefs` are tiny helpers (SharedPreferences) in the same folder.
Mapper base table is the SDK sample's table plus `com.tencent.mm → WECHAT`,
`com.google.android.apps.messaging` / `com.android.messaging` / `com.samsung.android.messaging
→ SMS`, `org.telegram.messenger → OTHER`. Unknown → `OTHER`. (H for sample rows, M for extras.)

### 6.4 `XPhoneStateReceiver.kt` + `CallMonitor.kt`

```kotlin
package com.h59.h59.push

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.TelephonyManager
import android.util.Log
import androidx.core.content.ContextCompat

object CallMonitor {
    private var last = TelephonyManager.CALL_STATE_IDLE

    fun start(context: Context) {
        // API 31+ alternative (optional, dedupe by state):
        // tm.registerTelephonyCallback(ContextCompat.getMainExecutor(context),
        //   object : TelephonyCallback(), TelephonyCallback.CallStateListener {
        //     override fun onCallStateChanged(state: Int) = onState(context, state)
        //   })
        // We use the manifest receiver for all versions (still delivered on API 36).
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_PHONE_STATE)
            != PackageManager.PERMISSION_GRANTED) return
        val tm = context.getSystemService(TelephonyManager::class.java) ?: return
        onState(context, @Suppress("DEPRECATION") tm.callState)
    }

    fun onState(context: Context, state: Int) {
        if (state == last) return
        val previous = last
        last = state
        val label = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "ringing"
            TelephonyManager.CALL_STATE_OFFHOOK -> "offhook"
            else -> "idle"
        }
        PushEventBus.emit(mapOf("kind" to "call", "state" to label,
                                "ts" to System.currentTimeMillis()))
        when {
            state == TelephonyManager.CALL_STATE_RINGING -> {
                if (CategoryPrefs.isEnabled(context, PushTypes.CALL))
                    BandHaptics.impl.push(PushTypes.CALL)
            }
            state == TelephonyManager.CALL_STATE_IDLE && previous != TelephonyManager.CALL_STATE_IDLE ->
                BandHaptics.impl.push(PushTypes.PHONE_ACTION) // call ended / action hint
        }
    }
}

class XPhoneStateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        val state = when (intent.getStringExtra(TelephonyManager.EXTRA_STATE)) {
            TelephonyManager.EXTRA_STATE_RINGING -> TelephonyManager.CALL_STATE_RINGING
            TelephonyManager.EXTRA_STATE_OFFHOOK -> TelephonyManager.CALL_STATE_OFFHOOK
            TelephonyManager.EXTRA_STATE_IDLE -> TelephonyManager.CALL_STATE_IDLE
            else -> return
        }
        CallMonitor.onState(context.applicationContext, state)
    }
}
```

`EXTRA_STATE_RINGING` is the moment to buzz; **do not read `EXTRA_INCOMING_NUMBER`** (would
require `READ_CALL_LOG`). (H)

### 6.5 `SmsReceiver.kt`

```kotlin
package com.h59.h59.push

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!intent.hasExtra("pdus")) return
        // Deliberately do NOT call getMessagesFromIntent(): no SMS text enters our process.
        if (!CategoryPrefs.isEnabled(context, PushTypes.SMS)) return
        PushEventBus.emit(mapOf("kind" to "sms", "ts" to System.currentTimeMillis()))
        BandHaptics.impl.push(PushTypes.SMS)
    }
}
```

### 6.6 `BootReceiver.kt`

```kotlin
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val cn = ComponentName(context, H59NotificationListenerService::class.java)
        try { NotificationListenerService.requestRebind(cn) } catch (e: Exception) { /* no grant */ }
    }
}
```

### 6.7 `NotificationPushPlugin.kt` — MethodChannel + EventChannel

```kotlin
class NotificationPushPlugin : FlutterPlugin, MethodCallHandler, EventChannel.StreamHandler,
    ActivityAware {

    companion object {
        private const val METHOD = "com.h59.h59/push"
        private const val EVENTS = "com.h59.h59/push_events"
    }

    private lateinit var appContext: Context
    private var activityRef: WeakReference<Activity>? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        MethodChannel(binding.binaryMessenger, METHOD).setMethodCallHandler(this)
        EventChannel(binding.binaryMessenger, EVENTS).setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit
    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) =
        events?.let { PushEventBus.attach(it) } ?: Unit
    override fun onCancel(arguments: Any?) = PushEventBus.detach()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> result.success(mapOf(
                "notificationAccess" to hasNotificationAccess(appContext),
                "phoneGranted" to ContextCompat.checkSelfPermission(
                    appContext, Manifest.permission.READ_PHONE_STATE) ==
                    PackageManager.PERMISSION_GRANTED,
                "smsGranted" to ContextCompat.checkSelfPermission(
                    appContext, Manifest.permission.RECEIVE_SMS) ==
                    PackageManager.PERMISSION_GRANTED,
                "listenerConnected" to ListenerState.connected
            ))
            "openNotificationAccessSettings" -> {
                val cn = ComponentName(appContext, H59NotificationListenerService::class.java)
                val intent = if (Build.VERSION.SDK_INT >= 30)
                    Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                        Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, cn.flattenToString())
                else Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try { (activityRef?.get() ?: appContext).startActivity(intent); result.success(true) }
                catch (e: ActivityNotFoundException) { result.success(false) }
            }
            "setCategoryEnabled" -> {
                val type = call.argument<Int>("type") ?: PushTypes.OTHER
                val enabled = call.argument<Boolean>("enabled") ?: true
                CategoryPrefs.setEnabled(appContext, type, enabled)
                BandHaptics.impl.setCategoryEnabled(type, enabled)
                result.success(null)
            }
            "sendQuickReply" -> {
                val number = call.argument<String>("number")
                val text = call.argument<String>("text")
                if (number.isNullOrBlank() || text.isNullOrBlank()) {
                    result.error("BAD_ARGS", "number and text required", null); return@when
                }
                if (ContextCompat.checkSelfPermission(appContext, Manifest.permission.SEND_SMS)
                    != PackageManager.PERMISSION_GRANTED) {
                    result.error("NO_SEND_SMS", "SEND_SMS not granted", null); return@when
                }
                try {
                    SmsManager.getDefault().sendTextMessage(number, null, text, null, null)
                    result.success(true)
                } catch (e: Exception) { result.error("SMS_FAILED", e.message, null) }
            }
            else -> result.notImplemented()
        }
    }

    private fun hasNotificationAccess(ctx: Context): Boolean {
        val cn = ComponentName(ctx, H59NotificationListenerService::class.java)
        return if (Build.VERSION.SDK_INT >= 27)
            (ctx.getSystemService(NotificationManager::class.java)
                ?.isNotificationListenerAccessGranted(cn) == true)
        else Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners")
                ?.split(':')?.contains(cn.flattenToString()) == true
    }

    // ActivityAware: store Activity in onAttachedToActivity, clear in onDetachedFromActivity.
}
```

Register it by editing `android/app/src/main/kotlin/com/h59/h59/MainActivity.kt`:

```kotlin
package com.h59.h59

import com.h59.h59.push.NotificationPushPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(NotificationPushPlugin())
    }
}
```

`ListenerState.connected` is a small `@Volatile var` set in `onListenerConnected` /
`onListenerDisconnected`. (H)

---

## 7. Runtime permission flow

| Step | Who | Action |
|---|---|---|
| 1 | Dart | On first relevant screen, call `PushApi.status()` (MethodChannel `getStatus`). Show current state; do **not** prompt yet. |
| 2 | Dart (onboarding step 2 / Settings row tap) | Explain in plain language, then `PushApi.openNotificationAccessSettings()`. This is a *special access* setting, not a runtime permission; only the user can toggle it. |
| 3 | Dart | Use `WidgetsBindingObserver` in `_H59AppState` (`lib/main.dart:26`) to call `store.refreshPushStatus()` on `AppLifecycleState.resumed`, because returning from Settings does not otherwise notify Dart. |
| 4 | Dart | Request runtime permissions with the already-installed `permission_handler`: `Permission.phone.request()` (READ_PHONE_STATE), `Permission.sms.request()` (SEND_SMS + RECEIVE_SMS as declared), `Permission.notification.request()` on API 33+ if we post HR alerts/FGS. Request in a user gesture, one group at a time. |
| 5 | Dart | If permanently denied → show a Cupertino dialog with "Open Settings" (`openAppSettings()`). |
| 6 | Native | On `READ_PHONE_STATE` grant, `CallMonitor.start()` registers/re-reads state; on notification-access grant, the system binds the listener automatically (no `startService`). |
| 7 | Native | If grant is later revoked, `onListenerDisconnected` fires; `getStatus` must report `notificationAccess=false` on next resume. |

Do **not** request `READ_CALL_LOG`, `READ_SMS`, `ANSWER_PHONE_CALLS`, or
`ACCESS_NOTIFICATION_POLICY` in phase 1 — each increases Play declaration burden with no
haptic benefit. (H)

---

## 8. Dart wrapper and store changes

### 8.1 New `lib/push/notification_push.dart`

```dart
import 'dart:async';
import 'package:flutter/services.dart';

enum PushKind { listener, notification, call, sms }

class PushEvent {
  final PushKind kind;
  final int? type;
  final int ts;
  final String? state;
  final String? source;
  final bool dnd;
  PushEvent.fromMap(Map<Object?, Object?> m)
      : kind = PushKind.values.firstWhere(
            (e) => e.name == m['kind'], orElse: () => PushKind.notification),
        type = m['type'] as int?,
        ts = (m['ts'] as num?)?.toInt() ?? 0,
        state = m['state'] as String?,
        source = m['source'] as String?,
        dnd = m['dnd'] as bool? ?? false;
}

class PushApi {
  static const _m = MethodChannel('com.h59.h59/push');
  static const _e = EventChannel('com.h59.h59/push_events');

  static Stream<PushEvent> get events => _e.receiveBroadcastStream().map(
        (dynamic e) => PushEvent.fromMap(e as Map<Object?, Object?>));

  static Future<Map<Object?, Object?>> status() async =>
      (await _m.invokeMethod('getStatus')) as Map<Object?, Object?>;

  static Future<bool> openNotificationAccessSettings() async =>
      (await _m.invokeMethod('openNotificationAccessSettings')) as bool;

  static Future<void> setCategoryEnabled(int type, bool enabled) =>
      _m.invokeMethod('setCategoryEnabled', {'type': type, 'enabled': enabled});

  static Future<void> sendQuickReply(String number, String text) =>
      _m.invokeMethod('sendQuickReply', {'number': number, 'text': text});
}
```

Keep a **single** subscription, created in `AppStore`, cancelled in `dispose()`. (H)

### 8.2 `lib/store.dart`

Add fields/getters/mutators alongside the existing ones (lines 20-46, 103-108):

```dart
bool _notificationAccess = false;
bool _phoneGranted = false;
bool _smsGranted = false;
bool _listenerConnected = false;
PushEvent? _lastPush;
final List<String> _quickReplies = ['On my way', 'Running, call you later', 'Okay'];
final Set<int> _enabledCategories = {0, 1, 2, 3, 5, 6, 0x0e};

Future<void> initPush() async {
  await refreshPushStatus();
  _pushSub = PushApi.events.listen((e) {
    _lastPush = e;
    _emit();
  });
}

Future<void> refreshPushStatus() async {
  final s = await PushApi.status();
  _notificationAccess = s['notificationAccess'] == true;
  _phoneGranted = s['phoneGranted'] == true;
  _smsGranted = s['smsGranted'] == true;
  _listenerConnected = s['listenerConnected'] == true;
  _emit();
}

Future<void> toggleCategory(int type, bool enabled) async {
  if (enabled) _enabledCategories.add(type); else _enabledCategories.remove(type);
  await PushApi.setCategoryEnabled(type, enabled);
  _emit();
}
```

Also cancel `_pushSub` in `dispose()` (line 139). (H)

### 8.3 `lib/onboarding.dart`

Step index 1 (`_steps`, lines 26-33) is the permission step. Pass an action widget into
`_OnboardingPage` and render it below the body text:

```dart
if (step.title == 'A few permissions') ...<Widget>[
  const SizedBox(height: IosSpace.md),
  CupertinoButton.filled(
    onPressed: () async {
      await PushApi.openNotificationAccessSettings();
      await widget.store.refreshPushStatus();
    },
    child: const Text('Turn on notification access'),
  ),
  const SizedBox(height: IosSpace.xs),
  Text(widget.store.notificationAccess
      ? 'Enabled — the band can buzz for your alerts'
      : 'Optional. Text is never read or sent.',
      style: IosType.footnote.copyWith(color: IosColor.secondary(context))),
]
```

Keep "Not now"/"Skip" behaviour intact — notification access stays optional. (H)

### 8.4 `lib/screens.dart`

Extend the `Notifications` `IosSection` (lines 824-834). Proposed rows, using the existing
`IosRow` / `_switchRow` helpers:

- `Notification access` — value `On` / `Not enabled`, chevron, `onTap:
  PushApi.openNotificationAccessSettings()` + `refreshPushStatus()`.
- `Phone calls` — subtitle `Buzz on incoming calls`, value `On`/`Needs permission`; row to
  request `Permission.phone`.
- `Text messages` — same for `Permission.sms`.
- `App notifications` — subtitle `Calls · SMS · WhatsApp · other`; opens a new
  `PushCategoriesScreen` (simple `CupertinoPageScaffold` with `_switchRow` per `PushTypes`).
- `Quick replies` — subtitle `3 saved replies`, chevron → editable list; default texts above.
  Wire to `PushApi.sendQuickReply(number, text)` from the last caller (in-memory only).
- `Quiet hours on band` — existing `store.quietHours` switch, additionally call
  `DndReq.getWriteInstance(...)` through a MethodChannel method once the AAR is wired.
- Keep `Reminders` and `Quiet hours` rows; the privacy note in the `Privacy` section stays.

Also update the capability list on the Band screen (`lib/screens.dart:713-720`) to show
`notification / call reminder / SMS quick reply` as On/Off based on cached
`DeviceSupportFunctionRsp` flags once BLE is ported. (M)

---

## 9. Implementation order (do not reorder)

1. **Phase 0 — research sign-off (this doc).** Confirm AAR integration path; confirm the
   `ICommandResponse<T>` signature with `javap`. **Confidence H/M.**
2. **Phase 1 — native capture, no hardware dependency.**
   Add the Kotlin files in §6, the manifest entries in §5, and the plugin registration.
   Run `flutter build apk --debug`; verify in Logcat that `H59NotificationListenerService`
   appears under `adb shell dumpsys notification_listener` and that posting a test
   notification from another app produces an EventChannel event. Bridge is NoOp, so no band
   buzz yet. **H/M.**
3. **Phase 2 — Dart wiring.** Add `lib/push/notification_push.dart`, `AppStore` fields,
   lifecycle observer in `lib/main.dart`, Settings rows and onboarding button. Verify UI
   statuses and event mirror. **H.**
4. **Phase 3 — permission UX.** Add `permission_handler` requests for phone/SMS/notification,
   denial/permanent-denial dialogs, and recheck on resume. Test on the S25 with a fresh
   install and with permission revoked mid-session. **H/M.**
5. **Phase 4 — BLE bridge.** Copy AAR to `android/app/libs/`, add `implementation(files(...))`
   in `android/app/build.gradle.kts`, implement `QrBandHapticBridge`, and set it as
   `BandHaptics.impl` after `DeviceSupportFunctionRsp` read. Apply ANCS switches from
   Settings; map `quietHours` to `DndReq`. **M** (needs firmware confirmation).
6. **Phase 5 — parity extras.** Custom vibration patterns via
   `NotificationEventNotifyReq.getCustomVibrationInstance(...)`, quick-reply texts,
   `TYPE_PHONE_ACTION` on band touch gestures from `PhoneNotifyRsp`. **L/M.**
7. **Phase 6 — Play/store readiness.** Permissions Declaration Form for `READ_PHONE_STATE`,
   `RECEIVE_SMS`, `SEND_SMS` (and FGS `specialUse` if used); Data Safety form; privacy policy;
   reviewer demo video. **H.**

---

## 10. Acceptance criteria (real device, S25)

1. With notification access off: no events, no haptics; Settings shows "Not enabled".
2. Grant access in Settings → return to app → status flips to On without restart (lifecycle
   refresh works).
3. Send a WhatsApp/SMS/Telegram message from a second phone while our app is **force-stopped
   background but process alive via listener**: band buzzes; Dart log (once app reopened)
   shows metadata-only event; **no text appears in logcat or in the EventChannel payload**.
4. Incoming call: one buzz on RINGING, no duplicate from the notification listener (ongoing
   notifications filtered); OFFHOOK does not re-buzz; IDLE emits action once.
5. Android DND on (Do not disturb): metadata event recorded, **no** band buzz.
6. Quick reply from the band's saved text sends via `SmsManager` and appears in the default
   SMS app's sent folder; no text is pushed to the band.
7. Reboot: listener rebinds automatically (access still granted), band still buzzes without
   opening the app.
8. Disable notification access: listener disconnects within seconds, no further haptics.

---

## 11. Android 13 / 14 / 15 / 16 risks that can break this

| Risk | Details | Mitigation | Conf. |
|---|---|---|---|
| **POST_NOTIFICATIONS (API 33+)** | Runtime permission for our own notifications including FGS. Denial does **not** disable listener access. FGS notification still exists but is not shown in the drawer; users can stop FGS from Task Manager. | Request in context; never conflate with notification access. Prefer no FGS at all. | H |
| **FGS type required (Android 14 / API 34)** | Any foreground service must declare `android:foregroundServiceType` and matching permission; `specialUse` requires a `<property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE">` and Play justification. `NotificationListenerService` itself is system-bound and does **not** need FGS. | Avoid an FGS; if a package forces one, use `specialUse` with an honest justification. | H |
| **API 34 receiver flags** | Dynamically registered receivers with intent filters must pass `RECEIVER_EXPORTED` or `RECEIVER_NOT_EXPORTED`. | Use manifest receivers as designed; if you add dynamic ones, use `ContextCompat.RECEIVER_NOT_EXPORTED`. | H |
| **Android 12+ / API 31 call APIs** | `PhoneStateListener` and `TelephonyManager.getCallState()` deprecated at 31; `TelephonyCallback.CallStateListener` is preferred but must be registered and requires `READ_PHONE_STATE`. `PHONE_STATE` broadcast still exists on Android 16. | Keep manifest receiver as the primary path; optionally add `TelephonyCallback` with state-level dedupe. | H |
| **Answer/reject from band** | `acceptRingingCall()` / `endCall()` deprecated at 29; Google directs wearable companions to `InCallService` + `MANAGE_ONGOING_CALLS` + `CompanionDeviceManager` association. Without those, band-side answer/reject is not achievable by a normal third-party app. | Mark as **partial parity**; degrade to launching dialer / phone notification. | H/M |
| **SMS** | `SMS_RECEIVED` is non-abortable and delivered to all apps with `RECEIVE_SMS`, but SMS containing an SMS-retriever hash is withheld from non-exempt apps for 3 h; OEM SMS apps may suppress the broadcast; `READ_SMS` triggers Play review. | Do not depend on retriever-hash SMS; keep `READ_SMS` undeclared; test Samsung Messages. | H/M |
| **Notification listener restrictions** | System ignores listeners in **work profiles**; no listener binding on low-RAM devices at API ≤28; DPC can block work-profile notifications. Callbacks are main-thread from API 24. | Document as a known limitation; don't promise work-profile support. | H |
| **Android 15/16 FGS launch limits** | Background FGS start restrictions; FGS notifications dismissible by users; OEM battery managers can kill the process. | No FGS in the design; instruct users to exempt H59 from One UI battery optimisation if events stop. | M |
| **API 16 notification changes** | New listener constants/reasons (e.g. `REASON_BUNDLE_DISMISSED` in 36.1), conversation channel APIs; no change to the grant/bind model found. `default_filter_types` still applies. | Keep filtering defensive; ignore unknown reasons. | H/M |
| **OEM (Samsung One UI)** | "Notification access" page naming and per-app toggles differ; Secure Folder / private mode notifications are isolated; aggressive sleeping-app policies. | Use `ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS` on API 30+; validation checklist §10 on the actual S25. | M |
| **Play policy** | Notification access is a restricted, reviewed permission class; `READ_PHONE_STATE`, `RECEIVE_SMS`, `SEND_SMS` need the Permissions Declaration Form (core-functionality justification + often a demo video). Play also requires a privacy policy and accurate Data Safety disclosure. | Complete Phase 6 before release; never transmit notification text — this is both a product promise and the strongest review argument. | H |

---

## 12. Open items to resolve during implementation

1. Confirm exact `ICommandResponse<T>` / `CommandHandle.executeReqCmd` signature against the
   chosen AAR version (`javap -classpath ... com.oudmon.ble.base.communication.CommandHandle`).
   (M)
2. Confirm the S25 firmware actually supports `supportNotification` / `supportCallReminder`
   flags and which vibration patterns are accepted; H59 is screenless, so verify
   `deviceNoScreen` is set. (L)
3. Decide whether `TYPE_PHONE_ACTION` (0x04) is "call ended", "reject", or a generic band
   action on this firmware — the SDK guide only names it "incoming call to answer or hang
   up". (L)
4. Decide quick-reply UX: editing saved texts in Settings vs. fixed list. QWatch exposes
   `action_smsquicktext`; the sample AAR has `MessagePushBean` but no quick-reply manager, so
   this is app-side. (M)
5. iOS parity is not achievable with `NotificationListenerService`; if required, scope a
   separate CallKit-only feature using `call_state_handler` / `actual_phone_state`. (H)

---

## Appendix A — evidence commands used

```powershell
# AAR inventory and API signatures
jar tf "C:\Users\krish\AppData\Local\Temp\vendor\aar\classes.jar"
javap -classpath classes.jar -p com.oudmon.ble.base.util.MessPushUtil
javap -classpath classes.jar -c -p com.oudmon.ble.base.util.MessPushUtil
javap -classpath classes.jar -p com.oudmon.ble.base.communication.req.PushMsgUintReq
javap -classpath classes.jar -p com.oudmon.ble.base.communication.req.SetANCSReq
javap -classpath classes.jar -p com.oudmon.ble.base.communication.rsp.DeviceSupportFunctionRsp
javap -classpath classes.jar -p com.oudmon.ble.base.communication.req.NotificationEventNotifyReq

# Vendor sample source (read-only extraction)
Expand-Archive / [System.IO.Compression.ZipFile]::ExtractToDirectory(
  "C:\Users\krish\Downloads\band\SDKSample.zip",
  "C:\Users\krish\AppData\Local\Temp\opencode\sdksample")
# -> app/src/main/java/com/qcwireless/sdksample/service/MyNotificationService.kt
# -> app/src/main/java/com/qcwireless/sdksample/activity/NotificationSettingActivity.kt
# -> app/src/main/AndroidManifest.xml
```

## Appendix B — reference URLs checked (2026-08 .. 2026-11 snapshots)

- `https://developer.android.com/reference/android/service/notification/NotificationListenerService`
- `https://developer.android.com/reference/android/app/NotificationManager#isNotificationListenerAccessGranted(android.content.ComponentName)`
- `https://developer.android.com/reference/android/provider/Settings#ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS`
- `https://developer.android.com/reference/android/telephony/TelephonyManager`, `TelephonyCallback.CallStateListener`
- `https://developer.android.com/reference/android/provider/Telephony`, `Telephony.Sms.Intents`, `Telephony.Sms`
- `https://developer.android.com/guide/components/fg-service-types`, `.../changes/fgs-types-required`
- `https://developer.android.com/develop/ui/compose/notifications/notification-permission`
- `https://developer.android.com/guide/topics/permissions/default-handlers`
- `https://support.google.com/googleplay/android-developer/answer/9214102` (Permissions Declaration Form)
- `https://pub.dev/packages/notification_listener_service`, `flutter_notification_listener`, `flutter_notification_listener_plus`, `phone_state`, `call_state_handler`
