package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** A number in the Lead Bank (§2.14). */
@Serializable
data class BankRow(
    val id: String,
    val name: String? = null,
    val phone: String,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    val area: String? = null,
    val note: String? = null,
    val tags: List<String> = emptyList(),
    val status: String = "new",
    @SerialName("do_not_call") val doNotCall: Boolean = false,
    @SerialName("list_id") val listId: String? = null,
    val list: String? = null,
    @SerialName("times_pulled") val timesPulled: Int = 0,
    @SerialName("returned_at") val returnedAt: String? = null,
    @SerialName("return_reason") val returnReason: String? = null,
    @SerialName("resting_days") val restingDays: Int? = null,
    @SerialName("lead_id") val leadId: String? = null
)

@Serializable
data class BankListCount(val id: String, val name: String, val count: Int = 0)

/** Tiles and the lists of the current tab. */
@Serializable
data class BankSummary(
    val new: Int = 0,
    val returned: Int = 0,
    @SerialName("in_leads") val inLeads: Int = 0,
    val resting: Int = 0,
    val lists: List<BankListCount> = emptyList(),
    @SerialName("no_list") val noList: Int = 0
)

@Serializable
data class BankImportResult(
    val added: Int = 0,
    @SerialName("in_bank") val inBank: Int = 0,
    @SerialName("in_leads") val inLeads: Int = 0,
    val bad: Int = 0
)

@Serializable
data class BankPullResult(
    val created: Int = 0,
    val back: Int = 0,
    val skipped: Int = 0,
    @SerialName("lead_ids") val leadIds: List<String> = emptyList()
)

@Serializable
data class BankReturnResult(val sent: Int = 0, val skipped: Int = 0)

@Serializable
data class BankLine(
    val at: String? = null,
    val outcome: String? = null,
    val note: String? = null,
    val action: String? = null,
    val details: JsonObject? = null,
    val by: String? = null
)

/** The hidden lead of a returned number. */
@Serializable
data class BankLead(
    val id: String,
    val stage: String? = null,
    @SerialName("stage_kind") val stageKind: String? = null,
    @SerialName("lost_reason") val lostReason: String? = null,
    val calls: List<BankLine> = emptyList(),
    @SerialName("calls_count") val callsCount: Int = 0,
    val activity: List<BankLine> = emptyList(),
    @SerialName("activity_count") val activityCount: Int = 0,
    val notes: String? = null
)

/** `bank_history`: the row and, for a returned number, its lead. */
@Serializable
data class BankHistory(
    val id: String,
    val name: String? = null,
    val phone: String,
    val area: String? = null,
    val note: String? = null,
    val status: String = "new",
    @SerialName("do_not_call") val doNotCall: Boolean = false,
    val list: String? = null,
    @SerialName("times_pulled") val timesPulled: Int = 0,
    @SerialName("returned_at") val returnedAt: String? = null,
    @SerialName("return_reason") val returnReason: String? = null,
    @SerialName("resting_days") val restingDays: Int? = null,
    val lead: BankLead? = null
)

/** Reading pasted lines or a file for "📥 Add numbers" (§2.14.3). */
object BankInput {
    /** One entry per line: `01XXXXXXXXX` or `Name, 01YYYYYYYYY` (any order; the mobile is found). */
    fun fromPaste(text: String): List<Map<String, String>> = text.lines().mapNotNull { line ->
        val t = line.trim()
        if (t.isEmpty()) return@mapNotNull null
        val parts = t.split(',', ';', '\t').map { it.trim() }.filter { it.isNotEmpty() }
        val phoneAt = parts.indexOfFirst { p -> p.count { it.isDigit() } >= 10 }
        if (phoneAt < 0) return@mapNotNull mapOf("phone" to t)
        val rest = parts.filterIndexed { i, _ -> i != phoneAt }
        buildMap {
            put("phone", parts[phoneAt])
            rest.getOrNull(0)?.let { put("name", it) }
            rest.getOrNull(1)?.let { put("area", it) }
        }
    }

    /**
     * Rows from a CSV file with a header. The phone column is never the WhatsApp column unless that is
     * the only one. Null when no phone column is found.
     */
    fun fromFile(rows: List<List<String>>): List<Map<String, String>>? {
        val header = rows.firstOrNull() ?: return null
        val map = ImportField.guess(header)
        val phone = map[ImportField.PHONE] ?: map[ImportField.WHATSAPP_NUMBER] ?: return null
        val name = map[ImportField.NAME]
        val area = map[ImportField.AREA]
        val wa = map[ImportField.WHATSAPP_NUMBER]?.takeIf { it != phone }
        return rows.drop(1).map { r ->
            buildMap {
                put("phone", r.getOrElse(phone) { "" }.trim())
                name?.let { r.getOrNull(it)?.trim()?.takeIf(String::isNotEmpty)?.let { v -> put("name", v) } }
                area?.let { r.getOrNull(it)?.trim()?.takeIf(String::isNotEmpty)?.let { v -> put("area", v) } }
                wa?.let { r.getOrNull(it)?.trim()?.takeIf(String::isNotEmpty)?.let { v -> put("whatsapp_number", v) } }
            }
        }.filter { it["phone"].orEmpty().isNotEmpty() }
    }
}
