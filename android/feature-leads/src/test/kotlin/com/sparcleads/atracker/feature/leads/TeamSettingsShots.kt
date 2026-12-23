package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.CallLockConfig
import com.sparcleads.atracker.core.model.DoubleCallConfig
import com.sparcleads.atracker.core.model.NotificationKind
import com.sparcleads.atracker.core.model.NotificationsConfig
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.SelfServiceConfig
import com.sparcleads.atracker.core.model.WebAccessConfig
import com.sparcleads.atracker.core.model.WebAccessInfo
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Team (D248): double-call warning, call lock and notifications, in Bangla. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1800dp-xhdpi")
class TeamSettingsShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun doubleCall() {
        rule.setContent {
            AppTheme {
                DoubleCallSettingsBody(
                    cfg = DoubleCallConfig(minutes = 60, countAttempts = true),
                    changed = true,
                    loadError = null,
                    error = null,
                    saved = false,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onRetry = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/team-double-call.png")
    }

    @Test
    fun callLock() {
        rule.setContent {
            AppTheme {
                CallLockSettingsBody(
                    cfg = CallLockConfig(override = "admin_tl", whatsapp = true),
                    changed = false,
                    loadError = null,
                    error = null,
                    saved = true,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onRetry = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/team-call-lock.png")
    }

    @Test
    fun notifications() {
        val kinds = listOf(
            NotificationKind("lead_assigned", "leads", true, 1, "Lead assigned to you", "আপনাকে লিড দেওয়া হয়েছে"),
            NotificationKind("call_due", "leads", true, 2, "Next call is due", "পরের কলের সময় হয়েছে"),
            NotificationKind("handover_new", "handover", true, 3, "New handover", "নতুন হস্তান্তর"),
            NotificationKind("admitted", "admission", true, 4, "Student admitted", "শিক্ষার্থী ভর্তি হয়েছে"),
            NotificationKind("feedback_new", "feedback", true, 5, "New feedback", "নতুন মতামত"),
            NotificationKind("security", "system", false, 6, "Security alert", "নিরাপত্তা সতর্কতা")
        )
        rule.setContent {
            AppTheme {
                NotificationSettingsBody(
                    cfg = NotificationsConfig(mapOf("call_due" to false)),
                    kinds = kinds,
                    quiet = QuietHours(),
                    changed = true,
                    loadError = null,
                    error = null,
                    saved = false,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onRetry = {},
                    onOpenSla = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/team-notifications.png")
    }

    @Config(qualifiers = "bn-w390dp-h2200dp-xhdpi")
    @Test
    fun applicantPage() {
        rule.setContent {
            AppTheme {
                SelfServiceSettingsBody(
                    cfg = SelfServiceConfig(offerLetter = true, termsBn = "ভর্তি ফি ফেরতযোগ্য নয়।\nমূল সনদ ভর্তির দিন আনতে হবে।"),
                    changed = true,
                    loadError = null,
                    error = null,
                    saved = false,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onRetry = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/applicant-page-settings.png")
    }

    @Test
    fun webAccess() {
        rule.setContent {
            AppTheme {
                WebAccessSettingsBody(
                    cfg = WebAccessConfig(mode = "roles", roles = listOf("team_leader")),
                    info = WebAccessInfo(webEnabled = true, allowed = true),
                    roles = listOf(
                        RoleChoice("owner", "Owner", "মালিক"),
                        RoleChoice("admin", "Admin", "অ্যাডমিন"),
                        RoleChoice("team_leader", "Team Leader", "টিম লিডার"),
                        RoleChoice("counsellor", "Counsellor", "কাউন্সেলর"),
                        RoleChoice("accounts", "Accounts", "হিসাব")
                    ),
                    people = emptyList(),
                    changed = true,
                    loadError = null,
                    error = null,
                    saved = false,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onRetry = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/team-web-access.png")
    }

    @Test
    fun webAccessOff() {
        rule.setContent {
            AppTheme {
                WebAccessSettingsBody(
                    cfg = WebAccessConfig(),
                    info = WebAccessInfo(webEnabled = false),
                    roles = emptyList(),
                    people = emptyList(),
                    changed = false,
                    loadError = null,
                    error = null,
                    saved = false,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onRetry = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/team-web-access-off.png")
    }
}
