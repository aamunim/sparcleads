package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BoardRow
import com.sparcleads.atracker.core.model.CreditBreakdown
import com.sparcleads.atracker.core.model.CreditKinds
import com.sparcleads.atracker.core.model.CreditLevel
import com.sparcleads.atracker.core.model.Leaderboard
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.StaffAvatar
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Today, This week, This month, Last month, All time (§4.5 11.2). */
internal fun boardPeriod(key: String, today: LocalDate): Pair<LocalDate, LocalDate> = when (key) {
    "today" -> today to today
    "month", "lastmonth" -> reportPeriod(key, today)
    "all" -> LocalDate.of(2000, 1, 1) to today
    else -> reportPeriod("week", today)
}

@Composable
internal fun creditKindName(kind: String): String = stringResource(
    when (kind) {
        "call" -> S.string.cr_k_call
        "talked" -> S.string.cr_k_talked
        "talk_min" -> S.string.cr_k_talk_min
        "incoming" -> S.string.cr_k_incoming
        "wa_message" -> S.string.cr_k_wa_message
        "wa_talked" -> S.string.cr_k_wa_talked
        "template" -> S.string.cr_k_template
        "note" -> S.string.cr_k_note
        "next_call_set" -> S.string.cr_k_next_call_set
        "next_call_on_time" -> S.string.cr_k_next_call_on_time
        "lead_added" -> S.string.cr_k_lead_added
        "lead_imported" -> S.string.cr_k_lead_imported
        "stage_forward" -> S.string.cr_k_stage_forward
        "visit_planned" -> S.string.cr_k_visit_planned
        "visit_done" -> S.string.cr_k_visit_done
        "paper" -> S.string.cr_k_paper
        "admitted" -> S.string.cr_k_admitted
        "money" -> S.string.cr_k_money
        "app_time" -> S.string.cr_k_app_time
        "missed" -> S.string.cr_k_missed
        else -> S.string.cr_k_adjust
    }
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LeaderboardScreen(repo: LeadRepository, me: String?, zone: ZoneId, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("week") }
    var data by remember { mutableStateOf<Leaderboard?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var open by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    val (from, to) = boardPeriod(period, LocalDate.now(zone))
    LaunchedEffect(from, to, reload) {
        error = null
        repo.leaderboard(from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.cr_board_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "today" to S.string.act_today,
                    "week" to S.string.act_week,
                    "month" to S.string.act_month,
                    "lastmonth" to S.string.rep_last_month,
                    "all" to S.string.cr_all_time
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = period == k, onClick = { period = k }) }
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error ==
                    null
                ) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            if (!d.enabled) {
                Banner(stringResource(S.string.cr_off), c.info, icon = AtIcons.Clock)
                return@Column
            }
            // "You" card
            val m = d.me
            AtCard(onClick = { me?.let { open = it } }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(S.string.cr_you), style = At.type.label, color = c.textMuted)
                        Text(
                            when {
                                m.leftOut == true -> stringResource(S.string.cr_left_out_you)
                                m.rank != null -> "#${m.rank} · " + stringResource(S.string.cr_credits_x, m.total)
                                else -> stringResource(S.string.cr_credits_x, m.total)
                            },
                            style = At.type.title
                        )
                    }
                    if (m.streak > 0) Text("🔥 ${m.streak}", style = At.type.name)
                }
                m.ahead?.let { a -> Text(stringResource(S.string.cr_ahead, a.name, a.by), style = At.type.bodySmall, color = c.textMuted) }
                LevelBar(m.allTime, m.level, m.next)
            }
            if (d.rows.isEmpty()) {
                Text(stringResource(S.string.cr_empty), style = At.type.bodySmall, color = c.textMuted)
            } else {
                Podium(d.rows.take(3)) { open = it }
                d.rows.drop(3).forEach { r -> BoardLine(r, r.userId == me) { open = r.userId } }
            }
            d.leftOut?.takeIf { it.isNotEmpty() }?.let { list ->
                CapText(stringResource(S.string.cr_left_out_list))
                RowGroup(
                    rows = list.map { p ->
                        @Composable {
                            ListLine(title = p.name, sub = null, onClick = { open = p.userId }) {}
                        }
                    }
                )
            }
            Text(stringResource(S.string.cr_how), style = At.type.bodySmall, color = c.textMuted)
        }
    }
    open?.let { uid ->
        BreakdownDialog(
            repo,
            uid,
            from.toString(),
            to.toString(),
            owner = data?.owner == true,
            leftOut = data?.leftOut?.any { it.userId == uid } == true,
            onChanged = { reload++ },
            onDismiss = { open = null }
        )
    }
}

@Composable
private fun LevelBar(allTime: Int, level: CreditLevel?, next: CreditLevel?) {
    val c = At.colors
    Text(
        (level?.let { "${it.icon} ${it.name} · " } ?: "") +
            (
                next?.let { stringResource(S.string.cr_next_level, it.need ?: (it.value - allTime), "${it.icon} ${it.name}") }
                    ?: stringResource(S.string.cr_top_level)
                ),
        style = At.type.bodySmall,
        color = c.textMuted
    )
    Box(Modifier.fillMaxWidth().height(6.dp).clip(AtShape.chip).background(c.outline)) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(CreditKinds.progress(allTime, level, next)).clip(AtShape.chip).background(c.primary))
    }
}

@Composable
private fun Podium(top: List<BoardRow>, onOpen: (String) -> Unit) {
    val c = At.colors
    // 2nd, 1st, 3rd
    val order = listOfNotNull(top.getOrNull(1), top.getOrNull(0), top.getOrNull(2))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) {
        order.forEach { r ->
            val medal = listOf("🥇", "🥈", "🥉").getOrElse(r.rank - 1) { "" }
            AtCard(Modifier.weight(1f), onClick = { onOpen(r.userId) }) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(medal, style = At.type.title)
                    StaffAvatar(r.userId, r.name, size = 40.dp)
                    Text(r.name.substringBefore(' '), style = At.type.name, maxLines = 1)
                    Text("${r.total}", style = At.type.number, color = c.primary)
                    Text(
                        listOfNotNull(
                            r.level?.icon,
                            if (r.streak >
                                0
                            ) {
                                "🔥${r.streak}"
                            } else {
                                null
                            }
                        ).joinToString(" "),
                        style = At.type.bodySmall
                    )
                    Box(
                        Modifier.height(
                            if (r.rank == 1) {
                                24.dp
                            } else if (r.rank == 2) {
                                12.dp
                            } else {
                                0.dp
                            }
                        )
                    )
                }
            }
        }
    }
}

@Composable
private fun BoardLine(r: BoardRow, mine: Boolean, onClick: () -> Unit) {
    val c = At.colors
    ListLine(
        title = r.name,
        sub = listOfNotNull(r.level?.let { "${it.icon} ${it.name}" }, if (r.streak > 0) "🔥 ${r.streak}" else null).joinToString(" · "),
        modifier = if (mine) Modifier.clip(AtShape.control).background(c.info.bg) else Modifier,
        leading = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("#${r.rank}", style = At.type.name, modifier = Modifier.width(36.dp))
                StaffAvatar(r.userId, r.name, size = 36.dp)
            }
        },
        onClick = onClick
    ) { Text("${r.total}", style = At.type.name) }
}

@Composable
private fun BreakdownDialog(
    repo: LeadRepository,
    userId: String,
    from: String,
    to: String,
    owner: Boolean,
    leftOut: Boolean,
    onChanged: () -> Unit,
    onDismiss: () -> Unit
) {
    var data by remember { mutableStateOf<CreditBreakdown?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var points by remember { mutableStateOf("") }
    var reason by remember { mutableStateOf("") }
    var hidden by remember { mutableStateOf(leftOut) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(userId, from, to) {
        repo.creditBreakdown(userId, from, to).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(data?.name ?: stringResource(S.string.cr_breakdown)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                error?.let { Text(it, color = c.danger.fg) }
                val d = data ?: return@Column
                Text(stringResource(S.string.cr_credits_x, d.total.toInt()), style = At.type.title)
                d.kinds.forEach { k ->
                    Row {
                        Text(
                            creditKindName(k.kind) + " · " + when (k.kind) {
                                "money" -> "৳" + Math.round(k.qty * 1000)
                                "talk_min" -> stringResource(S.string.cr_min_x, k.qty.toInt())
                                "admitted" -> "%.2f".format(k.qty)
                                "adjust" -> ""
                                else -> "${k.qty.toInt()} × ${k.p.toInt()}"
                            },
                            style = At.type.bodySmall,
                            modifier = Modifier.weight(1f)
                        )
                        Text("${k.points.toInt()}", style = At.type.label)
                    }
                }
                LevelBar(d.allTime, d.level, d.next)
                if (d.streak > 0) Text("🔥 " + stringResource(S.string.cr_streak_x, d.streak), style = At.type.bodySmall)
                if (d.badges.isNotEmpty()) {
                    CapText(stringResource(S.string.cr_badges))
                    d.badges.forEach { b -> Text("${b.icon} ${b.name}", style = At.type.bodySmall) }
                }
                d.adjustments.forEach { a ->
                    Text("⭐ ${if (a.points > 0) "+" else ""}${a.points} · ${a.reason}", style = At.type.bodySmall, color = c.textMuted)
                }
                if (owner) {
                    CapText(stringResource(S.string.cr_give))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(
                            points,
                            { v -> points = v.latinDigits().filter { it.isDigit() || it == '-' }.take(6) },
                            Modifier.width(96.dp),
                            placeholder = { Text("+20") },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
                        )
                        OutlinedTextField(
                            reason,
                            { reason = it.take(200) },
                            Modifier.weight(1f),
                            placeholder = { Text(stringResource(S.string.cr_reason)) },
                            singleLine = true
                        )
                    }
                    TextButton(enabled = (points.toIntOrNull() ?: 0) != 0 && reason.isNotBlank(), onClick = {
                        scope.launch {
                            repo.creditAdjust(userId, points.toInt(), reason.trim()).onSuccess {
                                points = ""
                                reason = ""
                                onChanged()
                                repo.creditBreakdown(userId, from, to).onSuccess { data = it }
                            }.onFailure { error = it.message }
                        }
                    }) { Text(stringResource(S.string.cr_give_button)) }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(S.string.cr_leave_out), modifier = Modifier.weight(1f))
                        Switch(checked = hidden, onCheckedChange = { h ->
                            scope.launch {
                                repo.leaderboardHide(userId, h).onSuccess {
                                    hidden = h
                                    onChanged()
                                }.onFailure { error = it.message }
                            }
                        })
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

// ---------------------------------------------------------------- Settings → Credits & leaderboard (§4.5 11.1)

@Composable
fun CreditSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { all ->
            val (v, ver) = all["credits"] ?: (JsonObject(emptyMap()) to 0)
            cfg = v
            version = ver
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.cr_settings_title), onBack = onBack)
        val a = cfg
        if (a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun obj(k: String) = a[k] as? JsonObject ?: JsonObject(emptyMap())
        fun bool(o: JsonObject, k: String, d: Boolean) = (o[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: d
        fun int(o: JsonObject, k: String, d: Int) = (o[k] as? JsonPrimitive)?.content?.toIntOrNull() ?: d
        fun edit(k: String, v: JsonElement) {
            cfg = JsonObject(a + (k to v))
            saved = false
        }
        fun editIn(k: String, sub: String, v: JsonElement) = edit(k, JsonObject(obj(k) + (sub to v)))
        val pts = obj("points")
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            RowGroup(
                rows = listOf(
                    {
                        ListLine(title = stringResource(S.string.cr_set_on), sub = stringResource(S.string.cr_set_on_d)) {
                            Switch(checked = bool(a, "enabled", true), onCheckedChange = { edit("enabled", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            SectionCard(stringResource(S.string.cr_set_kinds)) {
                Text(stringResource(S.string.cr_set_kinds_d), style = At.type.bodySmall, color = c.textMuted)
                CreditKinds.defaults.forEach { (kind, p0, cap0) ->
                    val o = pts[kind] as? JsonObject ?: JsonObject(emptyMap())
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(creditKindName(kind), style = At.type.body, modifier = Modifier.weight(1f))
                        NumberBox(int(o, "p", p0)) { v -> editIn("points", kind, JsonObject(o + ("p" to JsonPrimitive(v)))) }
                        NumberBox(int(o, "cap", cap0)) { v ->
                            editIn("points", kind, JsonObject(o + ("cap" to JsonPrimitive(v.coerceAtLeast(0)))))
                        }
                    }
                }
                Text(stringResource(S.string.cr_set_cols), style = At.type.bodySmall, color = c.textMuted)
            }
            val winner = obj("winner")
            val nudge = obj("nudge")
            RowGroup(
                rows = listOf(
                    {
                        ListLine(title = stringResource(S.string.cr_set_winner), sub = stringResource(S.string.cr_set_winner_d)) {
                            Switch(checked = bool(winner, "on", true), onCheckedChange = { editIn("winner", "on", JsonPrimitive(it)) })
                        }
                    },
                    {
                        ListLine(title = stringResource(S.string.cr_set_rank), sub = null) {
                            Switch(checked = bool(a, "rank_on", true), onCheckedChange = { edit("rank_on", JsonPrimitive(it)) })
                        }
                    },
                    {
                        ListLine(title = stringResource(S.string.cr_set_nudge), sub = stringResource(S.string.cr_set_nudge_d)) {
                            Switch(checked = bool(nudge, "on", true), onCheckedChange = { editIn("nudge", "on", JsonPrimitive(it)) })
                        }
                    },
                    {
                        ListLine(title = stringResource(S.string.cr_set_badges), sub = null) {
                            Switch(checked = bool(a, "badges", true), onCheckedChange = { edit("badges", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.cr_set_streak), style = At.type.body, modifier = Modifier.weight(1f))
                NumberBox(int(a, "streak_need", 50)) { v -> edit("streak_need", JsonPrimitive(v.coerceAtLeast(1))) }
            }
            Text(stringResource(S.string.cr_set_levels), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.act_saved), c.ok, icon = AtIcons.Check)
            Button(enabled = !busy, onClick = {
                busy = true
                error = null
                scope.launch {
                    repo.setSetting("credits", JsonObject(a), version).onSuccess {
                        saved = true
                        version += 1
                    }.onFailure { error = it.message }
                    busy = false
                }
            }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
        }
    }
}

@Composable
private fun NumberBox(value: Int, onChange: (Int) -> Unit) {
    var text by remember(value) { mutableStateOf(value.toString()) }
    OutlinedTextField(
        text,
        { v ->
            text = v.latinDigits().filter { it.isDigit() || it == '-' }.take(6)
            text.toIntOrNull()?.let(onChange)
        },
        Modifier.width(76.dp),
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
    )
}
