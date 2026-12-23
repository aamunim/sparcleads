package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SelfServiceConfig
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup

/** Settings → Admissions → Applicant's page (§6.4.7, D333): what the applicant can do with the link. */
@Composable
fun SelfServiceSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "self_service", SelfServiceConfig::from) { it.toJson() }
    SelfServiceSettingsBody(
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

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SelfServiceSettingsBody(
    cfg: SelfServiceConfig?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (SelfServiceConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ssc_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ssc_sub),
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
            if (cfg == null) {
                if (loadError == null) Loading()
                return@Column
            }
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            CapText(stringResource(S.string.ssc_can))
            RowGroup(
                rows = listOf(
                    { SwitchLine(stringResource(S.string.ssc_form), null, cfg.form) { onChange(cfg.copy(form = it)) } },
                    { SwitchLine(stringResource(S.string.ssc_papers), null, cfg.papers) { onChange(cfg.copy(papers = it)) } },
                    { SwitchLine(stringResource(S.string.ssc_offer), null, cfg.offer) { onChange(cfg.copy(offer = it)) } },
                    {
                        SwitchLine(stringResource(S.string.ssc_payment), stringResource(S.string.ssc_payment_d), cfg.payment) {
                            onChange(cfg.copy(payment = it))
                        }
                    }
                )
            )
            CapText(stringResource(S.string.ssc_offer_cap))
            RowGroup(
                rows = listOf {
                    SwitchLine(stringResource(S.string.ssc_letter), stringResource(S.string.ssc_letter_d), cfg.offerLetter) {
                        onChange(cfg.copy(offerLetter = it))
                    }
                }
            )
            TermsBox(stringResource(S.string.ssc_terms_bn), cfg.termsBn) { onChange(cfg.copy(termsBn = it)) }
            TermsBox(stringResource(S.string.ssc_terms_en), cfg.termsEn) { onChange(cfg.copy(termsEn = it)) }
            Text(stringResource(S.string.ssc_terms_d), style = At.type.bodySmall, color = c.textMuted)
            CapText(stringResource(S.string.ssc_web))
            RowGroup(
                rows = listOfNotNull<@Composable () -> Unit>(
                    {
                        SwitchLine(stringResource(S.string.ssc_continue), stringResource(S.string.ssc_continue_d), cfg.continueOn) {
                            onChange(cfg.copy(continueOn = it))
                        }
                    },
                    if (cfg.continueOn) {
                        {
                            SwitchLine(stringResource(S.string.ssc_sms), stringResource(S.string.ssc_sms_d), cfg.continueSms) {
                                onChange(cfg.copy(continueSms = it))
                            }
                        }
                    } else {
                        null
                    }
                )
            )
            CapText(stringResource(S.string.ssc_link))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                (listOf(7, 15, 30, 60, 90) + cfg.expiryDays).distinct().sorted().forEach { d ->
                    FilterPill(
                        stringResource(S.string.ssc_days, d),
                        selected = cfg.expiryDays == d,
                        onClick = { onChange(cfg.copy(expiryDays = d)) }
                    )
                }
            }
            RowGroup(
                rows = listOf(
                    {
                        SwitchLine(stringResource(S.string.ssc_code), stringResource(S.string.ssc_code_d), cfg.codeForAll) {
                            onChange(cfg.copy(codeForAll = it))
                        }
                    },
                    {
                        SwitchLine(stringResource(S.string.ssc_keep), null, cfg.keepAfterNotNow) {
                            onChange(cfg.copy(keepAfterNotNow = it))
                        }
                    }
                )
            )
        }
    }
}

@Composable
private fun TermsBox(label: String, value: String, onChange: (String) -> Unit) {
    OutlinedTextField(
        value,
        { onChange(it.take(SelfServiceConfig.TERMS_MAX)) },
        Modifier.fillMaxWidth(),
        label = { Text(label) },
        minLines = 3,
        maxLines = 10
    )
}
