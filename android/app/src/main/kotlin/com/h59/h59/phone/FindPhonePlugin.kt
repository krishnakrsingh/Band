package com.h59.h59.phone

import android.content.Context
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationAttributes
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
class FindPhonePlugin(context: Context) : MethodChannel.MethodCallHandler {

    private val appContext: Context = context.applicationContext
    private var channel: MethodChannel? = null
    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private val handler = Handler(Looper.getMainLooper())
    private val stopRunnable = Runnable { stop() }

    fun attach(messenger: BinaryMessenger) {
        channel?.setMethodCallHandler(null)
        channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    fun detach() {
        stop()
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                if (ringtone?.isPlaying == true) {
                    Log.i(TAG, "find-phone start ignored: already ringing")
                    result.success(true)
                } else {
                    Log.i(TAG, "find-phone start: alarm ringtone + vibration")
                    result.success(start())
                }
            }
            "stop" -> {
                Log.i(TAG, "find-phone stop")
                stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun start(): Boolean {
        if (ringtone?.isPlaying == true) return true
        var startedAudio = false
        var startedVibe = false
        val alarmAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        if (uri != null) {
            try {
                ringtone = RingtoneManager.getRingtone(appContext, uri)?.apply {
                    audioAttributes = alarmAttrs
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        isLooping = true
                    }
                    play()
                    startedAudio = true
                }
            } catch (e: Exception) {
                Log.w(TAG, "find-phone ringtone failed", e)
                ringtone = null
            }
        }
        vibrator = vibrator()?.also {
            val pattern = longArrayOf(0, 800, 500)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val vAttrs = VibrationAttributes.Builder()
                        .setUsage(VibrationAttributes.USAGE_ALARM)
                        .build()
                    it.vibrate(VibrationEffect.createWaveform(pattern, 0), vAttrs)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    @Suppress("DEPRECATION")
                    it.vibrate(VibrationEffect.createWaveform(pattern, 0), alarmAttrs)
                } else {
                    @Suppress("DEPRECATION")
                    it.vibrate(pattern, 0, alarmAttrs)
                }
                startedVibe = true
            } catch (e: Exception) {
                Log.w(TAG, "find-phone vibration failed", e)
            }
        }
        if (startedAudio || startedVibe) {
            handler.removeCallbacks(stopRunnable)
            handler.postDelayed(stopRunnable, TIMEOUT_MS)
            return true
        }
        return false
    }

    private fun stop() {
        handler.removeCallbacks(stopRunnable)
        try {
            ringtone?.stop()
        } catch (_: Exception) {
        }
        ringtone = null
        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        }
        vibrator = null
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (appContext.getSystemService(Context.VIBRATOR_MANAGER_SERVICE)
                as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            appContext.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    companion object {
        const val CHANNEL = "com.h59.h59/findphone"
        private const val TAG = "H59FindPhone"
        private const val TIMEOUT_MS = 60_000L
    }
}
