package com.sparcleads.atracker

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldDraft
import com.sparcleads.atracker.core.model.FormulaFields
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import java.time.LocalDate

/** The formula of a calculated field (§1.12, D383): fields and functions to tap in, what is wrong, and a try with sample values. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FormulaEditor(draft: FieldDraft, fields: List<FieldDef>, onChange: (FieldDraft) -> Unit, today: LocalDate = LocalDate.now()) {
    val c = At.colors
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val self = draft.key.ifEmpty { null }
    val problem = remember(draft.expression, fields) { FormulaFields.problem(draft.expression, fields, self) }
    val put: (String) -> Unit = { word ->
        val before = draft.expression
        val gap = if (before.isEmpty() || before.endsWith(" ") || before.endsWith("(")) "" else " "
        onChange(draft.copy(expression = (before + gap + word).take(MAX)))
    }
    val builtIn = mapOf(
        "name" to stringResource(S.string.ff_fx_name),
        "score" to stringResource(S.string.ff_fx_score),
        "created_at" to stringResource(S.string.ff_fx_created)
    )
    CapText(stringResource(S.string.ff_fx_title))
    SetField(
        stringResource(S.string.ff_fx_formula),
        draft.expression,
        { onChange(draft.copy(expression = it.take(MAX))) },
        hint = stringResource(S.string.ff_fx_hint),
        error = problem != null && problem.code != "empty",
        single = false
    )
    Text(stringResource(S.string.ff_fx_fields), style = At.type.label, color = c.textMuted)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        FormulaFields.usable(fields, self).forEach { f -> FilterPill(f.label(bangla), false, { put(f.key) }) }
        builtIn.forEach { (key, name) -> FilterPill(name, false, { put(key) }) }
    }
    Text(stringResource(S.string.ff_fx_functions), style = At.type.label, color = c.textMuted)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        FormulaFields.FUNCTIONS.forEach { f -> FilterPill(f, false, { put(if (f == "today") "today()" else "$f(") }) }
    }
    when {
        problem?.code == "empty" -> Text(stringResource(S.string.ff_fx_example), style = At.type.bodySmall, color = c.textMuted)
        problem != null -> Banner(problemText(problem), c.warn, icon = AtIcons.TriangleAlert)
        else -> {
            val result = remember(draft.expression, fields) { FormulaFields.result(draft.expression, FormulaFields.types(fields, self)) }
            val (values, gives) = remember(draft.expression, fields) { FormulaFields.sample(draft.expression, fields, today) }
            AtCard {
                Text(
                    stringResource(
                        when (result) {
                            "date" -> S.string.ff_fx_gives_date
                            "text" -> S.string.ff_fx_gives_text
                            "yes_no" -> S.string.ff_fx_gives_yes_no
                            else -> S.string.ff_fx_gives_number
                        }
                    ),
                    style = At.type.name,
                    color = c.text
                )
                if (values.isNotEmpty()) {
                    val names = fields.associate { it.key to it.label(bangla) } + builtIn
                    val yes = stringResource(S.string.cf_yes)
                    Text(
                        stringResource(
                            S.string.ff_fx_try,
                            values.entries.joinToString(", ") { (k, v) -> "${names[k] ?: k} = ${if (v == "true") yes else v}" }
                        ),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                val shown = when (gives) {
                    null -> stringResource(S.string.ff_fx_nothing)
                    "true" -> stringResource(S.string.cf_yes)
                    "false" -> stringResource(S.string.cf_no)
                    else -> if (draft.money && result == "number") "৳$gives" else gives
                }
                Text("= $shown", style = At.type.heading, color = c.ok.fg)
                if (result == "number") {
                    SetSwitchLine(stringResource(S.string.ff_fx_money), null, draft.money) { onChange(draft.copy(money = it)) }
                }
            }
        }
    }
    Text(stringResource(S.string.ff_fx_note), style = At.type.caption, color = c.textMuted)
}

private const val MAX = 1000

@Composable
private fun problemText(p: FormulaFields.Problem): String = when (p.code) {
    "field" -> stringResource(S.string.ff_fx_err_field, p.detail)
    "function" -> stringResource(S.string.ff_fx_err_function, p.detail)
    "loop" -> stringResource(S.string.ff_fx_err_loop, p.detail)
    "kind" -> stringResource(S.string.ff_fx_err_kind)
    else -> stringResource(S.string.ff_fx_err_syntax)
}
