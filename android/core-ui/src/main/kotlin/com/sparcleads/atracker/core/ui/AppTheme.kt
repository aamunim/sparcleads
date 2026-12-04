package com.sparcleads.atracker.core.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

/** "#RRGGBB" → Color, or null when the text is not a colour (§1.19 branding). */
fun brandColor(hex: String?): Color? {
    if (hex == null || !Regex("^#[0-9A-Fa-f]{6}$").matches(hex)) return null
    return Color(0xFF000000 or hex.substring(1).toLong(16))
}

/** A colour role with its tinted background, for chips, notes and icon circles (§1.34.2). */
@Immutable
data class Tone(val fg: Color, val bg: Color, val strong: Color = fg)

/** The colour roles of §1.34.2, taken from the screen mockups (docs/mockups). */
@Immutable
data class AtColors(
    val background: Color,
    val surface: Color,
    val surfaceMuted: Color,
    val outline: Color,
    val divider: Color,
    val text: Color,
    val textBody: Color,
    val textMuted: Color,
    val textFaint: Color,
    val primary: Color,
    val onPrimary: Color,
    val neutral: Tone,
    val info: Tone,
    val sky: Tone,
    val ok: Tone,
    val warn: Tone,
    val danger: Tone,
    val ai: Tone,
    val whatsapp: Tone,
    val teal: Tone,
    val badge: Tone,
    val isDark: Boolean
)

private val LightColors = AtColors(
    background = Color(0xFFF4F6FA),
    surface = Color(0xFFFFFFFF),
    surfaceMuted = Color(0xFFF4F6FA),
    outline = Color(0xFFE3E7EF),
    divider = Color(0xFFEEF1F6),
    text = Color(0xFF1B1F2A),
    textBody = Color(0xFF3A4252),
    textMuted = Color(0xFF5B6474),
    textFaint = Color(0xFF94A3B8),
    primary = Color(0xFF2A47B8),
    onPrimary = Color(0xFFFFFFFF),
    neutral = Tone(Color(0xFF1B1F2A), Color(0xFFF4F6FA), Color(0xFF94A3B8)),
    info = Tone(Color(0xFF2A47B8), Color(0xFFEAF0FF), Color(0xFF2A47B8)),
    sky = Tone(Color(0xFF075985), Color(0xFFE0F2FE), Color(0xFF0369A1)),
    ok = Tone(Color(0xFF15803D), Color(0xFFE7F6EC), Color(0xFF15803D)),
    warn = Tone(Color(0xFF9A4B00), Color(0xFFFFF4E5), Color(0xFFD97706)),
    danger = Tone(Color(0xFFB91C1C), Color(0xFFFDE2E2), Color(0xFFDC2626)),
    ai = Tone(Color(0xFF5B21B6), Color(0xFFF1EAFE), Color(0xFF6D28D9)),
    whatsapp = Tone(Color(0xFF1F7A57), Color(0xFFE3F2EC), Color(0xFF1F7A57)),
    teal = Tone(Color(0xFF115E59), Color(0xFFE6F4F1), Color(0xFF0F766E)),
    badge = Tone(Color.White, Color(0xFFC81E1E)),
    isDark = false
)

private val DarkColors = AtColors(
    background = Color(0xFF0E1424),
    surface = Color(0xFF172036),
    surfaceMuted = Color(0xFF1E2A4A),
    outline = Color(0xFF2A3656),
    divider = Color(0xFF243050),
    text = Color(0xFFE8ECF4),
    textBody = Color(0xFFCBD3E1),
    textMuted = Color(0xFFA9B3C7),
    textFaint = Color(0xFF7C879C),
    primary = Color(0xFF9DB1EE),
    onPrimary = Color(0xFF0E1424),
    neutral = Tone(Color(0xFFE8ECF4), Color(0xFF1E2A4A), Color(0xFF7C879C)),
    info = Tone(Color(0xFFC7D3F5), Color(0xFF243566), Color(0xFF9DB1EE)),
    sky = Tone(Color(0xFFBAE6FD), Color(0xFF113A52), Color(0xFF38BDF8)),
    ok = Tone(Color(0xFFBBE7CB), Color(0xFF14331F), Color(0xFF4ADE80)),
    warn = Tone(Color(0xFFFCD9A8), Color(0xFF3D2A10), Color(0xFFF59E0B)),
    danger = Tone(Color(0xFFFCA5A5), Color(0xFF451A1A), Color(0xFFF87171)),
    ai = Tone(Color(0xFFDDD0FB), Color(0xFF2E1F55), Color(0xFFA78BFA)),
    whatsapp = Tone(Color(0xFFB4E5CF), Color(0xFF123526), Color(0xFF4ADE80)),
    teal = Tone(Color(0xFF99F6E4), Color(0xFF0F332F), Color(0xFF14B8A6)),
    badge = Tone(Color.White, Color(0xFFDC2626)),
    isDark = true
)

private val LocalAtColors = staticCompositionLocalOf { LightColors }

/** Access to the design tokens: `At.colors.ok.bg`, `At.type.cap`. */
object At {
    val colors: AtColors
        @Composable @ReadOnlyComposable
        get() = LocalAtColors.current
    val type: AtType
        @Composable @ReadOnlyComposable
        get() = AtTypography
}

/** Corner sizes from §1.34.2. */
object AtShape {
    val chip = RoundedCornerShape(999.dp)
    val control = RoundedCornerShape(12.dp)
    val tile = RoundedCornerShape(14.dp)
    val card = RoundedCornerShape(18.dp)
    val dialog = RoundedCornerShape(20.dp)
    val sheet = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp)
}

/**
 * The app theme. [accent] is the institution's brand colour (light mode only: in dark mode the
 * built-in colour keeps the contrast the design system checks).
 */
@Composable
fun AppTheme(darkTheme: Boolean = isSystemInDarkTheme(), accent: String? = null, content: @Composable () -> Unit) {
    val base = if (darkTheme) DarkColors else LightColors
    val brand = if (darkTheme) null else brandColor(accent)
    val c = if (brand == null) base else base.copy(primary = brand, info = base.info.copy(fg = brand, strong = brand))
    val scheme = if (darkTheme) {
        darkColorScheme(
            primary = c.primary, onPrimary = c.onPrimary,
            primaryContainer = c.info.bg, onPrimaryContainer = c.info.fg,
            secondary = c.primary, onSecondary = c.onPrimary,
            secondaryContainer = c.info.bg, onSecondaryContainer = c.info.fg,
            tertiary = c.ai.strong, tertiaryContainer = c.ai.bg, onTertiaryContainer = c.ai.fg,
            background = c.background, onBackground = c.text,
            // screens sit on the grey background; cards, sheets and dialogs are the white surface
            surface = c.background, onSurface = c.text,
            surfaceVariant = c.surfaceMuted, onSurfaceVariant = c.textMuted,
            surfaceContainerLowest = c.surface, surfaceContainerLow = c.surface,
            surfaceContainer = c.surface, surfaceContainerHigh = c.surface, surfaceContainerHighest = c.surface,
            inverseSurface = c.text, inverseOnSurface = c.background, inversePrimary = c.info.bg,
            outline = c.outline, outlineVariant = c.divider,
            error = c.danger.strong, onError = Color.White, errorContainer = c.danger.bg, onErrorContainer = c.danger.fg
        )
    } else {
        lightColorScheme(
            primary = c.primary, onPrimary = c.onPrimary,
            primaryContainer = c.info.bg, onPrimaryContainer = c.info.fg,
            secondary = c.primary, onSecondary = c.onPrimary,
            secondaryContainer = c.info.bg, onSecondaryContainer = c.info.fg,
            tertiary = c.ai.strong, tertiaryContainer = c.ai.bg, onTertiaryContainer = c.ai.fg,
            background = c.background, onBackground = c.text,
            // screens sit on the grey background; cards, sheets and dialogs are the white surface
            surface = c.background, onSurface = c.text,
            surfaceVariant = c.surfaceMuted, onSurfaceVariant = c.textMuted,
            surfaceContainerLowest = c.surface, surfaceContainerLow = c.surface,
            surfaceContainer = c.surface, surfaceContainerHigh = c.surface, surfaceContainerHighest = c.surface,
            inverseSurface = c.text, inverseOnSurface = c.background, inversePrimary = c.info.bg,
            outline = Color(0xFFC9D0DC), outlineVariant = c.outline,
            error = c.danger.fg, onError = Color.White, errorContainer = c.danger.bg, onErrorContainer = c.danger.fg
        )
    }
    val shapes = Shapes(
        extraSmall = RoundedCornerShape(8.dp),
        small = AtShape.control,
        medium = AtShape.tile,
        large = AtShape.card,
        extraLarge = RoundedCornerShape(24.dp)
    )
    CompositionLocalProvider(LocalAtColors provides c) {
        MaterialTheme(colorScheme = scheme, shapes = shapes, typography = materialTypography(), content = content)
    }
}
