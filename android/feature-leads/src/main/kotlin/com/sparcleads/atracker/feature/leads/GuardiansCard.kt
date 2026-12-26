package com.sparcleads.atracker.feature.leads

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.Guardian
import com.sparcleads.atracker.core.model.Sibling
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Guardians and siblings (§3.1 0.9.2 item 3): each guardian with Call and WhatsApp, the primary one
 * first; siblings are other leads sharing a guardian phone. Open by default when the institution
 * applies for a child.
 */
@Composable
internal fun GuardiansCard(vm: LeadPageViewModel, state: LeadPageState, onOpenLead: (String) -> Unit) {
    val g = state.guardians ?: return
    val lead = state.detail?.lead ?: return
    if (lead.deletedAt != null) return
    val child = g.model == "child"
    if (!child && g.guardians.isEmpty() && g.siblings.isEmpty() && !g.canEdit) return
    var open by rememberSaveable { mutableStateOf(child) }
    var editing by remember { mutableStateOf<Guardian?>(null) }
    var adding by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val c = At.colors
    val canEdit = g.canEdit && !state.busy

    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.Users, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.gd_title), style = At.type.name, modifier = Modifier.weight(1f))
            if (g.siblings.isNotEmpty()) Pill(stringResource(S.string.gd_siblings_n, g.siblings.size), c.info)
            IconAction(
                if (open) AtIcons.ChevronUp else AtIcons.ChevronDown,
                stringResource(if (open) S.string.papers_fold else S.string.papers_unfold),
                { open = !open }
            )
        }
        if (!open) {
            g.guardians.firstOrNull()?.let { p ->
                Text(guardianTitle(p), style = At.type.bodySmall, color = c.textMuted)
            }
            return@AtCard
        }
        if (g.guardians.isEmpty()) {
            Text(stringResource(S.string.gd_none), style = At.type.bodySmall, color = c.textMuted)
        } else {
            RowGroup(
                rows = g.guardians.map<Guardian, @Composable () -> Unit> { x ->
                    {
                        ListLine(
                            title = guardianTitle(x),
                            sub = listOfNotNull(x.phone, x.occupation).joinToString(" · ").ifEmpty { null },
                            onClick = if (canEdit) ({ editing = x }) else null
                        ) {
                            if (x.isPrimary) Pill(stringResource(S.string.gd_primary), c.ok)
                            x.phone?.let { ph ->
                                IconAction(AtIcons.Phone, stringResource(S.string.gd_call), {
                                    context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$ph")))
                                })
                            }
                            (x.whatsapp ?: x.phone)?.let { wa ->
                                IconAction(AtIcons.MessageCircle, stringResource(S.string.gd_whatsapp), {
                                    openLeadWhatsApp(context, wa, null, null)
                                })
                            }
                        }
                    }
                }
            )
        }
        if (canEdit && g.guardians.size < g.max) {
            AtButton(
                stringResource(S.string.gd_add),
                { adding = true },
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Outline,
                icon = AtIcons.UserPlus,
                compact = true
            )
        }
        if (g.siblings.isNotEmpty()) {
            CapText(stringResource(S.string.gd_siblings))
            RowGroup(
                rows = g.siblings.map<Sibling, @Composable () -> Unit> { s ->
                    {
                        ListLine(
                            title = s.name,
                            sub = listOfNotNull(
                                s.course,
                                if (s.admitted) {
                                    stringResource(S.string.gd_sibling_admitted)
                                } else {
                                    s.stage?.let { localName(it, s.stageBn) }
                                },
                                s.studentRef
                            ).joinToString(" · "),
                            onClick = { onOpenLead(s.id) }
                        ) {
                            if (s.admitted) Pill("🎓", c.ok)
                        }
                    }
                }
            )
            Text(stringResource(S.string.gd_siblings_hint), style = At.type.bodySmall, color = c.textMuted)
        }
    }

    if (adding || editing != null) {
        GuardianSheet(
            guardian = editing,
            busy = state.busy,
            error = state.error,
            rules = state.rules("guardian"),
            fields = state.recordDefs("guardian"),
            onSave = { row ->
                vm.saveGuardian(editing?.id, row) {
                    adding = false
                    editing = null
                }
            },
            onDelete = editing?.let { e ->
                {
                    vm.deleteGuardian(e.id) {
                        editing = null
                    }
                }
            },
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }
}

@Composable
private fun guardianTitle(g: Guardian) =
    listOfNotNull(g.relation, g.name).joinToString(": ").ifEmpty { g.phone ?: stringResource(S.string.gd_guardian) }

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun GuardianSheet(
    guardian: Guardian?,
    busy: Boolean,
    error: String?,
    rules: FormRules,
    fields: List<FieldDef>,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onDelete: (() -> Unit)?,
    onDismiss: () -> Unit
) {
    var relation by remember { mutableStateOf(guardian?.relation.orEmpty()) }
    var name by remember { mutableStateOf(guardian?.name.orEmpty()) }
    var phone by remember { mutableStateOf(guardian?.phone.orEmpty()) }
    var whatsapp by remember { mutableStateOf(guardian?.whatsapp.orEmpty()) }
    var occupation by remember { mutableStateOf(guardian?.occupation.orEmpty()) }
    var nid by remember { mutableStateOf(guardian?.nid.orEmpty()) }
    var primary by remember { mutableStateOf(guardian?.isPrimary ?: false) }
    // Settings → Forms (D257): each field can be hidden or required
    val values = mapOf(
        "relation" to relation,
        "name" to name,
        "phone" to phone,
        "whatsapp" to whatsapp,
        "occupation" to occupation,
        "nid" to nid
    )
    // own guardian fields (D258): hidden ones keep their saved values; conditions and sections (D259)
    val base = guardian?.custom ?: kotlinx.serialization.json.JsonObject(emptyMap())
    var raw by remember { mutableStateOf(CustomFields.toRaw(base)) }
    val shownFields = rules.visible(fields, raw)
    val fieldProblems = shownFields.mapNotNull { f -> CustomFields.problem(f, raw[f.key])?.let { f.key to it } }.toMap()
    val missing = values.any { (k, v) -> rules.required(k) && v.isBlank() } || fieldProblems.isNotEmpty()
    AtSheet(
        title = stringResource(if (guardian == null) S.string.gd_add else S.string.gd_edit),
        onDismiss = onDismiss,
        buttons = {
            if (onDelete != null) {
                OutlinedButton(enabled = !busy, onClick = onDelete) { Text(stringResource(S.string.gd_remove)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && (name.isNotBlank() || phone.isNotBlank()) && !missing, onClick = {
                onSave(
                    buildJsonObject {
                        put("relation", relation.trim().ifEmpty { null })
                        put("name", name.trim().ifEmpty { null })
                        put("phone", phone.trim().ifEmpty { null })
                        put("whatsapp", whatsapp.trim().ifEmpty { null })
                        put("occupation", occupation.trim().ifEmpty { null })
                        put("nid", nid.trim().ifEmpty { null })
                        put("is_primary", primary)
                        put("custom", rules.recordValues(fields, raw, base))
                    }
                )
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        val relations = listOf(
            stringResource(S.string.gd_r_mother),
            stringResource(S.string.gd_r_father),
            stringResource(S.string.gd_r_other)
        )

        @Composable
        fun label(key: String, res: Int): String =
            stringResource(res).let { if (rules.required(key)) it.substringBefore(" (") + " *" else it }
        if (!rules.hidden("relation")) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                relations.forEach { r -> FilterPill(r, selected = relation == r, onClick = { relation = r }) }
            }
            OutlinedTextField(
                value = relation,
                onValueChange = { relation = it.take(40) },
                label = { Text(label("relation", S.string.gd_relation)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (!rules.hidden("name")) {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(120) },
                label = { Text(label("name", S.string.gd_name)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (!rules.hidden("phone")) {
            OutlinedTextField(
                value = phone,
                onValueChange = { phone = it.take(20) },
                label = { Text(label("phone", S.string.gd_phone)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (!rules.hidden("whatsapp")) {
            OutlinedTextField(
                value = whatsapp,
                onValueChange = { whatsapp = it.take(20) },
                label = { Text(label("whatsapp", S.string.gd_whatsapp_no)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (!rules.hidden("occupation")) {
            OutlinedTextField(
                value = occupation,
                onValueChange = { occupation = it.take(80) },
                label = { Text(label("occupation", S.string.gd_occupation)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (!rules.hidden("nid")) {
            OutlinedTextField(
                value = nid,
                onValueChange = { v -> nid = v.latinDigits().filter { it.isDigit() }.take(17) },
                label = { Text(label("nid", S.string.gd_nid)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (shownFields.isNotEmpty()) {
            RecordFieldInputs(rules, shownFields, raw, fieldProblems.filterValues { it != "required" }) { k, v -> raw = raw + (k to v) }
        }
        if (guardian?.isPrimary != true) {
            Toggle(stringResource(S.string.gd_make_primary), primary, stringResource(S.string.gd_primary_hint)) { primary = it }
        }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}
