package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BoardConfig
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.VisitConfig
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

// Settings → Leads, first part (D234): Pipeline board (§2.7) and Campus visit (§2.43 §10.1). Both
// settings already exist on the server; these screens edit them through set_setting.

/** The save bar of a settings screen: a note (saved / problem / hint) and Save. */
@Composable
private fun SettingsSaveBar(saved: Boolean, problem: Int?, enabled: Boolean, onSave: () -> Unit) {
    val c = At.colors
    BottomActionBar {
        Text(
            stringResource(
                when {
                    saved -> S.string.ls_saved
                    problem != null -> problem
                    else -> S.string.is_save_hint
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
private fun <T> rememberSetting(repo: LeadRepository, key: String, parse: (JsonObject) -> T, write: (T) -> JsonObject): SettingState<T> {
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

private class SettingState<T> {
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
