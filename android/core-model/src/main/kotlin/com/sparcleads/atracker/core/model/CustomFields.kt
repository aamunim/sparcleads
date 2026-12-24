package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** A choice of a dropdown or multi-select field. */
@Serializable
data class FieldOption(val key: String, @SerialName("label_en") val labelEn: String, @SerialName("label_bn") val labelBn: String) {
    fun label(bangla: Boolean) = if (bangla) labelBn else labelEn
}

/** A row of `fields_list()` (D229). */
@Serializable
data class FieldDef(
    val id: String,
    val key: String,
    val type: String,
    @SerialName("label_en") val labelEn: String,
    @SerialName("label_bn") val labelBn: String,
    @SerialName("help_en") val helpEn: String? = null,
    @SerialName("help_bn") val helpBn: String? = null,
    val config: JsonObject = JsonObject(emptyMap()),
    val searchable: Boolean = false,
    @SerialName("show_on_card") val showOnCard: Boolean = false,
    val sort: Int = 0,
    val archived: Boolean = false,
    /** Records holding a value; only for people who manage fields. */
    val used: Int? = null
) {
    fun label(bangla: Boolean) = if (bangla) labelBn else labelEn
    fun help(bangla: Boolean) = (if (bangla) helpBn else helpEn) ?: helpEn ?: helpBn

    val required: Boolean get() = config["required"]?.jsonPrimitive?.booleanOrNull == true

    val options: List<FieldOption> get() = (config["options"] as? JsonArray).orEmpty().mapNotNull { o ->
        val m = o as? JsonObject ?: return@mapNotNull null
        val k = m["key"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
        FieldOption(k, m["label_en"]?.jsonPrimitive?.contentOrNull ?: k, m["label_bn"]?.jsonPrimitive?.contentOrNull ?: k)
    }

    /** A calculated field's formula (D383). */
    val expression: String get() = (config["expression"] as? JsonPrimitive)?.contentOrNull.orEmpty()

    /** The kind its value shows as: what a calculated field gives, else its own kind. */
    val shownType: String get() = if (type != "formula") {
        type
    } else {
        when ((config["result_type"] as? JsonPrimitive)?.contentOrNull) {
            "money" -> "currency"
            "yes_no" -> "yes_no"
            "date" -> "date"
            "text" -> "text"
            else -> "decimal"
        }
    }

    /** People fill this kind of field in the app's forms; files come on the Files card, and formulas fill themselves. */
    val editable: Boolean get() = type in CustomFields.APP_TYPES
}

/** What the field editor sends to `save_field`. */
data class FieldDraft(
    val id: String? = null,
    val key: String = "",
    val type: String = "text",
    val labelEn: String = "",
    val labelBn: String = "",
    val helpEn: String = "",
    val helpBn: String = "",
    val options: List<FieldOption> = emptyList(),
    val required: Boolean = false,
    val showOnCard: Boolean = false,
    val searchable: Boolean = false,
    val sort: Int = 0,
    /** The formula of a calculated field, and whether its number is money. */
    val expression: String = "",
    val money: Boolean = false,
    /** The stored config, kept so keys the app does not edit survive a save. */
    val baseConfig: JsonObject = JsonObject(emptyMap())
) {
    /** [fields] are the record's own fields, which a formula may read. */
    fun config(fields: List<FieldDef> = emptyList()): JsonObject {
        val m = baseConfig.toMutableMap()
        m.remove("required")
        if (required && type in CustomFields.APP_TYPES) m["required"] = JsonPrimitive(true)
        if (type in CustomFields.CHOICE_TYPES) {
            m["options"] = JsonArray(
                options.map {
                    JsonObject(
                        mapOf(
                            "key" to JsonPrimitive(it.key),
                            "label_en" to JsonPrimitive(it.labelEn.trim()),
                            "label_bn" to JsonPrimitive(it.labelBn.trim())
                        )
                    )
                }
            )
        } else {
            m.remove("options")
        }
        if (type == "formula") {
            val gives = FormulaFields.result(expression, FormulaFields.types(fields, key)) ?: "number"
            m["expression"] = JsonPrimitive(expression.trim())
            m["result_type"] = JsonPrimitive(if (gives == "number" && money) "money" else gives)
            m["deps"] = JsonArray(FormulaFields.deps(expression).map { JsonPrimitive(it) })
        }
        return JsonObject(m)
    }

    fun flags(): JsonObject = JsonObject(
        buildMap {
            put("show_on_card", JsonPrimitive(showOnCard && type !in CustomFields.FILE_TYPES))
            put("searchable", JsonPrimitive(searchable && type in CustomFields.APP_TYPES))
            put("sort", JsonPrimitive(sort))
            if (helpEn.isNotBlank()) put("help_en", JsonPrimitive(helpEn.trim()))
            if (helpBn.isNotBlank()) put("help_bn", JsonPrimitive(helpBn.trim()))
        }
    )

    /** The first problem: "label", "options", "option_label", "duplicate_option" or "formula"; null when it can be saved. */
    fun problem(fields: List<FieldDef> = emptyList()): String? = when {
        labelEn.isBlank() || labelBn.isBlank() || labelEn.trim().length > 60 || labelBn.trim().length > 60 -> "label"
        type in CustomFields.CHOICE_TYPES && options.isEmpty() -> "options"
        type in CustomFields.CHOICE_TYPES && options.any { it.labelEn.isBlank() || it.labelBn.isBlank() } -> "option_label"
        options.map { it.key }.toSet().size != options.size -> "duplicate_option"
        type == "formula" && FormulaFields.problem(expression, fields, key.ifEmpty { null }) != null -> "formula"
        else -> null
    }

    companion object {
        fun from(f: FieldDef) = FieldDraft(
            id = f.id,
            key = f.key,
            type = f.type,
            labelEn = f.labelEn,
            labelBn = f.labelBn,
            helpEn = f.helpEn.orEmpty(),
            helpBn = f.helpBn.orEmpty(),
            options = f.options,
            required = f.required,
            showOnCard = f.showOnCard,
            searchable = f.searchable,
            sort = f.sort,
            expression = f.expression,
            money = f.shownType == "currency",
            baseConfig = f.config
        )
    }
}

/** Custom field values on a lead (D43, D229): typed text in the form, JSON on the server. */
object CustomFields {
    val APP_TYPES = listOf(
        "text", "long_text", "integer", "decimal", "currency", "date", "yes_no", "dropdown", "multi_select", "rating",
        "phone", "email", "url"
    )
    val FILE_TYPES = setOf("file", "photo")

    /** The kinds that can be made for a record; files and calculations are for leads and students. */
    fun kindsFor(entity: String): List<String> =
        if (entity == "lead" || entity == "student") APP_TYPES + listOf("file", "photo", "formula") else APP_TYPES
    val CHOICE_TYPES = setOf("dropdown", "multi_select")
    private val NUMBER_TYPES = setOf("integer", "decimal", "currency", "rating")
    private val EMAIL = Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")
    private val DATE = Regex("^\\d{4}-\\d{2}-\\d{2}$")
    private val URL = Regex("^(https?://)?[\\w.-]+\\.[a-z]{2,}(/\\S*)?$", RegexOption.IGNORE_CASE)

    /** A key from the English name: lower case, digits and _, starting with a letter, not one already taken. */
    fun keyFrom(labelEn: String, taken: Set<String>): String {
        var base = labelEn.lowercase().replace(Regex("[^a-z0-9]+"), "_").trim('_').take(36)
        if (base.isEmpty() || !base[0].isLetter()) base = "field_$base".trimEnd('_')
        if (base.length < 2) base = "field"
        var key = base
        var n = 2
        while (key in taken || key in RESERVED) key = "${base}_${n++}"
        return key
    }

    /** A choice key from its English label. */
    fun optionKey(label: String, taken: Set<String>): String {
        var base = label.lowercase().replace("+", "_pos").replace("−", "_neg").replace("-", "_neg")
            .replace(Regex("[^a-z0-9]+"), "_").trim('_').take(36)
        if (base.isEmpty()) base = "choice"
        var key = base
        var n = 2
        while (key in taken) key = "${base}_${n++}"
        return key
    }

    private val RESERVED = setOf(
        "id", "institution_id", "created_at", "updated_at", "created_by", "deleted_at", "stage", "stage_id", "phone", "alt_phone",
        "extra_phones", "whatsapp", "name", "email", "status", "assigned_to", "branch_id", "source", "course", "batch", "notes",
        "tags", "score", "version", "custom", "today", "true", "false", "null", "and", "or", "not"
    )

    /** Stored values as the form's text: numbers as typed, yes/no as "true" / "false", choices joined with ",". */
    fun toRaw(custom: JsonObject): Map<String, String> = custom.mapNotNull { (k, v) ->
        when (v) {
            is JsonNull -> null
            is JsonPrimitive -> k to v.content
            is JsonArray -> k to v.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.joinToString(",")
            else -> null
        }
    }.toMap()

    /** The first problem with a typed value: "required", "number", "rating", "phone", "email", "url", "date", "long"; or null. */
    fun problem(f: FieldDef, raw: String?): String? {
        val v = raw?.trim().orEmpty()
        if (v.isEmpty()) return if (f.required) "required" else null
        return when (f.type) {
            "integer" -> if (BdMobile.toAsciiDigits(v).toLongOrNull() == null) "number" else null
            "decimal", "currency" -> if (BdMobile.toAsciiDigits(v).toDoubleOrNull() == null) "number" else null
            "rating" -> if (v.toIntOrNull() !in 1..5) "rating" else null
            "phone" -> if (BdMobile.normalize(v) == null) "phone" else null
            "email" -> if (!EMAIL.matches(v)) "email" else null
            "url" -> if (!URL.matches(v)) "url" else null
            "date" -> if (!DATE.matches(v)) "date" else null
            "text" -> if (v.length > 500) "long" else null
            "long_text" -> if (v.length > 5000) "long" else null
            else -> null
        }
    }

    /** The JSON the server takes for a typed value, or null for empty. */
    fun toJson(f: FieldDef, raw: String?): JsonElement? {
        val v = raw?.trim().orEmpty()
        if (v.isEmpty()) return null
        val digits = BdMobile.toAsciiDigits(v)
        return when (f.type) {
            "integer", "rating" -> digits.toLongOrNull()?.let { JsonPrimitive(it) }
            "decimal", "currency" -> digits.toDoubleOrNull()?.let { JsonPrimitive(it) }
            "yes_no" -> JsonPrimitive(v == "true")
            "multi_select" -> JsonArray(v.split(',').map { it.trim() }.filter { it.isNotEmpty() }.map { JsonPrimitive(it) })
                .takeIf { it.isNotEmpty() }
            "phone" -> JsonPrimitive(BdMobile.normalize(v) ?: v)
            "url" -> JsonPrimitive(if (v.startsWith("http://") || v.startsWith("https://")) v else "https://$v")
            else -> JsonPrimitive(v)
        }
    }

    /**
     * The `custom` object to save: [base] (what the lead holds, so archived and app-unknown fields stay) with each
     * editable active field set from [raw] or removed when empty.
     */
    fun merge(fields: List<FieldDef>, raw: Map<String, String>, base: JsonObject): JsonObject {
        val m = base.toMutableMap()
        fields.filter { !it.archived && it.editable }.forEach { f ->
            val j = toJson(f, raw[f.key])
            if (j == null) m.remove(f.key) else m[f.key] = j
        }
        return JsonObject(m)
    }

    /** A stored value as the lead page shows it; null when there is none. */
    fun display(f: FieldDef, value: JsonElement?, bangla: Boolean, yes: String, no: String): String? {
        if (value == null || value is JsonNull) return null
        if (f.type == "formula" && (f.shownType == "decimal" || f.shownType == "currency")) {
            val n = (value as? JsonPrimitive)?.contentOrNull?.let { FormulaFields.number(it) } ?: return null
            return if (f.shownType == "currency") "৳$n" else n
        }
        return when (f.shownType) {
            "yes_no" -> if (value.jsonPrimitive.booleanOrNull == true) yes else no
            "dropdown" -> value.jsonPrimitive.contentOrNull?.let { k -> f.options.firstOrNull { it.key == k }?.label(bangla) ?: k }
            "multi_select" -> runCatching { value.jsonArray }.getOrNull()?.mapNotNull { e ->
                val k = (e as? JsonPrimitive)?.contentOrNull ?: return@mapNotNull null
                f.options.firstOrNull { it.key == k }?.label(bangla) ?: k
            }?.joinToString(", ")?.ifEmpty { null }
            "rating" -> value.jsonPrimitive.contentOrNull?.toIntOrNull()?.let { "★".repeat(it.coerceIn(0, 5)) }
            "decimal", "currency", "integer" -> value.jsonPrimitive.contentOrNull?.let { plainNumber(it) }
            else -> (value as? JsonPrimitive)?.contentOrNull ?: (value as? JsonObject)?.jsonObject?.toString()
        }
    }

    /** "4.0" → "4", "4.830" → "4.83". */
    fun plainNumber(s: String): String = if (s.contains('.')) s.trimEnd('0').trimEnd('.') else s
}

/** A blocked number or email of `blocks_list()` (§1.28.8). */
@Serializable
data class BlockedContact(
    val kind: String,
    val value: String,
    val reason: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("created_at") val createdAt: String,
    val by: String? = null
)

@Serializable
data class BlockedWord(val word: String, @SerialName("created_at") val createdAt: String, val by: String? = null)

@Serializable
data class BlockList(val contacts: List<BlockedContact> = emptyList(), val words: List<BlockedWord> = emptyList())

/** `block_import()`: how many were added and the line numbers that were not numbers. */
@Serializable
data class BlockImport(val added: Int = 0, val invalid: List<Int> = emptyList())
