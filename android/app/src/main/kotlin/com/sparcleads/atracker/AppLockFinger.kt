package com.sparcleads.atracker

import android.content.Context
import android.content.ContextWrapper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

/** Whether this phone can unlock the app with a fingerprint (or another strong biometric). */
enum class FingerState {
    /** A fingerprint is set up on the phone. */
    READY,

    /** The phone has a reader but no fingerprint is added yet. */
    NONE_ADDED,

    /** No reader, or it cannot be used now. */
    NO_READER;

    companion object {
        fun of(code: Int): FingerState = when (code) {
            BiometricManager.BIOMETRIC_SUCCESS -> READY
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> NONE_ADDED
            else -> NO_READER
        }
    }
}

/** What happened after the fingerprint prompt. */
enum class FingerResult { OK, CANCELLED, CHANGED, FAILED }

/**
 * Fingerprint unlock for the app lock (D263). The PIN stays the main key; the fingerprint is an
 * extra way in that the person turns on in More → App lock. Each unlock uses a key in the phone's
 * key store that only a strong biometric can open, and that the phone throws away when a
 * fingerprint is added or removed. So a fingerprint added later (by someone who knows the phone's
 * own PIN) cannot open the app: the PIN is asked and fingerprint unlock must be turned on again.
 */
internal object AppLockFinger {
    private const val KEY = "atracker_app_lock_finger"
    private const val TRANSFORM =
        "${KeyProperties.KEY_ALGORITHM_AES}/${KeyProperties.BLOCK_MODE_CBC}/${KeyProperties.ENCRYPTION_PADDING_PKCS7}"

    fun state(context: Context): FingerState = FingerState.of(BiometricManager.from(context).canAuthenticate(BIOMETRIC_STRONG))

    /** Turned on by the person on this phone, and still usable. */
    fun usable(context: Context) = AppLockStore.useFinger(context) && state(context) == FingerState.READY

    /** Asks for a fingerprint. [fresh] makes a new key first (when turning the option on). */
    fun ask(activity: FragmentActivity, title: String, cancel: String, fresh: Boolean, onResult: (FingerResult) -> Unit) {
        val cipher = try {
            if (fresh) newKey()
            Cipher.getInstance(TRANSFORM).apply { init(Cipher.ENCRYPT_MODE, key() ?: newKey()) }
        } catch (_: KeyPermanentlyInvalidatedException) {
            forget(activity)
            onResult(FingerResult.CHANGED)
            return
        } catch (_: Exception) {
            onResult(FingerResult.FAILED)
            return
        }
        val prompt = BiometricPrompt(
            activity,
            ContextCompat.getMainExecutor(activity),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    // using the key proves the fingerprint really opened it
                    val ok = runCatching { result.cryptoObject?.cipher?.doFinal(ByteArray(16)) != null }.getOrDefault(false)
                    onResult(if (ok) FingerResult.OK else FingerResult.FAILED)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    onResult(FingerResult.CANCELLED)
                }
            }
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setNegativeButtonText(cancel)
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    /** Turns fingerprint unlock off on this phone and removes its key. */
    fun forget(context: Context) {
        AppLockStore.setUseFinger(context, false)
        runCatching { store().deleteEntry(KEY) }
    }

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(): SecretKey? = store().getKey(KEY, null) as? SecretKey

    private fun newKey(): SecretKey {
        val spec = KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_CBC)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_PKCS7)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply { init(spec) }.generateKey()
    }
}

/** The activity behind a Compose context, for the fingerprint prompt. */
internal tailrec fun Context.fragmentActivity(): FragmentActivity? = when (this) {
    is FragmentActivity -> this
    is ContextWrapper -> baseContext.fragmentActivity()
    else -> null
}
