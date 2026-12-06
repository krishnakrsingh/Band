package com.h59.h59.push

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.LruCache

class H59NotificationListenerService : NotificationListenerService() {
    /** key -> postTime, for debouncing reposts/updates. Contains no notification content. */
    private val recent = object : LruCache<String, Long>(64) {}

    override fun onCreate() {
        super.onCreate()
        // Keep call detection alive for as long as the listener is bound.
        CallMonitor.start(applicationContext)
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        PushState.connected = true
        PushEventBus.emit(
            mapOf("kind" to "listener", "state" to "connected", "ts" to System.currentTimeMillis())
        )
    }

    override fun onListenerDisconnected() {
        PushState.connected = false
        PushEventBus.emit(
            mapOf("kind" to "listener", "state" to "disconnected", "ts" to System.currentTimeMillis())
        )
        super.onListenerDisconnected()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        super.onNotificationPosted(sbn)
        if (sbn.packageName == packageName) return // ignore our own
        if ((sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        if (sbn.isOngoing) return // incoming calls are handled by CallMonitor

        // DND: record metadata for the UI, but do not buzz the band.
        val dnd = (getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
            ?.let { it.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL }
            ?: false

        val key = sbn.key ?: (sbn.packageName + ":" + sbn.id)
        val stamp = sbn.postTime
        synchronized(recent) {
            val last = recent.get(key)
            if (last != null && stamp - last < 1_000L) return // debounce reposts/updates
            recent.put(key, stamp)
        }

        // Package name is resolved on-device only; it is never emitted or transmitted.
        val type = PackageTypeMapper.map(sbn.packageName)
        if (!CategoryPrefs.isEnabled(this, type)) return

        // PRIVACY: no title / body / ticker / extras / package name is read here.
        PushEventBus.emit(
            mapOf(
                "kind" to "notification",
                "type" to type,
                "source" to PushTypes.label(type),
                "ts" to stamp,
                "dnd" to dnd,
                // The Dart side sends the buzz over our own BLE link; this flag
                // carries the master-switch / DND decision made here.
                "buzz" to (!dnd && PushState.enabled),
            )
        )
    }
}
