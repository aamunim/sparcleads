package com.sparcleads.atracker

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.ThemePrefs
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner

/** Light, dark or like the phone (D223). A choice applies at once; nothing to save. */
@Composable
fun AppearanceScreen(mode: String, onPick: (String) -> Unit, onBack: () -> Unit) {
    val c = At.colors
    AtScreen(stringResource(S.string.theme_title), onBack = onBack, backLabel = stringResource(S.string.auth_back)) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                ThemeTile(
                    stringResource(S.string.theme_system),
                    AtIcons.Smartphone,
                    Preview.Split,
                    mode == ThemePrefs.SYSTEM,
                    Modifier.weight(1f)
                ) {
                    onPick(ThemePrefs.SYSTEM)
                }
                ThemeTile(stringResource(S.string.theme_light), AtIcons.Sun, Preview.Light, mode == ThemePrefs.LIGHT, Modifier.weight(1f)) {
                    onPick(ThemePrefs.LIGHT)
                }
                ThemeTile(stringResource(S.string.theme_dark), AtIcons.Moon, Preview.Dark, mode == ThemePrefs.DARK, Modifier.weight(1f)) {
                    onPick(ThemePrefs.DARK)
                }
            }
            Banner(
                stringResource(
                    when (mode) {
                        ThemePrefs.LIGHT -> S.string.theme_light_sub
                        ThemePrefs.DARK -> S.string.theme_dark_sub
                        else -> S.string.theme_system_sub
                    }
                ),
                c.info,
                icon = AtIcons.Info
            )
        }
    }
}

private enum class Preview { Light, Dark, Split }

@Composable
private fun ThemeTile(label: String, icon: ImageVector, preview: Preview, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val c = At.colors
    Column(
        modifier
            .clip(AtShape.tile)
            .background(c.surface)
            .border(if (selected) 2.dp else 1.dp, if (selected) c.primary else c.outline, AtShape.tile)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(Modifier.fillMaxWidth().aspectRatio(0.62f).clip(RoundedCornerShape(10.dp)).border(1.dp, c.outline, RoundedCornerShape(10.dp))) {
            when (preview) {
                Preview.Light -> MiniPhone(LIGHT_BG, LIGHT_CARD, LIGHT_LINE, Modifier.weight(1f))
                Preview.Dark -> MiniPhone(DARK_BG, DARK_CARD, DARK_LINE, Modifier.weight(1f))
                Preview.Split -> {
                    MiniPhone(LIGHT_BG, LIGHT_CARD, LIGHT_LINE, Modifier.weight(1f))
                    MiniPhone(DARK_BG, DARK_CARD, DARK_LINE, Modifier.weight(1f))
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Icon(icon, null, Modifier.size(16.dp), tint = if (selected) c.primary else c.textMuted)
            Text(label, style = At.type.label, color = if (selected) c.primary else c.text, textAlign = TextAlign.Center, maxLines = 2)
        }
        Box(
            Modifier
                .size(20.dp)
                .clip(CircleShape)
                .background(if (selected) c.primary else Color.Transparent)
                .border(2.dp, if (selected) c.primary else c.outline, CircleShape),
            contentAlignment = Alignment.Center
        ) {
            if (selected) Icon(AtIcons.Check, null, Modifier.size(12.dp), tint = c.onPrimary)
        }
    }
}

/** A tiny drawing of a screen: header, a hero card and two rows. */
@Composable
private fun MiniPhone(bg: Color, card: Color, line: Color, modifier: Modifier) {
    Column(modifier.fillMaxHeight().background(bg)) {
        Box(Modifier.fillMaxWidth().height(14.dp).background(card))
        Column(Modifier.padding(6.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Box(Modifier.fillMaxWidth().height(26.dp).clip(RoundedCornerShape(5.dp)).background(HERO))
            repeat(3) {
                Box(Modifier.fillMaxWidth().height(12.dp).clip(RoundedCornerShape(4.dp)).background(card)) {
                    Box(Modifier.padding(start = 4.dp, top = 4.dp).size(width = 18.dp, height = 4.dp).background(line))
                }
            }
        }
    }
}

private val LIGHT_BG = Color(0xFFF4F6FA)
private val LIGHT_CARD = Color(0xFFFFFFFF)
private val LIGHT_LINE = Color(0xFFCBD3E1)
private val DARK_BG = Color(0xFF0E1424)
private val DARK_CARD = Color(0xFF172036)
private val DARK_LINE = Color(0xFF3A4766)
private val HERO = Color(0xFF2A47B8)
