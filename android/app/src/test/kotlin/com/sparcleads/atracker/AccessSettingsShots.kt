package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ContactsAccessConfig
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.StaffSmsConfig
import com.sparcleads.atracker.core.model.StaffSmsStatus
import com.sparcleads.atracker.core.model.StudentsTabConfig
import com.sparcleads.atracker.core.model.WhoAccess
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.ContactsAccessSettingsBody
import com.sparcleads.atracker.feature.leads.StaffSmsSettingsBody
import com.sparcleads.atracker.feature.leads.StudentsTabSettingsBody
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Students tab and Phone contacts access (D264) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class AccessSettingsShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val roles = listOf(
        RoleChoice("admin", "Admin", "অ্যাডমিন"),
        RoleChoice("team_leader", "Team Leader", "টিম লিডার"),
        RoleChoice("counsellor", "Counsellor", "কাউন্সেলর"),
        RoleChoice("accounts", "Accounts", "হিসাব")
    )
    private val people = listOf(
        MemberRow("u1", "রাকিব হাসান", roleKey = "counsellor", roleName = "Counsellor", roleNameBn = "কাউন্সেলর", status = "active"),
        MemberRow("u2", "নুসরাত জাহান", roleKey = "accounts", roleName = "Accounts", roleNameBn = "হিসাব", status = "active")
    )

    @Test fun studentsTab() = shot("acc-students-tab") {
        StudentsTabSettingsBody(
            cfg = StudentsTabConfig(enabled = true, who = WhoAccess("roles", roles = listOf("team_leader", "accounts"))),
            roles = roles, people = people, changed = true, loadError = null, error = null, saved = false, busy = false,
            onChange = {}, onSave = {}, onRetry = {}, onBack = {}
        )
    }

    @Test fun contactsAccess() = shot("acc-contacts") {
        ContactsAccessSettingsBody(
            cfg = ContactsAccessConfig(WhoAccess("users", userIds = listOf("u1"))),
            roles = roles, people = people, changed = false, loadError = null, error = null, saved = false, busy = false,
            onChange = {}, onSave = {}, onRetry = {}, onBack = {}
        )
    }

    @Test fun staffSms() = shot("staff-sms") {
        StaffSmsSettingsBody(
            cfg = StaffSmsConfig(enabled = true, dailyCap = 20, who = WhoAccess("roles", roles = listOf("team_leader", "counsellor"))),
            status = StaffSmsStatus(smsReady = true, today = 7, noPhone = listOf("নুসরাত জাহান")),
            roles = roles, people = people, changed = true, loadError = null, error = null, saved = false, busy = false,
            onChange = {}, onSave = {}, onRetry = {}, onBack = {}
        )
    }

    @Test fun staffSmsOff() = shot("staff-sms-off") {
        StaffSmsSettingsBody(
            cfg = StaffSmsConfig(),
            status = StaffSmsStatus(smsReady = false),
            roles = roles, people = people, changed = false, loadError = null, error = null, saved = false, busy = false,
            onChange = {}, onSave = {}, onRetry = {}, onBack = {}
        )
    }
}
