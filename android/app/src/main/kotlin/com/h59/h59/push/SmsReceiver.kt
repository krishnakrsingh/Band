package com.h59.h59.push

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!intent.hasExtra("pdus")) return

        // Deliberately do NOT call getMessagesFromIntent(): no SMS text ever enters
        // our process memory. The "pdus" extra alone proves an SMS arrived (plan §2.6).
        if (!CategoryPrefs.isEnabled(context, PushTypes.SMS)) return
        PushEventBus.emit(
            mapOf(
                "kind" to "sms",
                "type" to PushTypes.SMS,
                "ts" to System.currentTimeMillis(),
                "buzz" to PushState.enabled,
            )
        )
    }
}
