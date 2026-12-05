package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** What this person may do with referrals (§6.1 12.1). */
@Serializable
data class ReferralAccess(val view: Boolean = false, val manage: Boolean = false, val rewards: Boolean = false)

@Serializable
data class ReferrerRow(
    val id: String,
    val name: String,
    val phone: String? = null,
    val whatsapp: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("has_course") val hasCourse: Boolean = true,
    @SerialName("passing_year") val passingYear: Int? = null,
    val referrals: Int = 0,
    val new: Int = 0,
    val leads: Int = 0,
    val admitted: Int = 0,
    @SerialName("last_referral_at") val lastReferralAt: String? = null
)

@Serializable
data class ReferrerList(
    val rows: List<ReferrerRow> = emptyList(),
    val more: Boolean = false,
    @SerialName("can_manage") val canManage: Boolean = false,
    @SerialName("can_rewards") val canRewards: Boolean = false,
    val total: Int = 0,
    @SerialName("referred_month") val referredMonth: Int = 0,
    @SerialName("admitted_month") val admittedMonth: Int = 0,
    @SerialName("rewards_due") val rewardsDue: Long? = null,
    @SerialName("inbox_new") val inboxNew: Int = 0
)

@Serializable
data class LeadRef(val id: String, val name: String)

@Serializable
data class ReferrerCounts(
    val referrals: Int = 0,
    val leads: Int = 0,
    val admitted: Int = 0,
    @SerialName("reward_due") val rewardDue: Long? = null
)

@Serializable
data class ReferralItem(
    val id: String,
    val name: String,
    val phone: String = "",
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    val status: String = "new",
    @SerialName("reject_reason") val rejectReason: String? = null,
    val channel: String = "staff",
    @SerialName("created_at") val createdAt: String = "",
    @SerialName("lead_id") val leadId: String? = null
)

@Serializable
data class ReferredLead(
    val id: String,
    val name: String,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("admitted_at") val admittedAt: String? = null,
    val visible: Boolean = false,
    val thanked: Boolean = false
)

@Serializable
data class RewardItem(
    val id: String,
    val kind: String = "admission",
    @SerialName("tier_at") val tierAt: Int? = null,
    val amount: Long = 0,
    val status: String = "due",
    val flagged: String? = null,
    @SerialName("paid_at") val paidAt: String? = null,
    val method: String? = null,
    val note: String? = null,
    @SerialName("created_at") val createdAt: String = "",
    val lead: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null
)

@Serializable
data class ReferrerEvent(
    val id: Long,
    val kind: String,
    val body: String? = null,
    val data: JsonObject = JsonObject(emptyMap()),
    val by: String? = null,
    val at: String = ""
)

@Serializable
data class ReferrerPage(
    val id: String,
    val name: String,
    val phone: String? = null,
    val whatsapp: String? = null,
    val email: String? = null,
    @SerialName("course_id") val courseId: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("course_name_old") val courseNameOld: String? = null,
    val session: String? = null,
    @SerialName("passing_year") val passingYear: Int? = null,
    @SerialName("student_ref") val studentRef: String? = null,
    val notes: String? = null,
    @SerialName("ref_code") val refCode: String = "",
    val deleted: Boolean = false,
    val lead: LeadRef? = null,
    @SerialName("can_manage") val canManage: Boolean = false,
    @SerialName("can_rewards") val canRewards: Boolean = false,
    val counts: ReferrerCounts = ReferrerCounts(),
    val referrals: List<ReferralItem> = emptyList(),
    val leads: List<ReferredLead> = emptyList(),
    val rewards: List<RewardItem>? = null,
    val history: List<ReferrerEvent> = emptyList()
) {
    /** Admitted referred leads not thanked yet (🙏 Say thanks). */
    val toThank get() = leads.filter { it.admittedAt != null && !it.thanked }

    fun courseLabel(bangla: Boolean): String? = (if (bangla && !courseBn.isNullOrBlank()) courseBn else course) ?: courseNameOld
}

/** A lead that already has the number of a referral (names only when the caller may see it). */
@Serializable
data class LeadHint(
    val exists: Boolean = true,
    val id: String? = null,
    val name: String? = null,
    val assignee: String? = null,
    val referrer: String? = null
)

@Serializable
data class ReferralAddResult(val id: String, val lead: LeadHint? = null)

@Serializable
data class InboxRow(
    val id: String,
    val name: String,
    val phone: String,
    @SerialName("course_id") val courseId: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    val area: String? = null,
    val note: String? = null,
    val channel: String = "staff",
    val status: String = "new",
    @SerialName("reject_reason") val rejectReason: String? = null,
    @SerialName("created_at") val createdAt: String = "",
    @SerialName("referrer_id") val referrerId: String,
    val referrer: String = "",
    val by: String? = null,
    @SerialName("handled_by") val handledBy: String? = null,
    @SerialName("handled_at") val handledAt: String? = null,
    @SerialName("lead_id") val leadId: String? = null,
    @SerialName("link_courses") val linkCourses: List<String> = emptyList(),
    val existing: LeadHint? = null
)

@Serializable
data class ReferralInbox(
    @SerialName("can_manage") val canManage: Boolean = false,
    val new: Int = 0,
    val handled: Int = 0,
    val rows: List<InboxRow> = emptyList()
)

@Serializable
data class CreditResult(
    val ok: Boolean = false,
    val confirm: Boolean = false,
    val current: String? = null,
    @SerialName("lead_id") val leadId: String? = null
)

@Serializable
data class TopReferrer(
    val id: String,
    val name: String,
    val course: String? = null,
    @SerialName("passing_year") val passingYear: Int? = null,
    val referrals: Int = 0,
    val leads: Int = 0,
    val admitted: Int = 0
)

@Serializable
data class ReferrerPick(
    val id: String,
    val name: String,
    val phone: String? = null,
    val course: String? = null,
    @SerialName("passing_year") val passingYear: Int? = null
)

@Serializable
data class LeadReferrer(
    val referrer: LeadRef? = null,
    @SerialName("can_view") val canView: Boolean = false,
    @SerialName("can_set") val canSet: Boolean = false
)

@Serializable
data class ThanksText(val message: String = "", val phone: String? = null)

@Serializable
data class ReferrerImportResult(
    val added: Int = 0,
    val updated: Int = 0,
    val there: Int = 0,
    val failed: Int = 0,
    val errors: List<ImportRowError> = emptyList()
)

@Serializable
data class ImportRowError(val row: Int, val error: String)

@Serializable
data class DupRef(
    val id: String,
    val name: String,
    val phone: String? = null,
    val referrals: Int = 0,
    @SerialName("created_at") val createdAt: String = ""
)

@Serializable
data class DuplicatePair(val a: DupRef, val b: DupRef) {
    /** Keep the one with more referrals, else the older (§6.2 13.7). */
    val keep get() = if (a.referrals != b.referrals) {
        (if (a.referrals > b.referrals) a else b)
    } else if (a.createdAt <= b.createdAt) {
        a
    } else {
        b
    }
}

/** One bonus: at N confirmed admissions, once (§6.1 12.3 item 2). */
data class RewardTier(val at: Int, val amount: Int)

/** Settings → Referrals (`app_settings.referrals`). */
data class ReferralSettings(
    val rewardsOn: Boolean = false,
    val amount: Int = 0,
    val byCourse: Map<String, Int> = emptyMap(),
    val tiers: List<RewardTier> = emptyList(),
    val thanksBn: String = "",
    val thanksEn: String = "",
    val linksOn: Boolean = true
) {
    fun amountFor(courseId: String?): Int = courseId?.let { byCourse[it] } ?: amount

    fun toJson(): JsonObject = buildJsonObject {
        put("rewards_on", rewardsOn)
        put("amount", amount)
        put("by_course", JsonObject(byCourse.mapValues { JsonPrimitive(it.value) }))
        put(
            "tiers",
            JsonArray(
                tiers.sortedBy { it.at }.distinctBy { it.at }.map {
                    buildJsonObject {
                        put("at", it.at)
                        put("amount", it.amount)
                    }
                }
            )
        )
        put("thanks_bn", thanksBn)
        put("thanks_en", thanksEn)
        put("links_on", linksOn)
    }

    companion object {
        fun fromJson(o: JsonObject): ReferralSettings {
            fun int(k: String) = (o[k] as? JsonPrimitive)?.intOrNull ?: 0
            fun str(k: String) = (o[k] as? JsonPrimitive)?.content ?: ""
            return ReferralSettings(
                rewardsOn = (o["rewards_on"] as? JsonPrimitive)?.content == "true",
                amount = int("amount"),
                byCourse = (o["by_course"] as? JsonObject)?.mapNotNull { (k, v) ->
                    (v as? JsonPrimitive)?.intOrNull?.let { k to it }
                }?.toMap() ?: emptyMap(),
                tiers = (o["tiers"] as? JsonArray)?.mapNotNull { t ->
                    val x = t as? JsonObject ?: return@mapNotNull null
                    val at = x["at"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
                    RewardTier(at, x["amount"]?.jsonPrimitive?.intOrNull ?: 0)
                }.orEmpty().sortedBy { it.at },
                thanksBn = str("thanks_bn"),
                thanksEn = str("thanks_en"),
                linksOn = (o["links_on"] as? JsonPrimitive)?.content != "false"
            )
        }
    }
}

/** Columns of a referrer file (§6.2 13.6, reduced) and the header words that point to them. */
enum class ReferrerColumn(val key: String, val aliases: List<String>) {
    NAME("name", listOf("name", "full name", "student name", "নাম")),
    WHATSAPP("whatsapp", listOf("whatsapp", "whatsapp number", "wa", "হোয়াটসঅ্যাপ")),
    PHONE("phone", listOf("phone", "mobile", "phone number", "mobile number", "contact", "ফোন", "মোবাইল")),
    PASSING_YEAR("passing_year", listOf("passing year", "year", "pass year", "পাসের সাল", "সাল")),
    SESSION("session", listOf("session", "সেশন")),
    STUDENT_REF("student_ref", listOf("roll", "student id", "id", "registration", "রোল", "আইডি")),
    COURSE("course_name", listOf("course", "program", "class", "department", "কোর্স", "শ্রেণি"));

    companion object {
        /** Exact header words first, then a header that contains a word; a column is used once. */
        fun guess(headers: List<String>): Map<ReferrerColumn, Int> {
            val norm = headers.map { it.trim().lowercase().replace(Regex("[_*:]+"), " ").replace(Regex("\\s+"), " ").trim() }
            val out = linkedMapOf<ReferrerColumn, Int>()
            for (pass in 0..1) {
                for (f in entries) {
                    if (f in out) continue
                    val idx = norm.indices.firstOrNull { i ->
                        i !in out.values && f.aliases.any { a -> if (pass == 0) norm[i] == a else norm[i].contains(a) }
                    }
                    if (idx != null) out[f] = idx
                }
            }
            return out
        }

        /** The rows sent to `referrers_import`: only mapped columns, blank cells left out. */
        fun rows(data: List<List<String>>, mapping: Map<ReferrerColumn, Int>): JsonArray = JsonArray(
            data.map { row ->
                buildJsonObject {
                    mapping.forEach { (col, i) ->
                        row.getOrNull(i)?.trim()?.takeIf { it.isNotEmpty() }?.let { put(col.key, it) }
                    }
                }
            }
        )
    }
}

// ---------------------------------------------------------------------------
// Referral links (§6.3, 6-B)
// ---------------------------------------------------------------------------

@Serializable
data class LinkCourse(val id: String, val name: String, @SerialName("name_bn") val nameBn: String? = null)

@Serializable
data class ReferralLink(
    val code: String,
    val main: Boolean = false,
    val courses: List<LinkCourse> = emptyList(),
    @SerialName("show_info") val showInfo: Boolean = true,
    @SerialName("hide_name") val hideName: Boolean = false,
    @SerialName("was_main") val wasMain: Boolean = false,
    val opens: Int = 0,
    val forms: Int = 0,
    val admitted: Int = 0
)

@Serializable
data class ReferralLinks(val on: Boolean = true, val links: List<ReferralLink> = emptyList())

@Serializable
data class MadeLink(val code: String, val main: Boolean = false)

/** Public page addresses: https://<web host>/i/<slug>/refer/<code>. */
object ReferLink {
    fun url(base: String, code: String): String = base.trimEnd('/') + "/" + code

    /** The results base the app already knows (…/i/<slug>/results/) → the refer base. */
    fun baseFromResults(resultsBase: String?): String? =
        resultsBase?.takeIf { it.contains("/i/") }?.let { it.substringBeforeLast("/results").trimEnd('/') + "/refer/" }

    fun firstName(name: String): String = name.trim().split(Regex("\\s+")).firstOrNull().orEmpty()
}
