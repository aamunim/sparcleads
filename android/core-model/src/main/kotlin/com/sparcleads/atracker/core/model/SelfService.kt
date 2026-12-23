package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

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
    val sessions: List<SelfSession> = emptyList(),
    /** The applicant made the link by the public form; the office has not sent one (D333). */
    @SerialName("from_form") val fromForm: Boolean = false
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

/** The `self_service` setting (§6.4.7, D333). [rest] keeps the keys this app does not show. */
data class SelfServiceConfig(
    val expiryDays: Int = 30,
    val codeForAll: Boolean = false,
    val keepAfterNotNow: Boolean = false,
    val form: Boolean = true,
    val papers: Boolean = true,
    val offer: Boolean = true,
    val offerLetter: Boolean = false,
    val termsBn: String = "",
    val termsEn: String = "",
    val payment: Boolean = true,
    val continueOn: Boolean = true,
    val continueSms: Boolean = false,
    val rest: JsonObject = JsonObject(emptyMap())
) {
    fun toJson() = JsonObject(
        rest + mapOf(
            "expiry_days" to JsonPrimitive(expiryDays.coerceIn(DAYS)),
            "require_otp_all" to JsonPrimitive(codeForAll),
            "keep_after_not_now" to JsonPrimitive(keepAfterNotNow),
            "form_on" to JsonPrimitive(form),
            "papers_on" to JsonPrimitive(papers),
            "offer_on" to JsonPrimitive(offer),
            "offer_letter" to JsonPrimitive(offerLetter),
            "offer_terms_bn" to JsonPrimitive(termsBn.trim().take(TERMS_MAX)),
            "offer_terms_en" to JsonPrimitive(termsEn.trim().take(TERMS_MAX)),
            "payment_on" to JsonPrimitive(payment),
            "continue_on" to JsonPrimitive(continueOn),
            "continue_sms" to JsonPrimitive(continueSms)
        )
    )

    companion object {
        val DAYS = 7..90
        const val TERMS_MAX = 3000

        fun from(o: JsonObject): SelfServiceConfig {
            fun on(k: String, d: Boolean) = (o[k] as? JsonPrimitive)?.booleanOrNull ?: d

            fun text(k: String) = (o[k] as? JsonPrimitive)?.contentOrNull.orEmpty()
            return SelfServiceConfig(
                expiryDays = (o["expiry_days"] as? JsonPrimitive)?.intOrNull ?: 30,
                codeForAll = on("require_otp_all", false),
                keepAfterNotNow = on("keep_after_not_now", false),
                form = on("form_on", true),
                papers = on("papers_on", true),
                offer = on("offer_on", true),
                offerLetter = on("offer_letter", false),
                termsBn = text("offer_terms_bn"),
                termsEn = text("offer_terms_en"),
                payment = on("payment_on", true),
                continueOn = on("continue_on", true),
                continueSms = on("continue_sms", false),
                rest = o
            )
        }
    }
}
