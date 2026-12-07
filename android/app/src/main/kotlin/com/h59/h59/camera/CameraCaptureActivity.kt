package com.h59.h59.camera

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.pm.PackageManager
import android.hardware.Camera
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.widget.Toast
import java.io.File
import java.io.FileOutputStream

/**
 * Minimal camera page driven by the ring's shutter gesture.
 *
 * Uses the framework camera so the app needs no extra dependency: a live
 * preview is always visible, and [takePhoto] saves one JPEG to the gallery.
 * The ring can only ask to open, shoot and close; it can never shoot silently
 * because the preview is the activity itself.
 */
class CameraCaptureActivity : Activity(), SurfaceHolder.Callback {

    private var camera: Camera? = null
    private var holder: SurfaceHolder? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        instance = this
        val preview = SurfaceView(this)
        preview.holder.addCallback(this)
        // Tap the preview to shoot as well, so the page is usable without the band.
        preview.setOnClickListener { takePhoto() }
        setContentView(preview)
        if (Build.VERSION.SDK_INT >= 23 &&
            checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), REQUEST_CAMERA)
        }
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        release()
        super.onDestroy()
    }

    override fun surfaceCreated(h: SurfaceHolder) {
        holder = h
        open()
    }

    override fun surfaceChanged(h: SurfaceHolder, format: Int, width: Int, height: Int) = Unit

    override fun surfaceDestroyed(h: SurfaceHolder) {
        release()
    }

    private fun open() {
        if (camera != null) return
        val h = holder ?: return
        if (Build.VERSION.SDK_INT >= 23 &&
            checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return // surfaceCreated runs again after the grant
        }
        try {
            @Suppress("DEPRECATION")
            val cam = Camera.open() ?: return
            cam.setDisplayOrientation(90)
            cam.setPreviewDisplay(h)
            cam.startPreview()
            camera = cam
        } catch (t: Throwable) {
            Toast.makeText(this, "Camera unavailable: ${t.message}", Toast.LENGTH_SHORT).show()
            release()
        }
    }

    /** One JPEG shot, saved to the gallery. Called from the ring gesture. */
    fun takePhoto() {
        val cam = camera ?: run {
            Toast.makeText(this, "Camera not ready", Toast.LENGTH_SHORT).show()
            return
        }
        try {
            cam.takePicture(null, null) { data, _ ->
                if (data == null) {
                    Toast.makeText(this, "No photo data", Toast.LENGTH_SHORT).show()
                    return@takePicture
                }
                val saved = save(data)
                Toast.makeText(
                    this,
                    if (saved) "Photo saved" else "Photo could not be saved",
                    Toast.LENGTH_SHORT,
                ).show()
                // Re-arm the preview for the next ring press.
                try {
                    cam.startPreview()
                } catch (_: Throwable) {
                }
            }
        } catch (t: Throwable) {
            Toast.makeText(this, "Shutter failed: ${t.message}", Toast.LENGTH_SHORT).show()
        }
    }

    private fun save(jpeg: ByteArray): Boolean {
        return try {
            val name = "H59_${System.currentTimeMillis()}.jpg"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, name)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/H59")
                }
                val uri = contentResolver.insert(
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values
                ) ?: return false
                contentResolver.openOutputStream(uri)?.use { it.write(jpeg) }
                    ?: return false
            } else {
                val dir = File(
                    getExternalFilesDir(null) ?: filesDir, "photos"
                ).apply { mkdirs() }
                FileOutputStream(File(dir, name)).use { it.write(jpeg) }
            }
            true
        } catch (t: Throwable) {
            false
        }
    }

    private fun release() {
        camera?.let {
            try {
                it.stopPreview()
            } catch (_: Throwable) {
            }
            it.release()
        }
        camera = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CAMERA &&
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        ) {
            open()
        }
    }

    companion object {
        private const val REQUEST_CAMERA = 7

        /** The one live page, if open. Set/cleared on the main thread. */
        @Volatile
        var instance: CameraCaptureActivity? = null
            private set
    }
}
