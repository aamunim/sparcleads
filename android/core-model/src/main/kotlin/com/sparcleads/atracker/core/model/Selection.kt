package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** The lead page's selection card: lotteries, tests and portal applications (`lead_selection`, §3.1 0.9.3). */
@Serializable
data class LeadSelection(
    @SerialName("can_edit") val canEdit: Boolean = false,
    val lotteries: List<LeadLottery> = emptyList(),
    val tests: List<LeadTest> = emptyList(),
    val applications: List<ExternalApp> = emptyList()
) {
    val isEmpty get() = lotteries.isEmpty() && tests.isEmpty() && applications.isEmpty()
}

@Serializable
data class LeadLottery(
    @SerialName("entry_id") val entryId: String,
    @SerialName("lottery_id") val lotteryId: String,
    val name: String,
    val status: String,
    val serial: String,
    val quota: String? = null,
    @SerialName("won_quota") val wonQuota: String? = null,
    /** pending, won, waitlist, lost, expired, confirmed, withdrawn */
    val result: String = "pending",
    @SerialName("wait_no") val waitNo: Int? = null,
    @SerialName("confirm_by") val confirmBy: String? = null
)

@Serializable
data class MeritRow(
    @SerialName("lead_id") val leadId: String? = null,
    @SerialName("admit_card_no") val admitCardNo: String? = null,
    val marks: Double? = null,
    val rank: Int? = null,
    /** selected, waitlist, below, absent */
    val status: String? = null,
    @SerialName("wait_no") val waitNo: Int? = null
)

@Serializable
data class LeadTest(
    @SerialName("test_id") val testId: String,
    val name: String,
    @SerialName("held_at") val heldAt: String? = null,
    val centre: String? = null,
    val room: String? = null,
    @SerialName("admit_card_no") val admitCardNo: String,
    val marks: Double? = null,
    val absent: Boolean = false,
    @SerialName("total_marks") val totalMarks: Double = 100.0,
    val status: String = "draft",
    val merit: MeritRow? = null,
    @SerialName("offer_until") val offerUntil: String? = null,
    /** The applicant chose this time from their link (D317). */
    @SerialName("self_booked") val selfBooked: Boolean = false,
    /** accepted, declined, or null while there is no answer to the offer */
    val answer: String? = null,
    @SerialName("answer_at") val answerAt: String? = null,
    @SerialName("answer_name") val answerName: String? = null,
    @SerialName("answer_reason") val answerReason: String? = null
)

/** A board / BTEB / NU / university portal application, tracked only (`external_applications`). */
@Serializable
data class ExternalApp(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    /** board, bteb, nu, university, other */
    val portal: String,
    @SerialName("portal_name") val portalName: String? = null,
    @SerialName("application_no") val applicationNo: String? = null,
    val roll: String? = null,
    @SerialName("applied_on") val appliedOn: String? = null,
    val choices: List<String> = emptyList(),
    /** pending, nominated, not_nominated, migrated_in, migrated_out, confirmed */
    val result: String = "pending",
    val round: Int = 1,
    @SerialName("confirmation_fee_paid") val confirmationFeePaid: Boolean = false,
    @SerialName("deadline_on") val deadlineOn: String? = null,
    val note: String? = null,
    val lead: String? = null,
    val phone: String? = null
)

@Serializable
data class ExternalAppsPage(@SerialName("can_import") val canImport: Boolean = false, val rows: List<ExternalApp> = emptyList())

@Serializable
data class PortalImportResult(
    val matched: Int = 0,
    val unmatched: List<String> = emptyList(),
    val conflicting: List<String> = emptyList(),
    @SerialName("bad_result") val badResult: List<String> = emptyList()
)

@Serializable
data class LotteryQuota(val key: String, val label: String, val seats: Int = 0)

@Serializable
data class LotteryCounts(val entries: Int = 0, val won: Int = 0, val confirmed: Int = 0, val waitlist: Int = 0, val expired: Int = 0)

@Serializable
data class LotteryEntry(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    val lead: String,
    val phone: String? = null,
    val serial: String,
    val quota: String? = null,
    val result: String = "pending",
    @SerialName("won_quota") val wonQuota: String? = null,
    @SerialName("draw_position") val drawPosition: Int? = null,
    @SerialName("wait_no") val waitNo: Int? = null,
    @SerialName("confirm_by") val confirmBy: String? = null
)

@Serializable
data class LotteryDraw(
    val id: String,
    val seed: String,
    val algorithm: String,
    @SerialName("entries_hash") val entriesHash: String,
    val reason: String? = null,
    @SerialName("drawn_at") val drawnAt: String,
    @SerialName("drawn_by") val drawnBy: String? = null,
    @SerialName("superseded_at") val supersededAt: String? = null
)

/** A lottery (`lotteries`, `lottery_get` adds the entries and the draws). */
@Serializable
data class Lottery(
    val id: String,
    val name: String,
    /** own (drawn in the app) or government (imported) */
    val source: String = "own",
    /** draft, imported, drawn, published, closed */
    val status: String = "draft",
    val seats: Int,
    val quotas: List<LotteryQuota> = emptyList(),
    @SerialName("confirm_by") val confirmBy: String? = null,
    @SerialName("confirm_hours") val confirmHours: Int = 48,
    @SerialName("course_id") val courseId: String,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("academic_year_id") val academicYearId: String? = null,
    val year: String? = null,
    @SerialName("public_token") val publicToken: String? = null,
    @SerialName("published_at") val publishedAt: String? = null,
    val counts: LotteryCounts = LotteryCounts(),
    @SerialName("can_manage") val canManage: Boolean = false,
    val entries: List<LotteryEntry> = emptyList(),
    val draws: List<LotteryDraw> = emptyList()
) {
    val published get() = status == "published" || status == "closed"
}

@Serializable
data class LotteriesPage(@SerialName("can_manage") val canManage: Boolean = false, val rows: List<Lottery> = emptyList())

@Serializable
data class DrawResult(@SerialName("draw_id") val drawId: String, val seed: String, val won: Int = 0, val waitlist: Int = 0)

@Serializable
data class DrawCheck(
    @SerialName("entries_same") val entriesSame: Boolean,
    @SerialName("order_same") val orderSame: Boolean,
    val seed: String,
    val algorithm: String
)

@Serializable
data class LotteryImportResult(
    val matched: Int = 0,
    @SerialName("not_found") val notFound: List<String> = emptyList(),
    val duplicate: List<String> = emptyList(),
    @SerialName("others_lost") val othersLost: Int = 0
)

@Serializable
data class TestRoom(val name: String, val seats: Int)

/** One time of a test, with its own seats (`test_slots`, D317). The id is empty until it is saved. */
@Serializable
data class TestSlot(
    val id: String = "",
    @SerialName("starts_at") val startsAt: String,
    val place: String? = null,
    val capacity: Int,
    val booked: Int = 0
)

@Serializable
data class TestCounts(val candidates: Int = 0, val marked: Int = 0, val absent: Int = 0)

@Serializable
data class MeritSummary(
    val id: String,
    @SerialName("cut_off") val cutOff: Double? = null,
    val seats: Int = 0,
    val waitlist: Int = 0,
    @SerialName("offer_until") val offerUntil: String? = null,
    @SerialName("published_at") val publishedAt: String? = null,
    val selected: Int = 0,
    val waiting: Int = 0
)

@Serializable
data class TestCandidate(
    @SerialName("lead_id") val leadId: String,
    val lead: String,
    val phone: String? = null,
    @SerialName("admit_card_no") val admitCardNo: String,
    val room: String? = null,
    val marks: Double? = null,
    val absent: Boolean = false,
    val rank: Int? = null,
    val status: String? = null,
    @SerialName("wait_no") val waitNo: Int? = null,
    @SerialName("slot_at") val slotAt: String? = null,
    val answer: String? = null
)

/** An admission test (`admission_tests`; `test_get` adds the candidates). */
@Serializable
data class AdmissionTest(
    val id: String,
    val name: String,
    @SerialName("held_at") val heldAt: String? = null,
    val centre: String? = null,
    val rooms: List<TestRoom> = emptyList(),
    val capacity: Int? = null,
    @SerialName("total_marks") val totalMarks: Double = 100.0,
    /** dob, gpa, lottery, admit_card */
    @SerialName("tie_rule") val tieRule: String = "admit_card",
    @SerialName("card_prefix") val cardPrefix: String = "",
    /** draft, published, closed */
    val status: String = "draft",
    @SerialName("public_token") val publicToken: String? = null,
    @SerialName("course_id") val courseId: String,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("academic_year_id") val academicYearId: String? = null,
    val year: String? = null,
    val counts: TestCounts = TestCounts(),
    val merit: MeritSummary? = null,
    @SerialName("can_manage") val canManage: Boolean = false,
    @SerialName("can_mark") val canMark: Boolean = false,
    val candidates: List<TestCandidate> = emptyList(),
    @SerialName("booking_open") val bookingOpen: Boolean = false,
    @SerialName("change_hours") val changeHours: Int = 24,
    /** an SMS goes to the candidates the evening before (D360) */
    @SerialName("remind_sms") val remindSms: Boolean = false,
    val slots: List<TestSlot> = emptyList()
)

@Serializable
data class TestsPage(
    @SerialName("can_manage") val canManage: Boolean = false,
    @SerialName("can_mark") val canMark: Boolean = false,
    val rows: List<AdmissionTest> = emptyList()
)

@Serializable
data class MeritPreview(
    val selected: Int = 0,
    val waitlist: Int = 0,
    val below: Int = 0,
    val absent: Int = 0,
    @SerialName("last_selected_marks") val lastSelectedMarks: JsonElement? = null
)
