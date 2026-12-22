package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ContactsAccessConfig
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.StudentsTabConfig
import com.sparcleads.atracker.core.model.WhoAccess
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented

// Settings → Students tab (§3.4 2.2) and Settings → Phone contacts access (§2.13 13.3), D264.

/** Everyone / some roles / some people, with the role or person switches. Admins always may. */
@Composable
internal fun WhoAccessPicker(who: WhoAccess, roles: List<RoleChoice>, people: List<MemberRow>, onChange: (WhoAccess) -> Unit) {
    val c = At.colors
    val bn = java.util.Locale.getDefault().language == "bn"
    Segmented(
        listOf(
            "all" to stringResource(S.string.acc_who_all),
            "roles" to stringResource(S.string.acc_who_roles),
            "users" to stringResource(S.string.acc_who_users)
        ),
        who.mode,
        { onChange(who.copy(mode = it)) }
    )
    when (who.mode) {
        "roles" -> RowGroup(
            rows = roles.filter { it.key != "admin" }.map<RoleChoice, @Composable () -> Unit> { r ->
                {
                    ListLine(title = localName(r.name, r.nameBn), sub = null) {
                        Switch(checked = r.key in who.roles, onCheckedChange = { onChange(who.toggleRole(r.key)) })
                    }
                }
            }
        )
        "users" -> RowGroup(
            rows = people.filter { it.roleKey != "admin" }.map<MemberRow, @Composable () -> Unit> { p ->
                {
                    ListLine(title = p.name ?: p.email ?: p.phone ?: "—", sub = p.roleNameBn?.takeIf { bn } ?: p.roleName) {
                        Switch(checked = p.userId in who.userIds, onCheckedChange = { onChange(who.toggleUser(p.userId)) })
                    }
                }
            }
        )
        else -> Unit
    }
    Text(stringResource(S.string.acc_admins_always), style = At.type.bodySmall, color = c.textMuted)
}

internal fun whoProblem(p: String?): Int? = when (p) {
    "roles" -> S.string.acc_need_role
    "users" -> S.string.acc_need_person
    else -> null
}

@Composable
internal fun rememberChoices(repo: LeadRepository): Pair<List<RoleChoice>, List<MemberRow>> {
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var people by remember { mutableStateOf<List<MemberRow>>(emptyList()) }
    LaunchedEffect(Unit) {
        repo.memberChoices().onSuccess {
            roles = it.roles
            people = it.members
        }
    }
    return roles to people
}

// --------------------------------------------------------------------------------- Students tab

@Composable
fun StudentsTabSettingsScreen(repo: LeadRepository, onCardDesign: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "students", StudentsTabConfig::from) { it.toJson() }
    val (roles, people) = rememberChoices(repo)
    StudentsTabSettingsBody(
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
        onCardDesign = onCardDesign,
        onBack = onBack
    )
}

@Composable
fun StudentsTabSettingsBody(
    cfg: StudentsTabConfig?,
    roles: List<RoleChoice>,
    people: List<MemberRow>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (StudentsTabConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onCardDesign: () -> Unit = {},
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.acc_students_title),
        onBack = onBack,
        subtitle = stringResource(S.string.acc_students_sub),
        bottomBar = cfg?.let { { SettingsSaveBar(saved, whoProblem(it.problem()), changed && !busy, onSave) } }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                if (saved) Banner(stringResource(S.string.acc_students_saved), c.info, icon = AtIcons.Info)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.acc_students_on),
                            stringResource(if (cfg.enabled) S.string.acc_students_on_yes else S.string.acc_students_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                RowGroup(
                    rows = listOf {
                        ListLine(
                            title = stringResource(S.string.scd_title),
                            sub = stringResource(S.string.scd_sub),
                            leading = { Icon(AtIcons.SlidersHorizontal, null, tint = c.primary) },
                            onClick = onCardDesign
                        ) { Icon(AtIcons.ChevronRight, null, tint = c.textMuted) }
                    }
                )
                if (cfg.enabled) {
                    CapText(stringResource(S.string.acc_who_cap))
                    WhoAccessPicker(cfg.who, roles, people) { onChange(cfg.copy(who = it)) }
                    Text(stringResource(S.string.acc_students_rules), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }
}

// --------------------------------------------------------------------------------- Phone contacts access

@Composable
fun ContactsAccessSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "contacts_import", ContactsAccessConfig::from) { it.toJson() }
    val (roles, people) = rememberChoices(repo)
    ContactsAccessSettingsBody(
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
fun ContactsAccessSettingsBody(
    cfg: ContactsAccessConfig?,
    roles: List<RoleChoice>,
    people: List<MemberRow>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (ContactsAccessConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.acc_contacts_title),
        onBack = onBack,
        subtitle = stringResource(S.string.acc_contacts_sub),
        bottomBar = cfg?.let { { SettingsSaveBar(saved, whoProblem(it.problem()), changed && !busy, onSave) } }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                Text(stringResource(S.string.acc_contacts_what), style = At.type.bodySmall, color = c.textMuted)
                CapText(stringResource(S.string.acc_who_cap))
                WhoAccessPicker(cfg.who, roles, people) { onChange(cfg.copy(who = it)) }
                Text(stringResource(S.string.acc_contacts_privacy), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}
