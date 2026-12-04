package com.sparcleads.atracker.core.ui

import androidx.compose.material3.Typography
import androidx.compose.runtime.Immutable
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/**
 * Inter for Latin text (bundled, Latin subset). Bangla letters are not in it, so Android draws them
 * with the system's Noto Sans Bengali, the font §1.34.2 asks for.
 */
val Inter = FontFamily(
    Font(R.font.inter_regular, FontWeight.Normal),
    Font(R.font.inter_medium, FontWeight.Medium),
    Font(R.font.inter_semibold, FontWeight.SemiBold),
    Font(R.font.inter_bold, FontWeight.Bold)
)

private fun style(size: Int, line: Int, weight: FontWeight, spacing: Double = 0.0) = TextStyle(
    fontFamily = Inter,
    fontSize = size.sp,
    lineHeight = line.sp,
    fontWeight = weight,
    letterSpacing = spacing.sp
)

/** The type scale of §1.34.2, plus the sizes the mockups use for list titles and numbers. */
@Immutable
data class AtType(
    val display: TextStyle = style(28, 34, FontWeight.Bold),
    val title: TextStyle = style(22, 28, FontWeight.Bold),
    val heading: TextStyle = style(17, 24, FontWeight.SemiBold),
    val name: TextStyle = style(15, 21, FontWeight.SemiBold),
    val body: TextStyle = style(15, 22, FontWeight.Normal),
    val bodySmall: TextStyle = style(13, 18, FontWeight.Normal),
    val label: TextStyle = style(13, 16, FontWeight.SemiBold),
    val caption: TextStyle = style(12, 16, FontWeight.Normal),
    val cap: TextStyle = style(12, 16, FontWeight.Bold, 0.6),
    val number: TextStyle = style(22, 28, FontWeight.Bold),
    val button: TextStyle = style(15, 20, FontWeight.SemiBold)
)

internal val AtTypography = AtType()

internal fun materialTypography(): Typography {
    val t = AtTypography
    return Typography(
        displayLarge = t.display,
        displayMedium = t.display,
        displaySmall = t.display,
        headlineLarge = t.title,
        headlineMedium = t.title,
        headlineSmall = t.title,
        titleLarge = t.title,
        titleMedium = t.heading,
        titleSmall = t.name,
        bodyLarge = t.body,
        bodyMedium = t.bodySmall.copy(fontSize = 14.sp, lineHeight = 20.sp),
        bodySmall = t.bodySmall,
        labelLarge = t.button,
        labelMedium = t.label,
        labelSmall = t.caption.copy(fontWeight = FontWeight.Medium)
    )
}
