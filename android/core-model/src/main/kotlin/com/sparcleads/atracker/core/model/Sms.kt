package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** A sender ID of an SMS company (§5.2 8.1). */
@Serializable
data class SmsSender(
    val id: String,
    @SerialName("sender_id") val senderId: String = "",
    val kind: String = "masking",
    val label: String? = null,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("is_default") val isDefault: Boolean = false
)

/** An SMS company as admins see it: never the key, only a hint. */
@Serializable
data class SmsProvider(
    val id: String,
    val name: String = "",
    @SerialName("send_url") val sendUrl: String = "",
    val method: String = "GET",
    @SerialName("balance_url") val balanceUrl: String? = null,
    @SerialName("number_format") val numberFormat: String = "880",
    @SerialName("success_match") val successMatch: String? = null,
    @SerialName("is_active") val isActive: Boolean = false,
    @SerialName("key_set") val keySet: Boolean = false,
    @SerialName("key_hint") val keyHint: String? = null,
    val senders: List<SmsSender> = emptyList()
)

/** The platform's own SMS or AI, paid with credits (D321). [sender] is only for SMS. */
@Serializable
data class PlatformService(val available: Boolean = false, val on: Boolean = false, val sender: String? = null, val credit: Int = 0)

@Serializable
data class SmsAdmin(
    val settings: JsonObject = JsonObject(emptyMap()),
    @SerialName("module_on") val moduleOn: Boolean = false,
    @SerialName("pg_net") val pgNet: Boolean = true,
    val providers: List<SmsProvider> = emptyList(),
    val platform: PlatformService = PlatformService()
)

@Serializable
data class SmsTestSent(@SerialName("batch_id") val batchId: String, @SerialName("message_id") val messageId: Long)

@Serializable
data class SmsTestResult(
    val status: String = "queued",
    @SerialName("http_status") val httpStatus: Int? = null,
    val response: String? = null,
    val error: String? = null
)

@Serializable
data class SmsBalance(
    val available: Boolean = false,
    val provider: String? = null,
    val balance: Double? = null,
    val raw: String? = null,
    @SerialName("read_at") val readAt: String? = null,
    val waiting: Boolean = false,
    val low: Int = 500,
    @SerialName("is_low") val isLow: Boolean = false
)

/** SMS length, the same rule as the server's `sms_parts` (§5.2 8.3). */
object SmsLength {
    private const val GSM_DOUBLE = "^{}\\[]~|"

    fun unicode(text: String): Boolean = text.any { it.code !in 0x01..0x7E }

    fun parts(text: String): Int {
        if (text.isEmpty()) return 0
        return if (unicode(text)) {
            val n = text.codePointCount(0, text.length)
            if (n <= 70) 1 else (n + 66) / 67
        } else {
            val n = text.length + text.count { it in GSM_DOUBLE }
            if (n <= 160) 1 else (n + 152) / 153
        }
    }
}

/** One person who will get the SMS (`lead_sms_preview` names). */
@Serializable
data class SmsName(
    @SerialName("lead_id") val leadId: String,
    val name: String = "",
    val phone: String = "",
    val alt: Boolean = false,
    val before: Boolean = false
)

@Serializable
data class SmsFirst(@SerialName("lead_id") val leadId: String, val name: String = "", val phone: String = "", val body: String? = null)

/** Counts for the SMS Center (`lead_sms_preview`, §5.2 8.4). */
@Serializable
data class SmsPreview(
    val selected: Int = 0,
    val visible: Int = 0,
    @SerialName("other_group") val otherGroup: Int = 0,
    @SerialName("no_number") val noNumber: Int = 0,
    @SerialName("same_number") val sameNumber: Int = 0,
    @SerialName("alt_used") val altUsed: Int = 0,
    @SerialName("got_sms_before") val gotBefore: Int = 0,
    val stopped: Int = 0,
    @SerialName("will_get") val willGet: Int = 0,
    val capped: Boolean = false,
    val limit: Int = 5000,
    val parts: Int = 0,
    /** Letters of the STOP link added at the end of each SMS (0 when Messaging rules have it off). */
    @SerialName("stop_len") val stopLen: Int = 0,
    /** Credits left when the platform's SMS is used; null with an own SMS company. */
    val credit: Int? = null,
    val first: SmsFirst? = null,
    val names: List<SmsName> = emptyList()
) {
    /** More parts than credits: the server would refuse this send. */
    val shortOfCredit: Boolean get() = credit != null && parts > credit
}

@Serializable
data class SmsBadNumber(
    val id: String,
    val name: String = "",
    val phone: String? = null,
    @SerialName("alt_phone") val altPhone: String? = null,
    val why: String = ""
)

@Serializable
data class SmsSendResult(
    @SerialName("batch_id") val batchId: String,
    val queued: Int = 0,
    val parts: Int = 0,
    val skipped: Int = 0,
    @SerialName("scheduled_at") val scheduledAt: String? = null
)

@Serializable
data class SmsRow(
    val id: Long,
    @SerialName("lead_id") val leadId: String? = null,
    val name: String? = null,
    val phone: String = "",
    val status: String = "queued",
    val parts: Int = 1,
    val error: String? = null,
    val at: String? = null,
    @SerialName("not_before") val notBefore: String? = null,
    /** "delivered" or "undelivered" once the SMS company reported it. */
    val delivery: String? = null,
    @SerialName("delivery_note") val deliveryNote: String? = null
)

/** One send in the SMS history (§5.2 8.7). */
@Serializable
data class SmsBatch(
    val id: String,
    val audience: String = "leads",
    val group: String? = null,
    val name: String? = null,
    @SerialName("filter_label") val filterLabel: String? = null,
    val message: String = "",
    val sender: String = "",
    @SerialName("sender_kind") val senderKind: String = "masking",
    val total: Int = 0,
    val status: String = "sending",
    @SerialName("scheduled_at") val scheduledAt: String? = null,
    @SerialName("created_at") val createdAt: String = "",
    val by: String? = null,
    val sent: Int = 0,
    val failed: Int = 0,
    val waiting: Int = 0,
    val cancelled: Int = 0,
    /** Reported by the SMS company (D312); both 0 when it does not report. */
    val delivered: Int = 0,
    val undelivered: Int = 0,
    @SerialName("parts_sent") val partsSent: Int = 0,
    val rows: List<SmsRow> = emptyList()
)

@Serializable
data class LeadSms(
    val id: Long,
    @SerialName("batch_id") val batchId: String,
    val body: String = "",
    val status: String = "",
    val sender: String = "",
    val at: String? = null,
    val by: String? = null
)

/** The fields a lead SMS may use (§5.2 8.4). */
object SmsFields {
    val all = listOf("{first_name}", "{name}", "{course}", "{stage}", "{student_id}", "{fee_due}", "{owner}", "{owner_phone}")
}

/** AI drafts for the SMS Center (D313). [status]: pending, working, done or failed. */
@Serializable
data class SmsAiResult(
    val status: String = "pending",
    val drafts: List<String> = emptyList(),
    /** "What should we SMS today?" (D332): the groups the AI picked, and the ones it left. */
    val suggestions: List<SmsAiGroup> = emptyList(),
    val others: List<SmsAiGroup> = emptyList()
) {
    val waiting: Boolean get() = status == "pending" || status == "working"
}

/** A group of leads for an SMS today. [group] is active, not_now or admitted; [skipped] got an SMS lately. */
@Serializable
data class SmsAiGroup(
    val key: String,
    val group: String = "active",
    val count: Int = 0,
    val skipped: Int = 0,
    val why: String = "",
    val message: String = ""
)
