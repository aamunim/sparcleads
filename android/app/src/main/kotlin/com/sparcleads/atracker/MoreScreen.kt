package com.sparcleads.atracker

import android.content.res.Configuration
import android.content.res.Resources
import androidx.activity.compose.BackHandler
import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AccountRules
import com.sparcleads.atracker.core.model.SettingsHub
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.Tone
import java.util.Locale

/** What the More tab may show; built from the user's permissions. */
data class MoreData(
    val institution: String,
    val role: String,
    val unread: Int,
    val drafts: Int,
    val canSwitch: Boolean,
    val callSyncOn: Boolean,
    val canBank: Boolean,
    val canSeeChanges: Boolean,
    val canRestore: Boolean,
    /** Discount requests the person could answer (§3.9 7.5); null hides the row. */
    val discounts: Int? = null,
    /** Approval requests waiting for this person (§3.14). */
    val approvals: Int = 0,
    /** Admins and Team Leads: the Team activity row (§4.1). */
    val canSeeActivity: Boolean = false,
    /** Admins and people who see every lead: Admission contribution (§4.3). */
    val canSeeContribution: Boolean = false,
    /** The Supervisor module is on (§7.3). */
    val supervisorOn: Boolean = false,
    /** SMS is on and this person may send (§5.2 8.5). */
    val canSendSms: Boolean = false,
    val canEmailMany: Boolean = false,
    /** Referrers and the referral inbox (§6.1 12.1). */
    val canSeeReferrals: Boolean = false,
    val canSeeEvents: Boolean = false,
    /** Messages from support I have not read (§8.1). */
    val supportUnread: Int = 0,
    /** billing.view or settings.manage: the Plan and usage row (§8.5.2). */
    val canSeePlan: Boolean = false,
    /** The Super Admin answers support access requests (§8.4.6). */
    val isOwner: Boolean = false,
    /** My name and sign-in email for the profile card (§1.20 item 2); null while loading. */
    val personName: String? = null,
    val photo: androidx.compose.ui.graphics.ImageBitmap? = null,
    val email: String? = null,
    /** Two-step sign-in is on; null while unknown (no pill then). */
    val twoStepOn: Boolean? = null,
    /** "1.4.0", shown in the footer. */
    val version: String = "",
    /** Held form entries (D227); null hides the Form inbox row (no forms.review). */
    val formHeld: Int? = null,
    /** consent.view: the Opted out row. */
    val canSeeOptOuts: Boolean = false,
    /** settings.manage or users.manage: the Push health row. */
    val canSeePushHealth: Boolean = false,
    /** "new" or "classic". */
    val listDesign: String = "new",
    /** A What's new entry I have not seen. */
    val whatsNewUnseen: Boolean = false,
    /** The platform turned on the Speed check for this institution. */
    val speedCheck: Boolean = false,
    /** For the search: which tiles of Settings this person may open. */
    val permissions: Collection<String> = emptyList(),
    val writable: Boolean = true
)

/** One row of More: its texts can be searched, [key] is what [MoreScreen]'s onOpen gets. */
private class MoreRow(
    val key: String,
    val title: String,
    val subtitle: String?,
    val icon: ImageVector,
    val tone: Tone,
    val badge: String? = null,
    val trailing: @Composable (() -> Unit)? = null,
    /** The English texts too, so "report" finds a row of the Bangla app. */
    val english: String = "",
    /** Drawn in place of a plain row. */
    val custom: @Composable (() -> Unit)? = null
)

/** The app's texts in English, whatever language is on. */
@Composable
private fun englishTexts(): Resources {
    val context = LocalContext.current
    val current = LocalConfiguration.current
    return remember(context, current) {
        val config = Configuration(current).apply { setLocale(Locale.ENGLISH) }
        context.createConfigurationContext(config).resources
    }
}

@Composable
private fun row(
    key: String,
    @StringRes titleId: Int,
    @StringRes subId: Int?,
    icon: ImageVector,
    tone: Tone,
    title: String = stringResource(titleId),
    badge: String? = null,
    trailing: @Composable (() -> Unit)? = null,
    custom: @Composable (() -> Unit)? = null
): MoreRow {
    val en = englishTexts()
    val english = listOfNotNull(titleId, subId).joinToString(" ") { en.getString(it) }
    return MoreRow(key, title, subId?.let { stringResource(it) }, icon, tone, badge, trailing, english, custom)
}

/** More (mockup #8): a search box, quick tiles, then tools, reports and account rows. Keys are opened by [onOpen]. */
@Composable
fun MoreScreen(
    data: MoreData,
    onOpen: (String) -> Unit,
    modifier: Modifier = Modifier,
    startQuery: String = "",
    banners: @Composable ColumnScope.() -> Unit = {}
) {
    val c = At.colors
    var query by rememberSaveable { mutableStateOf(startQuery) }
    BackHandler(enabled = query.isNotEmpty()) { query = "" }
    Column(modifier.fillMaxSize().background(c.background)) {
        AtTopBar(stringResource(S.string.tab_more), statusBarPadding = true)
        AtSearchField(
            query,
            { query = it.take(40) },
            stringResource(S.string.more_search),
            Modifier.padding(start = AtSpace.screen, end = AtSpace.screen, top = 10.dp).border(1.dp, c.outline, AtShape.control)
        )
        if (query.isBlank()) MoreBody(data, onOpen, banners) else MoreResults(data, query, onOpen)
    }
}

/** What the search box found, in More and in Settings; only what this person may open. */
@Composable
private fun MoreResults(data: MoreData, query: String, onOpen: (String) -> Unit) {
    val leads = leadRows(data) + quickRows()
    val reports = reportRows(data)
    val account = profileRows(data) + accountRows(data, onOpen)
    // a tile of Settings that opens the same page as a row above is not listed twice; "notnow" is a report here, a list there
    val listed = (leads + reports + account).map { it.key }.toSet() - "notnow"
    val en = englishTexts()
    val settings = SettingsHub.visible(data.permissions, data.writable).filter { it.key !in listed }.map { t ->
        val (title, desc) = tileText(t.key)
        MoreRow(
            "set:${t.key}",
            stringResource(title),
            stringResource(desc),
            AtIcons.Settings,
            At.colors.neutral,
            english = "${en.getString(title)} ${en.getString(desc)}"
        )
    }
    val groups = listOf(
        S.string.more_leads_tools to leads,
        S.string.more_reports to reports,
        S.string.more_account to account,
        S.string.more_settings to settings
    ).map { (title, list) ->
        title to list.filter { SettingsHub.matches(query, it.title, "${it.subtitle.orEmpty()} ${it.english}") }
    }.filter { it.second.isNotEmpty() }
    Column(
        Modifier
            .fillMaxSize()
            .imePadding()
            .verticalScroll(rememberScrollState())
            .padding(PaddingValues(start = AtSpace.screen, end = AtSpace.screen, top = 12.dp, bottom = 24.dp)),
        verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
    ) {
        if (groups.isEmpty()) EmptyState(stringResource(S.string.more_nothing), icon = AtIcons.Search)
        groups.forEach { (title, list) -> MoreGroup(title, list, onOpen) }
    }
}

@Composable
private fun MoreGroup(@StringRes title: Int, rows: List<MoreRow>, onOpen: (String) -> Unit) {
    CapText(stringResource(title), Modifier.padding(start = 4.dp, top = 4.dp))
    RowGroup(
        rows = rows.map<MoreRow, @Composable () -> Unit> { r ->
            r.custom ?: {
                NavRow(
                    r.title,
                    subtitle = r.subtitle,
                    badge = r.badge,
                    icon = r.icon,
                    tone = r.tone,
                    trailing = r.trailing,
                    onClick = { onOpen(r.key) }
                )
            }
        }
    )
}

/** The tiles and buttons above the lists, as rows for the search. */
@Composable
private fun quickRows(): List<MoreRow> = listOf(
    row("inbox", S.string.more_alerts, null, AtIcons.Bell, At.colors.info),
    row("templates", S.string.more_templates, S.string.hub_templates_d, AtIcons.MessageSquare, At.colors.info)
)

@Composable
private fun profileRows(data: MoreData): List<MoreRow> {
    val c = At.colors
    return listOfNotNull(
        row("profile", S.string.acc_profile_title, S.string.acc_profile_sub, AtIcons.User, c.info),
        row("password", S.string.acc_password, null, AtIcons.KeyRound, c.info),
        if (data.canSwitch) row("switch", S.string.acc_switch, S.string.more_switch_sub, AtIcons.Landmark, c.info) else null,
        row("privacy", S.string.acc_privacy, null, AtIcons.FileText, c.neutral),
        row("deleteaccount", S.string.acc_delete_link, null, AtIcons.Trash2, c.danger)
    )
}

@Composable
private fun leadRows(data: MoreData): List<MoreRow> {
    val c = At.colors
    val held = data.formHeld ?: 0
    return listOfNotNull(
        if (data.canSeeActivity) row("synchealth", S.string.sh_title, S.string.sh_more_sub, AtIcons.RefreshCw, c.teal) else null,
        if (data.canSeeReferrals) row("referrers", S.string.ref_title, S.string.ref_more_sub, AtIcons.Handshake, c.ok) else null,
        if (data.canSeeEvents) row("events", S.string.ev_more, null, AtIcons.CalendarDays, c.teal) else null,
        if (data.canSendSms) row("sms", S.string.smsc_title, S.string.smsc_more_sub, AtIcons.MessageSquare, c.info) else null,
        if (data.canEmailMany) row("emails", S.string.emc_title, S.string.emc_more_sub, AtIcons.Mail, c.teal) else null,
        row("visits", S.string.visits_today, S.string.more_visits_sub, AtIcons.MapPin, c.teal),
        row(
            "approvals",
            S.string.appr_title,
            S.string.appr_more_sub,
            AtIcons.ShieldCheck,
            c.warn,
            badge = data.approvals.takeIf { it > 0 }?.toString()
        ),
        data.discounts?.let { n ->
            row(
                "discounts",
                S.string.dq_title,
                S.string.more_discounts_sub,
                AtIcons.Banknote,
                c.warn,
                badge = n.takeIf { it > 0 }?.toString()
            )
        },
        row("handovers", S.string.more_handovers, S.string.more_handovers_sub, AtIcons.Handshake, c.info),
        if (data.canBank) row("bank", S.string.bank_title_home, S.string.more_bank_sub, AtIcons.Landmark, c.warn) else null,
        if (data.drafts > 0) {
            row(
                "drafts",
                S.string.draft_chip,
                S.string.more_drafts_sub,
                AtIcons.FileText,
                c.warn,
                title = stringResource(S.string.draft_chip, data.drafts)
            )
        } else {
            null
        },
        if (data.canRestore) row("deleted", S.string.trash_title, S.string.more_trash_sub, AtIcons.Trash2, c.neutral) else null,
        if (data.formHeld != null) {
            row(
                "forminbox",
                S.string.mt_form_title,
                S.string.mt_form_more_sub,
                AtIcons.Shield,
                c.danger,
                trailing = if (held > 0) {
                    { Pill(stringResource(S.string.mt_form_waiting, held), c.danger) }
                } else {
                    null
                }
            )
        } else {
            null
        },
        if (data.canSeeOptOuts) row("optouts", S.string.mt_opt_title, S.string.mt_opt_more_sub, AtIcons.Ban, c.neutral) else null
    )
}

@Composable
private fun reportRows(data: MoreData): List<MoreRow> {
    val c = At.colors
    return listOfNotNull(
        row("reports", S.string.rep_title, S.string.more_reports_sub, AtIcons.ChartColumn, c.info),
        if (data.supervisorOn) row("supervisor", S.string.sup_title, S.string.more_supervisor_sub, AtIcons.ListChecks, c.ai) else null,
        row("leaderboard", S.string.cr_board_title, S.string.more_board_sub, AtIcons.ChartColumn, c.ai),
        row("scorecard", S.string.sc_title, S.string.more_scorecard_sub, AtIcons.ListChecks, c.ok),
        if (data.canSeeContribution) row("contribution", S.string.con_title, S.string.more_contrib_sub, AtIcons.Users, c.warn) else null,
        if (data.canSeeActivity) row("activity", S.string.act_title, S.string.hub_activity_d, AtIcons.Users, c.sky) else null,
        row("notnow", S.string.nn_report_title, S.string.more_nn_sub, AtIcons.ChartColumn, c.ai),
        row("whatsapp", S.string.wa_calls_title, S.string.more_wa_sub, AtIcons.MessageCircle, c.whatsapp),
        if (data.canSeePlan) row("plan", S.string.plan_title, S.string.more_plan_sub, AtIcons.ChartColumn, c.info) else null,
        if (data.isOwner) row("supportaccess", S.string.sa_title, S.string.more_sa_sub, AtIcons.ShieldCheck, c.warn) else null,
        if (data.canSeeChanges) row("changes", S.string.chg_title, S.string.more_changes_sub, AtIcons.History, c.sky) else null
    )
}

@Composable
private fun accountRows(data: MoreData, onOpen: (String) -> Unit): List<MoreRow> {
    val c = At.colors
    return listOfNotNull(
        row("settings", S.string.more_settings, S.string.more_settings_sub, AtIcons.Settings, c.neutral),
        if (data.canSeePushHealth) row("pushhealth", S.string.mt_health_title, S.string.mt_health_more_sub, AtIcons.Bell, c.warn) else null,
        row(
            "security",
            S.string.acc_security,
            S.string.acc_security_more_sub,
            AtIcons.ShieldCheck,
            c.ok,
            trailing = data.twoStepOn?.let { on ->
                { Pill(stringResource(if (on) S.string.acc_2fa_pill_on else S.string.acc_2fa_pill_off), if (on) c.ok else c.warn) }
            }
        ),
        row("applock", S.string.alock_settings_title, S.string.alock_settings_sub, AtIcons.Lock, c.ok),
        row(
            "callsync",
            S.string.callsync_title,
            S.string.more_callsync_sub,
            AtIcons.Smartphone,
            c.ok,
            trailing = if (data.callSyncOn) {
                { Pill(stringResource(S.string.more_on), c.ok) }
            } else {
                null
            }
        ),
        row(
            "language",
            S.string.home_language,
            S.string.more_language_sub,
            AtIcons.Languages,
            c.neutral,
            title = stringResource(S.string.home_language) + " · ভাষা"
        ),
        row("appearance", S.string.theme_title, S.string.theme_more_sub, if (c.isDark) AtIcons.Moon else AtIcons.Sun, c.ai),
        row("listdesign", S.string.mt_design_title, S.string.mt_design_sub, AtIcons.LayoutGrid, c.neutral, custom = {
            ListDesignRow(data.listDesign) { onOpen("listdesign:$it") }
        }),
        row("help", S.string.help_title, S.string.help_more_sub, AtIcons.CircleHelp, c.info),
        row(
            "whatsnew",
            S.string.mt_new_title,
            S.string.mt_new_more_sub,
            AtIcons.Sparkles,
            c.ai,
            trailing = if (data.whatsNewUnseen) {
                { Pill(stringResource(S.string.mt_new_pill), c.info) }
            } else {
                null
            }
        ),
        row(
            "support",
            S.string.support_title,
            S.string.more_support_sub,
            AtIcons.MessageCircle,
            c.info,
            trailing = if (data.supportUnread > 0) {
                { Pill(if (data.supportUnread > 99) "99+" else "${data.supportUnread}", c.badge) }
            } else {
                null
            }
        ),
        row("pushcheck", S.string.mt_check_title, S.string.mt_check_more_sub, AtIcons.Bell, c.ok),
        row("quiet", S.string.mq_title, S.string.mq_more_sub, AtIcons.Moon, c.info),
        if (data.speedCheck) row("speed", S.string.mt_speed_title, S.string.mt_speed_more_sub, AtIcons.Timer, c.warn) else null,
        row("signout", S.string.auth_sign_out, S.string.more_sign_out_sub, AtIcons.LogOut, c.danger)
    )
}

@Composable
private fun ListDesignRow(design: String, onSelect: (String) -> Unit) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Column(Modifier.weight(1f)) {
            Text(stringResource(S.string.mt_design_title), style = At.type.name, color = c.text)
            Text(stringResource(S.string.mt_design_sub), style = At.type.caption, color = c.textMuted)
        }
        Segmented(
            listOf("new" to stringResource(S.string.mt_design_new), "classic" to stringResource(S.string.mt_design_classic)),
            design,
            onSelect = onSelect,
            modifier = Modifier.width(176.dp)
        )
    }
}

@Composable
private fun MoreBody(data: MoreData, onOpen: (String) -> Unit, banners: @Composable ColumnScope.() -> Unit) {
    val c = At.colors
    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(PaddingValues(start = AtSpace.screen, end = AtSpace.screen, top = 12.dp, bottom = 24.dp)),
        verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
    ) {
        banners()
        AtCard {
            Row(
                Modifier.fillMaxWidth().clip(AtShape.tile).clickable(role = Role.Button) { onOpen("profile") },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Avatar(AccountRules.initials(data.personName, data.email), 48, data.photo)
                Column(Modifier.weight(1f)) {
                    Text(
                        data.personName?.takeIf { it.isNotBlank() } ?: stringResource(S.string.acc_no_name),
                        style = At.type.heading,
                        color = c.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (!data.email.isNullOrBlank()) {
                        Text(data.email, style = At.type.bodySmall, color = c.textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                Pill(data.role, c.info)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AtButton(
                    stringResource(S.string.acc_profile_short),
                    { onOpen("profile") },
                    Modifier.weight(1f),
                    kind = ButtonKind.Outline,
                    icon = AtIcons.User,
                    compact = true
                )
                AtButton(
                    stringResource(S.string.acc_password_short),
                    { onOpen("password") },
                    Modifier.weight(1f),
                    kind = ButtonKind.Outline,
                    icon = AtIcons.KeyRound,
                    compact = true
                )
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(AtShape.tile)
                    .background(c.surfaceMuted)
                    .let { if (data.canSwitch) it.clickable(role = Role.Button) { onOpen("switch") } else it }
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(Modifier.size(30.dp).clip(AtShape.control).background(c.primary), contentAlignment = Alignment.Center) {
                    Text(initials(data.institution), style = At.type.caption.copy(fontWeight = FontWeight.Bold), color = c.onPrimary)
                }
                Text(
                    data.institution,
                    style = At.type.body,
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (data.canSwitch) {
                    Text(stringResource(S.string.acc_switch), style = At.type.label.copy(fontSize = 14.sp), color = c.primary)
                }
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            QuickTile(AtIcons.Bell, stringResource(S.string.more_alerts), Modifier.weight(1f), badge = data.unread) { onOpen("inbox") }
            QuickTile(AtIcons.MessageCircle, stringResource(S.string.more_whatsapp), Modifier.weight(1f), tint = c.whatsapp.fg) {
                onOpen("whatsapp")
            }
            QuickTile(AtIcons.MessageSquare, stringResource(S.string.more_templates), Modifier.weight(1f)) { onOpen("templates") }
        }

        MoreGroup(S.string.more_leads_tools, leadRows(data), onOpen)
        MoreGroup(S.string.more_reports, reportRows(data), onOpen)
        MoreGroup(S.string.more_account, accountRows(data, onOpen), onOpen)
        Row(
            Modifier.fillMaxWidth().padding(top = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(20.dp, Alignment.CenterHorizontally)
        ) {
            FooterLink(stringResource(S.string.acc_delete_link)) { onOpen("deleteaccount") }
            FooterLink(stringResource(S.string.acc_privacy)) { onOpen("privacy") }
        }
        if (data.version.isNotEmpty()) {
            Text(
                stringResource(S.string.acc_footer, data.version),
                style = At.type.caption,
                color = c.textMuted,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}

@Composable
private fun FooterLink(text: String, onClick: () -> Unit) {
    Text(
        text,
        style = At.type.bodySmall.copy(textDecoration = TextDecoration.Underline),
        color = At.colors.textMuted,
        modifier = Modifier.clip(AtShape.chip).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 6.dp, vertical = 8.dp)
    )
}

@Composable
private fun QuickTile(
    icon: ImageVector,
    label: String,
    modifier: Modifier = Modifier,
    badge: Int = 0,
    tint: androidx.compose.ui.graphics.Color = At.colors.text,
    onClick: () -> Unit
) {
    val c = At.colors
    Box(modifier) {
        Column(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 68.dp)
                .clip(AtShape.tile)
                .background(c.surface)
                .border(1.dp, c.outline, AtShape.tile)
                .clickable(role = Role.Button, onClick = onClick)
                .padding(vertical = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Icon(icon, null, Modifier.size(22.dp), tint = tint)
            Text(label, style = At.type.label, color = c.text, maxLines = 1)
        }
        if (badge > 0) {
            Box(Modifier.align(Alignment.TopEnd).padding(top = 6.dp, end = 10.dp)) {
                Pill(if (badge > 99) "99+" else "$badge", c.badge)
            }
        }
    }
}
