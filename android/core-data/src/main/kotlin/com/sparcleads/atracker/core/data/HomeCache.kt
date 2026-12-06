package com.sparcleads.atracker.core.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.sparcleads.atracker.core.model.HomeSnapshot
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/**
 * Home's last numbers and next calls, one encrypted file per user and institution in app-private
 * storage (AES-GCM, key in the Android Keystore), so Home opens with them at once (D224).
 * Removed at sign-out ([clearAll]).
 */
class HomeCache(context: Context) {
    private val dir = File(context.applicationContext.filesDir, "home_cache")
    private val json = Json { ignoreUnknownKeys = true }

    private fun file(userId: String, institutionId: String): File {
        val hash = MessageDigest.getInstance("SHA-256").digest("$userId|$institutionId".toByteArray())
        return File(dir, hash.joinToString("") { "%02x".format(it) }.take(32) + ".bin")
    }

    suspend fun read(userId: String, institutionId: String): HomeSnapshot? = withContext(Dispatchers.IO) {
        val f = file(userId, institutionId)
        if (!f.exists()) return@withContext null
        val s = runCatching { json.decodeFromString(HomeSnapshot.serializer(), decrypt(f.readBytes())) }.getOrNull()
        if (s == null) f.delete()
        HomeSnapshot.usable(s, System.currentTimeMillis())
    }

    suspend fun write(userId: String, institutionId: String, snapshot: HomeSnapshot) = withContext(Dispatchers.IO) {
        runCatching {
            dir.mkdirs()
            val f = file(userId, institutionId)
            val tmp = File(dir, f.name + ".tmp")
            tmp.writeBytes(encrypt(json.encodeToString(HomeSnapshot.serializer(), snapshot)))
            tmp.renameTo(f)
        }
    }

    fun clearAll() {
        dir.listFiles()?.forEach { it.delete() }
    }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    private fun encrypt(text: String): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val iv = cipher.iv
        return byteArrayOf(iv.size.toByte()) + iv + cipher.doFinal(text.toByteArray())
    }

    private fun decrypt(bytes: ByteArray): String {
        val n = bytes[0].toInt()
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 1, n))
        return String(cipher.doFinal(bytes, 1 + n, bytes.size - 1 - n))
    }

    private companion object {
        const val ALIAS = "home_cache"
        const val TRANSFORM = "AES/GCM/NoPadding"
    }
}
