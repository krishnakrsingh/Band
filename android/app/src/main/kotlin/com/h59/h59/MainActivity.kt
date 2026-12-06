package com.h59.h59

import android.content.Intent
import com.h59.h59.call.CallControlPlugin
import com.h59.h59.files.FilePickPlugin
import com.h59.h59.gps.GpsPlugin
import com.h59.h59.health.HealthConnectPlugin
import com.h59.h59.ota.DfuPlugin
import com.h59.h59.push.NotificationPushPlugin
import com.h59.h59.watchface.WatchfacePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private val filePick = FilePickPlugin()

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!filePick.handleActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Create/register the push plugin once per engine (channels: com.h59.h59/push and
        // com.h59.h59/push_events). No-op on engines that already have it registered.
        if (!flutterEngine.plugins.has(NotificationPushPlugin::class.java)) {
            flutterEngine.plugins.add(NotificationPushPlugin())
        }
        // Vendor AAR bridges: OTA/DFU (h59/dfu, h59/dfu/progress) and
        // watchface transfer (h59/watchface, h59/watchface/progress).
        if (!flutterEngine.plugins.has(DfuPlugin::class.java)) {
            flutterEngine.plugins.add(DfuPlugin())
        }
        if (!flutterEngine.plugins.has(WatchfacePlugin::class.java)) {
            flutterEngine.plugins.add(WatchfacePlugin())
        }
        // Background GPS: MethodChannel com.h59.h59/gps and EventChannel
        // com.h59.h59/gps_events, backed by GpsForegroundService. Registered
        // directly so the plugin can request runtime permissions from Activity.
        GpsPlugin().attach(
            flutterEngine.dartExecutor.binaryMessenger,
            this,
            this,
        )
        // Opt-in Health Connect write-only export (com.h59.h59/health_connect).
        if (!flutterEngine.plugins.has(HealthConnectPlugin::class.java)) {
            flutterEngine.plugins.add(HealthConnectPlugin())
        }
        // Band-button call answer/reject (com.h59.h59/callcontrol).
        CallControlPlugin().attach(
            flutterEngine.dartExecutor.binaryMessenger,
            this,
        )
        // System file picker for band file transfer (com.h59.h59/filepick).
        filePick.attach(flutterEngine.dartExecutor.binaryMessenger)
    }
}
