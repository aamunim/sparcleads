package com.sparcleads.atracker.feature.leads

import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.OnlineRefund
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.TextButton

// Money that goes back through the gateway (§3.18, D335).

@Composable
internal fun OnlineRefundState(r: OnlineRefund, onCheck: () -> Unit) {
    val c = At.colors
    when (r.status) {
        "queued", "working" -> Banner(stringResource(S.string.fref_going, taka(r.amount), r.gateway), c.info, icon = AtIcons.Info)
        "failed" -> Banner(
            stringResource(S.string.fref_failed, taka(r.amount), r.note ?: r.gateway),
            c.danger,
            icon = AtIcons.TriangleAlert
        )
        "unknown" -> Banner(
            stringResource(S.string.fref_unknown, taka(r.amount), r.gateway),
            c.warn,
            icon = AtIcons.TriangleAlert,
            action = stringResource(S.string.fref_check),
            onAction = onCheck
        )
    }
}

@Composable
internal fun OnlineRefundCheck(r: OnlineRefund, onDismiss: () -> Unit, onAnswer: (Boolean) -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.fref_check_title, taka(r.amount))) },
        text = { Text(stringResource(S.string.fref_check_body, r.gateway)) },
        confirmButton = { TextButton(onClick = { onAnswer(true) }) { Text(stringResource(S.string.fref_went)) } },
        dismissButton = { TextButton(onClick = { onAnswer(false) }) { Text(stringResource(S.string.fref_not_went)) } }
    )
}
