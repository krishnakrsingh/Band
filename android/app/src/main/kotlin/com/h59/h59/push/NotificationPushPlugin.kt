package com.h59.h59.push

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.telephony.PhoneNumberUtils
import android.telephony.SmsManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/** MethodChannel + EventChannel bridge. Methods: start, stop, hasNotificationAccess,
 * openNotificationSettings (plus the plan's getStatus / setCategoryEnabled / sendQuickReply). */
class NotificationPushPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware {

    companion object {
        const val METHOD_CHANNEL = "com.h59.h59/push"
        const val EVENT_CHANNEL = "com.h59.h59/push_events"
        private const val REQUEST_PHONE_PERMS = 4211
    }

    private var appContext: Context? = null
    private var activityRef: WeakReference<Activity>? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attach(binding.binaryMessenger, binding.applicationContext)
    }

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null

    /** Also allows manual registration from MainActivity without the plugin registry. */
    fun attach(messenger: BinaryMessenger, context: Context) {
        appContext = context.applicationContext
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL).also { it.setMethodCallHandler(this) }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL).also { it.setStreamHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        PushEventBus.detach()
        appContext = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityRef = WeakReference(binding.activity)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityRef = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityRef = WeakReference(binding.activity)
    }

    override fun onDetachedFromActivity() {
        activityRef = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        if (events != null) PushEventBus.attach(events) else PushEventBus.detach()
    }

    override fun onCancel(arguments: Any?) = PushEventBus.detach()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.error("NO_CONTEXT", "push plugin not attached", null)
            return
        }
        when (call.method) {
            "getStatus" -> result.success(
                mapOf(
                    "notificationAccess" to hasNotificationAccess(ctx),
                    "phoneGranted" to PushPermissions.phone(ctx),
                    "smsGranted" to PushPermissions.receiveSms(ctx),
                    "sendSmsGranted" to PushPermissions.sendSms(ctx),
                    "listenerConnected" to PushState.connected,
                    "enabled" to PushState.enabled,
                )
            )
            "hasNotificationAccess" -> result.success(hasNotificationAccess(ctx))
            "getCategories" -> result.success(
                mapOf(
                    "categories" to mapOf(
                        "0" to CategoryPrefs.isEnabled(ctx, PushTypes.CALL),
                        "1" to CategoryPrefs.isEnabled(ctx, PushTypes.SMS),
                        "2" to CategoryPrefs.isEnabled(ctx, PushTypes.QQ),
                        "3" to CategoryPrefs.isEnabled(ctx, PushTypes.WECHAT),
                        "4" to CategoryPrefs.isEnabled(ctx, PushTypes.PHONE_ACTION),
                        "5" to CategoryPrefs.isEnabled(ctx, PushTypes.FACEBOOK),
                        "6" to CategoryPrefs.isEnabled(ctx, PushTypes.WHATSAPP),
                        "7" to CategoryPrefs.isEnabled(ctx, PushTypes.TWITTER),
                        "8" to CategoryPrefs.isEnabled(ctx, PushTypes.SKYPE),
                        "9" to CategoryPrefs.isEnabled(ctx, PushTypes.LINE),
                        "10" to CategoryPrefs.isEnabled(ctx, PushTypes.LINKEDIN),
                        "11" to CategoryPrefs.isEnabled(ctx, PushTypes.INSTAGRAM),
                        "12" to CategoryPrefs.isEnabled(ctx, PushTypes.TIM),
                        "13" to CategoryPrefs.isEnabled(ctx, PushTypes.SNAPCHAT),
                        "14" to CategoryPrefs.isEnabled(ctx, PushTypes.OTHER),
                    )
                )
            )
            "openNotificationSettings", "openNotificationAccessSettings" ->
                result.success(openNotificationSettings(ctx))
            "requestPhonePermissions" -> result.success(requestPhonePermissions())
            "openAppSettings" -> result.success(openAppSettings(ctx))
            "start" -> {
                PushState.enabled = true
                CallMonitor.start(ctx)
                result.success(true)
            }
            "stop" -> {
                PushState.enabled = false
                result.success(true)
            }
            "setCategoryEnabled" -> {
                val type = (call.argument<Any>("type") as? Number)?.toInt() ?: PushTypes.OTHER
                val enabled = call.argument<Any>("enabled") as? Boolean ?: true
                CategoryPrefs.setEnabled(ctx, type, enabled)
                result.success(null)
            }
            "sendQuickReply" -> {
                val rawNumber = call.argument<String>("number")
                val number = rawNumber?.trim()?.replace(Regex("\\s+"), "")
                val text = call.argument<String>("text")
                if (number.isNullOrBlank() || text.isNullOrBlank()) {
                    result.error("BAD_ARGS", "number and text required", null)
                } else if (!PushPermissions.sendSms(ctx)) {
                    result.error("NO_SEND_SMS", "SEND_SMS not granted", null)
                } else if (!PhoneNumberUtils.isGlobalPhoneNumber(number)) {
                    // Never echo the user-entered number back over the channel.
                    result.error("BAD_NUMBER", "Not a valid phone number", null)
                } else {
                    try {
                        @Suppress("DEPRECATION")
                        val sms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            ctx.getSystemService(SmsManager::class.java)
                        } else {
                            SmsManager.getDefault()
                        }
                        if (sms == null) {
                            result.error("SMS_FAILED", "SmsManager unavailable", null)
                        } else {
                            val parts = sms.divideMessage(text)
                            if (parts.size > 1) {
                                sms.sendMultipartTextMessage(number, null, parts, null, null)
                            } else {
                                sms.sendTextMessage(number, null, text, null, null)
                            }
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        // Some OEM exceptions embed recipient/text fragments.
                        result.error("SMS_FAILED", "Could not send SMS", null)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Ask for the optional call/SMS grants the receivers need. Returns true
     * only when everything was already granted; false means the system dialog
     * was shown (or no activity was available).
     */
    private fun requestPhonePermissions(): Boolean {
        val ctx = appContext ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val wanted = mutableListOf(
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.RECEIVE_SMS,
            Manifest.permission.SEND_SMS,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            wanted += Manifest.permission.ANSWER_PHONE_CALLS
        }
        val missing = wanted.filter {
            ctx.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) return true
        val activity = activityRef?.get() ?: return false
        activity.requestPermissions(missing.toTypedArray(), REQUEST_PHONE_PERMS)
        return false
    }

    /** Android app-details page, for grants the user denied permanently. */
    private fun openAppSettings(ctx: Context): Boolean = try {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.parse("package:${ctx.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        (activityRef?.get() ?: ctx).startActivity(intent)
        true
    } catch (e: Throwable) {
        false
    }

    private fun hasNotificationAccess(ctx: Context): Boolean {
        val cn = ComponentName(ctx, H59NotificationListenerService::class.java)
        // isNotificationListenerAccessGranted was added in API 27 (O_MR1);
        // minSdk is 26, so O would throw NoSuchMethodError on API 26.
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
                ?.isNotificationListenerAccessGranted(cn) == true
        } else {
            @Suppress("DEPRECATION")
            Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners")
                ?.split(':')
                ?.contains(cn.flattenToString()) == true
        }
    }

    private fun openNotificationSettings(ctx: Context): Boolean {
        val cn = ComponentName(ctx, H59NotificationListenerService::class.java)
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, cn.flattenToString())
        } else {
            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            (activityRef?.get() ?: ctx).startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            // Detail page not implemented by this OEM — fall back to the list.
            try {
                ctx.startActivity(
                    Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                true
            } catch (e2: Throwable) {
                false
            }
        } catch (e: Throwable) {
            false
        }
    }
}
