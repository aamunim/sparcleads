package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.Department
import com.sparcleads.atracker.core.model.StructBranch
import com.sparcleads.atracker.core.model.StructClass
import com.sparcleads.atracker.core.model.StructCopyResult
import com.sparcleads.atracker.core.model.StructSection
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.core.model.StructurePresets
import com.sparcleads.atracker.core.model.StructureSettings
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.CopySheet
import com.sparcleads.atracker.feature.leads.DepartmentSheet
import com.sparcleads.atracker.feature.leads.SectionSheet
import com.sparcleads.atracker.feature.leads.StructureBody
import com.sparcleads.atracker.feature.leads.StructureNamesBody
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Structure (D288) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1400dp-xhdpi")
class StructureShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val school = StructurePresets.of("school")!!.names
    private val branches = listOf(StructBranch("b1", "মিরপুর", "MIR"), StructBranch("b2", "উত্তরা", "UTT"))
    private fun cls(id: String, name: String, dept: String?, seats: Int?, taken: Int, branch: String? = "b1") =
        StructClass(id, name, branchId = branch, departmentId = dept, batches = 1, seats = seats, taken = taken)
    private fun sec(id: String, c: String, name: String, taken: Int, active: Boolean = true, seats: Int? = null) =
        StructSection(id, c, "x$c", "Main", name, active, seats = seats, taken = taken)

    private val data = Structure(
        settings = StructureSettings(useDepartments = true, showBatches = false),
        branches = branches,
        departments = listOf(
            Department("d1", "b1", name = "বাংলা ভার্সন", code = "BV"),
            Department("d2", "b1", name = "ইংরেজি ভার্সন", code = "EV", sort = 1),
            Department("d3", "b2", name = "বাংলা ভার্সন")
        ),
        classes = listOf(
            cls("c1", "ক্লাস ৬", "d1", 120, 90),
            cls("c2", "ক্লাস ৭", "d1", 80, 61),
            cls("c3", "ক্লাস ৬", "d2", 60, 22),
            cls("c4", "প্লে", null, null, 4),
            cls("c5", "স্পোকেন ইংলিশ", null, 40, 12, branch = null)
        ),
        sections = listOf(
            sec("s1", "c1", "A", 40, seats = 40),
            sec("s2", "c1", "B", 40, seats = 45),
            sec("s3", "c1", "C", 10),
            sec("s4", "c2", "A", 31),
            sec("s5", "c2", "B", 30),
            sec("s6", "c3", "A", 22),
            sec("s7", "c4", "A", 4, active = false)
        )
    )

    @Test fun tree() = shot("structure-tree") {
        StructureBody(
            data = data, levels = school, picked = "b1", loadError = null,
            onPick = {}, onAddDept = {}, onEditDept = {}, onAddClass = {}, onEditClass = {}, onAddSection = {},
            onEditSection = { _, _ -> }, onCopy = {}, onNames = {}, onRetry = {}, onBack = {}
        )
    }

    @Test fun treeDark() = shot("structure-tree-dark", dark = true) {
        StructureBody(
            data = data.copy(settings = StructureSettings(useDepartments = false, showBatches = true)), levels = school,
            picked = "b1", loadError = null, done = "উত্তরা",
            onPick = {}, onAddDept = {}, onEditDept = {}, onAddClass = {}, onEditClass = {}, onAddSection = {},
            onEditSection = { _, _ -> }, onCopy = {}, onNames = {}, onRetry = {}, onBack = {}
        )
    }

    // D295: a section's own seat limit
    @Test fun sectionSheet() = shot("structure-section-seats") {
        SectionSheet(
            cls = data.classes[0],
            section = data.sections[1],
            levels = school,
            busy = false,
            error = null,
            onSave = { _, _, _ -> },
            onDismiss = {}
        )
    }

    @Test fun deptSheet() = shot("structure-dept-sheet") {
        DepartmentSheet(dept = null, levels = school, busy = false, error = null, onSave = { _, _, _, _ -> }, onDismiss = {})
    }

    @Test fun copySheet() = shot("structure-copy") {
        CopySheet(
            from = branches[0], targets = listOf(branches[1]), to = "b2", seats = false, fees = true,
            preview = StructCopyResult(departments = 1, classes = 3, batches = 3, sections = 5, fees = 4),
            levels = school, busy = false, error = null, onTo = {}, onSeats = {}, onFees = {}, onApply = {}, onDismiss = {}
        )
    }

    @Test fun names() = shot("structure-names") {
        StructureNamesBody(
            cfg = StructureSettings(useDepartments = true, showBatches = false), names = school, changed = true,
            loadError = null, error = null, saved = false, busy = false,
            onChange = { _, _ -> }, onSave = {}, onRetry = {}, onBack = {}
        )
    }
}
