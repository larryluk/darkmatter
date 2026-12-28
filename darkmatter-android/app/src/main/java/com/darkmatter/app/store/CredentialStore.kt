package com.darkmatter.app.store

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 凭据与普通配置分离：密码/私钥以 Android Keystore 中的 AES-256 密钥进行
 * AES/GCM 加密后保存于独立 SharedPreferences 文件，不写入隧道配置文件。
 */
class CredentialStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun getKey(): SecretKey {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = ks.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        gen.init(spec)
        return gen.generateKey()
    }

    fun put(alias: String, value: String) {
        if (value.isEmpty()) {
            remove(alias)
            return
        }
        try {
            val cipher = Cipher.getInstance(TRANSFORM)
            cipher.init(Cipher.ENCRYPT_MODE, getKey())
            val ct = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
            val iv = cipher.iv
            val payload = Base64.encodeToString(iv, Base64.NO_WRAP) + ":" +
                Base64.encodeToString(ct, Base64.NO_WRAP)
            prefs.edit().putString(alias, payload).apply()
        } catch (_: Throwable) {
            // Keystore may be unavailable in unusual states; never fall back to plaintext.
        }
    }

    fun get(alias: String): String {
        val payload = prefs.getString(alias, null) ?: return ""
        return try {
            val idx = payload.indexOf(':')
            if (idx <= 0) return ""
            val iv = Base64.decode(payload.substring(0, idx), Base64.NO_WRAP)
            val ct = Base64.decode(payload.substring(idx + 1), Base64.NO_WRAP)
            val cipher = Cipher.getInstance(TRANSFORM)
            cipher.init(Cipher.DECRYPT_MODE, getKey(), GCMParameterSpec(128, iv))
            String(cipher.doFinal(ct), Charsets.UTF_8)
        } catch (_: Throwable) {
            remove(alias)
            ""
        }
    }

    fun remove(alias: String) {
        prefs.edit().remove(alias).apply()
    }

    fun clear() {
        prefs.edit().clear().apply()
    }

    companion object {
        private const val PREFS = "wormhole_credentials"
        private const val KEY_ALIAS = "darkmatter_credentials_aes"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val TRANSFORM = "AES/GCM/NoPadding"
    }
}
