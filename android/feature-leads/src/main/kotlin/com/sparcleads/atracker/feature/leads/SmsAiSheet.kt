package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SmsAiResult
import com.sparcleads.atracker.core.model.SmsLength
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What the AI should write (D313, §5.2 8.6). */
internal data class SmsAiForm(
    val goal: String = "",
    val hint: String = "",
    val tone: String = "friendly",
    val language: String = "bn",
    val parts: Int = 1,
    val improve: Boolean = false
)

/** "Write with AI" in the SMS Center. [about] is the group, its size and the filters; [current] the text in the box. */
@Composable
internal fun SmsAiSheet(repo: LeadRepository, about: JsonObject, current: String, onUse: (String) -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var form by remember { mutableStateOf(SmsAiForm(improve = current.isNotBlank())) }
    var drafts by remember { mutableStateOf<List<String>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val failed = stringResource(S.string.smsai_failed)
    AtSheet(title = stringResource(S.string.smsai_title), subtitle = stringResource(S.string.smsai_note), onDismiss = onDismiss) {
        SmsAiBody(
            form = form,
            canImprove = current.isNotBlank(),
            drafts = drafts,
            busy = busy,
            error = error,
            onChange = { form = it },
            onWrite = {
                busy = true
                error = null
                scope.launch {
                    val ask = JsonObject(
                        about + buildJsonObject {
                            put("goal", form.goal)
                            put("hint", form.hint)
                            put("tone", form.tone)
                            put("language", form.language)
                            put("parts", form.parts)
                            if (form.improve) put("draft", current)
                        }
                    )
                    repo.smsAiAsk(ask).onFailure { error = it.message }.onSuccess { id ->
                        var r = SmsAiResult()
                        var tries = 0
                        while (r.waiting && tries++ < 45) {
                            delay(2_000)
                            repo.smsAiResult(id).onSuccess { r = it }
                        }
                        if (r.drafts.isEmpty()) error = failed else drafts = r.drafts
                    }
                    busy = false
                }
            },
            onUse = onUse
        )
    }
}

@Composable
internal fun SmsAiBody(
    form: SmsAiForm,
    canImprove: Boolean,
    drafts: List<String>,
    busy: Boolean,
    error: String?,
    onChange: (SmsAiForm) -> Unit,
    onWrite: () -> Unit,
    onUse: (String) -> Unit
) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        OutlinedTextField(
            form.goal,
            { onChange(form.copy(goal = it.take(300))) },
            Modifier.fillMaxWidth(),
            label = { Text(stringResource(S.string.smsai_goal)) },
            placeholder = { Text(stringResource(S.string.smsai_goal_hint)) },
            minLines = 2
        )
        OutlinedTextField(
            form.hint,
            { onChange(form.copy(hint = it.take(300))) },
            Modifier.fillMaxWidth(),
            label = { Text(stringResource(S.string.smsai_must)) }
        )
        CapText(stringResource(S.string.smsai_tone))
        Segmented(
            listOf(
                "friendly" to stringResource(S.string.smsai_tone_friendly),
                "formal" to stringResource(S.string.smsai_tone_formal),
                "urgent" to stringResource(S.string.smsai_tone_urgent)
            ),
            form.tone,
            { onChange(form.copy(tone = it)) }
        )
        CapText(stringResource(S.string.smsai_language))
        Segmented(listOf("bn" to "বাংলা", "en" to "English"), form.language, { onChange(form.copy(language = it)) })
        CapText(stringResource(S.string.smsai_length))
        Segmented((1..3).map { "$it" to stringResource(S.string.smsai_parts, it) }, "${form.parts}", {
            onChange(form.copy(parts = it.toInt()))
        })
        if (canImprove) {
            FilterPill(
                stringResource(S.string.smsai_improve),
                selected = form.improve,
                onClick = { onChange(form.copy(improve = !form.improve)) }
            )
        }
        error?.let { Banner(it, c.danger) }
        AtButton(
            stringResource(
                if (busy) {
                    S.string.smsai_writing
                } else if (drafts.isEmpty()) {
                    S.string.smsai_write
                } else {
                    S.string.smsai_more
                }
            ),
            onWrite,
            enabled = !busy && form.goal.trim().length >= 2,
            modifier = Modifier.fillMaxWidth()
        )
        drafts.forEach { d ->
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(d, style = At.type.body, color = c.text)
                    Text(
                        stringResource(S.string.smsai_draft_size, d.length, SmsLength.parts(d)),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    AtButton(stringResource(S.string.smsai_use), { onUse(d) }, kind = ButtonKind.Tonal, compact = true)
                }
            }
        }
    }
}
