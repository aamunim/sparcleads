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
    @SerialName("key_hint") val keyHint: String? = null,
    @SerialName("smtp_host") val smtpHost: String? = null,
    @SerialName("smtp_port") val smtpPort: Int? = null,
    @SerialName("smtp_user") val smtpUser: String? = null,
    /** The secret end of the address this service reports deliveries and bounces to (D315). */
    @SerialName("hook_token") val hookToken: String? = null,
    @SerialName("hook_signed") val hookSigned: Boolean = false,
    @SerialName("last_event_at") val lastEventAt: String? = null,
    /** What the daily look at the sender's domain found (D380); null before the first one. */
    @SerialName("domain_checks") val domainChecks: List<EmailDomainCheck>? = null,
    @SerialName("domain_checked_at") val domainCheckedAt: String? = null
) {
    /** Which of SPF and DKIM were not there; one that cannot be told from outside is not counted. */
    val domainMissing: List<String>
        get() = domainChecks.orEmpty().filter { it.key != "dmarc" && it.state in setOf("missing", "double") }.map { it.key.uppercase() }
}

/** What `email-domain` found in the sender's domain (D367). `error`: "dns", "server" or the reason in words. */
@Serializable
data class EmailDomain(
    val domain: String = "",
    /** The address is of a mailbox company (gmail.com …), whose records nobody else can set. */
    val mailbox: Boolean = false,
    val checks: List<EmailDomainCheck> = emptyList(),
    val error: String? = null
) {
    /** SPF and DKIM decide whether an email is trusted; DMARC only says what to do with the rest. */
    val ready: Boolean get() = checks.filter { it.key != "dmarc" }.let { l -> l.isNotEmpty() && l.all { it.state == "ok" } }
}

/** [key] spf, dkim or dmarc; [state] ok, missing, unknown (cannot be told from outside) or double (two SPF records). */
@Serializable
data class EmailDomainCheck(val key: String, val state: String = "unknown", val host: String = "", val found: String? = null)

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
    val by: String? = null,
    /** delivered, delayed, bounced or complained; null while the email service said nothing. */
    val delivery: String? = null,
    /** Only for an email to many leads, while the institution counts opens (D331). */
    @SerialName("opened_at") val openedAt: String? = null,
    @SerialName("clicked_at") val clickedAt: String? = null
)

@Serializable
data class LeadEmails(val suppressed: Boolean = false, val items: List<LeadEmail> = emptyList())

/** A file put up for an email (D314). */
data class EmailFile(val id: String, val name: String, val size: Int)

object EmailFiles {
    const val MAX_FILES = 5
    const val MAX_BYTES = 10 * 1024 * 1024
    val TYPES = listOf(
        "application/pdf",
        "image/jpeg",
        "image/png",
        "image/webp",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    )

    /** Whether one more file of [size] bytes still fits. */
    fun fits(files: List<EmailFile>, size: Int): Boolean = files.size < MAX_FILES && size > 0 && files.sumOf { it.size } + size <= MAX_BYTES
}

@Serializable
data class EmailTo(@SerialName("lead_id") val leadId: String, val name: String = "", val email: String = "")

@Serializable
data class EmailFirst(val name: String = "", val email: String = "", val subject: String = "", val body: String = "")

/** Counts for an email to many leads (`lead_email_preview`). */
@Serializable
data class EmailPreview(
    val selected: Int = 0,
    @SerialName("other_group") val otherGroup: Int = 0,
    @SerialName("no_email") val noEmail: Int = 0,
    @SerialName("same_email") val sameEmail: Int = 0,
    val stopped: Int = 0,
    @SerialName("will_get") val willGet: Int = 0,
    @SerialName("left_today") val leftToday: Int = 0,
    @SerialName("daily_cap") val dailyCap: Int = 0,
    val first: EmailFirst? = null,
    val names: List<EmailTo> = emptyList()
) {
    /** How many wait for the next days because of the daily limit. */
    val later: Int get() = (willGet - leftToday).coerceAtLeast(0)
}

@Serializable
data class EmailBulkSent(@SerialName("batch_id") val batchId: String, val queued: Int = 0, val skipped: Int = 0)

@Serializable
data class EmailBatchRow(
    val id: Long,
    @SerialName("lead_id") val leadId: String? = null,
    val name: String? = null,
    val email: String = "",
    val status: String = "queued",
    val error: String? = null,
    val at: String? = null,
    @SerialName("not_before") val notBefore: String? = null,
    val delivery: String? = null,
    @SerialName("delivery_note") val deliveryNote: String? = null,
    @SerialName("opened_at") val openedAt: String? = null,
    @SerialName("clicked_at") val clickedAt: String? = null
)

/** One email to many leads, in the history. */
@Serializable
data class EmailBatch(
    val id: String,
    val group: String = "active",
    @SerialName("filter_label") val filterLabel: String? = null,
    val subject: String = "",
    val body: String = "",
    val files: List<String> = emptyList(),
    val total: Int = 0,
    val by: String? = null,
    val at: String = "",
    val stopped: Boolean = false,
    val sent: Int = 0,
    val delivered: Int = 0,
    val bounced: Int = 0,
    val opened: Int = 0,
    val clicked: Int = 0,
    val failed: Int = 0,
    val cancelled: Int = 0,
    val waiting: Int = 0,
    val rows: List<EmailBatchRow> = emptyList()
)
