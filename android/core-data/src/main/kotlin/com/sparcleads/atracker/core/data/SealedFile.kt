package com.sparcleads.atracker.core.data

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Small files in app-private storage, encrypted with a key in the Android Keystore (AES-GCM). */
internal class SealedFile(private val alias: String) {
    /** Null when the file is missing or cannot be read any more (for example the key was reset). */
    fun read(file: File): String? = if (file.exists()) runCatching { decrypt(file.readBytes()) }.getOrNull() else null

    /** Written beside the old file first, so a crash never leaves half a file. */
    fun write(file: File, text: String) {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeBytes(encrypt(text))
        check(tmp.renameTo(file)) { "The file could not be saved." }
    }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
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
        const val TRANSFORM = "AES/GCM/NoPadding"
    }
}
