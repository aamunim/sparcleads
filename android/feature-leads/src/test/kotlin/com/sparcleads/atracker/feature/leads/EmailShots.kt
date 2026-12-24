package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.EmailBatch
import com.sparcleads.atracker.core.model.EmailDomain
import com.sparcleads.atracker.core.model.EmailDomainCheck
import com.sparcleads.atracker.core.model.EmailFile
import com.sparcleads.atracker.core.model.EmailFiles
import com.sparcleads.atracker.core.model.EmailPreview
import com.sparcleads.atracker.core.model.EmailProvider
import com.sparcleads.atracker.core.model.LeadEmail
import com.sparcleads.atracker.core.model.LeadEmails
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Email to many leads, files and the SMTP account (D314). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class EmailShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) { content() }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test
    fun center() = shot("email-center") {
        val p = EmailPreview(selected = 640, noEmail = 96, sameEmail = 7, stopped = 12, willGet = 525, leftToday = 480, dailyCap = 500)
        assertEquals(45, p.later)
        EmailCounts(p, emailGroupName("active"), takenOut = 2)
        EmailFilesView(
            listOf(EmailFile("1", "Admission-circular-2027-final.pdf", 420_000), EmailFile("2", "fees.xlsx", 18_000)),
            busy = false,
            error = null,
            onAdd = {},
            onRemove = {}
        )
        EmailTrackingLine(true) {}
        Text(
            emailStateText("sent", "delivered", opened = true) + " · " + emailStateText("sent", "delivered", opened = true, clicked = true)
        )
        assertTrue(emailStateText("sent", "bounced", opened = true).startsWith("⚠"))
        EmailBatchCard(
            EmailBatch(
                id = "b",
                filterLabel = "কোর্স, ধাপ",
                subject = "ভর্তি বিজ্ঞপ্তি ২০২৭",
                body = "প্রিয় {first_name}, ভর্তির শেষ তারিখ ৩১ ডিসেম্বর।",
                files = listOf("Admission-circular-2027-final.pdf"),
                sent = 480,
                delivered = 455,
                opened = 210,
                clicked = 38,
                failed = 3,
                waiting = 42,
                by = "Asha",
                at = "2026-12-22T05:00:00Z"
            ),
            ZoneId.of("Asia/Dhaka"),
            onClick = {}
        )
    }

    @Test
    fun account() = shot("email-smtp") {
        EmailAccountFields(
            EmailAccountForm("smtp", "Test One", "office@example.org", host = "smtp.example.org", user = "office@example.org"),
            savedHint = "••••"
        ) {}
    }

    @Test
    @Config(qualifiers = "bn-w390dp-h1700dp-xhdpi")
    fun domain() = shot("email-domain") {
        val good = listOf("spf" to "send.example.org", "dkim" to "resend._domainkey.example.org", "dmarc" to "_dmarc.example.org")
        EmailDomainBlock("resend", EmailDomain("example.org", checks = good.map { (k, h) -> EmailDomainCheck(k, "ok", h) }))
        EmailDomainBlock("resend", EmailDomain("example.org", checks = good.map { (k, h) -> EmailDomainCheck(k, "missing", h) }))
        EmailDomainBlock(
            "smtp",
            EmailDomain(
                "example.org",
                checks = listOf(
                    EmailDomainCheck("spf", "double", "example.org"),
                    EmailDomainCheck("dkim", "unknown", "…._domainkey.example.org")
                )
            )
        )
        EmailDomainBlock("sendgrid", EmailDomain("gmail.com", mailbox = true))
        EmailDomainBlock("resend", EmailDomain(error = "dns"))
        val p = EmailProvider(id = "p", fromAddress = "admission@example.org", isActive = true)
        EmailDomainWarning(p.copy(domainChecks = listOf(EmailDomainCheck("spf", "missing"), EmailDomainCheck("dkim", "missing"))))
    }

    @Test
    fun events() = shot("email-events") {
        val p = EmailProvider(id = "p", kind = "resend", fromName = "Test One", fromAddress = "admission@example.org", hookToken = "t")
        EmailHookCard(p, {}, {})
        EmailHookCard(p.copy(hookSigned = true, lastEventAt = "2026-12-22T05:00:00Z"), {}, {})
        LeadEmailsBlock(
            LeadEmails(
                suppressed = true,
                items = listOf(
                    LeadEmail(
                        3,
                        subject = "ভর্তি বিজ্ঞপ্তি ২০২৭",
                        status = "sent",
                        delivery = "bounced",
                        at = "2026-12-22T05:00:00Z",
                        by = "Asha"
                    ),
                    LeadEmail(
                        2,
                        subject = "ফি জমার তারিখ",
                        status = "sent",
                        delivery = "delivered",
                        at = "2026-12-20T05:00:00Z",
                        by = "Asha"
                    ),
                    LeadEmail(1, subject = "স্বাগতম", status = "sent", at = "2026-12-18T05:00:00Z", by = "Asha")
                )
            ),
            ZoneId.of("Asia/Dhaka")
        )
    }

    @Test
    fun limits() {
        assertTrue(EmailFiles.fits(emptyList(), EmailFiles.MAX_BYTES))
        assertFalse(EmailFiles.fits(listOf(EmailFile("1", "a", 1)), EmailFiles.MAX_BYTES))
        assertFalse(EmailFiles.fits(List(5) { EmailFile("$it", "a", 1) }, 1))
        assertFalse(EmailAccountForm("smtp", "A", "a@example.org").ready)
        assertTrue(EmailAccountForm("smtp", "A", "a@example.org", host = "smtp.example.org", user = "a").ready)
        assertFalse("smtp_host" in EmailAccountForm("resend", "A", "a@example.org", host = "x").toJson())
    }
}
