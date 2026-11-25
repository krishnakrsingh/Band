package com.h59.h59

import com.h59.h59.ota.DfuPlugin
import com.h59.h59.push.NotificationPushPlugin
import com.h59.h59.watchface.WatchfacePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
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
    }
}
