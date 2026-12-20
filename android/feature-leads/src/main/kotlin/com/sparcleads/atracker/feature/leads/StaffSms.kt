package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.StaffSmsConfig
import com.sparcleads.atracker.core.model.StaffSmsStatus
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.RowGroup

// Settings → Communication → Staff SMS alerts (§2.35 notification policy by channel), D267.

@Composable
fun StaffSmsSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "staff_sms", StaffSmsConfig::from) { it.toJson() }
    val (roles, people) = rememberChoices(repo)
    var status by remember { mutableStateOf<StaffSmsStatus?>(null) }
    LaunchedEffect(s.saved) { repo.staffSmsStatus().onSuccess { status = it } }
    StaffSmsSettingsBody(
        cfg = s.draft,
        status = status,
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
fun StaffSmsSettingsBody(
    cfg: StaffSmsConfig?,
    status: StaffSmsStatus?,
    roles: List<RoleChoice>,
    people: List<MemberRow>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (StaffSmsConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bn = java.util.Locale.getDefault().language == "bn"
    fun digits(v: Int) = if (bn) MessageDates.bnDigits(v.toString()) else v.toString()
    AtScreen(
        stringResource(S.string.ssms_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ssms_sub),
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
                if (status?.smsReady == false) Banner(stringResource(S.string.ssms_sms_off), c.warn, icon = AtIcons.Info)
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.ssms_on),
                            stringResource(if (cfg.enabled) S.string.ssms_on_yes else S.string.ssms_on_no),
                            cfg.enabled
                        ) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                Text(stringResource(S.string.ssms_what), style = At.type.bodySmall, color = c.textMuted)
                if (cfg.enabled) {
                    AtCard {
                        RuleStep(
                            stringResource(S.string.ssms_cap),
                            stringResource(S.string.ssms_cap_sub),
                            digits(cfg.dailyCap),
                            cfg.dailyCap,
                            StaffSmsConfig.CAPS,
                            1,
                            inCard = true
                        ) { onChange(cfg.copy(dailyCap = it)) }
                    }
                    CapText(stringResource(S.string.ssms_who_cap))
                    WhoAccessPicker(cfg.who, roles, people) { onChange(cfg.copy(who = it)) }
                }
                if (status != null) {
                    Text(stringResource(S.string.ssms_today, digits(status.today)), style = At.type.bodySmall, color = c.textBody)
                    if (status.noPhone.isNotEmpty()) {
                        Banner(
                            stringResource(S.string.ssms_no_phone, status.noPhone.take(5).joinToString(", "), digits(status.noPhone.size)),
                            c.info,
                            icon = AtIcons.Info
                        )
                    }
                }
                Text(stringResource(S.string.ssms_cost), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}
