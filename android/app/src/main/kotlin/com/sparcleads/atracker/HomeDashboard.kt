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
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ActivityText
import com.sparcleads.atracker.core.model.CreditStatus
import com.sparcleads.atracker.core.model.HomeSummary
import com.sparcleads.atracker.core.model.ReportMath
import com.sparcleads.atracker.core.model.ReportSummary
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtHero
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.MoreLink
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.SkeletonBar
import com.sparcleads.atracker.core.ui.SkeletonCard
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.Tone

/** One row of "Next calls" on Home, already formatted. */
data class HomeCall(val leadId: String, val name: String, val subtitle: String, val time: String, val late: Boolean, val rating: String?)

/** One row of "Campus visits today". */
data class HomeVisit(val leadId: String, val name: String, val time: String, val amPm: String, val note: String?, val late: Boolean)

/** Everything Home shows (mockup #2); built by [HomeScreen] from the server, or by a screenshot test. */
data class HomeData(
    val institution: String,
    val subtitle: String,
    val greeting: String,
    val unread: Int,
    val readOnly: Boolean,
    val setup: Pair<Int, Int>?,
    val drafts: Int,
    val callsDue: Int?,
    val overdue: Int?,
    val visits: List<HomeVisit>?,
    val calls: List<HomeCall>?,
    val canAdd: Boolean,
    val students: HomeStudents? = null,
    /** TodayStats (§4.2 5.1); null until loaded. */
    val today: HomeSummary? = null,
    /** The "This month" card; null when reports are not open to the person or the card is off. */
    val month: ReportSummary? = null,
    /** RankCard and the streak (§4.5 11.2); null while credits are off. */
    val credits: CreditStatus? = null,
    /** Nothing to show yet, not even from the phone: cards show placeholders (D224). */
    val loading: Boolean = false,
    /** "Updated just now" or "Showing saved data · updating…"; null hides the line. */
    val freshness: String? = null,
    /** The owner has not chosen the institution's type yet (D225). */
    val chooseType: Boolean = false
)

/** The Students card (§3.4 2.5): students, new this month, without a section. */
data class HomeStudents(val total: Int, val newMonth: Int, val noSection: Int)

/** Home (mockup #2): header, today's numbers, nudges, next calls and today's campus visits. */
@Composable
fun HomeDashboard(
    data: HomeData,
    onBell: () -> Unit,
    onOpenLead: (String) -> Unit,
    onCalls: () -> Unit,
    onVisits: () -> Unit,
    onSetup: () -> Unit,
    onDrafts: () -> Unit,
    onAdd: () -> Unit,
    modifier: Modifier = Modifier,
    onStudents: () -> Unit = {},
    onReports: () -> Unit = {},
    onActivity: () -> Unit = {},
    onLeaderboard: () -> Unit = {},
    /** 🔮 "Call these first" (§7.1 6.4), shown under the next calls when the AI chance is on. */
    aiToday: (@Composable () -> Unit)? = null,
    /** Notices from the platform and the institution, shown first under the header. */
    banners: @Composable ColumnScope.() -> Unit = {},
    onChooseType: () -> Unit = {}
) {
    val c = At.colors
    Column(modifier.fillMaxSize().background(c.background)) {
        // the sticky app header (D223): the institution, my role and the bell
        AtTopBar(
            data.institution,
            subtitle = data.subtitle,
            statusBarPadding = true,
            leading = {
                Box(Modifier.size(40.dp).clip(AtShape.control).background(c.primary), contentAlignment = Alignment.Center) {
                    Text(initials(data.institution), style = At.type.label.copy(fontWeight = FontWeight.Bold), color = c.onPrimary)
                }
            }
        ) {
            CircleIconButton(
                AtIcons.Bell,
                stringResource(S.string.home_notif_a11y, data.unread),
                onBell,
                badge = data.unread.takeIf { it > 0 }?.let { if (it > 99) "99+" else "$it" }
            )
        }
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(PaddingValues(start = AtSpace.screen, end = AtSpace.screen, top = 14.dp, bottom = 24.dp)),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            banners()
            if (data.readOnly) {
                Banner(stringResource(S.string.home_read_only_banner, data.institution), c.danger, icon = AtIcons.TriangleAlert)
            }

            DayCard(data, onCalls, onVisits)
            data.freshness?.let { Freshness(it) }
            QuickActions(data, onAdd, onCalls, onVisits, onReports, onStudents)

            val today = data.today
            if (today == null && data.loading) SkeletonCard(lines = 2)
            if (today != null) {
                SectionCard(stringResource(if (today.scope == "team") S.string.home_today_team else S.string.home_today_you)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        StatTile(
                            ActivityText.duration(today.talkSec),
                            stringResource(S.string.home_tile_call_time, today.answered),
                            Modifier.weight(1f),
                            onClick = if (today.scope == "team") onActivity else null
                        )
                        StatTile(today.leadsToday.toString(), stringResource(S.string.home_tile_new_leads), Modifier.weight(1f))
                        val taken = today.takenToday
                        if (taken != null) {
                            StatTile(
                                ReportMath.shortTaka(taken),
                                stringResource(S.string.home_tile_taken),
                                Modifier.weight(1f),
                                onClick = onStudents
                            )
                        } else {
                            StatTile(
                                today.admittedToday.toString(),
                                stringResource(S.string.act_admitted),
                                Modifier.weight(1f),
                                valueColor = c.ok.fg,
                                onClick = onStudents
                            )
                        }
                    }
                }
            }

            data.credits?.let { cr ->
                SectionCard(
                    stringResource(S.string.home_my_place),
                    action = stringResource(S.string.home_see_all),
                    onAction = onLeaderboard
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val rank = cr.rank
                        Text(
                            when {
                                rank == 1 -> stringResource(S.string.home_rank_top, cr.total)
                                rank != null -> stringResource(S.string.home_rank_x, rank, cr.of, cr.total)
                                else -> stringResource(S.string.cr_credits_x, cr.total)
                            } + (cr.moved?.takeIf { it != 0 }?.let { if (it > 0) " ▲$it" else " ▼${-it}" } ?: ""),
                            style = At.type.name,
                            color = c.text,
                            modifier = Modifier.weight(1f)
                        )
                        if (cr.streak > 0) Pill("🔥 ${cr.streak}", c.warn)
                        cr.level?.let { Pill(it.icon + " " + it.name, c.info, bold = false) }
                    }
                }
            }
            if (data.chooseType) {
                Banner(
                    stringResource(S.string.home_type_body),
                    c.warn,
                    icon = AtIcons.Layers,
                    title = stringResource(S.string.home_type_title),
                    action = stringResource(S.string.home_type_go),
                    onAction = onChooseType
                )
            }
            data.setup?.let { (done, total) ->
                if (total > 0 && done < total) {
                    Banner(
                        stringResource(S.string.setup_card, done, total),
                        c.info,
                        icon = AtIcons.ListChecks,
                        action = stringResource(S.string.home_setup_open),
                        onAction = onSetup
                    )
                }
            }
            if (data.drafts > 0) {
                Banner(
                    stringResource(S.string.home_drafts_banner, data.drafts),
                    c.warn,
                    icon = AtIcons.FileText,
                    action = stringResource(S.string.home_drafts_open),
                    onAction = onDrafts
                )
            }

            SectionCard(
                stringResource(S.string.home_next_calls_n, data.callsDue ?: 0),
                action = stringResource(S.string.home_see_all),
                onAction = onCalls
            ) {
                val calls = data.calls
                if (calls == null && data.loading) {
                    repeat(3) { SkeletonBar(height = 18.dp) }
                }
                if (calls != null && calls.isEmpty()) {
                    Text(stringResource(S.string.home_no_calls), style = At.type.bodySmall.copy(fontSize = 14.sp), color = c.textMuted)
                }
                calls?.take(3)?.forEachIndexed { i, call ->
                    if (i > 0) HorizontalDivider(color = c.divider)
                    CallRow(call, onOpen = { onOpenLead(call.leadId) })
                }
                val more = (data.callsDue ?: 0) - minOf(3, calls?.size ?: 0)
                if (calls != null && more > 0) MoreLink(stringResource(S.string.home_more_calls, more), onCalls)
            }
            aiToday?.invoke()

            data.students?.let { st ->
                SectionCard(
                    stringResource(S.string.home_students),
                    action = stringResource(S.string.home_students_open),
                    onAction = onStudents
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        StatTile(st.total.toString(), stringResource(S.string.students_tile_all), Modifier.weight(1f), onClick = onStudents)
                        StatTile(
                            st.newMonth.toString(),
                            stringResource(S.string.students_tile_new),
                            Modifier.weight(1f),
                            valueColor = c.ok.fg,
                            onClick = onStudents
                        )
                        StatTile(
                            st.noSection.toString(),
                            stringResource(S.string.students_tile_no_section),
                            Modifier.weight(1f),
                            valueColor = if (st.noSection > 0) c.warn.fg else c.text,
                            onClick = onStudents
                        )
                    }
                }
            }

            data.month?.let { m ->
                SectionCard(
                    stringResource(S.string.home_this_month),
                    action = stringResource(S.string.home_open_reports),
                    onAction = onReports
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        StatTile(m.new.toString(), stringResource(S.string.rep_new_leads), Modifier.weight(1f), onClick = onReports)
                        StatTile(
                            m.admitted.toString(),
                            stringResource(S.string.act_admitted),
                            Modifier.weight(1f),
                            valueColor = c.ok.fg,
                            onClick = onReports
                        )
                        StatTile("${m.conversion}%", stringResource(S.string.rep_conversion), Modifier.weight(1f), onClick = onReports)
                        StatTile(m.notNow.toString(), stringResource(S.string.act_not_now), Modifier.weight(1f), onClick = onReports)
                    }
                }
            }

            val visits = data.visits
            if (!visits.isNullOrEmpty()) {
                SectionCard(
                    stringResource(S.string.home_visits_n, visits.size),
                    action = stringResource(S.string.home_see_all),
                    onAction = onVisits
                ) {
                    visits.take(4).forEachIndexed { i, v ->
                        if (i > 0) HorizontalDivider(color = c.divider)
                        VisitRow(v, onOpen = { onOpenLead(v.leadId) })
                    }
                }
            }
        }
    }
}

/** "Updated just now" under the day card (D224). */
@Composable
private fun Freshness(text: String) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(Modifier.size(7.dp).clip(CircleShape).background(c.ok.fg))
        Text(text, style = At.type.bodySmall.copy(fontSize = 12.5.sp), color = c.textMuted)
    }
}

/**
 * The day at a glance (D223): the greeting, how many calls are left, and three numbers on the
 * brand gradient, with one tap into the calls.
 */
@Composable
private fun DayCard(data: HomeData, onCalls: () -> Unit, onVisits: () -> Unit) {
    val c = At.colors
    val fg = AtHero.content
    val due = data.callsDue
    Column(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.card)
            .background(AtHero.brush)
            .drawBehind {
                drawCircle(Color.White.copy(alpha = 0.08f), radius = size.width * 0.38f, center = Offset(size.width * 0.98f, 0f))
                drawCircle(Color.White.copy(alpha = 0.05f), radius = size.width * 0.22f, center = Offset(size.width * 0.72f, size.height))
            }
            .padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(data.greeting, style = At.type.bodySmall, color = AtHero.contentMuted)
            Text(
                when {
                    due == null -> "…"
                    due > 0 -> stringResource(S.string.home_hero_calls, due)
                    else -> stringResource(S.string.home_hero_none)
                },
                style = At.type.title.copy(fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold),
                color = fg,
                modifier = Modifier.semantics { heading() }
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HeroStat(due?.toString() ?: "–", stringResource(S.string.home_tile_calls_due), Modifier.weight(1f), onCalls)
            HeroStat(
                data.overdue?.toString() ?: "–",
                stringResource(S.string.home_tile_overdue),
                Modifier.weight(1f),
                onCalls,
                alert = (data.overdue ?: 0) > 0
            )
            HeroStat(data.visits?.size?.toString() ?: "–", stringResource(S.string.home_tile_visits), Modifier.weight(1f), onVisits)
        }
        if ((due ?: 0) > 0) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(AtShape.control)
                    .background(fg)
                    .clickable(role = Role.Button, onClick = onCalls)
                    .padding(vertical = 12.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                val ink = if (c.isDark) Color(0xFF1A2547) else c.primary
                Icon(AtIcons.PhoneCall, null, Modifier.size(18.dp), tint = ink)
                Spacer(Modifier.width(8.dp))
                Text(stringResource(S.string.home_hero_start), style = At.type.button, color = ink)
            }
        }
    }
}

@Composable
private fun HeroStat(value: String, label: String, modifier: Modifier, onClick: () -> Unit, alert: Boolean = false) {
    Column(
        modifier
            .clip(AtShape.tile)
            .background(AtHero.glass)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(value, style = At.type.title.copy(fontSize = 22.sp, fontWeight = FontWeight.Bold), color = AtHero.content)
            if (alert) Box(Modifier.size(8.dp).clip(CircleShape).background(Color(0xFFFCA5A5)))
        }
        Text(label, style = At.type.caption, color = AtHero.contentMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The four things people do most from Home, one tap each (D223). */
@Composable
private fun QuickActions(
    data: HomeData,
    onAdd: () -> Unit,
    onCalls: () -> Unit,
    onVisits: () -> Unit,
    onReports: () -> Unit,
    onStudents: () -> Unit
) {
    val c = At.colors
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (data.canAdd) QuickAction(AtIcons.Plus, stringResource(S.string.home_qa_add), c.info, Modifier.weight(1f), onAdd)
        QuickAction(AtIcons.Phone, stringResource(S.string.home_qa_calls), c.ok, Modifier.weight(1f), onCalls)
        QuickAction(AtIcons.MapPin, stringResource(S.string.home_qa_visits), c.warn, Modifier.weight(1f), onVisits)
        if (data.students != null) {
            QuickAction(AtIcons.GraduationCap, stringResource(S.string.tab_students), c.teal, Modifier.weight(1f), onStudents)
        } else {
            QuickAction(AtIcons.ChartColumn, stringResource(S.string.rep_title), c.ai, Modifier.weight(1f), onReports)
        }
    }
}

@Composable
private fun QuickAction(icon: ImageVector, label: String, tone: Tone, modifier: Modifier, onClick: () -> Unit) {
    val c = At.colors
    Column(
        modifier
            .clip(AtShape.tile)
            .background(c.surface)
            .border(1.dp, c.outline, AtShape.tile)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 12.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Box(Modifier.size(42.dp).clip(CircleShape).background(tone.bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(20.dp), tint = tone.fg)
        }
        Text(
            label,
            style = At.type.caption.copy(fontWeight = FontWeight.SemiBold),
            color = c.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun CallRow(call: HomeCall, onOpen: () -> Unit) {
    val c = At.colors
    val tone = ratingTone(call.rating)
    Row(
        Modifier.fillMaxWidth().clip(AtShape.control).clickable(onClick = onOpen).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Avatar(call.name, tone = tone, size = 40.dp, ring = call.rating == "hot" || call.rating == "warm")
        Column(Modifier.weight(1f)) {
            Text(call.name, style = At.type.name, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (call.subtitle.isNotEmpty()) {
                Text(
                    call.subtitle,
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        Pill(if (call.late) stringResource(S.string.home_overdue_pill) else call.time, if (call.late) c.danger else c.neutral)
        CircleIconButton(AtIcons.Phone, stringResource(S.string.home_call_a11y, call.name), onOpen, container = c.ok.bg, tint = c.ok.fg)
    }
}

@Composable
private fun VisitRow(v: HomeVisit, onOpen: () -> Unit) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().clip(AtShape.control).clickable(onClick = onOpen).padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Column(Modifier.width(52.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(v.time, style = At.type.heading.copy(fontWeight = FontWeight.Bold), color = c.text)
            if (v.amPm.isNotEmpty()) Text(v.amPm, style = At.type.caption, color = c.textMuted)
        }
        Column(Modifier.weight(1f)) {
            Text(v.name, style = At.type.name, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!v.note.isNullOrBlank()) {
                Text(
                    v.note,
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        Pill(stringResource(if (v.late) S.string.home_visit_late else S.string.home_visit_planned), if (v.late) c.warn else c.info)
    }
    Spacer(Modifier.height(0.dp))
}

/** Avatar colour by rating: hot red, warm amber, otherwise blue (mockups #2, #3). */
@Composable
fun ratingTone(rating: String?): Tone = when (rating) {
    "hot" -> At.colors.danger
    "warm" -> At.colors.warn
    else -> At.colors.info
}

internal fun initials(name: String): String = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.take(2)
    .joinToString("") { it.first().uppercase() }.ifEmpty { "?" }
