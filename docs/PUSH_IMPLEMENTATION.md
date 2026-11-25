# Push bridge implementation report

Implements Phase 1 / Phase 2 (native capture + Dart mirror) of
`docs/NOTIFICATION_PUSH_PLAN.md`. The band haptic bridge itself stays `NoOp`
because the vendor BLE AAR transport is not ported yet (plan §4c / §9 Phase 4).

## Files changed / created

Owned files only:

| File | Change |
|---|---|
| `android/app/src/main/AndroidManifest.xml` | Added the permissions, `<uses-feature android.hardware.telephony>`, listener service, phone/SMS/boot receivers and the `SMS_DELIVER` `<queries>` entry from plan §5. |
| `android/app/src/main/kotlin/com/h59/h59/MainActivity.kt` | Registers `NotificationPushPlugin` on the Flutter engine (idempotent via `plugins.has(...)`). |
| `android/app/src/main/kotlin/com/h59/h59/push/PushTypes.kt` | New. Type bytes + on-device package→type mapper + non-identifying category labels. |
| `android/app/src/main/kotlin/com/h59/h59/push/PushEventBus.kt` | New. Bounded (128) metadata-only EventChannel fan-out with pending queue. |
| `android/app/src/main/kotlin/com/h59/h59/push/PushState.kt` | New. `enabled` / `connected` volatile flags. |
| `android/app/src/main/kotlin/com/h59/h59/push/PushPermissions.kt` | New. SDK-safe permission checks without an androidx.core dependency. |
| `android/app/src/main/kotlin/com/h59/h59/push/CategoryPrefs.kt` | New. Per-category SharedPreferences switches. |
| `android/app/src/main/kotlin/com/h59/h59/push/BandHapticBridge.kt` | New. Constant payload, bridge interface, `NoOp` impl, single `PushHaptics.buzz()` funnel, commented Phase-4 AAR impl. |
| `android/app/src/main/kotlin/com/h59/h59/push/H59NotificationListenerService.kt` | New. Listener with group/ongoing/self/debounce/DND filtering. |
| `android/app/src/main/kotlin/com/h59/h59/push/CallMonitor.kt` | New. Ringing/offhook/idle state machine, buzz once on RINGING. |
| `android/app/src/main/kotlin/com/h59/h59/push/XPhoneStateReceiver.kt` | New. Manifest `PHONE_STATE` receiver. |
| `android/app/src/main/kotlin/com/h59/h59/push/SmsReceiver.kt` | New. `SMS_RECEIVED` receiver, checks only `"pdus"` presence. |
| `android/app/src/main/kotlin/com/h59/h59/push/BootReceiver.kt` | New. `requestRebind` after reboot (API 24+ guarded). |
| `android/app/src/main/kotlin/com/h59/h59/push/NotificationPushPlugin.kt` | New. MethodChannel + EventChannel + ActivityAware. |
| `lib/push.dart` | New. `PushType`, `PushEvent`, `PushStatus`, `PushApi` with graceful non-Android no-ops. |
| `docs/PUSH_IMPLEMENTATION.md` | New. This report. |

No other files were touched (`main.dart`, `store.dart`, `screens.dart`, `ui.dart`,
`ble.dart`, `protocol.dart`, `ai.dart`, `pubspec.yaml`, `res/**` are untouched).

## Privacy enforcement (bytecode level)

* `HapticPayload.VALUE` is the single compile-time constant `"h59"`.
* `PushHaptics.buzz(type)` is the **only** call site of `BandHaptics.impl.push(...)`,
  and it always passes that constant. No caller-supplied `String` exists in the
  call graph. `NoOpBandHapticBridge.push()` additionally runs
  `require(payload == HapticPayload.VALUE)` so any future implementation is
  forced to keep the invariant.
* The listener reads no `tickerText`, extras, title or body. The package name is
  used only for the on-device `PackageTypeMapper` lookup; the event emitted to
  Dart carries `source = PushTypes.label(type)` (e.g. `whatsapp`), never the raw
  package name.
* The SMS receiver never calls `getMessagesFromIntent()` — it only checks
  `intent.hasExtra("pdus")`, so no message text enters process memory.
* The call receiver never reads `EXTRA_INCOMING_NUMBER`; no `READ_CALL_LOG`.
* Events are metadata only: `kind`, `type`, `source`, `ts`, `dnd`, `state`.

## Channels and methods

* `MethodChannel('com.h59.h59/push')`: `start`, `stop`, `hasNotificationAccess`,
  `openNotificationSettings`, plus plan methods `getStatus`,
  `openNotificationAccessSettings`, `setCategoryEnabled`, `sendQuickReply`.
* `EventChannel('com.h59.h59/push_events')`: metadata `PushEvent` stream.

Two distinct channel names are required: a `MethodChannel` and an `EventChannel`
cannot share one name on the same binary messenger (the second handler would
replace the first). `com.h59.h59/push` is the method channel as specified;
`push_events` is its event companion from the plan.

## Deviations / constraints

* The service label is a literal `android:label="H59 band notifications"` instead
  of `@string/notification_access_label`, because `res/values/strings.xml` is not
  in the owned-file set. Functionally identical; change to the string resource
  when that file becomes editable.
* `source` is a category label rather than the raw package name, to satisfy the
  "never package name" rule more strictly than the plan's example.
* `start()` / `stop()` toggle a master haptic switch (plus initial call-state
  refresh on start); metadata mirroring continues while stopped.
* SMS feasibility: feasible. `SMS_RECEIVED` is non-abortable and delivered to
  apps declaring `RECEIVE_SMS` on all current Android versions, including 13+;
  the Android 13+ restriction applies to *reading* SMS, which we do not do.
  The runtime grant must still be requested from Dart (`Permission.sms`) — that
  UI lives in files I do not own, so it is not wired here.
* Answer/reject from the band is out of scope (plan §3 / §11): requires
  `InCallService` + `MANAGE_ONGOING_CALLS` + companion association.

## Verification

* `flutter analyze` (with `C:\src\flutter\bin` on PATH): **no issues in any owned
  file**. It reports one pre-existing warning outside my scope:
  `warning - The value of the field '_sppTx' isn't used - lib/ble.dart:198:28 -
  unused_field`. Exit code 1 is due to that warning only.
* `flutter build apk --debug`: succeeded (`build\app\outputs\flutter-apk\app-debug.apk`),
  confirming all new Kotlin compiles. This required a temporary, reverted patch
  to a cached third-party dependency:
  `permission_handler_android-14.1.1/android/build.gradle.kts` uses a
  `kotlin { compilerOptions { ... } }` block without applying the Kotlin Android
  plugin, and requests `compileSdk = 37` while this machine only has platform 36
  installed. Both failures are pre-existing and unrelated to this change. The
  cached file was restored byte-for-byte afterwards (verified: `compileSdk = 37`,
  no temporary patches). An unpatched build in this environment will still fail
  at that dependency until SDK 37 is installed / the dependency is fixed.
