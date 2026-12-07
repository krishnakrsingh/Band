package com.h59.h59

import com.h59.h59.call.CallControlPlugin
import com.h59.h59.actions.ActionButtonPlugin
import com.h59.h59.phone.FindPhonePlugin
import com.h59.h59.push.NotificationPushPlugin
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
        // Band-button call answer/reject (com.h59.h59/callcontrol).
        CallControlPlugin().attach(
            flutterEngine.dartExecutor.binaryMessenger,
            this,
        )
        // Band-triggered phone actions: find phone (ringtone).
        FindPhonePlugin(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        // Action-button bursts: torch, app launch, phone camera app, media key,
        // quick call, app list.
        ActionButtonPlugin(this).attach(flutterEngine.dartExecutor.binaryMessenger)
    }
}
