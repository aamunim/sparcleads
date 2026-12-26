package com.sparcleads.atracker

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.sparcleads.atracker.core.data.CallSync
import com.sparcleads.atracker.core.data.CrashReporter
import com.sparcleads.atracker.core.data.DraftStore
import com.sparcleads.atracker.core.data.HomeCache
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.ListDesignPrefs
import com.sparcleads.atracker.core.data.LocalePrefs
import com.sparcleads.atracker.core.data.NotificationRepository
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.data.ThemePrefs
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BootStatus
import com.sparcleads.atracker.core.model.BrandingForm
import com.sparcleads.atracker.core.model.CreditStatus
import com.sparcleads.atracker.core.model.DueCall
import com.sparcleads.atracker.core.model.DueCalls
import com.sparcleads.atracker.core.model.HomeSnapshot
import com.sparcleads.atracker.core.model.HomeSummary
import com.sparcleads.atracker.core.model.NoticeRoute
import com.sparcleads.atracker.core.model.OpenNudge
import com.sparcleads.atracker.core.model.ReportSummary
import com.sparcleads.atracker.core.model.SettingsList
import com.sparcleads.atracker.core.model.StudentsSummary
import com.sparcleads.atracker.core.model.SyncNudge
import com.sparcleads.atracker.core.model.TodayVisit
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtBottomBar
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.NavTab
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.feature.leads.ChanceTodayCard
import com.sparcleads.atracker.feature.leads.EventTodayCard
import com.sparcleads.atracker.feature.leads.LeadsRoot
import com.sparcleads.atracker.feature.leads.MyQuietHoursScreen
import com.sparcleads.atracker.feature.leads.SettingsListsScreen
import com.sparcleads.atracker.feature.leads.SupervisorHomeCard
import com.sparcleads.atracker.feature.leads.WaHomeCard
import com.sparcleads.atracker.feature.leads.WhatsAppReturn
import com.sparcleads.atracker.feature.notifications.InboxScreen
import com.sparcleads.atracker.feature.notifications.InboxViewModel
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/** Home until the Stage 4 Home screen: opens the leads, the inbox and the language screen. */
@Composable
fun HomeScreen(
    status: BootStatus.Active,
    notifications: NotificationRepository,
    security: SecurityRepository,
    leads: LeadRepository,
    tenant: TenantRepository,
    me: String?,
    callSync: CallSync,
    openLead: String?,
    onLeadOpened: () -> Unit,
    setupChecklist: suspend () -> Result<Pair<Int, Int>>,
    onSwitch: () -> Unit,
    onEnterInstitution: (String) -> Unit,
    onSignOut: () -> Unit,
    onLanguageSaved: (language: String?, digits: String?) -> Unit,
    /** A new institution created on this phone: its type step comes before Home (D291). */
    typeStep: Boolean = false,
    onTypeStepDone: () -> Unit = {}
) {
    val context = LocalContext.current
    var languageOpen by rememberSaveable { mutableStateOf(false) }
    var appearanceOpen by rememberSaveable { mutableStateOf(false) }
    // "profile", "password", "security" or "delete" (More → account, §1.20)
    var accountOpen by rememberSaveable { mutableStateOf<String?>(null) }
    var myProfile by remember { mutableStateOf<com.sparcleads.atracker.core.model.MyProfile?>(null) }
    var myPhoto by remember { mutableStateOf<androidx.compose.ui.graphics.ImageBitmap?>(null) }
    var twoStepOn by remember { mutableStateOf<Boolean?>(null) }
    // More tools (D227, D265): "pushcheck", "quiet", "pushhealth", "whatsnew", "optouts", "forminbox" or "speed"
    var toolOpen by rememberSaveable { mutableStateOf<String?>(null) }
    var formHeld by remember { mutableStateOf<Int?>(null) }
    var flags by remember { mutableStateOf<Map<String, Boolean>>(emptyMap()) }
    var whatsNew by remember { mutableStateOf<com.sparcleads.atracker.core.model.WhatsNewEntry?>(null) }
    var whatsNewSheet by rememberSaveable { mutableStateOf(false) }
    val listDesign by ListDesignPrefs.design(context).collectAsState()
    val toolScope = rememberCoroutineScope()
    var inboxOpen by rememberSaveable { mutableStateOf(false) }
    var leadsOpen by rememberSaveable { mutableStateOf(false) }
    var callsOpen by rememberSaveable { mutableStateOf(false) }
    var leadStart by rememberSaveable { mutableStateOf<String?>(null) }
    var callSyncOpen by rememberSaveable { mutableStateOf(false) }
    var listsOpen by rememberSaveable { mutableStateOf(false) }
    var membersOpen by rememberSaveable { mutableStateOf(false) }
    var hubOpen by rememberSaveable { mutableStateOf(false) }
    var instOpen by rememberSaveable { mutableStateOf<String?>(null) }
    var listStart by rememberSaveable { mutableStateOf<String?>(null) }
    var tab by rememberSaveable { mutableStateOf("home") }
    var due by remember { mutableStateOf<DueCalls?>(null) }
    var visits by remember { mutableStateOf<List<TodayVisit>?>(null) }
    var callSyncOn by remember { mutableStateOf(false) }
    var supervisorOn by remember { mutableStateOf(false) }
    var supportUnread by remember { mutableStateOf(0) }
    var supportBanner by remember { mutableStateOf<com.sparcleads.atracker.core.model.SupportBanner?>(null) }
    var planWarn by remember { mutableStateOf(false) }
    var announcements by remember { mutableStateOf<List<com.sparcleads.atracker.core.model.Announcement>>(emptyList()) }
    val annScope = rememberCoroutineScope()
    // back from a call whose screen was lost on the way (D276): a call from a lead page opens that lead,
    // a call from the Leads list opens the list (D281); either one asks for the result there
    androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_START) {
        annScope.launch {
            kotlinx.coroutines.delay(800)
            val p = com.sparcleads.atracker.core.data.PendingCallStore.get(context) ?: return@launch
            if (!p.ready(System.currentTimeMillis()) || leadsOpen || callsOpen || leadStart != null) return@launch
            if (p.source != com.sparcleads.atracker.core.model.PendingCall.SOURCE_LIST) {
                leadStart = "lead/${p.leadId}"
            } else if (tab != "leads") {
                // the Leads list itself asks for the result
                leadStart = "list"
            }
        }
    }
    var openTick by rememberSaveable { mutableIntStateOf(0) }

    // where a notice leads ([NoticeRoute]), over whatever is open now
    fun openPlace(place: String) {
        languageOpen = false
        appearanceOpen = false
        accountOpen = null
        toolOpen = null
        inboxOpen = false
        callSyncOpen = false
        membersOpen = false
        listsOpen = false
        val own =
            place in setOf(NoticeRoute.CALL_SYNC, NoticeRoute.FORM_INBOX, NoticeRoute.EXPORTS, NoticeRoute.SECURITY, NoticeRoute.MEMBERS)
        if (own) {
            leadStart = null
            leadsOpen = false
            callsOpen = false
        }
        when (place) {
            NoticeRoute.CALL_SYNC -> callSyncOpen = true
            NoticeRoute.FORM_INBOX -> toolOpen = place
            NoticeRoute.SECURITY -> accountOpen = place
            NoticeRoute.EXPORTS -> instOpen = place
            NoticeRoute.MEMBERS -> membersOpen = true
            else -> {
                openTick++
                leadStart = place
            }
        }
    }
    LaunchedEffect(openLead) {
        if (openLead != null) {
            openPlace(openLead)
            onLeadOpened()
        }
    }
    var allowed by remember { mutableStateOf(Push.permissionGranted(context)) }
    var unread by remember { mutableIntStateOf(0) }
    var setup by remember { mutableStateOf<Pair<Int, Int>?>(null) }
    var chooseType by remember { mutableStateOf(false) }
    var typesOpen by rememberSaveable { mutableStateOf<String?>(null) }
    var askedThisSession by rememberSaveable { mutableStateOf(false) }
    var showDisclosure by remember { mutableStateOf(false) }
    val institutionId = status.bootstrap.institution.id
    // "Unsaved leads (N)" (§2.55); counted again each time Home shows
    val homeContext = LocalContext.current
    val draftCount = remember(me, institutionId, leadsOpen, callsOpen, leadStart, tab) {
        me?.let { runCatching { DraftStore(homeContext).list(it, institutionId).size }.getOrDefault(0) } ?: 0
    }

    val askPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        allowed = granted && Push.permissionGranted(context)
    }
    fun turnOn() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !allowed && !askedThisSession) {
            askedThisSession = true
            askPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            context.startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            )
        }
    }

    // Each time an institution opens: report this phone, read the unread count, and explain
    // before asking for permission (Play's prominent disclosure, §1.7 §1.1 item 7).
    // Report this session (§1.26 §5); a session ended elsewhere signs out here too.
    LaunchedEffect(institutionId) {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val label = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
        security.reportSession(label, info.versionName ?: "").onSuccess { revoked -> if (revoked) onSignOut() }
    }

    // help tours and practice mode (D245): the bundle and the practice state per institution
    var helpBundle by remember(institutionId) { mutableStateOf<com.sparcleads.atracker.core.model.HelpBundle?>(null) }
    var practice by remember(institutionId) { mutableStateOf<com.sparcleads.atracker.core.model.PracticeStatus?>(null) }
    var tourClosed by remember(institutionId) { mutableStateOf(false) }
    LaunchedEffect(institutionId) {
        leads.helpBundle(BuildConfig.VERSION_CODE).onSuccess { helpBundle = it }
        leads.practiceStatus().onSuccess { p ->
            practice = p
            // the first time in practice: my sample leads
            if (p.inPractice && p.myLeads == 0) leads.practiceSeedMine(false).onSuccess { practice = p.copy(myLeads = it) }
        }
    }
    val leavePractice: () -> Unit = { practice?.liveId?.let(onEnterInstitution) }

    TrackAppTime(institutionId, leads)
    WhatsAppReturn(institutionId, leads)

    // Call log sync runs on every app open while it is on (§5.3 automatic sync)
    LaunchedEffect(institutionId) {
        if (callSync.state().enabled) {
            CallSyncWorker.schedule(context)
            CallSyncWorker.runNow(context)
        }
    }

    // Home's numbers: calls due and today's campus visits, read again each time Home shows
    var studentsTab by remember(institutionId) { mutableStateOf(false) }
    var students by remember(institutionId) { mutableStateOf<StudentsSummary?>(null) }
    var discounts by remember(institutionId) { mutableIntStateOf(0) }
    var approvals by remember(institutionId) { mutableIntStateOf(0) }
    var canSms by remember(institutionId) { mutableStateOf(false) }
    var canEmailMany by remember(institutionId) { mutableStateOf(false) }
    var today by remember(institutionId) { mutableStateOf<HomeSummary?>(null) }
    var month by remember(institutionId) { mutableStateOf<ReportSummary?>(null) }
    var credits by remember(institutionId) { mutableStateOf<CreditStatus?>(null) }
    var greet by remember(institutionId) { mutableStateOf(true) }
    var nudge by remember(institutionId) { mutableStateOf<OpenNudge?>(null) }
    // the Play-store update card (§9.3, D298): an app too old for notifications
    var versionPolicy by remember { mutableStateOf<com.sparcleads.atracker.core.model.VersionPolicy?>(null) }
    var updateLater by remember { mutableStateOf(StoreUpdatePrefs.laterFor(context)) }
    LaunchedEffect(Unit) { tenant.versionPolicy().onSuccess { versionPolicy = it } }
    var nudgeDialog by remember { mutableStateOf<SyncNudge?>(null) }
    var syncReady by remember { mutableStateOf(true) }
    var syncCheck by remember { mutableIntStateOf(0) }
    val onHome = tab == "home" && !leadsOpen && !callsOpen && leadStart == null && !inboxOpen && !hubOpen && !callSyncOpen &&
        typesOpen == null && instOpen == null
    // call sync reminders and "Sync required" (§5.3 5.9)
    LaunchedEffect(institutionId, onHome, syncCheck) {
        if (onHome) {
            leads.myOpenNudge().onSuccess { n ->
                nudge = n
                n.nudge?.takeIf { !it.seen }?.let {
                    nudgeDialog = it
                    leads.nudgeSeen(it.id)
                }
            }
            syncReady = callSync.permissionGranted() && callSync.state().enabled
        }
    }
    // Home opens with what it showed last time on this phone, then refreshes (D224)
    val homeCache = remember { HomeCache(homeContext) }
    var refreshedAt by remember(institutionId) { mutableStateOf<Long?>(null) }
    var fromCache by remember(institutionId) { mutableStateOf(false) }
    LaunchedEffect(institutionId, me) {
        val snap = me?.let { homeCache.read(it, institutionId) } ?: return@LaunchedEffect
        if (refreshedAt != null) return@LaunchedEffect
        if (due == null) due = snap.due
        if (visits == null) visits = snap.visits
        if (students == null) {
            studentsTab = snap.studentsTab
            students = snap.students
        }
        if (discounts == 0) discounts = snap.discounts
        if (approvals == 0) approvals = snap.approvals
        if (!canSms) canSms = snap.canSms
        if (today == null) today = snap.today
        if (month == null) month = snap.month
        if (credits == null) credits = snap.credits
        greet = snap.greeting
        if (!supervisorOn) supervisorOn = snap.supervisorOn
        if (unread == 0) unread = snap.unread
        fromCache = true
    }
    // Every Home card loads at the same time and shows as soon as its own answer comes (D223);
    // one after the other this was about 15 round trips before the last card filled in.
    LaunchedEffect(institutionId, onHome) {
        if (!onHome) return@LaunchedEffect
        coroutineScope {
            launch { leads.dueCalls(all = false).onSuccess { due = it } }
            launch { leads.todayVisits().onSuccess { visits = it } }
            launch {
                studentsTab = leads.canSeeStudents().getOrDefault(false)
                if (studentsTab) leads.studentsSummary(null).onSuccess { students = it }
            }
            launch { leads.discountsToAnswer().onSuccess { discounts = it } }
            launch { leads.approvalsToAnswer().onSuccess { approvals = it } }
            launch { canSms = leads.smsCanSend().getOrDefault(false) }
            launch { canEmailMany = leads.emailBulkCan().getOrDefault(false) }
            launch { callSyncOn = callSync.state().enabled }
            launch { supervisorOn = leads.supervisorHome().getOrNull()?.on == true }
            launch { supportUnread = leads.supportUnread().getOrDefault(0) }
            launch { supportBanner = leads.supportBanner().getOrNull() }
            launch { planWarn = leads.planStatus().getOrNull()?.meters?.any { it.level == "full" } == true }
            launch {
                announcements = leads.announcements(
                    runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull()
                ).getOrDefault(emptyList())
            }
            launch { leads.settings().onSuccess { greet = BrandingForm.from(it["branding"]?.first).homeGreeting } }
            launch { leads.homeSummary().onSuccess { today = it } }
            launch { leads.creditStatus().onSuccess { credits = it.takeIf { c -> c.enabled } } }
            // the "This month" card (§4.2 5.3), when the person may see reports and it is switched on
            launch {
                val cfg = leads.reportsCfg().getOrNull()
                if (cfg != null && cfg.canSee && cfg.homeCard) {
                    val zone = runCatching { ZoneId.of(status.bootstrap.institution.timeZone) }.getOrDefault(ZoneId.of("Asia/Dhaka"))
                    val d = LocalDate.now(zone)
                    leads.leadReport(d.withDayOfMonth(1).toString(), d.toString()).onSuccess { month = it.summary }
                } else {
                    month = null
                }
            }
        }
        refreshedAt = System.currentTimeMillis()
        me?.let { id ->
            homeCache.write(
                id,
                institutionId,
                HomeSnapshot(
                    savedAt = refreshedAt ?: 0L,
                    due = due,
                    visits = visits,
                    studentsTab = studentsTab,
                    students = students,
                    discounts = discounts,
                    approvals = approvals,
                    canSms = canSms,
                    today = today,
                    month = month,
                    credits = credits,
                    supervisorOn = supervisorOn,
                    unread = unread,
                    greeting = greet
                )
            )
        }
    }

    // The owner's "Get set up · X of N" card (§1.30.5)
    LaunchedEffect(institutionId, typesOpen) {
        if (status.bootstrap.roleKey == "owner" && typesOpen == null) {
            setup = setupChecklist().getOrNull()
            // no level yet: ask for the type on Home (D225)
            chooseType = tenant.types().getOrNull()?.levels?.isEmpty() == true
        }
    }

    LaunchedEffect(institutionId, allowed) {
        // the badge first; the push check-in and crash upload run alongside it (D223)
        launch { unread = notifications.unreadCounts().getOrNull()?.current ?: 0 }
        launch { runCatching { Push.checkIn(context, notifications) } }
        launch { CrashReporter.sendPending(context, leads) }
        if (!allowed && !askedThisSession && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) showDisclosure = true
    }

    if (showDisclosure) {
        AlertDialog(
            onDismissRequest = { showDisclosure = false },
            title = { Text(stringResource(S.string.push_disclosure_title)) },
            text = { Text(stringResource(S.string.push_disclosure_body)) },
            confirmButton = {
                TextButton(onClick = {
                    showDisclosure = false
                    turnOn()
                }) { Text(stringResource(S.string.push_allow)) }
            },
            dismissButton = {
                TextButton(onClick = {
                    showDisclosure = false
                    askedThisSession = true
                }) { Text(stringResource(S.string.push_not_now)) }
            }
        )
    }

    if (languageOpen) {
        LanguageScreen(
            language = LocalePrefs.language(context),
            digits = LocalePrefs.digits(context),
            onSave = onLanguageSaved,
            onBack = { languageOpen = false }
        )
        return
    }

    LaunchedEffect(Unit) {
        // the newest What's new entry this version has, once (§9.1)
        leads.whatsNewNext(BuildConfig.VERSION_CODE).onSuccess { e ->
            whatsNew = e
            if (e != null) whatsNewSheet = true
        }
        leads.featureFlags().onSuccess { flags = it }
    }
    LaunchedEffect(tab, accountOpen, toolOpen) {
        if (tab == "more" && accountOpen == null && toolOpen == null) {
            security.profile().onSuccess { p ->
                myProfile = p
                p.listDesign?.let { ListDesignPrefs.save(context, it) }
                val path = p.avatarUrl
                if (path == null) {
                    myPhoto = null
                } else {
                    security.photo(path).onSuccess { bytes ->
                        myPhoto = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
                    }
                }
            }
            security.verifiedAuthenticator().onSuccess { twoStepOn = it != null }
            leads.formHeldCount().onSuccess { formHeld = it }
        }
    }
    toolOpen?.let { which ->
        val back = { toolOpen = null }
        when (which) {
            "pushcheck" -> PushCheckScreen(notifications, tenant, onBack = back)
            "quiet" -> MyQuietHoursScreen(notifications, isOwner = status.bootstrap.roleKey == "owner", onBack = back)
            "pushhealth" -> PushHealthScreen(notifications, roleName = { roleLabel(it) }, onBack = back)
            "whatsnew" -> WhatsNewScreen(leads, onBack = {
                whatsNew = null
                back()
            })
            "optouts" -> OptOutsScreen(
                leads,
                canExport =
                "*" in status.bootstrap.permissions || "data.export" in status.bootstrap.permissions,
                onOpenLead = { id ->
                    toolOpen = null
                    leadStart = "lead/$id"
                },
                onBack = back
            )
            "help" -> HelpScreen(
                leads,
                practice,
                onEnterPractice = onEnterInstitution,
                onLeavePractice = leavePractice,
                onPracticeReset = {
                    toolScope.launch {
                        leads.practiceSeedMine(true)
                        leads.practiceStatus().onSuccess { practice = it }
                        android.widget.Toast.makeText(
                            context,
                            context.getString(S.string.pr_reset_done),
                            android.widget.Toast.LENGTH_SHORT
                        ).show()
                    }
                },
                onBack = back,
                onResetAll = status.bootstrap.permissions.let { p ->
                    if (practice?.inPractice == true && ("*" in p || "practice.reset_all" in p)) {
                        { leads.practiceResetAll() }
                    } else {
                        null
                    }
                }
            )
            "forminbox" -> {
                val p = status.bootstrap.permissions
                FormInboxScreen(leads, canBlock = "*" in p || "forms.block" in p, onBack = {
                    formHeld = null
                    back()
                })
            }
            else -> SpeedCheckScreen(leads, notifications, me, onBack = back)
        }
        return
    }
    if (whatsNewSheet) {
        whatsNew?.let { e ->
            WhatsNewSheet(
                e,
                onGotIt = {
                    whatsNewSheet = false
                    whatsNew = null
                    toolScope.launch { leads.markSeen("whats_new:" + e.key) }
                },
                onSeeAll = {
                    whatsNewSheet = false
                    toolOpen = "whatsnew"
                }
            )
        }
    }
    accountOpen?.let { which ->
        val back = { accountOpen = null }
        val roleName = roleLabel(status.bootstrap.roleKey)
        when (which) {
            "profile" -> MyProfileScreen(
                security,
                role = roleName,
                institution = status.bootstrap.institution.name,
                onPassword = { accountOpen = "password" },
                onSecurity = { accountOpen = "security" },
                onBack = back
            )
            "password" -> ChangeMyPasswordScreen(
                security,
                email = myProfile?.email,
                avoid = listOf(
                    myProfile?.fullName,
                    myProfile?.phone,
                    myProfile?.email?.substringBefore('@'),
                    status.bootstrap.institution.name
                ),
                onBack = back
            )
            "security" -> SecurityScreen(security, status.bootstrap.institution.name, onSignedOutEverywhere = onSignOut, onBack = back)
            "applock" -> AppLockSettingsScreen(security, onBack = back)
            else -> DeleteAccountScreen(security, myProfile?.email, onDeleted = onSignOut, onBack = back)
        }
        return
    }

    if (appearanceOpen) {
        BackHandler { appearanceOpen = false }
        val mode by ThemePrefs.mode(context).collectAsState()
        AppearanceScreen(mode, onPick = { ThemePrefs.save(context, it) }, onBack = { appearanceOpen = false })
        return
    }

    if (membersOpen) {
        val p = status.bootstrap.permissions
        MembersScreen(
            tenant,
            canInvite = status.bootstrap.institution.writable && ("*" in p || "members.invite" in p),
            onBack = { membersOpen = false },
            canSeeSecurity = "*" in p || "security.view_staff" in p,
            canSignOut = "*" in p || "security.sign_out_others" in p,
            canReset = "*" in p || "security.reset_2fa" in p,
            canSeeTraining = "*" in p || "training.view" in p,
            canScope = status.bootstrap.institution.writable && ("*" in p || "users.manage" in p)
        )
        return
    }

    if (listsOpen) {
        SettingsListsScreen(leads, onBack = {
            listsOpen = false
            listStart = null
        }, start = SettingsList.entries.firstOrNull { it.table == listStart })
        return
    }

    if (callSyncOpen) {
        CallSyncScreen(callSync, onBack = { callSyncOpen = false })
        return
    }
    if (nudge?.required == true && !syncReady) {
        SyncRequiredScreen(onSetUp = { callSyncOpen = true }, onCheck = { syncCheck++ }, onSignOut = onSignOut)
        return
    }
    nudgeDialog?.let { n ->
        AlertDialog(
            onDismissRequest = { nudgeDialog = null },
            title = { Text(stringResource(nudgeTitle(n.reason))) },
            text = { Text(n.message ?: stringResource(S.string.sh_nudge_body)) },
            confirmButton = {
                TextButton(onClick = {
                    nudgeDialog = null
                    callSyncOpen = true
                }) { Text(stringResource(S.string.sh_set_up_now)) }
            },
            dismissButton = { TextButton(onClick = { nudgeDialog = null }) { Text(stringResource(S.string.sh_later)) } }
        )
    }

    val permissions = status.bootstrap.permissions
    val leadsArea: @Composable (String, (@Composable () -> Unit)?, () -> Unit) -> Unit = { start, bar, exit ->
        LeadsRoot(
            repo = leads,
            institutionId = institutionId,
            me = me,
            timeZone = status.bootstrap.institution.timeZone,
            canAdd = status.bootstrap.institution.writable && ("*" in permissions || "leads.create" in permissions),
            canSeeOthers = "*" in permissions || "leads.view_all" in permissions || "leads.view_team" in permissions,
            canMerge = status.bootstrap.institution.writable && ("*" in permissions || "leads.merge" in permissions),
            canHandOver = status.bootstrap.institution.writable,
            canImport = status.bootstrap.institution.writable && ("*" in permissions || "import.run" in permissions),
            canExport = "*" in permissions || "leads.export" in permissions,
            canBank = status.bootstrap.institution.writable && ("*" in permissions || "bank.manage" in permissions),
            canConfigAssignment = status.bootstrap.institution.writable && ("*" in permissions || "config.assignment" in permissions),
            canConfigCalendar = status.bootstrap.institution.writable && ("*" in permissions || "settings.manage" in permissions),
            canSeeConfig = "*" in permissions || "settings.manage" in permissions,
            canConfigRules = status.bootstrap.institution.writable &&
                ("*" in permissions || "config.rules" in permissions || "settings.manage" in permissions),
            canConfigMessaging = status.bootstrap.institution.writable && ("*" in permissions || "config.messaging" in permissions),
            canManageYears = status.bootstrap.institution.writable && ("*" in permissions || "year.manage" in permissions),
            canCloseYears = "*" in permissions || "year.close" in permissions,
            resultsBase = BuildConfig.WEB_HOST.takeIf { it.isNotEmpty() && it != "join.invalid" }
                ?.let { "https://$it/i/${status.bootstrap.institution.slug}/results/" },
            canRestore = "*" in permissions || "leads.delete" in permissions,
            canSeeChanges = "*" in permissions || "leads.view_all" in permissions || "settings.manage" in permissions ||
                "leads.view_team" in permissions,
            canUndoMerge = status.bootstrap.institution.writable && (
                "*" in permissions || "settings.manage" in permissions ||
                    ("leads.edit_all" in permissions && "leads.merge" in permissions)
                ),
            start = start,
            openTick = openTick,
            bottomBar = bar,
            onExit = exit
        )
    }

    if (leadsOpen || callsOpen || leadStart != null) {
        leadsArea(leadStart ?: if (callsOpen) "calls" else "list", null) {
            leadsOpen = false
            callsOpen = false
            leadStart = null
        }
        return
    }

    if (inboxOpen) {
        val inbox: InboxViewModel = viewModel(key = "inbox-$institutionId", factory = InboxViewModel.factory(notifications))
        InboxScreen(
            vm = inbox,
            notificationsAllowed = allowed,
            onTurnOn = ::turnOn,
            onOpen = { n ->
                NoticeRoute.destination(n.data)?.let { dest ->
                    unread = inbox.state.value.counts.current
                    openPlace(dest)
                }
            },
            onBack = {
                inboxOpen = false
                unread = inbox.state.value.counts.current
            }
        )
        return
    }

    if (typeStep && status.bootstrap.roleKey == "owner") {
        InstitutionTypesScreen(
            tenant,
            startPicking = true,
            firstRun = true,
            onStructure = { types -> applyStructureFor(leads, types) },
            onBack = onTypeStepDone
        )
        return
    }

    typesOpen?.let { mode ->
        InstitutionTypesScreen(tenant, startPicking = mode == "pick", onBack = { typesOpen = null })
        return
    }

    instOpen?.let { screen ->
        val back = { instOpen = null }
        val p = status.bootstrap.permissions
        when (screen) {
            "instprofile" -> InstitutionProfileScreen(leads, onBranding = { instOpen = "branding" }, onBack = back)
            "branches" -> BranchesScreen(leads, canModules = "*" in p || "config.modules" in p, onBack = back)
            "branding" -> BrandingScreen(leads, institutionId, status.bootstrap.institution.name, onBack = back)
            "terms" -> TermsScreen(leads, onBack = back)
            "modules" -> ModulesScreen(leads, onBack = back)
            "fields" -> FieldsScreen(leads, onBack = back)
            "blocklist" -> BlockListScreen(leads, onBack = back)
            "forms" -> FormsScreen(leads, onBack = back)
            "helpsettings" -> HelpSettingsScreen(leads, onBack = back)
            "dataclosing" -> DataClosingScreen(leads, security, onSecurity = {
                instOpen = null
                hubOpen = false
                accountOpen = "security"
            }, onBack = back)
            else -> SecurityPolicyScreen(leads, tenant, onBack = back)
        }
        return
    }

    // a tile of Settings, from its own page or from the search in More
    fun openSetting(key: String) {
        when {
            key == "members" -> membersOpen = true
            key == "language" -> languageOpen = true
            key == "callsync" -> callSyncOpen = true
            key == "types" -> typesOpen = "list"
            key.startsWith("list:") -> {
                listStart = key.removePrefix("list:")
                listsOpen = true
            }
            key == "notnow" -> leadStart = "notnowsettings"
            key in INSTITUTION_TILES || key in FORMS_TILES -> instOpen = key
            else -> leadStart = key
        }
    }

    if (hubOpen) {
        SettingsHubScreen(
            status.bootstrap.permissions,
            status.bootstrap.institution.writable,
            onOpen = { openSetting(it) },
            onBack = { hubOpen = false }
        )
        return
    }

    // the Home tour, once per version (§1.32.3)
    if (tab == "home" && !tourClosed && !whatsNewSheet) {
        helpBundle?.tourFor("home")?.let { t ->
            TourSheet(t) {
                tourClosed = true
                helpBundle = helpBundle?.let { b -> b.copy(seen = b.seen + t.seenKey) }
                toolScope.launch { leads.markTourSeen(t.key, t.version) }
            }
        }
    }
    val institution = status.bootstrap.institution
    val perms = status.bootstrap.permissions
    val tabs = listOf(
        NavTab("home", stringResource(S.string.tab_home), AtIcons.House),
        NavTab("leads", stringResource(S.string.tab_leads), AtIcons.Users)
    ) + (if (studentsTab) listOf(NavTab("students", stringResource(S.string.tab_students), AtIcons.GraduationCap)) else emptyList()) +
        listOf(
            NavTab(
                "more",
                stringResource(S.string.tab_more),
                AtIcons.LayoutGrid,
                badge = unread.takeIf { it > 0 }?.let {
                    if (it >
                        99
                    ) {
                        "99+"
                    } else {
                        "$it"
                    }
                }
            )
        )
    val bottomBar: @Composable () -> Unit = { AtBottomBar(tabs, tab, onSelect = { tab = it }) }
    if (tab == "leads") {
        leadsArea("list", bottomBar) { tab = "home" }
        return
    }
    if (tab == "students" && studentsTab) {
        leadsArea("students", bottomBar) { tab = "home" }
        return
    }
    val role = roleLabel(status.bootstrap.roleKey)
    // notices go under the header, inside the scrolling page (D223)
    val banners: @Composable ColumnScope.() -> Unit = {
        practice?.takeIf { it.inPractice }?.let { p -> PracticeBanner(p, onLeave = leavePractice) }
        supportBanner?.let { b ->
            Banner(
                stringResource(
                    if (b.access == "fix") S.string.sa_banner_fix else S.string.sa_banner_view,
                    b.by ?: "—"
                ),
                At.colors.danger,
                Modifier
                    .clickable(enabled = b.canEnd) { leadStart = "supportaccess" },
                icon = AtIcons.ShieldCheck
            )
        }
        if (tab == "home") {
            val bangla = java.util.Locale.getDefault().language == "bn"
            announcements.forEach { a ->
                Column {
                    Banner(
                        a.body(bangla),
                        when (a.severity) {
                            "critical" -> At.colors.danger
                            "warning" -> At.colors.warn
                            else -> At.colors.info
                        },
                        icon = if (a.severity == "info") AtIcons.Info else AtIcons.TriangleAlert,
                        title = a.title(bangla),
                        action = a.buttonLabel?.takeIf { a.appRoute != null || a.webUrl != null },
                        onAction = {
                            a.appRoute?.let { openPlace(it) }
                                ?: a.webUrl?.let { url -> context.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))) }
                        }
                    )
                    if (a.canDismiss) {
                        TextButton(
                            onClick = {
                                announcements = announcements - a
                                annScope.launch { leads.announcementDismiss(a.id) }
                            },
                            modifier = Modifier.align(Alignment.End)
                        ) { Text(stringResource(S.string.ann_dismiss)) }
                    }
                }
            }
            if (com.sparcleads.atracker.core.model.StoreUpdate.showOnHome(BuildConfig.VERSION_CODE, versionPolicy, updateLater)) {
                StoreUpdateCard(
                    BuildConfig.VERSION_NAME,
                    onOpen = { openPlayStore(context, versionPolicy?.androidPackage) },
                    onLater = {
                        versionPolicy?.minPushVersionCode?.let { m ->
                            StoreUpdatePrefs.setLater(context, m)
                            updateLater = m
                        }
                    }
                )
            }
            if (planWarn) {
                Banner(
                    stringResource(S.string.plan_warn),
                    At.colors.warn,
                    Modifier.clickable { leadStart = "plan" },
                    icon = AtIcons.TriangleAlert
                )
            }
            nudge?.nudge?.let { n ->
                Banner(
                    stringResource(nudgeTitle(n.reason)),
                    At.colors.warn,
                    Modifier.clickable { callSyncOpen = true },
                    icon = AtIcons.PhoneCall
                )
            }
        }
    }
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (tab == "more") {
                MoreScreen(
                    MoreData(
                        institution = institution.name,
                        role = role,
                        unread = unread,
                        drafts = draftCount,
                        canSwitch = status.canSwitch,
                        callSyncOn = callSyncOn,
                        supervisorOn = supervisorOn,
                        supportUnread = supportUnread,
                        canSeePlan = "*" in perms || "settings.manage" in perms || "billing.view" in perms,
                        isOwner = status.bootstrap.roleKey == "owner",
                        personName = myProfile?.fullName,
                        photo = myPhoto,
                        email = myProfile?.email,
                        twoStepOn = twoStepOn,
                        version = BuildConfig.VERSION_NAME,
                        canBank = institution.writable && ("*" in perms || "bank.manage" in perms),
                        canSeeChanges =
                        "*" in perms || "leads.view_all" in perms || "settings.manage" in perms || "leads.view_team" in perms,
                        canRestore = "*" in perms || "leads.delete" in perms,
                        discounts = discounts.takeIf {
                            it > 0 || "*" in perms || "discounts.approve" in perms || "discounts.approve_limited" in perms
                        },
                        approvals = approvals,
                        canSendSms = canSms,
                        canEmailMany = canEmailMany,
                        canSeeActivity = "*" in perms || "settings.manage" in perms || "leads.view_all" in perms ||
                            "leads.view_team" in perms,
                        canSeeContribution = "*" in perms || "settings.manage" in perms || "leads.view_all" in perms ||
                            "reports.view_all" in perms,
                        canSeeReferrals = "*" in perms || "settings.manage" in perms || "referrals.view" in perms ||
                            "referrals.manage" in perms,
                        canSeeEvents = "*" in perms || "settings.manage" in perms || "events.manage" in perms ||
                            "events.capture" in perms || "events.report" in perms,
                        formHeld = formHeld,
                        canSeeOptOuts = "*" in perms || "consent.view" in perms,
                        canSeePushHealth = "*" in perms || "settings.manage" in perms || "users.manage" in perms,
                        listDesign = listDesign,
                        whatsNewUnseen = whatsNew != null,
                        speedCheck = flags["speed_check"] == true,
                        permissions = perms,
                        writable = institution.writable
                    ),
                    banners = banners,
                    onOpen = { key ->
                        if (key.startsWith("set:")) {
                            openSetting(key.removePrefix("set:"))
                            return@MoreScreen
                        }
                        when (key) {
                            "inbox" -> inboxOpen = true
                            "settings" -> hubOpen = true
                            "callsync" -> callSyncOpen = true
                            "language" -> languageOpen = true
                            "appearance" -> appearanceOpen = true
                            "switch" -> onSwitch()
                            "signout" -> onSignOut()
                            "profile", "password", "security", "applock" -> accountOpen = key
                            "deleteaccount" -> accountOpen = "delete"
                            "pushcheck", "quiet", "pushhealth", "whatsnew", "optouts", "forminbox", "speed", "help" -> toolOpen = key
                            "listdesign:new", "listdesign:classic" -> {
                                val d = key.substringAfter(':')
                                ListDesignPrefs.save(context, d)
                                toolScope.launch { leads.setListDesign(d) }
                            }
                            "privacy" -> privacyUrl()?.let { url ->
                                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))) }
                            }
                            else -> leadStart = key
                        }
                    }
                )
            } else {
                val zone = runCatching { ZoneId.of(institution.timeZone) }.getOrDefault(ZoneId.of("Asia/Dhaka"))
                HomeDashboard(
                    HomeData(
                        institution = institution.name,
                        subtitle = role,
                        greeting = greeting(zone, greet),
                        unread = unread,
                        readOnly = !institution.writable,
                        setup = setup,
                        drafts = draftCount,
                        callsDue = due?.let { it.today + it.late },
                        overdue = due?.late,
                        visits = visits?.map { v -> homeVisit(v, zone) },
                        calls = due?.rows?.map { d -> homeCall(d, zone) },
                        canAdd = institution.writable && ("*" in perms || "leads.create" in perms),
                        students = students?.takeIf { studentsTab }?.let { HomeStudents(it.students, it.newMonth, it.noSection) },
                        today = today,
                        month = month,
                        credits = credits,
                        loading = refreshedAt == null && !fromCache,
                        chooseType = chooseType && institution.writable,
                        freshness = when {
                            refreshedAt != null -> stringResource(S.string.home_fresh_now)
                            fromCache -> stringResource(S.string.home_fresh_cached)
                            else -> null
                        }
                    ),
                    onBell = { inboxOpen = true },
                    onOpenLead = { leadStart = "lead/$it" },
                    onCalls = { callsOpen = true },
                    onVisits = { leadStart = "visits" },
                    onSetup = { hubOpen = true },
                    onDrafts = { leadStart = "drafts" },
                    onChooseType = { typesOpen = "pick" },
                    onAdd = { leadStart = "edit/new" },
                    onStudents = { tab = "students" },
                    onReports = { leadStart = "reports" },
                    onActivity = { leadStart = "activity" },
                    onLeaderboard = { leadStart = "leaderboard" },
                    aiToday = {
                        EventTodayCard(leads, zone) { leadStart = it }
                        SupervisorHomeCard(leads, onOpen = { leadStart = it }, onOpenLead = { leadStart = "lead/$it" })
                        ChanceTodayCard(leads, onOpen = { leadStart = "lead/$it" })
                        WaHomeCard(leads, zone, onReport = { leadStart = "reports" })
                    },
                    banners = banners
                )
            }
        }
        bottomBar()
    }
}

@Composable
private fun greeting(zone: ZoneId, hello: Boolean): String {
    val now = ZonedDateTime.now(zone)
    val day = now.format(DateTimeFormatter.ofPattern("EEE d MMM", LocalConfiguration.current.locales[0]))
    if (!hello) return day
    val words = stringResource(
        when (now.hour) {
            in 4..11 -> S.string.home_greet_morning
            in 12..16 -> S.string.home_greet_afternoon
            else -> S.string.home_greet_evening
        }
    )
    return "$words · $day"
}

@Composable
private fun roleLabel(key: String): String = when (key) {
    "owner" -> stringResource(S.string.role_owner)
    "admin" -> stringResource(S.string.role_admin)
    "manager" -> stringResource(S.string.role_manager)
    "team_leader" -> stringResource(S.string.role_team_leader)
    "counsellor" -> stringResource(S.string.role_counsellor)
    "accounts" -> stringResource(S.string.role_accounts)
    "viewer" -> stringResource(S.string.role_viewer)
    else -> key.replace('_', ' ').replaceFirstChar { it.uppercase() }
}

@Composable
private fun homeCall(d: DueCall, zone: ZoneId): HomeCall {
    val locale = LocalConfiguration.current.locales[0]
    val at = runCatching { OffsetDateTime.parse(d.dueAt).atZoneSameInstant(zone) }.getOrNull()
    val today = LocalDate.now(zone)
    val time = when {
        at == null -> ""
        at.toLocalDate() == today -> at.format(DateTimeFormatter.ofPattern("h:mm a", locale))
        else -> at.format(DateTimeFormatter.ofPattern("d MMM", locale))
    }
    return HomeCall(
        d.leadId,
        d.name,
        listOfNotNull(
            d.note?.takeIf {
                it.isNotBlank()
            },
            d.purpose?.takeIf { it.isNotBlank() }
        ).firstOrNull() ?: d.phone.orEmpty(),
        time,
        d.late,
        d.rating
    )
}

@Composable
private fun homeVisit(v: TodayVisit, zone: ZoneId): HomeVisit {
    val locale = LocalConfiguration.current.locales[0]
    val at = v.at?.let { runCatching { OffsetDateTime.parse(it).atZoneSameInstant(zone) }.getOrNull() }
    return HomeVisit(
        v.leadId,
        v.name,
        at?.format(DateTimeFormatter.ofPattern("h:mm", locale)) ?: "–",
        at?.format(DateTimeFormatter.ofPattern("a", locale)).orEmpty(),
        v.note,
        v.late
    )
}

private fun nudgeTitle(reason: String) = when (reason) {
    "sync_off" -> S.string.sh_n_sync_off
    "permission_off" -> S.string.sh_n_permission
    "error" -> S.string.sh_n_error
    "late" -> S.string.sh_n_late
    else -> S.string.sh_n_turn_on
}

/** While an Owner has made call sync required and it is not on, the app shows only this (§5.3 5.9). */
@Composable
private fun SyncRequiredScreen(onSetUp: () -> Unit, onCheck: () -> Unit, onSignOut: () -> Unit) {
    val c = At.colors
    AtScreen(stringResource(S.string.sh_n_turn_on)) {
        Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(stringResource(S.string.sh_required_body), style = At.type.body, color = c.textBody)
            Button(onClick = onSetUp, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.sh_set_up_now)) }
            TextButton(onClick = onCheck) { Text(stringResource(S.string.sh_check_again)) }
            TextButton(onClick = onSignOut) { Text(stringResource(S.string.sh_sign_out)) }
        }
    }
}

/** The platform's privacy page (§1.7 §1.10); null in a build without a web address. */
internal fun privacyUrl(): String? = BuildConfig.WEB_HOST.takeIf { it.isNotEmpty() && it != "join.invalid" }?.let { "https://$it/privacy" }
