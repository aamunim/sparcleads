package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.PlatformService
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup

/** "Use the platform's SMS / AI": no key needed, paid with credits (D321). Hidden while the platform offers nothing. */
@Composable
internal fun PlatformServiceCard(sms: Boolean, p: PlatformService, on: Boolean, onChange: (Boolean) -> Unit) {
    if (!p.available && !on) return
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            RowGroup(
                rows = listOf(
                    {
                        ListLine(
                            title = stringResource(if (sms) S.string.ps_sms_t else S.string.ps_ai_t),
                            sub = stringResource(if (sms) S.string.ps_sms_d else S.string.ps_ai_d)
                        ) { Switch(checked = on, onCheckedChange = onChange) }
                    }
                )
            )
            Text(
                stringResource(S.string.ps_credit, p.credit),
                style = At.type.body,
                color = if (on && p.credit == 0) c.danger.fg else c.text
            )
            if (on && p.credit == 0) {
                Text(
                    stringResource(if (sms) S.string.ps_sms_empty else S.string.ps_ai_empty),
                    style = At.type.bodySmall,
                    color = c.danger.fg
                )
            }
            val sender = p.sender
            if (sms && on && sender != null) {
                Text(stringResource(S.string.ps_sender, sender), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}
