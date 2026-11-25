package com.h59.h59.push

import android.content.Context
import android.telephony.TelephonyManager

object CallMonitor {
    @Volatile
    private var last: Int = TelephonyManager.CALL_STATE_IDLE

    fun start(context: Context) {
        if (!PushPermissions.phone(context)) return
        val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager ?: return
        @Suppress("DEPRECATION")
        onState(context.applicationContext, tm.callState)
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
        // PRIVACY: no EXTRA_INCOMING_NUMBER is ever read (that needs READ_CALL_LOG).
        PushEventBus.emit(
            mapOf("kind" to "call", "state" to label, "ts" to System.currentTimeMillis())
        )
        when (state) {
            TelephonyManager.CALL_STATE_RINGING ->
                if (CategoryPrefs.isEnabled(context, PushTypes.CALL)) {
                    PushHaptics.buzz(PushTypes.CALL)
                }
            TelephonyManager.CALL_STATE_IDLE ->
                if (previous != TelephonyManager.CALL_STATE_IDLE) {
                    PushHaptics.buzz(PushTypes.PHONE_ACTION)
                }
        }
    }
}
