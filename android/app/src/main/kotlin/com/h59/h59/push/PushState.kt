package com.h59.h59.push

object PushState {
    /** Master switch: start() = true, stop() = false. Haptics only while true. */
    @Volatile
    var enabled: Boolean = false

    /** True while the system is bound to our NotificationListenerService. */
    @Volatile
    var connected: Boolean = false
}
