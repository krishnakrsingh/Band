package com.h59.h59.push

import android.content.Context
import android.telephony.TelephonyManager

object CallMonitor {
    @Volatile
    private var last: Int = TelephonyManager.CALL_STATE_IDLE

    fun start(context: Context) {
        if (!PushPermissions.phone(context)) return
        val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager ?: return
        try {
            @Suppress("DEPRECATION")
            onState(context.applicationContext, tm.callState)
        } catch (_: SecurityException) {
        }
    }

    @Synchronized
    fun onState(context: Context, state: Int) {
        if (state == last) return
        val previous = last
        last = state
        val label = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "ringing"
            TelephonyManager.CALL_STATE_OFFHOOK -> "offhook"
            else -> "idle"
        }
        // PRIVACY: no EXTRA_INCOMING_NUMBER is ever read (that needs READ_CALL_LOG).
        val buzzType = when (state) {
            TelephonyManager.CALL_STATE_RINGING ->
                if (CategoryPrefs.isEnabled(context, PushTypes.CALL)) PushTypes.CALL else null
            TelephonyManager.CALL_STATE_IDLE ->
                if (previous != TelephonyManager.CALL_STATE_IDLE) PushTypes.PHONE_ACTION
                else null
            else -> null
        }
        PushEventBus.emit(
            mapOf(
                "kind" to "call",
                "state" to label,
                "ts" to System.currentTimeMillis(),
                "type" to buzzType,
                "buzz" to (buzzType != null && PushState.enabled),
            )
        )
    }
}
