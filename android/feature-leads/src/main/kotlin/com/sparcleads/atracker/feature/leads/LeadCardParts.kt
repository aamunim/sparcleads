package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CardFacts
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FormulaFields
import com.sparcleads.atracker.core.model.LeadCardDesign
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.Tone
import java.time.Duration
import java.time.Instant
import java.time.ZoneId

// The parts of a lead card that Settings → Lead cards → Card design decides (D307).

/** Whole days since the lead came into its stage; null when closed. */
internal fun stageDays(row: LeadRow, now: Instant): Int? {
    if (row.closedAt != null) return null
    val since = LeadTime.parse(row.stageSince ?: row.createdAt) ?: return null
    return Duration.between(since, now).toDays().toInt().coerceAtLeast(0)
}

@Composable
internal fun badgeTone(color: String): Tone {
    val c = At.colors
    return when (color) {
        "red" -> c.danger
        "amber" -> c.warn
        "green" -> c.ok
        "blue" -> c.info
        "purple" -> c.ai
        else -> c.neutral
    }
}

/** What `lead_card_facts` gave for this lead, with the calculated fields worked out (D383). */
internal fun LeadsState.factsOf(row: LeadRow, zone: ZoneId): CardFacts? = cardFacts[row.id]?.let { f ->
    f.copy(custom = FormulaFields.fill(cardFields, f.custom, FormulaFields.Facts(row.name, row.createdAt, row.score), zone))
}

/** The facts under the name, in the design's order; a fact the lead has no value for is left out. */
@Composable
internal fun cardFactTexts(row: LeadRow, state: LeadsState, now: Instant, zone: ZoneId): List<String> {
    val extra = state.factsOf(row, zone)
    val bn = localName("en", "bn") == "bn"
    return state.cardDesign.facts.mapNotNull { key ->
        when (key) {
            "course" -> row.courseIds.firstNotNullOfOrNull { id -> state.lookups.courses.firstOrNull { it.id == id } }?.displayName()
            "source" -> state.lookups.source(row.sourceId)?.displayName()
            "phone" -> row.contact
            "assigned_to" -> extra?.assignee
            "guardian" -> extra?.guardian?.let { stringResource(S.string.cd_guardian_v, it) }
            "stage_days" -> stageDays(row, now)?.let { stringResource(S.string.cd_stage_days_v, it) }
            "fee" -> extra?.fee?.let { stringResource(feeLabel(it)) }
            "added" -> LeadTime.day(row.createdAt, zone)?.let { stringResource(S.string.cd_added_v, it) }
            else -> state.cardFields.firstOrNull { LeadCardDesign.FIELD + it.key == key }?.let { f ->
                val yes = stringResource(S.string.cf_yes)
                val no = stringResource(S.string.cf_no)
                CustomFields.display(f, extra?.custom?.get(f.key), bn, yes, no)?.let { "${f.label(bn)}: $it" }
            }
        }
    }
}

@Composable
internal fun CardFactsLine(facts: List<String>, lines: Int) = Text(
    facts.joinToString(" · "),
    style = At.type.bodySmall,
    color = At.colors.textMuted,
    maxLines = lines,
    overflow = TextOverflow.Ellipsis
)

/** The card's buttons, in the design's order; one that cannot work for this lead is left out. */
@Composable
internal fun CardButtons(
    row: LeadRow,
    actions: List<String>,
    onCall: ((String) -> Unit)?,
    onSms: ((LeadRow) -> Unit)?,
    onNote: (String) -> Unit,
    onNext: ((LeadRow) -> Unit)?
) {
    val c = At.colors
    val context = LocalContext.current
    // three buttons are a little smaller, so the name keeps its room
    val small = if (actions.size > 2) 36.dp else 40.dp
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(if (actions.size > 2) 6.dp else 12.dp)
    ) {
        actions.forEach { a ->
            when (a) {
                "whatsapp" -> {
                    val wa = row.whatsappNumber ?: row.phone
                    if (wa != null || row.whatsappUsername != null) {
                        CircleIconButton(AtIcons.MessageCircle, stringResource(S.string.lcard_wa_a11y, row.name), {
                            openLeadWhatsApp(context, wa, row.whatsappUsername, null, WaTrack(row.id, row.name, "lead_list")).message?.let {
                                Toast.makeText(context, it, Toast.LENGTH_SHORT).show()
                            }
                        }, container = c.whatsapp.bg, tint = c.whatsapp.fg, size = small)
                    }
                }
                // the call goes straight out from the list (D281)
                "call" -> if (row.phone != null && onCall != null) {
                    CircleIconButton(AtIcons.Phone, stringResource(S.string.lcard_call_a11y, row.name), {
                        onCall(row.id)
                    }, container = c.ok.fg, tint = c.onPrimary, size = if (actions.size > 2) 40.dp else 48.dp)
                }
                "sms" -> if (row.phone != null && onSms != null) {
                    CircleIconButton(AtIcons.MessageSquare, stringResource(S.string.cd_sms_a11y, row.name), {
                        onSms(row)
                    }, container = c.sky.bg, tint = c.sky.fg, size = small)
                }
                "note" -> CircleIconButton(AtIcons.FileText, stringResource(S.string.cd_note_a11y, row.name), {
                    onNote(row.id)
                }, container = c.info.bg, tint = c.info.fg, size = small)
                "next_call" -> if (onNext != null) {
                    CircleIconButton(AtIcons.Clock, stringResource(S.string.cd_next_a11y, row.name), {
                        onNext(row)
                    }, container = c.warn.bg, tint = c.warn.fg, size = small)
                }
            }
        }
    }
}
