package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.LeadPaper
import com.sparcleads.atracker.core.model.PaperFile
import com.sparcleads.atracker.core.model.SelfLinkStatus
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Papers the applicant sent, and where their form stands (D316). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class PaperFilesShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun papers() {
        val zone = ZoneId.of("Asia/Dhaka")
        val at = "2026-12-22T05:00:00Z"
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    SelfFormLine(
                        SelfLinkStatus(on = true, canSend = true, active = true, form = "submitted", formAt = at, filesWaiting = 2),
                        zone
                    ) {
                    }
                    PaperFilesBlock(
                        listOf(
                            LeadPaper(
                                "1",
                                "SSC certificate",
                                "এসএসসি সনদ",
                                files = listOf(PaperFile("a", "ssc.jpg", "image/jpeg", at = at))
                            ),
                            LeadPaper(
                                "2",
                                "Birth certificate",
                                "জন্ম নিবন্ধন",
                                files = listOf(
                                    PaperFile("b", "birth.pdf", at = at),
                                    PaperFile("c", "scan.jpg", "image/jpeg", status = "rejected", reason = "ছবি স্পষ্ট নয়", at = at)
                                )
                            ),
                            LeadPaper(
                                "3",
                                "Photo",
                                "ছবি",
                                status = "received",
                                files = listOf(PaperFile("d", "me.jpg", "image/jpeg", status = "accepted", at = at))
                            )
                        ),
                        zone,
                        canEdit = true,
                        onOpen = {},
                        onAccept = {},
                        onReject = {}
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/paper-files.png")
    }
}
