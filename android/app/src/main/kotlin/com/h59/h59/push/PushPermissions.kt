package com.h59.h59.push

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

/** Permission checks that avoid a hard dependency on androidx.core. */
object PushPermissions {
    fun granted(context: Context, permission: String): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun phone(context: Context): Boolean =
        granted(context, Manifest.permission.READ_PHONE_STATE)

    fun receiveSms(context: Context): Boolean =
        granted(context, Manifest.permission.RECEIVE_SMS)

    fun sendSms(context: Context): Boolean =
        granted(context, Manifest.permission.SEND_SMS)
}
