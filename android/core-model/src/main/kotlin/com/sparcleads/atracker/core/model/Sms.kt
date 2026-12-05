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

@Serializable
data class SmsAdmin(
    val settings: JsonObject = JsonObject(emptyMap()),
    @SerialName("module_on") val moduleOn: Boolean = false,
    @SerialName("pg_net") val pgNet: Boolean = true,
    val providers: List<SmsProvider> = emptyList()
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
