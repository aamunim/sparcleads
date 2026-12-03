package com.sparcleads.atracker.core.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp

/**
 * A bottom sheet with a title, a scrolling body and a row of buttons (mockups #5, #21, #22, #23).
 * The buttons share the width equally, like the mockups' "Cancel · Save" rows.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AtSheet(
    title: String,
    onDismiss: () -> Unit,
    subtitle: String? = null,
    buttons: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    val c = At.colors
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        shape = AtShape.sheet,
        containerColor = c.surface,
        contentColor = c.text
    ) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding()) {
            Column(Modifier.padding(horizontal = AtSpace.screen), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = At.type.title, color = c.text)
                if (!subtitle.isNullOrBlank()) Text(subtitle, style = At.type.bodySmall, color = c.textMuted)
            }
            Column(
                Modifier
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState())
                    .padding(start = AtSpace.screen, end = AtSpace.screen, top = 14.dp, bottom = 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                content = content
            )
            if (buttons != null) {
                HorizontalDivider(color = c.outline, thickness = 1.dp)
                EqualRow(Modifier.fillMaxWidth().padding(horizontal = AtSpace.screen, vertical = 12.dp), buttons)
            }
        }
    }
}

/** Lays its children side by side; the last one (the main action) gets twice the width of the others. */
@Composable
private fun EqualRow(modifier: Modifier, content: @Composable () -> Unit) {
    Layout(content, modifier) { measurables, constraints ->
        val gap = 10.dp.roundToPx()
        val n = measurables.size
        if (n == 0) return@Layout layout(constraints.maxWidth, 0) {}
        val shares = List(n) { if (it == n - 1 && n > 1) 2 else 1 }
        val unit = (constraints.maxWidth - gap * (n - 1)) / shares.sum()
        val placeables = measurables.mapIndexed { i, m ->
            val w = if (i == n - 1) constraints.maxWidth - gap * (n - 1) - unit * (shares.sum() - shares[i]) else unit * shares[i]
            m.measure(Constraints.fixedWidth(w.coerceAtLeast(0)))
        }
        val h = placeables.maxOf { it.height }
        layout(constraints.maxWidth, h) {
            var x = 0
            placeables.forEach {
                it.placeRelative(x, (h - it.height) / 2)
                x += it.width + gap
            }
        }
    }
}
