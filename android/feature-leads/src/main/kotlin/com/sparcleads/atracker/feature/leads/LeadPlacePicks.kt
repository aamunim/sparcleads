package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill

// Add / Edit lead (D289): branch → department chips above the class chips. The words are the built-in
// ones (শাখা, বিভাগ), so the institution's renamed words replace them (D246).

/** The form after picking (or clearing) a branch: a department or class of another branch is dropped. */
fun LeadForm.withBranch(s: Structure, branchId: String?): LeadForm {
    val dept = departmentId?.takeIf { d -> s.departments.firstOrNull { it.id == d }?.branchId.let { it == null || it == branchId } }
    return copy(
        branchId = branchId,
        departmentId = if (branchId == null) departmentId else dept,
        courseIds = courseIds.filter { s.allows(it, branchId, null) }.toSet()
    )
}

/** The form after picking (or clearing) a department: its branch is taken, other departments' classes dropped. */
fun LeadForm.withDepartment(s: Structure, departmentId: String?): LeadForm {
    val branch = departmentId?.let { d -> s.departments.firstOrNull { it.id == d }?.branchId } ?: branchId
    return copy(
        branchId = branch,
        departmentId = departmentId,
        courseIds = courseIds.filter { s.allows(it, branch, departmentId) }.toSet()
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun LeadPlacePicks(
    s: Structure,
    form: LeadForm,
    rules: FormRules = FormRules(),
    missing: Set<String> = emptySet(),
    onChange: (LeadForm) -> Unit
) {
    // Settings → Forms may require or hide each one (D293)
    fun star(k: String) = if (rules.required(k)) " *" else ""
    if (s.asksBranch && !rules.hidden("branch")) {
        CapText(stringResource(S.string.lead_branch) + star("branch"))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            s.branches.filter { it.active && s.worksIn(it.id) || it.id == form.branchId }.forEach { b ->
                val on = form.branchId == b.id
                FilterPill(b.name, on, { onChange(form.withBranch(s, if (on) null else b.id)) }, icon = if (on) AtIcons.Check else null)
            }
        }
        MissingLine("branch" in missing)
    }
    if (s.asksDepartment && !rules.hidden("department")) {
        val shown = s.departments.filter { d ->
            (d.active && s.worksIn(d.branchId) || d.id == form.departmentId) &&
                (form.branchId == null || d.branchId == null || d.branchId == form.branchId)
        }
        if (shown.isNotEmpty()) {
            CapText(stringResource(S.string.lead_department) + star("department"))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                shown.forEach { d ->
                    val on = form.departmentId == d.id
                    // without a branch picked, the branch tells two "Bangla version"s apart
                    val label = if (form.branchId == null && s.asksBranch) {
                        listOfNotNull(d.name, s.branch(d.branchId)?.name).joinToString(" · ")
                    } else {
                        d.name
                    }
                    FilterPill(label, on, {
                        onChange(form.withDepartment(s, if (on) null else d.id))
                    }, icon = if (on) AtIcons.Check else null)
                }
            }
            MissingLine("department" in missing)
        }
    }
}
