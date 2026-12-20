package com.sparcleads.atracker

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.StaffMember
import com.sparcleads.atracker.core.model.StaffSecurity
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtTopBar
import java.time.Instant
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Members → Staff security (D270) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class StaffSecurityShots {
    @get:Rule val rule = createComposeRule()

    private val now = Instant.parse("2026-12-20T10:00:00Z")
    private val staff = StaffSecurity(
        members = listOf(
            StaffMember("u1", "রাফিদ হাসান", "owner", "2026-12-01T00:00:00Z", 8, 2, 0, "2026-12-20T09:58:00Z", true),
            StaffMember("u2", "নুসরাত জাহান", "admin", "2026-12-01T00:00:00Z", 0, 1, 1, "2026-12-20T07:10:00Z", false),
            StaffMember("u3", "তানভীর আহমেদ", "counsellor", null, 0, 1, 0, "2026-12-18T05:00:00Z", true),
            StaffMember("u4", "সাদিয়া ইসলাম", "counsellor", "2027-01-05T00:00:00Z", 0, 0, 0, null, true)
        ),
        meeting = 3,
        total = 4
    )

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Test fun list() = shot("staff-security") {
        Column(Modifier.fillMaxSize().background(At.colors.background)) {
            AtTopBar("স্টাফের নিরাপত্তা", onBack = {})
            StaffSecurityList(staff, now, null, null, onMember = {})
        }
    }

    @Test fun listDark() = shot("staff-security-dark", dark = true) {
        Column(Modifier.fillMaxSize().background(At.colors.background)) {
            AtTopBar("স্টাফের নিরাপত্তা", onBack = {})
            StaffSecurityList(staff, now, null, "২টি ডিভাইস থেকে সাইন-আউট করা হয়েছে", onMember = {})
        }
    }

    @Test fun member() = shot("staff-security-member") {
        StaffMemberSheet(staff.members[1], canSignOut = true, canReset = true, busy = false, onSignOut = {
        }, onReset = {}, onDismiss = {}, now = now)
    }
}
