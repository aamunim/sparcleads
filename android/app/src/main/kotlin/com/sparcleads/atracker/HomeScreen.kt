package com.sparcleads.atracker

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.sparcleads.atracker.core.data.CallSync
import com.sparcleads.atracker.core.data.DraftStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.LocalePrefs
import com.sparcleads.atracker.core.data.NotificationRepository
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BootStatus
import com.sparcleads.atracker.core.model.NoticeRoute
import com.sparcleads.atracker.feature.leads.LeadsRoot
import com.sparcleads.atracker.feature.leads.SettingsListsScreen
import com.sparcleads.atracker.feature.notifications.InboxScreen
import com.sparcleads.atracker.feature.notifications.InboxViewModel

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
    onSignOut: () -> Unit,
    onLanguageSaved: (language: String?, digits: String?) -> Unit
) {
    val context = LocalContext.current
    var languageOpen by rememberSaveable { mutableStateOf(false) }
    var inboxOpen by rememberSaveable { mutableStateOf(false) }
    var leadsOpen by rememberSaveable { mutableStateOf(false) }
    var callsOpen by rememberSaveable { mutableStateOf(false) }
    var leadStart by rememberSaveable { mutableStateOf<String?>(null) }
    var callSyncOpen by rememberSaveable { mutableStateOf(false) }
    var listsOpen by rememberSaveable { mutableStateOf(false) }
    var membersOpen by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(openLead) {
        if (openLead != null) {
            // a destination from a notice: "lead/<id>", "handover/<id>" or "handovers"
            leadStart = openLead
            onLeadOpened()
        }
    }
    var allowed by remember { mutableStateOf(Push.permissionGranted(context)) }
    var unread by remember { mutableIntStateOf(0) }
    var setup by remember { mutableStateOf<Pair<Int, Int>?>(null) }
    var askedThisSession by rememberSaveable { mutableStateOf(false) }
    var showDisclosure by remember { mutableStateOf(false) }
    val institutionId = status.bootstrap.institution.id
    // "Unsaved leads (N)" (§2.55); counted again each time Home shows
    val homeContext = LocalContext.current
    val draftCount = remember(me, institutionId, leadsOpen, callsOpen, leadStart) {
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

    // Call log sync runs on every app open while it is on (§5.3 automatic sync)
    LaunchedEffect(institutionId) {
        if (callSync.state().enabled) {
            CallSyncWorker.schedule(context)
            CallSyncWorker.runNow(context)
        }
    }

    // The owner's "Get set up · X of N" card (§1.30.5)
    LaunchedEffect(institutionId) {
        if (status.bootstrap.roleKey == "owner") setup = setupChecklist().getOrNull()
    }

    LaunchedEffect(institutionId, allowed) {
        runCatching { Push.checkIn(context, notifications) }
        unread = notifications.unreadCounts().getOrNull()?.current ?: 0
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

    if (membersOpen) {
        val p = status.bootstrap.permissions
        MembersScreen(tenant, canInvite = status.bootstrap.institution.writable && ("*" in p || "members.invite" in p), onBack = {
            membersOpen =
                false
        })
        return
    }

    if (listsOpen) {
        SettingsListsScreen(leads, onBack = { listsOpen = false })
        return
    }

    if (callSyncOpen) {
        CallSyncScreen(callSync, onBack = { callSyncOpen = false })
        return
    }

    if (leadsOpen || callsOpen || leadStart != null) {
        val permissions = status.bootstrap.permissions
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
            canRestore = "*" in permissions || "leads.delete" in permissions,
            canSeeChanges = "*" in permissions || "leads.view_all" in permissions || "settings.manage" in permissions ||
                "leads.view_team" in permissions,
            start = leadStart ?: if (callsOpen) "calls" else "list",
            onExit = {
                leadsOpen = false
                callsOpen = false
                leadStart = null
            }
        )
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
                    inboxOpen = false
                    leadStart = dest
                }
            },
            onBack = {
                inboxOpen = false
                unread = inbox.state.value.counts.current
            }
        )
        return
    }

    val institution = status.bootstrap.institution
    Surface(modifier = Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier.safeDrawingPadding().padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (!institution.writable) {
                Text(
                    stringResource(S.string.home_read_only_banner, institution.name),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodyMedium
                )
            }
            Text(institution.name, style = MaterialTheme.typography.headlineSmall)
            Text(stringResource(S.string.home_role, status.bootstrap.roleKey), style = MaterialTheme.typography.bodyMedium)
            setup?.let { (done, total) ->
                if (total > 0 && done < total) {
                    Text(stringResource(S.string.setup_card, done, total), style = MaterialTheme.typography.titleSmall)
                }
            }
            Button(onClick = { leadsOpen = true }) { Text(stringResource(S.string.home_leads)) }
            OutlinedButton(onClick = { callsOpen = true }) { Text(stringResource(S.string.home_next_calls)) }
            OutlinedButton(onClick = { leadStart = "visits" }) { Text(stringResource(S.string.visits_today)) }
            OutlinedButton(onClick = { inboxOpen = true }) { Text(stringResource(S.string.home_notifications, unread)) }
            OutlinedButton(onClick = { callSyncOpen = true }) { Text(stringResource(S.string.callsync_title)) }
            val perms = status.bootstrap.permissions
            if ("*" in perms || "members.invite" in perms || "users.manage" in perms || "members.deactivate" in perms) {
                OutlinedButton(onClick = { membersOpen = true }) { Text(stringResource(S.string.home_members)) }
            }
            if (institution.writable && ("*" in perms || "import.run" in perms)) {
                OutlinedButton(onClick = { leadStart = "import" }) { Text(stringResource(S.string.imp_title)) }
            }
            if ("*" in perms || "leads.view_all" in perms || "settings.manage" in perms || "leads.view_team" in perms) {
                OutlinedButton(onClick = { leadStart = "changes" }) { Text(stringResource(S.string.chg_title)) }
            }
            if ("*" in perms || "leads.delete" in perms) {
                OutlinedButton(onClick = { leadStart = "deleted" }) { Text(stringResource(S.string.trash_title)) }
            }
            if (institution.writable && ("*" in perms || "config.assignment" in perms)) {
                OutlinedButton(onClick = { leadStart = "assignment" }) { Text(stringResource(S.string.asg_title)) }
            }
            if (institution.writable && ("*" in perms || "bank.manage" in perms)) {
                OutlinedButton(onClick = { leadStart = "bank" }) { Text(stringResource(S.string.bank_title_home)) }
            }
            if (draftCount > 0) {
                OutlinedButton(onClick = { leadStart = "drafts" }) { Text(stringResource(S.string.draft_chip, draftCount)) }
            }
            OutlinedButton(onClick = { leadStart = "whatsapp" }) { Text(stringResource(S.string.wa_calls_title)) }
            OutlinedButton(onClick = { leadStart = "templates" }) { Text(stringResource(S.string.tpl_title)) }
            OutlinedButton(onClick = { leadStart = "notnow" }) { Text(stringResource(S.string.nn_report_title)) }
            if ("*" in perms || "leads.export" in perms) {
                OutlinedButton(onClick = { leadStart = "export" }) { Text(stringResource(S.string.exp_title)) }
            }
            if (institution.writable && ("*" in perms || "settings.manage" in perms)) {
                OutlinedButton(onClick = { listsOpen = true }) { Text(stringResource(S.string.home_settings)) }
                OutlinedButton(onClick = { leadStart = "calendar" }) { Text(stringResource(S.string.cal_title)) }
            }
            OutlinedButton(onClick = { languageOpen = true }) { Text(stringResource(S.string.home_language)) }
            Text(stringResource(S.string.home_next_steps), style = MaterialTheme.typography.bodyMedium)
            if (status.canSwitch) TextButton(onClick = onSwitch) { Text(stringResource(S.string.switcher_switch)) }
            TextButton(onClick = onSignOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
    }
}
