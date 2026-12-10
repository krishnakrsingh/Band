package com.h59.h59

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Android-Keystore-backed secret storage. Values in SharedPreferences are
 * AES/GCM ciphertext; the AES key itself is non-exportable in AndroidKeyStore.
 * Plaintext is never written by this plugin.
 */
class SecureStorePlugin(private val context: Context) {
    companion object {
        const val CHANNEL = "com.h59.h59/secure"
        private const val PREFS = "h59_secure"
        private const val API_KEY = "apiKey"
        private const val KEY_ALIAS = "h59_api_key_v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_TAG_BITS = 128
        private const val KEYSTORE = "AndroidKeyStore"
    }

    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isAvailable" -> result.success(true)
                    "read" -> result.success(readApiKey())
                    "write" -> {
                        writeApiKey(call.argument<String>("value") ?: "")
                        result.success(true)
                    }
                    "clear" -> {
                        clearApiKey()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                // Never echo secrets or provider-specific exception payloads.
                result.error("SECURE_STORE_FAILED", "Secure storage unavailable", null)
            }
        }
    }

    fun readApiKey(): String {
        val stored = prefs.getString(API_KEY, null) ?: return ""
        return decrypt(stored)
    }

    fun writeApiKey(value: String) {
        if (value.isEmpty()) {
            clearApiKey()
        } else {
            prefs.edit().putString(API_KEY, encrypt(value)).apply()
        }
    }

    fun clearApiKey() {
        prefs.edit().remove(API_KEY).apply()
    }

    private fun secretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        val encrypted = cipher.doFinal(value.toByteArray(StandardCharsets.UTF_8))
        return listOf(cipher.iv, encrypted).joinToString(":") {
            Base64.encodeToString(it, Base64.NO_WRAP)
        }
    }

    private fun decrypt(value: String): String {
        val parts = value.split(":", limit = 2)
        require(parts.size == 2) { "Invalid ciphertext" }
        val iv = Base64.decode(parts[0], Base64.NO_WRAP)
        val encrypted = Base64.decode(parts[1], Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
        return String(cipher.doFinal(encrypted), StandardCharsets.UTF_8)
    }
}
