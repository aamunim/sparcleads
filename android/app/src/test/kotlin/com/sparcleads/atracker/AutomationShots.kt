package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.AutoRule
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.RuleAction
import com.sparcleads.atracker.core.model.RuleCondition
import com.sparcleads.atracker.core.model.RuleDraft
import com.sparcleads.atracker.core.model.RuleOption
import com.sparcleads.atracker.core.model.RuleOptions
import com.sparcleads.atracker.core.model.RuleRun
import com.sparcleads.atracker.core.model.RuleRuns
import com.sparcleads.atracker.core.model.RuleStarter
import com.sparcleads.atracker.core.model.RuleStepResult
import com.sparcleads.atracker.core.model.RuleTemplateOption
import com.sparcleads.atracker.core.model.RuleTestResult
import com.sparcleads.atracker.core.model.RuleTrigger
import com.sparcleads.atracker.core.model.RulesList
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.AutomationListBody
import com.sparcleads.atracker.feature.leads.RuleEditorBody
import com.sparcleads.atracker.feature.leads.RuleRunsBody
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Rules → Automation (D232) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1700dp-xhdpi")
class AutomationShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val options = RuleOptions(
        stages = listOf(RuleOption("s1", "নতুন", "open"), RuleOption("s2", "আগ্রহী", "open"), RuleOption("s3", "আর না", "open")),
        sources = listOf(RuleOption("f", "Facebook")),
        tags = listOf(RuleOption("t1", "দেরি")),
        members = listOf(RuleOption("u1", "রাকিব হাসান")),
        templates = listOf(RuleTemplateOption("m1", "স্বাগত", listOf("sms")), RuleTemplateOption("m2", "ভিজিট রিমাইন্ডার", listOf("sms")))
    )

    private val noShow = RuleDraft(
        id = "r2",
        name = "না-আসা ভিজিটের পরে কল",
        trigger = RuleTrigger("visit", status = "missed"),
        conditions = listOf(RuleCondition("rating", values = listOf("hot", "warm")), RuleCondition("day", working = true)),
        actions = listOf(
            RuleAction("next_call", unit = "days", n = 1, at = "10:00"),
            RuleAction("sms", templateId = "m2"),
            RuleAction("notify", to = "owner")
        ),
        onceDays = 7,
        maxMessages = 200,
        version = 3,
        status = "active"
    )

    private fun saved(d: RuleDraft, status: String, runs: Int, last: String?, error: String? = null) = AutoRule(
        id = d.id ?: "x",
        name = d.name,
        status = status,
        trigger = d.trigger.toJson(),
        conditions = d.conditions.map { it.toJson() },
        actions = d.actions.map { it.toJson() },
        version = d.version ?: 1,
        runsToday = runs,
        lastRunAt = last,
        lastError = error,
        failStreak = if (error != null) 5 else 0
    )

    private val escalate = RuleDraft(
        id = "r3",
        name = "৪ ঘণ্টায় কল না হলে টিম লিড",
        trigger = RuleTrigger("not_called", hours = 4),
        actions = listOf(RuleAction("escalate"))
    )

    @Test fun list() = shot("ar-list") {
        val welcome = RuleDraft(
            id = "r1",
            name = "নতুন লিডে স্বাগত SMS",
            trigger = RuleTrigger("lead_added", sourceId = "f"),
            actions = listOf(RuleAction("sms", templateId = "m1"), RuleAction("next_call", unit = "minutes", n = 10))
        )
        val bank = RuleDraft(
            id = "r4",
            name = "৩ বার না ধরলে \"আর না\" ধাপে",
            trigger = RuleTrigger("call_saved", outcome = "no_answer"),
            conditions = listOf(RuleCondition("tag", id = "t1")),
            actions = listOf(RuleAction("stage", stageId = "s3"))
        )
        AutomationListBody(
            data = RulesList(
                rules = listOf(
                    saved(escalate, "auto_paused", 0, "2026-12-12T05:02:00Z", "দায়িত্বে যে আছে তার টিম লিড নেই"),
                    saved(welcome, "active", 21, "2026-12-12T04:42:00Z"),
                    saved(noShow, "active", 4, "2026-12-12T03:15:00Z"),
                    saved(bank, "draft", 0, null)
                ),
                starters = listOf(
                    RuleStarter("revive_not_now", "Reopen Not Now leads after 30 days", "৩০ দিন পরে \"এখন না\" লিড আবার খোলো"),
                    RuleStarter("papers_reminder", "Papers reminder after admission", "ভর্তির পরে কাগজের রিমাইন্ডার")
                ),
                active = 2,
                autoPaused = 1,
                runsToday = 25
            ),
            options = options,
            loadError = null,
            error = null,
            busy = false,
            onToggle = { _, _ -> },
            onOpen = {},
            onRuns = {},
            onStarter = {},
            onNew = {},
            onRetry = {},
            onBack = {}
        )
    }

    @Test fun editor() = shot("ar-editor") {
        RuleEditorBody(
            draft = noShow,
            options = options,
            error = null,
            busy = false,
            query = "",
            found = emptyList(),
            testLead = LeadRow(
                id = "l1",
                name = "রাফিয়া ইসলাম",
                phone = "01300000123",
                stageId = "s2",
                createdAt = "2026-12-01T04:00:00Z"
            ),
            test = RuleTestResult(
                lead = "রাফিয়া ইসলাম",
                steps = listOf(
                    RuleStepResult("next_call", "would", text = "2026-12-13 10:00"),
                    RuleStepResult("sms", "would", text = "ভিজিট রিমাইন্ডার"),
                    RuleStepResult("notify", "would", text = "রাকিব হাসান")
                )
            ),
            onChange = {},
            onQuery = {},
            onTest = {},
            onSaveDraft = {},
            onActivate = {},
            onDelete = {},
            onRuns = {},
            onBack = {}
        )
    }

    @Test fun runs() = shot("ar-runs") {
        fun run(id: Long, lead: String, at: String, status: String, steps: List<RuleStepResult>, reason: String? = null) =
            RuleRun(id, "l$id", lead, status, reason, steps, 1, at)
        RuleRunsBody(
            data = RuleRuns(
                rule = saved(escalate, "auto_paused", 0, "2026-12-12T05:02:00Z", "দায়িত্বে যে আছে তার টিম লিড নেই"),
                runs = listOf(
                    run(6, "সাকিব হাসান", "2026-12-12T05:02:00Z", "error", listOf(RuleStepResult("escalate", "error", "no_team_lead"))),
                    run(5, "নুসরাত জাহান", "2026-12-12T04:40:00Z", "error", listOf(RuleStepResult("escalate", "error", "no_team_lead"))),
                    run(
                        4,
                        "মেহেদী রহমান",
                        "2026-12-12T03:55:00Z",
                        "done",
                        listOf(RuleStepResult("escalate", "done", text = "রাকিব হাসান"))
                    ),
                    run(3, "তানিয়া আক্তার", "2026-12-11T11:20:00Z", "skipped", emptyList(), "once"),
                    run(
                        2,
                        "সুমাইয়া খান",
                        "2026-12-11T06:44:00Z",
                        "done",
                        listOf(RuleStepResult("tag_add", "done", text = "দেরি"), RuleStepResult("sms", "skipped", "opted_out"))
                    )
                )
            ),
            filter = null,
            zone = ZoneId.of("Asia/Dhaka"),
            loadError = null,
            busy = false,
            onFilter = {},
            onOpen = {},
            onTurnOn = {},
            onRetry = {},
            onBack = {}
        )
    }

    @Test fun editorWaitBranch() = shot("ar-editor-wait-branch") {
        RuleEditorBody(
            draft = RuleDraft(
                id = "r5",
                name = "কল না ধরলে ২ দিন পরে দেখো",
                trigger = RuleTrigger("call_saved", outcome = "no_answer"),
                conditions = listOf(RuleCondition("rating", values = listOf("hot")), RuleCondition("source", ids = listOf("f"))),
                match = "any",
                actions = listOf(
                    RuleAction("tag_add", tagId = "t1"),
                    RuleAction("wait", unit = "days", n = 2),
                    RuleAction(
                        "branch",
                        conditions = listOf(RuleCondition("stage", ids = listOf("s1", "s2"))),
                        then = listOf(RuleAction("next_call", unit = "hours", n = 2), RuleAction("notify", to = "owner")),
                        otherwise = listOf(RuleAction("tag_remove", tagId = "t1"))
                    )
                ),
                version = 2,
                status = "active"
            ),
            options = options,
            error = null,
            busy = false,
            query = "",
            found = emptyList(),
            testLead = LeadRow(
                id = "l1",
                name = "রাফিয়া ইসলাম",
                phone = "01300000123",
                stageId = "s2",
                createdAt = "2026-12-01T04:00:00Z"
            ),
            test = RuleTestResult(
                lead = "রাফিয়া ইসলাম",
                steps = listOf(
                    RuleStepResult("tag_add", "would", text = "দেরি"),
                    RuleStepResult("wait", "would", text = "2026-12-22 10:00"),
                    RuleStepResult("branch", "would", "yes"),
                    RuleStepResult("next_call", "would", text = "2026-12-22 12:00"),
                    RuleStepResult("notify", "would", text = "রাকিব হাসান")
                )
            ),
            onChange = {},
            onQuery = {},
            onTest = {},
            onSaveDraft = {},
            onActivate = {},
            onDelete = {},
            onRuns = {},
            onBack = {}
        )
    }
}
