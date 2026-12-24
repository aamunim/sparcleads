package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

// Settings → Structure (D288): branch → department → class → section, read from `structure_get()` (D287).

/** `app_settings.structure`: the department level on or off, the batch level shown or hidden, staff in one or many branches. */
@Serializable
data class StructureSettings(
    @SerialName("use_departments") val useDepartments: Boolean = false,
    @SerialName("show_batches") val showBatches: Boolean = true,
    @SerialName("staff_many_branches") val staffManyBranches: Boolean = true
) {
    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "use_departments" to JsonPrimitive(useDepartments),
            "show_batches" to JsonPrimitive(showBatches),
            "staff_many_branches" to JsonPrimitive(staffManyBranches)
        )
    )

    companion object {
        fun from(o: JsonObject): StructureSettings {
            fun flag(k: String, d: Boolean) = (o[k] as? JsonPrimitive)?.booleanOrNull ?: d
            return StructureSettings(flag("use_departments", false), flag("show_batches", true), flag("staff_many_branches", true))
        }
    }
}

@Serializable
data class StructBranch(val id: String, val name: String, val code: String? = null, val active: Boolean = true)

@Serializable
data class Department(
    val id: String,
    @SerialName("branch_id") val branchId: String? = null,
    @SerialName("level_id") val levelId: String? = null,
    val name: String,
    val code: String? = null,
    val active: Boolean = true,
    val sort: Int = 0
)

/** A class (a `courses` row) with its seats over its active batches and the students admitted to it. */
@Serializable
data class StructClass(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("branch_id") val branchId: String? = null,
    @SerialName("department_id") val departmentId: String? = null,
    @SerialName("level_id") val levelId: String? = null,
    val active: Boolean = true,
    val sort: Int = 0,
    val batches: Int = 0,
    val seats: Int? = null,
    val taken: Int = 0
) {
    fun label(bangla: Boolean): String = if (bangla) nameBn?.takeIf { it.isNotBlank() } ?: name else name
}

@Serializable
data class StructSection(
    val id: String,
    @SerialName("class_id") val classId: String,
    @SerialName("batch_id") val batchId: String,
    @SerialName("batch_name") val batchName: String? = null,
    val name: String,
    val active: Boolean = true,
    /** Its own seat limit (D295); null means only the batch's limit counts. */
    val seats: Int? = null,
    val taken: Int = 0
) {
    val full: Boolean get() = seats != null && taken >= seats
}

/** All of `structure_get()`. A null branch id means "every branch" (not tied to one). */
@Serializable
data class Structure(
    val settings: StructureSettings = StructureSettings(),
    val branches: List<StructBranch> = emptyList(),
    val departments: List<Department> = emptyList(),
    val classes: List<StructClass> = emptyList(),
    val sections: List<StructSection> = emptyList(),
    /** The branches the signed-in member works in; null when there is no limit (D389). */
    val mine: List<String>? = null
) {
    /** Whether something of this branch is offered to the member; what has no branch is for everybody. */
    fun worksIn(branchId: String?): Boolean = mine == null || branchId == null || branchId in mine

    /** Whether a form offers this class: it fits the picks and is not of a branch the member does not work in. */
    fun offers(courseId: String, branchId: String?, departmentId: String?): Boolean =
        worksIn(branchOf(courseId)) && allows(courseId, branchId, departmentId)

    fun departmentsIn(branchId: String?): List<Department> = departments.filter { it.branchId == branchId }

    /** Classes placed right in the branch: no department, or (with departments off) all of them. */
    fun classesIn(branchId: String?, departmentId: String?): List<StructClass> = classes.filter {
        it.branchId == branchId && (!settings.useDepartments || it.departmentId == departmentId)
    }

    fun sectionsOf(classId: String): List<StructSection> = sections.filter { it.classId == classId }

    fun branch(id: String?): StructBranch? = branches.firstOrNull { it.id == id }

    /** Counts for one branch (or every branch when [branchId] is null and [all] is true). */
    fun counts(branchId: String?, all: Boolean = false): StructCounts {
        val cls = if (all) classes else classes.filter { it.branchId == branchId }
        val ids = cls.map { it.id }.toSet()
        return StructCounts(
            branches = branches.count { it.active },
            departments = if (all) departments.size else departments.count { it.branchId == branchId },
            classes = cls.size,
            sections = sections.count { it.classId in ids }
        )
    }

    /** Classes with this name already under the same place, ignoring case: the server refuses a second one. */
    fun nameTaken(name: String, branchId: String?, departmentId: String?, exceptId: String? = null): Boolean {
        val n = name.trim().lowercase()
        return n.isNotEmpty() && classes.any {
            it.id != exceptId && it.branchId == branchId && it.departmentId == departmentId && it.name.trim().lowercase() == n
        }
    }

    /** Whether a class may be picked under this branch and department (add lead, D289). A class for every branch
     *  fits any branch; a class this structure does not know (no access) is always shown. */
    fun allows(courseId: String, branchId: String?, departmentId: String?): Boolean {
        val c = classes.firstOrNull { it.id == courseId } ?: return true
        if (branchId != null && c.branchId != null && c.branchId != branchId) return false
        return departmentId == null || c.departmentId == departmentId
    }

    /** Free seats of a class over its active batches, or null when it has no seat numbers. */
    fun free(courseId: String): Int? = classes.firstOrNull { it.id == courseId }
        ?.let { c -> c.seats?.takeIf { it > 0 }?.let { (it - c.taken).coerceAtLeast(0) } }

    /** The branch a class sits in, to fill the lead's branch when only a class was picked. */
    fun branchOf(courseId: String): String? = classes.firstOrNull { it.id == courseId }?.branchId

    /** Whether there is anything to limit a member to (Members → Area). */
    val hasPlaces: Boolean get() = branches.any { it.active } || (settings.useDepartments && departments.any { it.active })

    /** Whether the add lead form should ask for a branch / department at all. */
    val asksBranch: Boolean get() = branches.count { it.active } > 1
    val asksDepartment: Boolean get() = settings.useDepartments && departments.any { it.active }

    companion object {
        /** "Class 6, Class 7\nClass 8" → distinct names, in order. */
        fun splitNames(text: String): List<String> = text.split(',', '\n', '،')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinctBy { it.lowercase() }
            .take(40)

        /** A department code: upper-case letters, digits and dashes, at most 12; blank = none, null = invalid. */
        fun code(raw: String): String? {
            val c = raw.trim().uppercase()
            return when {
                c.isEmpty() -> ""
                Regex("^[A-Z0-9-]{1,12}$").matches(c) -> c
                else -> null
            }
        }
    }
}

data class StructCounts(val branches: Int, val departments: Int, val classes: Int, val sections: Int)

/** `structure_copy()`: what was (or would be) added to the other branch. */
@Serializable
data class StructCopyResult(
    val preview: Boolean = true,
    val departments: Int = 0,
    val classes: Int = 0,
    val batches: Int = 0,
    val sections: Int = 0,
    val fees: Int = 0
) {
    val nothing: Boolean get() = departments == 0 && classes == 0 && batches == 0 && sections == 0 && fees == 0
}

/** The names of the four levels in both languages: `term.branch`, `term.department`, `term.course`, `term.section`. */
data class LevelName(val key: String, val en: String, val bn: String)

/** Quick picks on the Level names screen. */
data class StructPreset(val key: String, val useDepartments: Boolean, val showBatches: Boolean, val names: List<LevelName>)

object StructurePresets {
    val LEVEL_KEYS = listOf("term.branch", "term.department", "term.course", "term.section")

    private fun names(vararg p: Pair<String, String>) = LEVEL_KEYS.zip(p.toList()).map { (k, v) -> LevelName(k, v.first, v.second) }

    val all = listOf(
        StructPreset("school", true, false, names("Branch" to "ব্রাঞ্চ", "Version" to "ভার্সন", "Class" to "ক্লাস", "Section" to "সেকশন")),
        StructPreset("college", true, false, names("Campus" to "ক্যাম্পাস", "Group" to "বিভাগ", "Class" to "শ্রেণি", "Section" to "সেকশন")),
        StructPreset(
            "university",
            true,
            true,
            names("Campus" to "ক্যাম্পাস", "Department" to "ডিপার্টমেন্ট", "Program" to "প্রোগ্রাম", "Section" to "সেকশন")
        ),
        StructPreset(
            "coaching",
            false,
            true,
            names(
                "Branch" to "ব্রাঞ্চ",
                "Department" to "বিভাগ",
                "Course" to "কোর্স",
                "Section" to "সেকশন"
            )
        )
    )

    fun of(key: String): StructPreset? = all.firstOrNull { it.key == key }

    /** The quick pick that suits an institution type (`InstitutionTypes.all`). */
    fun keyForType(type: String): String = when (type) {
        "kg", "primary", "high_school" -> "school"
        "college", "polytechnic" -> "college"
        "university" -> "university"
        else -> "coaching"
    }

    /**
     * The structure a new institution starts with (D291): the first type's names and departments; batches
     * show when any chosen type uses them (a school with a coaching wing keeps batches). Null with no type.
     */
    fun forTypes(types: List<String>): StructPreset? {
        val picks = types.mapNotNull { of(keyForType(it)) }
        val first = picks.firstOrNull() ?: return null
        return first.copy(showBatches = picks.any { it.showBatches })
    }

    /** The level names from the institution's words, with the built-in word where it has none. */
    fun fromTerms(terms: Map<String, TermValue>): List<LevelName> = LEVEL_KEYS.map { k ->
        val t = terms[k]
        val base = all.last().names.first { it.key == k }
        LevelName(k, t?.en ?: base.en, t?.bn ?: base.bn)
    }
}

/** The branches and departments a member is limited to (Members → Area, D289). Both empty = the whole institution. */
data class MemberArea(val branchIds: List<String> = emptyList(), val departmentIds: List<String> = emptyList()) {
    val whole: Boolean get() = branchIds.isEmpty() && departmentIds.isEmpty()

    /** Picks or drops a branch; with [many] off a pick replaces the branch. Departments of dropped branches go too. */
    fun toggleBranch(s: Structure, id: String, many: Boolean): MemberArea {
        val branches = when {
            id in branchIds -> branchIds - id
            many -> branchIds + id
            else -> listOf(id)
        }
        val depts = departmentIds.filter { d ->
            val b = s.departments.firstOrNull { it.id == d }?.branchId
            b == null || branches.isEmpty() || b in branches
        }
        return MemberArea(branches, depts)
    }

    fun toggleDepartment(id: String): MemberArea = copy(departmentIds = if (id in departmentIds) departmentIds - id else departmentIds + id)

    /** Whether the picks are allowed: one branch at most when staff stay in one branch. */
    fun ok(s: Structure): Boolean = s.settings.staffManyBranches || branchIds.size <= 1
}
