package com.h59.h59.phone

import android.content.Context
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Rings the phone when the ring asks it to (0x73 type 62 / `FindPhoneRsp`).
 *
 * Plays the alarm ringtone on the alarm stream and vibrates until stopped or
 * the 60 s safety timeout fires, so a lost link cannot ring forever.
 */
class FindPhonePlugin(private val context: Context) :
    MethodChannel.MethodCallHandler {

    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private val handler = Handler(Looper.getMainLooper())
    private val stopRunnable = Runnable { stop() }

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                if (ringtone?.isPlaying == true) {
                    Log.i(TAG, "find-phone start ignored: already ringing")
                } else {
                    Log.i(TAG, "find-phone start: alarm ringtone + vibration")
                }
                start()
                result.success(true)
            }
            "stop" -> {
                Log.i(TAG, "find-phone stop")
                stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun start() {
        if (ringtone?.isPlaying == true) return
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        ringtone = RingtoneManager.getRingtone(context, uri)?.apply {
            audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            play()
        }
        vibrator = vibrator()?.also {
            val pattern = longArrayOf(0, 800, 500)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                it.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                it.vibrate(pattern, 0)
            }
        }
        handler.removeCallbacks(stopRunnable)
        handler.postDelayed(stopRunnable, TIMEOUT_MS)
    }

    private fun stop() {
        handler.removeCallbacks(stopRunnable)
        ringtone?.stop()
        ringtone = null
        vibrator?.cancel()
        vibrator = null
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE)
                as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    companion object {
        const val CHANNEL = "com.h59.h59/findphone"
        private const val TAG = "H59FindPhone"
        private const val TIMEOUT_MS = 60_000L
    }
}
