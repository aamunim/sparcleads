package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// The applicant self-service link (§6.4, 6-C).

@Serializable
data class SelfSession(val at: String, val phone: String? = null, val device: String? = null, val active: Boolean = false)

@Serializable
data class SelfLinkStatus(
    val on: Boolean = false,
    @SerialName("can_send") val canSend: Boolean = false,
    val active: Boolean = false,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("last_opened_at") val lastOpenedAt: String? = null,
    val opens: Int = 0,
    /** The applicant's form: null (not started), draft or submitted (D316). */
    val form: String? = null,
    @SerialName("form_at") val formAt: String? = null,
    @SerialName("files_waiting") val filesWaiting: Int = 0,
    val sessions: List<SelfSession> = emptyList()
)

@Serializable
data class SelfLinkIssued(val token: String, @SerialName("expires_at") val expiresAt: String)

object SelfLink {
    /** The results base the app knows (https://<host>/i/<slug>/results/) → https://<host>/a/. */
    fun base(resultsBase: String?): String? = resultsBase?.takeIf { it.contains("/i/") }?.let { it.substringBefore("/i/") + "/a/" }

    fun url(base: String, token: String): String = base.trimEnd('/') + "/" + token

    /** A short device name from the browser's user agent. */
    fun device(userAgent: String?): String? {
        val ua = userAgent ?: return null
        return when {
            ua.contains("iPhone") -> "iPhone"
            ua.contains("Android") -> "Android"
            ua.contains("Windows") -> "Windows"
            ua.contains("Mac OS") -> "Mac"
            else -> null
        }
    }
}
