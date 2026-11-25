package com.h59.h59

import android.app.Application
import android.util.Log
import com.oudmon.ble.base.bluetooth.BleOperateManager

/**
 * Initialises the vendor transport SDK once for the whole process.
 *
 * The vendor's own sample registers its BLE broadcast receivers in
 * Application.onCreate. We keep this minimal: initialisation failure is
 * swallowed so the rest of the app (and the pure-Dart BLE path) keeps working,
 * and the native plugins report VENDOR_NOT_READY rather than crashing.
 */
class H59Application : Application() {
    override fun onCreate() {
        super.onCreate()
        try {
            BleOperateManager.getInstance(this)
            BleOperateManager.getInstance().init()
            BleOperateManager.getInstance().isBleLogEnabled = false
            com.h59.h59.push.BandHaptics.impl =
                com.h59.h59.push.QrBandHapticBridge()
        } catch (t: Throwable) {
            Log.w(TAG, "Vendor SDK init failed; native device features unavailable", t)
        }
    }

    private companion object {
        const val TAG = "H59Application"
    }
}
