package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.Tone

/** What the lead page's blue header shows (D283). Plain values, so the header can be drawn in a test. */
internal data class HeroInfo(
    val name: String,
    val number: String?,
    val meta: String?,
    val rating: String?,
    val score: Int?,
    val stageName: String?,
    val stageColor: Color?,
    /** 1-based place of the stage in the step bar, or null when the lead is not in an open stage. */
    val step: Int?,
    val steps: Int,
    val chips: List<String> = emptyList()
)

private val heroText = Color.White
private val heroSoft = Color.White.copy(alpha = 0.78f)
private val heroGlass = Color.White.copy(alpha = 0.16f)

/**
 * The top of the lead page (D283): avatar, name, number with copy, course and source, the score, and
 * the stage with a step bar. Tapping the stage opens the pipeline; tapping the score opens "Why".
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun LeadHero(info: HeroInfo, onCopy: () -> Unit, onStage: () -> Unit, onScore: (() -> Unit)?, modifier: Modifier = Modifier) {
    val c = At.colors
    val bg = if (c.isDark) Color(0xFF1C2C66) else c.primary
    Column(
        modifier.fillMaxWidth().clip(AtShape.card).background(bg).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            val tone = when (info.rating) {
                "hot" -> c.danger
                "warm" -> c.warn
                else -> Tone(heroText, heroGlass)
            }
            Box(Modifier.clip(AtShape.chip).border(2.dp, heroSoft, AtShape.chip).padding(2.dp)) {
                Avatar(info.name, tone = tone, size = 60.dp, letters = 2)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        info.name,
                        style = At.type.title.copy(fontSize = 21.sp),
                        color = heroText,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    if (info.rating ==
                        "hot"
                    ) {
                        Icon(AtIcons.Flame, stringResource(S.string.rating_hot), Modifier.size(18.dp), tint = Color(0xFFFFB86B))
                    }
                }
                if (info.number != null) {
                    Row(
                        Modifier
                            .clip(AtShape.chip)
                            .clickable(role = Role.Button, onClick = onCopy)
                            .semantics { contentDescription = info.number }
                            .padding(vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(info.number, style = At.type.body.copy(fontWeight = FontWeight.Medium), color = heroText)
                        Icon(AtIcons.Copy, stringResource(S.string.lp_copy_a11y), Modifier.size(15.dp), tint = heroSoft)
                    }
                }
                info.meta?.let { Text(it, style = At.type.bodySmall, color = heroSoft, maxLines = 2, overflow = TextOverflow.Ellipsis) }
            }
            info.score?.let { score ->
                Column(
                    Modifier
                        .widthIn(min = 58.dp)
                        .clip(AtShape.tile)
                        .background(heroGlass)
                        .let { m -> if (onScore != null) m.clickable(role = Role.Button, onClick = onScore) else m }
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text("$score", style = At.type.title.copy(fontSize = 22.sp), color = heroText)
                    Text(stringResource(S.string.lp_score), style = At.type.caption, color = heroSoft)
                }
            }
        }
        if (info.chips.isNotEmpty()) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                info.chips.forEach { Pill(it) }
            }
        }
        info.stageName?.let { stage ->
            Column(
                Modifier
                    .fillMaxWidth()
                    .clip(AtShape.tile)
                    .background(heroGlass)
                    .clickable(role = Role.Button, onClick = onStage)
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stage + if (info.step != null) " · " + stringResource(S.string.lp_step, info.step, info.steps) else "",
                        style = At.type.name,
                        color = heroText,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(stringResource(S.string.lp_stage_tap), style = At.type.caption, color = heroSoft)
                    Icon(AtIcons.ChevronRight, null, Modifier.size(16.dp), tint = heroSoft)
                }
                if (info.step != null && info.steps > 0) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        repeat(info.steps) { i ->
                            Box(
                                Modifier
                                    .weight(1f)
                                    .height(6.dp)
                                    .clip(AtShape.chip)
                                    .background(if (i < info.step) heroText else heroText.copy(alpha = 0.25f))
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Pill(text: String) {
    Text(
        text,
        style = At.type.caption.copy(fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold),
        color = heroText,
        maxLines = 1,
        modifier = Modifier.clip(AtShape.chip).background(heroGlass).padding(horizontal = 10.dp, vertical = 4.dp)
    )
}

/** The lead page's sections (D283): everything, or only calls, admission work, or the lead's details. */
internal enum class LeadTab(val label: Int) {
    ALL(S.string.lp_tab_all),
    CALLS(S.string.lp_tab_calls),
    ADMISSION(S.string.lp_tab_admission),
    INFO(S.string.lp_tab_info)
}

@Composable
internal fun LeadTabBar(selected: LeadTab, calls: Int, onPick: (LeadTab) -> Unit, modifier: Modifier = Modifier) {
    val c = At.colors
    Row(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        LeadTab.entries.forEach { t ->
            val on = t == selected
            val label = stringResource(t.label) + if (t == LeadTab.CALLS && calls > 0) " $calls" else ""
            Text(
                label,
                style = At.type.label.copy(fontSize = 14.sp),
                color = if (on) c.onPrimary else c.textBody,
                maxLines = 1,
                modifier = Modifier
                    .heightIn(min = 40.dp)
                    .clip(AtShape.chip)
                    .background(if (on) c.primary else c.surface)
                    .let { if (on) it else it.border(1.dp, c.outline, AtShape.chip) }
                    .clickable(role = Role.Tab) { onPick(t) }
                    .semantics {
                        role = Role.Tab
                        this.selected = on
                    }
                    .padding(horizontal = 16.dp, vertical = 10.dp)
            )
        }
    }
}

/** The bar at the bottom of the lead page (D283): a big green Call, then WhatsApp log and Log call. */
@Composable
internal fun LeadCallBar(canCall: Boolean, enabled: Boolean, onCall: () -> Unit, onWhatsAppLog: () -> Unit, onLogCall: () -> Unit) {
    val c = At.colors
    BottomActionBar {
        if (canCall) {
            AtButton(
                stringResource(S.string.lp_call_now),
                onCall,
                Modifier.weight(1f),
                kind = ButtonKind.Ok,
                icon = AtIcons.Phone,
                enabled = enabled
            )
            CircleIconButton(
                AtIcons.MessageCircle,
                stringResource(S.string.lp_wa_log),
                { if (enabled) onWhatsAppLog() },
                container = c.whatsapp.bg,
                tint = c.whatsapp.fg,
                size = 48.dp
            )
            CircleIconButton(
                AtIcons.SquarePen,
                stringResource(S.string.lp_log_call),
                { if (enabled) onLogCall() },
                container = c.info.bg,
                tint = c.info.fg,
                size = 48.dp
            )
        } else {
            AtButton(
                stringResource(S.string.lp_wa_log),
                onWhatsAppLog,
                Modifier.weight(1f),
                kind = ButtonKind.Tonal,
                icon = AtIcons.MessageCircle,
                enabled = enabled
            )
            AtButton(stringResource(S.string.lp_log_call), onLogCall, Modifier.weight(1f), icon = AtIcons.Plus, enabled = enabled)
        }
    }
}
