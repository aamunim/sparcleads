package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.DriveLink
import com.sparcleads.atracker.core.model.FilePaper
import com.sparcleads.atracker.core.model.FilesConfig
import com.sparcleads.atracker.core.model.LeadFile
import com.sparcleads.atracker.core.model.LeadFiles
import com.sparcleads.atracker.core.model.PaperRule
import com.sparcleads.atracker.core.model.PaperRuleDraft
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.WaitingFile
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Google Drive: not connected, ready, and disconnected at Google (D371). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class DriveShots {
    @get:Rule val rule = createComposeRule()

    private val ready = DriveLink(
        "ready",
        "office@test.invalid",
        at = "2026-12-22T05:00:00Z",
        by = "Asha",
        folder = "https://drive.google.com/drive/folders/1"
    )

    @Composable
    private fun Card(d: DriveLink) = DriveBody(
        d,
        ZoneId.of("Asia/Dhaka"),
        enabled = true,
        asking = false,
        onConnect = {},
        onOpen = {},
        onTest = {},
        onRemove = {}
    )

    @Test
    fun drive() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Card(DriveLink())
                    Card(ready)
                    Card(ready.copy(state = "broken"))
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/drive.png")
    }

    private fun file(id: String, mime: String, paper: String? = null, state: String = "saved") = LeadFile(
        id,
        "Scan $id",
        mime,
        420_000,
        paper = paper,
        at = "2026-12-22T05:00:00Z",
        by = "Asha",
        state = state,
        canDelete = state != "elsewhere"
    )

    private fun waiting(id: String, paperId: String? = null, error: String? = null) =
        WaitingFile(id, "l", "i/l/files", "Scan $id", "image/jpeg", "jpg", 420_000, paperId, "2026-12-22T05:00:00Z", error)

    @Test
    fun leadFiles() {
        val files = LeadFiles(
            on = true,
            canAdd = true,
            files = listOf(
                file("1", "image/jpeg", "SSC marksheet", "waiting"),
                file("2", "application/pdf"),
                file("3", "audio/mpeg", state = "failed"),
                file("4", "image/jpeg", state = "elsewhere"),
                file("5", "image/jpeg")
            )
        )
        val zone = ZoneId.of("Asia/Dhaka")
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    LeadFilesBody(
                        files.copy(papers = listOf(FilePaper("b", "Photo"))),
                        zone,
                        null,
                        FilesNote(S.string.lfile_queued, "3"),
                        {},
                        {},
                        {},
                        {},
                        waiting = listOf(
                            waiting("7", paperId = "b"),
                            waiting("8"),
                            waiting("9", error = "This lead was deleted.")
                        ),
                        current = "7"
                    )
                    LeadFilesBody(LeadFiles(on = true, drive = "broken", canAdd = true), zone, null, null, {}, {}, {}, {})
                    AddFileBody(
                        listOf(
                            FilePaper("a", "SSC marksheet", hasFile = true),
                            FilePaper("b", "Photo", rule = PaperRule("image", 300, 350, 100))
                        ),
                        "b",
                        {
                        },
                        {},
                        {}
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/lead-files.png")
    }

    @Test
    fun filesSettings() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    FilesSettings(FilesConfig(), listOf(RoleChoice("team_leader", "Team leader")), emptyList()) {}
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/files-settings.png")
    }

    @Test
    fun paperUploadRule() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(18.dp)
                ) {
                    PaperUploadFields(PaperRuleDraft("any", "300", "350", "100")) {}
                    PaperUploadFields(PaperRuleDraft("pdf", pdfKb = "500")) {}
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/paper-upload-rule.png")
    }
}
