package com.sparcleads.atracker.core.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Button as M3Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card as M3Card
import androidx.compose.material3.CardColors
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip as M3FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.OutlinedButton as M3OutlinedButton
import androidx.compose.material3.TextButton as M3TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/*
 * Drop-in versions of the Material buttons, chips and cards with the mockups' look (§1.34.3):
 * 12 dp buttons, full pills for chips, white outlined cards. Screens import these instead of the
 * androidx.compose.material3 ones, so every screen gets the same components.
 */

private val Outline = Color(0xFFC9D0DC)

/** The filled main button: primary blue, 12 dp corners, 48 dp high. */
@Composable
fun Button(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, content: @Composable RowScope.() -> Unit) {
    val c = At.colors
    M3Button(
        onClick = onClick,
        modifier = modifier.defaultMinSize(minHeight = 48.dp),
        enabled = enabled,
        shape = AtShape.control,
        colors = ButtonDefaults.buttonColors(
            containerColor = c.primary,
            contentColor = c.onPrimary,
            disabledContainerColor = c.surfaceMuted,
            disabledContentColor = c.textFaint
        ),
        contentPadding = PaddingValues(horizontal = 18.dp, vertical = 10.dp)
    ) { CompositionLocalProvider(LocalTextStyle provides At.type.button) { content() } }
}

/** The second button: white with a grey outline. */
@Composable
fun OutlinedButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, content: @Composable RowScope.() -> Unit) {
    val c = At.colors
    M3OutlinedButton(
        onClick = onClick,
        modifier = modifier.defaultMinSize(minHeight = 48.dp),
        enabled = enabled,
        shape = AtShape.control,
        colors = ButtonDefaults.outlinedButtonColors(containerColor = c.surface, contentColor = c.text, disabledContentColor = c.textFaint),
        border = BorderStroke(1.dp, if (c.isDark) c.outline else Outline),
        contentPadding = PaddingValues(horizontal = 18.dp, vertical = 10.dp)
    ) { CompositionLocalProvider(LocalTextStyle provides At.type.button) { content() } }
}

/** A text-only button in the primary colour. */
@Composable
fun TextButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, content: @Composable RowScope.() -> Unit) {
    val c = At.colors
    M3TextButton(
        onClick = onClick,
        modifier = modifier,
        enabled = enabled,
        shape = AtShape.control,
        colors = ButtonDefaults.textButtonColors(contentColor = c.primary, disabledContentColor = c.textFaint)
    ) { CompositionLocalProvider(LocalTextStyle provides At.type.label.copy(fontSize = 14.5.sp)) { content() } }
}

/** A filter or choice chip: outlined pill when off, filled primary pill when on. */
@Composable
fun FilterChip(
    selected: Boolean,
    onClick: () -> Unit,
    label: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    leadingIcon: @Composable (() -> Unit)? = null,
    trailingIcon: @Composable (() -> Unit)? = null
) {
    val c = At.colors
    M3FilterChip(
        selected = selected,
        onClick = onClick,
        label = { CompositionLocalProvider(LocalTextStyle provides At.type.label.copy(fontSize = 14.sp)) { label() } },
        modifier = modifier.defaultMinSize(minHeight = 36.dp),
        enabled = enabled,
        leadingIcon = leadingIcon,
        trailingIcon = trailingIcon,
        shape = AtShape.chip,
        colors = FilterChipDefaults.filterChipColors(
            containerColor = c.surface,
            labelColor = c.text,
            selectedContainerColor = c.primary,
            selectedLabelColor = c.onPrimary,
            selectedLeadingIconColor = c.onPrimary,
            selectedTrailingIconColor = c.onPrimary,
            disabledContainerColor = c.surfaceMuted,
            disabledLabelColor = c.textFaint,
            disabledSelectedContainerColor = c.info.bg
        ),
        border = FilterChipDefaults.filterChipBorder(
            enabled = enabled,
            selected = selected,
            borderColor = if (c.isDark) c.outline else Outline,
            selectedBorderColor = c.primary,
            borderWidth = 1.dp,
            selectedBorderWidth = 1.dp
        )
    )
}

/** A white card with an outline and 18 dp corners (§1.34.2). */
@Composable
fun Card(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    colors: CardColors? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    val c = At.colors
    val colors = colors ?: CardDefaults.cardColors(containerColor = c.surface, contentColor = c.text)
    val border = BorderStroke(1.dp, c.outline)
    if (onClick != null) {
        M3Card(onClick = onClick, modifier = modifier, shape = AtShape.card, colors = colors, border = border, content = content)
    } else {
        M3Card(modifier = modifier, shape = AtShape.card, colors = colors, border = border, content = content)
    }
}

/** The round back arrow at the start of a screen header. */
@Composable
fun BackButton(onClick: () -> Unit, label: String = "Back") {
    IconButton(onClick = onClick, modifier = Modifier.size(44.dp).semantics { contentDescription = label }) {
        Box(contentAlignment = Alignment.Center) { Icon(AtIcons.ChevronLeft, null, Modifier.size(24.dp), tint = At.colors.text) }
    }
}

/** A round icon button for a header or a row (replaces text symbols such as ⋯ or ✕). */
@Composable
fun IconAction(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    onClick: () -> Unit,
    enabled: Boolean = true,
    tint: Color = At.colors.text
) {
    IconButton(onClick = onClick, enabled = enabled, modifier = Modifier.size(44.dp).semantics { contentDescription = label }) {
        Icon(icon, null, Modifier.size(22.dp), tint = if (enabled) tint else At.colors.textFaint)
    }
}
