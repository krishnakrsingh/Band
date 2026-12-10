package com.h59.h59

import com.h59.h59.actions.ActionButtonPlugin
import com.h59.h59.call.CallControlPlugin
import com.h59.h59.phone.FindPhonePlugin
import com.h59.h59.push.NotificationPushPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var callControl: CallControlPlugin? = null
    private var findPhone: FindPhonePlugin? = null
    private var actionButton: ActionButtonPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Create/register the push plugin once per engine (channels: com.h59.h59/push and
        // com.h59.h59/push_events). No-op on engines that already have it registered.
        if (!flutterEngine.plugins.has(NotificationPushPlugin::class.java)) {
            flutterEngine.plugins.add(NotificationPushPlugin())
        }
        // Band-button call answer/reject (com.h59.h59/callcontrol).
        callControl = CallControlPlugin().also {
            it.attach(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        }
        // Band-triggered phone actions: find phone (ringtone).
        findPhone = FindPhonePlugin(applicationContext).also {
            it.attach(flutterEngine.dartExecutor.binaryMessenger)
        }
        // Action-button bursts: torch, app launch, phone camera app, media key,
        // quick call, app list.
        actionButton = ActionButtonPlugin(applicationContext).also {
            it.setActivity(this)
            it.attach(flutterEngine.dartExecutor.binaryMessenger)
        }
        // API keys / secrets encrypted with an Android Keystore AES key.
        SecureStorePlugin(applicationContext).attach(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        callControl?.detach()
        callControl = null
        findPhone?.detach()
        findPhone = null
        actionButton?.setActivity(null)
        actionButton?.detach()
        actionButton = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
