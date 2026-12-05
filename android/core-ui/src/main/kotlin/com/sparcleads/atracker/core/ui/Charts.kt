package com.sparcleads.atracker.core.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.abs

/**
 * Plain charts for reports (§4.7, §4.8.5): one brand hue for magnitude, the second period lighter, numbers next to
 * the marks, tap a mark to read it. Identity colours (pie slices) come in a fixed order, never cycled.
 */
object ChartColors {
    private val light = listOf(0xFF257DE0, 0xFFF47230, 0xFF00B894, 0xFFF2A600, 0xFFEE7FAC, 0xFF008A17, 0xFF6A4CE2, 0xFFEC4647)
    private val dark = listOf(0xFF338CED, 0xFFE76624, 0xFF00A888, 0xFFD28E05, 0xFFE24D8B, 0xFF0AAC23, 0xFF9887EF, 0xFFEB6263)

    /** Slot [i] of the categorical order (0–7); "Other" is grey. */
    @Composable
    fun slot(i: Int): Color = if (i in 0..7) Color((if (At.colors.isDark) dark else light)[i]) else At.colors.textFaint
}

/** A short number for a mark: 1,234 → "1.2k". */
fun chartShort(v: Double?): String = when {
    v == null -> "—"
    abs(v) >= 1_000_000 -> "%.1fM".format(v / 1_000_000)
    abs(v) >= 10_000 -> "%.0fk".format(v / 1_000)
    abs(v) >= 1_000 -> "%.1fk".format(v / 1_000)
    v == Math.floor(v) -> v.toLong().toString()
    else -> "%.1f".format(v)
}

/** Vertical columns per bucket, Period B as a lighter column behind A. Tap a column to read it. */
@Composable
fun ColumnChart(
    labels: List<String>,
    a: List<Double?>,
    b: List<Double?>? = null,
    format: (Double?) -> String = ::chartShort,
    height: Dp = 120.dp
) {
    val c = At.colors
    var picked by remember { mutableIntStateOf(-1) }
    val n = maxOf(a.size, b?.size ?: 0)
    if (n == 0) return
    val max = (a + b.orEmpty()).maxOfOrNull { abs(it ?: 0.0) }?.takeIf { it > 0 } ?: 1.0
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            Modifier.fillMaxWidth().height(height),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            for (i in 0 until n) {
                Box(Modifier.weight(1f).fillMaxHeight().clickable { picked = i }, contentAlignment = Alignment.BottomCenter) {
                    b?.getOrNull(i)?.let { v ->
                        Box(
                            Modifier.fillMaxWidth().fillMaxHeight((abs(v) / max).toFloat().coerceAtLeast(0.02f))
                                .clip(RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp)).background(c.primary.copy(alpha = 0.25f))
                        )
                    }
                    val v = a.getOrNull(i) ?: 0.0
                    Box(
                        Modifier.fillMaxWidth(if (b != null) 0.6f else 1f).fillMaxHeight((abs(v) / max).toFloat().coerceAtLeast(0.02f))
                            .clip(RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp))
                            .background(if (picked == i || picked < 0) c.primary else c.primary.copy(alpha = 0.6f))
                    )
                }
            }
        }
        val i = picked
        Text(
            if (i in 0 until n) {
                labels.getOrElse(i) { "" } + " · " + format(a.getOrNull(i)) + (b?.let { "  /  " + format(it.getOrNull(i)) } ?: "")
            } else {
                labels.firstOrNull().orEmpty() + " – " + labels.lastOrNull().orEmpty()
            },
            style = At.type.bodySmall,
            color = c.textMuted
        )
    }
}

/** A line per period over the same bucket index (A solid, B lighter), with dots big enough to see. */
@Composable
fun LineChart(labels: List<String>, a: List<Double?>, b: List<Double?>? = null, format: (Double?) -> String = ::chartShort) {
    val c = At.colors
    var picked by remember { mutableIntStateOf(-1) }
    val n = maxOf(a.size, b?.size ?: 0)
    if (n == 0) return
    val all = (a + b.orEmpty()).filterNotNull()
    val max = all.maxOfOrNull { it }?.takeIf { it > 0 } ?: 1.0
    val min = minOf(0.0, all.minOfOrNull { it } ?: 0.0)
    val lineA = c.primary
    val lineB = c.primary.copy(alpha = 0.35f)
    val grid = c.divider
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Box(Modifier.fillMaxWidth().height(120.dp)) {
            Canvas(Modifier.fillMaxWidth().height(120.dp)) {
                val w = size.width
                val h = size.height
                fun x(i: Int) = if (n == 1) w / 2 else w * i / (n - 1)
                fun y(v: Double) = (h - (v - min) / (max - min) * h).toFloat()
                drawLine(grid, Offset(0f, y(0.0)), Offset(w, y(0.0)), strokeWidth = 1.dp.toPx())
                fun series(vals: List<Double?>, col: Color) {
                    val path = Path()
                    var started = false
                    vals.forEachIndexed { i, v ->
                        if (v == null) {
                            started = false
                            return@forEachIndexed
                        }
                        if (!started) path.moveTo(x(i), y(v)) else path.lineTo(x(i), y(v))
                        started = true
                    }
                    drawPath(path, col, style = Stroke(width = 2.dp.toPx()))
                    vals.forEachIndexed { i, v ->
                        if (v != null && (n <= 31 || i == picked)) drawCircle(col, radius = 3.dp.toPx(), center = Offset(x(i), y(v)))
                    }
                }
                b?.let { series(it, lineB) }
                series(a, lineA)
                if (picked in 0 until n) drawLine(grid, Offset(x(picked), 0f), Offset(x(picked), h), strokeWidth = 1.dp.toPx())
            }
            Row(Modifier.fillMaxWidth().height(120.dp)) {
                for (i in 0 until n) Box(Modifier.weight(1f).fillMaxHeight().clickable { picked = i })
            }
        }
        val i = picked
        Text(
            if (i in 0 until n) {
                labels.getOrElse(i) { "" } + " · " + format(a.getOrNull(i)) + (b?.let { "  /  " + format(it.getOrNull(i)) } ?: "")
            } else {
                labels.firstOrNull().orEmpty() + " – " + labels.lastOrNull().orEmpty()
            },
            style = At.type.bodySmall,
            color = c.textMuted
        )
    }
}

/** Horizontal bars with the value at the end; a second, lighter bar under each for Period B. */
@Composable
fun BarRows(rows: List<Triple<String, Double?, Double?>>, showB: Boolean = false, format: (Double?) -> String = ::chartShort) {
    val c = At.colors
    val max = rows.flatMap { listOf(it.second, it.third) }.maxOfOrNull { abs(it ?: 0.0) }?.takeIf { it > 0 } ?: 1.0
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        rows.forEach { (label, a, b) ->
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row {
                    Text(label, style = At.type.body, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(format(a) + (if (showB) "  /  " + format(b) else ""), style = At.type.label, color = c.textBody)
                }
                Bar(a, max, c.primary)
                if (showB) Bar(b, max, c.primary.copy(alpha = 0.35f))
            }
        }
    }
}

@Composable
private fun Bar(v: Double?, max: Double, color: Color) {
    Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(At.colors.divider)) {
        Box(
            Modifier.fillMaxWidth(
                (abs(v ?: 0.0) / max).toFloat().coerceIn(0f, 1f)
            ).height(6.dp).clip(RoundedCornerShape(3.dp)).background(color)
        )
    }
}

/** Stage by stage, each bar centred and as wide as its share of the first, with % of the first. */
@Composable
fun FunnelBars(rows: List<Pair<String, Double>>, format: (Double?) -> String = ::chartShort) {
    val c = At.colors
    val first = rows.firstOrNull()?.second?.takeIf { it > 0 } ?: return
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        rows.forEach { (label, v) ->
            val share = (v / first).toFloat().coerceIn(0f, 1f)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(label, style = At.type.bodySmall, modifier = Modifier.width(96.dp), maxLines = 1, overflow = TextOverflow.Ellipsis)
                Box(Modifier.weight(1f).height(22.dp), contentAlignment = Alignment.Center) {
                    Box(
                        Modifier.fillMaxWidth(
                            share.coerceAtLeast(0.02f)
                        ).fillMaxHeight().clip(RoundedCornerShape(4.dp)).background(c.primary)
                    )
                }
                Text(
                    format(v) + " · " + "%.0f%%".format(share * 100),
                    style = At.type.label,
                    color = c.textBody,
                    modifier = Modifier.width(84.dp),
                    maxLines = 1
                )
            }
        }
    }
}

/** A donut of shares (top 7 and "Other"), with a legend that names every slice and its share. */
@Composable
fun Donut(slices: List<Pair<String, Double>>, otherLabel: String, format: (Double?) -> String = ::chartShort) {
    val c = At.colors
    val positive = slices.filter { it.second > 0 }.sortedByDescending { it.second }
    if (positive.isEmpty()) return
    val shown = if (positive.size > 8) positive.take(7) + (otherLabel to positive.drop(7).sumOf { it.second }) else positive
    val total = shown.sumOf { it.second }
    val colors = shown.indices.map { i -> if (positive.size > 8 && i == 7) ChartColors.slot(-1) else ChartColors.slot(i) }
    val gap = c.surface
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Canvas(Modifier.size(120.dp)) {
            var start = -90f
            val stroke = 22.dp.toPx()
            val d = size.minDimension - stroke
            val tl = Offset((size.width - d) / 2, (size.height - d) / 2)
            shown.forEachIndexed { i, (_, v) ->
                val sweep = (v / total * 360).toFloat()
                drawArc(colors[i], start, sweep, false, tl, Size(d, d), style = Stroke(stroke))
                if (shown.size > 1) drawArc(gap, start + sweep - 0.8f, 1.6f, false, tl, Size(d, d), style = Stroke(stroke))
                start += sweep
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            shown.forEachIndexed { i, (label, v) ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(colors[i]))
                    Text(label, style = At.type.bodySmall, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(format(v) + " · " + "%.0f%%".format(v / total * 100), style = At.type.label, color = c.textBody)
                }
            }
        }
    }
}

/** A grid of cells shaded by value (one hue, light to dark), rows × columns; tap a cell to read it. */
@Composable
fun HeatGrid(rows: List<String>, cols: List<String>, value: (Int, Int) -> Double?, format: (Double?) -> String = ::chartShort) {
    val c = At.colors
    var picked by remember { mutableIntStateOf(-1) }
    val max = rows.indices.flatMap { r -> cols.indices.map { k -> value(r, k) ?: 0.0 } }.maxOrNull()?.takeIf { it > 0 } ?: 1.0
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(Modifier.horizontalScroll(rememberScrollState())) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    Box(Modifier.width(64.dp))
                    cols.forEach { Text(it, style = At.type.caption, color = c.textMuted, modifier = Modifier.width(22.dp), maxLines = 1) }
                }
                rows.forEachIndexed { r, name ->
                    Row(horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            name,
                            style = At.type.caption,
                            color = c.textMuted,
                            modifier = Modifier.width(64.dp),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        cols.indices.forEach { k ->
                            val v = value(r, k)
                            val idx = r * cols.size + k
                            Box(
                                Modifier.size(22.dp).clip(RoundedCornerShape(4.dp))
                                    .background(
                                        if (v == null ||
                                            v == 0.0
                                        ) {
                                            c.divider
                                        } else {
                                            c.primary.copy(alpha = 0.15f + 0.85f * (v / max).toFloat())
                                        }
                                    )
                                    .clickable { picked = idx }
                            )
                        }
                    }
                }
            }
        }
        if (picked >= 0 && cols.isNotEmpty()) {
            val r = picked / cols.size
            val k = picked % cols.size
            Text(
                rows.getOrElse(r) { "" } + " · " + cols.getOrElse(k) { "" } + " · " + format(value(r, k)),
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
}
