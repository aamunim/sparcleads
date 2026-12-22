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
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CardBadge
import com.sparcleads.atracker.core.model.CardFacts
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.LeadCardDesign
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Settings → Lead cards → Card design (D307): the facts, badges and buttons of a lead's card, for everyone. */
@Composable
fun LeadCardDesignScreen(repo: LeadRepository, lookups: Lookups, zone: ZoneId, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "lead_card_design", LeadCardDesign::from) { it.toJson() }
    var fields by remember { mutableStateOf<List<FieldDef>?>(null) }
    LaunchedEffect(Unit) { repo.fieldsList().onSuccess { l -> fields = l.filter { it.showOnCard && !it.archived } } }
    val known = fields
    LeadCardDesignBody(
        // a field that is gone since leaves the design, so it does not take up a place unseen
        design = s.draft?.let { d -> if (known != null) d.onlyFields(known.map { it.key }.toSet()) else d },
        fields = known.orEmpty(),
        lookups = lookups,
        zone = zone,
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
fun LeadCardDesignBody(
    design: LeadCardDesign?,
    fields: List<FieldDef>,
    lookups: Lookups,
    zone: ZoneId,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (LeadCardDesign) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    var adding by remember { mutableStateOf(false) }
    if (adding && design != null) {
        AlertDialog(
            onDismissRequest = { adding = false },
            shape = AtShape.dialog,
            containerColor = c.surface,
            title = { Text(stringResource(S.string.cd_badge_add), style = At.type.heading) },
            text = {
                BadgeEditor(lookups, fields) {
                    adding = false
                    onChange(design.copy(badges = design.badges + it))
                }
            },
            confirmButton = {},
            dismissButton = {
                AtButton(stringResource(S.string.common_cancel), { adding = false }, kind = ButtonKind.Ghost, compact = true)
            }
        )
    }
    AtScreen(
        stringResource(S.string.cd_title),
        onBack = onBack,
        subtitle = stringResource(S.string.cd_sub),
        bottomBar = if (design != null) {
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
            if (design == null && loadError == null) Loading()
            if (design == null) return@Column
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)

            CapText(stringResource(S.string.lc_preview))
            CardPreview(design, fields, lookups, zone)
            Text(stringResource(S.string.cd_new_only), style = At.type.bodySmall, color = c.textMuted)

            CapText(stringResource(S.string.cd_facts, design.facts.size, LeadCardDesign.MAX_FACTS))
            Picks(
                LeadCardDesign.FACTS.map { it to stringResource(partLabel(it)) } +
                    fields.map { LeadCardDesign.FIELD + it.key to localName(it.labelEn, it.labelBn) },
                design.facts,
                LeadCardDesign.MAX_FACTS
            ) { onChange(design.toggleFact(it)) }
            Text(stringResource(S.string.cd_facts_help), style = At.type.bodySmall, color = c.textMuted)

            CapText(stringResource(S.string.cd_actions, design.actions.size, LeadCardDesign.MAX_ACTIONS))
            Picks(
                LeadCardDesign.ACTIONS.map { it to stringResource(actionLabel(it)) },
                design.actions,
                LeadCardDesign.MAX_ACTIONS
            ) { onChange(design.toggleAction(it)) }
            Text(stringResource(S.string.cd_order_help), style = At.type.bodySmall, color = c.textMuted)

            CapText(stringResource(S.string.cd_badges, design.badges.size, LeadCardDesign.MAX_BADGES))
            if (design.badges.isNotEmpty()) {
                RowGroup(
                    rows = design.badges.mapIndexed<CardBadge, @Composable () -> Unit> { i, b ->
                        {
                            ListLine(
                                title = conditionText(b, lookups, fields),
                                sub = null,
                                leading = { Pill(b.text, badgeTone(b.color)) }
                            ) {
                                IconButton(onClick = { onChange(design.copy(badges = design.badges.filterIndexed { n, _ -> n != i })) }) {
                                    Icon(AtIcons.Trash2, stringResource(S.string.lf_shared_delete_a11y, b.text), tint = c.danger.fg)
                                }
                            }
                        }
                    }
                )
            }
            Text(stringResource(S.string.cd_badges_help), style = At.type.bodySmall, color = c.textMuted)
            AtButton(
                stringResource(S.string.cd_badge_add),
                { adding = true },
                kind = ButtonKind.Outline,
                icon = AtIcons.Plus,
                enabled = design.badges.size < LeadCardDesign.MAX_BADGES
            )
        }
    }
}

/** Chips to pick from; the picked ones carry their place, as the card shows them in that order. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Picks(options: List<Pair<String, String>>, picked: List<String>, max: Int, onToggle: (String) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        options.forEach { (key, label) ->
            val at = picked.indexOf(key)
            FilterChip(at >= 0, onClick = { onToggle(key) }, label = {
                Text(if (at >= 0) "${at + 1}. $label" else label)
            }, enabled = at >= 0 || picked.size < max)
        }
    }
}

/** A made-up lead drawn with the design as it is being picked. */
@Composable
private fun CardPreview(design: LeadCardDesign, fields: List<FieldDef>, lookups: Lookups, zone: ZoneId) {
    val now = remember { Instant.now() }
    val custom = fields.associate { f -> f.key to sampleValue(f) }
    val row = LeadRow(
        id = "sample",
        name = stringResource(S.string.cd_sample_name),
        phone = "01300001234",
        stageId = lookups.stages.firstOrNull { it.isOpen }?.id.orEmpty(),
        rating = "hot",
        sourceId = lookups.sources.firstOrNull()?.id,
        courseIds = listOfNotNull(lookups.courses.firstOrNull()?.id),
        createdAt = now.minus(12, ChronoUnit.DAYS).toString(),
        stageSince = now.minus(5, ChronoUnit.DAYS).toString(),
        lastContactedAt = now.minus(1, ChronoUnit.DAYS).toString()
    )
    val facts = CardFacts(
        "sample",
        stringResource(S.string.cd_sample_person),
        stringResource(S.string.cd_sample_guardian),
        "negotiating",
        JsonObject(custom)
    )
    LeadCard(
        row = row,
        // every badge shows in the preview, whatever its condition
        state = LeadsState(
            lookups = lookups,
            cardDesign = design.copy(badges = design.badges.map { it.copy(on = "rating", value = "hot") }),
            cardFacts = mapOf("sample" to facts),
            cardFields = fields
        ),
        zone = zone,
        now = now,
        group = LeadTime.group(null, now, zone),
        isMarked = false,
        onOpen = {},
        onMark = {},
        onStar = {},
        onCall = {},
        onSms = {},
        onNext = {}
    )
}

private fun sampleValue(f: FieldDef): JsonElement = when (f.type) {
    "yes_no" -> JsonPrimitive(true)
    "integer", "decimal", "currency", "rating" -> JsonPrimitive(4)
    "dropdown" -> JsonPrimitive(f.options.firstOrNull()?.key ?: "…")
    "multi_select" -> kotlinx.serialization.json.JsonArray(f.options.take(1).map { JsonPrimitive(it.key) })
    else -> JsonPrimitive("…")
}

private fun partLabel(key: String) = when (key) {
    "course" -> S.string.cd_f_course
    "source" -> S.string.cd_f_source
    "phone" -> S.string.cd_f_phone
    "assigned_to" -> S.string.cd_f_assigned
    "guardian" -> S.string.cd_f_guardian
    "stage_days" -> S.string.cd_f_stage_days
    "fee" -> S.string.cd_f_fee
    "added" -> S.string.cd_f_added
    "rating" -> S.string.cd_f_rating
    else -> S.string.cd_f_not_called
}

private fun actionLabel(key: String) = when (key) {
    "call" -> S.string.la_call
    "whatsapp" -> S.string.la_whatsapp
    "sms" -> S.string.la_sms
    "note" -> S.string.cd_note
    else -> S.string.la_next
}

/** What a condition can be: key to label. Empty for "never called", which needs no value. */
@Composable
private fun conditionValues(on: String, lookups: Lookups, fields: List<FieldDef>): List<Pair<String, String>> = when (on) {
    "rating" -> listOf(
        "hot" to stringResource(S.string.rating_hot),
        "warm" to stringResource(S.string.rating_warm),
        "cold" to stringResource(S.string.rating_cold)
    )
    "source" -> lookups.sources.map { it.id to it.displayName() }
    "course" -> lookups.courses.map { it.id to it.displayName() }
    "fee" -> listOf("negotiating", "discount_waiting", "discount_given", "final", "paid").map { it to stringResource(feeLabel(it)) }
    "stage_days" -> LeadCardDesign.STAGE_DAYS.map { it to stringResource(S.string.cd_days_least, it.toInt()) }
    "not_called" -> emptyList()
    else -> fields.firstOrNull { LeadCardDesign.FIELD + it.key == on }?.let { f ->
        if (f.type == "yes_no") {
            listOf("true" to stringResource(S.string.cf_yes), "false" to stringResource(S.string.cf_no))
        } else {
            f.options.map { it.key to localName(it.labelEn, it.labelBn) }
        }
    }.orEmpty()
}

@Composable
private fun conditionText(b: CardBadge, lookups: Lookups, fields: List<FieldDef>): String {
    val name = fields.firstOrNull { LeadCardDesign.FIELD + it.key == b.on }?.let { localName(it.labelEn, it.labelBn) }
        ?: if (b.on.startsWith(LeadCardDesign.FIELD)) b.on.removePrefix(LeadCardDesign.FIELD) else stringResource(partLabel(b.on))
    if (b.on == "not_called") return name
    return name + ": " + (conditionValues(b.on, lookups, fields).firstOrNull { it.first == b.value }?.second ?: "—")
}

/** One new badge: when it shows, its text and colour. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun BadgeEditor(lookups: Lookups, fields: List<FieldDef>, onAdd: (CardBadge) -> Unit) {
    val c = At.colors
    var on by remember { mutableStateOf("rating") }
    var value by remember { mutableStateOf("") }
    var color by remember { mutableStateOf("red") }
    var text by remember { mutableStateOf("") }
    // only fields with a fixed set of answers can be a condition
    val usable = fields.filter { it.type in listOf("yes_no", "dropdown", "multi_select") }
    val values = conditionValues(on, lookups, fields)
    Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(stringResource(S.string.cd_when), style = At.type.label, color = c.textMuted)
        Choices(
            LeadCardDesign.CONDITIONS.map { it to stringResource(partLabel(it)) } +
                usable.map { LeadCardDesign.FIELD + it.key to localName(it.labelEn, it.labelBn) },
            on
        ) {
            on = it
            value = ""
        }
        if (values.isNotEmpty()) {
            Text(stringResource(S.string.cd_is), style = At.type.label, color = c.textMuted)
            Choices(values, value) { value = it }
        }
        OutlinedTextField(
            value = text,
            onValueChange = { text = it.take(20) },
            label = { Text(stringResource(S.string.cd_text)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Text(stringResource(S.string.cd_color), style = At.type.label, color = c.textMuted)
        Choices(LeadCardDesign.COLORS.map { it to stringResource(colorLabel(it)) }, color) { color = it }
        if (text.isNotBlank()) Pill(text.trim(), badgeTone(color))
        AtButton(
            stringResource(S.string.cd_badge_add),
            { onAdd(CardBadge(on, value, color, text.trim())) },
            Modifier.fillMaxWidth(),
            enabled = text.isNotBlank() && (on == "not_called" || value.isNotEmpty())
        )
    }
}

private fun colorLabel(key: String) = when (key) {
    "red" -> S.string.cd_c_red
    "amber" -> S.string.cd_c_amber
    "green" -> S.string.cd_c_green
    "blue" -> S.string.cd_c_blue
    "purple" -> S.string.cd_c_purple
    else -> S.string.cd_c_grey
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Choices(options: List<Pair<String, String>>, selected: String, onPick: (String) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        options.forEach { (key, label) -> FilterChip(key == selected, onClick = { onPick(key) }, label = { Text(label) }) }
    }
}
