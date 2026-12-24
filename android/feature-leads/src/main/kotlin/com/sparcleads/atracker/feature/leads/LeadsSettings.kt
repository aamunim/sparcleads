package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.ListDesignPrefs
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BoardConfig
import com.sparcleads.atracker.core.model.CallLockConfig
import com.sparcleads.atracker.core.model.DoubleCallConfig
import com.sparcleads.atracker.core.model.FilterField
import com.sparcleads.atracker.core.model.LeadCardsConfig
import com.sparcleads.atracker.core.model.LeadFilterSettings
import com.sparcleads.atracker.core.model.LeadFiltersConfig
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.NotificationKind
import com.sparcleads.atracker.core.model.NotificationsConfig
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.SharedFilter
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.model.VisitConfig
import com.sparcleads.atracker.core.model.WebAccessConfig
import com.sparcleads.atracker.core.model.WebAccessInfo
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.DotLine
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

// Settings → Leads, first part (D234): Pipeline board (§2.7) and Campus visit (§2.43 §10.1). Both
// settings already exist on the server; these screens edit them through set_setting.

/** The save bar of a settings screen: a note (saved / problem / hint) and Save. */
@Composable
internal fun SettingsSaveBar(saved: Boolean, problem: Int?, enabled: Boolean, onSave: () -> Unit, hint: Int = S.string.is_save_hint) {
    val c = At.colors
    BottomActionBar {
        Text(
            stringResource(
                when {
                    saved -> S.string.ls_saved
                    problem != null -> problem
                    else -> hint
                }
            ),
            style = At.type.bodySmall,
            color = when {
                saved -> c.ok.fg
                problem != null -> c.danger.fg
                else -> c.textMuted
            },
            modifier = Modifier.weight(1f)
        )
        AtButton(stringResource(S.string.common_save), onSave, enabled = enabled && problem == null)
    }
}

/** Loads one setting, keeps a draft, saves with its version. */
@Composable
internal fun <T> rememberSetting(repo: LeadRepository, key: String, parse: (JsonObject) -> T, write: (T) -> JsonObject): SettingState<T> {
    val state = remember { SettingState<T>() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(state.tries) {
        repo.settings().onSuccess { all ->
            val (value, version) = all[key] ?: (JsonObject(emptyMap()) to 0)
            state.loaded = parse(value)
            state.draft = state.loaded
            state.version = version
            state.loadError = null
        }.onFailure { state.loadError = it.message }
    }
    state.save = {
        state.draft?.let { d ->
            state.busy = true
            scope.launch {
                repo.setSetting(key, write(d), state.version)
                    .onSuccess {
                        state.saved = true
                        state.tries++
                    }.onFailure { state.error = it.message }
                state.busy = false
            }
        }
    }
    return state
}

internal class SettingState<T> {
    var loaded by mutableStateOf<T?>(null)
    var draft by mutableStateOf<T?>(null)
    var version by mutableIntStateOf(0)
    var loadError by mutableStateOf<String?>(null)
    var error by mutableStateOf<String?>(null)
    var saved by mutableStateOf(false)
    var busy by mutableStateOf(false)
    var tries by mutableIntStateOf(0)
    var save: () -> Unit = {}

    fun edit(v: T) {
        draft = v
        saved = false
        error = null
    }
}

// --------------------------------------------------------------------------------- Pipeline board

@Composable
fun BoardSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "board", BoardConfig::from) { it.toJson() }
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var people by remember { mutableStateOf<List<MemberRow>>(emptyList()) }
    LaunchedEffect(Unit) {
        repo.memberChoices().onSuccess {
            roles = it.roles
            people = it.members
        }
    }
    BoardSettingsBody(
        cfg = s.draft,
        roles = roles,
        people = people,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

@Composable
fun BoardSettingsBody(
    cfg: BoardConfig?,
    roles: List<RoleChoice>,
    people: List<MemberRow>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (BoardConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ls_board_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ls_board_sub),
        bottomBar = if (cfg != null) {
            {
                SettingsSaveBar(
                    saved,
                    when (cfg.problem()) {
                        "roles" -> S.string.ls_board_need_role
                        "users" -> S.string.ls_board_need_person
                        else -> null
                    },
                    changed && !busy,
                    onSave
                )
            }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.ls_board_on),
                            stringResource(if (cfg.enabled) S.string.ls_board_on_yes else S.string.ls_board_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                if (cfg.enabled) {
                    CapText(stringResource(S.string.ls_board_cols_cap))
                    RowGroup(
                        rows = listOf {
                            SwitchLine(
                                stringResource(S.string.ls_board_closed),
                                stringResource(if (cfg.closedColumns) S.string.ls_board_closed_yes else S.string.ls_board_closed_no),
                                cfg.closedColumns
                            ) { onChange(cfg.copy(closedColumns = it)) }
                        }
                    )
                    Text(stringResource(S.string.ls_board_cols_note), style = At.type.bodySmall, color = c.textMuted)

                    CapText(stringResource(S.string.ls_board_who_cap))
                    Segmented(
                        listOf(
                            "all" to stringResource(S.string.ls_board_who_all),
                            "roles" to stringResource(S.string.ls_board_who_roles),
                            "users" to stringResource(S.string.ls_board_who_users)
                        ),
                        cfg.mode,
                        { onChange(cfg.copy(mode = it)) }
                    )
                    when (cfg.mode) {
                        "roles" -> RowGroup(
                            rows = roles.filter { it.key != "admin" }.map<RoleChoice, @Composable () -> Unit> { r ->
                                {
                                    ListLine(title = localName(r.name, r.nameBn), sub = null) {
                                        Switch(checked = r.key in cfg.roles, onCheckedChange = { onChange(cfg.toggleRole(r.key)) })
                                    }
                                }
                            }
                        )
                        "users" -> RowGroup(
                            rows = people.filter { it.roleKey != "admin" }
                                .map<MemberRow, @Composable () -> Unit> { p ->
                                    {
                                        ListLine(
                                            title = p.name ?: p.email ?: p.phone ?: "—",
                                            sub = p.roleNameBn?.takeIf { bnUi() } ?: p.roleName
                                        ) {
                                            Switch(checked = p.userId in cfg.userIds, onCheckedChange = {
                                                onChange(cfg.toggleUser(p.userId))
                                            })
                                        }
                                    }
                                }
                        )
                        else -> Unit
                    }
                    Text(
                        stringResource(if (cfg.mode == "all") S.string.ls_board_who_all_note else S.string.ls_board_admins_always),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
            }
        }
    }
}

private fun bnUi() = java.util.Locale.getDefault().language == "bn"

// --------------------------------------------------------------------------------- Campus visit

@Composable
fun VisitSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "campus_visit", VisitConfig::from) { it.toJson() }
    VisitSettingsBody(
        cfg = s.draft,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

private fun missedLabel(days: Int?) = when (days) {
    1 -> S.string.ls_visit_missed_1
    2 -> S.string.ls_visit_missed_2
    3 -> S.string.ls_visit_missed_3
    7 -> S.string.ls_visit_missed_7
    else -> S.string.ls_visit_missed_none
}

@Composable
fun VisitSettingsBody(
    cfg: VisitConfig?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (VisitConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ls_visit_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ls_visit_sub),
        bottomBar = if (cfg != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.ls_visit_on),
                            stringResource(if (cfg.enabled) S.string.ls_visit_on_yes else S.string.ls_visit_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                if (cfg.enabled) {
                    CapText(stringResource(S.string.ls_visit_came_cap))
                    RowGroup(
                        rows = listOf {
                            SwitchLine(
                                stringResource(S.string.ls_visit_move),
                                stringResource(if (cfg.visitedMovesToInterested) S.string.ls_visit_move_yes else S.string.ls_visit_move_no),
                                cfg.visitedMovesToInterested
                            ) { onChange(cfg.copy(visitedMovesToInterested = it)) }
                        }
                    )
                    CapText(stringResource(S.string.ls_visit_missed_cap))
                    RowGroup(
                        rows = VisitConfig.MISSED_DAYS.map<Int?, @Composable () -> Unit> { d ->
                            {
                                ListLine(
                                    title = stringResource(missedLabel(d)),
                                    sub = null,
                                    onClick = { onChange(cfg.copy(missedDays = d)) },
                                    leading = {
                                        RadioButton(selected = cfg.missedDays == d, onClick = { onChange(cfg.copy(missedDays = d)) })
                                    }
                                )
                            }
                        }
                    )
                    Text(stringResource(S.string.ls_visit_missed_note), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }
}

// --------------------------------------------------------------------------------- Lead cards (D235)

@Composable
fun LeadCardsSettingsScreen(repo: LeadRepository, onCardDesign: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val s = rememberSetting(repo, "lead_cards", LeadCardsConfig::from) { it.toJson() }
    var stages by remember { mutableStateOf<List<Stage>>(emptyList()) }
    LaunchedEffect(Unit) { repo.lookups().onSuccess { stages = it.stages } }
    val mine by ListDesignPrefs.design(context).collectAsState()
    var design by remember { mutableStateOf<String?>(null) }
    var designBusy by remember { mutableStateOf(false) }
    var designDone by remember { mutableStateOf<Int?>(null) }
    var designError by remember { mutableStateOf<String?>(null) }
    LeadCardsSettingsBody(
        cfg = s.draft,
        stages = stages,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        design = design ?: mine,
        designBusy = designBusy,
        designDone = designDone,
        designError = designError,
        onChange = { s.edit(it) },
        onDesign = {
            design = it
            designDone = null
        },
        onDesignAll = { d ->
            designBusy = true
            designError = null
            scope.launch {
                repo.setListDesignAll(d).onSuccess {
                    designDone = it
                    ListDesignPrefs.save(context, d)
                }.onFailure { designError = it.message }
                designBusy = false
            }
        },
        onSave = s.save,
        onRetry = { s.tries++ },
        onCardDesign = onCardDesign,
        onBack = onBack
    )
}

private fun staleLabel(days: Int) = if (days == 0) S.string.lc_stale_off else null

@Composable
fun LeadCardsSettingsBody(
    cfg: LeadCardsConfig?,
    stages: List<Stage>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    design: String,
    designBusy: Boolean,
    designDone: Int?,
    designError: String?,
    onChange: (LeadCardsConfig) -> Unit,
    onDesign: (String) -> Unit,
    onDesignAll: (String) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onCardDesign: () -> Unit = {},
    onBack: () -> Unit
) {
    val c = At.colors
    var confirm by remember { mutableStateOf(false) }
    if (confirm) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            shape = AtShape.dialog,
            containerColor = c.surface,
            title = { Text(stringResource(S.string.lc_design_confirm_t), style = At.type.heading) },
            text = { Text(stringResource(S.string.lc_design_confirm_b), style = At.type.body, color = c.textBody) },
            confirmButton = {
                AtButton(stringResource(S.string.lc_design_all), {
                    confirm = false
                    onDesignAll(design)
                }, compact = true)
            },
            dismissButton = {
                AtButton(stringResource(S.string.common_cancel), { confirm = false }, kind = ButtonKind.Ghost, compact = true)
            }
        )
    }
    AtScreen(
        stringResource(S.string.lc_title),
        onBack = onBack,
        subtitle = stringResource(S.string.lc_sub),
        bottomBar = if (cfg != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)

                RowGroup(
                    rows = listOf {
                        ListLine(
                            title = stringResource(S.string.cd_title),
                            sub = stringResource(S.string.cd_sub),
                            leading = { Icon(AtIcons.SlidersHorizontal, null, tint = c.primary) },
                            onClick = onCardDesign
                        ) { Icon(AtIcons.ChevronRight, null, tint = c.textMuted) }
                    }
                )

                CapText(stringResource(S.string.lc_stale_cap))
                Row(
                    Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    LeadCardsConfig.STALE_DAYS.forEach { d ->
                        FilterPill(
                            staleLabel(d)?.let { stringResource(it) } ?: stringResource(S.string.lc_stale_days, d),
                            cfg.staleDays == d,
                            { onChange(cfg.copy(staleDays = d)) }
                        )
                    }
                }
                Column(
                    Modifier.fillMaxWidth().clip(AtShape.card).background(c.surface).border(1.dp, c.outline, AtShape.card).padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    CapText(stringResource(S.string.lc_preview))
                    if (cfg.staleDays > 0) {
                        DotLine(stringResource(S.string.lcard_stale, cfg.staleDays), c.warn.fg)
                    } else {
                        DotLine(stringResource(S.string.lc_stale_none), c.ok.fg)
                    }
                    DotLine(stringResource(S.string.lcard_not_called), c.textFaint)
                }
                Text(stringResource(S.string.lc_stale_help), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.lc_papers_cap))
                val open = stages.filter { it.isOpen && it.isActive }.sortedBy { it.sortOrder }
                val auto = LeadCardsConfig.autoStage(stages)
                val choices: List<Pair<String, String>> = buildList {
                    add(
                        LeadCardsConfig.AUTO to stringResource(
                            S.string.lc_papers_auto,
                            auto?.displayName() ?: stringResource(S.string.lc_papers_auto_none)
                        )
                    )
                    open.forEach { add(it.id to it.displayName()) }
                    add(LeadCardsConfig.ALL to stringResource(S.string.lc_papers_all))
                }
                // a stage that was removed since: still shown, so the choice is not lost silently
                val selected = cfg.papersFrom.takeIf { p -> choices.any { it.first == p } } ?: LeadCardsConfig.AUTO
                RowGroup(
                    rows = choices.map<Pair<String, String>, @Composable () -> Unit> { (key, label) ->
                        {
                            ListLine(
                                title = label,
                                sub = null,
                                onClick = { onChange(cfg.copy(papersFrom = key)) },
                                leading = { RadioButton(selected = selected == key, onClick = { onChange(cfg.copy(papersFrom = key)) }) }
                            )
                        }
                    }
                )
                Text(stringResource(S.string.lc_papers_help), style = At.type.bodySmall, color = c.textMuted)
            }

            CapText(stringResource(S.string.lc_design_cap))
            Segmented(
                listOf(
                    ListDesignPrefs.NEW to stringResource(S.string.lc_design_new),
                    ListDesignPrefs.CLASSIC to stringResource(S.string.lc_design_classic)
                ),
                design,
                onDesign
            )
            Text(stringResource(S.string.lc_design_help), style = At.type.bodySmall, color = c.textMuted)
            if (designError != null) Banner(designError, c.danger, icon = AtIcons.TriangleAlert)
            if (designDone != null) Banner(stringResource(S.string.lc_design_done, designDone), c.ok, icon = AtIcons.Check)
            AtButton(
                stringResource(S.string.lc_design_all),
                { confirm = true },
                kind = ButtonKind.Outline,
                enabled = !designBusy,
                icon = AtIcons.Users
            )
        }
    }
}

// --------------------------------------------------------------------------------- Lead filters (D235)

@Composable
fun LeadFiltersSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val scope = rememberCoroutineScope()
    var info by remember { mutableStateOf<LeadFilterSettings?>(null) }
    var draft by remember { mutableStateOf<LeadFiltersConfig?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    fun take(i: LeadFilterSettings) {
        info = i
        draft = LeadFiltersConfig.from(i.value)
        loadError = null
    }
    LaunchedEffect(tries) { repo.leadFilterSettings().onSuccess { take(it) }.onFailure { loadError = it.message } }
    val loaded = info?.let { LeadFiltersConfig.from(it.value) }
    LeadFiltersSettingsBody(
        cfg = draft,
        canEdit = info?.canEdit == true,
        shared = info?.shared.orEmpty(),
        changed = draft != null && draft != loaded,
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onChange = {
            draft = it
            saved = false
            error = null
        },
        onDeleteShared = { f ->
            scope.launch {
                repo.savedFilterDelete(f.id).onSuccess {
                    info = info?.let { i -> i.copy(shared = i.shared.filter { it.id != f.id }) }
                }.onFailure { error = it.message }
            }
        },
        onSave = {
            val d = draft
            val i = info
            if (d != null && i != null) {
                busy = true
                scope.launch {
                    repo.leadFiltersSave(d.toJson(), i.version).onSuccess {
                        take(it)
                        saved = true
                    }.onFailure { error = it.message }
                    busy = false
                }
            }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

internal fun filterLabel(key: String) = when (key) {
    "next_call" -> S.string.lf_f_next_call
    "activity" -> S.string.lf_f_activity
    "rating" -> S.string.lf_f_rating
    "ai_chance" -> S.string.lf_f_ai_chance
    "stage" -> S.string.lf_f_stage
    "tags" -> S.string.lf_f_tags
    "assigned_to" -> S.string.lf_f_assigned_to
    "source" -> S.string.lf_f_source
    "branch" -> S.string.lf_f_branch
    "department" -> S.string.lf_f_department
    "course" -> S.string.lf_f_course
    "campaign" -> S.string.lf_f_campaign
    "lead_type" -> S.string.lf_f_lead_type
    "added" -> S.string.lf_f_added
    "last_contacted" -> S.string.lf_f_last_contacted
    "admitted" -> S.string.lf_f_admitted
    "papers" -> S.string.lf_f_papers
    "visit" -> S.string.lf_f_visit
    "fee" -> S.string.lf_f_fee
    "batch" -> S.string.lf_f_batch
    "not_now_reason" -> S.string.lf_f_not_now_reason
    "own_fields" -> S.string.lf_f_own_fields
    else -> S.string.lf_f_contact_by
}

@Composable
fun LeadFiltersSettingsBody(
    cfg: LeadFiltersConfig?,
    canEdit: Boolean,
    shared: List<SharedFilter>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (LeadFiltersConfig) -> Unit,
    onDeleteShared: (SharedFilter) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    var deleting by remember { mutableStateOf<SharedFilter?>(null) }
    deleting?.let { f ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            shape = AtShape.dialog,
            containerColor = c.surface,
            title = { Text(stringResource(S.string.lf_shared_delete_t), style = At.type.heading) },
            text = { Text(stringResource(S.string.lf_shared_delete_b, f.name), style = At.type.body, color = c.textBody) },
            confirmButton = {
                AtButton(stringResource(S.string.lf_delete), {
                    deleting = null
                    onDeleteShared(f)
                }, kind = ButtonKind.Danger, compact = true)
            },
            dismissButton = {
                AtButton(stringResource(S.string.common_cancel), { deleting = null }, kind = ButtonKind.Ghost, compact = true)
            }
        )
    }
    AtScreen(
        stringResource(S.string.lf_title),
        onBack = onBack,
        subtitle = stringResource(S.string.lf_sub),
        bottomBar = if (cfg != null && canEdit) {
            { SettingsSaveBar(saved, if (cfg.noneOn) S.string.lf_keep_one else null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (!canEdit) Banner(stringResource(S.string.lf_admins_only), c.info, icon = AtIcons.Lock)
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                CapText(stringResource(S.string.lf_list_cap, cfg.fields.count { it.enabled }, cfg.fields.size))
                val last = cfg.fields.lastIndex
                RowGroup(
                    rows = cfg.fields.mapIndexed<FilterField, @Composable () -> Unit> { i, f ->
                        {
                            ListLine(
                                title = stringResource(filterLabel(f.key)),
                                sub = null,
                                leading = {
                                    Text(
                                        "${i + 1}",
                                        style = At.type.bodySmall,
                                        color = if (f.enabled) c.primary else c.textFaint,
                                        modifier = Modifier.width(20.dp)
                                    )
                                }
                            ) {
                                if (canEdit) {
                                    val up = stringResource(S.string.lf_up_a11y, stringResource(filterLabel(f.key)))
                                    val down = stringResource(S.string.lf_down_a11y, stringResource(filterLabel(f.key)))
                                    IconButton(onClick = {
                                        onChange(cfg.move(f.key, -1))
                                    }, enabled = i > 0, modifier = Modifier.size(36.dp)) {
                                        Icon(AtIcons.ChevronUp, up, tint = if (i > 0) c.textMuted else c.textFaint.copy(alpha = 0.4f))
                                    }
                                    IconButton(onClick = {
                                        onChange(cfg.move(f.key, 1))
                                    }, enabled = i < last, modifier = Modifier.size(36.dp)) {
                                        Icon(
                                            AtIcons.ChevronDown,
                                            down,
                                            tint = if (i <
                                                last
                                            ) {
                                                c.textMuted
                                            } else {
                                                c.textFaint.copy(alpha = 0.4f)
                                            }
                                        )
                                    }
                                }
                                Switch(checked = f.enabled, onCheckedChange = { onChange(cfg.toggle(f.key)) }, enabled = canEdit)
                            }
                        }
                    }
                )
                Text(stringResource(S.string.lf_list_help), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.lf_shared_cap))
                if (shared.isEmpty()) {
                    Text(stringResource(S.string.lf_shared_none), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    RowGroup(
                        rows = shared.map<SharedFilter, @Composable () -> Unit> { f ->
                            {
                                ListLine(
                                    title = f.name,
                                    sub = f.owner?.let { stringResource(S.string.lf_shared_by, it) }
                                ) {
                                    if (canEdit) {
                                        IconButton(onClick = { deleting = f }) {
                                            Icon(AtIcons.Trash2, stringResource(S.string.lf_shared_delete_a11y, f.name), tint = c.danger.fg)
                                        }
                                    }
                                }
                            }
                        }
                    )
                }
            }
        }
    }
}

// --------------------------------------------------------------------------------- Team (D248)

/** A small "minutes" label: 10 min, 1 hour, 2 hours. */
@Composable
private fun minutesLabel(m: Int): String =
    if (m >= 60 && m % 60 == 0) stringResource(S.string.ts_hours, m / 60) else stringResource(S.string.ts_minutes, m)

/** Settings → Team → Double-call warning (§2.39). */
@Composable
fun DoubleCallSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "double_call", DoubleCallConfig::from) { it.toJson() }
    DoubleCallSettingsBody(
        cfg = s.draft,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

@Composable
fun DoubleCallSettingsBody(
    cfg: DoubleCallConfig?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (DoubleCallConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ts_dc_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ts_dc_sub),
        bottomBar = if (cfg != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.ts_dc_on),
                            stringResource(if (cfg.enabled) S.string.ts_dc_on_yes else S.string.ts_dc_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                if (cfg.enabled) {
                    CapText(stringResource(S.string.ts_dc_within))
                    val choices = (DoubleCallConfig.MINUTES + cfg.minutes).distinct().sorted()
                    Segmented(choices.map { "$it" to minutesLabel(it) }, "${cfg.minutes}", { onChange(cfg.copy(minutes = it.toInt())) })
                    CapText(stringResource(S.string.ts_dc_counts))
                    RowGroup(
                        rows = listOf<@Composable () -> Unit>(
                            { SwitchLine(stringResource(S.string.ts_dc_talked), stringResource(S.string.ts_dc_talked_sub), true) {} },
                            {
                                SwitchLine(stringResource(S.string.ts_dc_attempts), null, cfg.countAttempts) {
                                    onChange(cfg.copy(countAttempts = it))
                                }
                            },
                            {
                                SwitchLine(stringResource(S.string.ts_dc_notes), null, cfg.countNotes) {
                                    onChange(cfg.copy(countNotes = it))
                                }
                            },
                            {
                                SwitchLine(stringResource(S.string.ts_dc_whatsapp), null, cfg.countWhatsapp) {
                                    onChange(cfg.copy(countWhatsapp = it))
                                }
                            },
                            { SwitchLine(stringResource(S.string.ts_dc_own), null, cfg.own) { onChange(cfg.copy(own = it)) } }
                        )
                    )
                    CapText(stringResource(S.string.ts_dc_log_cap))
                    RowGroup(
                        rows = listOf {
                            SwitchLine(stringResource(S.string.ts_dc_log), stringResource(S.string.ts_dc_log_sub), cfg.logAnyway) {
                                onChange(cfg.copy(logAnyway = it))
                            }
                        }
                    )
                }
                Text(stringResource(S.string.ts_dc_note), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

/** Settings → Team → Call lock (§2.40). */
@Composable
fun CallLockSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "call_lock", CallLockConfig::from) { it.toJson() }
    CallLockSettingsBody(
        cfg = s.draft,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

@Composable
fun CallLockSettingsBody(
    cfg: CallLockConfig?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (CallLockConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ts_cl_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ts_cl_sub),
        bottomBar = if (cfg != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.ts_cl_on),
                            stringResource(if (cfg.enabled) S.string.ts_cl_on_yes else S.string.ts_cl_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                if (cfg.enabled) {
                    CapText(stringResource(S.string.ts_cl_when))
                    Segmented(
                        listOf("block" to stringResource(S.string.ts_cl_block), "warn" to stringResource(S.string.ts_cl_warn)),
                        cfg.mode,
                        { onChange(cfg.copy(mode = it)) }
                    )
                    Text(
                        stringResource(if (cfg.mode == "block") S.string.ts_cl_block_d else S.string.ts_cl_warn_d),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    if (cfg.mode == "block") {
                        CapText(stringResource(S.string.ts_cl_override))
                        Segmented(
                            listOf(
                                "none" to stringResource(S.string.ts_cl_ov_none),
                                "admin" to stringResource(S.string.ts_cl_ov_admin),
                                "admin_tl" to stringResource(S.string.ts_cl_ov_tl)
                            ),
                            cfg.override,
                            { onChange(cfg.copy(override = it)) }
                        )
                    }
                    CapText(stringResource(S.string.ts_cl_ends))
                    val choices = (CallLockConfig.MINUTES + cfg.minutes).distinct().sorted()
                    Segmented(choices.map { "$it" to minutesLabel(it) }, "${cfg.minutes}", { onChange(cfg.copy(minutes = it.toInt())) })
                    CapText(stringResource(S.string.ts_cl_more))
                    RowGroup(
                        rows = listOf<@Composable () -> Unit>(
                            {
                                SwitchLine(
                                    stringResource(S.string.ts_cl_whatsapp),
                                    stringResource(S.string.ts_cl_whatsapp_sub),
                                    cfg.whatsapp
                                ) {
                                    onChange(cfg.copy(whatsapp = it))
                                }
                            },
                            {
                                SwitchLine(stringResource(S.string.ts_cl_cards), stringResource(S.string.ts_cl_cards_sub), cfg.cards) {
                                    onChange(cfg.copy(cards = it))
                                }
                            }
                        )
                    )
                }
                Text(stringResource(S.string.ts_cl_note), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

/** Settings → Team → Notifications (§1.15): which kinds send for everyone; quiet hours live in Reminders & SLA. */
@Composable
fun NotificationSettingsScreen(repo: LeadRepository, onOpenSla: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "notifications", NotificationsConfig::from) { it.toJson() }
    var kinds by remember { mutableStateOf<List<NotificationKind>?>(null) }
    var quiet by remember { mutableStateOf<QuietHours?>(null) }
    LaunchedEffect(s.tries) {
        repo.notificationKinds().onSuccess { kinds = it }
        repo.settings().onSuccess { all -> quiet = QuietHours.from(all["quiet_hours"]?.first ?: JsonObject(emptyMap())) }
    }
    NotificationSettingsBody(
        cfg = s.draft,
        kinds = kinds,
        quiet = quiet,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onOpenSla = onOpenSla,
        onBack = onBack
    )
}

@Composable
fun NotificationSettingsBody(
    cfg: NotificationsConfig?,
    kinds: List<NotificationKind>?,
    quiet: QuietHours?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (NotificationsConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onOpenSla: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ts_nt_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ts_nt_sub),
        bottomBar = if (cfg != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if ((cfg == null || kinds == null) && loadError == null) Loading()
            if (cfg != null && kinds != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                Text(stringResource(S.string.ts_nt_intro), style = At.type.bodySmall, color = c.textMuted)
                val bn = bnUi()
                val byGroup = kinds.groupBy { NotificationsConfig.groupOf(it) }
                NotificationsConfig.GROUPS.forEach { g ->
                    val rows = byGroup[g].orEmpty()
                    if (rows.isEmpty()) return@forEach
                    CapText(
                        stringResource(
                            when (g) {
                                "leads" -> S.string.ts_nt_g_leads
                                "handover" -> S.string.ts_nt_g_handover
                                "admission" -> S.string.ts_nt_g_admission
                                else -> S.string.ts_nt_g_system
                            }
                        )
                    )
                    RowGroup(
                        rows = rows.map<NotificationKind, @Composable () -> Unit> { k ->
                            {
                                ListLine(
                                    title = if (bn) k.titleBn else k.titleEn,
                                    sub = if (k.switchable) null else stringResource(S.string.ts_nt_always)
                                ) {
                                    Switch(
                                        checked = !k.switchable || cfg.isOn(k.key),
                                        onCheckedChange = { onChange(cfg.with(k.key, it)) },
                                        enabled = k.switchable
                                    )
                                }
                            }
                        }
                    )
                }
                CapText(stringResource(S.string.ts_nt_quiet_cap))
                RowGroup(
                    rows = listOf {
                        ListLine(
                            title = stringResource(S.string.ts_nt_quiet),
                            sub = when {
                                quiet == null -> null
                                quiet.off -> stringResource(S.string.ts_nt_quiet_off)
                                else -> stringResource(S.string.ts_nt_quiet_at, QuietHours.clock(quiet.start), QuietHours.clock(quiet.end))
                            },
                            onClick = onOpenSla
                        ) {
                            Icon(AtIcons.ChevronRight, null, tint = c.textMuted)
                        }
                    }
                )
                Text(stringResource(S.string.ts_nt_note), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

/** Settings → Team → Web access (§9.5, D250). Only does something once the platform turned the add-on on. */
@Composable
fun WebAccessSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "web", WebAccessConfig::from) { it.toJson() }
    var info by remember { mutableStateOf<WebAccessInfo?>(null) }
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var people by remember { mutableStateOf<List<MemberRow>>(emptyList()) }
    LaunchedEffect(s.tries) {
        repo.webAccessInfo().onSuccess { info = it }
        repo.memberChoices().onSuccess {
            roles = it.roles
            people = it.members
        }
    }
    WebAccessSettingsBody(
        cfg = s.draft,
        info = info,
        roles = roles,
        people = people,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

@Composable
fun WebAccessSettingsBody(
    cfg: WebAccessConfig?,
    info: WebAccessInfo?,
    roles: List<RoleChoice>,
    people: List<MemberRow>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (WebAccessConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val on = info?.webEnabled == true
    AtScreen(
        stringResource(S.string.ts_web_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ts_dc_sub),
        bottomBar = if (cfg != null && on) {
            { SettingsSaveBar(saved, if (cfg.problem) S.string.ts_web_pick_one else null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if ((cfg == null || info == null) && loadError == null) Loading()
            if (cfg != null && info != null && !on) {
                Banner(stringResource(S.string.ts_web_off_platform), c.info, icon = AtIcons.Info)
                Text(stringResource(S.string.ts_web_off_note), style = At.type.bodySmall, color = c.textMuted)
            }
            if (cfg != null && on) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.ts_web_on),
                            stringResource(if (cfg.enabled) S.string.ts_web_on_yes else S.string.ts_web_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                if (cfg.enabled) {
                    CapText(stringResource(S.string.ts_web_who))
                    Segmented(
                        listOf(
                            "everyone" to stringResource(S.string.ls_board_who_all),
                            "roles" to stringResource(S.string.ls_board_who_roles),
                            "users" to stringResource(S.string.ls_board_who_users)
                        ),
                        cfg.mode,
                        { onChange(cfg.copy(mode = it)) }
                    )
                    when (cfg.mode) {
                        "roles" -> RowGroup(
                            rows = roles.filter { it.key != "owner" && it.key != "admin" }.map<RoleChoice, @Composable () -> Unit> { r ->
                                {
                                    ListLine(title = localName(r.name, r.nameBn), sub = null) {
                                        Switch(checked = r.key in cfg.roles, onCheckedChange = { onChange(cfg.toggleRole(r.key)) })
                                    }
                                }
                            }
                        )
                        "users" -> RowGroup(
                            rows = people.filter { it.roleKey != "owner" && it.roleKey != "admin" }
                                .map<MemberRow, @Composable () -> Unit> { p ->
                                    {
                                        ListLine(
                                            title = p.name ?: p.email ?: p.phone ?: "—",
                                            sub = p.roleNameBn?.takeIf { bnUi() } ?: p.roleName
                                        ) {
                                            Switch(checked = p.userId in cfg.userIds, onCheckedChange = {
                                                onChange(cfg.toggleUser(p.userId))
                                            })
                                        }
                                    }
                                }
                        )
                        else -> Unit
                    }
                }
                Text(stringResource(S.string.ts_web_admins), style = At.type.bodySmall, color = c.textMuted)
                Text(
                    stringResource(if (info?.allowed == true) S.string.ts_web_me_yes else S.string.ts_web_me_no),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            }
        }
    }
}
