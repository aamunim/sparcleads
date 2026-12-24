package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive

/** How a form treats one field (D230). */
enum class FieldMode { SHOW, REQUIRED, HIDDEN }

/** What is picked in a form's built-in fields that a condition can use, by field key: `rating`, `course`, … */
typealias Picked = Map<String, Collection<String>>

/**
 * "Show only when [key] is one of [values]" (D255); [key] is one of [FormRules.DRIVERS] or an own choice / yes-no field.
 * [more] adds other fields (D388): all of them must hold, or with [any] one is enough.
 */
data class FieldCondition(
    val key: String,
    val values: List<String>,
    val more: List<FieldCondition> = emptyList(),
    val any: Boolean = false
) {
    /** This one and the others, each on its own. */
    val parts: List<FieldCondition> get() = listOf(FieldCondition(key, values)) + more

    /** Holds for these typed values ([raw] as the form keeps them; several choices joined with ","). */
    fun holds(raw: Map<String, String>, picked: Picked = emptyMap()): Boolean =
        if (any) parts.any { it.partHolds(raw, picked) } else parts.all { it.partHolds(raw, picked) }

    private fun partHolds(raw: Map<String, String>, picked: Picked): Boolean {
        picked[key]?.let { p -> return p.any { it in values } }
        return raw[key].orEmpty().split(',').map { it.trim() }.any { it.isNotEmpty() && it in values }
    }

    /** The condition left when [field] cannot be used any more, or null when nothing is. */
    fun without(field: String): FieldCondition? = of(parts.filter { it.key != field }, any)

    fun toJson(): JsonObject {
        val own = mapOf("key" to JsonPrimitive(key), "values" to JsonArray(values.map { JsonPrimitive(it) }))
        if (more.isEmpty()) return JsonObject(own)
        return JsonObject(own + mapOf("match" to JsonPrimitive(if (any) "any" else "all"), "more" to JsonArray(more.map { it.toJson() })))
    }

    companion object {
        /** As many as the server takes for one field. */
        const val MAX = 5

        fun of(parts: List<FieldCondition>, any: Boolean): FieldCondition? =
            parts.firstOrNull()?.let { FieldCondition(it.key, it.values, parts.drop(1), any && parts.size > 1) }

        fun from(o: JsonObject): FieldCondition? {
            fun part(c: JsonObject): FieldCondition? {
                val key = (c["key"] as? JsonPrimitive)?.contentOrNull ?: return null
                val values = (c["values"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
                return if (values.isEmpty()) null else FieldCondition(key, values)
            }
            val first = part(o) ?: return null
            val more = (o["more"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonObject)?.let(::part) }
            return of(listOf(first) + more, (o["match"] as? JsonPrimitive)?.contentOrNull == "any")
        }
    }
}

/** A titled group of own fields that starts at one field (D255); the first, untitled group holds the rest. */
data class FormSection(val titleBn: String = "", val titleEn: String = "", val collapsed: Boolean = false) {
    fun title(bangla: Boolean): String = (if (bangla) titleBn else titleEn).ifBlank { titleBn.ifBlank { titleEn } }
}

/**
 * A form's published layout as the app uses it (D230, D255): fields shown, required or hidden; own fields that
 * show only on a condition; titled sections of own fields, each starting at a field ([sections] by that key);
 * and whether answers a condition hides are cleared on save. Fields the layout does not name keep their
 * defaults: the course is required (§2.10.2), the rest shown, custom fields after the named ones in their own order.
 */
data class FormRules(
    val modes: Map<String, FieldMode> = emptyMap(),
    val order: List<String> = emptyList(),
    val conditions: Map<String, FieldCondition> = emptyMap(),
    val sections: Map<String, FormSection> = emptyMap(),
    val clearHidden: Boolean = false
) {
    fun mode(key: String): FieldMode = modes[key] ?: if (key == "course") FieldMode.REQUIRED else FieldMode.SHOW
    fun hidden(key: String) = mode(key) == FieldMode.HIDDEN
    fun required(key: String) = mode(key) == FieldMode.REQUIRED

    /** Whether [key]'s condition (if any) holds for these values. */
    fun shows(key: String, raw: Map<String, String>, picked: Picked = emptyMap()): Boolean = conditions[key]?.holds(raw, picked) ?: true

    /** Custom fields this form shows, in the layout's order; a field the layout requires reads as required. */
    fun apply(defs: List<FieldDef>): List<FieldDef> {
        val pos = order.withIndex().associate { it.value to it.index }
        return defs.filter { !it.archived && it.editable && !hidden(it.key) }
            .sortedWith(compareBy({ pos[it.key] ?: Int.MAX_VALUE }, { it.sort }))
            .map {
                if (required(it.key) &&
                    !it.required
                ) {
                    it.copy(config = JsonObject(it.config + ("required" to JsonPrimitive(true))))
                } else {
                    it
                }
            }
    }

    /** The fields of [apply] whose conditions hold for these values (D255). */
    fun visible(defs: List<FieldDef>, raw: Map<String, String>, picked: Picked = emptyMap()): List<FieldDef> =
        apply(defs).filter { shows(it.key, raw, picked) }

    /** [fields] split into their sections, in order; the first group has no section. Empty groups are left out. */
    fun grouped(fields: List<FieldDef>): List<Pair<FormSection?, List<FieldDef>>> {
        val sectionOf = HashMap<String, String>()
        var current: String? = null
        order.forEach { k ->
            if (k in sections) current = k
            current?.let { sectionOf[k] = it }
        }
        val groups = LinkedHashMap<String?, MutableList<FieldDef>>()
        groups[null] = mutableListOf()
        order.filter { it in sections }.forEach { groups[it] = mutableListOf() }
        fields.forEach { f -> groups.getValue(sectionOf[f.key]).add(f) }
        return groups.filterValues { it.isNotEmpty() }.map { (k, v) -> (k?.let { sections[it] }) to v }
    }

    /**
     * A record's own values to save (D259): the shown fields from [raw] over [base]; answers a condition now
     * hides stay as they were in [base], or go when the layout clears hidden answers.
     */
    fun recordValues(defs: List<FieldDef>, raw: Map<String, String>, base: JsonObject, picked: Picked = emptyMap()): JsonObject {
        val kept = if (clearHidden) JsonObject(base.filterKeys { shows(it, raw, picked) }) else base
        return CustomFields.merge(visible(defs, raw, picked), raw, kept)
    }

    /** Raw values with the answers of fields a condition hides removed, when the layout says so. */
    fun cleared(raw: Map<String, String>, picked: Picked = emptyMap()): Map<String, String> =
        if (!clearHidden) raw else raw.filterKeys { shows(it, raw, picked) }

    /**
     * Built-in fields the form requires that [form] leaves empty, for the "fill these" line. Branch and department
     * count only when [structure] asks for them (D293).
     */
    fun missing(form: LeadForm, structure: Structure? = null): List<String> = LEAD_BUILTINS.filter { k ->
        k != "course" && required(k) && when (k) {
            "branch" -> structure?.asksBranch == true && form.branchId == null
            "department" -> structure?.asksDepartment == true && form.departmentId == null
            "source" -> form.sourceId == null
            "rating" -> form.rating == null
            "referred_by" -> form.referredBy.isBlank()
            "alt_phone" -> form.altPhone.isBlank()
            "email" -> form.email.isBlank()
            "area" -> form.area.isBlank()
            "workplace" -> form.workplace.isBlank()
            "guardian" -> form.guardianName.isBlank() && form.guardianPhone.isBlank()
            "notes" -> form.notes.isBlank()
            else -> false
        }
    }

    /**
     * The layout to publish: these rules over the fields [keys], in that order, split where a section starts.
     * Keeps [base]'s other keys.
     */
    fun toLayout(keys: List<String>, base: JsonObject? = null): JsonObject {
        fun field(k: String): JsonObject {
            val m = mode(k)
            return JsonObject(
                buildMap {
                    put("key", JsonPrimitive(k))
                    if (m == FieldMode.HIDDEN) put("hidden", JsonPrimitive(true))
                    put("required", JsonPrimitive(m == FieldMode.REQUIRED))
                    val c = conditions[k]
                    if (c != null && m != FieldMode.HIDDEN) put("show_if", c.toJson())
                }
            )
        }
        val groups = mutableListOf<Pair<FormSection, MutableList<String>>>(FormSection() to mutableListOf())
        keys.forEach { k ->
            val sec = sections[k]
            if (sec != null && groups.last().second.isNotEmpty()) groups += sec to mutableListOf()
            groups.last().second += k
        }
        val list = groups.map { (sec, ks) ->
            JsonObject(
                buildMap {
                    put("title_en", JsonPrimitive(sec.titleEn.trim()))
                    put("title_bn", JsonPrimitive(sec.titleBn.trim()))
                    if (sec.collapsed) put("collapsed", JsonPrimitive(true))
                    put("fields", JsonArray(ks.map { field(it) }))
                }
            )
        }
        var out = (base ?: JsonObject(emptyMap())) + ("sections" to JsonArray(list))
        out = if (clearHidden) out + ("clear_hidden_on_save" to JsonPrimitive(true)) else out - "clear_hidden_on_save"
        return JsonObject(out)
    }

    companion object {
        /** Built-in fields of Add / Edit lead, in the form's order; name and phone cannot change. */
        val LEAD_BUILTINS = listOf(
            "name", "phone", "branch", "department", "course", "source", "rating", "referred_by",
            "alt_phone", "email", "area", "workplace", "guardian", "notes"
        )

        /** Built-in fields of the public apply form, in the page's order. */
        val PUBLIC_BUILTINS = listOf("name", "phone", "branch", "course", "education", "call_time", "area", "note")

        /**
         * Built-in fields a condition can use, by form (D255, D361, D384), the same as the server's. The department is not one:
         * it only narrows the classes and is not kept on the lead. Nor is a guardian's relation, which can be typed freely.
         */
        val DRIVERS = mapOf(
            "add_lead" to listOf("rating", "course", "source", "branch"),
            "edit_lead" to listOf("rating", "course", "source", "branch"),
            "admission" to listOf("course"),
            "payment" to listOf("method"),
            "public_apply" to listOf("course", "branch"),
            "public_refer" to listOf("course")
        )

        /** Own field kinds a condition can use (D255). */
        val CONDITION_TYPES = setOf("dropdown", "multi_select", "yes_no")

        fun from(layout: JsonObject?): FormRules {
            val modes = LinkedHashMap<String, FieldMode>()
            val conditions = HashMap<String, FieldCondition>()
            val sections = HashMap<String, FormSection>()
            (layout?.get("sections") as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }.forEachIndexed { i, s ->
                val fields = (s["fields"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
                fields.forEachIndexed { j, f ->
                    val key = f["key"]?.jsonPrimitive?.contentOrNull ?: return@forEachIndexed
                    modes[key] = when {
                        f["hidden"]?.jsonPrimitive?.booleanOrNull == true -> FieldMode.HIDDEN
                        f["required"]?.jsonPrimitive?.booleanOrNull == true -> FieldMode.REQUIRED
                        else -> FieldMode.SHOW
                    }
                    (f["show_if"] as? JsonObject)?.let(FieldCondition::from)?.let { conditions[key] = it }
                    if (i > 0 && j == 0) {
                        sections[key] = FormSection(
                            s["title_bn"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                            s["title_en"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                            s["collapsed"]?.jsonPrimitive?.booleanOrNull == true
                        )
                    }
                }
            }
            val clear = layout?.get("clear_hidden_on_save")?.jsonPrimitive?.booleanOrNull == true
            return FormRules(modes, modes.keys.toList(), conditions, sections, clear)
        }
    }
}

/** A public form's protection settings (§1.28.3), over the server's defaults. */
data class FormProtection(
    val smsCode: String = "off",
    val captcha: String = "off",
    val minFillSeconds: Int = 3,
    val perNumberHour: Int = 3,
    val perDeviceHour: Int = 10,
    val perForm10Min: Int = 60,
    val codesPerDay: Int = 200,
    val doubtfulFrom: Int = 30,
    val junkFrom: Int = 70,
    val doubtfulAction: String = "hold",
    val junkAction: String = "drop"
) {
    /** The values the server checks (D230); points stay as they are. */
    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "sms_code" to JsonPrimitive(smsCode),
            "captcha" to JsonPrimitive(captcha),
            "min_fill_seconds" to JsonPrimitive(minFillSeconds),
            "per_number_hour" to JsonPrimitive(perNumberHour),
            "per_device_hour" to JsonPrimitive(perDeviceHour),
            "per_form_10min" to JsonPrimitive(perForm10Min),
            "codes_per_day" to JsonPrimitive(codesPerDay),
            "doubtful_from" to JsonPrimitive(doubtfulFrom),
            "junk_from" to JsonPrimitive(junkFrom),
            "doubtful_action" to JsonPrimitive(doubtfulAction),
            "junk_action" to JsonPrimitive(junkAction)
        )
    )

    /** What is wrong before publishing, or null. */
    fun problem(): Problem? = when {
        junkFrom <= doubtfulFrom -> Problem.JUNK_BELOW_DOUBTFUL
        else -> null
    }

    enum class Problem { JUNK_BELOW_DOUBTFUL }

    companion object {
        /** Allowed ranges (§1.28.3), the same as the server's. */
        val RANGES = mapOf(
            "min_fill_seconds" to 0..30,
            "per_number_hour" to 1..10,
            "per_device_hour" to 1..50,
            "per_form_10min" to 10..1000,
            "codes_per_day" to 0..2000,
            "doubtful_from" to 1..99,
            "junk_from" to 1..100
        )

        fun from(o: JsonObject?): FormProtection {
            val d = FormProtection()
            if (o == null) return d
            fun i(k: String, def: Int) = o[k]?.jsonPrimitive?.intOrNull ?: def
            fun s(k: String, def: String) = o[k]?.jsonPrimitive?.contentOrNull ?: def
            return FormProtection(
                s("sms_code", d.smsCode), s("captcha", d.captcha), i("min_fill_seconds", d.minFillSeconds),
                i("per_number_hour", d.perNumberHour), i("per_device_hour", d.perDeviceHour), i("per_form_10min", d.perForm10Min),
                i("codes_per_day", d.codesPerDay), i("doubtful_from", d.doubtfulFrom), i("junk_from", d.junkFrom),
                s("doubtful_action", d.doubtfulAction), s("junk_action", d.junkAction)
            )
        }
    }
}

/** One row of Settings → Forms (D230). */
@Serializable
data class FormSummary(
    @SerialName("form_key") val formKey: String,
    val version: Int = 0,
    @SerialName("updated_at") val updatedAt: String? = null,
    val by: String? = null,
    val hidden: Int = 0,
    val required: Int = 0,
    val protection: JsonObject? = null
)

/** One form for its editor (D230). */

/** The forms of other records than leads (D257). */
val RECORD_FORMS = listOf("admission", "guardian", "payment")

@Serializable
data class FormSettings(
    @SerialName("form_key") val formKey: String,
    val version: Int = 0,
    @SerialName("updated_at") val updatedAt: String? = null,
    val by: String? = null,
    val layout: JsonObject? = null,
    val protection: JsonObject? = null,
    @SerialName("system_fields") val systemFields: List<String> = emptyList(),
    @SerialName("builtin_fields") val builtinFields: List<String> = emptyList(),
    /** Fields that can be shown or hidden but not required (D257). */
    @SerialName("show_only") val showOnly: List<String> = emptyList(),
    @SerialName("sms_ready") val smsReady: Boolean = false,
    @SerialName("captcha_ready") val captchaReady: Boolean = false,
    val slug: String? = null
) {
    val isPublic: Boolean get() = formKey == "public_apply" || formKey == "public_refer"

    /** Admission, Guardian and Payment take only their built-in fields for now (D257). */
    val isRecord: Boolean get() = formKey in RECORD_FORMS

    fun text(key: String): String = (layout?.get("texts") as? JsonObject)?.get(key)?.jsonPrimitive?.contentOrNull.orEmpty()
}

/** The junk test's answer (§1.28.3): score, reasons, verdict ok / doubtful / junk / blocked, and the action. */
@Serializable
data class FormTestResult(
    val score: Int = 0,
    val reasons: List<String> = emptyList(),
    val verdict: String = "ok",
    val action: String = "accept"
)

/** Texts of a public form for the layout's `texts` object; blank ones are left out. */
fun formTexts(values: Map<String, String>): JsonObject =
    JsonObject(values.filterValues { it.isNotBlank() }.mapValues { JsonPrimitive(it.value.trim()) as JsonElement })
