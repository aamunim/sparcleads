package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ExportFile
import com.sparcleads.atracker.core.model.ExportJob
import com.sparcleads.atracker.core.model.InstitutionLifecycle
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Institution → Data & closing (D244) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1600dp-xhdpi")
class DataClosingShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val ready = ExportJob(
        id = "j1", status = "ready", progress = 100,
        files = listOf(
            ExportFile("i/j1/leads.csv", "leads", 4120, 2_300_000),
            ExportFile("i/j1/call_logs.csv", "call_logs", 18_400, 5_100_000),
            ExportFile("i/j1/payments.csv", "payments", 640, 90_000)
        ),
        rows = 23_160, createdAt = "2026-12-18T04:10:00+00:00", readyAt = "2026-12-18T04:16:00+00:00",
        expiresAt = "2026-12-25T04:16:00+00:00", downloads = 1, by = "Omar Faruk"
    )
    private val view = InstitutionLifecycle(
        name = "Greenfield College", nameBn = "গ্রিনফিল্ড কলেজ", status = "active", paidUntil = "2027-01-31T18:00:00+00:00",
        canExport = true, canClose = true, canCloseNow = true, confirmed = false, keepDays = 7, exportsToday = 2,
        jobs = listOf(
            ExportJob(id = "j2", status = "running", progress = 45, createdAt = "2026-12-19T05:00:00+00:00", by = "Omar Faruk"),
            ready,
            ExportJob(
                id = "j0",
                status = "failed",
                createdAt = "2026-12-17T05:00:00+00:00",
                error = "upload leads.csv failed: 503",
                by = "Omar Faruk"
            )
        )
    )

    @Test fun overview() = shot("dc-overview") {
        DataClosingBody(
            view, null, busy = false, error = null, message = null, need2fa = false, downloading = null,
            onRetry = {}, onExport = {}, onCancelExport = {}, onDownload = {}, onClose = {}, onCancelClosing = {},
            onSecurity = {}, onBack = {}
        )
    }

    @Test fun needTwoStep() = shot("dc-need-2fa") {
        DataClosingBody(
            view.copy(jobs = listOf(ready), exportsToday = 1), null, busy = false, error = null, message = null, need2fa = true,
            downloading = DcDownload("j1", 1, 3),
            onRetry = {}, onExport = {}, onCancelExport = {}, onDownload = {}, onClose = {}, onCancelClosing = {},
            onSecurity = {}, onBack = {}
        )
    }

    @Test fun closing() = shot("dc-closing") {
        DataClosingBody(
            view.copy(
                status = "closing",
                closingAt = "2027-01-31T18:00:00+00:00",
                deletionAfter = "2027-02-07T18:00:00+00:00",
                canCloseNow = false,
                jobs = emptyList(),
                exportsToday = 0
            ),
            null, busy = false, error = null, message = "বন্ধ হওয়া ঠিক হয়েছে।", need2fa = false, downloading = null,
            onRetry = {}, onExport = {}, onCancelExport = {}, onDownload = {}, onClose = {}, onCancelClosing = {},
            onSecurity = {}, onBack = {}
        )
    }

    @Test fun notOwner() = shot("dc-not-owner", dark = true) {
        DataClosingBody(
            InstitutionLifecycle(name = "Greenfield College", status = "read_only"),
            null, busy = false, error = null, message = null, need2fa = false, downloading = null,
            onRetry = {}, onExport = {}, onCancelExport = {}, onDownload = {}, onClose = {}, onCancelClosing = {},
            onSecurity = {}, onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1000dp-xhdpi")
    @Test
    fun closeSheet() = shot("dc-close-sheet") {
        DcCloseSheet(view, busy = false, error = null, onConfirm = { _, _ -> }, onDismiss = {})
    }
}
