package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.PermissionItem
import com.sparcleads.atracker.core.model.RoleDraft
import com.sparcleads.atracker.core.model.RoleOutcome
import com.sparcleads.atracker.core.model.RoleRow
import com.sparcleads.atracker.core.model.RolesOverview
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Roles (D249) in Bangla, with made-up roles. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1800dp-xhdpi")
class RolesShots {
    @get:Rule val rule = createComposeRule()

    private val perms = listOf(
        PermissionItem("leads.view_own", "leads", "See own leads", "নিজের লিড দেখা"),
        PermissionItem("leads.edit_own", "leads", "Edit own leads", "নিজের লিড বদলানো"),
        PermissionItem("leads.view_all", "leads", "See all leads", "সব লিড দেখা"),
        PermissionItem("leads.export", "leads", "Export to Excel", "এক্সেলে এক্সপোর্ট"),
        PermissionItem("reports.view_team", "reports", "Team reports", "টিমের রিপোর্ট"),
        PermissionItem("payments.manage", "fees", "Take payments", "পেমেন্ট নেওয়া"),
        PermissionItem("config.roles", "config", "Roles", "রোল")
    )
    private val frontDesk = RoleRow(
        "front_desk", "Front desk", "ফ্রন্ট ডেস্ক", "Walk-in guardians and phone calls", 15, "caller", false,
        listOf("leads.view_own", "leads.edit_own", "leads.export"), people = 0, invites = 2, canEdit = true
    )
    private val overview = RolesOverview(
        canEdit = true,
        isOwner = false,
        myRank = 90,
        roles = listOf(
            RoleRow("owner", "Owner", "মালিক", null, 100, "admin", true, listOf("*"), 1),
            RoleRow("admin", "Admin", "অ্যাডমিন", null, 90, "admin", true, listOf("settings.manage", "config.roles"), 2),
            RoleRow("team_leader", "Team Leader", "টিম লিডার", null, 60, "team_lead", true, listOf("leads.view_team"), 3, canEdit = true),
            RoleRow(
                "counsellor", "Counsellor", "কাউন্সেলর", null, 40, "caller", true,
                listOf(
                    "leads.view_own",
                    "leads.edit_own"
                ),
                9, canEdit = true
            ),
            frontDesk
        ),
        permissions = perms
    )

    @Test
    fun list() {
        rule.setContent {
            AppTheme { RolesListBody(overview, null, "saved", {}, {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/roles-list.png")
    }

    @Test
    fun editor() {
        rule.setContent {
            AppTheme {
                RoleEditorBody(
                    draft = RoleDraft.of(frontDesk).toggle("payments.manage", true),
                    role = frontDesk,
                    overview = overview,
                    outcome = RoleOutcome(error = "more_rights", keys = listOf("payments.manage")),
                    problem = null,
                    busy = false,
                    onChange = {},
                    onSave = {},
                    onCopy = {},
                    onDelete = {},
                    onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/roles-editor.png")
    }
}
