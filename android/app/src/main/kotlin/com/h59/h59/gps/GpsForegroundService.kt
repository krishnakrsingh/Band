package com.h59.h59.gps

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/**
 * Foreground location service. Uses the platform LocationManager (no Gradle
 * dependency) and a partial WakeLock so a run survives screen-off. Updates are
 * callback-driven: there is no polling loop and no timer that runs forever.
 *
 * Only real Location objects are emitted. If permission is revoked or GPS is
 * off, the service emits an EventChannel error and stops itself; it never
 * substitutes a last-known or synthetic coordinate.
 */
class GpsForegroundService : Service() {

    companion object {
        private const val TAG = "GpsForegroundService"
        private const val CHANNEL_ID = "h59_gps_tracking"
        private const val NOTIFICATION_ID = 4210
        private const val MIN_TIME_MS = 1_000L
        private const val MIN_DISTANCE_M = 5f
        private const val WAKE_LOCK_TIMEOUT_MS = 10L * 60 * 1000

        /** Mirrors the live service lifecycle; read by GpsPlugin.isRunning. */
        @Volatile
        var active: Boolean = false
            private set
    }

    private var wakeLock: PowerManager.WakeLock? = null

    private val locationManager: LocationManager by lazy {
        getSystemService(Context.LOCATION_SERVICE) as LocationManager
    }

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            // Re-arm after each fix: the timeout bounds a wake lock held with no fixes.
            acquireWakeLock()
            val sink = GpsPlugin.eventSink ?: return
            val fix = mapOf<String, Any>(
                "lat" to location.latitude,
                "lon" to location.longitude,
                "altitude" to location.altitude,
                "accuracy" to location.accuracy,
                "speed" to location.speed,
                "timestampMs" to location.time,
            )
            try {
                sink.success(fix)
            } catch (t: Throwable) {
                Log.w(TAG, "Dart event sink unavailable; fix dropped", t)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "h59:gps_run")
        wakeLock?.setReferenceCounted(false)
        acquireWakeLock()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            ensureChannel()
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                )
            } else {
                @Suppress("DEPRECATION")
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: SecurityException) {
            // Missing FGS permission/type on the device: never run silently in background.
            Log.e(TAG, "startForeground denied; stopping", e)
            stopSelf()
            return START_NOT_STICKY
        }

        active = true
        requestUpdates()
        // A null intent means the system recreated us after a kill: resume the same run.
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun requestUpdates() {
        if (!hasGpsLocationPermission(this)) {
            GpsPlugin.eventSink?.error(
                GpsPlugin.ERROR_PERMISSION_DENIED,
                "Location permission revoked; tracking stopped",
                null,
            )
            stopSelf()
            return
        }
        if (!locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
            GpsPlugin.eventSink?.error(
                "LOCATION_DISABLED",
                "Device GPS provider is off; no fixes available",
                null,
            )
            stopSelf()
            return
        }
        try {
            @Suppress("DEPRECATION")
            locationManager.requestLocationUpdates(
                LocationManager.GPS_PROVIDER,
                MIN_TIME_MS,
                MIN_DISTANCE_M,
                locationListener,
            )
        } catch (e: SecurityException) {
            GpsPlugin.eventSink?.error(
                GpsPlugin.ERROR_PERMISSION_DENIED,
                "Location permission revoked; tracking stopped",
                null,
            )
            stopSelf()
        }
    }

    private fun acquireWakeLock() {
        val lock = wakeLock ?: return
        if (!lock.isHeld) {
            try {
                lock.acquire(WAKE_LOCK_TIMEOUT_MS)
            } catch (t: Throwable) {
                Log.w(TAG, "Could not acquire partial wake lock", t)
            }
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "GPS run tracking",
                NotificationManager.IMPORTANCE_LOW,
            )
            channel.description = "Ongoing GPS workout recording"
            manager.createNotificationChannel(channel)
        }
    }

    @Suppress("DEPRECATION") // Pre-O Notification.Builder fallback.
    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        builder
            .setContentTitle("H59 GPS run")
            .setContentText("Recording location")
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        if (launch != null) {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            builder.setContentIntent(PendingIntent.getActivity(this, 0, launch, flags))
        }
        return builder.build()
    }

    override fun onDestroy() {
        try {
            locationManager.removeUpdates(locationListener)
        } catch (t: Throwable) {
            Log.w(TAG, "removeUpdates failed", t)
        }
        wakeLock?.let { lock ->
            if (lock.isHeld) lock.release()
        }
        wakeLock = null
        active = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }
}
