package com.sparcleads.atracker.core.data

import com.sparcleads.atracker.core.model.AcademicYear
import com.sparcleads.atracker.core.model.AdmissionBatch
import com.sparcleads.atracker.core.model.AdmissionForm
import com.sparcleads.atracker.core.model.AdmissionPaper
import com.sparcleads.atracker.core.model.AdmissionTest
import com.sparcleads.atracker.core.model.AdmitResult
import com.sparcleads.atracker.core.model.AiAdmin
import com.sparcleads.atracker.core.model.AiCredit
import com.sparcleads.atracker.core.model.Announcement
import com.sparcleads.atracker.core.model.AppTimeReport
import com.sparcleads.atracker.core.model.ApplicantFeedbackInfo
import com.sparcleads.atracker.core.model.ApprovalAnswer
import com.sparcleads.atracker.core.model.ApprovalFlows
import com.sparcleads.atracker.core.model.ApprovalRequest
import com.sparcleads.atracker.core.model.ApprovalsPage
import com.sparcleads.atracker.core.model.AutoRule
import com.sparcleads.atracker.core.model.BankHistory
import com.sparcleads.atracker.core.model.BankImportResult
import com.sparcleads.atracker.core.model.BankPullResult
import com.sparcleads.atracker.core.model.BankReturnResult
import com.sparcleads.atracker.core.model.BankRow
import com.sparcleads.atracker.core.model.BankSummary
import com.sparcleads.atracker.core.model.BatchChoice
import com.sparcleads.atracker.core.model.BillingQuote
import com.sparcleads.atracker.core.model.BillingStatus
import com.sparcleads.atracker.core.model.BlockImport
import com.sparcleads.atracker.core.model.BlockList
import com.sparcleads.atracker.core.model.Branch
import com.sparcleads.atracker.core.model.BuilderResult
import com.sparcleads.atracker.core.model.BulkResult
import com.sparcleads.atracker.core.model.CallLock
import com.sparcleads.atracker.core.model.CampaignStat
import com.sparcleads.atracker.core.model.CaptureResult
import com.sparcleads.atracker.core.model.ChanceCounts
import com.sparcleads.atracker.core.model.ChanceToday
import com.sparcleads.atracker.core.model.ChangeLine
import com.sparcleads.atracker.core.model.ClosePlan
import com.sparcleads.atracker.core.model.CloseResult
import com.sparcleads.atracker.core.model.CollectionReport
import com.sparcleads.atracker.core.model.CompareResult
import com.sparcleads.atracker.core.model.CompareTrend
import com.sparcleads.atracker.core.model.Competitor
import com.sparcleads.atracker.core.model.ConcessionOption
import com.sparcleads.atracker.core.model.ConcessionTypes
import com.sparcleads.atracker.core.model.ConfigVersionRow
import com.sparcleads.atracker.core.model.ContribPerson
import com.sparcleads.atracker.core.model.ContribStudent
import com.sparcleads.atracker.core.model.ContribStudentRow
import com.sparcleads.atracker.core.model.ContribSummary
import com.sparcleads.atracker.core.model.CourseAdmissionFee
import com.sparcleads.atracker.core.model.CourseFee
import com.sparcleads.atracker.core.model.CreditBreakdown
import com.sparcleads.atracker.core.model.CreditOverview
import com.sparcleads.atracker.core.model.CreditResult
import com.sparcleads.atracker.core.model.CreditStatus
import com.sparcleads.atracker.core.model.CreditWallets
import com.sparcleads.atracker.core.model.DeletedLead
import com.sparcleads.atracker.core.model.DiscountAnswer
import com.sparcleads.atracker.core.model.DiscountQueue
import com.sparcleads.atracker.core.model.DocTemplates
import com.sparcleads.atracker.core.model.DrawCheck
import com.sparcleads.atracker.core.model.DrawResult
import com.sparcleads.atracker.core.model.Drill
import com.sparcleads.atracker.core.model.DriveLink
import com.sparcleads.atracker.core.model.DueCalls
import com.sparcleads.atracker.core.model.DupGroups
import com.sparcleads.atracker.core.model.DuplicateLead
import com.sparcleads.atracker.core.model.DuplicatePair
import com.sparcleads.atracker.core.model.EmailAdmin
import com.sparcleads.atracker.core.model.EmailBatch
import com.sparcleads.atracker.core.model.EmailBulkSent
import com.sparcleads.atracker.core.model.EmailDomain
import com.sparcleads.atracker.core.model.EmailPreview
import com.sparcleads.atracker.core.model.EmailState
import com.sparcleads.atracker.core.model.EventCompare
import com.sparcleads.atracker.core.model.EventDetail
import com.sparcleads.atracker.core.model.EventFollowOptions
import com.sparcleads.atracker.core.model.EventLeadRow
import com.sparcleads.atracker.core.model.EventReport
import com.sparcleads.atracker.core.model.EventRow
import com.sparcleads.atracker.core.model.EventsAccess
import com.sparcleads.atracker.core.model.ExternalAppsPage
import com.sparcleads.atracker.core.model.FacebookLeads
import com.sparcleads.atracker.core.model.FbPageChoice
import com.sparcleads.atracker.core.model.FeeRefundInfo
import com.sparcleads.atracker.core.model.FeedbackReport
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldDraft
import com.sparcleads.atracker.core.model.FilterLists
import com.sparcleads.atracker.core.model.FormEntry
import com.sparcleads.atracker.core.model.FormReviewResult
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.FormSettings
import com.sparcleads.atracker.core.model.FormSummary
import com.sparcleads.atracker.core.model.FormTestResult
import com.sparcleads.atracker.core.model.Handover
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.HandoverResult
import com.sparcleads.atracker.core.model.HeatCell
import com.sparcleads.atracker.core.model.HelpBundle
import com.sparcleads.atracker.core.model.HelpNote
import com.sparcleads.atracker.core.model.HolidaySaved
import com.sparcleads.atracker.core.model.HomeSummary
import com.sparcleads.atracker.core.model.ImportBatch
import com.sparcleads.atracker.core.model.ImportChunk
import com.sparcleads.atracker.core.model.InstitutionLifecycle
import com.sparcleads.atracker.core.model.InstitutionProfile
import com.sparcleads.atracker.core.model.IntegrationText
import com.sparcleads.atracker.core.model.Integrations
import com.sparcleads.atracker.core.model.Invoice
import com.sparcleads.atracker.core.model.IssuedDocument
import com.sparcleads.atracker.core.model.LeadCalls
import com.sparcleads.atracker.core.model.LeadChance
import com.sparcleads.atracker.core.model.LeadDetail
import com.sparcleads.atracker.core.model.LeadDocuments
import com.sparcleads.atracker.core.model.LeadEmails
import com.sparcleads.atracker.core.model.LeadFee
import com.sparcleads.atracker.core.model.LeadFileAdded
import com.sparcleads.atracker.core.model.LeadFiles
import com.sparcleads.atracker.core.model.LeadFilterSettings
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadGroup
import com.sparcleads.atracker.core.model.LeadGuardians
import com.sparcleads.atracker.core.model.LeadPage
import com.sparcleads.atracker.core.model.LeadPapers
import com.sparcleads.atracker.core.model.LeadPaymentLinks
import com.sparcleads.atracker.core.model.LeadPipeline
import com.sparcleads.atracker.core.model.LeadReferrer
import com.sparcleads.atracker.core.model.LeadReport
import com.sparcleads.atracker.core.model.LeadSelection
import com.sparcleads.atracker.core.model.LeadSms
import com.sparcleads.atracker.core.model.LeadSort
import com.sparcleads.atracker.core.model.LeadVisits
import com.sparcleads.atracker.core.model.LeadZip
import com.sparcleads.atracker.core.model.Leaderboard
import com.sparcleads.atracker.core.model.ListItem
import com.sparcleads.atracker.core.model.ListViews
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.LotteriesPage
import com.sparcleads.atracker.core.model.Lottery
import com.sparcleads.atracker.core.model.LotteryImportResult
import com.sparcleads.atracker.core.model.MadeLink
import com.sparcleads.atracker.core.model.Members
import com.sparcleads.atracker.core.model.MergePreview
import com.sparcleads.atracker.core.model.MeritPreview
import com.sparcleads.atracker.core.model.MessagingInbound
import com.sparcleads.atracker.core.model.MessagingRulesInfo
import com.sparcleads.atracker.core.model.ModuleRow
import com.sparcleads.atracker.core.model.MoveResult
import com.sparcleads.atracker.core.model.NextYearPlan
import com.sparcleads.atracker.core.model.NotNowLead
import com.sparcleads.atracker.core.model.NotNowReport
import com.sparcleads.atracker.core.model.NotificationKind
import com.sparcleads.atracker.core.model.NudgeResult
import com.sparcleads.atracker.core.model.NumberLead
import com.sparcleads.atracker.core.model.NumberPatterns
import com.sparcleads.atracker.core.model.NumberPreview
import com.sparcleads.atracker.core.model.OfficeCalendar
import com.sparcleads.atracker.core.model.OnlinePay
import com.sparcleads.atracker.core.model.OpenNudge
import com.sparcleads.atracker.core.model.OptOut
import com.sparcleads.atracker.core.model.OptOutExportRow
import com.sparcleads.atracker.core.model.PackPartDiff
import com.sparcleads.atracker.core.model.PaperResult
import com.sparcleads.atracker.core.model.PaymentDone
import com.sparcleads.atracker.core.model.PaymentLink
import com.sparcleads.atracker.core.model.PaymentsTable
import com.sparcleads.atracker.core.model.PersonActivity
import com.sparcleads.atracker.core.model.PhoneHint
import com.sparcleads.atracker.core.model.PlanStatus
import com.sparcleads.atracker.core.model.PortalImportResult
import com.sparcleads.atracker.core.model.PracticeStatus
import com.sparcleads.atracker.core.model.Receipt
import com.sparcleads.atracker.core.model.RecentContact
import com.sparcleads.atracker.core.model.ReferralAccess
import com.sparcleads.atracker.core.model.ReferralAddResult
import com.sparcleads.atracker.core.model.ReferralInbox
import com.sparcleads.atracker.core.model.ReferralLinks
import com.sparcleads.atracker.core.model.ReferrerImportResult
import com.sparcleads.atracker.core.model.ReferrerList
import com.sparcleads.atracker.core.model.ReferrerPage
import com.sparcleads.atracker.core.model.ReferrerPick
import com.sparcleads.atracker.core.model.ReportSchedule
import com.sparcleads.atracker.core.model.ReportsCfg
import com.sparcleads.atracker.core.model.RestoreResult
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.RoleDraft
import com.sparcleads.atracker.core.model.RoleList
import com.sparcleads.atracker.core.model.RoleOutcome
import com.sparcleads.atracker.core.model.RolesOverview
import com.sparcleads.atracker.core.model.RuleOptions
import com.sparcleads.atracker.core.model.RuleRuns
import com.sparcleads.atracker.core.model.RuleTestResult
import com.sparcleads.atracker.core.model.RulesList
import com.sparcleads.atracker.core.model.SameNumberLead
import com.sparcleads.atracker.core.model.SavedNumbers
import com.sparcleads.atracker.core.model.SavedReport
import com.sparcleads.atracker.core.model.ScoreBandCounts
import com.sparcleads.atracker.core.model.ScoreSettings
import com.sparcleads.atracker.core.model.Scorecard
import com.sparcleads.atracker.core.model.SelfLinkIssued
import com.sparcleads.atracker.core.model.SelfLinkStatus
import com.sparcleads.atracker.core.model.SettingsList
import com.sparcleads.atracker.core.model.ShareLead
import com.sparcleads.atracker.core.model.SharePerson
import com.sparcleads.atracker.core.model.Shares
import com.sparcleads.atracker.core.model.SheetLinks
import com.sparcleads.atracker.core.model.ShownOnce
import com.sparcleads.atracker.core.model.SmsAdmin
import com.sparcleads.atracker.core.model.SmsAiResult
import com.sparcleads.atracker.core.model.SmsBadNumber
import com.sparcleads.atracker.core.model.SmsBalance
import com.sparcleads.atracker.core.model.SmsBatch
import com.sparcleads.atracker.core.model.SmsPreview
import com.sparcleads.atracker.core.model.SmsSendResult
import com.sparcleads.atracker.core.model.SmsSender
import com.sparcleads.atracker.core.model.SmsTestResult
import com.sparcleads.atracker.core.model.SmsTestSent
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.model.StageCheck
import com.sparcleads.atracker.core.model.StageLeads
import com.sparcleads.atracker.core.model.StructCopyResult
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.core.model.StudentPicks
import com.sparcleads.atracker.core.model.StudentRefPreview
import com.sparcleads.atracker.core.model.StudentsPage
import com.sparcleads.atracker.core.model.StudentsSummary
import com.sparcleads.atracker.core.model.SupAsks
import com.sparcleads.atracker.core.model.SupChat
import com.sparcleads.atracker.core.model.SupChatList
import com.sparcleads.atracker.core.model.SupChatSent
import com.sparcleads.atracker.core.model.SupCheck
import com.sparcleads.atracker.core.model.SupCoachState
import com.sparcleads.atracker.core.model.SupFinding
import com.sparcleads.atracker.core.model.SupForecast
import com.sparcleads.atracker.core.model.SupHome
import com.sparcleads.atracker.core.model.SupImpact
import com.sparcleads.atracker.core.model.SupObjections
import com.sparcleads.atracker.core.model.SupPerson
import com.sparcleads.atracker.core.model.SupPlaybookItem
import com.sparcleads.atracker.core.model.SupReports
import com.sparcleads.atracker.core.model.SupRuleStat
import com.sparcleads.atracker.core.model.SupTargets
import com.sparcleads.atracker.core.model.SupTask
import com.sparcleads.atracker.core.model.SupTipState
import com.sparcleads.atracker.core.model.SupportBanner
import com.sparcleads.atracker.core.model.SupportChat
import com.sparcleads.atracker.core.model.SupportFile
import com.sparcleads.atracker.core.model.SupportGrant
import com.sparcleads.atracker.core.model.SyncHealth
import com.sparcleads.atracker.core.model.TagItem
import com.sparcleads.atracker.core.model.TaskDraft
import com.sparcleads.atracker.core.model.TaskToggle
import com.sparcleads.atracker.core.model.TeamActivity
import com.sparcleads.atracker.core.model.TeamList
import com.sparcleads.atracker.core.model.TeamLost
import com.sparcleads.atracker.core.model.TemplateContext
import com.sparcleads.atracker.core.model.TemplateList
import com.sparcleads.atracker.core.model.TemplateReport
import com.sparcleads.atracker.core.model.TermValue
import com.sparcleads.atracker.core.model.TestsPage
import com.sparcleads.atracker.core.model.ThanksText
import com.sparcleads.atracker.core.model.TodayVisit
import com.sparcleads.atracker.core.model.TopReferrer
import com.sparcleads.atracker.core.model.Trend
import com.sparcleads.atracker.core.model.UndoResult
import com.sparcleads.atracker.core.model.UpdateResult
import com.sparcleads.atracker.core.model.VisitResult
import com.sparcleads.atracker.core.model.WaLog
import com.sparcleads.atracker.core.model.WaMine
import com.sparcleads.atracker.core.model.WaOpen
import com.sparcleads.atracker.core.model.WaOpenSummary
import com.sparcleads.atracker.core.model.WaOpensReport
import com.sparcleads.atracker.core.model.WaReport
import com.sparcleads.atracker.core.model.WaitingFile
import com.sparcleads.atracker.core.model.WaitlistEntry
import com.sparcleads.atracker.core.model.WaitlistPage
import com.sparcleads.atracker.core.model.WebAccessInfo
import com.sparcleads.atracker.core.model.WebhookDelivery
import com.sparcleads.atracker.core.model.WfBulk
import com.sparcleads.atracker.core.model.WfPreset
import com.sparcleads.atracker.core.model.WhatsNewEntry
import com.sparcleads.atracker.core.model.WorkflowCard
import com.sparcleads.atracker.core.model.YearClosePreview
import com.sparcleads.atracker.core.model.YearLevelMove
import com.sparcleads.atracker.core.model.YearLevels
import com.sparcleads.atracker.core.model.YearUndoResult
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import java.util.UUID
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/** What the Leads tab asks for (§2.4–§2.6); turned into the `leads_list` argument. */
data class LeadQuery(
    val search: String = "",
    val sort: LeadSort = LeadSort.NEXT_CALL,
    val mine: Boolean = false,
    val starred: Boolean = false,
    val stageIds: List<String> = emptyList(),
    val ratings: List<String> = emptyList(),
    val nextCall: String? = null,
    val includeClosed: Boolean = false,
    /** The "🔮 AI Hot" chip. */
    val aiHot: Boolean = false,
    /** The filter sheet (D236). */
    val filters: LeadFilters = LeadFilters(),
    val group: LeadGroup? = null,
    /** Only leads following this course's pipeline (D308, the board's course picker). */
    val pipelineCourse: String? = null
)

/** Leads (RPCs of 20261202000900_leads_core.sql and 20261202001000_leads_list.sql). */
class LeadRepository(private val api: SupabaseRpc) {
    suspend fun page(query: LeadQuery, me: String?, offset: Int, limit: Int = PAGE): Result<LeadPage> = api.rpc(
        "leads_list",
        buildJsonObject {
            put(
                "p",
                buildJsonObject {
                    if (query.search.isNotBlank()) put("q", query.search.trim())
                    put("sort", query.sort.key)
                    put("offset", offset)
                    put("limit", limit)
                    if (query.starred) put("starred", true)
                    // the sheet's choices first; the chips and the board narrow them further
                    query.filters.toJson().forEach { (k, v) -> put(k, v) }
                    if (query.mine && me != null) put("assigned_to", strings(listOf(me)))
                    if (query.stageIds.isNotEmpty()) put("stage_ids", strings(query.stageIds))
                    if (query.ratings.isNotEmpty()) put("ratings", strings(query.ratings))
                    query.nextCall?.let { put("next_call", it) }
                    if (query.includeClosed) put("closed", "include")
                    if (query.aiHot) put("ai_levels", strings(listOf("hot")))
                    query.group?.let { put("group", it.key) }
                    query.pipelineCourse?.let { put("pipeline_course", it) }
                }
            )
        }
    )

    /** What the filter sheet offers beyond [lookups]: tags, campaigns, lead types and people (D236). */
    suspend fun filterLists(): Result<FilterLists> = api.guard {
        val db = api.supabase.postgrest
        val structureForFilters = structure().getOrNull()
        FilterLists(
            tags = db.from("tags").select { order("sort_order", Order.ASCENDING) }.decodeList<TagItem>().filter { it.isActive },
            campaigns = db.from("campaigns").select { order("name", Order.ASCENDING) }.decodeList<LookupItem>().filter { it.isActive },
            leadTypes = db.from("lead_types").select {
                order("sort_order", Order.ASCENDING)
            }.decodeList<LookupItem>().filter { it.isActive },
            people = handoverPeople().getOrDefault(emptyList()),
            batches = db.from("batches").select { order("sort_order", Order.ASCENDING) }.decodeList<BatchChoice>().filter { it.isActive },
            branches = structureForFilters?.let { s -> s.branches.filter { it.active && s.worksIn(it.id) } }.orEmpty(),
            departments = structureForFilters?.takeIf { it.settings.useDepartments }
                ?.let { s -> s.departments.filter { it.active && s.worksIn(it.branchId) } }.orEmpty(),
            ownFields = fieldsList().getOrDefault(emptyList()).filter { !it.archived && it.editable }
        )
    }

    /** Saved views of the leads list (D306); row security and `list_views` decide which. */
    suspend fun listViews(): Result<ListViews> = api.rpc("list_views")

    /** Saved views of the Students list (D309). */
    suspend fun studentViews(): Result<ListViews> = api.rpc("list_views", buildJsonObject { put("p_list", "students") })

    /** Adds ([id] null) or changes a view. [roles] limits a shared one; [sort] null keeps the list's sort. */
    suspend fun savedFilterSave(
        id: String?,
        name: String,
        filters: JsonObject,
        shared: Boolean,
        roles: List<String>,
        sort: String?,
        group: String?,
        list: String = "leads"
    ): Result<String> = api.rpc(
        "saved_filter_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
            put("p_filters", filters)
            put("p_shared", shared)
            put("p_roles", if (roles.isEmpty()) JsonNull else buildJsonArray { roles.forEach { add(JsonPrimitive(it)) } })
            put("p_sort", sort)
            put("p_group", group)
            // left out for leads, so a server of before D309 still saves them
            if (list != "leads") put("p_list", list)
        }
    )

    suspend fun get(id: String): Result<LeadDetail> = api.rpc("lead_get", buildJsonObject { put("p_id", id) })

    /** Adds a lead; the request id makes a retried save land once (§2.10 additions). */
    suspend fun create(
        row: Map<String, String?>,
        courseIds: List<String>,
        requestId: String = UUID.randomUUID().toString(),
        custom: JsonObject? = null
    ): Result<String> = api.rpc(
        "create_lead",
        buildJsonObject {
            put("p_row", row.toJson().withCustom(custom))
            put("p_course_ids", strings(courseIds))
            put("p_tag_ids", JsonArray(emptyList()))
            put("p_request_id", requestId)
        }
    )

    suspend fun update(
        id: String,
        changes: Map<String, String?>,
        version: Int,
        courseIds: List<String>?,
        custom: JsonObject? = null
    ): Result<UpdateResult> = api.rpc(
        "update_lead",
        buildJsonObject {
            put("p_id", id)
            put("p_changes", changes.toJson().withCustom(custom))
            put("p_version", version)
            put("p_course_ids", courseIds?.let { strings(it) } ?: JsonNull)
            put("p_tag_ids", JsonNull)
        }
    )

    suspend fun findByContact(phone: String?, whatsapp: String?, username: String?, exclude: String?): Result<List<DuplicateLead>> =
        api.rpc(
            "find_leads_by_contact",
            buildJsonObject {
                put("p_phone", phone)
                put("p_whatsapp", whatsapp)
                put("p_username", username)
                put("p_exclude", exclude)
            }
        )

    suspend fun addPhone(leadId: String, phone: String): Result<Unit> = api.rpcUnit(
        "add_lead_phone",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_phone", phone)
        }
    )

    /** Which of these numbers are already leads I can see (Import numbers, D224). */
    suspend fun leadsByNumbers(phones: List<String>): Result<List<NumberLead>> = if (phones.isEmpty()) {
        Result.success(emptyList())
    } else {
        api.rpc(
            "leads_by_numbers",
            buildJsonObject { put("p_phones", buildJsonArray { phones.take(1000).forEach { add(JsonPrimitive(it)) } }) }
        )
    }

    suspend fun star(leadId: String, on: Boolean): Result<Unit> = api.rpcUnit(
        "star_lead",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_on", on)
        }
    )

    suspend fun touch(leadId: String): Result<Unit> = api.rpcUnit("touch_lead", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun delete(ids: List<String>, restore: Boolean): Result<Int> = api.rpc(
        "delete_leads",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_restore", restore)
        }
    )

    /** Stages, sources and courses of the current institution (row security limits them). */
    suspend fun lookups(): Result<Lookups> = api.guard {
        val db = api.supabase.postgrest
        Lookups(
            stages = db.from("pipeline_stages").select { order("sort_order", Order.ASCENDING) }.decodeList<Stage>(),
            sources = db.from("lead_sources").select { order("sort_order", Order.ASCENDING) }.decodeList<LookupItem>(),
            courses = db.from("courses").select { order("sort_order", Order.ASCENDING) }.decodeList<LookupItem>(),
            lostReasons = db.from("lost_reasons").select { order("sort_order", Order.ASCENDING) }.decodeList<LookupItem>()
        )
    }

    // --- pipeline and next calls (20261202001100_pipeline_followups.sql) ---

    suspend fun pipeline(leadId: String): Result<LeadPipeline> = api.rpc("lead_pipeline", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun stageCheck(leadId: String, stageId: String): Result<StageCheck> = api.rpc(
        "stage_check",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_stage_id", stageId)
        }
    )

    suspend fun moveStage(leadId: String, stageId: String, note: String?, dueAt: String?, override: Boolean = false): Result<MoveResult> =
        api.rpc(
            "move_lead_stage",
            buildJsonObject {
                put("p_lead_id", leadId)
                put("p_stage_id", stageId)
                put("p_note", note)
                put("p_due_at", dueAt)
                if (override) put("p_override", true)
            }
        )

    suspend fun markLost(
        leadId: String,
        reasonId: String,
        note: String?,
        reviveAt: String?,
        subReasonId: String? = null,
        competitorId: String? = null,
        competitorText: String? = null
    ): Result<Unit> = api.rpcUnit(
        "mark_lost",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_reason_id", reasonId)
            put("p_note", note)
            put("p_revive_at", reviveAt)
            put("p_sub_reason_id", subReasonId)
            put("p_competitor_id", competitorId)
            put("p_competitor_text", competitorText)
        }
    )

    suspend fun reopen(leadId: String, stageId: String?, note: String?): Result<Unit> = api.rpcUnit(
        "reopen_lead",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_stage_id", stageId)
            put("p_note", note)
        }
    )

    // --- admission (20261204000100_admission.sql) ---

    suspend fun admissionForm(leadId: String): Result<AdmissionForm> =
        api.rpc("admission_form", buildJsonObject { put("p_lead_id", leadId) })

    /** Student ID rules of every course, batch and section (D272); the table is readable by members. */
    suspend fun studentIdRules(): Result<List<com.sparcleads.atracker.core.model.StudentIdRule>> = api.guard {
        api.supabase.postgrest.from("student_id_rules").select().decodeList<com.sparcleads.atracker.core.model.StudentIdRule>()
    }

    /** Sets the rule of one place; kind "inherit" removes it. */
    suspend fun saveStudentIdRule(level: String, targetId: String, kind: String, pattern: String?, start: Long?, end: Long?): Result<Unit> =
        api.rpcUnit(
            "student_id_rule_save",
            buildJsonObject {
                put("p_level", level)
                put("p_target", targetId)
                put(
                    "p_row",
                    buildJsonObject {
                        put("kind", kind)
                        put("pattern", pattern)
                        put("start", start)
                        put("end", end)
                    }
                )
            }
        )

    suspend fun admissionBatches(courseId: String, yearId: String? = null): Result<List<AdmissionBatch>> = api.rpc(
        "admission_batches",
        buildJsonObject {
            put("p_course_id", courseId)
            put("p_year_id", yearId)
        }
    )

    // --- guardians (20261204000700_guardians.sql, §3.1 0.9.2) ---

    suspend fun leadGuardians(leadId: String): Result<LeadGuardians> = api.rpc(
        "lead_guardians",
        buildJsonObject {
            put("p_lead_id", leadId)
        }
    )

    suspend fun saveGuardian(leadId: String, id: String?, row: JsonObject): Result<String> = api.rpc(
        "guardian_save",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_id", id)
            put("p", row)
        }
    )

    suspend fun deleteGuardian(id: String): Result<Unit> = api.rpcUnit("guardian_delete", buildJsonObject { put("p_id", id) })

    // --- lotteries, admission tests, portal applications (20261204000800_selection.sql, §3.1 0.9.3) ---

    suspend fun leadSelection(leadId: String): Result<LeadSelection> = api.rpc(
        "lead_selection",
        buildJsonObject {
            put("p_lead_id", leadId)
        }
    )

    suspend fun lotteries(yearId: String?): Result<LotteriesPage> = api.rpc("lotteries_list", buildJsonObject { put("p_year_id", yearId) })

    suspend fun lottery(id: String): Result<Lottery> = api.rpc("lottery_get", buildJsonObject { put("p_id", id) })

    /** Create ([id] null) or change a lottery: name, course_id, source, seats, quotas, confirm_by, confirm_hours. */
    suspend fun saveLottery(id: String?, row: JsonObject): Result<String> = api.rpc(
        "lottery_save",
        buildJsonObject {
            put("p_id", id)
            put("p", row)
        }
    )

    /** [rows]: [{lead_id, serial?, quota?}]. */
    suspend fun lotteryAddEntries(id: String, rows: JsonArray): Result<Int> = api.rpc(
        "lottery_entries_add",
        buildJsonObject {
            put("p_id", id)
            put("p_rows", rows)
        }
    )

    suspend fun lotteryRemoveEntry(entryId: String): Result<Unit> =
        api.rpcUnit("lottery_entry_remove", buildJsonObject { put("p_entry_id", entryId) })

    suspend fun lotteryDraw(id: String, reason: String?): Result<DrawResult> = api.rpc(
        "lottery_draw",
        buildJsonObject {
            put("p_id", id)
            put("p_reason", reason)
        }
    )

    suspend fun lotteryVerify(drawId: String): Result<DrawCheck> = api.rpc("lottery_verify", buildJsonObject { put("p_draw_id", drawId) })

    suspend fun lotteryImport(id: String, winners: List<String>, waitlist: List<String>, dry: Boolean): Result<LotteryImportResult> =
        api.rpc(
            "lottery_import",
            buildJsonObject {
                put("p_id", id)
                put(
                    "p",
                    buildJsonObject {
                        put("winners", JsonArray(winners.map { JsonPrimitive(it) }))
                        put("waitlist", JsonArray(waitlist.map { JsonPrimitive(it) }))
                    }
                )
                put("p_dry", dry)
            }
        )

    /** Returns the public page token. */
    suspend fun lotteryPublish(id: String): Result<String> = api.rpc("lottery_publish", buildJsonObject { put("p_id", id) })

    /** [result]: confirmed or withdrawn. */
    suspend fun lotteryEntrySet(entryId: String, result: String, note: String?): Result<Unit> = api.rpcUnit(
        "lottery_entry_set",
        buildJsonObject {
            put("p_entry_id", entryId)
            put("p_result", result)
            put("p_note", note)
        }
    )

    suspend fun lotteryClose(id: String): Result<Unit> = api.rpcUnit("lottery_close", buildJsonObject { put("p_id", id) })

    suspend fun tests(yearId: String?): Result<TestsPage> = api.rpc("tests_list", buildJsonObject { put("p_year_id", yearId) })

    suspend fun test(id: String): Result<AdmissionTest> = api.rpc("test_get", buildJsonObject { put("p_id", id) })

    suspend fun saveTest(id: String?, row: JsonObject): Result<String> = api.rpc(
        "test_save",
        buildJsonObject {
            put("p_id", id)
            put("p", row)
        }
    )

    suspend fun setTestReminder(testId: String, on: Boolean): Result<Unit> = api.rpcUnit(
        "test_reminder_set",
        buildJsonObject {
            put("p_test_id", testId)
            put("p_on", on)
        }
    )

    suspend fun saveTestSlots(testId: String, row: JsonObject): Result<Unit> = api.rpcUnit(
        "test_slots_save",
        buildJsonObject {
            put("p_test_id", testId)
            put("p", row)
        }
    )

    suspend fun testAddCandidates(testId: String, leadIds: List<String>): Result<Int> = api.rpc(
        "test_candidates_add",
        buildJsonObject {
            put("p_test_id", testId)
            put("p_lead_ids", JsonArray(leadIds.map { JsonPrimitive(it) }))
        }
    )

    suspend fun testRemoveCandidate(testId: String, leadId: String): Result<Unit> = api.rpcUnit(
        "test_candidate_remove",
        buildJsonObject {
            put("p_test_id", testId)
            put("p_lead_id", leadId)
        }
    )

    /** [rows]: [{lead_id, marks, absent}]. A reason is needed once the merit list is published. */
    suspend fun saveMarks(testId: String, rows: JsonArray, reason: String?): Result<Int> = api.rpc(
        "test_marks_save",
        buildJsonObject {
            put("p_test_id", testId)
            put("p_rows", rows)
            put("p_reason", reason)
        }
    )

    suspend fun meritPreview(testId: String, cutOff: Double?, seats: Int, waitlist: Int): Result<MeritPreview> = api.rpc(
        "merit_preview",
        buildJsonObject {
            put("p_test_id", testId)
            put("p_cut_off", cutOff)
            put("p_seats", seats)
            put("p_waitlist", waitlist)
        }
    )

    /** [row]: cut_off, seats, waitlist, offer_days. Returns the public page token. */
    suspend fun meritPublish(testId: String, row: JsonObject, reason: String?): Result<String> = api.rpc(
        "merit_publish",
        buildJsonObject {
            put("p_test_id", testId)
            put("p", row)
            put("p_reason", reason)
        }
    )

    suspend fun meritUnpublish(testId: String, reason: String): Result<Unit> = api.rpcUnit(
        "merit_unpublish",
        buildJsonObject {
            put("p_test_id", testId)
            put("p_reason", reason)
        }
    )

    suspend fun saveExternalApp(leadId: String, id: String?, row: JsonObject): Result<String> = api.rpc(
        "external_app_save",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_id", id)
            put("p", row)
        }
    )

    suspend fun deleteExternalApp(id: String): Result<Unit> = api.rpcUnit("external_app_delete", buildJsonObject { put("p_id", id) })

    suspend fun externalApps(portal: String?, result: String?): Result<ExternalAppsPage> = api.rpc(
        "external_apps_list",
        buildJsonObject {
            put("p_portal", portal)
            put("p_result", result)
        }
    )

    /** [rows]: [{roll, result, round?}]. */
    suspend fun importPortalResults(portal: String, rows: JsonArray, dry: Boolean): Result<PortalImportResult> = api.rpc(
        "external_apps_import",
        buildJsonObject {
            put("p_portal", portal)
            put("p_rows", rows)
            put("p_dry", dry)
        }
    )

    // --- years and the waitlist (20261204000600_years_waitlist.sql, §3.2, §3.1 0.9.2) ---

    suspend fun waitlistAdd(leadId: String, courseId: String, batchId: String?, note: String?): Result<WaitlistEntry> = api.rpc(
        "waitlist_add",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_course_id", courseId)
            put("p_batch_id", batchId)
            put("p_note", note)
        }
    )

    /** [status]: removed (taken off) or declined (said no to a held seat). */
    suspend fun waitlistClose(id: String, status: String, note: String?): Result<Unit> = api.rpcUnit(
        "waitlist_close",
        buildJsonObject {
            put("p_id", id)
            put("p_status", status)
            put("p_note", note)
        }
    )

    suspend fun leadWaitlist(leadId: String): Result<WaitlistEntry?> = api.rpc(
        "lead_waitlist",
        buildJsonObject {
            put("p_lead_id", leadId)
        }
    )

    suspend fun waitlist(yearId: String?): Result<WaitlistPage> = api.rpc("waitlist_list", buildJsonObject { put("p_year_id", yearId) })

    suspend fun yearCreateNext(fromId: String, row: JsonObject, dry: Boolean): Result<NextYearPlan> = api.rpc(
        "year_create_next",
        buildJsonObject {
            put("p_from", fromId)
            put("p", row)
            put("p_dry", dry)
        }
    )

    /** The levels, the year each uses, and their classes (D328). */
    suspend fun yearLevels(): Result<YearLevels> = api.rpc("year_levels")

    suspend fun setLevelCourses(levelId: String, courseIds: Collection<String>): Result<Unit> = api.rpcUnit(
        "level_courses_set",
        buildJsonObject {
            put("p_level_id", levelId)
            put("p_course_ids", buildJsonArray { courseIds.forEach { add(JsonPrimitive(it)) } })
        }
    )

    /** Moves (or with [dry] only counts) the level's open leads and empty batches from the shared year. */
    suspend fun moveLevelYear(yearId: String, dry: Boolean): Result<YearLevelMove> = api.rpc(
        "year_level_move",
        buildJsonObject {
            put("p_id", yearId)
            put("p_dry", dry)
        }
    )

    /** The open years this lead can move to: shared ones and those of its level. */
    suspend fun leadYearOptions(leadId: String): Result<List<AcademicYear>> = api.rpc(
        "lead_year_options",
        buildJsonObject { put("p_lead_id", leadId) }
    )

    suspend fun yearOpen(id: String, makeCurrent: Boolean): Result<Unit> = api.rpcUnit(
        "year_open",
        buildJsonObject {
            put("p_id", id)
            put("p_make_current", makeCurrent)
        }
    )

    suspend fun yearClosePreview(id: String): Result<YearClosePreview> = api.rpc("year_close_preview", buildJsonObject { put("p_id", id) })

    suspend fun yearClose(id: String, plan: JsonObject): Result<CloseResult> = api.rpc(
        "year_close",
        buildJsonObject {
            put("p_id", id)
            put("p", plan)
        }
    )

    suspend fun yearCloseUndo(closureId: String): Result<YearUndoResult> =
        api.rpc("year_close_undo", buildJsonObject { put("p_closure_id", closureId) })

    suspend fun previewStudentRef(courseId: String, batchId: String?, sectionId: String?): Result<StudentRefPreview> = api.rpc(
        "preview_student_ref",
        buildJsonObject {
            put("p_course_id", courseId)
            put("p_batch_id", batchId)
            put("p_section_id", sectionId)
        }
    )

    suspend fun markAdmitted(
        leadId: String,
        courseId: String,
        batchId: String?,
        sectionId: String?,
        admittedAt: String?,
        studentRef: String?,
        note: String?,
        custom: JsonObject? = null
    ): Result<AdmitResult> = api.rpc(
        "mark_admitted",
        buildJsonObject {
            if (custom != null) put("p_custom", custom)
            put("p_lead_id", leadId)
            put("p_course_id", courseId)
            put("p_batch_id", batchId)
            put("p_admitted_at", admittedAt)
            put("p_student_ref", studentRef)
            put("p_note", note)
            put("p_section_id", sectionId)
        }
    )

    /** The student's own values (D258). */
    suspend fun studentFields(leadId: String): Result<com.sparcleads.atracker.core.model.StudentFields> =
        api.rpc("student_fields", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun saveStudentFields(leadId: String, custom: JsonObject): Result<Unit> = api.rpcUnit(
        "student_fields_save",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_custom", custom)
        }
    )

    /** Own values of the lead's payments, by payment id (D258). */
    suspend fun paymentFields(leadId: String): Result<Map<String, JsonObject>> =
        api.rpc("payment_fields", buildJsonObject { put("p_lead_id", leadId) })

    /** Moves a lead that is not admitted to another academic year (D273). */
    suspend fun setLeadYear(leadId: String, yearId: String): Result<Unit> = api.rpcUnit(
        "set_lead_year",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_year_id", yearId)
        }
    )

    /** Moves an admitted student to another course, batch or section (D273, the Admission Officer). */
    suspend fun setAdmissionPlacement(leadId: String, courseId: String, batchId: String, sectionId: String?): Result<Unit> = api.rpcUnit(
        "set_admission_placement",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_course_id", courseId)
            put("p_batch_id", batchId)
            put("p_section_id", sectionId)
        }
    )

    suspend fun cancelAdmission(leadId: String, reason: String, note: String?): Result<Unit> = api.rpcUnit(
        "cancel_admission",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_reason", reason)
            put("p_note", note)
        }
    )

    // --- papers (20261204000150_papers.sql) ---

    suspend fun leadPapers(leadId: String): Result<LeadPapers> = api.rpc("lead_papers", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun setLeadPaper(leadId: String, paperId: String, row: JsonObject): Result<PaperResult> = api.rpc(
        "set_lead_paper",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_paper_id", paperId)
            put("p_row", row)
        }
    )

    /** A paper the applicant sent, from the private bucket (D316). */
    suspend fun paperFile(path: String): Result<ByteArray> = api.guard { storageCall("object/authenticated/applicant-papers/$path", "GET") }

    /** Accepts a sent paper, or sends it back with [reason] for the applicant. */
    suspend fun paperFileReview(id: String, accept: Boolean, reason: String?): Result<PaperResult> = api.rpc(
        "paper_file_review",
        buildJsonObject {
            put("p_id", id)
            put("p_accept", accept)
            put("p_reason", reason)
        }
    )

    suspend fun setPaperReturned(leadId: String, paperId: String, returned: Boolean): Result<Unit> = api.rpcUnit(
        "set_paper_returned",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_paper_id", paperId)
            put("p_returned", returned)
        }
    )

    suspend fun setPaperFolder(leadId: String, keptAt: String?): Result<Unit> = api.rpcUnit(
        "set_paper_folder",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_kept_at", keptAt)
        }
    )

    suspend fun paperPlaces(): Result<List<String>> = api.rpc("paper_place_suggestions")

    suspend fun admissionPapers(): Result<List<AdmissionPaper>> = api.guard {
        api.supabase.postgrest.from("admission_papers").select { order("sort_order", Order.ASCENDING) }.decodeList<AdmissionPaper>()
    }

    suspend fun saveAdmissionPaper(id: String?, row: JsonObject): Result<String> = api.rpc(
        "admission_paper_save",
        buildJsonObject {
            put("p_id", id)
            put("p_row", row)
        }
    )

    /** "deleted", or "switched_off" when the paper was already ticked on a lead. */
    suspend fun deleteAdmissionPaper(id: String): Result<String> = api.rpc("admission_paper_delete", buildJsonObject { put("p_id", id) })

    suspend fun reorderAdmissionPapers(ids: List<String>): Result<Unit> = api.rpcUnit(
        "admission_papers_reorder",
        buildJsonObject { put("p_ids", JsonArray(ids.map { JsonPrimitive(it) })) }
    )

    // --- Students tab (20261204000200_students.sql) ---

    suspend fun canSeeStudents(): Result<Boolean> = api.rpc("can_see_students")

    /** Settings → Phone contacts access (D264): may this person make leads from the phone's contacts. */
    suspend fun canImportContacts(): Result<Boolean> = api.rpc("can_import_contacts")

    suspend fun staffSmsStatus(): Result<com.sparcleads.atracker.core.model.StaffSmsStatus> = api.rpc("staff_sms_status")

    suspend fun students(q: String?, picks: StudentPicks, yearId: String?, offset: Int, limit: Int = 30): Result<StudentsPage> = api.rpc(
        "students_list",
        buildJsonObject {
            put(
                "p",
                buildJsonObject {
                    put("q", q)
                    put("chip", picks.chip)
                    put("sort", picks.sort)
                    put("course_id", picks.courseId)
                    put("year_id", yearId)
                    put("offset", offset)
                    put("limit", limit)
                }
            )
        }
    )

    suspend fun studentsSummary(yearId: String?): Result<StudentsSummary> =
        api.rpc("students_summary", buildJsonObject { put("p_year_id", yearId) })

    suspend fun academicYears(): Result<List<AcademicYear>> = api.rpc("academic_years_list")

    suspend fun saveAcademicYear(id: String?, row: JsonObject): Result<String> = api.rpc(
        "academic_year_save",
        buildJsonObject {
            put("p_id", id)
            put("p_row", row)
        }
    )

    suspend fun setCurrentYear(id: String): Result<Unit> = api.rpcUnit("academic_year_set_current", buildJsonObject { put("p_id", id) })

    suspend fun saveSection(id: String?, batchId: String, name: String, active: Boolean): Result<String> = api.rpc(
        "batch_section_save",
        buildJsonObject {
            put("p_id", id)
            put("p_batch_id", batchId)
            put("p_name", name)
            put("p_active", active)
        }
    )

    suspend fun setPipelineCourse(leadId: String, courseId: String): Result<Unit> = api.rpcUnit(
        "set_pipeline_course",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_course_id", courseId)
        }
    )

    suspend fun scheduleFollowUp(leadId: String, dueAt: String, note: String?): Result<String> = api.rpc(
        "schedule_follow_up",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_due_at", dueAt)
            put("p_note", note)
        }
    )

    suspend fun cancelFollowUp(leadId: String): Result<Unit> = api.rpcUnit("cancel_follow_up", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun dueCalls(all: Boolean, offset: Int = 0): Result<DueCalls> = api.rpc(
        "due_follow_ups",
        buildJsonObject {
            put("p_scope", if (all) "all" else "mine")
            put("p_offset", offset)
            put("p_limit", 50)
        }
    )

    suspend fun canUseBoard(): Result<Boolean> = api.rpc("can_use_board")

    // --- calls (20261202001200_calls.sql) ---

    /** The newest calls and notes of a lead, newest first (D277). */
    suspend fun touches(leadId: String, limit: Int = 3): Result<List<com.sparcleads.atracker.core.model.LastTouch>> = api.rpc(
        "lead_touches",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_limit", limit)
        }
    )

    suspend fun calls(leadId: String): Result<LeadCalls> = api.rpc("lead_calls", buildJsonObject { put("p_lead_id", leadId) })

    /** A call written by hand from the Call result sheet; returns the call id. */
    suspend fun logCall(
        leadId: String,
        outcome: String,
        notes: String?,
        durationSec: Int?,
        direction: String = "outgoing",
        channel: String = "phone",
        media: String? = null,
        request: String? = null
    ): Result<String> = api.rpc(
        "log_call",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_outcome", outcome)
            put("p_notes", notes)
            put("p_duration_sec", durationSec)
            put("p_direction", direction)
            put("p_channel", channel)
            put("p_media", media)
            // the same save sent twice is one call (D395)
            if (request != null) put("p_device_id", "req:$request")
        }
    )

    // Voice notes (§2.44, D369)

    suspend fun voiceNotes(leadId: String): Result<com.sparcleads.atracker.core.model.LeadVoiceNotes> =
        api.rpc("lead_voice_notes", buildJsonObject { put("p_lead", leadId) })

    /** The audio first; [voiceAdd] then puts it on the lead. */
    suspend fun voiceUpload(path: String, bytes: ByteArray): Result<Unit> = api.guard {
        storageCall("object/lead-media/$path", "POST", bytes, "audio/mp4")
        Unit
    }

    suspend fun voiceAdd(v: com.sparcleads.atracker.core.model.WaitingVoice, size: Int): Result<Unit> = api.rpcUnit(
        "voice_note_add",
        buildJsonObject {
            put("p_id", v.id)
            put("p_lead", v.leadId)
            put("p_context", v.context)
            put("p_duration", v.durationSec)
            put("p_size", size)
            put("p_recorded_at", v.at)
            put("p_call", v.callId)
        }
    )

    suspend fun voiceLink(ids: Set<String>, callId: String): Result<Unit> = api.rpcUnit(
        "voice_notes_link",
        buildJsonObject {
            put("p_ids", kotlinx.serialization.json.JsonArray(ids.map { kotlinx.serialization.json.JsonPrimitive(it) }))
            put("p_call", callId)
        }
    )

    suspend fun voiceDelete(id: String, restore: Boolean = false): Result<Unit> = api.rpcUnit(
        "voice_note_delete",
        buildJsonObject {
            put("p_id", id)
            put("p_restore", restore)
        }
    )

    /** Asks once more for the text of a voice note (D370). */
    suspend fun voiceTranscript(id: String): Result<Unit> = api.rpcUnit("voice_transcript_retry", buildJsonObject { put("p_id", id) })

    suspend fun voiceFile(path: String): Result<ByteArray> = api.guard { storageCall("object/authenticated/lead-media/$path", "GET") }

    suspend fun addCallNote(callId: String, note: String): Result<Unit> = api.rpcUnit(
        "add_call_note",
        buildJsonObject {
            put("p_call_id", callId)
            put("p_note", note)
        }
    )

    /** Returns the timeline line id, for Undo. */
    suspend fun deleteCall(callId: String, noteOnly: Boolean): Result<Long> =
        api.rpc(if (noteOnly) "delete_call_note" else "delete_call_log", buildJsonObject { put("p_call_id", callId) })

    /** Undoes a merge within 30 days (D271): the other leads, their calls, follow-ups and stars come back. */
    suspend fun unmergeLead(mergeId: String): Result<Unit> = api.rpcUnit("unmerge_lead", buildJsonObject { put("p_merge_id", mergeId) })

    suspend fun restore(activityId: Long): Result<Unit> = api.rpcUnit(
        "restore_deleted",
        buildJsonObject {
            put("p_activity_id", activityId)
        }
    )

    // --- call lock and double-call (20261202001300_call_sync_lock.sql) ---

    suspend fun startCallLock(leadId: String, force: Boolean): Result<CallLock> = api.rpc(
        "start_call_lock",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_channel", "phone")
            put("p_force", force)
        }
    )

    // --- messaging consent (20261202000600_messaging_consent.sql, D275) ---

    /** The Consent card; fails with a permission error for people without `consent.view`. */
    suspend fun consentGet(kind: String, value: String): Result<com.sparcleads.atracker.core.model.ConsentInfo> = api.rpc(
        "consent_get",
        buildJsonObject {
            put("p_kind", kind)
            put("p_value", value)
        }
    )

    /** Records what the person said: a stop, an agreement or a stop of everything. */
    suspend fun consentRecord(
        kind: String,
        value: String,
        channels: List<String>,
        action: String,
        method: String,
        note: String?
    ): Result<Unit> = api.rpcUnit(
        "consent_record",
        buildJsonObject {
            put("p_kind", kind)
            put("p_value", value)
            put("p_channels", buildJsonArray { channels.forEach { add(JsonPrimitive(it)) } })
            put("p_action", action)
            put("p_method", method)
            put("p_note", note)
        }
    )

    /** The newest agreement text of a public form, or null when none was published. */
    suspend fun consentText(formKey: String): Result<com.sparcleads.atracker.core.model.ConsentText?> = api.guard {
        api.supabase.postgrest.from("consent_texts").select { order("version", Order.DESCENDING) }
            .decodeList<com.sparcleads.atracker.core.model.ConsentText>().firstOrNull { it.formKey == formKey }
    }

    /** Publishes a new frozen version (the same text keeps the old one); returns the version. */
    suspend fun publishConsentText(formKey: String, textEn: String, textBn: String, channels: List<String>): Result<Int> = api.rpc(
        "publish_consent_text",
        buildJsonObject {
            put("p_form_key", formKey)
            put("p_text_en", textEn)
            put("p_text_bn", textBn)
            put("p_channels", buildJsonArray { channels.forEach { add(JsonPrimitive(it)) } })
        }
    )

    /** Who else is on a call with these leads right now; empty when the setting hides it on cards. */
    suspend fun activeCallLocks(leadIds: List<String>): Result<List<com.sparcleads.atracker.core.model.ActiveCallLock>> = api.rpc(
        "active_call_locks",
        buildJsonObject { put("p_lead_ids", buildJsonArray { leadIds.take(300).forEach { add(JsonPrimitive(it)) } }) }
    )

    /** What the card design needs beyond the list's rows (D307). */
    suspend fun leadCardFacts(leadIds: List<String>): Result<List<com.sparcleads.atracker.core.model.CardFacts>> = api.rpc(
        "lead_card_facts",
        buildJsonObject { put("p_lead_ids", buildJsonArray { leadIds.take(300).forEach { add(JsonPrimitive(it)) } }) }
    )

    suspend fun endCallLock(leadId: String?): Result<Unit> = api.rpcUnit("end_call_lock", buildJsonObject { put("p_lead_id", leadId) })

    /** Null when nobody else was in touch within the window. */
    suspend fun recentContact(leadId: String): Result<RecentContact?> =
        api.rpc("recent_contact", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun logDoubleCall(leadId: String, other: String, minutes: Int, kind: String): Result<Unit> = api.rpcUnit(
        "log_double_call",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_other_name", other)
            put("p_minutes", minutes)
            put("p_kind", kind)
        }
    )

    // --- duplicates and merge (20261202001400_merge.sql) ---

    suspend fun duplicateGroups(offset: Int = 0): Result<DupGroups> =
        api.rpc("lead_duplicate_groups", buildJsonObject { put("p_offset", offset) })

    suspend fun notTheSame(ids: List<String>): Result<Unit> = api.rpcUnit(
        "lead_duplicates_ignore",
        buildJsonObject {
            put("p_ids", strings(ids))
        }
    )

    suspend fun sameNumber(leadId: String): Result<List<SameNumberLead>> =
        api.rpc("lead_duplicates_of", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun mergePreview(main: String, others: List<String>): Result<MergePreview> = api.rpc(
        "merge_preview",
        buildJsonObject {
            put("p_main", main)
            put("p_others", strings(others))
        }
    )

    /** [fields]: field → the lead whose value to keep. Returns the merge id. */
    suspend fun merge(main: String, others: List<String>, fields: Map<String, String>): Result<String> = api.rpc(
        "merge_leads",
        buildJsonObject {
            put("p_main", main)
            put("p_others", strings(others))
            put("p_fields", JsonObject(fields.mapValues { JsonPrimitive(it.value) }))
        }
    )

    // --- fees (20261204000300_fees.sql, §3.9–3.10: admission-time money only) ---

    suspend fun leadFee(leadId: String): Result<LeadFee> = api.rpc("lead_fee", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun startNegotiation(leadId: String, courseId: String): Result<String> = api.rpc(
        "start_negotiation",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_course_id", courseId)
        }
    )

    suspend fun addNegotiationEvent(negId: String, kind: String, amount: Double?, note: String?): Result<Unit> = api.rpcUnit(
        "add_negotiation_event",
        buildJsonObject {
            put("p_neg_id", negId)
            put("p_kind", kind)
            put("p_amount", amount)
            put("p_note", note)
        }
    )

    suspend fun requestDiscount(negId: String, row: JsonObject): Result<DiscountAnswer> = api.rpc(
        "request_discount",
        buildJsonObject {
            put("p_neg_id", negId)
            put("p", row)
        }
    )

    suspend fun decideDiscount(id: String, approve: Boolean, note: String?): Result<Unit> = api.rpcUnit(
        "decide_discount",
        buildJsonObject {
            put("p_id", id)
            put("p_approve", approve)
            put("p_note", note)
        }
    )

    suspend fun cancelDiscount(id: String): Result<Unit> = api.rpcUnit("cancel_discount", buildJsonObject { put("p_id", id) })

    suspend fun discountQueue(): Result<DiscountQueue> = api.rpc("discount_queue")

    suspend fun discountsToAnswer(): Result<Int> = api.rpc("discounts_to_answer")

    /** True when the change waits for an approval flow (§3.14). */
    suspend fun setFinalFee(leadId: String, final: Double, reason: String): Result<Boolean> = api.rpc<JsonObject>(
        "set_final_fee",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_final", final)
            put("p_reason", reason)
        }
    ).map { (it["status"] as? JsonPrimitive)?.contentOrNull == "pending_approval" }

    // ---------------------------------------------------------------- number patterns and documents (§3.15, §3.16)

    suspend fun numberPatterns(): Result<NumberPatterns> = api.rpc("number_patterns_list")

    suspend fun numberPreview(docType: String, row: JsonObject): Result<NumberPreview> = api.rpc(
        "number_preview",
        buildJsonObject {
            put("p_doc_type", docType)
            put("p", row)
        }
    )

    /** [row] null goes back to the built-in pattern. */
    suspend fun saveNumberPattern(docType: String, row: JsonObject?): Result<Unit> = api.rpcUnit(
        "number_pattern_save",
        buildJsonObject {
            put("p_doc_type", docType)
            put("p", row ?: JsonNull)
        }
    )

    suspend fun documentTemplates(): Result<DocTemplates> = api.rpc("document_templates_list")

    /** [row] null goes back to the built-in layout. Returns the new version. */
    suspend fun saveDocumentTemplate(docType: String, language: String, row: JsonObject?): Result<Int> = api.rpc(
        "document_template_save",
        buildJsonObject {
            put("p_doc_type", docType)
            put("p_language", language)
            put("p", row ?: JsonNull)
        }
    )

    suspend fun issueDocument(docType: String, leadId: String, ref: String? = null, language: String? = null): Result<IssuedDocument> =
        api.rpc(
            "document_issue",
            buildJsonObject {
                put("p_doc_type", docType)
                put("p_lead_id", leadId)
                put("p_ref", ref)
                put("p_language", language)
            }
        )

    suspend fun leadDocuments(leadId: String): Result<LeadDocuments> =
        api.rpc("lead_documents", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun voidDocument(id: String): Result<Unit> = api.rpcUnit("document_void", buildJsonObject { put("p_id", id) })

    // ---------------------------------------------------------------- concession types (§3.17)

    suspend fun concessionTypes(): Result<ConcessionTypes> = api.rpc("concession_types_list")

    suspend fun saveConcessionType(id: String?, row: JsonObject): Result<String> = api.rpc(
        "concession_type_save",
        buildJsonObject {
            put("p_id", id)
            put("p", row)
        }
    )

    suspend fun deleteConcessionType(id: String): Result<Unit> = api.rpcUnit("concession_type_delete", buildJsonObject { put("p_id", id) })

    suspend fun concessionsFor(negId: String): Result<List<ConcessionOption>> =
        api.rpc("concessions_for", buildJsonObject { put("p_neg_id", negId) })

    suspend fun requestConcession(negId: String, typeId: String, note: String?): Result<DiscountAnswer> = api.rpc(
        "request_concession",
        buildJsonObject {
            put("p_neg_id", negId)
            put("p_type_id", typeId)
            put("p_note", note)
        }
    )

    // ---------------------------------------------------------------- payment links and collection (§3.18, §3.10 8.7)

    suspend fun paymentLinks(leadId: String): Result<LeadPaymentLinks> =
        api.rpc("lead_payment_links", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun createPaymentLink(leadId: String, amount: Double?): Result<PaymentLink> = api.rpc(
        "payment_link_create",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_amount", amount)
        }
    )

    suspend fun cancelPaymentLink(id: String): Result<Unit> = api.rpcUnit("payment_link_cancel", buildJsonObject { put("p_id", id) })

    /** The payments of a date range as table cells, for the Collection export (D261). */
    suspend fun collectionPayments(from: String, to: String): Result<PaymentsTable> = api.rpc<JsonObject>(
        "collection_payments",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    ).map { o ->
        fun text(e: kotlinx.serialization.json.JsonElement?, k: String) =
            ((e as? JsonObject)?.get(k) as? JsonPrimitive)?.contentOrNull.orEmpty()
        PaymentsTable(
            columns = (o["columns"] as? JsonArray).orEmpty().map { text(it, "label_en") to text(it, "label_bn") },
            rows = (o["rows"] as? JsonArray).orEmpty().map { r ->
                (r as JsonArray).map { c ->
                    val p = c as? JsonPrimitive
                    when {
                        p == null || p is JsonNull -> null
                        p.isString -> p.content
                        else -> p.content.toDoubleOrNull() ?: p.content
                    }
                }
            },
            more = (o["more"] as? JsonPrimitive)?.content == "true"
        )
    }

    suspend fun collectionReport(from: String, to: String): Result<CollectionReport> = api.rpc(
        "collection_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    // ---------------------------------------------------------------- Home numbers and Reports (§4.2)

    suspend fun homeSummary(): Result<HomeSummary> = api.rpc("home_summary", buildJsonObject {})

    suspend fun reportsCfg(): Result<ReportsCfg> = api.rpc("reports_cfg", buildJsonObject {})

    /** The institution's roles (Settings → Reports "Only some roles"). */
    suspend fun roleChoices(): Result<List<RoleChoice>> = api.rpc<RoleList>("members_list", buildJsonObject {}).map { it.roles }

    /** Active members and the roles (Settings → Pipeline board "Only some people"). */
    suspend fun memberChoices(): Result<Members> = api.rpc<Members>("members_list", buildJsonObject {})
        .map { m -> m.copy(members = m.members.filter { it.status == "active" }) }

    suspend fun leadReport(from: String, to: String, user: String? = null, course: String? = null): Result<LeadReport> = api.rpc(
        "lead_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", user)
            put("p_course", course)
        }
    )

    suspend fun callHeatmap(from: String, to: String, user: String? = null): Result<List<HeatCell>> = api.rpc(
        "call_heatmap",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", user)
        }
    )

    suspend fun dashboardTrend(from: String, to: String, user: String? = null): Result<Trend> = api.rpc(
        "dashboard_trend",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", user)
        }
    )

    // ---------------------------------------------------------------- admission contribution and scorecard (§4.3–4.4)

    suspend fun contribSummary(from: String, to: String): Result<ContribSummary> = api.rpc(
        "contrib_summary",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun contribStudents(from: String, to: String, search: String?, user: String?): Result<List<ContribStudentRow>> = api.rpc(
        "contrib_students",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_search", search)
            put("p_user", user)
        }
    )

    suspend fun contribStudent(leadId: String): Result<ContribStudent> =
        api.rpc("contrib_student", buildJsonObject { put("p_lead", leadId) })

    suspend fun contribPerson(userId: String, from: String, to: String): Result<ContribPerson> = api.rpc(
        "contrib_person",
        buildJsonObject {
            put("p_user", userId)
            put("p_from", from)
            put("p_to", to)
        }
    )

    /** Shares by hand: user id → whole percent (adding up to 100); empty goes back to worked out. */
    suspend fun contribSetManual(leadId: String, percents: Map<String, Int>): Result<Shares> = api.rpc(
        "contrib_set_manual",
        buildJsonObject {
            put("p_lead", leadId)
            put(
                "p_shares",
                JsonArray(
                    percents.filterValues { it > 0 }.map { (u, pc) ->
                        buildJsonObject {
                            put("user_id", u)
                            put("percent", pc)
                        }
                    }
                )
            )
        }
    )

    suspend fun scorecard(day: String?): Result<Scorecard> = api.rpc("scorecard", buildJsonObject { put("p_day", day) })

    // ---------------------------------------------------------------- credits and leaderboard (§4.5)

    suspend fun leaderboard(from: String, to: String): Result<Leaderboard> = api.rpc(
        "leaderboard",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun creditBreakdown(userId: String, from: String, to: String): Result<CreditBreakdown> = api.rpc(
        "credit_breakdown",
        buildJsonObject {
            put("p_user", userId)
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun creditStatus(): Result<CreditStatus> = api.rpc("credit_status", buildJsonObject {})

    suspend fun creditAdjust(userId: String, points: Int, reason: String): Result<Unit> = api.rpcUnit(
        "credit_adjust",
        buildJsonObject {
            put("p_user", userId)
            put("p_points", points)
            put("p_reason", reason)
        }
    )

    suspend fun leaderboardHide(userId: String, hidden: Boolean): Result<Unit> = api.rpcUnit(
        "leaderboard_hide",
        buildJsonObject {
            put("p_user", userId)
            put("p_hidden", hidden)
        }
    )

    // ---------------------------------------------------------------- AI (§7, 20261205001500_ai_core.sql)

    suspend fun aiGet(): Result<AiAdmin> = api.rpc("ai_get", buildJsonObject {})

    suspend fun aiKeySet(provider: String, key: String): Result<Unit> = api.rpcUnit(
        "ai_key_set",
        buildJsonObject {
            put("p_provider", provider)
            put("p_key", key.trim())
        }
    )

    suspend fun aiKeyRemove(provider: String): Result<Unit> = api.rpcUnit("ai_key_remove", buildJsonObject { put("p_provider", provider) })

    suspend fun aiKeyTest(provider: String): Result<Unit> = api.rpcUnit("ai_key_test", buildJsonObject { put("p_provider", provider) })

    // ---------------------------------------------------------------- AI chance (§7.1 6.4, 20261205001600_ai_chance.sql)

    suspend fun aiChanceCanView(): Result<Boolean> = api.rpc("ai_chance_can_view", buildJsonObject {})

    suspend fun aiChanceGet(leadId: String): Result<LeadChance> = api.rpc("ai_chance_get", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun aiChanceRequest(leadId: String, force: Boolean): Result<LeadChance> = api.rpc(
        "ai_chance_request",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_force", force)
        }
    )

    suspend fun aiChanceRequestMany(leadIds: List<String>, force: Boolean): Result<JsonObject> = api.rpc(
        "ai_chance_request_many",
        buildJsonObject {
            put("p_lead_ids", strings(leadIds))
            put("p_force", force)
        }
    )

    suspend fun aiChanceToday(limit: Int = 5): Result<List<ChanceToday>> = api.rpc(
        "ai_chance_today",
        buildJsonObject {
            put("p_limit", limit)
        }
    )

    suspend fun aiChanceCounts(): Result<ChanceCounts> = api.rpc("ai_chance_counts", buildJsonObject {})

    suspend fun aiChanceQueue(kind: String, now: Boolean): Result<Int> = api.rpc(
        "ai_chance_queue",
        buildJsonObject {
            put("p_kind", kind)
            put("p_now", now)
        }
    )

    suspend fun aiChanceStop(): Result<Int> = api.rpc("ai_chance_stop", buildJsonObject {})

    // ---------------------------------------------------------------- AI admission credit (§7.1 6.3, 20261205001700_ai_credit.sql)

    suspend fun aiCreditGet(leadId: String): Result<AiCredit> = api.rpc("ai_credit_get", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun aiCreditRedo(leadId: String): Result<AiCredit> = api.rpc("ai_credit_redo", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun aiCreditQueueAll(): Result<Int> = api.rpc("ai_credit_queue_all", buildJsonObject {})

    suspend fun aiCreditOverview(): Result<CreditOverview> = api.rpc("ai_credit_overview", buildJsonObject {})

    // ---------------------------------------------------------------- Supervisor (§7.3, 20261205001800_supervisor.sql)

    suspend fun supervisorHome(): Result<SupHome> = api.rpc("supervisor_home", buildJsonObject {})

    suspend fun supervisorSetting(): Result<JsonObject> = api.rpc("supervisor_setting", buildJsonObject {})

    suspend fun supervisorFindings(scope: String, user: String? = null, severity: String? = null): Result<List<SupFinding>> = api.rpc(
        "supervisor_findings_list",
        buildJsonObject {
            put("p_scope", scope)
            put("p_user", user)
            put("p_severity", severity)
            put("p_snoozed", false)
        }
    )

    suspend fun supervisorMark(ids: List<String>, status: String, days: Int = 1): Result<Int> = api.rpc(
        "supervisor_mark",
        buildJsonObject {
            put("p_ids", JsonArray(ids.map { JsonPrimitive(it) }))
            put("p_status", status)
            put("p_days", days)
        }
    )

    suspend fun supervisorCheckNow(): Result<SupCheck> = api.rpc("supervisor_check_now", buildJsonObject {})

    suspend fun supervisorTasks(user: String? = null, limit: Int = 50): Result<List<SupTask>> = api.rpc(
        "supervisor_tasks",
        buildJsonObject {
            put("p_user", user)
            put("p_limit", limit)
        }
    )

    suspend fun supervisorTeam(): Result<List<SupPerson>> = api.rpc("supervisor_team", buildJsonObject {})

    suspend fun supervisorRuleStats(days: Int = 30): Result<List<SupRuleStat>> =
        api.rpc("supervisor_rule_stats", buildJsonObject { put("p_days", days) })

    // ---------------------------------------------------------------- Supervisor AI (§7.3 7.6, 20261205001900_supervisor_ai.sql)

    suspend fun supervisorReports(): Result<SupReports> = api.rpc("supervisor_reports_latest", buildJsonObject {})

    suspend fun supervisorTip(): Result<SupTipState> = api.rpc("supervisor_tip", buildJsonObject {})

    suspend fun supervisorCoach(user: String, make: Boolean): Result<SupCoachState> = api.rpc(
        "supervisor_coach",
        buildJsonObject {
            put("p_user", user)
            put("p_make", make)
        }
    )

    suspend fun supervisorAsk(question: String): Result<String> = api.rpc("supervisor_ask", buildJsonObject { put("p_question", question) })

    suspend fun supervisorAsks(limit: Int = 20): Result<SupAsks> = api.rpc(
        "supervisor_asks_list",
        buildJsonObject {
            put("p_limit", limit)
        }
    )

    suspend fun supervisorTargets(month: String?): Result<SupTargets> = api.rpc(
        "supervisor_targets",
        buildJsonObject {
            put("p_month", month)
        }
    )

    suspend fun supervisorTargetsSet(month: String, items: Map<String, Int>): Result<Unit> = api.rpcUnit(
        "supervisor_targets_set",
        buildJsonObject {
            put("p_month", month)
            put(
                "p_items",
                buildJsonArray {
                    items.forEach { (course, target) ->
                        add(
                            buildJsonObject {
                                put("course_id", course)
                                put("target", target)
                            }
                        )
                    }
                }
            )
        }
    )

    suspend fun supervisorForecast(month: String? = null): Result<SupForecast> =
        api.rpc("supervisor_forecast", buildJsonObject { put("p_month", month) })

    suspend fun supervisorObjections(days: Int = 30): Result<SupObjections> =
        api.rpc("supervisor_objections", buildJsonObject { put("p_days", days) })

    suspend fun supervisorImpact(): Result<SupImpact> = api.rpc("supervisor_impact", buildJsonObject {})

    /** The playbook setting (empty answers are left out by the caller). */
    suspend fun supervisorPlaybookSave(items: List<SupPlaybookItem>, version: Int): Result<Unit> = setSetting(
        "supervisor_playbook",
        buildJsonObject {
            put(
                "items",
                buildJsonArray {
                    items.forEach { i ->
                        add(
                            buildJsonObject {
                                put("kind", i.kind)
                                put("answer", i.answer)
                            }
                        )
                    }
                }
            )
        },
        version
    )

    // ---------------------------------------------------------------- Supervisor chat (§7.3 7.8, 20261205002000_supervisor_chat.sql)

    suspend fun supervisorChatList(): Result<SupChatList> = api.rpc("supervisor_chat_list", buildJsonObject {})

    suspend fun supervisorChatGet(id: String): Result<SupChat> = api.rpc("supervisor_chat_get", buildJsonObject { put("p_chat", id) })

    suspend fun supervisorChatEdit(id: String, title: String? = null, pinned: Boolean? = null, delete: Boolean = false): Result<Unit> =
        api.rpcUnit(
            "supervisor_chat_edit",
            buildJsonObject {
                put("p_chat", id)
                put("p_title", title)
                put("p_pinned", pinned)
                put("p_delete", delete)
            }
        )

    suspend fun supervisorChatSend(chat: String?, text: String): Result<SupChatSent> = api.rpc(
        "supervisor_chat_send",
        buildJsonObject {
            put("p_chat", chat)
            put("p_text", text)
        }
    )

    suspend fun supervisorChatAct(message: String, index: Int, yes: Boolean): Result<JsonObject> = api.rpc(
        "supervisor_chat_act",
        buildJsonObject {
            put("p_message", message)
            put("p_index", index)
            put("p_yes", yes)
        }
    )

    // ---------------------------------------------------------------- Config history and practice promote (§8.2, 20261206000200_config_packs.sql)

    suspend fun configHistory(kind: String? = null, before: String? = null): Result<List<ConfigVersionRow>> = api.rpc(
        "config_history",
        buildJsonObject {
            put("p_kind", kind)
            put("p_limit", 50)
            put("p_before", before)
        }
    )

    suspend fun configVersion(id: String): Result<JsonObject> = api.rpc("config_version_get", buildJsonObject { put("p_id", id) })

    suspend fun configRollback(id: String): Result<JsonObject> = api.rpc("config_rollback", buildJsonObject { put("p_id", id) })

    suspend fun sandboxPreview(): Result<Map<String, PackPartDiff>> = api.rpc("sandbox_promote_preview", buildJsonObject {})

    suspend fun sandboxPromote(parts: List<String>): Result<JsonObject> = api.rpc(
        "sandbox_promote",
        buildJsonObject { put("p_parts", buildJsonArray { parts.forEach { add(JsonPrimitive(it)) } }) }
    )

    // ---------------------------------------------------------------- Plan, flags and support access (§8.2, 20261206000300_plans_flags_support.sql)

    suspend fun planStatus(): Result<PlanStatus> = api.rpc("plan_status", buildJsonObject {})

    suspend fun featureFlags(): Result<Map<String, Boolean>> = api.rpc("my_feature_flags", buildJsonObject {})

    suspend fun supportGrants(): Result<List<SupportGrant>> = api.rpc("support_grants_list", buildJsonObject {})

    suspend fun supportGrantAnswer(id: String, allow: Boolean): Result<SupportGrant> = api.rpc(
        "support_grant_answer",
        buildJsonObject {
            put("p_id", id)
            put("p_allow", allow)
        }
    )

    suspend fun supportGrantEnd(id: String): Result<Unit> = api.rpcUnit("support_grant_end", buildJsonObject { put("p_id", id) })

    // Billing (§8.5, 20261206000600_billing.sql)
    suspend fun billingStatus(): Result<BillingStatus> = api.rpc("billing_status", buildJsonObject {})

    suspend fun billingQuote(plan: String, period: String, coupon: String?): Result<BillingQuote> = api.rpc(
        "billing_quote",
        buildJsonObject {
            put("p_plan", plan)
            put("p_period", period)
            put("p_coupon", coupon?.takeIf { it.isNotBlank() })
        }
    )

    suspend fun billingCheckout(plan: String, period: String, coupon: String?): Result<Invoice> = api.rpc(
        "billing_checkout",
        buildJsonObject {
            put("p_plan", plan)
            put("p_period", period)
            put("p_coupon", coupon?.takeIf { it.isNotBlank() })
        }
    )

    suspend fun billingPlanSchedule(plan: String, period: String): Result<Unit> = api.rpcUnit(
        "billing_plan_schedule",
        buildJsonObject {
            put("p_plan", plan)
            put("p_period", period)
        }
    )

    suspend fun billingPlanScheduleCancel(): Result<Unit> = api.rpcUnit("billing_plan_schedule_cancel", buildJsonObject {})

    suspend fun billingAutoRenew(on: Boolean): Result<Unit> = api.rpcUnit("billing_auto_renew", buildJsonObject { put("p_on", on) })

    suspend fun creditsStatus(): Result<CreditWallets> = api.rpc("credits_status", buildJsonObject {})

    suspend fun creditTopupCheckout(pack: String): Result<Invoice> = api.rpc(
        "credit_topup_checkout",
        buildJsonObject { put("p_pack", pack) }
    )

    // Settings → Integrations (§8.3)
    suspend fun integrations(): Result<Integrations> = api.rpc("integrations_get", buildJsonObject {})

    suspend fun webhookSave(id: String?, name: String, url: String, events: List<String>, active: Boolean): Result<ShownOnce> = api.rpc(
        "webhook_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
            put("p_url", url)
            put("p_events", JsonArray(events.map { JsonPrimitive(it) }))
            put("p_active", active)
        }
    )

    suspend fun webhookRotate(id: String): Result<ShownOnce> = api.rpc("webhook_rotate", buildJsonObject { put("p_id", id) })

    suspend fun webhookDelete(id: String): Result<Unit> = api.rpcUnit("webhook_delete", buildJsonObject { put("p_id", id) })

    suspend fun webhookTest(id: String): Result<Unit> = api.rpcUnit("webhook_test", buildJsonObject { put("p_id", id) })

    suspend fun webhookDeliveries(id: String): Result<List<WebhookDelivery>> = api.rpc(
        "webhook_deliveries_list",
        buildJsonObject {
            put("p_id", id)
            put("p_limit", 50)
        }
    )

    suspend fun webhookRedeliver(deliveryId: String): Result<Unit> = api.rpcUnit(
        "webhook_redeliver",
        buildJsonObject {
            put("p_delivery", deliveryId)
        }
    )

    suspend fun apiKeyCreate(name: String, sourceKey: String?): Result<ShownOnce> = api.rpc(
        "api_key_create",
        buildJsonObject {
            put("p_name", name)
            put("p_source_key", sourceKey)
        }
    )

    suspend fun apiKeyRevoke(id: String): Result<Unit> = api.rpcUnit("api_key_revoke", buildJsonObject { put("p_id", id) })

    /** Where the lead API lives for this app's project. */
    fun leadApiUrl(): String = IntegrationText.apiUrl(api.supabase.supabaseUrl)

    // Facebook Lead Ads (D325)
    suspend fun facebookLeads(): Result<FacebookLeads> = api.rpc("facebook_get", buildJsonObject {})

    /** The address to open in the browser; it works once, for 15 minutes. */
    suspend fun facebookConnectUrl(): Result<String> = api.rpc<String>("facebook_connect_start", buildJsonObject {})
        .map { functionUrl("facebook-leads/connect?state=$it") }

    /** Where a server function of this app's project lives. */
    private fun functionUrl(path: String): String {
        val base = api.supabase.supabaseUrl.trimEnd('/')
        return (if (base.startsWith("http")) base else "https://$base") + "/functions/v1/" + path
    }

    // Files on a lead (D372)
    suspend fun leadFiles(leadId: String): Result<LeadFiles> = api.rpc("lead_files_list", buildJsonObject { put("p_lead", leadId) })

    class FileUpload(val name: String, val mime: String, val extension: String, val bytes: ByteArray)

    /** The file first; [leadFileAdd] then puts it on the lead, and the server moves it to Google Drive by itself. */
    suspend fun leadFileUpload(w: WaitingFile, bytes: ByteArray): Result<Unit> = api.guard {
        storageCall("object/lead-media/${w.path}", "POST", bytes, w.mime)
        Unit
    }

    suspend fun leadFileAdd(w: WaitingFile): Result<LeadFileAdded> = api.rpc(
        "lead_file_add",
        buildJsonObject {
            put("p_id", w.id)
            put("p_lead", w.folder.split('/').getOrElse(1) { w.leadId })
            put("p_name", w.name)
            put("p_mime", w.mime)
            put("p_size", w.sizeBytes)
            put("p_ext", w.extension)
            put("p_paper", w.paperId)
        }
    )

    suspend fun leadFileBytes(id: String): Result<ByteArray> = api.guard { api.functionFile("drive/file?id=$id") }

    suspend fun leadFileDelete(id: String): Result<Unit> = api.rpcUnit("lead_file_delete", buildJsonObject { put("p_id", id) })

    suspend fun leadFilesZip(leadId: String): Result<LeadZip> = api.rpc("lead_files_zip", buildJsonObject { put("p_lead", leadId) })

    // The institution's own Google Drive (D371)
    suspend fun drive(): Result<DriveLink> = api.rpc("drive_get", buildJsonObject {})

    /** The address to open in the browser; it works once, for 15 minutes. */
    suspend fun driveConnectUrl(): Result<String> = api.rpc<String>("drive_connect_start", buildJsonObject {})
        .map { functionUrl("drive/connect?state=$it") }

    /** False when the code is wrong. */
    suspend fun driveCode(code: String): Result<Boolean> = api.rpc("drive_connect_code", buildJsonObject { put("p_code", code) })

    /** [what]: test or remove. */
    suspend fun driveDo(what: String): Result<Unit> = api.rpcUnit("drive_do", buildJsonObject { put("p_do", what) })

    /** The Pages behind the code of the browser; null when the code is wrong. */
    suspend fun facebookCode(code: String): Result<List<FbPageChoice>?> = api.rpc(
        "facebook_connect_code",
        buildJsonObject { put("p_code", code) }
    )

    suspend fun facebookPageConnect(code: String, page: String): Result<Unit> = api.rpcUnit(
        "facebook_page_connect",
        buildJsonObject {
            put("p_code", code)
            put("p_page", page)
        }
    )

    /** [what]: forms, missed or remove. */
    suspend fun facebookPageDo(page: String, what: String): Result<Unit> = api.rpcUnit(
        "facebook_page_do",
        buildJsonObject {
            put("p_page", page)
            put("p_do", what)
        }
    )

    suspend fun facebookFormSave(form: String, p: JsonObject): Result<Unit> = api.rpcUnit(
        "facebook_form_save",
        buildJsonObject {
            put("p_form", form)
            put("p", p)
        }
    )

    // Google Sheets (D326)
    suspend fun sheets(): Result<SheetLinks> = api.rpc("sheets_get", buildJsonObject {})

    /** [direction]: in (its rows become leads) or out (leads are written to it). */
    suspend fun sheetAdd(url: String, direction: String): Result<Unit> = api.rpcUnit(
        "sheet_add",
        buildJsonObject {
            put("p_url", url)
            put("p_direction", direction)
        }
    )

    suspend fun sheetSave(id: String, p: JsonObject): Result<Unit> = api.rpcUnit(
        "sheet_save",
        buildJsonObject {
            put("p_id", id)
            put("p", p)
        }
    )

    /** [what]: open, run or remove. */
    suspend fun sheetDo(id: String, what: String): Result<Unit> = api.rpcUnit(
        "sheet_do",
        buildJsonObject {
            put("p_id", id)
            put("p_do", what)
        }
    )

    // Platform announcements (§8.4.7)
    suspend fun announcements(appVersion: String?): Result<List<Announcement>> =
        api.rpc("my_announcements", buildJsonObject { put("p_app_version", appVersion) })

    suspend fun announcementDismiss(id: String): Result<Unit> = api.rpcUnit("announcement_dismiss", buildJsonObject { put("p_id", id) })

    /** Null when platform support is not in the institution. */
    // --- More tab tools (D227) ---

    /** Every What's new entry this version has, newest first (§9.1). */
    suspend fun whatsNewList(versionCode: Int): Result<List<WhatsNewEntry>> =
        api.rpc("whats_new_list", buildJsonObject { put("p_version_code", versionCode) })

    /** The newest entry not seen yet, shown once after an update. */
    suspend fun whatsNewNext(versionCode: Int): Result<WhatsNewEntry?> =
        api.rpc("whats_new_for", buildJsonObject { put("p_version_code", versionCode) })

    suspend fun markSeen(key: String): Result<Unit> = api.rpcUnit("mark_seen", buildJsonObject { put("p_key", key) })

    suspend fun setListDesign(design: String): Result<Unit> = api.rpcUnit("set_my_list_design", buildJsonObject { put("p_design", design) })

    /** Held form entries, or null when I may not review them. */
    suspend fun formHeldCount(): Result<Int?> = api.rpc("form_entries_held_count")

    suspend fun formEntries(tab: String, before: String? = null): Result<List<FormEntry>> = api.rpc(
        "form_entries",
        buildJsonObject {
            put("p_tab", tab)
            put("p_before", before)
        }
    )

    /** [action]: approve, reject or reject_block. */
    suspend fun formReview(ids: List<String>, action: String): Result<FormReviewResult> = api.rpc(
        "form_entries_review",
        buildJsonObject {
            put("p_ids", buildJsonArray { ids.forEach { add(JsonPrimitive(it)) } })
            put("p_action", action)
        }
    )

    suspend fun optOuts(channel: String?, before: String? = null): Result<List<OptOut>> = api.rpc(
        "optouts_list",
        buildJsonObject {
            put("p_channel", channel)
            put("p_before", before)
            put("p_limit", 50)
        }
    )

    /** Every opted-out row for the CSV file (D298); needs consent.view and data.export. */
    suspend fun optOutsExport(channel: String?): Result<List<OptOutExportRow>> = api.rpc(
        "optouts_export",
        buildJsonObject { put("p_channel", channel) }
    )

    suspend fun supportBanner(): Result<SupportBanner?> = api.rpc("support_banner", buildJsonObject {})

    // ---------------------------------------------------------------- Contact developer (§8.1, 20261206000100_support_chat.sql)

    suspend fun supportChat(): Result<SupportChat> = api.rpc("chat_get", buildJsonObject {})

    suspend fun supportUnread(): Result<Int> = api.rpc("chat_unread", buildJsonObject {})

    suspend fun supportSend(
        text: String,
        files: List<SupportFile> = emptyList(),
        replyTo: String? = null,
        topicKind: String? = null,
        info: Map<String, String> = emptyMap()
    ): Result<String> = api.rpc(
        "chat_send",
        buildJsonObject {
            put("p_body", text)
            put(
                "p_files",
                buildJsonArray {
                    files.forEach { f ->
                        add(
                            buildJsonObject {
                                put("path", f.path)
                                put("type", f.type)
                            }
                        )
                    }
                }
            )
            put("p_reply_to", replyTo)
            put("p_topic_kind", topicKind)
            put("p_info", buildJsonObject { info.forEach { (k, v) -> put(k, v) } })
        }
    )

    suspend fun supportReact(message: String, emoji: String): Result<Unit> = api.rpcUnit(
        "chat_react",
        buildJsonObject {
            put("p_message", message)
            put("p_emoji", emoji)
        }
    )

    suspend fun supportDelete(message: String): Result<Unit> = api.rpcUnit("chat_delete", buildJsonObject { put("p_message", message) })

    suspend fun supportMarkRead(): Result<Unit> = api.rpcUnit("chat_mark_read", buildJsonObject {})

    suspend fun supportTopicStatus(topic: String, status: String): Result<Unit> = api.rpcUnit(
        "chat_topic_status",
        buildJsonObject {
            put("p_topic", topic)
            put("p_status", status)
        }
    )

    /** Puts a picture or voice note in the private `feedback` bucket under my folder; returns its path. */
    suspend fun supportUpload(bytes: ByteArray, extension: String, contentType: String): Result<String> = api.guard {
        val me = api.supabase.auth.currentUserOrNull()?.id ?: error("Sign in first.")
        val path = "$me/${java.util.UUID.randomUUID()}.$extension"
        storageCall("object/feedback/$path", "POST", bytes, contentType)
        path
    }

    /** A file from the `feedback` bucket (pictures in the chat). */
    suspend fun supportDownload(path: String): Result<ByteArray> = api.guard { storageCall("object/authenticated/feedback/$path", "GET") }

    private suspend fun storageCall(rest: String, method: String, body: ByteArray? = null, contentType: String? = null): ByteArray =
        api.storage(rest, method, body, contentType)

    /** A crash saved on an earlier run (§8.1 crash reports). */
    suspend fun reportCrash(
        name: String,
        message: String?,
        stack: String,
        screen: String?,
        version: String,
        location: String
    ): Result<Unit> = api.rpcUnit(
        "report_crash",
        buildJsonObject {
            put("p_name", name)
            put("p_message", message)
            put("p_stack", stack)
            put("p_screen", screen)
            put("p_version", version)
            put("p_location", location)
        }
    )

    // ---------------------------------------------------------------- SMS (§5.2)

    suspend fun smsCanSend(): Result<Boolean> = api.rpc("sms_can_send", buildJsonObject {})

    suspend fun smsAdmin(): Result<SmsAdmin> = api.rpc("sms_admin_get", buildJsonObject {})

    suspend fun smsPlatformUse(on: Boolean): Result<Unit> = api.rpcUnit("sms_platform_use", buildJsonObject { put("p_on", on) })

    suspend fun smsProviderSave(id: String?, p: JsonObject): Result<String> = api.rpc(
        "sms_provider_save",
        buildJsonObject {
            put("p_id", id)
            put("p", p)
        }
    )

    suspend fun smsProviderRemoveKey(id: String): Result<Unit> = api.rpcUnit("sms_provider_remove_key", buildJsonObject { put("p_id", id) })

    suspend fun smsProviderDelete(id: String): Result<Unit> = api.rpcUnit("sms_provider_delete", buildJsonObject { put("p_id", id) })

    suspend fun smsSenderSave(id: String?, p: JsonObject): Result<String> = api.rpc(
        "sms_sender_save",
        buildJsonObject {
            put("p_id", id)
            put("p", p)
        }
    )

    suspend fun smsSenderDelete(id: String): Result<Unit> = api.rpcUnit("sms_sender_delete", buildJsonObject { put("p_id", id) })

    suspend fun smsSenders(): Result<List<SmsSender>> = api.rpc("sms_senders_list", buildJsonObject {})

    suspend fun smsSendTest(phone: String, message: String, sender: String): Result<SmsTestSent> = api.rpc(
        "sms_send_test",
        buildJsonObject {
            put("p_phone", phone)
            put("p_message", message)
            put("p_sender", sender)
        }
    )

    suspend fun smsTestResult(messageId: Long): Result<SmsTestResult> = api.rpc(
        "sms_test_result",
        buildJsonObject { put("p_message", messageId) }
    )

    suspend fun smsBalanceAsk(force: Boolean): Result<SmsBalance> = api.rpc("sms_balance_ask", buildJsonObject { put("p_force", force) })

    suspend fun smsBalance(): Result<SmsBalance> = api.rpc("sms_balance_get", buildJsonObject {})

    suspend fun smsCheckNow(): Result<Unit> = api.rpcUnit("sms_check_now", buildJsonObject {})

    /** Can the AI write SMS drafts for me here (D313)? */
    suspend fun smsAiCan(): Result<Boolean> = api.rpc("sms_ai_can")

    suspend fun smsAiAsk(p: JsonObject): Result<String> = api.rpc("sms_ai_ask", buildJsonObject { put("p", p) })

    /** [question]: any, more_admissions or admitted. [skip] leaves out who got an SMS in the last 3 days. */
    suspend fun smsAiPlanAsk(question: String, language: String, skip: Boolean): Result<String> = api.rpc(
        "sms_ai_plan_ask",
        buildJsonObject {
            put(
                "p",
                buildJsonObject {
                    put("question", question)
                    put("language", language)
                    put("skip", skip)
                }
            )
        }
    )

    suspend fun smsAiGroupIds(key: String, skip: Boolean): Result<List<String>> = api.rpc(
        "sms_ai_group_ids",
        buildJsonObject {
            put("p_key", key)
            put("p_skip", skip)
        }
    )

    suspend fun smsAiResult(id: String): Result<SmsAiResult> = api.rpc("sms_ai_result", buildJsonObject { put("p_id", id) })

    suspend fun smsPreview(p: JsonObject): Result<SmsPreview> = api.rpc("lead_sms_preview", buildJsonObject { put("p", p) })

    suspend fun smsBadNumbers(p: JsonObject): Result<List<SmsBadNumber>> = api.rpc("lead_sms_bad_numbers", buildJsonObject { put("p", p) })

    suspend fun smsSend(p: JsonObject): Result<SmsSendResult> = api.rpc("lead_sms_send", buildJsonObject { put("p", p) })

    suspend fun smsBatches(): Result<List<SmsBatch>> = api.rpc("sms_batches_list", buildJsonObject { put("p_limit", 100) })

    suspend fun smsBatch(id: String, status: String?): Result<SmsBatch> = api.rpc(
        "sms_batch_detail",
        buildJsonObject {
            put("p_batch", id)
            put("p_status", status)
        }
    )

    suspend fun smsBatchCancel(id: String): Result<Int> = api.rpc("sms_batch_cancel", buildJsonObject { put("p_batch", id) })

    suspend fun smsBatchRetry(id: String): Result<Int> = api.rpc("sms_batch_retry", buildJsonObject { put("p_batch", id) })

    suspend fun smsBatchLeadIds(id: String, got: Boolean): Result<List<String>> = api.rpc(
        "sms_batch_lead_ids",
        buildJsonObject {
            put("p_batch", id)
            put("p_got", got)
        }
    )

    suspend fun leadSms(leadId: String): Result<List<LeadSms>> = api.rpc("lead_sms_list", buildJsonObject { put("p_lead", leadId) })

    // ---------------------------------------------------------------- call sync health (§5.3 5.8–5.9)

    suspend fun syncHealth(): Result<SyncHealth> = api.rpc("call_sync_health", buildJsonObject {})

    suspend fun sendSyncNudge(userIds: List<String>, message: String?): Result<NudgeResult> = api.rpc(
        "send_sync_nudge",
        buildJsonObject {
            put("p_user_ids", strings(userIds))
            put("p_message", message)
        }
    )

    suspend fun forgetSyncDevice(userId: String, deviceId: String): Result<Unit> = api.rpcUnit(
        "forget_sync_device",
        buildJsonObject {
            put("p_user", userId)
            put("p_device_id", deviceId)
        }
    )

    suspend fun myOpenNudge(): Result<OpenNudge> = api.rpc("my_open_nudge", buildJsonObject {})

    suspend fun nudgeSeen(id: String): Result<Unit> = api.rpcUnit("nudge_seen", buildJsonObject { put("p_id", id) })

    suspend fun setCallSyncRequired(userId: String, required: Boolean): Result<Unit> = api.rpcUnit(
        "set_call_sync_required",
        buildJsonObject {
            put("p_user", userId)
            put("p_required", required)
        }
    )

    // Teams (§4.8.1)

    suspend fun teams(archived: Boolean = false): Result<TeamList> = api.rpc("teams_list", buildJsonObject { put("p_archived", archived) })

    suspend fun teamSave(id: String?, p: JsonObject): Result<String> = api.rpc(
        "team_save",
        buildJsonObject {
            put("p_id", id)
            put("p", p)
        }
    )

    suspend fun teamArchive(id: String): Result<Unit> = api.rpcUnit("team_archive", buildJsonObject { put("p_id", id) })

    // Email (§5.6)

    suspend fun emailCanSend(): Result<Boolean> = api.rpc("email_can_send", buildJsonObject {})

    suspend fun onlinePay(): Result<OnlinePay> = api.rpc("fee_gateway_get", buildJsonObject {})

    /** The keys go up once and are never read back; an empty one keeps what is stored. */
    suspend fun saveOnlinePay(row: JsonObject): Result<Unit> = api.rpcUnit("fee_gateway_save", buildJsonObject { put("p", row) })

    suspend fun feeRefundInfo(leadId: String): Result<FeeRefundInfo> = api.rpc(
        "fee_refund_info",
        buildJsonObject { put("p_lead_id", leadId) }
    )

    /** Somebody looked in the gateway's panel: did the money go? */
    suspend fun feeRefundResolve(id: String, went: Boolean): Result<Unit> = api.rpcUnit(
        "fee_refund_resolve",
        buildJsonObject {
            put("p_id", id)
            put("p_went", went)
        }
    )

    suspend fun feeAttemptRefund(id: String, reason: String): Result<PaymentDone> = api.rpc(
        "fee_attempt_refund",
        buildJsonObject {
            put("p_attempt", id)
            put("p_reason", reason)
        }
    )

    suspend fun emailAdmin(): Result<EmailAdmin> = api.rpc("email_admin_get", buildJsonObject {})

    suspend fun emailProviderSave(id: String?, p: JsonObject): Result<String> = api.rpc(
        "email_provider_save",
        buildJsonObject {
            put("p_id", id)
            put("p", p)
        }
    )

    suspend fun emailProviderDelete(id: String): Result<Unit> = api.rpcUnit("email_provider_delete", buildJsonObject { put("p_id", id) })

    suspend fun emailHookKeySave(id: String, key: String): Result<Unit> = api.rpcUnit(
        "email_hook_key_save",
        buildJsonObject {
            put("p_id", id)
            put("p_key", key)
        }
    )

    /** Where an email service reports deliveries and bounces to; the account's own token goes at the end (D315). */
    fun emailHookBase(): String = smsInboundBase().replace("/sms-inbound/", "/email-events/")

    /** Reads the public DNS records of the account's domain (D367); `EmailDomain.error` says why it could not. */
    suspend fun emailDomain(id: String): Result<EmailDomain> = api.guard {
        val raw = api.function("email-domain", buildJsonObject { put("id", id) }, asPerson = true)
        api.json.decodeFromString<EmailDomain>(raw.ifBlank { "{\"error\": \"server\"}" })
    }

    suspend fun emailUnsuppress(email: String): Result<Unit> = api.rpcUnit("email_unsuppress", buildJsonObject { put("p_email", email) })

    suspend fun emailBulkCan(): Result<Boolean> = api.rpc("email_bulk_can")

    suspend fun emailPreview(p: JsonObject): Result<EmailPreview> = api.rpc("lead_email_preview", buildJsonObject { put("p", p) })

    suspend fun emailBulkSend(p: JsonObject): Result<EmailBulkSent> = api.rpc("lead_email_bulk_send", buildJsonObject { put("p", p) })

    suspend fun emailBatches(): Result<List<EmailBatch>> = api.rpc("email_batches_list", buildJsonObject { put("p_limit", 100) })

    suspend fun emailBatch(id: String, status: String?): Result<EmailBatch> = api.rpc(
        "email_batch_detail",
        buildJsonObject {
            put("p_batch", id)
            put("p_status", status)
        }
    )

    suspend fun emailBatchCancel(id: String): Result<Int> = api.rpc("email_batch_cancel", buildJsonObject { put("p_batch", id) })

    /** Puts a file in the private bucket `email-files` and records it; returns its id (D314). */
    suspend fun emailFileAdd(institutionId: String, name: String, mime: String, bytes: ByteArray): Result<String> {
        val path = "$institutionId/${java.util.UUID.randomUUID()}"
        api.guard { storageCall("object/email-files/$path", "POST", bytes, mime) }.onFailure { return Result.failure(it) }
        return api.rpc(
            "email_file_add",
            buildJsonObject {
                put("p_name", name)
                put("p_mime", mime)
                put("p_size", bytes.size)
                put("p_path", path)
            }
        )
    }

    suspend fun emailSendTest(): Result<Long> = api.rpc("email_send_test", buildJsonObject {})

    suspend fun emailSend(p: JsonObject): Result<EmailState> = api.rpc("email_send", buildJsonObject { put("p", p) })

    suspend fun emailStatus(id: Long): Result<EmailState> = api.rpc("email_status", buildJsonObject { put("p_id", id) })

    suspend fun leadEmails(leadId: String): Result<LeadEmails> = api.rpc("lead_emails", buildJsonObject { put("p_lead", leadId) })

    suspend fun templateSetSubject(id: String, subject: String?): Result<Unit> = api.rpcUnit(
        "template_set_subject",
        buildJsonObject {
            put("p_id", id)
            put("p_subject", subject)
        }
    )

    // ---------------------------------------------------------------- comparative report (§4.8)

    suspend fun canCompare(): Result<Boolean> = api.rpc("can_compare", buildJsonObject {})

    suspend fun compareReport(config: JsonObject): Result<CompareResult> = api.rpc(
        "compare_report",
        buildJsonObject { put("p", config) }
    )

    suspend fun compareTrend(config: JsonObject, metric: String): Result<CompareTrend> = api.rpc(
        "compare_trend",
        buildJsonObject {
            put("p", config)
            put("p_metric", metric)
        }
    )

    suspend fun compareDrilldown(
        userId: String,
        metric: String,
        from: String,
        to: String,
        offset: Int = 0,
        filters: JsonObject? = null
    ): Result<Drill> = api.rpc(
        "compare_drilldown",
        buildJsonObject {
            put("p_user", userId)
            put("p_metric", metric)
            put("p_from", from)
            put("p_to", to)
            put("p_offset", offset)
            put("p_filters", filters ?: JsonObject(emptyMap()))
        }
    )

    /** The branches to filter a report by: a member of some branches gets those only (D389). */
    suspend fun branches(): Result<List<LookupItem>> = structure().map { s ->
        s.branches.filter {
            s.worksIn(it.id)
        }.map { LookupItem(id = it.id, name = it.name, isActive = it.active) }.sortedBy { it.name.lowercase() }
    }

    suspend fun savedReports(): Result<List<SavedReport>> = api.rpc("saved_reports_list", buildJsonObject {})

    suspend fun saveReport(id: String?, name: String, config: JsonObject, shared: Boolean): Result<String> = api.rpc(
        "saved_report_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
            put("p_config", config)
            put("p_shared", shared)
        }
    )

    suspend fun deleteSavedReport(id: String): Result<Unit> = api.rpcUnit("saved_report_delete", buildJsonObject { put("p_id", id) })

    // ---------------------------------------------------------------- report builder (§4.7)

    /** Own fields the builder can group by (D262). */
    suspend fun builderFields(): Result<List<com.sparcleads.atracker.core.model.BuilderField>> =
        api.rpc("builder_fields", buildJsonObject { })

    suspend fun builderReport(request: JsonObject): Result<BuilderResult> = api.rpc(
        "builder_report",
        buildJsonObject { put("p", request) }
    )

    suspend fun builderSave(id: String?, name: String, config: JsonObject, shared: Boolean): Result<String> = api.rpc(
        "builder_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
            put("p_config", config)
            put("p_shared", shared)
        }
    )

    /** The signed-in person's id, or null when nobody is signed in. */
    fun currentUserId(): String? = runCatching { api.supabase.auth.currentUserOrNull()?.id }.getOrNull()

    suspend fun reportSchedules(reportId: String?): Result<List<ReportSchedule>> = api.rpc(
        "report_schedules_list",
        buildJsonObject { put("p_report_id", reportId) }
    )

    suspend fun reportScheduleSave(
        id: String?,
        reportId: String,
        frequency: String,
        weekday: Int?,
        monthDay: Int?,
        hour: Int,
        recipients: List<String>,
        byEmail: Boolean,
        files: List<String>,
        active: Boolean = true
    ): Result<String> = api.rpc(
        "report_schedule_save",
        buildJsonObject {
            put("p_id", id)
            put(
                "p",
                buildJsonObject {
                    put("report_id", reportId)
                    put("frequency", frequency)
                    put("weekday", weekday)
                    put("month_day", monthDay)
                    put("by_email", byEmail)
                    put("files", JsonArray(files.map { JsonPrimitive(it) }))
                    put("hour", hour)
                    put("recipients", JsonArray(recipients.map { JsonPrimitive(it) }))
                    put("active", active)
                }
            )
        }
    )

    suspend fun reportScheduleDelete(id: String): Result<Unit> = api.rpcUnit("report_schedule_delete", buildJsonObject { put("p_id", id) })

    // ---------------------------------------------------------------- team activity (§4.1)

    /** Reports one app session; returns the idle minutes the institution set (or null when not counted). */
    suspend fun reportAppTime(r: AppTimeReport, deviceLabel: String, appVersion: String): Result<Int?> = api.rpc<JsonObject>(
        "report_app_time",
        buildJsonObject {
            put(
                "p",
                buildJsonObject {
                    put("id", r.id)
                    put("started_at", java.time.Instant.ofEpochMilli(r.startedAt).toString())
                    put("last_seen_at", java.time.Instant.ofEpochMilli(r.lastSeenAt).toString())
                    put("active_sec", r.activeSec)
                    put("ended", r.ended)
                    put("device_label", deviceLabel)
                    put("app_version", appVersion)
                }
            )
        }
    ).map { o -> (o["idle_minutes"] as? JsonPrimitive)?.content?.toIntOrNull() }

    suspend fun teamActivity(from: String, to: String): Result<TeamActivity> = api.rpc(
        "team_activity",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun teamLost(from: String, to: String): Result<TeamLost> = api.rpc(
        "team_lost",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_limit", 300)
        }
    )

    suspend fun personActivity(userId: String, from: String, to: String): Result<PersonActivity> = api.rpc(
        "user_activity_detail",
        buildJsonObject {
            put("p_user", userId)
            put("p_from", from)
            put("p_to", to)
        }
    )

    // ---------------------------------------------------------------- approvals (§3.14)

    suspend fun approvalsInbox(filter: String): Result<ApprovalsPage> =
        api.rpc("approvals_inbox", buildJsonObject { put("p_filter", filter) })

    suspend fun approvalsToAnswer(): Result<Int> = api.rpc("approvals_to_answer")

    suspend fun approvalDecide(id: String, approve: Boolean, comment: String?): Result<ApprovalAnswer> = api.rpc(
        "approval_decide",
        buildJsonObject {
            put("p_id", id)
            put("p_approve", approve)
            put("p_comment", comment)
        }
    )

    suspend fun approvalCancel(id: String): Result<Unit> = api.rpcUnit("approval_cancel", buildJsonObject { put("p_id", id) })

    suspend fun leadApprovals(leadId: String): Result<List<ApprovalRequest>> =
        api.rpc("lead_approvals", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun approvalFlows(): Result<ApprovalFlows> = api.rpc("approval_flows_list")

    suspend fun saveApprovalFlow(kind: String, row: JsonObject): Result<Unit> = api.rpcUnit(
        "approval_flow_save",
        buildJsonObject {
            put("p_kind", kind)
            put("p", row)
        }
    )

    suspend fun applyCourseFeeList(leadId: String, reason: String?): Result<Unit> = api.rpcUnit(
        "fee_apply_course_list",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_reason", reason)
        }
    )

    suspend fun recordPayment(leadId: String, row: JsonObject): Result<PaymentDone> = api.rpc(
        "record_payment",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p", row)
        }
    )

    suspend fun voidPayment(id: String, reason: String): Result<Unit> = api.rpcUnit(
        "void_payment",
        buildJsonObject {
            put("p_id", id)
            put("p_reason", reason)
        }
    )

    suspend fun setCollegeReceipt(id: String, no: String?): Result<Unit> = api.rpcUnit(
        "set_college_receipt",
        buildJsonObject {
            put("p_id", id)
            put("p_no", no)
        }
    )

    suspend fun recordRefund(leadId: String, row: JsonObject): Result<PaymentDone> = api.rpc(
        "record_refund",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p", row)
        }
    )

    suspend fun paymentReceipt(id: String): Result<Receipt> = api.rpc("payment_receipt", buildJsonObject { put("p_id", id) })

    suspend fun courseFees(): Result<List<CourseFee>> = api.guard {
        api.supabase.postgrest.from("course_fees").select { order("sort_order", Order.ASCENDING) }.decodeList<CourseFee>()
    }

    /** Adds ([id] null) or changes a course fee line (`lookup_save('course_fees')`). */
    suspend fun saveCourseFee(id: String?, row: JsonObject): Result<String> = api.rpc(
        "lookup_save",
        buildJsonObject {
            put("p_table", "course_fees")
            put("p_id", id)
            put("p_row", row)
        }
    )

    suspend fun deleteCourseFee(id: String): Result<Unit> = api.rpcUnit(
        "lookup_delete",
        buildJsonObject {
            put("p_table", "course_fees")
            put("p_id", id)
        }
    )

    // --- confirmation steps (20261204000400_workflow.sql, §3.6, §3.8) ---

    suspend fun workflowCard(leadId: String): Result<WorkflowCard> = api.rpc("workflow_card", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun workflowDo(leadId: String, step: String, note: String?, ids: Map<String, String>): Result<Unit> = api.rpcUnit(
        "workflow_do",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_step", step)
            put("p_note", note)
            put("p_ids", JsonObject(ids.mapValues { JsonPrimitive(it.value) }))
        }
    )

    suspend fun workflowUndo(leadId: String, step: String, reason: String): Result<Unit> = api.rpcUnit(
        "workflow_undo",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_step", step)
            put("p_reason", reason)
        }
    )

    suspend fun setExternalId(leadId: String, key: String, value: String?): Result<Unit> = api.rpcUnit(
        "set_external_id",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_key", key)
            put("p_value", value)
        }
    )

    /** [dry] only counts; otherwise marks the step on every ready lead. */
    suspend fun workflowBulk(ids: List<String>, step: String, dry: Boolean): Result<WfBulk> = api.rpc(
        "workflow_bulk",
        buildJsonObject {
            put("p_ids", JsonArray(ids.map { JsonPrimitive(it) }))
            put("p_step", step)
            put("p_dry", dry)
        }
    )

    suspend fun workflowPresets(): Result<List<WfPreset>> = api.rpc("workflow_presets")

    suspend fun workflowUsePreset(key: String): Result<Unit> = api.rpcUnit("workflow_use_preset", buildJsonObject { put("p_key", key) })

    suspend fun courseAdmissionFees(): Result<List<CourseAdmissionFee>> = api.guard {
        api.supabase.postgrest.from("courses").select(Columns.list("id", "name", "name_bn", "admission_fee", "is_active")) {
            order("sort_order", Order.ASCENDING)
        }.decodeList<CourseAdmissionFee>()
    }

    suspend fun setCourseAdmissionFee(courseId: String, amount: Double?): Result<Unit> = api.rpcUnit(
        "set_course_admission_fee",
        buildJsonObject {
            put("p_course_id", courseId)
            put("p_amount", amount)
        }
    )

    // --- Settings lists (lookup_save / lookup_delete, 20261202000900_leads_core.sql) ---

    suspend fun listItems(list: SettingsList): Result<List<ListItem>> = api.guard {
        api.supabase.postgrest.from(list.table).select { order("sort_order", Order.ASCENDING) }.decodeList<ListItem>()
    }

    /** Leads per stage and course, for the pipeline screen (D305). */
    suspend fun pipelineCounts(): Result<List<StageLeads>> = api.rpc("pipeline_counts")

    /** Switches a stage off, or takes [courseId] off it; its leads go to [toStageId]. */
    suspend fun retireStage(stageId: String, toStageId: String?, courseId: String?): Result<Unit> = api.rpcUnit(
        "stage_retire",
        buildJsonObject {
            put("p_stage_id", stageId)
            put("p_to_stage_id", toStageId)
            put("p_course_id", courseId)
        }
    )

    suspend fun useStage(stageId: String, courseId: String): Result<Unit> = api.rpcUnit(
        "stage_use",
        buildJsonObject {
            put("p_stage_id", stageId)
            put("p_course_id", courseId)
        }
    )

    /** Leads, open leads and admissions per campaign (D240). */
    suspend fun campaignStats(): Result<List<CampaignStat>> = api.rpc<List<CampaignStat>>("campaign_stats")

    /** Adds ([id] null) or changes a row; only the given fields are written. Returns the row id. */
    suspend fun saveItem(list: SettingsList, id: String?, row: JsonObject): Result<String> = api.rpc(
        "lookup_save",
        buildJsonObject {
            put("p_table", list.table)
            put("p_id", id)
            put("p_row", row)
        }
    )

    /** Removes a row, or switches it off when something still uses it. */
    suspend fun deleteItem(list: SettingsList, id: String): Result<Unit> = api.rpcUnit(
        "lookup_delete",
        buildJsonObject {
            put("p_table", list.table)
            put("p_id", id)
        }
    )

    // --- Hand over with tasks (20261202001700_handover.sql, §2.16) ---

    suspend fun handoverPeople(): Result<List<HandoverPerson>> = api.rpc("handover_people")

    /** The quick task chips (`handover_tasks` setting). */
    suspend fun handoverTemplates(): Result<List<String>> = api.rpc<JsonObject>("get_settings").map { all ->
        ((all["handover_tasks"] as? JsonObject)?.get("value") as? JsonObject)?.get("templates")
            ?.let { it as? JsonArray }
            ?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
            .orEmpty()
    }

    suspend fun handOver(
        leadIds: List<String>,
        to: String,
        note: String?,
        tasks: List<TaskDraft>,
        urgent: Boolean
    ): Result<HandoverResult> = api.rpc(
        "hand_over_leads",
        buildJsonObject {
            put("p_lead_ids", strings(leadIds))
            put("p_to", to)
            put("p_note", note)
            put(
                "p_tasks",
                buildJsonArray {
                    tasks.forEach { t ->
                        add(
                            buildJsonObject {
                                put("title", t.title)
                                put("due_at", t.dueAt)
                            }
                        )
                    }
                }
            )
            put("p_urgent", urgent)
        }
    )

    /** [role]: to_me, by_me or any; [status]: open, done or all. */
    suspend fun handovers(role: String, status: String, leadId: String? = null): Result<List<Handover>> = api.rpc(
        "my_handovers",
        buildJsonObject {
            put("p_role", role)
            put("p_status", status)
            put("p_lead", leadId)
        }
    )

    suspend fun handover(id: String): Result<Handover> = api.rpc("handover_detail", buildJsonObject { put("p_id", id) })

    suspend fun handoverSeen(id: String): Result<Unit> = api.rpcUnit("handover_seen", buildJsonObject { put("p_id", id) })

    suspend fun handoverAck(id: String): Result<Unit> = api.rpcUnit("handover_ack", buildJsonObject { put("p_id", id) })

    suspend fun handoverToggle(taskId: String, done: Boolean): Result<TaskToggle> = api.rpc(
        "handover_task_toggle",
        buildJsonObject {
            put("p_task_id", taskId)
            put("p_done", done)
        }
    )

    suspend fun handoverCancel(id: String): Result<Unit> = api.rpcUnit("handover_cancel", buildJsonObject { put("p_id", id) })

    // --- Campus visits (20261202001800_visits.sql, §2.43) ---

    suspend fun visits(leadId: String): Result<LeadVisits> = api.rpc("lead_visits_of", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun planVisit(leadId: String, at: String, note: String?): Result<Unit> = api.rpcUnit(
        "plan_visit",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_at", at)
            put("p_note", note)
        }
    )

    /** [result]: visited or missed. */
    suspend fun finishVisit(leadId: String, result: String, note: String?): Result<VisitResult> = api.rpc(
        "finish_visit",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_result", result)
            put("p_note", note)
        }
    )

    suspend fun cancelVisit(leadId: String): Result<Unit> = api.rpcUnit("cancel_visit", buildJsonObject { put("p_lead_id", leadId) })

    suspend fun todayVisits(): Result<List<TodayVisit>> = api.rpc("today_visits")

    // --- Import and export (20261202002000_import_export.sql, §2.13) ---

    /** One chunk (≤ 200 rows); [batchId] null starts the batch with [fileName] and [options]. */
    suspend fun importChunk(
        batchId: String?,
        fileName: String,
        options: JsonObject,
        rows: List<Map<String, String>>,
        firstRow: Int
    ): Result<ImportChunk> = api.rpc(
        "import_leads",
        buildJsonObject {
            put("p_batch_id", batchId)
            put("p_file_name", fileName)
            put("p_options", options)
            put("p_rows", buildJsonArray { rows.forEach { r -> add(JsonObject(r.mapValues { JsonPrimitive(it.value) })) } })
            put("p_first_row", firstRow)
        }
    )

    /** Up to 200 picked numbers at a time; the next parts name the batch of the first (D337). */
    suspend fun saveNumbers(batchId: String?, rows: JsonArray, options: JsonObject): Result<SavedNumbers> = api.rpc(
        "save_numbers_as_leads",
        buildJsonObject {
            put("p_batch_id", batchId)
            put("p_rows", rows)
            put("p_options", options)
        }
    )

    suspend fun importHistory(): Result<List<ImportBatch>> = api.rpc("import_history")

    suspend fun undoImport(batchId: String): Result<UndoResult> = api.rpc("undo_import", buildJsonObject { put("p_batch_id", batchId) })

    suspend fun exportCount(filters: JsonObject): Result<Int> = api.rpc("export_count", buildJsonObject { put("p_filters", filters) })

    /** The own-field columns the export adds (D260): English header for the file, Bangla for the screen. */
    suspend fun exportOwnColumns(): Result<List<Pair<String, String>>> = api.rpc<JsonArray>("export_own_columns", buildJsonObject { })
        .map { a ->
            a.map { e ->
                val o = e as JsonObject
                fun text(k: String) = (o[k] as? JsonPrimitive)?.contentOrNull.orEmpty()
                text("header") to text("header_bn")
            }
        }

    /** One page of text cells (≤ 1,000 rows), newest first; [own] adds the own-field cells (D260). */
    suspend fun exportPage(filters: JsonObject, offset: Int, own: Boolean = false): Result<List<List<String?>>> = api.rpc<JsonArray>(
        "export_leads",
        buildJsonObject {
            put("p_filters", filters)
            put("p_offset", offset)
            put("p_limit", 1000)
            if (own) put("p_own", true)
        }
    ).map { rows ->
        rows.map { r -> (r as JsonArray).map { c -> (c as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content } }
    }

    suspend fun logExport(count: Int, filters: JsonObject, columns: List<String>, device: String): Result<Unit> = api.rpcUnit(
        "log_export",
        buildJsonObject {
            put("p_row_count", count)
            put("p_filters", filters)
            put("p_columns", strings(columns))
            put("p_device", device)
        }
    )

    // --- Lead Bank (20261202002100_lead_bank.sql, §2.14) ---

    suspend fun bankSummary(tab: String): Result<BankSummary> = api.rpc("bank_summary", buildJsonObject { put("p_tab", tab) })

    private fun bankFilters(tab: String, listId: String?, noList: Boolean, q: String?, resting: Boolean, dnc: Boolean) = buildJsonObject {
        put("p_tab", tab)
        put("p_list_id", listId)
        put("p_no_list", noList)
        put("p_q", q)
        put("p_resting", resting)
        put("p_dnc", dnc)
    }

    suspend fun bankList(
        tab: String,
        listId: String?,
        noList: Boolean,
        q: String?,
        resting: Boolean,
        dnc: Boolean,
        offset: Int
    ): Result<List<BankRow>> =
        api.rpc("bank_list", JsonObject(bankFilters(tab, listId, noList, q, resting, dnc) + ("p_offset" to JsonPrimitive(offset))))

    suspend fun bankIds(tab: String, listId: String?, noList: Boolean, q: String?, resting: Boolean, dnc: Boolean): Result<List<String>> =
        api.rpc("bank_ids", bankFilters(tab, listId, noList, q, resting, dnc))

    suspend fun bankListSave(id: String?, name: String): Result<String> = api.rpc(
        "bank_list_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
        }
    )

    suspend fun bankListDelete(id: String): Result<Unit> = api.rpcUnit("bank_list_delete", buildJsonObject { put("p_id", id) })

    suspend fun bankImport(listId: String?, rows: List<Map<String, String>>): Result<BankImportResult> = api.rpc(
        "bank_import",
        buildJsonObject {
            put("p_list_id", listId)
            put("p_rows", buildJsonArray { rows.forEach { r -> add(JsonObject(r.mapValues { JsonPrimitive(it.value) })) } })
        }
    )

    suspend fun bankPull(ids: List<String>, courseId: String?, people: List<String>, stageId: String?): Result<BankPullResult> = api.rpc(
        "bank_pull",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_course_id", courseId)
            put("p_assignees", strings(people))
            put("p_stage_id", stageId)
        }
    )

    suspend fun bankReturn(leadIds: List<String>, reason: String, restDays: Int): Result<BankReturnResult> = api.rpc(
        "bank_return",
        buildJsonObject {
            put("p_lead_ids", strings(leadIds))
            put("p_reason", reason)
            put("p_rest_days", restDays)
        }
    )

    /** [action]: "list" (with [listId], null = no list), "dnc_on" or "dnc_off". */
    suspend fun bankSet(ids: List<String>, action: String, listId: String? = null): Result<Int> = api.rpc(
        "bank_set",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_action", action)
            put("p_list_id", listId)
        }
    )

    suspend fun bankDelete(ids: List<String>): Result<Int> = api.rpc("bank_delete", buildJsonObject { put("p_ids", strings(ids)) })

    suspend fun bankHistory(id: String): Result<BankHistory> = api.rpc("bank_history", buildJsonObject { put("p_id", id) })

    // --- Settings (get_settings / set_setting, §1.17) ---

    /** Every setting of the institution: key → (value, version). */

    /** Settings → Roles (D249): every role with counts, what I may change, and the permission list. */
    suspend fun rolesOverview(): Result<RolesOverview> = api.rpc("roles_overview")

    suspend fun saveRole(d: RoleDraft): Result<RoleOutcome> = api.rpc<JsonObject>(
        "save_role",
        buildJsonObject {
            put("p_key", d.key)
            put("p_name_en", d.nameEn.trim())
            put("p_name_bn", d.nameBn.trim())
            put("p_description", d.description.trim())
            put("p_acts_as", d.actsAs)
            put("p_permissions", JsonArray(d.permissions.sorted().map { JsonPrimitive(it) }))
        }
    ).map { RoleOutcome.from(it) }

    suspend fun deleteRole(key: String): Result<RoleOutcome> =
        api.rpc<JsonObject>("delete_role", buildJsonObject { put("p_key", key) }).map { RoleOutcome.from(it) }

    /** Settings → Web access (D250): is the website add-on on, and may I use it. */
    suspend fun webAccessInfo(): Result<WebAccessInfo> = api.rpc("web_access_info")

    /** Every notification kind, in order (a platform list, D248). */
    suspend fun notificationKinds(): Result<List<NotificationKind>> = api.guard {
        api.supabase.postgrest.from("notification_kinds").select { order("sort", Order.ASCENDING) }.decodeList<NotificationKind>()
    }

    suspend fun settings(): Result<Map<String, Pair<JsonObject, Int>>> = api.rpc<JsonObject>("get_settings").map { all ->
        all.mapNotNull { (k, v) ->
            val o = v as? JsonObject ?: return@mapNotNull null
            val value = o["value"] as? JsonObject ?: return@mapNotNull null
            k to (value to ((o["version"] as? JsonPrimitive)?.content?.toIntOrNull() ?: 0))
        }.toMap()
    }

    /** Saves one setting; fails with the server's words when someone else changed it first. */
    suspend fun setSetting(key: String, value: JsonObject, version: Int): Result<Unit> = api.rpcUnit(
        "set_setting",
        buildJsonObject {
            put("p_key", key)
            put("p_value", value)
            put("p_expected_version", version)
        }
    )

    // --- Settings → Messaging rules (D233) ---

    /** Settings → Lead filters (D235): the whole list, its version, and the filters shared with everyone. */

    /** Open leads by next-call day, for the filter chips (D274). */
    suspend fun nextCallCounts(): Result<com.sparcleads.atracker.core.model.NextCallCounts> = api.rpc("leads_next_call_counts")

    suspend fun leadFilterSettings(): Result<LeadFilterSettings> = api.rpc("lead_filter_settings")

    suspend fun leadFiltersSave(value: JsonObject, version: Int): Result<LeadFilterSettings> = api.rpc(
        "lead_filters_save",
        buildJsonObject {
            put("p", value)
            put("p_version", version)
        }
    )

    /** Settings → Applicant feedback (D241): the setting, SMS and link readiness, and the last 30 days. */
    suspend fun applicantFeedbackSettings(): Result<ApplicantFeedbackInfo> = api.rpc("applicant_feedback_settings")

    suspend fun applicantFeedbackSave(value: JsonObject, version: Int): Result<ApplicantFeedbackInfo> = api.rpc(
        "applicant_feedback_save",
        buildJsonObject {
            put("p", value)
            put("p_version", version)
        }
    )

    suspend fun savedFilterDelete(id: String): Result<Unit> = api.rpcUnit("saved_filter_delete", buildJsonObject { put("p_id", id) })

    /** Every active member's list design (§4.2); returns how many people it reached. */
    suspend fun setListDesignAll(design: String): Result<Int> =
        api.rpc<JsonPrimitive>("set_list_design_all", buildJsonObject { put("p_design", design) }).map { it.content.toIntOrNull() ?: 0 }

    suspend fun messagingRules(): Result<MessagingRulesInfo> = api.rpc("messaging_rules")

    /** Checks and saves the policy; fails with the server's words (a bad window, a word in two lists, a newer save). */
    suspend fun messagingRulesSave(policy: JsonObject, version: Int): Result<MessagingRulesInfo> = api.rpc(
        "messaging_rules_save",
        buildJsonObject {
            put("p", policy)
            put("p_version", version)
        }
    )

    /** Where SMS companies forward replies; the institution's token goes at the end. */
    fun smsInboundBase(): String = IntegrationText.apiUrl(api.supabase.supabaseUrl).removeSuffix("lead-api") + "sms-inbound/"

    /** Where SMS companies report deliveries (D312); the same token, after /report. */
    fun smsReportBase(): String = smsInboundBase() + "report/"

    /** The reply link, made on first use; for people who manage messaging rules. */
    suspend fun inboundLink(): Result<MessagingInbound> = api.rpc("inbound_link", buildJsonObject { put("p_channel", "sms") })

    /** A new reply link; the old one stops working at once. */
    suspend fun inboundLinkRotate(): Result<MessagingInbound> = api.rpc(
        "inbound_link",
        buildJsonObject {
            put("p_channel", "sms")
            put("p_rotate", true)
        }
    )

    // --- Settings → Rules (D231) ---

    suspend fun scoreSettings(): Result<ScoreSettings> = api.rpc("score_settings")

    /** The chance bands with these points; nothing is saved. */
    suspend fun scorePreview(config: JsonObject): Result<ScoreBandCounts> =
        api.rpc("score_preview", buildJsonObject { put("p_config", config) })

    /** Works every lead's score out again after the points change; how many changed. */
    suspend fun recalcLeadScores(): Result<Int> = api.rpc("recalc_lead_scores")

    /** Stage key → open leads past that stage's days-without-contact limit today. */
    suspend fun noContactCounts(): Result<Map<String, Int>> = api.rpc("no_contact_counts")

    // --- Settings → Rules → Automation (D232) ---

    suspend fun rulesList(): Result<RulesList> = api.rpc("rules_list")

    suspend fun ruleOptions(): Result<RuleOptions> = api.rpc("rule_options")

    suspend fun ruleGet(id: String): Result<AutoRule> = api.rpc("rule_get", buildJsonObject { put("p_id", id) })

    /** Creates (id null) or saves a rule; status draft or active. */
    suspend fun ruleSave(id: String?, rule: JsonObject, version: Int?): Result<AutoRule> = api.rpc(
        "rule_save",
        buildJsonObject {
            put("p_id", id)
            put("p", rule)
            put("p_version", version)
        }
    )

    suspend fun ruleSetOn(id: String, on: Boolean): Result<AutoRule> = api.rpc(
        "rule_set_status",
        buildJsonObject {
            put("p_id", id)
            put("p_on", on)
        }
    )

    suspend fun ruleDelete(id: String): Result<Unit> = api.rpcUnit("rule_delete", buildJsonObject { put("p_id", id) })

    /** What the rule as edited would do to one lead now; nothing changes. */
    suspend fun ruleTest(rule: JsonObject, leadId: String): Result<RuleTestResult> = api.rpc(
        "rule_test",
        buildJsonObject {
            put("p", rule)
            put("p_lead", leadId)
        }
    )

    suspend fun ruleRuns(id: String, status: String?): Result<RuleRuns> = api.rpc(
        "rule_runs",
        buildJsonObject {
            put("p_id", id)
            put("p_status", status)
        }
    )

    // --- Settings → Institution (D228) ---

    /** Help articles, tips, tours, the institution's notes and the tours already seen (§1.32, D245). */
    suspend fun helpBundle(versionCode: Int): Result<HelpBundle> =
        api.rpc("help_bundle", buildJsonObject { put("p_version_code", versionCode) })

    suspend fun markTourSeen(key: String, version: Int): Result<Unit> = api.rpcUnit(
        "mark_tour_seen",
        buildJsonObject {
            put("p_key", key)
            put("p_version", version)
        }
    )

    suspend fun helpVote(articleKey: String, helpful: Boolean, comment: String?): Result<Unit> = api.rpcUnit(
        "help_vote",
        buildJsonObject {
            put("p_article_key", articleKey)
            put("p_helpful", helpful)
            put("p_comment", comment)
        }
    )

    /** Adds (id null) or changes an institution help note; help.manage. */
    suspend fun helpNoteSave(id: String?, note: HelpNote): Result<String> = api.rpc(
        "help_note_save",
        buildJsonObject {
            put("p_id", id)
            put(
                "p_note",
                buildJsonObject {
                    put("title_en", note.titleEn)
                    put("title_bn", note.titleBn)
                    put("body_en", note.bodyEn)
                    put("body_bn", note.bodyBn)
                    put("status", note.status)
                    put("roles", kotlinx.serialization.json.JsonArray(note.roles.map { kotlinx.serialization.json.JsonPrimitive(it) }))
                }
            )
        }
    )

    suspend fun practiceStatus(): Result<PracticeStatus> = api.rpc("practice_status")

    /** Makes (first time) and joins the practice space; returns its institution id. */
    suspend fun practiceEnter(): Result<String> = api.rpc("practice_enter")

    /** Inside practice: copies the live settings again for everyone (`practice.reset_all`, D275). */
    suspend fun practiceResetAll(): Result<Unit> = api.rpcUnit("practice_reset", buildJsonObject { put("p_scope", "all") })

    /** Inside practice: 12 sample leads when I have none; fresh = start over. */
    suspend fun practiceSeedMine(fresh: Boolean): Result<Int> = api.rpc("practice_seed_mine", buildJsonObject { put("p_fresh", fresh) })

    /** Settings → Institution → Data & closing (D244). */
    suspend fun institutionLifecycle(): Result<InstitutionLifecycle> = api.rpc("institution_lifecycle")

    /** Starts a full CSV export; needs two-step on this sign-in. */
    suspend fun exportStart(): Result<String> = api.rpc(
        "export_start",
        buildJsonObject {
            put("p_scope", buildJsonObject {})
            put("p_format", "csv")
        }
    )

    suspend fun exportCancel(jobId: String): Result<Unit> = api.rpcUnit("export_cancel", buildJsonObject { put("p_job_id", jobId) })

    /** Counts a download (audited); call once before fetching a job's files. */
    suspend fun exportMarkDownloaded(jobId: String): Result<Unit> =
        api.rpcUnit("export_mark_downloaded", buildJsonObject { put("p_job_id", jobId) })

    /** One file of a ready export from the private `exports` bucket. */
    suspend fun exportFile(path: String): Result<ByteArray> = api.guard {
        storageCall(
            "object/authenticated/exports/" + path.split('/').joinToString("/") {
                java.net.URLEncoder.encode(it, "UTF-8")
            },
            "GET"
        )
    }

    suspend fun requestClosing(nameConfirm: String, now: Boolean): Result<JsonObject> = api.rpc(
        "request_closing",
        buildJsonObject {
            put("p_name_confirm", nameConfirm)
            put("p_now", now)
        }
    )

    suspend fun cancelClosing(): Result<Unit> = api.rpcUnit("cancel_closing")

    suspend fun institutionProfile(): Result<InstitutionProfile> = api.rpc("institution_profile")

    suspend fun saveInstitutionProfile(p: InstitutionProfile): Result<InstitutionProfile> = api.rpc(
        "institution_profile_save",
        buildJsonObject {
            put(
                "p",
                buildJsonObject {
                    put("name", p.name)
                    put("name_bn", p.nameBn)
                    put("short_name", p.shortName)
                    put("phone", p.phone)
                    put("email", p.email)
                    put("address", p.address)
                    put("district", p.district)
                    put("website", p.website)
                    put("receipt_name", p.receiptName)
                }
            )
        }
    )

    suspend fun branchList(): Result<List<Branch>> = api.rpc("branches_list")

    suspend fun branchSave(id: String?, name: String, code: String?): Result<String> = api.rpc(
        "branch_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
            put("p_code", code)
        }
    )

    suspend fun branchSetActive(id: String, active: Boolean): Result<Unit> = api.rpcUnit(
        "branch_set_active",
        buildJsonObject {
            put("p_id", id)
            put("p_active", active)
        }
    )

    suspend fun terms(): Result<Map<String, TermValue>> = api.rpc("get_terms")

    /** Saves one word; empty texts go back to the built-in word in that language. */
    suspend fun setTerm(key: String, en: String, enPlural: String, bn: String): Result<Unit> = api.rpcUnit(
        "set_terms",
        buildJsonObject {
            put(
                "p_items",
                JsonArray(
                    listOf(
                        buildJsonObject {
                            put("key", key)
                            put("en", en)
                            put("en_plural", enPlural)
                            put("bn", bn)
                        }
                    )
                )
            )
        }
    )

    /** Back to the built-in words: these keys, or all when null. */
    suspend fun resetTerms(keys: List<String>?): Result<Unit> = api.rpcUnit(
        "reset_terms",
        buildJsonObject { put("p_keys", keys?.let { strings(it) } ?: JsonNull) }
    )

    // --- Settings → Structure (D288) ---

    suspend fun structure(): Result<Structure> = api.rpc("structure_get")

    /** Adds or edits a department; [classes] are new classes made under it, each with section A. */
    suspend fun departmentSave(
        id: String?,
        branchId: String?,
        name: String,
        code: String?,
        active: Boolean,
        classes: List<String>
    ): Result<String> = api.rpc(
        "department_save",
        buildJsonObject {
            put("p_id", id)
            put("p_branch_id", branchId)
            put("p_name", name)
            put("p_code", code)
            put("p_level_id", JsonNull)
            put("p_active", active)
            put("p_classes", if (classes.isEmpty()) JsonNull else strings(classes))
        }
    )

    suspend fun classSave(id: String?, name: String, branchId: String?, departmentId: String?, active: Boolean): Result<String> = api.rpc(
        "class_save",
        buildJsonObject {
            put("p_id", id)
            put("p_name", name)
            put("p_branch_id", branchId)
            put("p_department_id", departmentId)
            put("p_active", active)
        }
    )

    suspend fun classSectionSave(id: String?, classId: String, name: String, active: Boolean): Result<String> = api.rpc(
        "class_section_save",
        buildJsonObject {
            put("p_id", id)
            put("p_class_id", classId)
            put("p_name", name)
            put("p_active", active)
        }
    )

    /** Sets or clears (null) a section's own seat limit (D295). */
    suspend fun sectionSetSeats(id: String, seats: Int?): Result<Unit> = api.rpcUnit(
        "section_set_seats",
        buildJsonObject {
            put("p_id", id)
            put("p_seats", seats)
        }
    )

    /** Copies what [toBranch] lacks from [fromBranch]; with [preview] nothing is kept, only the counts come back. */
    suspend fun structureCopy(
        fromBranch: String,
        toBranch: String,
        seats: Boolean,
        fees: Boolean,
        preview: Boolean
    ): Result<StructCopyResult> = api.rpc(
        "structure_copy",
        buildJsonObject {
            put("p_from_branch", fromBranch)
            put("p_to_branch", toBranch)
            put("p_seats", seats)
            put("p_fees", fees)
            put("p_preview", preview)
        }
    )

    suspend fun modules(): Result<List<ModuleRow>> = api.rpc("get_modules")

    suspend fun setModule(key: String, on: Boolean): Result<Unit> = api.rpcUnit(
        "set_module",
        buildJsonObject {
            put("p_key", key)
            put("p_enabled", on)
        }
    )

    /** Puts a logo in the public `branding` bucket; returns the path the branding setting keeps ("logo/…png"). */
    suspend fun brandingLogoUpload(institutionId: String, bytes: ByteArray): Result<String> = api.guard {
        val name = "logo/${java.util.UUID.randomUUID().toString().take(12)}.png"
        storageCall("object/branding/$institutionId/$name", "POST", bytes, "image/png")
        name
    }

    /** The logo's bytes, for the preview. */
    suspend fun brandingLogo(institutionId: String, path: String): Result<ByteArray> =
        api.guard { storageCall("object/public/branding/$institutionId/$path", "GET") }

    // --- Custom fields and the block list (D229)

    suspend fun fieldsList(entity: String = "lead"): Result<List<FieldDef>> =
        api.rpc("fields_list", buildJsonObject { put("p_entity", entity) })

    /** [fields] are the record's own fields: a formula is saved with the ones it reads. */
    suspend fun saveField(entity: String, d: FieldDraft, fields: List<FieldDef>): Result<String> = api.rpc(
        "save_field",
        buildJsonObject {
            put("p_entity", entity)
            put("p_key", d.key)
            put("p_type", d.type)
            put("p_label_en", d.labelEn.trim())
            put("p_label_bn", d.labelBn.trim())
            put("p_config", d.config(fields))
            put("p_flags", d.flags())
            put("p_id", d.id)
        }
    )

    suspend fun archiveField(id: String, archived: Boolean): Result<Unit> = api.rpcUnit(
        "archive_field",
        buildJsonObject {
            put("p_id", id)
            put("p_archived", archived)
        }
    )

    suspend fun deleteField(id: String): Result<Unit> = api.rpcUnit("delete_field", buildJsonObject { put("p_id", id) })

    suspend fun fieldsReorder(entity: String, ids: List<String>): Result<Unit> = api.rpcUnit(
        "fields_reorder",
        buildJsonObject {
            put("p_entity", entity)
            put("p_ids", strings(ids))
        }
    )

    suspend fun blocksList(): Result<BlockList> = api.rpc("blocks_list", buildJsonObject {})

    suspend fun blockAdd(kind: String, value: String, days: Int?, reason: String?): Result<String> = api.rpc(
        "block_add",
        buildJsonObject {
            put("p_kind", kind)
            put("p_value", value)
            put("p_days", days)
            put("p_reason", reason)
        }
    )

    suspend fun blockRemove(kind: String, value: String): Result<Unit> = api.rpcUnit(
        "block_remove",
        buildJsonObject {
            put("p_kind", kind)
            put("p_value", value)
        }
    )

    suspend fun blockImport(numbers: List<String>): Result<BlockImport> =
        api.rpc("block_import", buildJsonObject { put("p_numbers", strings(numbers)) })

    // --- Settings → Forms (20261215000100_form_settings.sql, D230) ---

    /** The published layout's rules for a form; edit_lead falls back to add_lead. */
    suspend fun formRules(formKey: String): Result<FormRules> = runCatching {
        suspend fun layoutOf(key: String): JsonObject? {
            val r = api.rpc<JsonObject>("get_form", buildJsonObject { put("p_form_key", key) }).getOrThrow()
            return ((r["layout"] as? JsonObject)?.get("layout")) as? JsonObject
        }
        FormRules.from(layoutOf(formKey) ?: if (formKey == "edit_lead") layoutOf("add_lead") else null)
    }

    suspend fun formsOverview(): Result<List<FormSummary>> = api.rpc("forms_overview", buildJsonObject {})

    suspend fun formSettings(formKey: String): Result<FormSettings> =
        api.rpc("form_settings", buildJsonObject { put("p_form_key", formKey) })

    suspend fun publishForm(formKey: String, layout: JsonObject, expectedVersion: Int): Result<Int> = api.rpc(
        "publish_form",
        buildJsonObject {
            put("p_form_key", formKey)
            put("p_level_id", null as String?)
            put("p_layout", layout)
            put("p_expected_version", expectedVersion)
        }
    )

    suspend fun formProtectionTest(formKey: String, fields: JsonObject, protection: JsonObject): Result<FormTestResult> = api.rpc(
        "form_protection_test",
        buildJsonObject {
            put("p_form_key", formKey)
            put("p_fields", fields)
            put("p_protection", protection)
        }
    )

    // --- Deleted leads and the change log (20261202002300_trash_changes.sql, §2.21, §2.22) ---

    suspend fun deletedLeads(q: String?, offset: Int): Result<List<DeletedLead>> = api.rpc(
        "deleted_leads",
        buildJsonObject {
            put("p_q", q)
            put("p_offset", offset)
        }
    )

    suspend fun restoreLeads(ids: List<String>): Result<RestoreResult> = api.rpc(
        "restore_leads",
        buildJsonObject {
            put("p_ids", strings(ids))
        }
    )

    /** One page (50) of the change log; [before] is the last line of the page before. */
    suspend fun changeFeed(
        from: String,
        to: String,
        userId: String?,
        kinds: List<String>?,
        q: String?,
        before: ChangeLine?
    ): Result<List<ChangeLine>> = api.rpc(
        "activity_groups",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", userId)
            put("p_kinds", kinds?.let { strings(it) } ?: JsonNull)
            put("p_q", q)
            put("p_before_at", before?.at)
            put("p_before_id", before?.id)
        }
    )

    suspend fun changeCounts(from: String, to: String, userId: String?, q: String?): Result<Map<String, Int>> = api.rpc<JsonObject>(
        "activity_counts",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", userId)
            put("p_q", q)
        }
    ).map { o -> o.mapValues { (_, v) -> (v as? JsonPrimitive)?.content?.toIntOrNull() ?: 0 } }

    suspend fun changePeople(): Result<List<HandoverPerson>> = api.rpc("change_log_people")

    // --- Bulk actions on marked leads (20261202002500_bulk_actions.sql, §2.4.11) ---

    suspend fun bulkRating(ids: List<String>, rating: String?): Result<BulkResult> = api.rpc(
        "bulk_set_rating",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_rating", rating)
        }
    )

    suspend fun bulkNote(ids: List<String>, text: String): Result<BulkResult> = api.rpc(
        "add_lead_note",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_text", text)
        }
    )

    suspend fun bulkTags(ids: List<String>, add: List<String>, remove: List<String>): Result<BulkResult> = api.rpc(
        "bulk_tags",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_add", strings(add))
            put("p_remove", strings(remove))
        }
    )

    suspend fun bulkStage(ids: List<String>, stageId: String): Result<BulkResult> = api.rpc(
        "bulk_move_lead_stage",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_stage_id", stageId)
        }
    )

    suspend fun tags(): Result<List<TagItem>> = api.guard {
        api.supabase.postgrest.from("tags").select { order("sort_order", Order.ASCENDING) }.decodeList<TagItem>()
    }

    // --- WhatsApp calls and report (20261202002600_whatsapp_log.sql, §2.41 6.3, 6.7) ---

    suspend fun whatsappLog(from: String, to: String, kind: String, before: String?): Result<WaLog> = api.rpc(
        "whatsapp_log",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_kind", kind)
            put("p_before", before)
        }
    )

    suspend fun feedbackReport(from: String, to: String): Result<FeedbackReport> = api.rpc(
        "feedback_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun templateReport(from: String, to: String): Result<TemplateReport> = api.rpc(
        "template_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun whatsappReport(from: String, to: String, userId: String? = null): Result<WaReport> = api.rpc(
        "whatsapp_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", userId)
        }
    )

    /** Working days, office hours and the holidays between two dates (§2.46). */
    suspend fun officeCalendar(from: String, to: String): Result<OfficeCalendar> = api.rpc(
        "office_calendar",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
        }
    )

    suspend fun holidaySave(id: String?, row: JsonObject): Result<HolidaySaved> = api.rpc(
        "holiday_save",
        buildJsonObject {
            put("p_id", id)
            put("p_row", row)
        }
    )

    suspend fun holidayDelete(id: String): Result<Unit> = api.rpcUnit("holiday_delete", buildJsonObject { put("p_id", id) })

    // --- Not Now reasons analysis (20261202002800_not_now_reasons.sql) ---

    suspend fun competitors(): Result<List<Competitor>> = api.guard {
        api.supabase.postgrest.from("competitors").select { order("name", Order.ASCENDING) }.decodeList<Competitor>()
            .filter { it.mergedInto == null }
    }

    suspend fun competitorSave(id: String?, row: JsonObject): Result<String> = api.rpc(
        "competitor_save",
        buildJsonObject {
            put("p_id", id)
            put("p_row", row)
        }
    )

    suspend fun competitorMerge(from: String, into: String): Result<Int> = api.rpc(
        "competitor_merge",
        buildJsonObject {
            put("p_from", from)
            put("p_into", into)
        }
    )

    suspend fun notNowReport(from: String, to: String, by: String): Result<NotNowReport> = api.rpc(
        "not_now_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_by", by)
        }
    )

    suspend fun notNowLeads(
        from: String,
        to: String,
        reasonId: String? = null,
        competitorId: String? = null,
        by: String? = null,
        key: String? = null
    ): Result<List<NotNowLead>> = api.rpc(
        "not_now_leads",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_reason_id", reasonId)
            put("p_competitor_id", competitorId)
            put("p_by", by)
            put("p_key", key)
        }
    )

    // --- Message templates and sharing (20261202002400_templates_share.sql, §5.1, §2.20) ---

    /** The sheet ([leadId] and [channel] set) or the manage screen (both null). */
    suspend fun templates(channel: String? = null, leadId: String? = null): Result<TemplateList> = api.rpc(
        "templates_list",
        buildJsonObject {
            put("p_channel", channel)
            put("p_lead_id", leadId)
        }
    )

    suspend fun templateContext(leadId: String): Result<TemplateContext> = api.rpc(
        "template_context",
        buildJsonObject { put("p_lead_id", leadId) }
    )

    suspend fun templateSave(id: String?, row: JsonObject, version: Int?): Result<String> = api.rpc(
        "template_save",
        buildJsonObject {
            put("p_id", id)
            put("p_row", row)
            put("p_version", version)
        }
    )

    suspend fun templateDelete(id: String): Result<Unit> = api.rpcUnit("template_delete", buildJsonObject { put("p_id", id) })

    suspend fun logTemplateSent(leadId: String, templateId: String, channel: String, edited: Boolean): Result<String> = api.rpc(
        "log_template_sent",
        buildJsonObject {
            put("p_lead_id", leadId)
            put("p_template_id", templateId)
            put("p_channel", channel)
            put("p_edited", edited)
        }
    )

    /** D242: one WhatsApp open, idempotent on its client id. */
    suspend fun logWaOpen(o: WaOpen): Result<Unit> = api.rpcUnit(
        "log_wa_open",
        buildJsonObject {
            put("p_client_id", o.clientId)
            put("p_lead", o.leadId)
            put("p_source", o.source)
            put("p_template", o.templateId)
            put("p_with_text", o.withText)
            put("p_opened_at", java.time.Instant.ofEpochMilli(o.openedAt).toString())
            put("p_edited", o.edited)
        }
    )

    /** D242: the answer to "What happened on WhatsApp?"; [ref] is the client id or the open's id. */
    suspend fun setWaOpenResult(ref: String, result: String, awaySec: Int? = null, returnedAt: Long? = null): Result<Unit> = api.rpcUnit(
        "set_wa_open_result",
        buildJsonObject {
            put("p_ref", ref)
            put("p_result", result)
            put("p_away_sec", awaySec)
            put("p_returned_at", returnedAt?.let { java.time.Instant.ofEpochMilli(it).toString() })
        }
    )

    /** Opens in numbers (D386): everybody's I may see, or one person's. */
    suspend fun waReport(from: String, to: String, user: String? = null): Result<WaOpensReport> = api.rpc(
        "wa_opens_report",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_user", user)
        }
    )

    suspend fun myWaToday(): Result<WaMine> = api.rpc("my_wa_today")

    suspend fun leadWaSummary(leadId: String): Result<WaOpenSummary> = api.rpc("lead_wa_summary", buildJsonObject { put("p_lead", leadId) })

    suspend fun shareInfo(ids: List<String>): Result<List<ShareLead>> = api.rpc(
        "lead_share_info",
        buildJsonObject { put("p_ids", strings(ids)) }
    )

    suspend fun sharePeople(): Result<List<SharePerson>> = api.rpc("share_people")

    suspend fun logShare(ids: List<String>, toUser: String?, fields: List<String>): Result<Int> = api.rpc(
        "log_lead_share",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_to_user", toUser)
            put("p_fields", strings(fields))
        }
    )

    // --- Referrals (§6.1–6.2) ---

    suspend fun referralsAccess(): Result<ReferralAccess> = api.rpc("referrals_access")

    suspend fun referrers(q: String, chip: String, sort: String, offset: Int): Result<ReferrerList> = api.rpc(
        "referrers_list",
        buildJsonObject {
            put(
                "p",
                buildJsonObject {
                    put("q", q)
                    put("chip", chip)
                    put("sort", sort)
                    put("offset", offset)
                }
            )
        }
    )

    suspend fun referrer(id: String): Result<ReferrerPage> = api.rpc("referrer_get", buildJsonObject { put("p_id", id) })

    suspend fun referrerSave(id: String?, p: JsonObject): Result<String> = api.rpc(
        "referrer_save",
        buildJsonObject {
            put("p_id", id)
            put("p", p)
        }
    )

    suspend fun referrerDelete(ids: List<String>, restore: Boolean = false): Result<Int> = api.rpc(
        "referrer_delete",
        buildJsonObject {
            put("p_ids", strings(ids))
            put("p_restore", restore)
        }
    )

    suspend fun referrerNote(id: String, body: String): Result<Unit> = api.rpcUnit(
        "referrer_note",
        buildJsonObject {
            put("p_id", id)
            put("p_body", body)
        }
    )

    suspend fun referrersFind(q: String): Result<List<ReferrerPick>> = api.rpc("referrers_find", buildJsonObject { put("p_q", q) })

    suspend fun referralAdd(referrerId: String, p: JsonObject): Result<ReferralAddResult> = api.rpc(
        "referral_add",
        buildJsonObject {
            put("p_referrer_id", referrerId)
            put("p", p)
        }
    )

    suspend fun referralInbox(tab: String, offset: Int = 0): Result<ReferralInbox> = api.rpc(
        "referral_inbox",
        buildJsonObject {
            put("p_tab", tab)
            put("p_offset", offset)
        }
    )

    suspend fun referralImport(id: String, courseIds: List<String>, assignTo: String?): Result<String> = api.rpc(
        "referral_import",
        buildJsonObject {
            put("p_id", id)
            put("p_course_ids", strings(courseIds))
            put("p_assign_to", assignTo)
        }
    )

    suspend fun referralCredit(id: String, replace: Boolean = false): Result<CreditResult> = api.rpc(
        "referral_credit",
        buildJsonObject {
            put("p_id", id)
            put("p_replace", replace)
        }
    )

    suspend fun referralReject(id: String, reason: String?, undo: Boolean = false): Result<Unit> = api.rpcUnit(
        "referral_reject",
        buildJsonObject {
            put("p_id", id)
            put("p_reason", reason)
            put("p_undo", undo)
        }
    )

    suspend fun leadReferrer(leadId: String): Result<LeadReferrer?> = api.rpc("lead_referrer", buildJsonObject { put("p_lead", leadId) })

    suspend fun setLeadReferrer(leadId: String, referrerId: String?): Result<Unit> = api.rpcUnit(
        "set_lead_referrer",
        buildJsonObject {
            put("p_lead", leadId)
            put("p_referrer", referrerId)
        }
    )

    suspend fun rewardSet(id: String, status: String, method: String? = null, note: String? = null): Result<Unit> = api.rpcUnit(
        "referral_reward_set",
        buildJsonObject {
            put("p_id", id)
            put("p_status", status)
            put("p_method", method)
            put("p_note", note)
        }
    )

    suspend fun referrerThanks(referrerId: String, leadId: String, mark: Boolean): Result<ThanksText> = api.rpc(
        "referrer_thanks",
        buildJsonObject {
            put("p_referrer", referrerId)
            put("p_lead", leadId)
            put("p_mark", mark)
        }
    )

    suspend fun referrersTop(from: String?, to: String?): Result<List<TopReferrer>> = api.rpc(
        "referrers_top",
        buildJsonObject {
            put("p_from", from)
            put("p_to", to)
            put("p_limit", 100)
        }
    )

    suspend fun referrersFromAdmitted(yearId: String, courseId: String?, preview: Boolean): Result<JsonObject> = api.rpc(
        "referrers_from_admitted",
        buildJsonObject {
            put("p_year_id", yearId)
            put("p_course_id", courseId)
            put("p_preview", preview)
        }
    )

    suspend fun referrersImport(rows: JsonArray, courseId: String?, update: Boolean): Result<ReferrerImportResult> = api.rpc(
        "referrers_import",
        buildJsonObject {
            put("p_rows", rows)
            put("p_course_id", courseId)
            put("p_update", update)
        }
    )

    suspend fun referrerDuplicates(): Result<List<DuplicatePair>> = api.rpc("referrer_duplicates")

    suspend fun referrerMerge(keep: String, drop: String): Result<Unit> = api.rpcUnit(
        "referrer_merge",
        buildJsonObject {
            put("p_keep", keep)
            put("p_drop", drop)
        }
    )

    suspend fun referralLinks(referrerId: String): Result<ReferralLinks> = api.rpc(
        "referral_links_of",
        buildJsonObject { put("p_referrer", referrerId) }
    )

    suspend fun referralLinkMake(referrerId: String, courses: List<String>, showInfo: Boolean, hideName: Boolean): Result<MadeLink> =
        api.rpc(
            "referral_link_make",
            buildJsonObject {
                put("p_referrer", referrerId)
                put(
                    "p",
                    buildJsonObject {
                        put("courses", strings(courses))
                        put("show_info", showInfo)
                        put("hide_name", hideName)
                    }
                )
            }
        )

    suspend fun selfLinkStatus(leadId: String): Result<SelfLinkStatus> = api.rpc(
        "self_link_status",
        buildJsonObject {
            put("p_lead", leadId)
        }
    )

    suspend fun selfLinkIssue(leadId: String): Result<SelfLinkIssued> = api.rpc(
        "self_link_issue",
        buildJsonObject {
            put("p_lead", leadId)
        }
    )

    suspend fun selfLinkRevoke(leadId: String): Result<Unit> = api.rpcUnit("self_link_revoke", buildJsonObject { put("p_lead", leadId) })

    /** Lets the applicant change a form that was already sent (D316). */
    suspend fun selfFormReopen(leadId: String): Result<Unit> = api.rpcUnit("self_form_reopen", buildJsonObject { put("p_lead", leadId) })

    suspend fun selfSessionsEnd(leadId: String): Result<Int> = api.rpc("self_sessions_end", buildJsonObject { put("p_lead", leadId) })

    suspend fun eventsToday(): Result<List<EventRow>> = api.rpc("events_today")

    suspend fun eventFollowOptions(): Result<EventFollowOptions> = api.rpc("event_follow_options")

    suspend fun eventsAccess(): Result<EventsAccess> = api.rpc("events_access")

    suspend fun events(tab: String): Result<List<EventRow>> = api.rpc("events_list", buildJsonObject { put("p_tab", tab) })

    suspend fun event(id: String): Result<EventDetail> = api.rpc("event_get", buildJsonObject { put("p_id", id) })

    suspend fun eventSave(id: String?, body: JsonObject): Result<String> = api.rpc(
        "event_save",
        buildJsonObject {
            put("p_id", id)
            put("p", body)
        }
    )

    suspend fun eventDelete(id: String): Result<Unit> = api.rpcUnit("event_delete", buildJsonObject { put("p_id", id) })

    suspend fun eventCapture(id: String, body: JsonObject): Result<CaptureResult> = api.rpc(
        "event_capture",
        buildJsonObject {
            put("p_event", id)
            put("p", body)
        }
    )

    suspend fun eventPhoneHint(phone: String): Result<PhoneHint> = api.rpc("event_phone_hint", buildJsonObject { put("p_phone", phone) })

    suspend fun eventLeads(id: String, offset: Int): Result<List<EventLeadRow>> = api.rpc(
        "event_leads",
        buildJsonObject {
            put("p_event", id)
            put("p_offset", offset)
        }
    )

    suspend fun eventClose(id: String, preview: Boolean): Result<ClosePlan> = api.rpc(
        "event_close",
        buildJsonObject {
            put("p_event", id)
            put("p_preview", preview)
        }
    )

    suspend fun eventsCompare(year: Int?): Result<EventCompare> = api.rpc(
        "events_compare",
        buildJsonObject { year?.let { put("p_year", it) } }
    )

    suspend fun eventReport(id: String): Result<EventReport> = api.rpc("event_report", buildJsonObject { put("p_event", id) })

    private fun strings(values: List<String>) = buildJsonArray { values.forEach { add(JsonPrimitive(it)) } }

    private fun JsonObject.withCustom(custom: JsonObject?) = if (custom == null) this else JsonObject(this + ("custom" to custom))

    private fun Map<String, String?>.toJson() = JsonObject(mapValues { (_, v) -> if (v == null) JsonNull else JsonPrimitive(v) })

    companion object {
        const val PAGE = 30
    }
}
