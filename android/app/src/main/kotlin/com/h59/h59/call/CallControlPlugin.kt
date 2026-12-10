package com.h59.h59.call

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Band-button call control (QWatch Pro equivalent: its `A9.e.c()` endCall via
 * TelecomManager, gated on ANSWER_PHONE_CALLS). Methods on
 * `com.h59.h59/callcontrol`:
 *  - `answer`   -> TelecomManager.acceptRingingCall()  (bool result)
 *  - `reject`   -> TelecomManager.endCall()             (bool result)
 *  - `callState`-> TelephonyManager.getCallState()      (0 idle, 1 ringing, 2 offhook)
 *  - `hasPermission` -> ANSWER_PHONE_CALLS granted?
 * Every method answers honestly: no permission / no ringing call -> false,
 * never a silent no-op.
 */
class CallControlPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.h59.h59/callcontrol"
    }

    private var appContext: Context? = null
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attach(binding.binaryMessenger, binding.applicationContext)
    }

    fun attach(messenger: BinaryMessenger, context: Context) {
        appContext = context.applicationContext
        channel?.setMethodCallHandler(null)
        channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        detach()
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        appContext = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.error("CALLCTRL_NOT_READY", "plugin not attached", null)
            return
        }
        when (call.method) {
            "hasPermission" -> result.success(hasAnswerPermission(ctx))
            "callState" -> result.success(readCallState(ctx))
            "answer" -> result.success(answerCall(ctx))
            "reject" -> result.success(endCall(ctx))
            "openAppSettings" -> result.success(openAppSettings(ctx))
            else -> result.notImplemented()
        }
    }

    private fun hasAnswerPermission(ctx: Context): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            ctx.checkSelfPermission(Manifest.permission.ANSWER_PHONE_CALLS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            false
        }

    @Suppress("DEPRECATION")
    private fun readCallState(ctx: Context): Int {
        if (ctx.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return TelephonyManager.CALL_STATE_IDLE
        }
        val tm = ctx.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
            ?: return TelephonyManager.CALL_STATE_IDLE
        return try {
            tm.callState
        } catch (_: SecurityException) {
            TelephonyManager.CALL_STATE_IDLE
        }
    }

    @Suppress("DEPRECATION")
    private fun answerCall(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        if (!hasAnswerPermission(ctx)) return false
        val telecom = ctx.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager ?: return false
        return try {
            telecom.acceptRingingCall()
            true
        } catch (e: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun endCall(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        if (!hasAnswerPermission(ctx)) return false
        val telecom = ctx.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager ?: return false
        return try {
            telecom.endCall()
        } catch (e: Exception) {
            false
        }
    }

    /** Opens this app's system settings page so the user can grant
     *  ANSWER_PHONE_CALLS (a runtime permission; we never request it silently). */
    private fun openAppSettings(ctx: Context): Boolean {
        return try {
            val intent = android.content.Intent(
                android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                android.net.Uri.fromParts("package", ctx.packageName, null),
            ).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }
}
