package com.h59.h59.gps

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** True when either coarse or fine location is granted. No runtime request is made
 * here: a denial is reported to Dart, which fails closed instead of inventing fixes. */
internal fun hasGpsLocationPermission(context: Context): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
    val granted = PackageManager.PERMISSION_GRANTED
    return context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == granted ||
        context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == granted
}

/**
 * Dart bridge: MethodChannel `com.h59.h59/gps` (start / stop / isRunning) and
 * EventChannel `com.h59.h59/gps_events` (real Location fixes only).
 *
 * The service owns the location listener and a partial WakeLock; this plugin only
 * forwards commands and hands the service an EventSink while Dart is listening.
 */
class GpsPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "com.h59.h59/gps"
        const val EVENT_CHANNEL = "com.h59.h59/gps_events"

        const val ERROR_PERMISSION_DENIED = "PERMISSION_DENIED"
        const val ERROR_PERMISSION_REQUESTED = "PERMISSION_REQUESTED"
        const val ERROR_NOTIFICATION_DENIED = "NOTIFICATION_PERMISSION_DENIED"
        private const val REQUEST_CODE_GPS = 4301
        const val ERROR_START_FAILED = "START_FAILED"

        /** Non-null only between onListen and onCancel. The service reads this directly
         * so a sticky service restart does not lose a still-attached Dart listener. */
        @Volatile
        var eventSink: EventChannel.EventSink? = null
    }

    private var appContext: Context? = null
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attach(binding.binaryMessenger, binding.applicationContext)
    }

    /** Explicit registration from MainActivity, which supplies the host Activity
     * so `requestPermissions` can show the system dialog. */
    fun attach(messenger: BinaryMessenger, context: Context, hostActivity: Activity) {
        activity = hostActivity
        attach(messenger, context)
    }

    private fun attach(messenger: BinaryMessenger, context: Context) {
        appContext = context.applicationContext
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = null
        eventSink = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    /** Shows the system permission dialog from the host Activity. Returns false
     * when no Activity is attached, in which case Dart gets honest DENIED. */
    private fun request(vararg permissions: String): Boolean {
        val a = activity ?: return false
        if (permissions.isEmpty()) return false
        a.requestPermissions(permissions, REQUEST_CODE_GPS)
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.error("NO_CONTEXT", "GPS plugin not attached", null)
            return
        }
        when (call.method) {
            "isRunning" -> result.success(GpsForegroundService.active)
            "start" -> {
                if (!hasGpsLocationPermission(ctx)) {
                    val perms = mutableListOf<String>()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        perms.add(Manifest.permission.ACCESS_FINE_LOCATION)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        perms.add(Manifest.permission.POST_NOTIFICATIONS)
                    }
                    if (request(*perms.toTypedArray())) {
                        result.error(
                            ERROR_PERMISSION_REQUESTED,
                            "Grant the shown permissions, then tap Start again",
                            null,
                        )
                    } else {
                        result.error(
                            ERROR_PERMISSION_DENIED,
                            "Location permission not granted; nothing started",
                            null,
                        )
                    }
                    return
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    if (request(Manifest.permission.POST_NOTIFICATIONS)) {
                        result.error(
                            ERROR_PERMISSION_REQUESTED,
                            "Grant notification permission, then tap Start again",
                            null,
                        )
                    } else {
                        result.error(
                            ERROR_NOTIFICATION_DENIED,
                            "POST_NOTIFICATIONS not granted; a foreground service needs a visible notification",
                            null,
                        )
                    }
                    return
                }
                try {
                    val intent = Intent(ctx, GpsForegroundService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        ctx.startForegroundService(intent)
                    } else {
                        @Suppress("DEPRECATION")
                        ctx.startService(intent)
                    }
                    // Start requested, not yet confirmed: isRunning reports the service's
                    // own state once onCreate/onStartCommand have executed.
                    result.success(true)
                } catch (e: Exception) {
                    result.error(ERROR_START_FAILED, e.message, null)
                }
            }
            "stop" -> {
                ctx.stopService(Intent(ctx, GpsForegroundService::class.java))
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
}
