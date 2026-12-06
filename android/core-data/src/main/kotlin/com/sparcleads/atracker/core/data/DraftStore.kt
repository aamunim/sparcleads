package com.sparcleads.atracker.core.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.model.LeadForm
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/**
 * Unsaved Add lead forms (§2.55), one encrypted file per user and institution in app-private
 * storage (AES-GCM with a key in the Android Keystore; the app has backups off). Nothing is uploaded.
 * The files are small, so reads and writes are synchronous and safe to call when a screen closes.
 */
class DraftStore(context: Context) {
    private val dir = File(context.applicationContext.filesDir, "lead_drafts")
    private val json = Json { ignoreUnknownKeys = true }
    private val serializer = ListSerializer(LeadDraft.serializer())

    private fun file(userId: String, institutionId: String): File {
        val hash = MessageDigest.getInstance("SHA-256").digest("$userId|$institutionId".toByteArray())
        return File(dir, hash.joinToString("") { "%02x".format(it) }.take(32) + ".bin")
    }

    @Synchronized
    fun list(userId: String, institutionId: String, now: Long = System.currentTimeMillis()): List<LeadDraft> {
        val f = file(userId, institutionId)
        if (!f.exists()) return emptyList()
        val all = runCatching { json.decodeFromString(serializer, decrypt(f.readBytes())) }.getOrElse {
            f.delete() // unreadable (for example the key was reset): start again
            return emptyList()
        }
        return LeadDrafts.prune(all, now)
    }

    @Synchronized
    fun save(userId: String, institutionId: String, id: String, form: LeadForm, now: Long = System.currentTimeMillis()) {
        write(userId, institutionId, LeadDrafts.upsert(list(userId, institutionId, now), id, form, now))
    }

    @Synchronized
    fun put(userId: String, institutionId: String, draft: LeadDraft) {
        val rest = list(userId, institutionId).filter { it.id != draft.id }
        write(userId, institutionId, (listOf(draft) + rest).sortedByDescending { it.updatedAt }.take(LeadDrafts.MAX))
    }

    /** Numbers picked from the call log or the phonebook, kept as drafts (D224). */
    @Synchronized
    fun addNumbers(userId: String, institutionId: String, picked: List<LeadDraft>, now: Long = System.currentTimeMillis()) {
        write(userId, institutionId, LeadDrafts.addNumbers(list(userId, institutionId, now), picked, now))
    }

    @Synchronized
    fun remove(userId: String, institutionId: String, id: String) {
        write(userId, institutionId, list(userId, institutionId).filter { it.id != id })
    }

    /** Switching institution keeps only this institution's drafts of this user (§2.55 item 8). */
    @Synchronized
    fun keepOnly(userId: String, institutionId: String) {
        val keep = file(userId, institutionId).name
        dir.listFiles()?.filter { it.name != keep }?.forEach { it.delete() }
    }

    /** Sign-out and account deletion remove every draft on the phone. */
    @Synchronized
    fun clearAll() {
        dir.listFiles()?.forEach { it.delete() }
    }

    private fun write(userId: String, institutionId: String, list: List<LeadDraft>) {
        val f = file(userId, institutionId)
        if (list.isEmpty()) {
            f.delete()
            return
        }
        dir.mkdirs()
        val tmp = File(dir, f.name + ".tmp")
        tmp.writeBytes(encrypt(json.encodeToString(serializer, list)))
        tmp.renameTo(f)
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
        const val ALIAS = "lead_drafts"
        const val TRANSFORM = "AES/GCM/NoPadding"
    }
}
