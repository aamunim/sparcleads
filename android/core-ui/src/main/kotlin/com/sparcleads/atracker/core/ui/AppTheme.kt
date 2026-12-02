package com.sparcleads.atracker.core.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Colours follow §1.34 (design system). Full tokens arrive with the design-system step.
private val Teal = Color(0xFF0F766E)
private val TealDark = Color(0xFF5EEAD4)

/** "#RRGGBB" → Color, or null when the text is not a colour (§1.19 branding). */
fun brandColor(hex: String?): Color? {
    if (hex == null || !Regex("^#[0-9A-Fa-f]{6}$").matches(hex)) return null
    return Color(0xFF000000 or hex.substring(1).toLong(16))
}

/**
 * The app theme. [accent] is the institution's brand colour (light mode only: in dark mode the
 * built-in colour keeps the contrast the design system checks).
 */
@Composable
fun AppTheme(darkTheme: Boolean = isSystemInDarkTheme(), accent: String? = null, content: @Composable () -> Unit) {
    val colors = if (darkTheme) {
        darkColorScheme(primary = TealDark)
    } else {
        lightColorScheme(primary = brandColor(accent) ?: Teal)
    }
    MaterialTheme(colorScheme = colors, content = content)
}
