package com.sparcleads.atracker

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.HelpArticle
import com.sparcleads.atracker.core.model.HelpBundle
import com.sparcleads.atracker.core.model.HelpNote
import com.sparcleads.atracker.core.model.HelpSettings
import com.sparcleads.atracker.core.model.HelpTour
import com.sparcleads.atracker.core.model.PracticeStatus
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

private fun hpBangla() = java.util.Locale.getDefault().language == "bn"

private fun hpCategory(key: String): Int = when (key) {
    "getting_started" -> S.string.help_cat_getting_started
    "leads" -> S.string.help_cat_leads
    "calls" -> S.string.help_cat_calls
    "follow_ups" -> S.string.help_cat_follow_ups
    "admission" -> S.string.help_cat_admission
    "fees" -> S.string.help_cat_fees
    "reports" -> S.string.help_cat_reports
    "settings" -> S.string.help_cat_settings
    else -> S.string.help_cat_troubleshooting
}

private fun hpTourName(screen: String?): Int = when (screen) {
    "home" -> S.string.help_tour_home
    "leads" -> S.string.help_tour_leads
    "lead" -> S.string.help_tour_lead
    else -> S.string.help_tour_other
}

private fun hpTask(key: String): Int = when (key) {
    "call_new_lead" -> S.string.pr_task_call_new_lead
    "set_next_call" -> S.string.pr_task_set_next_call
    "move_to_visit" -> S.string.pr_task_move_to_visit
    else -> S.string.pr_task_mark_not_now
}

/** What Help opens on top of the list. */
private sealed interface HelpOpen {
    data class Article(val a: HelpArticle) : HelpOpen
    data class Note(val n: HelpNote) : HelpOpen
}

/** More → Help & tours (§1.32, D245): search, the institution's pages, articles, tours to replay and practice mode. */
@Composable
fun HelpScreen(
    leads: LeadRepository,
    practice: PracticeStatus?,
    onEnterPractice: (String) -> Unit,
    onLeavePractice: () -> Unit,
    onPracticeReset: () -> Unit,
    onBack: () -> Unit,
    onResetAll: (suspend () -> Result<Unit>)? = null
) {
    var bundle by remember { mutableStateOf<HelpBundle?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var query by remember { mutableStateOf("") }
    var open by remember { mutableStateOf<HelpOpen?>(null) }
    var tour by remember { mutableStateOf<HelpTour?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var resetAsk by remember { mutableStateOf(false) }
    var resetAllAsk by remember { mutableStateOf(false) }
    var resetAllDone by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        leads.helpBundle(BuildConfig.VERSION_CODE).onSuccess {
            bundle = it
            loadError = null
        }.onFailure { loadError = it.message }
    }
    when (val o = open) {
        is HelpOpen.Article -> {
            var voted by remember(o.a.key) { mutableStateOf<Boolean?>(null) }
            BackHandler { open = null }
            HelpArticleBody(o.a.title(hpBangla()), o.a.body(hpBangla()), o.a.videoUrl, canVote = true, voted = voted, onVote = {
                    helpful,
                    comment
                ->
                voted = helpful
                scope.launch { leads.helpVote(o.a.key, helpful, comment) }
            }, onBack = { open = null })
            return
        }
        is HelpOpen.Note -> {
            BackHandler { open = null }
            HelpArticleBody(o.n.title(hpBangla()), o.n.body(hpBangla()), null, canVote = false, voted = null, onVote = { _, _ ->
            }, onBack = {
                open = null
            })
            return
        }
        null -> Unit
    }
    BackHandler(onBack = onBack)
    tour?.let { t ->
        TourSheet(t) {
            tour = null
            scope.launch { leads.markTourSeen(t.key, t.version) }
        }
    }
    if (resetAsk) {
        AlertDialog(
            onDismissRequest = { resetAsk = false },
            title = { Text(stringResource(S.string.pr_reset_q)) },
            text = { Text(stringResource(S.string.pr_reset_body)) },
            confirmButton = {
                TextButton(onClick = {
                    resetAsk = false
                    onPracticeReset()
                }) { Text(stringResource(S.string.pr_reset)) }
            },
            dismissButton = { TextButton(onClick = { resetAsk = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    if (resetAllAsk) {
        AlertDialog(
            onDismissRequest = { resetAllAsk = false },
            title = { Text(stringResource(S.string.pr_reset_all_q)) },
            text = { Text(stringResource(S.string.pr_reset_all_body)) },
            confirmButton = {
                TextButton(onClick = {
                    resetAllAsk = false
                    busy = true
                    error = null
                    scope.launch {
                        onResetAll?.invoke()?.onSuccess { resetAllDone = true }?.onFailure { error = it.message }
                        busy = false
                    }
                }) { Text(stringResource(S.string.pr_reset_all)) }
            },
            dismissButton = { TextButton(onClick = { resetAllAsk = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    HelpBody(
        bundle = bundle,
        practice = practice,
        query = query,
        loadError = loadError,
        busy = busy,
        error = error,
        onQuery = { query = it.take(60) },
        onArticle = { open = HelpOpen.Article(it) },
        onNote = { open = HelpOpen.Note(it) },
        onTour = { tour = it },
        onPractice = {
            busy = true
            error = null
            scope.launch {
                leads.practiceEnter().onSuccess { id -> onEnterPractice(id) }.onFailure { error = it.message }
                busy = false
            }
        },
        onLeave = onLeavePractice,
        onReset = { resetAsk = true },
        onResetAll = if (onResetAll != null) ({ resetAllAsk = true }) else null,
        resetAllDone = resetAllDone,
        onRetry = {
            loadError = null
            tries++
        },
        onBack = onBack
    )
}

@Composable
internal fun HelpBody(
    bundle: HelpBundle?,
    practice: PracticeStatus?,
    query: String,
    loadError: String?,
    busy: Boolean,
    error: String?,
    onQuery: (String) -> Unit,
    onArticle: (HelpArticle) -> Unit,
    onNote: (HelpNote) -> Unit,
    onTour: (HelpTour) -> Unit,
    onPractice: () -> Unit,
    onLeave: () -> Unit,
    onReset: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    onResetAll: (() -> Unit)? = null,
    resetAllDone: Boolean = false
) {
    val c = At.colors
    val bangla = hpBangla()
    AtScreen(stringResource(S.string.help_title), onBack = onBack) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtSearchField(query, onQuery, stringResource(S.string.help_search), Modifier.border(1.dp, c.outline, AtShape.control))
            if (loadError != null) SetLoadFailed(loadError, onRetry)
            if (bundle == null && loadError == null) SetLoading()
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            if (bundle != null && query.isNotBlank()) {
                val found = bundle.search(query)
                if (found.isEmpty()) Text(stringResource(S.string.help_nothing), style = At.type.body, color = c.textMuted)
                if (found.isNotEmpty()) {
                    RowGroup(
                        rows = found.map<HelpArticle, @Composable () -> Unit> { a ->
                            {
                                NavRow(
                                    a.title(
                                        bangla
                                    ),
                                    subtitle = stringResource(hpCategory(a.category)),
                                    icon = AtIcons.FileText,
                                    tone = c.info,
                                    onClick = {
                                        onArticle(a)
                                    }
                                )
                            }
                        }
                    )
                }
            }
            if (bundle != null && query.isBlank()) {
                if (practice != null && (practice.available || practice.inPractice)) {
                    PracticeCard(practice, busy, onPractice, onLeave, onReset, onResetAll, resetAllDone)
                }
                if (bundle.notes.isNotEmpty()) {
                    CapText(stringResource(S.string.help_ours), Modifier.padding(start = 4.dp, top = 4.dp))
                    RowGroup(
                        rows = bundle.notes.map<HelpNote, @Composable () -> Unit> { n ->
                            { NavRow(n.title(bangla), icon = AtIcons.Building2, tone = c.ok, onClick = { onNote(n) }) }
                        }
                    )
                }
                if (bundle.articles.isEmpty() && bundle.notes.isEmpty()) {
                    Text(stringResource(S.string.help_empty), style = At.type.body, color = c.textMuted)
                }
                HelpBundle.categories.forEach { cat ->
                    val inCat = bundle.articles.filter { it.category == cat }
                    if (inCat.isNotEmpty()) {
                        CapText(stringResource(hpCategory(cat)), Modifier.padding(start = 4.dp, top = 4.dp))
                        RowGroup(
                            rows = inCat.map<HelpArticle, @Composable () -> Unit> { a ->
                                { NavRow(a.title(bangla), icon = AtIcons.FileText, tone = c.info, onClick = { onArticle(a) }) }
                            }
                        )
                    }
                }
                val tours = bundle.tours.filter { it.steps.isNotEmpty() }
                if (tours.isNotEmpty()) {
                    CapText(stringResource(S.string.help_tours), Modifier.padding(start = 4.dp, top = 4.dp))
                    RowGroup(
                        rows = tours.map<HelpTour, @Composable () -> Unit> { t ->
                            {
                                NavRow(
                                    stringResource(hpTourName(t.screen)),
                                    subtitle = stringResource(S.string.help_tour_steps, t.steps.size),
                                    icon = AtIcons.Sparkles,
                                    tone = c.ai,
                                    trailing = { Pill(stringResource(S.string.help_play), c.ai) },
                                    onClick = { onTour(t) }
                                )
                            }
                        }
                    )
                }
                if (bundle.tips.isNotEmpty()) {
                    CapText(stringResource(S.string.help_tips), Modifier.padding(start = 4.dp, top = 4.dp))
                    bundle.tips.forEach { tip ->
                        AtCard(
                            onClick = tip.articleKey?.let { k ->
                                bundle.articles.firstOrNull { it.key == k }
                            }?.let { a -> { onArticle(a) } }
                        ) {
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Icon(AtIcons.Info, null, Modifier.size(18.dp), tint = c.info.fg)
                                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(tip.title(bangla), style = At.type.name, color = c.text)
                                    Text(tip.body(bangla), style = At.type.bodySmall, color = c.textBody)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PracticeCard(
    p: PracticeStatus,
    busy: Boolean,
    onOpen: () -> Unit,
    onLeave: () -> Unit,
    onReset: () -> Unit,
    onResetAll: (() -> Unit)?,
    resetAllDone: Boolean
) {
    val c = At.colors
    AtCard(color = c.ai.bg, border = null) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.GraduationCap, null, Modifier.size(20.dp), tint = c.ai.fg)
            Text(stringResource(S.string.pr_title), style = At.type.title, color = c.text, modifier = Modifier.weight(1f))
            if (p.checklistOn) Pill(stringResource(S.string.pr_done_n, p.done), c.ai)
        }
        Text(stringResource(if (p.inPractice) S.string.pr_in_practice else S.string.pr_body), style = At.type.bodySmall, color = c.textBody)
        if (p.checklistOn) {
            CapText(stringResource(S.string.pr_checklist))
            PracticeStatus.TASKS.forEach { t ->
                val done = t in p.tasks
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(
                        if (done) AtIcons.CircleCheck else AtIcons.SquareCheck,
                        null,
                        Modifier.size(16.dp),
                        tint = if (done) c.ok.fg else c.textFaint
                    )
                    Text(stringResource(hpTask(t)), style = At.type.bodySmall, color = if (done) c.textMuted else c.text)
                }
            }
        }
        if (p.inPractice) {
            AtButton(
                stringResource(S.string.pr_leave, (if (hpBangla()) p.liveNameBn else null) ?: p.liveName.orEmpty()),
                onLeave,
                Modifier.fillMaxWidth(),
                icon = AtIcons.ArrowLeft,
                enabled = !busy
            )
            AtButton(
                stringResource(S.string.pr_reset),
                onReset,
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Outline,
                icon = AtIcons.RotateCcw,
                enabled = !busy
            )
            if (onResetAll != null) {
                AtButton(
                    stringResource(S.string.pr_reset_all),
                    onResetAll,
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.DangerOutline,
                    enabled = !busy
                )
                if (resetAllDone) Text(stringResource(S.string.pr_reset_all_done), style = At.type.bodySmall, color = c.ok.fg)
            }
        } else {
            AtButton(stringResource(S.string.pr_open), onOpen, Modifier.fillMaxWidth(), icon = AtIcons.ArrowRight, enabled = !busy)
        }
    }
}

@Composable
internal fun HelpArticleBody(
    title: String,
    body: String,
    videoUrl: String?,
    canVote: Boolean,
    voted: Boolean?,
    onVote: (Boolean, String?) -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val context = LocalContext.current
    var askWhy by remember { mutableStateOf(false) }
    var comment by remember { mutableStateOf("") }
    AtScreen(title, onBack = onBack) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtCard {
                body.split("\n\n").filter { it.isNotBlank() }.forEach { para ->
                    Text(para.trim(), style = At.type.body, color = c.textBody)
                }
            }
            if (videoUrl != null) {
                AtButton(stringResource(S.string.help_watch), {
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(videoUrl))) }
                }, Modifier.fillMaxWidth(), kind = ButtonKind.Tonal, icon = AtIcons.ExternalLink)
            }
            if (canVote) {
                AtCard {
                    if (voted != null && !askWhy) {
                        Text(stringResource(S.string.help_thanks), style = At.type.body, color = c.ok.fg)
                    } else if (askWhy) {
                        SetField(stringResource(S.string.help_what_missing), comment, { comment = it.take(200) }, single = false)
                        AtButton(stringResource(S.string.help_send), {
                            onVote(false, comment.ifBlank { null })
                            askWhy = false
                        }, Modifier.fillMaxWidth())
                    } else {
                        Text(stringResource(S.string.help_helpful_q), style = At.type.label, color = c.text)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            AtButton("👍 " + stringResource(S.string.help_yes), {
                                onVote(true, null)
                            }, Modifier.weight(1f), kind = ButtonKind.Outline)
                            AtButton("👎 " + stringResource(S.string.help_no), {
                                askWhy = true
                            }, Modifier.weight(1f), kind = ButtonKind.Outline)
                        }
                    }
                }
            }
        }
    }
}

/** One tour as a sheet of short steps; closing it any way counts as seen. */
@Composable
internal fun TourSheet(tour: HelpTour, startAt: Int = 0, onFinish: () -> Unit) {
    var step by remember(tour.key) { mutableIntStateOf(startAt) }
    val s = tour.steps.getOrNull(step) ?: return
    val last = step == tour.steps.lastIndex
    val c = At.colors
    AtSheet(
        s.title(hpBangla()),
        onDismiss = onFinish,
        subtitle = stringResource(S.string.tour_step, step + 1, tour.steps.size),
        buttons = {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (!last) AtButton(stringResource(S.string.tour_skip), onFinish, Modifier.weight(1f), kind = ButtonKind.Ghost)
                AtButton(
                    stringResource(if (last) S.string.tour_done else S.string.tour_next),
                    { if (last) onFinish() else step++ },
                    Modifier.weight(1f)
                )
            }
        }
    ) {
        Text(s.body(hpBangla()), style = At.type.body, color = c.textBody)
    }
}

/** Shown under the header while in the practice space. */
@Composable
internal fun PracticeBanner(p: PracticeStatus, onLeave: () -> Unit) {
    Banner(
        stringResource(S.string.pr_banner),
        At.colors.ai,
        icon = AtIcons.GraduationCap,
        action = stringResource(S.string.pr_leave, (if (hpBangla()) p.liveNameBn else null) ?: p.liveName.orEmpty()),
        onAction = onLeave
    )
}

// ---------------------------------------------------------------------------
// Settings → Institution → Help & tours
// ---------------------------------------------------------------------------

@Composable
fun HelpSettingsScreen(leads: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var base by remember { mutableStateOf<Pair<HelpSettings, Int>?>(null) }
    var notes by remember { mutableStateOf<List<HelpNote>?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf<HelpNote?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        leads.settings().onSuccess { all ->
            val (v, ver) = all["help"] ?: (JsonObject(emptyMap()) to 0)
            fun b(k: String) = (v[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: true
            base = HelpSettings(b("tours_on"), b("practice_on"), b("practice_checklist_on"), b("show_tips")) to ver
            loadError = null
        }.onFailure { loadError = it.message }
        leads.helpBundle(BuildConfig.VERSION_CODE).onSuccess { notes = it.notes }
    }
    fun save(next: HelpSettings) {
        val (_, ver) = base ?: return
        busy = true
        error = null
        scope.launch {
            val value = JsonObject(
                mapOf(
                    "tours_on" to JsonPrimitive(next.toursOn),
                    "practice_on" to JsonPrimitive(next.practiceOn),
                    "practice_checklist_on" to JsonPrimitive(next.checklistOn),
                    "show_tips" to JsonPrimitive(next.showTips)
                )
            )
            leads.setSetting("help", value, ver).onSuccess { base = next to ver + 1 }.onFailure { error = it.message }
            busy = false
        }
    }
    editing?.let { n ->
        HelpNoteSheet(n, busy, error, onSave = { saved ->
            busy = true
            error = null
            scope.launch {
                leads.helpNoteSave(saved.id.ifBlank { null }, saved).onSuccess {
                    editing = null
                    tries++
                }.onFailure { error = it.message }
                busy = false
            }
        }, onDismiss = {
            editing = null
            error = null
        })
    }
    HelpSettingsBody(
        settings = base?.first,
        notes = notes,
        loadError = loadError,
        busy = busy,
        error = if (editing == null) error else null,
        onChange = ::save,
        onNote = { editing = it },
        onAdd = { editing = HelpNote("", "", "") },
        onRetry = {
            loadError = null
            tries++
        },
        onBack = onBack
    )
}

@Composable
internal fun HelpSettingsBody(
    settings: HelpSettings?,
    notes: List<HelpNote>?,
    loadError: String?,
    busy: Boolean,
    error: String?,
    onChange: (HelpSettings) -> Unit,
    onNote: (HelpNote) -> Unit,
    onAdd: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bangla = hpBangla()
    AtScreen(stringResource(S.string.hs_title), onBack = onBack, subtitle = stringResource(S.string.hs_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) SetLoadFailed(loadError, onRetry)
            if (settings == null && loadError == null) SetLoading()
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            if (settings != null) {
                RowGroup(
                    rows = listOf(
                        {
                            SetSwitchLine(stringResource(S.string.hs_tours), null, settings.toursOn, !busy) {
                                onChange(settings.copy(toursOn = it))
                            }
                        },
                        {
                            SetSwitchLine(stringResource(S.string.hs_tips), null, settings.showTips, !busy) {
                                onChange(settings.copy(showTips = it))
                            }
                        },
                        {
                            SetSwitchLine(
                                stringResource(S.string.hs_practice),
                                stringResource(S.string.hs_practice_sub),
                                settings.practiceOn,
                                !busy
                            ) {
                                onChange(settings.copy(practiceOn = it))
                            }
                        },
                        {
                            SetSwitchLine(stringResource(S.string.hs_checklist), null, settings.checklistOn, !busy && settings.practiceOn) {
                                onChange(settings.copy(checklistOn = it))
                            }
                        }
                    )
                )
                CapText(stringResource(S.string.hs_notes), Modifier.padding(start = 4.dp, top = 4.dp))
                Text(
                    stringResource(S.string.hs_notes_sub),
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    modifier = Modifier.padding(start = 4.dp)
                )
                val list = notes.orEmpty()
                if (notes != null && list.isEmpty()) {
                    Text(
                        stringResource(S.string.hs_no_notes),
                        style = At.type.bodySmall,
                        color = c.textMuted,
                        modifier = Modifier.padding(start = 4.dp)
                    )
                }
                if (list.isNotEmpty()) {
                    RowGroup(
                        rows = list.map<HelpNote, @Composable () -> Unit> { n ->
                            {
                                NavRow(
                                    n.title(bangla),
                                    icon = AtIcons.FileText,
                                    tone = c.ok,
                                    trailing = if (n.status != "published") {
                                        { Pill(stringResource(S.string.hs_hidden), c.neutral) }
                                    } else {
                                        null
                                    },
                                    onClick = { onNote(n) }
                                )
                            }
                        }
                    )
                }
                AtButton(
                    stringResource(S.string.hs_add_note),
                    onAdd,
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Tonal,
                    icon = AtIcons.Plus,
                    enabled = !busy
                )
            }
        }
    }
}

@Composable
internal fun HelpNoteSheet(note: HelpNote, busy: Boolean, error: String?, onSave: (HelpNote) -> Unit, onDismiss: () -> Unit) {
    var n by remember(note.id) { mutableStateOf(note) }
    val ok = n.titleEn.isNotBlank() && n.titleBn.isNotBlank()
    AtSheet(
        stringResource(S.string.hs_note_title),
        onDismiss = onDismiss,
        buttons = { AtButton(stringResource(S.string.common_save), { onSave(n) }, Modifier.fillMaxWidth(), enabled = ok && !busy) }
    ) {
        SetField(stringResource(S.string.hs_title_bn), n.titleBn, { n = n.copy(titleBn = it.take(120)) })
        SetField(stringResource(S.string.hs_title_en), n.titleEn, { n = n.copy(titleEn = it.take(120)) })
        SetField(stringResource(S.string.hs_body_bn), n.bodyBn, { n = n.copy(bodyBn = it.take(20000)) }, single = false)
        SetField(stringResource(S.string.hs_body_en), n.bodyEn, { n = n.copy(bodyEn = it.take(20000)) }, single = false)
        SetSwitchLine(stringResource(S.string.hs_show), null, n.status == "published") {
            n = n.copy(status = if (it) "published" else "draft")
        }
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

/** A member's practice checklist in Members (`practice_progress_of`, D275). */
@Composable
internal fun PracticeProgress(done: Map<String, String>) {
    val c = At.colors
    CapText(stringResource(S.string.pr_member_cap, PracticeStatus.TASKS.count { it in done }))
    PracticeStatus.TASKS.forEach { t ->
        val ok = t in done
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(if (ok) AtIcons.CircleCheck else AtIcons.SquareCheck, null, Modifier.size(16.dp), tint = if (ok) c.ok.fg else c.textFaint)
            Text(stringResource(hpTask(t)), style = At.type.bodySmall, color = if (ok) c.textMuted else c.text)
        }
    }
}
