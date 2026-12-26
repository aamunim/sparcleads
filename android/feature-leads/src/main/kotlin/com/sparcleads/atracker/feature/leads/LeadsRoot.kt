package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.sparcleads.atracker.core.data.CrashReporter
import com.sparcleads.atracker.core.data.DraftStore
import com.sparcleads.atracker.core.data.EventStore
import com.sparcleads.atracker.core.data.FileStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.VoiceStore
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.DupLead
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.ReferLink
import com.sparcleads.atracker.core.model.SelfLink
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The leads area: list → lead page → add / edit (§2.4, §2.8, §2.10), and hand overs (§2.16).
 * A small back stack of "list", "lead/<id>", "leaddial/<id>", "edit/<id>", "edit/new",
 * "give/<id>", "handover/<id>", "handovers", "visits", "import", "export", "bank", "assignment", "automation", "scoring", "sla", "calendar", "admission", "years", "papers", "fees", "workflow", "waitlist", "selection", "lottery/<id>", "test/<id>", "discounts", "approvals", "approvalflows", "numbers", "documents", "concessions", "collection", "students", "notnow", "notnowsettings", "drafts", "draft/<id>", "importnums/<calls|contacts>", "deleted", "changes", "activity", "person/<id>", "activitysettings", "reports", "reportsettings", "contribution", "contrib/<id>", "contribperson/<id>", "scorecard", "leaderboard", "creditsettings", "templatereport", "compare", "smssettings", "sms", "smshistory", "smsbatch/<id>", "synchealth", "emailsettings", "messaging", "boardsettings", "visitsettings", "leadcards", "leadfilters", "feedbacksettings", "feedbackreport", "teams", "builder", "builder/<report id>", "referrers", "referrer/<id>[?thank=<lead>]", "referrals", "referrerstop", "referrerimport", "referrerdups", "referralsettings", "events", "event/<id>", "eventedit/<id|new>", "eventcapture/<id>", "eventcompare", "aisettings", "supervisor[?tab=<tab>]", "supsettings", "supchat", "supchat/<id|new>[?q=<question>]", "support", "confighistory", "plan", "supportaccess", "integrations", "facebook", "sheets", "drive", "doublecall", "calllock", "notifsettings", "roles", "webaccess", "studentstab", "contactsaccess", "staffsms", "onlinepay", "selfservice", "voicenotes" and "structure" entries, kept across rotation.
 */
@Composable
fun LeadsRoot(
    repo: LeadRepository,
    institutionId: String,
    me: String?,
    timeZone: String,
    canAdd: Boolean,
    canSeeOthers: Boolean,
    canMerge: Boolean = false,
    canHandOver: Boolean = false,
    canImport: Boolean = false,
    canExport: Boolean = false,
    canBank: Boolean = false,
    canConfigAssignment: Boolean = false,
    canConfigRules: Boolean = false,
    canConfigMessaging: Boolean = false,
    canRestore: Boolean = false,
    canSeeChanges: Boolean = false,
    canUndoMerge: Boolean = false,
    canConfigCalendar: Boolean = false,
    /** Settings may be looked at, also while the institution is read-only. */
    canSeeConfig: Boolean = canConfigCalendar,
    canManageYears: Boolean = false,
    canCloseYears: Boolean = false,
    /** https://<web host>/i/<slug>/results/ — the public results page; null when not set up. */
    resultsBase: String? = null,
    start: String = "list",
    /** Goes up each time a notice opens [start]: the page comes on top of what is open. */
    openTick: Int = 0,
    bottomBar: (@Composable () -> Unit)? = null,
    onExit: () -> Unit
) {
    var stack by rememberSaveable { mutableStateOf(listOf(start)) }
    var boardAllowed by remember { mutableStateOf(false) }
    // the leads of an open merge screen (kept in memory; a rotation goes back to the list)
    var mergeLeads by remember { mutableStateOf<List<DupLead>>(emptyList()) }
    // the name shown on the Give-to screen
    var giveName by rememberSaveable { mutableStateOf("") }
    var boardTick by remember { mutableStateOf(0) }
    // the marked leads given to someone from the list (kept in memory)
    var giveIds by remember { mutableStateOf<List<String>>(emptyList()) }
    // marked leads handed to the SMS Center (kept in memory)
    var smsDraft by remember { mutableStateOf<SmsDraft?>(null) }
    var canSms by remember { mutableStateOf(false) }
    var emailDraft by remember { mutableStateOf<SmsDraft?>(null) }
    var canEmailMany by remember { mutableStateOf(false) }
    val context = LocalContext.current
    LaunchedEffect(institutionId) { boardAllowed = repo.canUseBoard().getOrDefault(false) }
    LaunchedEffect(institutionId) { canSms = repo.smsCanSend().getOrDefault(false) }
    LaunchedEffect(institutionId) { canEmailMany = repo.emailBulkCan().getOrDefault(false) }
    val zone = runCatching { ZoneId.of(timeZone) }.getOrDefault(ZoneId.of("Asia/Dhaka"))
    // unsaved Add lead forms of this user in this institution (§2.55)
    val draftHook = remember(me, institutionId) { me?.let { DraftHook(DraftStore(context), it, institutionId) } }
    LaunchedEffect(draftHook) { draftHook?.let { h -> runCatching { h.store.keepOnly(h.userId, h.institutionId) } } }
    // events kept on the phone belong to this person here; leads that wait go up (D319)
    LaunchedEffect(me, institutionId) {
        me?.let {
            val events = EventStore.get(context)
            events.open(it, institutionId)
            events.send(repo, it)
            VoiceStore.get(context).run {
                load()
                send(repo, it)
            }
            FileStore.get(context).run {
                load()
                if (waiting.value.isNotEmpty()) wakeUp()
            }
        }
    }
    // voice notes on the lead page and in the call sheet (D369)
    val voice = rememberVoiceDesk(repo, "$institutionId-$me")
    var undoDraft by remember { mutableStateOf<LeadDraft?>(null) }
    // a number picked on Import numbers for the Add lead form under it (D224)
    var formPick by remember { mutableStateOf<LeadDraft?>(null) }
    LaunchedEffect(institutionId) { refreshOfficeDays(repo, zone) }
    fun push(entry: String) {
        stack = stack + entry
    }
    var opened by rememberSaveable { mutableStateOf("$openTick $start") }
    LaunchedEffect(openTick, start) {
        if (opened != "$openTick $start") {
            opened = "$openTick $start"
            if (stack.last() != start) push(start)
        }
    }
    fun pop() {
        if (stack.size <= 1) onExit() else stack = stack.dropLast(1)
    }
    fun replaceTop(entry: String) {
        stack = stack.dropLast(1) + entry
    }

    // 📌 keep in place (D278): the list starts from the sort and filters kept on this phone
    val appContext = context.applicationContext
    val kept = androidx.compose.runtime.remember(institutionId) {
        com.sparcleads.atracker.core.data.LeadsPinStore.load(appContext, institutionId)
    }
    val list: LeadsViewModel = viewModel(
        key = "leads-$institutionId",
        factory = LeadsViewModel.factory(repo, me, kept) { q ->
            com.sparcleads.atracker.core.data.LeadsPinStore.save(appContext, institutionId, q)
        }
    )
    val listState by list.state.collectAsStateWithLifecycle()
    // calls from the list, the board and a hand-over go straight out; the result sheet opens here (D281)
    val quickCall: QuickCallViewModel = viewModel(key = "quickcall-$institutionId", factory = QuickCallViewModel.factory(repo))
    val callLead: (String) -> Unit = { id ->
        quickCall.start(QuickCallTarget(id, listState.rows.firstOrNull { it.id == id }?.phone))
    }
    val top = stack.last()
    // the screen a crash report or a new support topic names
    LaunchedEffect(top) { if (top != "support") CrashReporter.screen = top.substringBefore("/").substringBefore("?") }
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth()) {
            // one lead opened from another starts clean: no open sheet or half-written note comes along (D394)
            key(top, stack.size) {
                when {
                    top == "students" -> StudentsScreen(
                        repo,
                        listState.lookups.courses.filter { it.isActive },
                        zone,
                        onOpen = { push("lead/$it") },
                        onCall = { id, phone -> quickCall.start(QuickCallTarget(id, phone)) },
                        onBack = onExit,
                        showBack = bottomBar == null
                    )
                    top == "list" -> LeadsScreen(
                        vm = list,
                        zone = zone,
                        canAdd = canAdd,
                        onOpen = { push("lead/$it") },
                        onAdd = { push("edit/new") },
                        onBack = onExit,
                        onDuplicates = if (canMerge) {
                            { push("dups") }
                        } else {
                            null
                        },
                        onHandovers = { push("handovers") },
                        onCall = callLead,
                        showBack = bottomBar == null,
                        bulk = { ids, clear ->
                            BulkBar(
                                repo = repo,
                                ids = ids,
                                lookups = listState.lookups,
                                zone = zone,
                                prefsKey = "$institutionId:${me.orEmpty()}",
                                canDelete = canRestore,
                                onGive = if (canHandOver) {
                                    {
                                        giveIds = ids
                                        giveName = context.getString(S.string.share_n_leads, ids.size)
                                        clear()
                                        push("givemany")
                                    }
                                } else {
                                    null
                                },
                                onSms = if (canSms) {
                                    {
                                        smsDraft = SmsDraft(ids, context.getString(S.string.share_n_leads, ids.size))
                                        clear()
                                        push("sms")
                                    }
                                } else {
                                    null
                                },
                                onEmail = if (canEmailMany) {
                                    {
                                        emailDraft = SmsDraft(ids, context.getString(S.string.share_n_leads, ids.size))
                                        clear()
                                        push("emails")
                                    }
                                } else {
                                    null
                                },
                                onDone = { msg ->
                                    Toast.makeText(context, msg, Toast.LENGTH_LONG).show()
                                    clear()
                                    list.refresh()
                                }
                            )
                        },
                        board = if (boardAllowed) {
                            { onLongPress ->
                                val board: BoardViewModel =
                                    viewModel(key = "board-$institutionId", factory = BoardViewModel.factory(repo, me))
                                val moveScope = rememberCoroutineScope()
                                val moved = stringResource(S.string.la_stage_done)
                                BoardView(
                                    board,
                                    listState.lookups,
                                    listState.query,
                                    zone,
                                    onOpen = { push("lead/$it") },
                                    onLongPress = onLongPress,
                                    onCall = callLead,
                                    // a card dropped on another stage's tab (D297); a stage that asks for a date or note opens the lead
                                    onMove = { row, stage ->
                                        if (stage.askDate || stage.noteRequired) {
                                            push("lead/${row.id}")
                                        } else {
                                            moveScope.launch {
                                                repo.moveStage(row.id, stage.id, null, null)
                                                    .onSuccess {
                                                        Toast.makeText(context, moved, Toast.LENGTH_SHORT).show()
                                                        list.refresh()
                                                        boardTick++
                                                    }
                                                    .onFailure { e -> Toast.makeText(context, e.message, Toast.LENGTH_LONG).show() }
                                            }
                                        }
                                    },
                                    refreshKey = boardTick,
                                    closedColumns = listState.boardClosed
                                )
                            }
                        } else {
                            null
                        },
                        // the long-press action sheet (D279), on the list and on the board
                        rowActions = LeadActionHandlers(
                            onCall = callLead,
                            onSms = if (canSms) {
                                { row ->
                                    smsDraft = SmsDraft(listOf(row.id), row.name)
                                    push("sms")
                                }
                            } else {
                                null
                            },
                            onGive = if (canHandOver) {
                                { row ->
                                    giveName = row.name
                                    push("give/${row.id}")
                                }
                            } else {
                                null
                            },
                            onNotNow = { push("lead/$it?notnow") },
                            onOpen = { push("lead/$it") },
                            onStar = list::star,
                            schedule = { leadId, at -> repo.scheduleFollowUp(leadId, at, null) },
                            move = { leadId, stageId -> repo.moveStage(leadId, stageId, null, null) },
                            onChanged = { msg ->
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                list.refresh()
                                boardTick++
                            }
                        )
                    )
                    top == "dups" -> DuplicatesScreen(
                        repo = repo,
                        onOpen = { push("lead/$it") },
                        onMerge = { group ->
                            mergeLeads = group
                            push("merge")
                        },
                        onBack = { pop() }
                    )
                    top == "merge" -> if (mergeLeads.size < 2) {
                        // nothing to merge (e.g. after a rotation): back to where we came from
                        LaunchedEffect(Unit) { pop() }
                    } else {
                        MergeScreen(repo, mergeLeads, onMerged = { main ->
                            list.refresh()
                            replaceTop("lead/$main")
                        }, onBack = { pop() })
                    }
                    top == "calls" -> {
                        val calls: DueCallsViewModel = viewModel(key = "calls-$institutionId", factory = DueCallsViewModel.factory(repo))
                        DueCallsScreen(calls, listState.lookups, zone, canSeeOthers, onOpen = { push("lead/$it") }, onBack = { pop() })
                    }
                    top == "import" && canImport -> ImportScreen(repo, listState.lookups, onBack = {
                        list.refresh()
                        pop()
                    })
                    top == "deleted" && canRestore -> DeletedLeadsScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "changes" && canSeeChanges -> ChangeLogScreen(
                        repo,
                        zone,
                        onOpen = { push("lead/$it") },
                        onBack = { pop() },
                        canUndoMerge = canUndoMerge
                    )
                    top == "activity" -> TeamActivityScreen(
                        repo,
                        zone,
                        onPerson = { push("person/$it") },
                        onOpenLead = { push("lead/$it") },
                        onChanges = if (canSeeChanges) ({ push("changes") }) else null,
                        onBack = { pop() }
                    )
                    top.startsWith("person/") -> PersonActivityScreen(
                        repo,
                        top.removePrefix("person/"),
                        zone,
                        onCompare = { push("compare/" + top.removePrefix("person/")) },
                        onBack = { pop() }
                    )
                    top == "compare" || top.startsWith("compare/") -> CompareScreen(
                        repo,
                        zone,
                        prefillUser = top.removePrefix("compare").removePrefix("/").ifBlank { null },
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top == "builder" || top.startsWith("builder/") -> BuilderScreen(
                        repo,
                        zone,
                        openReportId = top.removePrefix("builder").removePrefix("/").ifBlank { null },
                        onBack = { pop() }
                    )
                    top == "activitysettings" && canConfigCalendar -> ActivitySettingsScreen(repo, onBack = { pop() })
                    top == "reports" -> ReportsScreen(repo, zone, onOpen = { push(it) }, onBack = { pop() })
                    top == "reportsettings" && canConfigCalendar -> ReportSettingsScreen(repo, onBack = { pop() })
                    top == "contribution" -> ContributionScreen(
                        repo,
                        zone,
                        onStudent = { push("contrib/$it") },
                        onPerson = { push("contribperson/$it") },
                        onBack = { pop() }
                    )
                    top.startsWith("contrib/") -> ContributionStudentScreen(
                        repo,
                        top.removePrefix("contrib/"),
                        zone,
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top.startsWith("contribperson/") -> ContributionPersonScreen(
                        repo,
                        top.removePrefix("contribperson/"),
                        zone,
                        onStudent = { push("contrib/$it") },
                        onBack = { pop() }
                    )
                    top == "scorecard" -> ScorecardScreen(repo, zone, onBack = { pop() })
                    top == "leaderboard" -> LeaderboardScreen(repo, me, zone, onBack = { pop() })
                    top == "creditsettings" && canConfigCalendar -> CreditSettingsScreen(repo, onBack = { pop() })
                    top == "roles" -> RolesScreen(repo, onBack = { pop() })
                    top == "webaccess" && canConfigCalendar -> WebAccessSettingsScreen(repo, onBack = { pop() })
                    top == "studentstab" && canConfigCalendar -> StudentsTabSettingsScreen(
                        repo,
                        onCardDesign = { push("studentcard") },
                        onBack = { pop() }
                    )
                    top == "studentcard" && canConfigCalendar -> StudentCardDesignScreen(repo, zone, onBack = { pop() })
                    top == "contactsaccess" && canConfigCalendar -> ContactsAccessSettingsScreen(repo, onBack = { pop() })
                    top == "staffsms" && canConfigCalendar -> StaffSmsSettingsScreen(repo, onBack = { pop() })
                    top == "voicenotes" && canConfigCalendar -> VoiceSettingsScreen(repo, onBack = { pop() })
                    top == "selfservice" && canConfigCalendar -> SelfServiceSettingsScreen(repo, onBack = { pop() })
                    top == "onlinepay" && canConfigCalendar -> OnlinePayScreen(repo, zone, onBack = { pop() })
                    top == "structure" && canConfigCalendar -> StructureScreen(repo, onBack = { pop() })
                    top == "doublecall" && canConfigCalendar -> DoubleCallSettingsScreen(repo, onBack = { pop() })
                    top == "calllock" && canConfigCalendar -> CallLockSettingsScreen(repo, onBack = { pop() })
                    top == "notifsettings" && canConfigCalendar ->
                        NotificationSettingsScreen(repo, onOpenSla = { push("sla") }, onBack = { pop() })
                    top == "smssettings" && canConfigCalendar -> SmsSettingsScreen(repo, onHistory = {
                        push("smshistory")
                    }, onBack = { pop() })
                    top == "emailsettings" && canConfigCalendar -> EmailSettingsScreen(repo, onBack = { pop() })
                    top == "aisettings" && canConfigCalendar -> AiSettingsScreen(repo, onBack = { pop() })
                    top == "supervisor" || top.startsWith("supervisor?") -> SupervisorScreen(
                        repo,
                        zone,
                        startTab = top.substringAfter("?tab=", "").ifEmpty { null },
                        onOpenLead = { push("lead/$it") },
                        onSettings = { push("supsettings") },
                        onChat = { push("supchat") },
                        onBack = { pop() }
                    )
                    top == "supsettings" && canConfigCalendar -> SupervisorSettingsScreen(repo, onBack = { pop() })
                    top == "confighistory" && canSeeConfig -> ConfigHistoryScreen(repo, zone, onBack = { pop() })
                    top == "integrations" && canSeeConfig -> IntegrationsScreen(repo, zone, onBack = { pop() })
                    top == "facebook" && canConfigCalendar -> FacebookLeadsScreen(repo, zone, onBack = { pop() })
                    top == "sheets" && canConfigCalendar -> SheetsScreen(repo, zone, onBack = { pop() })
                    top == "drive" && canConfigCalendar -> DriveScreen(repo, zone, onBack = { pop() })
                    top == "plan" -> PlanScreen(repo, zone, resultsBase?.substringBefore("/i/"), onBack = { pop() })
                    top == "supportaccess" -> SupportAccessScreen(repo, zone, onBack = { pop() })
                    top == "support" -> CompositionLocalProvider(LocalVoice provides voice) {
                        SupportChatScreen(
                            repo,
                            appVersion = remember {
                                runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull()
                                    ?: "?"
                            },
                            lastScreen = CrashReporter.screen,
                            onBack = { pop() }
                        )
                    }
                    top == "supchat" -> SupervisorChatListScreen(repo, onOpenChat = { push("supchat/$it") }, onBack = { pop() })
                    top.startsWith("supchat/") -> SupervisorChatScreen(
                        repo,
                        zone,
                        chatId = top.removePrefix("supchat/").substringBefore("?"),
                        first = top.substringAfter("?q=", "").ifEmpty { null }?.let { java.net.URLDecoder.decode(it, "UTF-8") },
                        onOpenLead = { push("lead/$it") },
                        onOpenPerson = { push("person/$it") },
                        onBack = { pop() }
                    )
                    top == "teams" -> TeamsScreen(repo, onBack = { pop() })
                    top == "referrers" -> ReferrersScreen(
                        repo,
                        listState.lookups,
                        onOpen = { push("referrer/$it") },
                        onInbox = { push("referrals") },
                        onTop = { push("referrerstop") },
                        onImport = { push("referrerimport") },
                        onDuplicates = { push("referrerdups") },
                        onBack = { pop() }
                    )
                    top.startsWith("referrer/") -> ReferrerScreen(
                        repo,
                        top.removePrefix("referrer/").substringBefore("?"),
                        thankLead = top.substringAfter("?thank=", "").ifBlank { null },
                        lookups = listState.lookups,
                        zone = zone,
                        onOpenLead = { push("lead/$it") },
                        referBase = ReferLink.baseFromResults(resultsBase),
                        onBack = { pop() }
                    )
                    top == "referrals" -> ReferralInboxScreen(
                        repo,
                        listState.lookups,
                        zone,
                        onOpenLead = { push("lead/$it") },
                        onOpenReferrer = { push("referrer/$it") },
                        onBack = { pop() }
                    )
                    top == "referrerstop" -> TopReferrersScreen(repo, zone, onOpen = { push("referrer/$it") }, onBack = { pop() })
                    top == "referrerimport" -> ReferrerImportScreen(repo, listState.lookups, onBack = { pop() })
                    top == "referrerdups" -> ReferrerDuplicatesScreen(repo, onBack = { pop() })
                    top == "referralsettings" && canConfigCalendar -> ReferralSettingsScreen(repo, listState.lookups, onBack = { pop() })
                    top == "events" -> EventsScreen(repo, zone, listState.lookups.courses, onOpen = {
                        push("event/$it")
                    }, onNew = { push("eventedit/new") }, onCompare = { push("eventcompare") }, onBack = { pop() })
                    top == "eventcompare" -> EventCompareScreen(repo, zone, onOpen = { push("event/$it") }, onBack = { pop() })
                    top.startsWith("event/") -> EventScreen(
                        repo,
                        top.removePrefix("event/"),
                        zone,
                        listState.lookups.courses,
                        resultsBase,
                        onEdit = { push("eventedit/" + top.removePrefix("event/")) },
                        onCapture = { push("eventcapture/" + top.removePrefix("event/")) },
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top.startsWith("eventedit/") -> EventEditScreen(
                        repo,
                        top.removePrefix("eventedit/").takeIf { it != "new" },
                        listState.lookups,
                        zone,
                        onSaved = { replaceTop("event/$it") },
                        onBack = { pop() }
                    )
                    top.startsWith("eventcapture/") -> EventCaptureScreen(
                        repo,
                        top.removePrefix("eventcapture/"),
                        listState.lookups.courses,
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top == "sms" -> SmsCenterScreen(
                        repo,
                        zone,
                        draft = smsDraft,
                        onHistory = { push("smshistory") },
                        onOpenBatch = {
                            smsDraft = null
                            replaceTop("smsbatch/$it")
                        },
                        onOpenLead = { push("lead/$it") },
                        onBack = {
                            smsDraft = null
                            pop()
                        }
                    )
                    top == "emails" -> EmailCenterScreen(
                        repo,
                        institutionId,
                        draft = emailDraft,
                        onHistory = { push("emailhistory") },
                        onOpenBatch = {
                            emailDraft = null
                            replaceTop("emailbatch/$it")
                        },
                        onBack = {
                            emailDraft = null
                            pop()
                        }
                    )
                    top == "emailhistory" -> EmailHistoryScreen(repo, zone, onOpen = { push("emailbatch/$it") }, onBack = { pop() })
                    top.startsWith("emailbatch/") -> EmailBatchScreen(
                        repo,
                        zone,
                        top.removePrefix("emailbatch/"),
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top == "synchealth" -> SyncHealthScreen(repo, zone, onBack = { pop() })
                    top == "smshistory" -> SmsHistoryScreen(repo, zone, onOpen = { push("smsbatch/$it") }, onBack = { pop() })
                    top.startsWith("smsbatch/") -> SmsBatchScreen(
                        repo,
                        zone,
                        top.removePrefix("smsbatch/"),
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top == "templatereport" -> TemplateReportScreen(repo, zone, onBack = { pop() })
                    top == "feedbackreport" -> FeedbackReportScreen(
                        repo,
                        zone,
                        onOpenLead = { push("lead/$it") },
                        onSettings = if (canConfigCalendar) ({ push("feedbacksettings") }) else null,
                        onBack = { pop() }
                    )
                    top == "whatsapp" -> WhatsAppScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "templates" -> TemplatesScreen(repo, listState.lookups, onBack = { pop() })
                    top == "notnow" -> NotNowReportScreen(
                        repo,
                        zone,
                        canConfigure = canConfigCalendar,
                        onOpen = { push("lead/$it") },
                        onSettings = { push("notnowsettings") },
                        onBack = { pop() }
                    )
                    top == "notnowsettings" && canConfigCalendar -> NotNowSettingsScreen(repo, onBack = { pop() })
                    top == "calendar" && canConfigCalendar -> CalendarSettingsScreen(repo, zone, onBack = { pop() })
                    top == "admission" && canConfigCalendar -> AdmissionRulesScreen(repo, listState.lookups, onBack = { pop() })
                    top == "papers" && canConfigCalendar -> RequiredPapersScreen(repo, listState.lookups, onBack = { pop() })
                    top == "fees" && canConfigCalendar -> FeeSettingsScreen(repo, listState.lookups, onBack = { pop() })
                    top == "workflow" && canConfigCalendar -> WorkflowSettingsScreen(repo, onBack = { pop() })
                    top == "discounts" -> DiscountRequestsScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "approvals" -> ApprovalsScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "collection" -> CollectionScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "approvalflows" && canConfigCalendar -> ApprovalFlowsScreen(repo, onBack = { pop() })
                    top == "numbers" && canConfigCalendar -> NumberPatternsScreen(repo, onBack = { pop() })
                    top == "documents" && canConfigCalendar -> DocumentTemplatesScreen(repo, onBack = { pop() })
                    top == "concessions" && canConfigCalendar -> ConcessionTypesScreen(repo, onBack = { pop() })
                    top == "years" && canManageYears -> AcademicYearsScreen(repo, canCloseYears, onWaitlist = {
                        push("waitlist")
                    }, onBack = { pop() })
                    top == "waitlist" -> WaitlistScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "selection" -> SelectionScreen(
                        repo,
                        listState.lookups,
                        zone,
                        onOpenLottery = { push("lottery/$it") },
                        onOpenTest = { push("test/$it") },
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top.startsWith("lottery/") -> LotteryScreen(
                        repo,
                        listState.lookups,
                        top.removePrefix("lottery/"),
                        zone,
                        resultsBase,
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top.startsWith("test/") -> TestScreen(
                        repo,
                        listState.lookups,
                        top.removePrefix("test/"),
                        zone,
                        resultsBase,
                        onOpenLead = { push("lead/$it") },
                        onBack = { pop() }
                    )
                    top == "assignment" && canConfigAssignment -> AssignmentSettingsScreen(repo, onBack = { pop() })
                    top == "automation" && canConfigRules -> AutomationScreen(repo, zone, onBack = { pop() })
                    top == "messaging" && canConfigMessaging -> MessagingRulesScreen(repo, onBack = { pop() })
                    top == "boardsettings" && canConfigCalendar -> BoardSettingsScreen(repo, onBack = { pop() })
                    top == "visitsettings" && canConfigCalendar -> VisitSettingsScreen(repo, onBack = { pop() })
                    top == "leadcards" && canConfigCalendar -> LeadCardsSettingsScreen(
                        repo,
                        onCardDesign = { push("carddesign") },
                        onBack = { pop() }
                    )
                    top == "carddesign" && canConfigCalendar -> LeadCardDesignScreen(repo, listState.lookups, zone, onBack = {
                        list.refresh()
                        pop()
                    })
                    top == "leadfilters" -> LeadFiltersSettingsScreen(repo, onBack = { pop() })
                    top == "feedbacksettings" && canConfigCalendar ->
                        ApplicantFeedbackSettingsScreen(repo, onOpenLead = { push("lead/$it") }, onBack = { pop() })
                    top == "scoring" && canConfigCalendar -> ScoringScreen(repo, onBack = { pop() })
                    top == "sla" && (canConfigAssignment || canConfigCalendar) ->
                        SlaScreen(repo, canSpeed = canConfigAssignment, canQuiet = canConfigCalendar, onBack = { pop() })
                    top == "bank" && canBank -> BankScreen(repo, listState.lookups, onOpenLead = { push("lead/$it") }, onBack = { pop() })
                    top == "export" && canExport -> ExportScreen(repo, listState.lookups, zone, onBack = { pop() })
                    top == "visits" -> TodayVisitsScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
                    top == "handovers" -> HandoversScreen(repo, zone, onOpen = { push("handover/$it") }, onBack = { pop() })
                    top.startsWith("handover/") -> CompositionLocalProvider(LocalVoice provides voice) {
                        HandoverScreen(
                            repo = repo,
                            id = top.removePrefix("handover/"),
                            zone = zone,
                            onOpenLead = { leadId, dial -> if (dial) callLead(leadId) else push("lead/$leadId") },
                            onBack = { pop() }
                        )
                    }
                    top == "givemany" -> if (giveIds.isEmpty()) {
                        LaunchedEffect(Unit) { pop() }
                    } else {
                        CompositionLocalProvider(LocalVoice provides voice) {
                            GiveToScreen(
                                repo = repo,
                                leadIds = giveIds,
                                leadName = giveName,
                                zone = zone,
                                onDone = {
                                    list.refresh()
                                    pop()
                                },
                                onBack = { pop() }
                            )
                        }
                    }
                    top.startsWith("give/") -> CompositionLocalProvider(LocalVoice provides voice) {
                        GiveToScreen(
                            repo = repo,
                            leadIds = listOf(top.removePrefix("give/")),
                            leadName = giveName,
                            zone = zone,
                            onDone = {
                                list.refresh()
                                pop()
                            },
                            onBack = { pop() }
                        )
                    }
                    top.startsWith("lead/") || top.startsWith("leaddial/") -> {
                        val id = top.substringAfter("/").substringBefore("?")
                        val starred = listState.rows.firstOrNull { it.id == id }?.starred ?: false
                        val page: LeadPageViewModel = viewModel(key = "lead-$id", factory = LeadPageViewModel.factory(repo, id, starred))
                        CompositionLocalProvider(LocalVoice provides voice) {
                            LeadPageScreen(
                                vm = page,
                                lookups = listState.lookups,
                                zone = zone,
                                onEdit = { push("edit/$id") },
                                onOpenLead = { push("lead/$it") },
                                verifyBase = resultsBase?.let { it.substringBefore("/i/") + "/v/" },
                                onMerge = if (canMerge) {
                                    { group ->
                                        mergeLeads = group
                                        push("merge")
                                    }
                                } else {
                                    null
                                },
                                onGiveTo = if (canHandOver) {
                                    { name ->
                                        giveName = name
                                        push("give/$id")
                                    }
                                } else {
                                    null
                                },
                                canBank = canBank,
                                autoDial = top.startsWith("leaddial/"),
                                startNotNow = top.endsWith("?notnow"),
                                handovers = { leadId -> LeadHandoverCard(repo, leadId, zone, onOpen = { push("handover/$it") }) },
                                referrer = { leadId ->
                                    LeadReferrerLine(repo, leadId, onOpenReferrer = { push("referrer/$it") })
                                    SelfServiceCard(repo, leadId, zone, SelfLink.base(resultsBase))
                                },
                                contact = { l, leading ->
                                    ContactBar(repo, l, zone, "$institutionId:${me.orEmpty()}", onLogged = {
                                        page.refresh()
                                    }, leading = leading)
                                },
                                onBack = {
                                    list.refresh()
                                    pop()
                                }
                            )
                        }
                    }
                    top == "drafts" -> DraftsScreen(
                        hook = draftHook,
                        zone = zone,
                        onContinue = { push("draft/$it") },
                        onDiscarded = { undoDraft = it },
                        onBack = { pop() },
                        onImport = if (canAdd) {
                            { push("importnums/calls") }
                        } else {
                            null
                        }
                    )
                    top.startsWith("importnums/") -> {
                        val below = stack.getOrNull(stack.size - 2).orEmpty()
                        val fromForm = below == "edit/new" || below.startsWith("draft/")
                        fun keep(picks: List<LeadDraft>) {
                            draftHook?.let { h -> runCatching { h.store.addNumbers(h.userId, h.institutionId, picks) } }
                        }
                        ImportNumbersScreen(
                            repo = repo,
                            zone = zone,
                            startTab = top.removePrefix("importnums/"),
                            onBack = { pop() },
                            onOpenLead = { push("lead/$it") },
                            onDrafts = { picks ->
                                keep(picks)
                                Toast.makeText(context, context.getString(S.string.phn_kept, picks.size), Toast.LENGTH_SHORT).show()
                                pop()
                            },
                            onMakeLeads = { picks ->
                                val first = picks.firstOrNull()
                                if (fromForm && first != null) {
                                    // the first fills the open form; the rest wait in the drafts
                                    formPick = first
                                    keep(picks.drop(1))
                                    pop()
                                } else if (first != null) {
                                    keep(picks)
                                    val id = draftHook?.let { h ->
                                        h.store.list(h.userId, h.institutionId).firstOrNull { it.form.phone == first.form.phone }?.id
                                    }
                                    if (id != null) replaceTop("draft/$id") else pop()
                                }
                                if (picks.size > 1) {
                                    Toast.makeText(
                                        context,
                                        context.getString(S.string.phn_rest_kept, picks.size - 1),
                                        Toast.LENGTH_LONG
                                    ).show()
                                }
                            }
                        )
                    }
                    top.startsWith("edit/") || top.startsWith("draft/") -> {
                        val draftId = top.removePrefix("draft/").takeIf { top.startsWith("draft/") }
                        val id = top.removePrefix("edit/").takeIf { draftId == null && it != "new" }
                        val edit: LeadEditViewModel = viewModel(
                            key = "edit-$top-${stack.size}",
                            factory = LeadEditViewModel.factory(repo, id, null, draftHook, draftId)
                        )
                        formPick?.let { pick ->
                            LaunchedEffect(pick) {
                                if (edit.state.value.form.phone.isBlank()) {
                                    edit.applyPick(pick)
                                } else {
                                    draftHook?.let { h -> runCatching { h.store.addNumbers(h.userId, h.institutionId, listOf(pick)) } }
                                }
                                formPick = null
                            }
                        }
                        LeadEditScreen(
                            vm = edit,
                            isNew = id == null,
                            onImport = if (id == null) {
                                { tab -> push("importnums/$tab") }
                            } else {
                                null
                            },
                            onSaved = { saved ->
                                list.refresh()
                                // "Save lead" replaces the form with the new lead's page; an edit goes back
                                if (id == null) replaceTop("lead/$saved") else pop()
                            },
                            onOpenLead = { other -> replaceTop("lead/$other") },
                            onBack = { pop() },
                            onContinueDraft = { replaceTop("draft/$it") },
                            onDiscarded = { d ->
                                undoDraft = d
                                pop()
                            }
                        )
                    }

                    // a page this person may not open (any more), never an empty screen
                    else -> AtScreen(stringResource(S.string.page_closed_title), onBack = { pop() }) {
                        EmptyState(stringResource(S.string.page_closed_title), body = stringResource(S.string.page_closed_body))
                    }
                }
            }
            undoDraft?.let { d ->
                LaunchedEffect(d.id) {
                    delay(6000)
                    undoDraft = null
                }
                Surface(
                    color = MaterialTheme.colorScheme.inverseSurface,
                    modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                ) {
                    Row(Modifier.safeDrawingPadding().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stringResource(S.string.draft_discarded),
                            color = MaterialTheme.colorScheme.inverseOnSurface,
                            modifier = Modifier.weight(1f)
                        )
                        TextButton(onClick = {
                            draftHook?.let { h -> h.store.put(h.userId, h.institutionId, d) }
                            undoDraft = null
                        }) { Text(stringResource(S.string.calls_undo)) }
                    }
                }
            }
        }
        CompositionLocalProvider(LocalVoice provides voice) {
            QuickCallHost(
                quickCall,
                listState.lookups,
                zone,
                onOpenLead = { push("lead/$it") },
                onSaved = {
                    list.refresh()
                    boardTick++
                }
            )
        }
        // the tab bar shows only on the list itself (the Leads tab of Home)
        if (bottomBar != null && stack.size == 1 && (top == "list" || top == "students")) bottomBar()
    }
}
