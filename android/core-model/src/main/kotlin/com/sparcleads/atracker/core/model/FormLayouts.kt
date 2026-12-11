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

/**
 * A form's published layout as the app uses it (D230): one section of fields, each shown, required or
 * hidden. Fields the layout does not name keep their defaults: the course is required (§2.10.2), the
 * rest shown, custom fields after the named ones in their own order.
 */
data class FormRules(val modes: Map<String, FieldMode> = emptyMap(), val order: List<String> = emptyList()) {
    fun mode(key: String): FieldMode = modes[key] ?: if (key == "course") FieldMode.REQUIRED else FieldMode.SHOW
    fun hidden(key: String) = mode(key) == FieldMode.HIDDEN
    fun required(key: String) = mode(key) == FieldMode.REQUIRED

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

    /** Built-in fields the form requires that [form] leaves empty, for the "fill these" line. */
    fun missing(form: LeadForm): List<String> = LEAD_BUILTINS.filter { k ->
        k != "course" && required(k) && when (k) {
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

    /** The layout to publish: these rules over the fields [keys], in that order. Keeps [base]'s other keys. */
    fun toLayout(keys: List<String>, base: JsonObject? = null): JsonObject {
        val fields = keys.map { k ->
            val m = mode(k)
            JsonObject(
                buildMap {
                    put("key", JsonPrimitive(k))
                    if (m == FieldMode.HIDDEN) put("hidden", JsonPrimitive(true))
                    put("required", JsonPrimitive(m == FieldMode.REQUIRED))
                }
            )
        }
        val section = JsonObject(mapOf("title_en" to JsonPrimitive(""), "title_bn" to JsonPrimitive(""), "fields" to JsonArray(fields)))
        return JsonObject((base ?: JsonObject(emptyMap())) + ("sections" to JsonArray(listOf(section))))
    }

    companion object {
        /** Built-in fields of Add / Edit lead, in the form's order; name and phone cannot change. */
        val LEAD_BUILTINS = listOf(
            "name", "phone", "course", "source", "rating", "referred_by", "alt_phone", "email", "area", "workplace", "guardian", "notes"
        )

        /** Built-in fields of the public apply form, in the page's order. */
        val PUBLIC_BUILTINS = listOf("name", "phone", "course", "education", "call_time", "area", "note")

        fun from(layout: JsonObject?): FormRules {
            val fields = (layout?.get("sections") as? JsonArray).orEmpty()
                .flatMap { s -> ((s as? JsonObject)?.get("fields") as? JsonArray).orEmpty() }
                .mapNotNull { it as? JsonObject }
            val modes = LinkedHashMap<String, FieldMode>()
            fields.forEach { f ->
                val key = f["key"]?.jsonPrimitive?.contentOrNull ?: return@forEach
                modes[key] = when {
                    f["hidden"]?.jsonPrimitive?.booleanOrNull == true -> FieldMode.HIDDEN
                    f["required"]?.jsonPrimitive?.booleanOrNull == true -> FieldMode.REQUIRED
                    else -> FieldMode.SHOW
                }
            }
            return FormRules(modes, modes.keys.toList())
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
    @SerialName("sms_ready") val smsReady: Boolean = false,
    @SerialName("captcha_ready") val captchaReady: Boolean = false,
    val slug: String? = null
) {
    val isPublic: Boolean get() = formKey == "public_apply" || formKey == "public_refer"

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
