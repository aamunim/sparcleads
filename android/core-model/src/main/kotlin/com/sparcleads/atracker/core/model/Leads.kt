package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** One card of the Leads tab (`leads_list` rows, spec §2.4). */
@Serializable
data class LeadRow(
    val id: String,
    val name: String,
    val phone: String? = null,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    @SerialName("whatsapp_username") val whatsappUsername: String? = null,
    @SerialName("stage_id") val stageId: String,
    val rating: String? = null,
    val score: Int? = null,
    @SerialName("assigned_to") val assignedTo: String? = null,
    @SerialName("source_id") val sourceId: String? = null,
    @SerialName("course_ids") val courseIds: List<String> = emptyList(),
    @SerialName("next_follow_up_at") val nextFollowUpAt: String? = null,
    @SerialName("last_contacted_at") val lastContactedAt: String? = null,
    @SerialName("created_at") val createdAt: String,
    @SerialName("closed_at") val closedAt: String? = null,
    /** When the lead came into its present stage (D297): its last stage move, else when it was added. */
    @SerialName("stage_since") val stageSince: String? = null,
    val version: Int = 1,
    val starred: Boolean = false,
    val match: String? = null,
    /** 🔮 AI chance (§7.1 6.4), only for people who may see it. */
    @SerialName("ai_chance") val aiChance: Int? = null,
    @SerialName("ai_level") val aiLevel: String? = null,
    /** Required papers and how many came in (D237); null when the lead is closed or needs none. */
    val papers: PaperCount? = null,
    @SerialName("admitted_at") val admittedAt: String? = null,
    /** What the ⚡ Activity filter found (D238); only while that filter is on. */
    val activity: ActivityHit? = null,
    /** Today's WhatsApp opens (D242); null when none. */
    val wa: WaToday? = null,
    /** The last call or note (D277); null when there is none. */
    @SerialName("last_touch") val lastTouch: LastTouch? = null,
    /** On a grouped list (D308): the group's id or value (null = none), how many leads it has, and a person's name. */
    @SerialName("group_key") val groupKey: String? = null,
    @SerialName("group_n") val groupN: Int? = null,
    @SerialName("group_label") val groupLabel: String? = null
) {
    /** What the card shows under the name: phone, else WhatsApp number or @username. */
    val contact: String? get() = phone ?: whatsappNumber ?: whatsappUsername?.let { "@$it" }
}

/** A call or a note on a lead (D277): the last one on the card, the newest few in the peek sheet. */
@Serializable
data class LastTouch(
    /** "call" or "note". */
    val kind: String,
    val at: String,
    val by: String? = null,
    val outcome: String? = null,
    val direction: String? = null,
    val channel: String? = null,
    @SerialName("duration_sec") val durationSec: Int? = null,
    val text: String? = null
) {
    val isNote: Boolean get() = kind == "note"
    val isWhatsApp: Boolean get() = channel == "whatsapp"
}

@Serializable
data class PaperCount(val required: Int = 0, val received: Int = 0)

@Serializable
data class LeadPage(val rows: List<LeadRow> = emptyList(), val total: Int = 0, val offset: Int = 0, val limit: Int = 30)

/** The full lead row of `lead_get`. */
@Serializable
data class Lead(
    val id: String,
    val name: String,
    val phone: String? = null,
    @SerialName("alt_phone") val altPhone: String? = null,
    @SerialName("extra_phones") val extraPhones: List<String> = emptyList(),
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    @SerialName("whatsapp_username") val whatsappUsername: String? = null,
    val email: String? = null,
    @SerialName("branch_id") val branchId: String? = null,
    val area: String? = null,
    val workplace: String? = null,
    @SerialName("guardian_name") val guardianName: String? = null,
    @SerialName("guardian_phone") val guardianPhone: String? = null,
    @SerialName("guardian_relation") val guardianRelation: String? = null,
    @SerialName("phone_intro") val phoneIntro: String? = null,
    @SerialName("alt_phone_intro") val altPhoneIntro: String? = null,
    @SerialName("guardian_phone_intro") val guardianPhoneIntro: String? = null,
    @SerialName("source_id") val sourceId: String? = null,
    @SerialName("referred_by") val referredBy: String? = null,
    val rating: String? = null,
    val score: Int? = null,
    @SerialName("score_reasons") val scoreReasons: List<ScoreReason>? = null,
    val notes: String? = null,
    @SerialName("stage_id") val stageId: String,
    @SerialName("pipeline_course_id") val pipelineCourseId: String? = null,
    @SerialName("course_ids") val courseIds: List<String> = emptyList(),
    @SerialName("assigned_to") val assignedTo: String? = null,
    @SerialName("next_follow_up_at") val nextFollowUpAt: String? = null,
    @SerialName("created_at") val createdAt: String,
    @SerialName("closed_at") val closedAt: String? = null,
    @SerialName("deleted_at") val deletedAt: String? = null,
    val version: Int = 1,
    /** Custom field values by key (D43). */
    val custom: JsonObject = JsonObject(emptyMap())
)

@Serializable
data class LeadActivity(val action: String, val details: JsonObject = JsonObject(emptyMap()), val at: String, val by: String? = null)

@Serializable
data class LeadDetail(
    val lead: Lead? = null,
    val courses: List<String> = emptyList(),
    val tags: List<String> = emptyList(),
    val activity: List<LeadActivity> = emptyList(),
    @SerialName("can_edit") val canEdit: Boolean = false,
    @SerialName("can_delete") val canDelete: Boolean = false,
    @SerialName("can_assign") val canAssign: Boolean = false,
    /** A merged lead opens the lead it went into. */
    val redirect: String? = null
)

/** One entry of the DuplicateCard (`find_leads_by_contact`, §2.10.2 item 3). */
@Serializable
data class DuplicateLead(
    val id: String,
    val name: String,
    val phone: String? = null,
    val stage: String? = null,
    val owner: String? = null,
    val matched: String? = null,
    @SerialName("can_open") val canOpen: Boolean = false
)

/** Rows of the lookup lists the form and cards need (§2.1.3). */

/** One thing a stage asks for (§2.30): a paper (with [paperId]), a filled [field] or a campus visit. */
@Serializable
data class StageRequirement(val type: String, @SerialName("paper_id") val paperId: String? = null, val field: String? = null) {
    fun toJson(): JsonObject = JsonObject(
        listOfNotNull(
            "type" to JsonPrimitive(type),
            paperId?.let { "paper_id" to JsonPrimitive(it) },
            field?.let { "field" to JsonPrimitive(it) }
        ).toMap()
    )

    companion object {
        /** The built-in lead fields a stage may ask for; own fields are "custom:<key>". */
        val FIELDS = listOf("phone", "email", "area", "course")
        const val MAX = 10
    }
}

/** `stage_check`: what this lead still lacks for a stage, and whether I may move it anyway. */
@Serializable
data class StageCheck(val missing: List<String> = emptyList(), @SerialName("can_override") val canOverride: Boolean = false)

@Serializable
data class Stage(
    val id: String,
    val key: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val kind: String = "open",
    val color: String? = null,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("ask_date") val askDate: Boolean = false,
    @SerialName("date_label") val dateLabel: String? = null,
    @SerialName("note_required") val noteRequired: Boolean = false,
    @SerialName("follow_up_days") val followUpDays: Int? = null,
    @SerialName("course_ids") val courseIds: List<String>? = null,
    /** What the lead needs before entering this stage (D303). */
    val requirements: List<StageRequirement> = emptyList(),
    /** After this many days without contact a lead here is stale; null = the institution's setting. */
    @SerialName("stale_days") val staleDays: Int? = null
) {
    val isOpen: Boolean get() = kind == "open"

    /** Stages a lead following [courseId] uses: those for every course or for that course (§2.25 A1.2). */
    fun usedBy(courseId: String?): Boolean = courseIds == null || (courseId != null && courseId in courseIds)
}

@Serializable
data class LookupItem(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("is_active") val isActive: Boolean = true,
    // Not Now reasons only (§2.59)
    @SerialName("parent_id") val parentId: String? = null,
    @SerialName("group_key") val groupKey: String? = null,
    @SerialName("asks_competitor") val asksCompetitor: Boolean = false,
    @SerialName("note_required") val noteRequired: Boolean = false,
    @SerialName("suggest_revive_months") val suggestReviveMonths: Int? = null,
    @SerialName("course_ids") val courseIds: List<String> = emptyList()
)

data class Lookups(
    val stages: List<Stage> = emptyList(),
    val sources: List<LookupItem> = emptyList(),
    val courses: List<LookupItem> = emptyList(),
    val lostReasons: List<LookupItem> = emptyList()
) {
    fun stage(id: String?) = stages.firstOrNull { it.id == id }

    /** The open, active stages of a lead's pipeline course, in order (the step bar). */
    fun openStagesFor(courseId: String?) = stages.filter { it.isOpen && it.isActive && it.usedBy(courseId) }.sortedBy { it.sortOrder }
    fun source(id: String?) = sources.firstOrNull { it.id == id }
}

/** Result of `update_lead`: saved, or someone else changed it first (§2.10 additions). */
@Serializable
data class UpdateResult(val ok: Boolean = false, val version: Int? = null, val conflict: Boolean = false, val by: String? = null)

/** The sorts of the Leads tab (§2.5); the key is what `leads_list` reads. */
enum class LeadSort(val key: String) {
    NEXT_CALL("next_call"),
    NEWEST("newest"),
    OLDEST("oldest"),
    NAME("name"),
    NOT_CONTACTED_LONGEST("not_contacted_longest"),
    RECENTLY_CONTACTED("recently_contacted"),
    SCORE("score"),
    AI_CHANCE("ai_chance"),
    AI_CALL_FIRST("ai_call_first"),
    AI_RISING("ai_rising"),
    AI_FALLING("ai_falling"),
    AI_LOWEST("ai_lowest");

    /** The AI sorts, shown only to people who may see the AI chance. */
    val ai: Boolean get() = key.startsWith("ai_")
}

/** One group after another on the Leads list (D308), each in the chosen sort. */
enum class LeadGroup(val key: String) {
    STAGE("stage"),
    COURSE("course"),
    ASSIGNED("assigned_to"),
    SOURCE("source"),
    RATING("rating");

    companion object {
        fun of(key: String?): LeadGroup? = entries.firstOrNull { it.key == key }
    }
}

/** What the Add / Edit lead form holds while typing (§2.10); also the body of a draft (§2.55). */
@Serializable
data class LeadForm(
    val name: String = "",
    val phone: String = "",
    val whatsappOnPhone: Boolean = true,
    val whatsappNumber: String = "",
    val whatsappUsername: String = "",
    val courseIds: Set<String> = emptySet(),
    val rating: String? = null,
    val sourceId: String? = null,
    val referredBy: String = "",
    val altPhone: String = "",
    val email: String = "",
    val area: String = "",
    val workplace: String = "",
    val guardianName: String = "",
    val guardianPhone: String = "",
    val guardianRelation: String = "",
    val notes: String = "",
    /** Who the person on each number is, e.g. "Principal of Badda College" (D224). */
    val phoneIntro: String = "",
    val altPhoneIntro: String = "",
    val guardianPhoneIntro: String = "",
    /** Custom field values as typed, by field key (D229); see [CustomFields]. */
    val custom: Map<String, String> = emptyMap(),
    /** The lead's branch (D289); the department only narrows the class chips and is not saved. */
    val branchId: String? = null,
    val departmentId: String? = null
) {
    /** What the conditions of own fields can look at (D384). */
    val picked: Picked get() = mapOf(
        "rating" to listOfNotNull(rating),
        "course" to courseIds,
        "source" to listOfNotNull(sourceId),
        "branch" to listOfNotNull(branchId)
    )

    enum class Problem {
        NAME_MISSING,
        NAME_TOO_LONG,
        CONTACT_MISSING,
        PHONE_INVALID,
        WHATSAPP_INVALID,
        USERNAME_INVALID,
        COURSE_MISSING,
        ALT_PHONE_INVALID,
        GUARDIAN_PHONE_INVALID,
        EMAIL_INVALID,
        NOTES_TOO_LONG,
        INTRO_TOO_LONG
    }

    /** The first problems in screen order (§2.10.5); empty when the form can be saved. */
    fun problems(coursesExist: Boolean): List<Problem> = buildList {
        val n = name.trim()
        if (n.isEmpty()) {
            add(Problem.NAME_MISSING)
        } else if (n.length > 120) {
            add(Problem.NAME_TOO_LONG)
        }
        val noWhatsapp = whatsappOnPhone || (whatsappNumber.isBlank() && whatsappUsername.isBlank())
        if (phone.isBlank() && noWhatsapp) add(Problem.CONTACT_MISSING)
        if (phone.isNotBlank() && BdMobile.normalize(phone) == null) add(Problem.PHONE_INVALID)
        if (!whatsappOnPhone && whatsappNumber.isNotBlank() && !validWhatsapp(whatsappNumber)) add(Problem.WHATSAPP_INVALID)
        if (!whatsappOnPhone && whatsappUsername.isNotBlank() && !USERNAME.matches(cleanUsername(whatsappUsername))) {
            add(Problem.USERNAME_INVALID)
        }
        if (coursesExist && courseIds.isEmpty()) add(Problem.COURSE_MISSING)
        if (altPhone.isNotBlank() && BdMobile.normalize(altPhone) == null) add(Problem.ALT_PHONE_INVALID)
        if (guardianPhone.isNotBlank() && BdMobile.normalize(guardianPhone) == null) add(Problem.GUARDIAN_PHONE_INVALID)
        if (email.isNotBlank() && !EMAIL.matches(email.trim())) add(Problem.EMAIL_INVALID)
        if (notes.length > 5000) add(Problem.NOTES_TOO_LONG)
        if (listOf(phoneIntro, altPhoneIntro, guardianPhoneIntro).any { it.trim().length > INTRO_MAX }) add(Problem.INTRO_TOO_LONG)
    }

    /** The row sent to `create_lead` / `update_lead`: only filled fields, or all when editing. */
    fun toRow(forEdit: Boolean): Map<String, String?> = buildMap {
        fun put2(key: String, value: String) {
            val v = value.trim()
            if (v.isNotEmpty() || forEdit) put(key, v.ifEmpty { null })
        }
        put("name", name.trim())
        put2("phone", phone)
        if (whatsappOnPhone) {
            if (phone.isNotBlank() || forEdit) put("whatsapp_number", BdMobile.normalize(phone))
            if (forEdit) put("whatsapp_username", null)
        } else {
            put2("whatsapp_number", whatsappNumber)
            put2("whatsapp_username", cleanUsername(whatsappUsername))
        }
        if (rating != null || forEdit) put("rating", rating)
        if (sourceId != null) put("source_id", sourceId)
        put2("referred_by", referredBy)
        put2("alt_phone", altPhone)
        put2("email", email)
        put2("area", area)
        put2("workplace", workplace)
        put2("guardian_name", guardianName)
        put2("guardian_phone", guardianPhone)
        put2("guardian_relation", guardianRelation)
        put2("notes", notes)
        // an intro without its number is dropped
        put2("phone_intro", if (phone.isBlank()) "" else phoneIntro)
        put2("alt_phone_intro", if (altPhone.isBlank()) "" else altPhoneIntro)
        put2("guardian_phone_intro", if (guardianPhone.isBlank()) "" else guardianPhoneIntro)
        if (branchId != null || forEdit) put("branch_id", branchId)
    }

    /** Save & next keeps the source, courses and WhatsApp switch and clears the rest (§2.10.5). */
    fun next(): LeadForm = LeadForm(
        courseIds = courseIds,
        sourceId = sourceId,
        whatsappOnPhone = whatsappOnPhone,
        branchId = branchId,
        departmentId = departmentId
    )

    companion object {
        const val INTRO_MAX = 200
        private val USERNAME = Regex("^(?=.*[a-z])[a-z0-9._]{3,35}$")
        private val EMAIL = Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")
        private val FOREIGN = Regex("^\\+[1-9][0-9]{7,14}$")

        fun cleanUsername(text: String) = text.trim().removePrefix("@").lowercase()

        fun validWhatsapp(text: String): Boolean {
            val t = BdMobile.toAsciiDigits(text.trim())
            return BdMobile.normalize(t) != null || FOREIGN.matches("+" + t.filter { it.isDigit() }.removePrefix("00"))
        }

        fun from(lead: Lead, courses: List<String>) = LeadForm(
            name = lead.name,
            phone = lead.phone.orEmpty(),
            whatsappOnPhone = lead.whatsappUsername == null && (lead.whatsappNumber == null || lead.whatsappNumber == lead.phone),
            whatsappNumber = if (lead.whatsappNumber != lead.phone) lead.whatsappNumber.orEmpty() else "",
            whatsappUsername = lead.whatsappUsername.orEmpty(),
            courseIds = courses.toSet(),
            rating = lead.rating,
            sourceId = lead.sourceId,
            referredBy = lead.referredBy.orEmpty(),
            altPhone = lead.altPhone.orEmpty(),
            email = lead.email.orEmpty(),
            area = lead.area.orEmpty(),
            workplace = lead.workplace.orEmpty(),
            guardianName = lead.guardianName.orEmpty(),
            guardianPhone = lead.guardianPhone.orEmpty(),
            guardianRelation = lead.guardianRelation.orEmpty(),
            notes = lead.notes.orEmpty(),
            phoneIntro = lead.phoneIntro.orEmpty(),
            altPhoneIntro = lead.altPhoneIntro.orEmpty(),
            guardianPhoneIntro = lead.guardianPhoneIntro.orEmpty(),
            branchId = lead.branchId
        )
    }
}

/** Next-call groups of the list (§2.4 item 13), from a local day and the follow-up's local day. */
enum class NextCallGroup { OVERDUE, TODAY, TOMORROW, THIS_WEEK, LATER, NOT_SET }

object NextCall {
    /** [dueEpochDay] and [todayEpochDay] are local days; [overdue] is "before now". */
    fun group(dueEpochDay: Long?, todayEpochDay: Long, overdue: Boolean): NextCallGroup = when {
        dueEpochDay == null -> NextCallGroup.NOT_SET
        overdue -> NextCallGroup.OVERDUE
        dueEpochDay <= todayEpochDay -> NextCallGroup.TODAY
        dueEpochDay == todayEpochDay + 1 -> NextCallGroup.TOMORROW
        dueEpochDay <= todayEpochDay + 7 -> NextCallGroup.THIS_WEEK
        else -> NextCallGroup.LATER
    }
}

/** The pending next call of a lead (§2.42). */
@Serializable
data class FollowUp(val id: String, @SerialName("due_at") val dueAt: String, val note: String? = null, val purpose: String? = null)

@Serializable
data class StageMove(val from: String? = null, val to: String? = null, val at: String, val note: String? = null, val by: String? = null)

@Serializable
data class LostInfo(val at: String, val note: String? = null, val reason: String? = null, val by: String? = null)

/** `lead_pipeline`: the lead page's pipeline and next-call cards. */
@Serializable
data class LeadPipeline(
    val history: List<StageMove> = emptyList(),
    @SerialName("follow_up") val followUp: FollowUp? = null,
    val lost: LostInfo? = null,
    val year: YearRef? = null,
    val admission: AdmissionInfo? = null,
    @SerialName("can_admit") val canAdmit: Boolean = false,
    @SerialName("can_cancel") val canCancel: Boolean = false
)

@Serializable
data class MoveResult(@SerialName("follow_up_at") val followUpAt: String? = null)

/** One row of Home → Next calls (`due_follow_ups`). */
@Serializable
data class DueCall(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    val name: String,
    val phone: String? = null,
    val rating: String? = null,
    @SerialName("stage_id") val stageId: String? = null,
    @SerialName("due_at") val dueAt: String,
    val note: String? = null,
    val purpose: String? = null,
    val late: Boolean = false
)

@Serializable
data class DueCalls(val today: Int = 0, val late: Int = 0, val rows: List<DueCall> = emptyList())

/** One entry of the lead page's "Calls & notes" (`lead_calls`, §2.38.5). */
@Serializable
data class CallEntry(
    val id: String,
    @SerialName("called_at") val calledAt: String,
    val outcome: String,
    @SerialName("duration_sec") val durationSec: Int? = null,
    val notes: String? = null,
    val direction: String = "outgoing",
    val source: String = "app",
    val channel: String = "phone",
    val media: String? = null,
    @SerialName("sim_label") val simLabel: String? = null,
    @SerialName("phone_verified") val phoneVerified: Boolean = false,
    val by: String? = null,
    @SerialName("by_inactive") val byInactive: Boolean = false,
    val mine: Boolean = false,
    @SerialName("can_delete") val canDelete: Boolean = false,
    @SerialName("can_delete_note") val canDeleteNote: Boolean = false
)

@Serializable
data class CallStats(
    val calls: Int = 0,
    val answered: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    @SerialName("avg_sec") val avgSec: Int? = null,
    @SerialName("every_days") val everyDays: Double? = null,
    val limited: Boolean = false,
    @SerialName("has_whatsapp") val hasWhatsapp: Boolean = false
)

@Serializable
data class LeadCalls(val calls: List<CallEntry> = emptyList(), val stats: CallStats = CallStats())

/** "75" → "1m 15s", "60" → "1m", under a minute "Ns" (§2.38.1). */
object CallFormat {
    fun duration(sec: Int?): String? = when {
        sec == null -> null
        sec < 60 -> "${sec}s"
        sec % 60 == 0 -> "${sec / 60}m"
        else -> "${sec / 60}m ${sec % 60}s"
    }
}

/** `start_call_lock` (§2.40): ok, or who is on a call with the lead. */
@Serializable
data class CallLock(
    val ok: Boolean = true,
    val mode: String? = null,
    @SerialName("by_name") val byName: String? = null,
    val minutes: Int? = null,
    val channel: String? = null,
    @SerialName("can_override") val canOverride: Boolean = false
)

/** `active_call_locks` (§2.40, D274): someone else is on a call with a lead on the list. */
@Serializable
data class ActiveCallLock(
    @SerialName("lead_id") val leadId: String,
    @SerialName("by_name") val byName: String? = null,
    val channel: String? = null,
    val minutes: Int = 0
)

/** `recent_contact` (§2.39): someone else talked to the lead or wrote a note just now. */
@Serializable
data class RecentContact(
    val kind: String,
    @SerialName("user_name") val userName: String? = null,
    @SerialName("minutes_ago") val minutesAgo: Int = 0,
    @SerialName("last_note") val lastNote: String? = null,
    @SerialName("log_anyway") val logAnyway: Boolean = true
) {
    /** The first word of the name, or the whole name (§2.39 additions). */
    val firstName: String get() = userName?.trim()?.split(Regex("\\s+"))?.firstOrNull().orEmpty()
}

/** A lead in a duplicate group (`lead_duplicate_groups`, §2.11.1). */
@Serializable
data class DupLead(
    val id: String,
    val name: String,
    val phone: String? = null,
    @SerialName("alt_phone") val altPhone: String? = null,
    val stage: String? = null,
    val owner: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class DupGroup(val number: String? = null, val leads: List<DupLead> = emptyList())

@Serializable
data class DupGroups(val total: Int = 0, val groups: List<DupGroup> = emptyList())

@Serializable
data class MergeValue(@SerialName("lead_id") val leadId: String, val value: kotlinx.serialization.json.JsonElement? = null)

/** `merge_preview`: counts that move and the fields that differ, with each lead's value. */
@Serializable
data class MergePreview(
    val calls: Int = 0,
    @SerialName("follow_ups") val followUps: Int = 0,
    val stars: Int = 0,
    val differs: Map<String, List<MergeValue>> = emptyMap()
)

@Serializable
data class SameNumberLead(val id: String, val name: String, val phone: String? = null)

/** `pipeline_counts`: the leads of one course (null = none chosen) in one stage (D305). */
@Serializable
data class StageLeads(
    @SerialName("stage_id") val stageId: String,
    @SerialName("course_id") val courseId: String? = null,
    val leads: Int = 0
)

/** What the pipeline screen needs to know before a stage is switched off or taken off a course. */
object PipelinePlan {
    fun leadsIn(counts: List<StageLeads>, stageId: String, courseId: String? = null): Int =
        counts.filter { it.stageId == stageId && (courseId == null || it.courseId == courseId) }.sumOf { it.leads }

    fun uses(stage: ListItem, courseId: String): Boolean = stage.courseIds == null || courseId in stage.courseIds

    /** Stages that can take the leads of [from] ([courseId] = only that course's leads move); `stage_retire` checks the same. */
    fun targets(stages: List<ListItem>, from: ListItem, courseId: String?, counts: List<StageLeads>): List<ListItem> {
        val courses = courseId?.let { setOf(it) }
            ?: counts.filter { it.stageId == from.id && it.leads > 0 }.mapNotNull { it.courseId }.toSet()
        return stages
            .filter { s -> s.id != from.id && s.kind == "open" && s.isActive && courses.all { uses(s, it) } }
            .sortedBy { it.sortOrder }
    }
}

/** A row of a Settings list (§2.12): courses, sources, Not Now reasons, tags, lead types or stages. */
@Serializable
data class ListItem(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("sort_order") val sortOrder: Int = 0,
    val key: String? = null,
    val kind: String? = null,
    val color: String? = null,
    @SerialName("is_system") val isSystem: Boolean = false,
    @SerialName("ask_date") val askDate: Boolean = false,
    @SerialName("date_label") val dateLabel: String? = null,
    @SerialName("note_required") val noteRequired: Boolean = false,
    @SerialName("follow_up_days") val followUpDays: Int? = null,
    val requirements: List<StageRequirement> = emptyList(),
    @SerialName("stale_days") val staleDays: Int? = null,
    /** Stages: the courses that use it; null = every course (D305). */
    @SerialName("course_ids") val courseIds: List<String>? = null,
    /** Campaigns (D240): where the leads come from, what it cost and when it ran. */
    @SerialName("source_id") val sourceId: String? = null,
    val cost: Double? = null,
    @SerialName("start_date") val startDate: String? = null,
    @SerialName("end_date") val endDate: String? = null
)

/** One campaign's leads in `campaign_stats` (D240): all, still open, and admitted (not cancelled). */
@Serializable
data class CampaignStat(@SerialName("campaign_id") val campaignId: String, val leads: Int = 0, val open: Int = 0, val admitted: Int = 0) {
    /** Cost per lead and per admission for a campaign that cost [cost]; null when nothing to divide by. */
    fun perLead(cost: Double?): Double? = cost?.takeIf { it > 0 && leads > 0 }?.let { it / leads }
    fun perAdmission(cost: Double?): Double? = cost?.takeIf { it > 0 && admitted > 0 }?.let { it / admitted }
}

/** The lists an admin edits, and the fields each has (§2.12; `lookup_save` checks the same). */
enum class SettingsList(val table: String, val hasBangla: Boolean) {
    COURSES("courses", true),
    SOURCES("lead_sources", true),
    CAMPAIGNS("campaigns", false),
    LOST_REASONS("lost_reasons", true),
    TAGS("tags", false),
    LEAD_TYPES("lead_types", false),
    STAGES("pipeline_stages", true)
}

object StageColors {
    /** The 11-swatch palette of §2.25 A1.1. */
    val palette =
        listOf("#3557D4", "#0EA5E9", "#14B8A6", "#10B981", "#84CC16", "#F59E0B", "#F97316", "#EF4444", "#EC4899", "#8B5CF6", "#64748B")
}

/** One campus visit (`lead_visits_of`, §2.43). */
@Serializable
data class Visit(
    val id: String,
    val status: String,
    @SerialName("planned_at") val plannedAt: String? = null,
    @SerialName("visited_at") val visitedAt: String? = null,
    val note: String? = null,
    val by: String? = null
)

@Serializable
data class LeadVisits(val enabled: Boolean = false, val visits: List<Visit> = emptyList()) {
    val planned: Visit? get() = visits.firstOrNull { it.status == "planned" }
    val earlier: List<Visit> get() = visits.filter { it.status != "planned" }
}

/** `finish_visit` result. */
@Serializable
data class VisitResult(
    val id: String? = null,
    @SerialName("moved_to") val movedTo: String? = null,
    @SerialName("follow_up_at") val followUpAt: String? = null
)

/** A row of `today_visits` (Home "Campus visits"). */
@Serializable
data class TodayVisit(
    @SerialName("lead_id") val leadId: String,
    val name: String,
    val phone: String? = null,
    val at: String? = null,
    val late: Boolean = false,
    val note: String? = null
)

/** One sign behind the admission chance (§2.17): its key and points (+ adds, − takes away). */
@Serializable
data class ScoreReason(val key: String, val points: Int = 0)

/** Chip bands of the admission chance: 🔥 Likely 70+, 🙂 Maybe 40–69, ❄️ Unlikely below 40 (§2.17). */
enum class ScoreBand {
    LIKELY,
    MAYBE,
    UNLIKELY;

    companion object {
        fun of(score: Int?): ScoreBand? = when {
            score == null -> null
            score >= 70 -> LIKELY
            score >= 40 -> MAYBE
            else -> UNLIKELY
        }
    }
}

/** A row of 🗑 Deleted leads (§2.21). */
@Serializable
data class DeletedLead(
    val id: String,
    val name: String,
    val phone: String? = null,
    @SerialName("deleted_at") val deletedAt: String? = null,
    @SerialName("deleted_by") val deletedBy: String? = null
)

@Serializable
data class RestoreResult(val restored: Int = 0, val unassigned: Int = 0)

/** A line of the change log (§2.22). */
@Serializable
data class ChangeLine(
    val id: Long,
    val at: String,
    @SerialName("user_id") val userId: String? = null,
    val user: String? = null,
    val action: String,
    val kind: String = "other",
    @SerialName("lead_id") val leadId: String,
    val lead: String? = null,
    @SerialName("can_restore") val canRestore: Boolean = false,
    val details: kotlinx.serialization.json.JsonObject? = null,
    /** How many leads one save changed (D356); [leads] names the first 50 of them when there are two or more. */
    val n: Int = 1,
    val leads: List<ChangedLead>? = null
) {
    /** The merge a "merged" line records (`lead_merges.id`), or null. */
    val mergeId: String?
        get() = if (action == "merged") (details?.get("merge_id") as? kotlinx.serialization.json.JsonPrimitive)?.content else null

    /**
     * Whether this line's merge can still be undone (`unmerge_lead`, D271): a "merged" line under 30 days old
     * whose merge no "unmerged" line in [all] has undone already. The server checks again.
     */
    fun canUndoMerge(all: List<ChangeLine>, now: java.time.Instant): Boolean {
        val id = mergeId ?: return false
        val at = runCatching { java.time.OffsetDateTime.parse(this.at).toInstant() }.getOrNull() ?: return false
        if (at.isBefore(now.minus(java.time.Duration.ofDays(30)))) return false
        return all.none {
            it.action == "unmerged" &&
                (it.details?.get("merge_id") as? kotlinx.serialization.json.JsonPrimitive)?.content == id
        }
    }
}

/** A lead on a line of the change log that stands for many. */
@Serializable
data class ChangedLead(val id: String, val name: String? = null)

/** The change-log chips in screen order, with their timeline actions (§2.22). */
enum class ChangeKind(val key: String) {
    STAGE("stage"),
    TAG("tag"),
    CALL("call"),
    NOTE("note"),
    NEXT_CALL("next_call"),
    ASSIGN("assign"),
    RATING("rating"),
    DETAILS("details"),
    VISIT("visit"),
    REMOVED_ENTRY("removed_entry"),
    ADDED("added"),
    MERGED("merged"),
    OTHER("other");

    companion object {
        fun of(key: String) = entries.firstOrNull { it.key == key } ?: OTHER
    }
}

/** The change-log periods; dates are in the institution's time zone and weeks start on Saturday. */
enum class ChangePeriod {
    TODAY,
    YESTERDAY,
    THIS_WEEK,
    THIS_MONTH;

    fun range(today: java.time.LocalDate): Pair<java.time.LocalDate, java.time.LocalDate> = when (this) {
        TODAY -> today to today
        YESTERDAY -> today.minusDays(1) to today.minusDays(1)
        THIS_WEEK -> today.with(java.time.temporal.TemporalAdjusters.previousOrSame(java.time.DayOfWeek.SATURDAY)) to today
        THIS_MONTH -> today.withDayOfMonth(1) to today
    }
}

/** The answer of a bulk action (§2.4.11): how many were saved and how many skipped. */
@Serializable
data class BulkResult(val done: Int = 0, val skipped: Int = 0, val error: String? = null)

@Serializable
data class TagItem(val id: String, val name: String, val color: String? = null, @SerialName("is_active") val isActive: Boolean = true)
