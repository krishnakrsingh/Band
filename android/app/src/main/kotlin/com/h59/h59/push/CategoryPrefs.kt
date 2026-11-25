package com.h59.h59.push

import android.content.Context
import android.content.SharedPreferences

/** Per-category haptic switches, stored locally. No event data is persisted. */
object CategoryPrefs {
    private const val PREFS = "h59_push_prefs"
    private const val KEY_PREFIX = "cat_"

    private val DEFAULT_ENABLED = setOf(
        PushTypes.CALL,
        PushTypes.SMS,
        PushTypes.QQ,
        PushTypes.WECHAT,
        PushTypes.FACEBOOK,
        PushTypes.WHATSAPP,
        PushTypes.OTHER,
    )

    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun isEnabled(context: Context, type: Int): Boolean =
        prefs(context).getBoolean(KEY_PREFIX + type, type in DEFAULT_ENABLED)

    fun setEnabled(context: Context, type: Int, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_PREFIX + type, enabled).apply()
    }
}
