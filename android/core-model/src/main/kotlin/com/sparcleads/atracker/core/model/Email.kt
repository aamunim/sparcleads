package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** The institution's email account (§5.6.2) as admins see it: never the key, only a hint. */
@Serializable
data class EmailProvider(
    val id: String,
    val kind: String = "resend",
    @SerialName("from_name") val fromName: String = "",
    @SerialName("from_address") val fromAddress: String = "",
    @SerialName("reply_to") val replyTo: String? = null,
    @SerialName("is_active") val isActive: Boolean = false,
    @SerialName("key_set") val keySet: Boolean = false,
    @SerialName("key_hint") val keyHint: String? = null
)

/** An address that bounced or complained, so emails to it stop (§5.6.8). */
@Serializable
data class EmailSuppressed(val email: String, val reason: String = "manual", val until: String? = null, val at: String? = null)

/** `email_admin_get`: Settings → Email. */
@Serializable
data class EmailAdmin(
    val settings: JsonObject = JsonObject(emptyMap()),
    @SerialName("module_on") val moduleOn: Boolean = false,
    @SerialName("pg_net") val pgNet: Boolean = true,
    @SerialName("unsubscribe_link") val unsubscribeLink: Boolean = false,
    val providers: List<EmailProvider> = emptyList(),
    val suppressed: List<EmailSuppressed> = emptyList(),
    @SerialName("sent_today") val sentToday: Int = 0
)

/** `email_send` and `email_status`: where one email is. */
@Serializable
data class EmailState(
    val id: Long,
    val status: String = "queued",
    val error: String? = null,
    @SerialName("http_status") val httpStatus: Int? = null,
    @SerialName("not_before") val notBefore: String? = null
) {
    val done: Boolean get() = status in setOf("sent", "failed", "cancelled")
}

/** One email on the lead page. */
@Serializable
data class LeadEmail(
    val id: Long,
    val to: String = "",
    val subject: String = "",
    val status: String = "queued",
    val error: String? = null,
    val at: String? = null,
    val by: String? = null
)

@Serializable
data class LeadEmails(val suppressed: Boolean = false, val items: List<LeadEmail> = emptyList())
