package com.sparcleads.atracker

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup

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
    /** Referrers and the referral inbox (§6.1 12.1). */
    val canSeeReferrals: Boolean = false,
    val canSeeEvents: Boolean = false,
    /** Messages from support I have not read (§8.1). */
    val supportUnread: Int = 0,
    /** billing.view or settings.manage: the Plan and usage row (§8.5.2). */
    val canSeePlan: Boolean = false,
    /** The Super Admin answers support access requests (§8.4.6). */
    val isOwner: Boolean = false
)

/** More (mockup #8): quick tiles, then tools, reports and account rows. Keys are opened by [onOpen]. */
@Composable
fun MoreScreen(data: MoreData, onOpen: (String) -> Unit, modifier: Modifier = Modifier, banners: @Composable ColumnScope.() -> Unit = {}) {
    val c = At.colors
    Column(modifier.fillMaxSize().background(c.background)) {
        AtTopBar(stringResource(S.string.tab_more), statusBarPadding = true)
        MoreBody(data, onOpen, banners)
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
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.size(40.dp).clip(AtShape.control).background(c.primary), contentAlignment = Alignment.Center) {
                    Text(initials(data.institution), style = At.type.label.copy(fontWeight = FontWeight.Bold), color = c.onPrimary)
                }
                Column(Modifier.weight(1f)) {
                    Text(data.institution, style = At.type.heading, color = c.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
                Pill(data.role, c.info)
            }
            if (data.canSwitch) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(AtShape.tile)
                        .background(c.surfaceMuted)
                        .clickable(role = Role.Button) { onOpen("switch") }
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        stringResource(S.string.more_switch_sub),
                        style = At.type.bodySmall.copy(fontSize = 14.sp),
                        color = c.textMuted,
                        modifier = Modifier.weight(1f)
                    )
                    Text(stringResource(S.string.switcher_switch), style = At.type.label.copy(fontSize = 14.sp), color = c.primary)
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

        CapText(stringResource(S.string.more_leads_tools), Modifier.padding(start = 4.dp, top = 4.dp))
        RowGroup(
            rows = buildList {
                if (data.canSeeActivity) {
                    add {
                        NavRow(
                            stringResource(S.string.sh_title),
                            subtitle = stringResource(S.string.sh_more_sub),
                            icon = AtIcons.RefreshCw,
                            tone = c.teal,
                            onClick = { onOpen("synchealth") }
                        )
                    }
                }
                if (data.canSeeReferrals) {
                    add {
                        NavRow(
                            stringResource(S.string.ref_title),
                            subtitle = stringResource(S.string.ref_more_sub),
                            icon = AtIcons.Handshake,
                            tone = c.ok,
                            onClick = { onOpen("referrers") }
                        )
                    }
                }
                if (data.canSeeEvents) {
                    add {
                        NavRow(
                            stringResource(S.string.ev_more),
                            icon = AtIcons.CalendarDays,
                            tone = c.teal,
                            onClick = { onOpen("events") }
                        )
                    }
                }
                if (data.canSendSms) {
                    add {
                        NavRow(
                            stringResource(S.string.smsc_title),
                            subtitle = stringResource(S.string.smsc_more_sub),
                            icon = AtIcons.MessageSquare,
                            tone = c.info,
                            onClick = { onOpen("sms") }
                        )
                    }
                }
                add {
                    NavRow(
                        stringResource(
                            S.string.visits_today
                        ),
                        subtitle = stringResource(S.string.more_visits_sub),
                        icon = AtIcons.MapPin,
                        tone = c.teal,
                        onClick = {
                            onOpen("visits")
                        }
                    )
                }
                add {
                    NavRow(
                        stringResource(S.string.appr_title),
                        subtitle = stringResource(S.string.appr_more_sub),
                        badge = data.approvals.takeIf { it > 0 }?.toString(),
                        icon = AtIcons.ShieldCheck,
                        tone = c.warn,
                        onClick = { onOpen("approvals") }
                    )
                }
                data.discounts?.let { n ->
                    add {
                        NavRow(
                            stringResource(S.string.dq_title),
                            subtitle = stringResource(S.string.more_discounts_sub),
                            badge = n.takeIf { it > 0 }?.toString(),
                            icon = AtIcons.Banknote,
                            tone = c.warn,
                            onClick = { onOpen("discounts") }
                        )
                    }
                }
                add {
                    NavRow(
                        stringResource(
                            S.string.more_handovers
                        ),
                        subtitle = stringResource(S.string.more_handovers_sub),
                        icon = AtIcons.Handshake,
                        tone = c.info,
                        onClick = {
                            onOpen("handovers")
                        }
                    )
                }
                if (data.canBank) {
                    add {
                        NavRow(
                            stringResource(
                                S.string.bank_title_home
                            ),
                            subtitle = stringResource(S.string.more_bank_sub),
                            icon = AtIcons.Landmark,
                            tone = c.warn,
                            onClick = {
                                onOpen("bank")
                            }
                        )
                    }
                }
                if (data.drafts > 0) {
                    add {
                        NavRow(
                            stringResource(S.string.draft_chip, data.drafts),
                            subtitle = stringResource(S.string.more_drafts_sub),
                            icon = AtIcons.FileText,
                            tone = c.warn,
                            onClick = { onOpen("drafts") }
                        )
                    }
                }
                if (data.canRestore) {
                    add {
                        NavRow(
                            stringResource(
                                S.string.trash_title
                            ),
                            subtitle = stringResource(S.string.more_trash_sub),
                            icon = AtIcons.Trash2,
                            tone = c.neutral,
                            onClick = {
                                onOpen("deleted")
                            }
                        )
                    }
                }
            }
        )

        CapText(stringResource(S.string.more_reports), Modifier.padding(start = 4.dp, top = 4.dp))
        RowGroup(
            rows = buildList {
                add {
                    NavRow(
                        stringResource(S.string.rep_title),
                        subtitle = stringResource(S.string.more_reports_sub),
                        icon = AtIcons.ChartColumn,
                        tone = c.info,
                        onClick = { onOpen("reports") }
                    )
                }
                if (data.supervisorOn) {
                    add {
                        NavRow(
                            stringResource(S.string.sup_title),
                            subtitle = stringResource(S.string.more_supervisor_sub),
                            icon = AtIcons.ListChecks,
                            tone = c.ai,
                            onClick = { onOpen("supervisor") }
                        )
                    }
                }
                add {
                    NavRow(
                        stringResource(S.string.cr_board_title),
                        subtitle = stringResource(S.string.more_board_sub),
                        icon = AtIcons.ChartColumn,
                        tone = c.ai,
                        onClick = { onOpen("leaderboard") }
                    )
                }
                add {
                    NavRow(
                        stringResource(S.string.sc_title),
                        subtitle = stringResource(S.string.more_scorecard_sub),
                        icon = AtIcons.ListChecks,
                        tone = c.ok,
                        onClick = { onOpen("scorecard") }
                    )
                }
                if (data.canSeeContribution) {
                    add {
                        NavRow(
                            stringResource(S.string.con_title),
                            subtitle = stringResource(S.string.more_contrib_sub),
                            icon = AtIcons.Users,
                            tone = c.warn,
                            onClick = { onOpen("contribution") }
                        )
                    }
                }
                if (data.canSeeActivity) {
                    add {
                        NavRow(
                            stringResource(S.string.act_title),
                            subtitle = stringResource(S.string.hub_activity_d),
                            icon = AtIcons.Users,
                            tone = c.sky,
                            onClick = { onOpen("activity") }
                        )
                    }
                }
                add {
                    NavRow(
                        stringResource(
                            S.string.nn_report_title
                        ),
                        subtitle = stringResource(S.string.more_nn_sub),
                        icon = AtIcons.ChartColumn,
                        tone = c.ai,
                        onClick = {
                            onOpen("notnow")
                        }
                    )
                }
                add {
                    NavRow(
                        stringResource(
                            S.string.wa_calls_title
                        ),
                        subtitle = stringResource(S.string.more_wa_sub),
                        icon = AtIcons.MessageCircle,
                        tone = c.whatsapp,
                        onClick = {
                            onOpen("whatsapp")
                        }
                    )
                }
                if (data.canSeePlan) {
                    add {
                        NavRow(
                            stringResource(S.string.plan_title),
                            subtitle = stringResource(S.string.more_plan_sub),
                            icon = AtIcons.ChartColumn,
                            tone = c.info,
                            onClick = { onOpen("plan") }
                        )
                    }
                }
                if (data.isOwner) {
                    add {
                        NavRow(
                            stringResource(S.string.sa_title),
                            subtitle = stringResource(S.string.more_sa_sub),
                            icon = AtIcons.ShieldCheck,
                            tone = c.warn,
                            onClick = { onOpen("supportaccess") }
                        )
                    }
                }
                if (data.canSeeChanges) {
                    add {
                        NavRow(
                            stringResource(
                                S.string.chg_title
                            ),
                            subtitle = stringResource(S.string.more_changes_sub),
                            icon = AtIcons.History,
                            tone = c.sky,
                            onClick = {
                                onOpen("changes")
                            }
                        )
                    }
                }
            }
        )

        CapText(stringResource(S.string.more_account), Modifier.padding(start = 4.dp, top = 4.dp))
        RowGroup(
            rows = listOf(
                {
                    NavRow(
                        stringResource(
                            S.string.more_settings
                        ),
                        subtitle = stringResource(S.string.more_settings_sub),
                        icon = AtIcons.Settings,
                        tone = c.neutral,
                        onClick = {
                            onOpen("settings")
                        }
                    )
                },
                {
                    NavRow(
                        stringResource(S.string.callsync_title),
                        subtitle = stringResource(S.string.more_callsync_sub),
                        icon = AtIcons.Smartphone,
                        tone = c.ok,
                        trailing = if (data.callSyncOn) {
                            { Pill(stringResource(S.string.more_on), c.ok) }
                        } else {
                            null
                        },
                        onClick = { onOpen("callsync") }
                    )
                },
                {
                    NavRow(
                        stringResource(
                            S.string.home_language
                        ) + " · ভাষা",
                        subtitle = stringResource(
                            S.string.more_language_sub
                        ),
                        icon = AtIcons.Languages,
                        tone = c.neutral,
                        onClick = {
                            onOpen("language")
                        }
                    )
                },
                {
                    NavRow(
                        stringResource(S.string.theme_title),
                        subtitle = stringResource(S.string.theme_more_sub),
                        icon = if (c.isDark) AtIcons.Moon else AtIcons.Sun,
                        tone = c.ai,
                        onClick = { onOpen("appearance") }
                    )
                },
                {
                    NavRow(
                        stringResource(S.string.support_title),
                        subtitle = stringResource(S.string.more_support_sub),
                        icon = AtIcons.MessageCircle,
                        tone = c.info,
                        trailing = if (data.supportUnread > 0) {
                            { Pill(if (data.supportUnread > 99) "99+" else "${data.supportUnread}", c.badge) }
                        } else {
                            null
                        },
                        onClick = { onOpen("support") }
                    )
                },
                {
                    NavRow(
                        stringResource(
                            S.string.auth_sign_out
                        ),
                        subtitle = stringResource(S.string.more_sign_out_sub),
                        icon = AtIcons.LogOut,
                        tone = c.danger,
                        onClick = {
                            onOpen("signout")
                        }
                    )
                }
            )
        )
    }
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
