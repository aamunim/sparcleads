package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Fair / event mode (§6.5, 6-D).

@Serializable
data class EventsAccess(val manage: Boolean = false, val capture: Boolean = false, val report: Boolean = false) {
    val any get() = manage || capture || report
}

@Serializable
data class EventRow(
    val id: String,
    val name: String,
    @SerialName("start_at") val startAt: String,
    @SerialName("end_at") val endAt: String,
    val venue: String? = null,
    val live: Boolean = false,
    /** planned | live | ended | closed */
    val state: String = "planned",
    val leads: Int = 0,
    val admitted: Int = 0,
    val mine: Boolean = false
)

@Serializable
data class EventStaff(val id: String, val name: String? = null)

@Serializable
data class CostItem(val label: String = "", val amount: Double = 0.0)

@Serializable
data class EventDetail(
    val id: String,
    val name: String,
    @SerialName("start_at") val startAt: String,
    @SerialName("end_at") val endAt: String,
    val venue: String? = null,
    @SerialName("map_link") val mapLink: String? = null,
    @SerialName("source_id") val sourceId: String? = null,
    @SerialName("campaign_id") val campaignId: String? = null,
    @SerialName("academic_year_id") val academicYearId: String? = null,
    @SerialName("course_ids") val courseIds: List<String> = emptyList(),
    @SerialName("capture_fields") val captureFields: List<String> = listOf("course", "area", "education"),
    @SerialName("qr_enabled") val qrEnabled: Boolean = true,
    val code: String = "",
    @SerialName("assign_mode") val assignMode: String = "capturer",
    val cost: Double = 0.0,
    @SerialName("cost_items") val costItems: List<CostItem> = emptyList(),
    val status: String = "open",
    val notes: String? = null,
    val live: Boolean = false,
    val staff: List<EventStaff> = emptyList(),
    val captured: Int = 0,
    val mine: Int = 0,
    val pool: Int = 0,
    @SerialName("can_manage") val canManage: Boolean = false,
    @SerialName("can_capture") val canCapture: Boolean = false,
    val institution: EventInstitution? = null,
    val follow: EventFollow? = null
)

/** The name and look for the printed poster (D320). */
@Serializable
data class EventInstitution(
    val id: String,
    val name: String = "",
    @SerialName("name_bn") val nameBn: String? = null,
    val accent: String? = null,
    @SerialName("logo_path") val logoPath: String? = null
)

/** What happens to the visitors after the event (§6.5.5, D334), and what became of it so far. */
@Serializable
data class EventFollow(
    /** The shared SMS template; null = no SMS. */
    val sms: String? = null,
    @SerialName("sms_name") val smsName: String? = null,
    /** "10:00" on the next working day; null = no call is set. */
    @SerialName("call_at") val callAt: String? = null,
    @SerialName("hot_today") val hotToday: Boolean = true,
    val calls: Int = 0,
    val sent: Int = 0,
    @SerialName("not_sent") val notSent: Int = 0
) {
    val on get() = sms != null || callAt != null
}

@Serializable
data class EventSmsTemplate(val id: String, val name: String = "", val body: String = "")

@Serializable
data class EventFollowOptions(val sms: Boolean = false, val templates: List<EventSmsTemplate> = emptyList())

/** What the editor sends to `event_save`. */
data class EventDraft(
    val name: String = "",
    val startAt: String = "",
    val endAt: String = "",
    val venue: String = "",
    val mapLink: String = "",
    val courseIds: List<String> = emptyList(),
    val captureFields: List<String> = listOf("course", "area", "education"),
    val qrEnabled: Boolean = true,
    val assignMode: String = "capturer",
    val cost: String = "",
    val notes: String = "",
    val staff: List<String> = emptyList(),
    val follow: EventFollow = EventFollow(callAt = CALL_TIMES[1])
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("name", name.trim())
        put("start_at", startAt)
        put("end_at", endAt)
        put("venue", venue.trim())
        put("map_link", mapLink.trim())
        put("course_ids", buildJsonArray { courseIds.forEach { add(kotlinx.serialization.json.JsonPrimitive(it)) } })
        put("capture_fields", buildJsonArray { captureFields.forEach { add(kotlinx.serialization.json.JsonPrimitive(it)) } })
        put("qr_enabled", qrEnabled)
        put("assign_mode", assignMode)
        put("cost", cost.toDoubleOrNull() ?: 0.0)
        put("notes", notes.trim())
        put(
            "follow",
            buildJsonObject {
                put("sms", follow.sms)
                put("call_at", follow.callAt)
                put("hot_today", follow.hotToday)
            }
        )
        put("staff", buildJsonArray { staff.forEach { add(kotlinx.serialization.json.JsonPrimitive(it)) } })
    }

    companion object {
        val CALL_TIMES = listOf("09:00", "10:00", "11:00", "12:00", "15:00", "17:00")
        val FIELDS = listOf("course", "area", "education", "guardian_phone", "note", "rating")

        fun from(d: EventDetail) = EventDraft(
            name = d.name,
            startAt = d.startAt,
            endAt = d.endAt,
            venue = d.venue.orEmpty(),
            mapLink = d.mapLink.orEmpty(),
            courseIds = d.courseIds,
            captureFields = d.captureFields,
            qrEnabled = d.qrEnabled,
            assignMode = d.assignMode,
            cost = if (d.cost == 0.0) "" else d.cost.toBigDecimal().stripTrailingZeros().toPlainString(),
            notes = d.notes.orEmpty(),
            staff = d.staff.map { it.id },
            follow = d.follow ?: EventFollow()
        )
    }
}

@Serializable
data class RecentCapture(val by: String? = null, val at: String? = null)

@Serializable
data class CaptureResult(
    val ok: Boolean = false,
    @SerialName("lead_id") val leadId: String? = null,
    @SerialName("is_new") val isNew: Boolean = false,
    val name: String? = null,
    val visible: Boolean = false,
    val recent: RecentCapture? = null
)

@Serializable
data class PhoneHint(
    val known: Boolean = false,
    val visible: Boolean = false,
    val id: String? = null,
    val name: String? = null,
    val stage: String? = null,
    val with: String? = null
)

@Serializable
data class EventLeadRow(
    @SerialName("lead_id") val leadId: String,
    val name: String,
    val channel: String = "staff",
    @SerialName("is_new") val isNew: Boolean = true,
    val rating: String? = null,
    val at: String,
    val by: String? = null,
    val assigned: String? = null,
    val admitted: Boolean = false
)

@Serializable
data class SharePlanRow(@SerialName("user_id") val userId: String, val name: String? = null, val leads: Int = 0)

@Serializable
data class ClosePlan(val plan: List<SharePlanRow> = emptyList(), val closed: Boolean = false)

@Serializable
data class EventCountRow(val name: String? = null, @SerialName("name_bn") val nameBn: String? = null, val n: Int = 0)

@Serializable
data class EventHourRow(val hour: Int, val n: Int = 0)

@Serializable
data class EventFunnel(val contacted: Int = 0, val admitted: Int = 0, @SerialName("not_now") val notNow: Int = 0)

@Serializable
data class EventReport(
    val total: Int = 0,
    val new: Int = 0,
    @SerialName("met_again") val metAgain: Int = 0,
    val qr: Int = 0,
    @SerialName("by_staff") val byStaff: List<EventCountRow> = emptyList(),
    @SerialName("by_course") val byCourse: List<EventCountRow> = emptyList(),
    @SerialName("by_hour") val byHour: List<EventHourRow> = emptyList(),
    @SerialName("by_rating") val byRating: Map<String, Int> = emptyMap(),
    val funnel: EventFunnel = EventFunnel(),
    @SerialName("met_again_admitted") val metAgainAdmitted: Int = 0,
    val cost: Double = 0.0,
    @SerialName("cost_per_lead") val costPerLead: Double? = null,
    @SerialName("cost_per_admission") val costPerAdmission: Double? = null
)

/** One event of `events_compare` (D320). */
@Serializable
data class EventCompareRow(
    val id: String,
    val name: String,
    @SerialName("start_at") val startAt: String,
    val total: Int = 0,
    val new: Int = 0,
    @SerialName("met_again") val metAgain: Int = 0,
    val qr: Int = 0,
    val contacted: Int = 0,
    val admitted: Int = 0,
    val cost: Double = 0.0,
    @SerialName("cost_per_lead") val costPerLead: Double? = null,
    @SerialName("cost_per_admission") val costPerAdmission: Double? = null
)

@Serializable
data class EventCompare(val years: List<Int> = emptyList(), val rows: List<EventCompareRow> = emptyList())

/** What the events are put side by side by. */
enum class EventMeasure(val lowIsGood: Boolean = false, val money: Boolean = false) {
    LEADS,
    ADMITTED,
    RATE,
    COST_PER_LEAD(lowIsGood = true, money = true),
    COST_PER_ADMISSION(lowIsGood = true, money = true);

    /** Null when there is nothing to divide by; such an event goes last. */
    fun of(r: EventCompareRow): Double? = when (this) {
        LEADS -> r.total.toDouble()
        ADMITTED -> r.admitted.toDouble()
        RATE -> if (r.new > 0) r.admitted * 100.0 / r.new else null
        COST_PER_LEAD -> r.costPerLead?.takeIf { r.cost > 0 }
        COST_PER_ADMISSION -> r.costPerAdmission?.takeIf { r.cost > 0 }
    }

    /** The best event first. */
    fun sort(rows: List<EventCompareRow>): List<EventCompareRow> =
        rows.sortedWith(compareBy(nullsLast<Double>()) { r -> of(r)?.let { if (lowIsGood) it else -it } })
}

object EventLink {
    /** https://<host>/i/<slug>/results/ → https://<host>/e/<code> */
    fun url(resultsBase: String?, code: String): String? =
        resultsBase?.takeIf { it.contains("/i/") }?.let { it.substringBefore("/i/") + "/e/" + code }

    /** "2026-12-05T04:00:00+00:00" ↔ "2026-12-05 10:00" in the institution's zone. */
    fun toLocal(iso: String, zone: java.time.ZoneId): String = runCatching {
        java.time.OffsetDateTime.parse(iso).atZoneSameInstant(zone).toLocalDateTime().toString().replace('T', ' ').take(16)
    }.getOrDefault("")

    fun fromLocal(text: String, zone: java.time.ZoneId): String? = runCatching {
        java.time.LocalDateTime.parse(text.trim().replace(' ', 'T')).atZone(zone).toOffsetDateTime().toString()
    }.getOrNull()
}
