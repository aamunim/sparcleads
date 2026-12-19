package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FileService
import com.sparcleads.atracker.core.model.FileServices
import com.sparcleads.atracker.core.model.LeadFile
import com.sparcleads.atracker.core.model.LeadFiles
import com.sparcleads.atracker.core.model.PaperRule
import com.sparcleads.atracker.core.model.UploadDefaults
import com.sparcleads.atracker.core.model.UploadRules
import com.sparcleads.atracker.core.ui.AppTheme
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Upload rules (D251), the lead Files card (D252) and File services (D253) in Bangla. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1800dp-xhdpi")
class UploadRulesShots {
    @get:Rule val rule = createComposeRule()

    private val photo = PaperRule("p1", "Passport size photos", "পাসপোর্ট সাইজ ছবি", "image", 300, 300, 60, null, true)
    private val rules = UploadRules(
        canEdit = true,
        defaults = UploadDefaults(),
        papers = listOf(
            PaperRule("p0", "SSC certificate", "এসএসসি সনদ"),
            photo,
            PaperRule("p2", "Birth certificate or NID", "জন্ম নিবন্ধন বা এনআইডি", "pdf", pdfMaxKb = 1024)
        )
    )

    @Test
    fun rulesList() {
        rule.setContent {
            AppTheme { UploadRulesBody(rules, UploadDefaults(imgMaxKb = 400), null, null, false, false, {}, {}, {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/upload-rules.png")
    }

    @Test
    fun paperRule() {
        rule.setContent {
            AppTheme { PaperRuleBody(photo, true, null, false, {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/upload-paper-rule.png")
    }

    private val files = LeadFiles(
        canEdit = true,
        folder = "i/l",
        files = listOf(
            LeadFile(
                "f1", "photo.jpg", "image/jpeg", 58_000, 2_400_000, 300, 300, "i/l/a.jpg", "p1", "Passport size photos",
                "পাসপোর্ট সাইজ ছবি", "Asha", "2026-12-18T09:30:00Z"
            ),
            LeadFile(
                "f2", "ssc-certificate.pdf", "application/pdf", 820_000, null, null, null, "i/l/b.pdf", "p0", "SSC certificate",
                "এসএসসি সনদ", "Asha", "2026-12-17T11:00:00Z"
            )
        )
    )

    @Test
    fun leadFiles() {
        rule.setContent {
            AppTheme {
                val shrinking = files.copy(
                    files = listOf(
                        LeadFile(
                            "f3", "transcript.pdf", "application/pdf", 6_300_000, null, null, null, "i/l/c.pdf", null, null, null,
                            "Asha", "2026-12-19T08:00:00Z", processState = "working"
                        )
                    ) + files.files
                )
                LeadFilesBody(shrinking, ZoneId.of("Asia/Dhaka"), null, FilesNote(S.string.lfile_shrinking_note), {}, {}, {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/lead-files.png")
    }

    @Test
    fun addFile() {
        rule.setContent {
            AppTheme { AddFileBody(rules, "p1", {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/lead-file-add.png")
    }

    @Test
    fun fileServices() {
        val data = FileServices(
            listOf(
                FileService("ilovepdf", keyHint = "••••9f3a", testState = "ok", lastOkAt = "2026-12-19T09:10:00Z", credits = 236),
                FileService("removebg")
            )
        )
        rule.setContent {
            AppTheme { FileServicesBody(data, false, null, { _, _ -> }, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/file-services.png")
    }
}
