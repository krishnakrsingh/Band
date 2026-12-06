package com.h59.h59.call

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat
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

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attach(binding.binaryMessenger, binding.applicationContext)
    }

    fun attach(messenger: BinaryMessenger, context: Context) {
        appContext = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.error("CALLCTRL_NOT_READY", "plugin not attached", null)
            return
        }
        when (call.method) {
            "hasPermission" -> result.success(
                ContextCompat.checkSelfPermission(ctx, Manifest.permission.ANSWER_PHONE_CALLS) ==
                    PackageManager.PERMISSION_GRANTED
            )
            "callState" -> {
                val tm = ctx.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                result.success(tm?.callState ?: TelephonyManager.CALL_STATE_IDLE)
            }
            "answer" -> result.success(answerCall(ctx))
            "reject" -> result.success(endCall(ctx))
            "openAppSettings" -> result.success(openAppSettings(ctx))
            else -> result.notImplemented()
        }
    }

    private fun hasAnswerPermission(ctx: Context): Boolean =
        ContextCompat.checkSelfPermission(ctx, Manifest.permission.ANSWER_PHONE_CALLS) ==
            PackageManager.PERMISSION_GRANTED

    private fun answerCall(ctx: Context): Boolean {
        if (!hasAnswerPermission(ctx)) return false
        val telecom = ctx.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager ?: return false
        return try {
            telecom.acceptRingingCall()
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun endCall(ctx: Context): Boolean {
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
