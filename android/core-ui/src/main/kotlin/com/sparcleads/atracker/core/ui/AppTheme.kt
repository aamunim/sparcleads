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

@Composable
fun AppTheme(darkTheme: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val colors = if (darkTheme) darkColorScheme(primary = TealDark) else lightColorScheme(primary = Teal)
    MaterialTheme(colorScheme = colors, content = content)
}
