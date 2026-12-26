package com.sparcleads.atracker.core.ui

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Spacing from §1.34.2: screen side padding 16, gap between cards 12. */
object AtSpace {
    val screen = 16.dp
    val gap = 12.dp
    val inCard = 16.dp
}

private val bengali = Regex("[\\u0980-\\u09FF]")

/** Overline caps (TODAY · YOU). Bangla text keeps its case and gets no letter spacing (§1.34.2). */
@Composable
fun CapText(text: String, modifier: Modifier = Modifier, color: Color = At.colors.textMuted) {
    val bangla = bengali.containsMatchIn(text)
    Text(
        if (bangla) text else text.uppercase(),
        modifier = modifier.semantics { heading() },
        style = if (bangla) At.type.cap.copy(letterSpacing = 0.sp) else At.type.cap,
        color = color
    )
}

/** A white card with a 1 dp outline and no shadow (§1.34.2 elevation). */
@Composable
fun AtCard(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    padding: PaddingValues = PaddingValues(AtSpace.inCard),
    color: Color = At.colors.surface,
    border: Color? = At.colors.outline,
    content: @Composable ColumnScope.() -> Unit
) {
    val shape = AtShape.card
    val base = modifier
        .fillMaxWidth()
        .clip(shape)
        .background(color, shape)
        .let { if (border != null) it.border(1.dp, border, shape) else it }
        .let { if (onClick != null) it.clickable(onClick = onClick) else it }
        .padding(padding)
    Column(base, verticalArrangement = Arrangement.spacedBy(10.dp), content = content)
}

/** A card with a caption header and an optional link on the right ("NEXT CALLS · 18 … See all"). */
@Composable
fun SectionCard(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    titleColor: Color = At.colors.textMuted,
    action: String? = null,
    onAction: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    AtCard(modifier) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            if (icon != null) Icon(icon, null, Modifier.size(16.dp), tint = titleColor)
            CapText(title, Modifier.weight(1f), titleColor)
            if (action != null && onAction != null) PillLink(action, onAction)
        }
        content()
    }
}

/**
 * A soft pill with a chevron for "See all" / "Open" style links (D224); [filled] for the main
 * action of a banner. At least 36 dp tall with a 48 dp touch target.
 */
@Composable
fun PillLink(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    filled: Boolean = false,
    tone: Tone = At.colors.info,
    chevron: Boolean = true
) {
    val c = At.colors
    val bg = if (filled) (if (tone == c.info) c.primary else tone.fg) else tone.bg
    val fg = if (filled) (if (tone == c.info) c.onPrimary else tone.bg) else tone.fg
    Row(
        modifier
            .heightIn(min = 36.dp)
            .clip(CircleShape)
            .background(bg)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(start = 14.dp, end = if (chevron) 10.dp else 14.dp, top = 7.dp, bottom = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Text(text, style = At.type.label.copy(fontSize = 13.5.sp), color = fg, maxLines = 1)
        if (chevron) Icon(AtIcons.ChevronRight, null, Modifier.size(16.dp), tint = fg)
    }
}

/** A full-width "See 16 more calls ›" line at the foot of a card (D224). */
@Composable
fun MoreLink(text: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = At.colors
    Column(modifier.fillMaxWidth()) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.outline))
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 44.dp)
                .clip(AtShape.control)
                .clickable(role = Role.Button, onClick = onClick)
                .padding(top = 8.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(text, style = At.type.label.copy(fontSize = 14.sp), color = c.primary)
            Icon(AtIcons.ChevronRight, null, Modifier.size(16.dp), tint = c.primary)
        }
    }
}

/** A grey placeholder bar that gently pulses while its content loads (D224). */
@Composable
fun SkeletonBar(modifier: Modifier = Modifier, width: Dp? = null, height: Dp = 14.dp) {
    val c = At.colors
    val pulse = rememberInfiniteTransition(label = "skeleton")
    val pulseAlpha by pulse.animateFloat(
        initialValue = 0.55f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(800), RepeatMode.Reverse),
        label = "alpha"
    )
    Box(
        modifier
            .let { if (width != null) it.width(width) else it.fillMaxWidth() }
            .height(height)
            .graphicsLayer { alpha = pulseAlpha }
            .clip(RoundedCornerShape(height / 2))
            .background(c.surfaceMuted)
    )
}

/** A card-shaped placeholder: a caption and [lines] pulsing bars. */
@Composable
fun SkeletonCard(modifier: Modifier = Modifier, lines: Int = 3) {
    AtCard(modifier) {
        SkeletonBar(width = 96.dp, height = 12.dp)
        repeat(lines) { i -> SkeletonBar(Modifier.fillMaxWidth(if (i % 2 == 0) 1f else 0.7f), height = 18.dp) }
    }
}

/** An underlined blue text link ("See all", "Reports"). */
@Composable
fun LinkText(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, underline: Boolean = true) {
    Text(
        text,
        modifier = modifier
            .clip(AtShape.control)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 4.dp, vertical = 6.dp),
        style = At.type.label.copy(
            fontSize = 14.sp,
            textDecoration = if (underline) androidx.compose.ui.text.style.TextDecoration.Underline else null
        ),
        color = At.colors.primary
    )
}

/** A grey tile with a big number and a label (Home "Today · you"). */
@Composable
fun StatTile(
    value: String,
    label: String,
    modifier: Modifier = Modifier,
    valueColor: Color = At.colors.text,
    onClick: (() -> Unit)? = null
) {
    Column(
        modifier
            .heightIn(min = 72.dp)
            .clip(AtShape.tile)
            .background(At.colors.surfaceMuted)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Text(value, style = At.type.number, color = valueColor, maxLines = 1)
        Text(label, style = At.type.bodySmall.copy(fontSize = 12.5.sp), color = At.colors.textMuted)
    }
}

/** A small rounded status pill ("Overdue", "Counselling", "82%"). */
@Composable
fun Pill(text: String, tone: Tone, modifier: Modifier = Modifier, icon: ImageVector? = null, bold: Boolean = true) {
    Row(
        modifier
            .clip(AtShape.chip)
            .background(tone.bg)
            .padding(horizontal = 9.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(13.dp), tint = tone.fg)
        Text(
            text,
            style = At.type.caption.copy(fontSize = 12.5.sp, fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Medium),
            color = tone.fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

/** A filter chip: outlined when off, filled with the primary colour when on. */
@Composable
fun FilterPill(text: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, icon: ImageVector? = null) {
    val c = At.colors
    Row(
        modifier
            .heightIn(min = 36.dp)
            .clip(AtShape.chip)
            .background(if (selected) c.primary else c.surface)
            .border(1.dp, if (selected) c.primary else Color(0xFFC9D0DC).copy(alpha = if (c.isDark) 0.3f else 1f), AtShape.chip)
            .clickable(role = Role.Checkbox, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(16.dp), tint = if (selected) c.onPrimary else c.text)
        Text(text, style = At.type.label.copy(fontSize = 14.sp), color = if (selected) c.onPrimary else c.text, maxLines = 1)
    }
}

/** Initials in a coloured circle; [ring] draws the 2 dp ring hot and warm leads get. */
@Composable
fun Avatar(
    name: String,
    modifier: Modifier = Modifier,
    tone: Tone = toneFor(name),
    size: Dp = 44.dp,
    ring: Boolean = false,
    letters: Int = 1,
    photo: ImageBitmap? = null
) {
    if (photo != null) {
        Image(photo, null, modifier.size(size).clip(CircleShape), contentScale = ContentScale.Crop)
        return
    }
    val initials = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.take(letters)
        .joinToString("") { it.first().uppercase() }.ifEmpty { "?" }
    Box(
        modifier
            .size(size)
            .let { if (ring) it.border(2.dp, tone.strong, CircleShape) else it }
            .padding(if (ring) 2.dp else 0.dp)
            .clip(CircleShape)
            .background(tone.bg),
        contentAlignment = Alignment.Center
    ) {
        Text(initials, style = At.type.name.copy(fontWeight = FontWeight.Bold, fontSize = (size.value * 0.36f).sp), color = tone.fg)
    }
}

/** A stable palette colour for a name (§1.34.8 initials avatar). */
@Composable
fun toneFor(name: String): Tone {
    val c = At.colors
    val palette = listOf(c.info, c.teal, c.ai, c.sky, c.warn, c.ok)
    return palette[Math.floorMod(name.hashCode(), palette.size)]
}

/** A 44 dp round icon button with a tinted background. */
@Composable
fun CircleIconButton(
    icon: ImageVector,
    contentDescription: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    container: Color = At.colors.surfaceMuted,
    tint: Color = At.colors.text,
    size: Dp = 44.dp,
    badge: String? = null
) {
    Box(modifier.size(size)) {
        Box(
            Modifier
                .size(size)
                .clip(CircleShape)
                .background(container)
                .clickable(role = Role.Button, onClick = onClick)
                .semantics { if (contentDescription != null) this.contentDescription = contentDescription },
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, null, Modifier.size(22.dp), tint = tint)
        }
        if (badge != null) {
            Text(
                badge,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .clip(AtShape.chip)
                    .background(At.colors.badge.bg)
                    .padding(horizontal = 5.dp, vertical = 1.dp),
                style = At.type.caption.copy(fontSize = 10.5.sp, fontWeight = FontWeight.Bold, lineHeight = 13.sp),
                color = At.colors.badge.fg
            )
        }
    }
}

/** A round action with a label under it (Call · WhatsApp · SMS · Note · Share on the lead page). */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun ActionCircle(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    container: Color,
    tint: Color,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onLongClick: (() -> Unit)? = null
) {
    Column(
        modifier
            .clip(AtShape.control)
            .combinedClickable(enabled = enabled, role = Role.Button, onClick = onClick, onLongClick = onLongClick)
            .padding(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(
            Modifier
                .size(50.dp)
                .clip(CircleShape)
                .background(if (enabled) container else At.colors.surfaceMuted)
                .border(1.dp, if (container == At.colors.surface) At.colors.outline else Color.Transparent, CircleShape),
            contentAlignment = Alignment.Center
        ) { Icon(icon, null, Modifier.size(22.dp), tint = if (enabled) tint else At.colors.textFaint) }
        Text(label, style = At.type.label, color = if (enabled) At.colors.text else At.colors.textFaint, maxLines = 1)
    }
}

/** The screen header: back arrow, title (with an optional muted count), and actions on the right. */
@Composable
fun AtTopBar(
    title: String,
    modifier: Modifier = Modifier,
    onBack: (() -> Unit)? = null,
    backLabel: String = "Back",
    count: String? = null,
    subtitle: String? = null,
    @Suppress("UNUSED_PARAMETER") white: Boolean = true,
    divider: Boolean = true,
    leading: (@Composable () -> Unit)? = null,
    /**
     * True when nothing above the bar keeps clear of the status bar (the screen does not pad
     * its own top): the bar then grows by the status bar's height so its content sits below it.
     */
    statusBarPadding: Boolean = false,
    actions: @Composable RowScope.() -> Unit = {}
) {
    val c = At.colors
    // The header is a solid bar (D223). When it sits right under the status bar it also paints the
    // status bar area, so every screen gets a full-width header without changing its own insets.
    val statusTop = WindowInsets.statusBars.getTop(LocalDensity.current).toFloat()
    var atTop by remember { mutableStateOf(false) }
    Column(
        modifier
            .fillMaxWidth()
            .onGloballyPositioned { atTop = statusTop > 0f && it.positionInWindow().y <= statusTop + 1f }
            .drawBehind {
                if (atTop) drawRect(c.surface, topLeft = Offset(0f, -statusTop), size = Size(size.width, statusTop))
            }
            .background(c.surface)
            .then(if (statusBarPadding) Modifier.windowInsetsPadding(WindowInsets.statusBars) else Modifier)
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .padding(start = if (onBack != null) 4.dp else AtSpace.screen, end = 12.dp, top = 6.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (onBack != null) {
                Box(
                    Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .clickable(role = Role.Button, onClick = onBack)
                        .semantics { contentDescription = backLabel },
                    contentAlignment = Alignment.Center
                ) { Icon(AtIcons.ChevronLeft, null, Modifier.size(24.dp), tint = c.text) }
            }
            leading?.invoke()
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        title,
                        modifier = Modifier.weight(1f, fill = false).semantics { heading() },
                        style = At.type.title,
                        color = c.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (count != null) {
                        Text(
                            count,
                            style = At.type.body.copy(fontWeight = FontWeight.Medium),
                            color = c.textMuted,
                            modifier = Modifier.padding(bottom = 3.dp)
                        )
                    }
                }
                if (subtitle != null) {
                    Text(subtitle, style = At.type.bodySmall, color = c.textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            actions()
        }
        if (divider) HorizontalDivider(color = c.outline, thickness = 1.dp)
    }
}

/** The deep brand gradient behind hero areas: the sign-in top and Home's day card (D223). */
object AtHero {
    val brush: Brush
        @Composable get() {
            val c = At.colors
            return if (c.isDark) {
                Brush.linearGradient(listOf(Color(0xFF2B4291), Color(0xFF1A2547)))
            } else {
                Brush.linearGradient(listOf(c.primary, lerp(c.primary, Color(0xFF0B1437), 0.5f)))
            }
        }

    /** Text and icons on the gradient. */
    val content: Color
        @Composable get() = if (At.colors.isDark) Color(0xFFF1F4FA) else Color.White

    val contentMuted: Color
        @Composable get() = content.copy(alpha = 0.78f)

    /** See-through chips and tiles on the gradient. */
    val glass: Color
        @Composable get() = Color.White.copy(alpha = if (At.colors.isDark) 0.10f else 0.16f)
}

/** The app's mark: a cap on a rounded square, in [container]. */
@Composable
fun AppMark(size: Dp, container: Color, tint: Color, modifier: Modifier = Modifier) {
    Box(
        modifier.size(size).clip(RoundedCornerShape(size * 0.28f)).background(container),
        contentAlignment = Alignment.Center
    ) { Icon(AtIcons.GraduationCap, null, Modifier.size(size * 0.54f), tint = tint) }
}

/**
 * The frame every full screen uses (D223): a solid [AtTopBar] at the top that also covers the
 * status bar, then [content] filling the rest, kept clear of the navigation bar and keyboard.
 * New screens should start from this so they get the header automatically; CI checks it
 * (scripts/ci/screen_header_check.py).
 */
@Composable
fun AtScreen(
    title: String,
    modifier: Modifier = Modifier,
    onBack: (() -> Unit)? = null,
    backLabel: String = "Back",
    subtitle: String? = null,
    count: String? = null,
    actions: @Composable RowScope.() -> Unit = {},
    bottomBar: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    val c = At.colors
    Column(modifier.fillMaxSize().background(c.background)) {
        Box(Modifier.fillMaxWidth().background(c.surface).windowInsetsPadding(WindowInsets.statusBars)) {
            AtTopBar(title, onBack = onBack, backLabel = backLabel, count = count, subtitle = subtitle, actions = actions)
        }
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .windowInsetsPadding(
                    WindowInsets.safeDrawing.only(
                        if (bottomBar == null) WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom else WindowInsetsSides.Horizontal
                    )
                )
                .imePadding(),
            content = content
        )
        bottomBar?.invoke()
    }
}

/** One tab of the bottom bar. */
data class NavTab(val key: String, val label: String, val icon: ImageVector, val badge: String? = null)

/** The bottom tab bar (§1.21 item 7): icon in a pill when selected, label under it. */
@Composable
fun AtBottomBar(tabs: List<NavTab>, selected: String, onSelect: (String) -> Unit, modifier: Modifier = Modifier) {
    val c = At.colors
    Column(modifier.fillMaxWidth().background(c.surface)) {
        HorizontalDivider(color = c.outline, thickness = 1.dp)
        Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(top = 8.dp, bottom = 6.dp)) {
            for (t in tabs) {
                val on = t.key == selected
                Column(
                    Modifier
                        .weight(1f)
                        .heightIn(min = 56.dp)
                        .clickable(role = Role.Tab, onClick = { onSelect(t.key) }),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Box {
                        Box(
                            Modifier
                                .width(58.dp)
                                .height(32.dp)
                                .clip(AtShape.chip)
                                .background(if (on) c.info.bg else Color.Transparent),
                            contentAlignment = Alignment.Center
                        ) { Icon(t.icon, null, Modifier.size(22.dp), tint = if (on) c.primary else c.textMuted) }
                        if (t.badge != null) {
                            Text(
                                t.badge,
                                Modifier
                                    .align(Alignment.TopEnd)
                                    .clip(AtShape.chip)
                                    .background(At.colors.badge.bg)
                                    .padding(horizontal = 5.dp),
                                style = At.type.caption.copy(fontSize = 10.sp, fontWeight = FontWeight.Bold),
                                color = At.colors.badge.fg
                            )
                        }
                    }
                    Text(
                        t.label,
                        style = At.type.label.copy(fontSize = 12.sp),
                        color = if (on) c.primary else c.textMuted,
                        maxLines = 1
                    )
                }
            }
        }
    }
}

/** The bar pinned under a screen with its main buttons (§1.21 item 9). */
@Composable
fun BottomActionBar(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    val c = At.colors
    Column(modifier.fillMaxWidth().background(c.surface)) {
        HorizontalDivider(color = c.outline, thickness = 1.dp)
        Row(
            Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = AtSpace.screen, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
            content = content
        )
    }
}

enum class ButtonKind { Primary, Tonal, Outline, Danger, DangerOutline, Ok, Ghost }

/** The one button of the design system: 48 dp high, 12 dp corners. */
@Composable
fun AtButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    kind: ButtonKind = ButtonKind.Primary,
    icon: ImageVector? = null,
    enabled: Boolean = true,
    compact: Boolean = false,
    /** A second tap right after the first is the same tap; false for a button pressed again and again (+ and −). */
    once: Boolean = true
) {
    val c = At.colors
    val last = remember { longArrayOf(Long.MIN_VALUE / 2) }
    val click = {
        val now = System.nanoTime() / 1_000_000
        if (!once || now - last[0] > 400) {
            last[0] = now
            onClick()
        }
    }
    val (bg, fg, line) = when (kind) {
        ButtonKind.Primary -> Triple(c.primary, c.onPrimary, null)
        ButtonKind.Tonal -> Triple(c.info.bg, c.info.fg, null)
        ButtonKind.Outline -> Triple(c.surface, c.text, Color(0xFFC9D0DC).copy(alpha = if (c.isDark) 0.3f else 1f))
        ButtonKind.Danger -> Triple(c.danger.strong, Color.White, null)
        ButtonKind.DangerOutline -> Triple(c.surface, c.danger.fg, Color(0xFFC9D0DC).copy(alpha = if (c.isDark) 0.3f else 1f))
        ButtonKind.Ok -> Triple(c.ok.fg.takeIf { !c.isDark } ?: c.ok.strong, if (c.isDark) c.background else Color.White, null)
        ButtonKind.Ghost -> Triple(Color.Transparent, c.primary, null)
    }
    val shape = AtShape.control
    Row(
        modifier
            .heightIn(min = if (compact) 40.dp else 48.dp)
            .clip(shape)
            .background(if (enabled) bg else c.surfaceMuted, shape)
            .let { m -> if (line != null) m.border(BorderStroke(1.dp, line), shape) else m }
            .clickable(enabled = enabled, role = Role.Button, onClick = click)
            .padding(horizontal = if (compact) 14.dp else 18.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            Icon(icon, null, Modifier.size(18.dp), tint = if (enabled) fg else c.textFaint)
            Spacer(Modifier.width(8.dp))
        }
        Text(text, style = At.type.button, color = if (enabled) fg else c.textFaint, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A banner for lasting conditions and nudges (§1.34.5): icon, text, and an action on the right. */
@Composable
fun Banner(
    text: String,
    tone: Tone,
    modifier: Modifier = Modifier,
    icon: ImageVector? = AtIcons.Clock,
    title: String? = null,
    action: String? = null,
    onAction: (() -> Unit)? = null,
    onClick: (() -> Unit)? = null
) {
    Row(
        modifier
            .fillMaxWidth()
            .clip(AtShape.tile)
            .background(tone.bg)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(20.dp), tint = tone.fg)
        Column(Modifier.weight(1f)) {
            if (title != null) Text(title, style = At.type.name, color = tone.fg)
            if (text.isNotEmpty()) {
                Text(
                    text,
                    style = At.type.bodySmall.copy(fontSize = 14.sp),
                    color = if (title != null) tone.fg.copy(alpha = 0.9f) else At.colors.text
                )
            }
        }
        if (action != null && onAction != null) PillLink(action, onAction, filled = true, tone = tone)
    }
}

/** A grey search box with a magnifier (Leads, Settings). */
@Composable
fun AtSearchField(value: String, onValueChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier) {
    val c = At.colors
    Row(
        modifier
            .fillMaxWidth()
            .height(46.dp)
            .clip(AtShape.control)
            .background(c.surfaceMuted)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Icon(AtIcons.Search, null, Modifier.size(18.dp), tint = c.textMuted)
        Box(Modifier.weight(1f)) {
            if (value.isEmpty()) Text(placeholder, style = At.type.body, color = c.textMuted, maxLines = 1)
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = true,
                textStyle = At.type.body.copy(color = c.text),
                cursorBrush = SolidColor(c.primary),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = placeholder }
            )
        }
        if (value.isNotEmpty()) {
            Icon(
                AtIcons.X,
                "Clear",
                Modifier
                    .size(20.dp)
                    .clip(CircleShape)
                    .clickable { onValueChange("") },
                tint = c.textMuted
            )
        }
    }
}

/** A list row with a letter or icon badge, title, subtitle and a chevron (Settings hub). */
@Composable
fun NavRow(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    badge: String? = null,
    icon: ImageVector? = null,
    tone: Tone = At.colors.ok,
    trailing: @Composable (() -> Unit)? = null,
    onClick: (() -> Unit)? = null
) {
    Row(
        modifier
            .fillMaxWidth()
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        if (badge != null || icon != null) {
            Box(
                Modifier.size(32.dp).clip(RoundedCorner9).background(tone.bg),
                contentAlignment = Alignment.Center
            ) {
                if (icon != null) {
                    Icon(icon, null, Modifier.size(18.dp), tint = tone.fg)
                } else {
                    Text(badge!!, style = At.type.label.copy(fontWeight = FontWeight.Bold), color = tone.fg)
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = At.type.name, color = At.colors.text)
            if (!subtitle.isNullOrEmpty()) Text(subtitle, style = At.type.bodySmall, color = At.colors.textMuted)
        }
        when {
            trailing != null -> trailing()
            onClick != null -> Icon(AtIcons.ChevronRight, null, Modifier.size(18.dp), tint = At.colors.textFaint)
        }
    }
}

/** A white rounded group of rows with thin dividers between them. */
@Composable
fun RowGroup(modifier: Modifier = Modifier, rows: List<@Composable () -> Unit>) {
    val c = At.colors
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = AtShape.tile,
        color = c.surface,
        border = BorderStroke(1.dp, c.outline)
    ) {
        Column {
            rows.forEachIndexed { i, row ->
                if (i > 0) HorizontalDivider(color = c.divider, thickness = 1.dp)
                row()
            }
        }
    }
}

/** A choice button with a coloured dot (the after-call outcomes). */
@Composable
fun OptionTile(text: String, dot: Color, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = At.colors
    Row(
        modifier
            .heightIn(min = 52.dp)
            .clip(AtShape.control)
            .background(if (selected) c.ok.bg else c.surface)
            .border(if (selected) 2.dp else 1.dp, if (selected) c.ok.fg else c.outline, AtShape.control)
            .clickable(role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Box(Modifier.size(9.dp).clip(CircleShape).background(dot))
        Text(text, style = At.type.label.copy(fontSize = 14.5.sp), color = c.text, maxLines = 2)
    }
}

/** A segmented control on a grey track (Hot · Warm · Cold). */
@Composable
fun Segmented(
    options: List<Pair<String, String>>,
    selected: String?,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    selectedColor: ((String) -> Color)? = null
) {
    val c = At.colors
    Row(
        modifier
            .fillMaxWidth()
            .clip(AtShape.control)
            .background(c.surfaceMuted)
            .padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        for ((key, label) in options) {
            val on = key == selected
            Box(
                Modifier
                    .weight(1f)
                    .heightIn(min = 40.dp)
                    .clip(RoundedCorner10)
                    .background(if (on) c.surface else Color.Transparent)
                    .clickable(role = Role.RadioButton, onClick = { onSelect(key) }),
                contentAlignment = Alignment.Center
            ) {
                Text(label, style = At.type.label.copy(fontSize = 14.sp), color = if (on) selectedColor?.invoke(key) ?: c.text else c.text)
            }
        }
    }
}

private val RoundedCorner10 = androidx.compose.foundation.shape.RoundedCornerShape(10.dp)
private val RoundedCorner9 = androidx.compose.foundation.shape.RoundedCornerShape(9.dp)

/** A labelled horizontal bar with its number (Home "This month · funnel"). */
@Composable
fun BarRow(label: String, value: String, fraction: Float, color: Color, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            label,
            style = At.type.bodySmall.copy(fontSize = 14.sp),
            color = At.colors.text,
            modifier = Modifier.width(110.dp),
            maxLines = 1
        )
        Box(Modifier.weight(1f).height(8.dp).clip(AtShape.chip).background(At.colors.divider)) {
            Box(Modifier.fillMaxWidth(fraction.coerceIn(0f, 1f)).height(8.dp).clip(AtShape.chip).background(color))
        }
        Text(
            value,
            style = At.type.label.copy(fontSize = 14.sp),
            color = At.colors.text,
            modifier = Modifier.width(44.dp),
            textAlign = TextAlign.End
        )
    }
}

/** The big rounded "＋ Add a lead" button over the list. */
@Composable
fun AtFab(
    onClick: () -> Unit,
    contentDescription: String,
    modifier: Modifier = Modifier,
    text: String? = null,
    icon: ImageVector = AtIcons.Plus
) {
    Surface(
        onClick = onClick,
        modifier = modifier.semantics { this.contentDescription = contentDescription },
        shape = androidx.compose.foundation.shape.RoundedCornerShape(16.dp),
        color = At.colors.primary,
        contentColor = At.colors.onPrimary,
        shadowElevation = 6.dp
    ) {
        Row(
            Modifier.heightIn(min = 56.dp).padding(horizontal = if (text != null) 20.dp else 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Icon(icon, null, Modifier.size(24.dp))
            if (text != null) Text(text, style = At.type.button.copy(fontSize = 15.5.sp))
        }
    }
}

/** A centred empty state with an icon, a line and an optional action (§1.33.8). */
@Composable
fun EmptyState(
    title: String,
    modifier: Modifier = Modifier,
    body: String? = null,
    icon: ImageVector = AtIcons.Inbox,
    action: String? = null,
    onAction: (() -> Unit)? = null
) {
    Column(
        modifier.fillMaxWidth().padding(vertical = 32.dp, horizontal = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Box(Modifier.size(56.dp).clip(CircleShape).background(At.colors.info.bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(26.dp), tint = At.colors.primary)
        }
        Text(title, style = At.type.heading, color = At.colors.text, textAlign = TextAlign.Center)
        if (body !=
            null
        ) {
            Text(body, style = At.type.bodySmall.copy(fontSize = 14.sp), color = At.colors.textMuted, textAlign = TextAlign.Center)
        }
        if (action != null && onAction != null) AtButton(action, onAction, kind = ButtonKind.Tonal, compact = true)
    }
}

/** A coloured dot and a line of muted text ("● Connected 3m 20s · 2h ago"). */
@Composable
fun DotLine(text: String, dot: Color, modifier: Modifier = Modifier, style: TextStyle = At.type.bodySmall) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(8.dp).clip(CircleShape).background(dot))
        Text(text, style = style, color = At.colors.textBody, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A collapsible card header: title, subtitle and a chevron (Timeline, Admission, Info). */
@Composable
fun ExpandHeader(title: String, subtitle: String?, expanded: Boolean, onToggle: () -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier.fillMaxWidth().clip(AtShape.control).clickable(role = Role.Button, onClick = onToggle).padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, style = At.type.heading, color = At.colors.text)
            if (subtitle !=
                null
            ) {
                Text(subtitle, style = At.type.bodySmall, color = At.colors.textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Icon(if (expanded) AtIcons.ChevronUp else AtIcons.ChevronDown, null, Modifier.size(20.dp), tint = At.colors.textMuted)
    }
}

/** One row inside a [RowGroup]: a leading slot, a name with a muted line under it, and a trailing slot. */
@Composable
fun ListLine(
    title: String,
    sub: String?,
    modifier: Modifier = Modifier,
    leading: (@Composable () -> Unit)? = null,
    subColor: Color = At.colors.textMuted,
    onClick: (() -> Unit)? = null,
    trailing: @Composable RowScope.() -> Unit = {}
) {
    Row(
        modifier
            .fillMaxWidth()
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        leading?.invoke()
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = At.type.name, color = At.colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!sub.isNullOrBlank()) {
                Text(sub, style = At.type.bodySmall, color = subColor, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        trailing()
    }
}
