package com.h59.h59

import android.content.Intent
import com.h59.h59.call.CallControlPlugin
import com.h59.h59.files.FilePickPlugin
import com.h59.h59.push.NotificationPushPlugin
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
        // Band-button call answer/reject (com.h59.h59/callcontrol).
        CallControlPlugin().attach(
            flutterEngine.dartExecutor.binaryMessenger,
            this,
        )
        // System file picker for band file transfer (com.h59.h59/filepick).
        filePick.attach(flutterEngine.dartExecutor.binaryMessenger)
    }
}
