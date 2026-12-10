package com.h59.h59.actions

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import android.view.KeyEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Phone actions the H59 action button can run after the app counts a tap
 * burst: torch toggle, launch an app, media play/pause and a quick call.
 *
 * Every method reports the real outcome. Nothing here claims an action
 * succeeded unless the platform call actually went through.
 */
class ActionButtonPlugin(context: Context) {
    private val context: Context = context.applicationContext
    private var activityRef: WeakReference<Activity>? = null
    private val tag = "H59ActionButton"

    private var torchOn = false
    private var torchCameraId: String? = null
    private var torchCallbackRegistered = false
    private var channel: MethodChannel? = null

    private val torchCallback = object : CameraManager.TorchCallback() {
        override fun onTorchModeChanged(cameraId: String, enabled: Boolean) {
            if (torchCameraId == null || cameraId == torchCameraId) {
                torchOn = enabled
            }
        }
    }

    fun setActivity(activity: Activity?) {
        activityRef = activity?.let { WeakReference(it) }
    }

    fun attach(messenger: BinaryMessenger) {
        if (channel != null) return
        channel = MethodChannel(messenger, "com.h59.h59/actionbutton").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "toggleFlashlight" -> result.success(toggleTorch())
                    "openApp" -> result.success(openApp(call.argument<String>("package")))
                    "openCamera" -> result.success(openCamera())
                    "mediaPlayPause" -> result.success(mediaPlayPause())
                    "quickCall" -> result.success(quickCall(call.argument<String>("number")))
                    "listApps" -> result.success(listApps())
                    "ensureCallPermission" -> result.success(ensureCallPermission())
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        if (torchCallbackRegistered) {
            try {
                val manager =
                    context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
                manager?.unregisterTorchCallback(torchCallback)
            } catch (_: Exception) {
            }
            torchCallbackRegistered = false
        }
    }

    /** Returns the new torch state, or null when this phone has no usable flash. */
    private fun toggleTorch(): Boolean? {
        return try {
            val manager =
                context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            if (!torchCallbackRegistered) {
                manager.registerTorchCallback(torchCallback, Handler(Looper.getMainLooper()))
                torchCallbackRegistered = true
            }
            val id = torchCameraId ?: manager.cameraIdList.firstOrNull { candidate ->
                manager.getCameraCharacteristics(candidate)
                    .get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            } ?: run {
                Log.w(tag, "torch: no camera with a flash unit")
                return null
            }
            torchCameraId = id
            val next = !torchOn
            manager.setTorchMode(id, next)
            torchOn = next
            Log.i(tag, "torch=$torchOn camera=$id")
            torchOn
        } catch (e: CameraAccessException) {
            Log.w(tag, "torch failed: ${e.reason}", e)
            null
        } catch (e: Exception) {
            Log.w(tag, "torch failed", e)
            null
        }
    }

    private fun openApp(pkg: String?): Boolean {
        if (pkg.isNullOrBlank()) return false
        return try {
            val intent = context.packageManager.getLaunchIntentForPackage(pkg)
            if (intent == null) {
                Log.w(tag, "openApp: no launcher activity for $pkg")
                return false
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            Log.i(tag, "openApp: launched $pkg")
            true
        } catch (e: Exception) {
            Log.w(tag, "openApp failed for $pkg", e)
            false
        }
    }

    /** Open the phone's own camera app; no in-app preview or shutter exists. */
    private fun openCamera(): Boolean {
        // IMAGE_CAPTURE resolves to the stock camera on this phone, while
        // STILL_IMAGE_CAMERA also matches Snapchat/GPS-camera and would show a
        // chooser. Try the unambiguous intent first, keep the other as fallback.
        val attempts = listOf(
            Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA),
            Intent(MediaStore.ACTION_IMAGE_CAPTURE),
        )
        for (intent in attempts) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(intent)
                Log.i(tag, "openCamera: ${intent.action}")
                return true
            } catch (e: ActivityNotFoundException) {
                Log.w(tag, "openCamera: nothing handles ${intent.action}")
            } catch (e: Exception) {
                Log.w(tag, "openCamera failed for ${intent.action}", e)
            }
        }
        return false
    }

    private fun mediaPlayPause(): Boolean {
        return try {
            val audio =
                context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audio.dispatchMediaKeyEvent(
                KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            )
            audio.dispatchMediaKeyEvent(
                KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            )
            Log.i(tag, "media play/pause dispatched")
            true
        } catch (e: Exception) {
            Log.w(tag, "media key failed", e)
            false
        }
    }

    /**
     * Direct call when CALL_PHONE is granted, otherwise the dialer. Returns
     * "called", "dialer", "no-number" or "failed" so the app can say the truth.
     */
    private fun quickCall(number: String?): String {
        val tel = number?.trim()?.replace(" ", "") ?: ""
        if (tel.isEmpty()) return "no-number"
        val uri = Uri.fromParts("tel", tel, null)
        if (hasCallPermission()) {
            try {
                context.startActivity(
                    Intent(Intent.ACTION_CALL, uri)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                Log.i(tag, "quickCall: ACTION_CALL")
                return "called"
            } catch (e: SecurityException) {
                Log.w(tag, "ACTION_CALL denied, falling back to dialer", e)
            } catch (e: Exception) {
                Log.w(tag, "ACTION_CALL failed, falling back to dialer", e)
            }
        }
        return try {
            context.startActivity(
                Intent(Intent.ACTION_DIAL, uri)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            Log.i(tag, "quickCall: ACTION_DIAL")
            "dialer"
        } catch (e: Exception) {
            Log.w(tag, "dialer failed", e)
            "failed"
        }
    }

    private fun ensureCallPermission(): Boolean {
        if (hasCallPermission()) return true
        val activity = activityRef?.get() ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            activity.requestPermissions(
                arrayOf(Manifest.permission.CALL_PHONE),
                CALL_PERMISSION_REQUEST
            )
            Log.i(tag, "requesting CALL_PHONE")
        }
        return false
    }

    private fun hasCallPermission(): Boolean =
        context.packageManager.checkPermission(
            Manifest.permission.CALL_PHONE,
            context.packageName
        ) == PackageManager.PERMISSION_GRANTED

    /** Launcher apps only, so the action picker lists what the user can open. */
    private fun listApps(): List<Map<String, String>> {
        val pm = context.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved: List<ResolveInfo> = if (Build.VERSION.SDK_INT >= 33) {
            pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(intent, 0)
        }
        return resolved.asSequence()
            .mapNotNull { info ->
                val pkg = info.activityInfo?.packageName ?: return@mapNotNull null
                if (pkg == context.packageName) return@mapNotNull null
                val label = info.loadLabel(pm)?.toString()?.trim().orEmpty()
                if (label.isEmpty()) null else mapOf("package" to pkg, "label" to label)
            }
            .distinctBy { it["package"] }
            .sortedBy { it["label"]?.lowercase() }
            .toList()
    }

    private companion object {
        const val CALL_PERMISSION_REQUEST = 4201
    }
}
