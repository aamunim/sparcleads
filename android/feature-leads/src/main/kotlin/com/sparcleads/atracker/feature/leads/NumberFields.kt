package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtHero
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.Tone

/** "🏷 Principal of Badda College": who the person on a number is (D224). */
@Composable
internal fun IntroLine(text: String, modifier: Modifier = Modifier) {
    val ai = At.colors.ai
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(AtIcons.Tag, null, Modifier.size(15.dp), tint = ai.strong)
        Text(text, style = At.type.bodySmall.copy(fontSize = 13.5.sp), color = ai.fg)
    }
}

/** A borderless one-line input with a placeholder, for rows inside a card. */
@Composable
internal fun BareInput(
    value: String,
    onChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    keyboard: KeyboardType = KeyboardType.Text,
    big: Boolean = false
) {
    val c = At.colors
    val style = if (big) At.type.body.copy(fontSize = 16.sp, fontWeight = FontWeight.Medium) else At.type.body.copy(fontSize = 14.sp)
    Box(modifier, contentAlignment = Alignment.CenterStart) {
        if (value.isEmpty()) Text(placeholder, style = style, color = c.textFaint, maxLines = 1)
        BasicTextField(
            value = value,
            onValueChange = onChange,
            singleLine = true,
            textStyle = style.copy(color = c.text),
            cursorBrush = SolidColor(c.primary),
            keyboardOptions = KeyboardOptions(keyboardType = keyboard),
            modifier = Modifier.fillMaxWidth().semantics { contentDescription = placeholder }
        )
    }
}

/** The dashed-top strip under a number where its intro is written. */
@Composable
internal fun IntroField(value: String, onChange: (String) -> Unit, placeholder: String) {
    val c = At.colors
    val dash = c.outline
    Row(
        Modifier
            .fillMaxWidth()
            .background(c.surfaceMuted.copy(alpha = 0.55f))
            .drawBehind {
                drawLine(
                    dash,
                    Offset(0f, 0f),
                    Offset(size.width, 0f),
                    1.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 6f))
                )
            }
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Icon(AtIcons.Tag, null, Modifier.size(15.dp), tint = c.ai.strong)
        Text(stringResource(S.string.lead_intro), style = At.type.label.copy(fontSize = 12.5.sp), color = c.ai.fg)
        BareInput(value, { onChange(it.take(LeadForm.INTRO_MAX)) }, placeholder, Modifier.weight(1f))
    }
}

/**
 * One number of the lead (D224): a label chip ("Own", "Guardian"), the number, an optional
 * trailing control, and the intro strip under it.
 */
@Composable
internal fun PhoneCard(
    label: String,
    tone: Tone,
    phone: String,
    onPhone: (String) -> Unit,
    intro: String,
    onIntro: (String) -> Unit,
    error: String?,
    introHint: String,
    trailing: @Composable () -> Unit = {}
) {
    val c = At.colors
    val shape = RoundedCornerShape(14.dp)
    Column {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(shape)
                .background(c.surface)
                .border(if (error != null) 1.5.dp else 1.dp, if (error != null) c.danger.fg else c.outline, shape)
        ) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(start = 12.dp, end = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    label,
                    Modifier.clip(RoundedCornerShape(8.dp)).background(tone.bg).padding(horizontal = 8.dp, vertical = 3.dp),
                    style = At.type.label.copy(fontSize = 12.sp),
                    color = tone.fg
                )
                BareInput(phone, { onPhone(it.take(20)) }, "01XXXXXXXXX", Modifier.weight(1f), KeyboardType.Phone, big = true)
                trailing()
            }
            IntroField(intro, onIntro, introHint)
        }
        if (error != null) {
            Text(error, Modifier.padding(start = 4.dp, top = 4.dp), style = At.type.bodySmall, color = c.danger.fg)
        }
    }
}

/** The small WhatsApp switch on the own number: green when the number has WhatsApp. */
@Composable
internal fun WhatsAppChip(on: Boolean, onToggle: () -> Unit) {
    val c = At.colors
    Row(
        Modifier
            .heightIn(min = 36.dp)
            .clip(CircleShape)
            .background(if (on) c.ok.bg else Color.Transparent)
            .border(1.dp, if (on) c.ok.bg else c.outline, CircleShape)
            .clickable(role = Role.Switch, onClick = onToggle)
            .padding(horizontal = 9.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Icon(if (on) AtIcons.Check else AtIcons.MessageCircle, null, Modifier.size(14.dp), tint = if (on) c.ok.fg else c.textMuted)
        Text("WhatsApp", style = At.type.label.copy(fontSize = 11.5.sp), color = if (on) c.ok.fg else c.textMuted)
    }
}

/** A round 36 dp icon button (remove a number). */
@Composable
internal fun SmallIconButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    Box(
        Modifier.size(40.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onClick).semantics { contentDescription = label },
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, null, Modifier.size(18.dp), tint = At.colors.textMuted)
    }
}

/** "+ Another number": a dashed outline button. */
@Composable
internal fun DashedButton(text: String, onClick: () -> Unit) {
    val c = At.colors
    val line = c.outline
    Row(
        Modifier
            .fillMaxWidth()
            .height(46.dp)
            .clip(AtShape.control)
            .drawBehind {
                val r = 12.dp.toPx()
                drawRoundRect(
                    line,
                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(r, r),
                    style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 8f)))
                )
            }
            .clickable(role = Role.Button, onClick = onClick),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(AtIcons.Plus, null, Modifier.size(18.dp), tint = c.primary)
        Text(" $text", style = At.type.label.copy(fontSize = 14.sp), color = c.primary)
    }
}

/** "Bring numbers in without typing": call log, phonebook and paste on the brand gradient. */
@Composable
internal fun ImportCard(onCallLog: () -> Unit, onContacts: () -> Unit, onPaste: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().clip(AtShape.card).background(AtHero.brush).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Column {
            Text(stringResource(S.string.phn_card_title), style = At.type.name.copy(fontSize = 15.5.sp), color = AtHero.content)
            Text(stringResource(S.string.phn_card_sub), style = At.type.bodySmall.copy(fontSize = 12.5.sp), color = AtHero.contentMuted)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ImportTile(AtIcons.PhoneIncoming, stringResource(S.string.phn_call_log), onCallLog, Modifier.weight(1f))
            ImportTile(AtIcons.Contact, stringResource(S.string.phn_contacts), onContacts, Modifier.weight(1f))
            ImportTile(AtIcons.Copy, stringResource(S.string.phn_paste), onPaste, Modifier.weight(1f))
        }
    }
}

@Composable
private fun ImportTile(icon: ImageVector, text: String, onClick: () -> Unit, modifier: Modifier) {
    Column(
        modifier
            .clip(RoundedCornerShape(12.dp))
            .background(Color.White.copy(alpha = 0.16f))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 10.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Icon(icon, null, Modifier.size(20.dp), tint = AtHero.content)
        Text(text, style = At.type.label.copy(fontSize = 13.sp), color = AtHero.content, maxLines = 1)
    }
}

/** Hot / warm / cold as three tiles in their colours (D224). */
@Composable
internal fun RatingTiles(rating: String?, onPick: (String) -> Unit) {
    val c = At.colors
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf("hot" to c.danger, "warm" to c.warn, "cold" to c.sky).forEach { (key, tone) ->
            val on = rating == key
            val shape = RoundedCornerShape(12.dp)
            Box(
                Modifier
                    .weight(1f)
                    .height(46.dp)
                    .clip(shape)
                    .background(if (on) tone.bg else c.surface)
                    .border(if (on) 1.5.dp else 1.dp, if (on) tone.fg else c.outline, shape)
                    .clickable(role = Role.RadioButton) { onPick(key) },
                contentAlignment = Alignment.Center
            ) {
                Text(
                    stringResource(ratingText(key)),
                    style = At.type.label.copy(fontSize = 14.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium),
                    color = if (on) tone.fg else c.text
                )
            }
        }
    }
}

/** "More details (8)" as a tappable card row with what is inside. */
@Composable
internal fun MoreRow(title: String, sub: String, open: Boolean, onToggle: () -> Unit) {
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.card)
            .background(c.surface)
            .border(1.dp, c.outline, AtShape.card)
            .clickable(onClick = onToggle)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(Modifier.size(36.dp).clip(RoundedCornerShape(12.dp)).background(c.surfaceMuted), contentAlignment = Alignment.Center) {
            Icon(AtIcons.ListChecks, null, Modifier.size(18.dp), tint = c.textMuted)
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = At.type.name.copy(fontSize = 15.sp), color = c.text)
            Text(sub, style = At.type.bodySmall.copy(fontSize = 12.5.sp), color = c.textMuted)
        }
        Icon(if (open) AtIcons.ChevronUp else AtIcons.ChevronDown, null, Modifier.size(20.dp), tint = c.textMuted)
    }
}
