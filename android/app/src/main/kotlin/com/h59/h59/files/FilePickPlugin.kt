package com.h59.h59.files

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * System file picker (SAF ACTION_OPEN_DOCUMENT) so the app can send music /
 * ebook files to the band without adding a pub dependency. Channel
 * `com.h59.h59/filepick`, method `pick` → returns
 * `{ "name": String, "bytes": ByteArray }` or null when cancelled.
 * The activity result is delivered through [handleActivityResult] wired from
 * MainActivity.onActivityResult.
 */
class FilePickPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.h59.h59/filepick"
        const val REQ_PICK = 4101
    }

    private var activityRef: WeakReference<Activity>? = null
    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attach(binding.binaryMessenger)
    }

    fun attach(messenger: BinaryMessenger) {
        val ch = MethodChannel(messenger, CHANNEL)
        ch.setMethodCallHandler(this)
        channel = ch
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityRef = WeakReference(binding.activity)
    }

    override fun onDetachedFromActivityForConfigChanges() {}
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityRef = WeakReference(binding.activity)
    }

    override fun onDetachedFromActivity() {
        activityRef = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pick") {
            result.notImplemented()
            return
        }
        val activity = activityRef?.get()
        if (activity == null) {
            result.error("FILEPICK_NO_ACTIVITY", "no activity attached", null)
            return
        }
        if (pending != null) {
            result.error("FILEPICK_BUSY", "a pick is already in flight", null)
            return
        }
        pending = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
            activity.startActivityForResult(intent, REQ_PICK)
        } catch (e: Exception) {
            pending = null
            result.error("FILEPICK_FAILED", e.message, null)
        }
    }

    /** Called from MainActivity.onActivityResult. Returns true if consumed. */
    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_PICK) return false
        val result = pending ?: return false
        pending = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return true
        }
        try {
            val uri: Uri = data.data!!
            val activity = activityRef?.get()
            if (activity == null) {
                result.error("FILEPICK_NO_ACTIVITY", "activity gone", null)
                return true
            }
            val name = queryDisplayName(activity, uri) ?: "file.bin"
            activity.contentResolver.openInputStream(uri)?.use { ins ->
                val bytes = ins.readBytes()
                result.success(mapOf<String, Any>("name" to name, "bytes" to bytes))
            } ?: run {
                result.error("FILEPICK_FAILED", "cannot open $uri", null)
            }
        } catch (e: Exception) {
            result.error("FILEPICK_FAILED", e.message, null)
        }
        return true
    }

    private fun queryDisplayName(activity: Activity, uri: Uri): String? {
        return try {
            activity.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME),
                null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (e: Exception) {
            null
        }
    }
}
