package com.h59.h59.push

/**
 * Numeric push type bytes understood by the vendor band protocol (plan §1 / §6.2).
 * Only the byte is ever sent to the band — never text, numbers or package names.
 */
object PushTypes {
    const val CALL: Int = 0x00
    const val SMS: Int = 0x01
    const val QQ: Int = 0x02
    const val WECHAT: Int = 0x03
    const val PHONE_ACTION: Int = 0x04
    const val FACEBOOK: Int = 0x05
    const val WHATSAPP: Int = 0x06
    const val TWITTER: Int = 0x07
    const val SKYPE: Int = 0x08
    const val LINE: Int = 0x09
    const val LINKEDIN: Int = 0x0a
    const val INSTAGRAM: Int = 0x0b
    const val TIM: Int = 0x0c
    const val SNAPCHAT: Int = 0x0d
    const val OTHER: Int = 0x0e

    /** Stable, non-identifying label used for the Dart metadata mirror. */
    fun label(type: Int): String = when (type) {
        CALL -> "call"
        SMS -> "sms"
        QQ -> "qq"
        WECHAT -> "wechat"
        PHONE_ACTION -> "phone_action"
        FACEBOOK -> "facebook"
        WHATSAPP -> "whatsapp"
        TWITTER -> "twitter"
        SKYPE -> "skype"
        LINE -> "line"
        LINKEDIN -> "linkedin"
        INSTAGRAM -> "instagram"
        TIM -> "tim"
        SNAPCHAT -> "snapchat"
        else -> "other"
    }
}

/**
 * Maps a posting package name to a protocol type, entirely ON DEVICE.
 * The package name is used only for this lookup; it is never emitted over the
 * EventChannel, logged, or written to the band.
 */
object PackageTypeMapper {
    fun map(packageName: String?): Int {
        val p = packageName ?: return PushTypes.OTHER
        return when {
            p.contains("com.tencent.mm") -> PushTypes.WECHAT
            p.contains("com.tencent.mobileqq") -> PushTypes.QQ
            p.contains("com.whatsapp") -> PushTypes.WHATSAPP
            p.contains("com.facebook") -> PushTypes.FACEBOOK
            p.contains("com.twitter") -> PushTypes.TWITTER
            p.contains("com.skype") -> PushTypes.SKYPE
            p.contains("jp.naver.line") -> PushTypes.LINE
            p.contains("com.linkedin.android") -> PushTypes.LINKEDIN
            p.contains("com.instagram.android") -> PushTypes.INSTAGRAM
            p.contains("com.tencent.tim") -> PushTypes.TIM
            p.contains("com.snapchat.android") -> PushTypes.SNAPCHAT
            p.contains("com.google.android.apps.messaging") ||
                p.contains("com.android.messaging") ||
                p.contains("com.samsung.android.messaging") -> PushTypes.SMS
            else -> PushTypes.OTHER
        }
    }
}
