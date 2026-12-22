package com.sparcleads.atracker

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ChangeLine
import com.sparcleads.atracker.core.model.ChangedLead
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.ChangeRows
import java.time.Instant
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** One line for one action on many leads (D356), closed and open. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h700dp-xhdpi")
class ChangeLogShots {
    @get:Rule val rule = createComposeRule()

    private fun line(
        id: Long,
        action: String,
        kind: String,
        lead: String,
        n: Int = 1,
        leads: List<String>? = null,
        restore: Boolean = false
    ) = ChangeLine(
        id = id,
        at = "2026-12-22T05:1$id:00Z",
        user = "কামাল হোসেন",
        action = action,
        kind = kind,
        leadId = "l$id",
        lead = lead,
        canRestore = restore,
        n = n,
        leads = leads?.mapIndexed { i, x -> ChangedLead("x$i", x) }
    )

    @Test fun groups() {
        rule.setContent {
            AppTheme {
                Column(Modifier.padding(16.dp)) {
                    ChangeRows(
                        list = listOf(
                            line(
                                4,
                                "stage_changed",
                                "stage",
                                "রাফিয়া ইসলাম",
                                54,
                                listOf("রাফিয়া ইসলাম", "সাকিব হাসান", "নুসরাত জাহান", "তানভীর")
                            ),
                            line(3, "tag_added", "tag", "মিম আক্তার", 12, listOf("মিম আক্তার")),
                            line(2, "note_deleted", "removed_entry", "সালমা বেগম", restore = true),
                            line(1, "created", "added", "রহিম উদ্দিন")
                        ),
                        zone = ZoneId.of("Asia/Dhaka"),
                        now = Instant.parse("2026-12-22T06:00:00Z"),
                        canUndoMerge = true,
                        onOpen = {},
                        onUnmerge = {},
                        onRestore = {},
                        opened = 4
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/change-groups.png")
    }
}
