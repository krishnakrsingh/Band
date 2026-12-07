package com.h59.h59.camera

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Bridge for the ring's camera gestures: open the page, shoot, close.
 * The page itself owns the preview, so a ring event can never take a photo
 * without the user seeing the camera.
 */
class CameraPlugin(private val context: Context) : MethodChannel.MethodCallHandler {

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> {
                if (!context.packageManager.hasSystemFeature(
                        PackageManager.FEATURE_CAMERA_ANY
                    )
                ) {
                    result.success(false)
                    return
                }
                val intent = Intent(context, CameraCaptureActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                result.success(true)
            }
            "capture" -> {
                val activity = CameraCaptureActivity.instance
                activity?.takePhoto()
                result.success(activity != null)
            }
            "finish" -> {
                CameraCaptureActivity.instance?.finish()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        const val CHANNEL = "com.h59.h59/camera"
    }
}
