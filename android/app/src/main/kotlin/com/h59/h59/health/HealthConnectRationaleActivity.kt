package com.h59.h59.health

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.TextView
import kotlin.math.roundToInt

/**
 * Minimal privacy-policy surface shown from the Health Connect permission
 * screen (Android 13 and below via `ACTION_SHOW_PERMISSIONS_RATIONALE`, Android
 * 14 and above via the `VIEW_PERMISSION_USAGE` activity alias).
 *
 * No resources, network calls or personal data: the text is a static, honest
 * description of the only write path this app implements.
 */
class HealthConnectRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val padding = (16 * resources.displayMetrics.density).roundToInt()
        val view = TextView(this).apply {
            text = PRIVACY_TEXT
            textSize = 16f
            gravity = Gravity.TOP
            setPadding(padding, padding, padding, padding)
        }
        setContentView(view)
    }

    companion object {
        private const val PRIVACY_TEXT = "H59 Health Connect export\n\n" +
            "If you opt in, H59 can write band readings to Health Connect: " +
            "steps, distance, daily active minutes, heart rate and sleep stages. " +
            "The export only writes data the band actually reported; zero or " +
            "missing readings are skipped.\n\n" +
            "H59 never reads your Health Connect data, and never sends " +
            "notification text, messages, call details or contact information " +
            "to Health Connect. All mapping happens on your device. You can " +
            "revoke these permissions at any time in Health Connect."
    }
}
