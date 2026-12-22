package com.sparcleads.atracker

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.OutlinedTextField
import kotlinx.coroutines.launch

/** Members → a member → Change email (D310). [onSave] gives back the problem, or null when it is done. */
@Composable
internal fun MemberEmailDialog(m: MemberRow, onSave: suspend (String) -> String?, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var email by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = AtShape.dialog,
        containerColor = At.colors.surface,
        title = { Text(stringResource(S.string.mem_email_title, m.name ?: m.email ?: "—"), style = At.type.heading) },
        text = {
            MemberEmailFields(email, problem) {
                email = it.take(254)
                problem = null
            }
        },
        confirmButton = {
            AtButton(stringResource(S.string.mem_email_now), {
                busy = true
                scope.launch {
                    problem = onSave(email)
                    busy = false
                }
            }, enabled = !busy && "@" in email.trim().drop(1), compact = true)
        },
        dismissButton = { AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Ghost, compact = true) }
    )
}

/** The inside of the dialog, apart so that it can be drawn without a window. */
@Composable
internal fun MemberEmailFields(email: String, problem: String?, onEmail: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(stringResource(S.string.mem_email_body), style = At.type.bodySmall, color = At.colors.textMuted)
        OutlinedTextField(
            value = email,
            onValueChange = onEmail,
            label = { Text(stringResource(S.string.mem_email_new)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
            modifier = Modifier.fillMaxWidth()
        )
        problem?.let { Text(it, style = At.type.bodySmall, color = At.colors.danger.fg) }
    }
}
