package com.h59.h59.push

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.notification.NotificationListenerService

/** Rebinds the listener after reboot (only if the user previously granted access). */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return // requestRebind is API 24+
        val cn = ComponentName(context.applicationContext, H59NotificationListenerService::class.java)
        try {
            NotificationListenerService.requestRebind(cn)
        } catch (t: Throwable) {
            // Access not granted or system refused — nothing to do.
        }
    }
}
