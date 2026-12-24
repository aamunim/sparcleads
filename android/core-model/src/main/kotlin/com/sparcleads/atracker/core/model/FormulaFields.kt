package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.Formula
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/**
 * Calculated own fields (§1.12, D383). The result is worked out when it is shown, from the values the lead has at that moment;
 * the server keeps none. The website does the same (`platform-web/src/lib/formula.ts`).
 */
object FormulaFields {
    /** What a formula can read of the lead itself, besides the own fields. */
    val BUILT_IN = mapOf("name" to Formula.Type.TEXT, "score" to Formula.Type.NUMBER, "created_at" to Formula.Type.DATE)
    val FUNCTIONS = listOf("if", "round", "age_on", "days_between", "today", "coalesce", "concat", "upper", "lower")

    /** What the lead itself brings to its formulas. */
    data class Facts(val name: String?, val createdAt: String?, val score: Int?)

    /** Why a formula cannot be saved: empty, field, function, kind, loop or syntax; [detail] is the field or function meant. */
    data class Problem(val code: String, val detail: String = "")

    /** The kind of value a field gives to a formula; null when a formula cannot read it (several choices, files). */
    fun typeOf(f: FieldDef): Formula.Type? = when (f.shownType) {
        "integer", "decimal", "currency", "rating" -> Formula.Type.NUMBER
        "yes_no" -> Formula.Type.BOOL
        "date" -> Formula.Type.DATE
        "text", "long_text", "dropdown", "phone", "email", "url" -> Formula.Type.TEXT
        else -> null
    }

    /** The fields a formula may read: in use, of a kind it can read, and not itself. */
    fun usable(defs: List<FieldDef>, self: String? = null): List<FieldDef> =
        defs.filter { !it.archived && it.key != self && typeOf(it) != null }

    fun types(defs: List<FieldDef>, self: String? = null): Map<String, Formula.Type> =
        BUILT_IN + usable(defs, self).associate { it.key to typeOf(it)!! }

    private fun parse(expression: String): Formula.Node? = try {
        Formula.parse(expression)
    } catch (e: Formula.FormulaError) {
        null
    }

    /** The fields the formula reads, as the server wants them. */
    fun deps(expression: String): List<String> = parse(expression)?.let { Formula.dependencies(it).sorted() }.orEmpty()

    /** The kind of the result as the server names it: number, date, text or yes_no; null when there is a problem. */
    fun result(expression: String, types: Map<String, Formula.Type>): String? {
        val node = parse(expression) ?: return null
        return try {
            when (Formula.check(node, types)) {
                Formula.Type.NUMBER -> "number"
                Formula.Type.DATE -> "date"
                Formula.Type.TEXT -> "text"
                Formula.Type.BOOL -> "yes_no"
                Formula.Type.EMPTY -> null
            }
        } catch (e: Formula.FormulaError) {
            null
        }
    }

    /** What is wrong with the formula of the field [self] of [defs]; null when it can be saved. */
    fun problem(expression: String, defs: List<FieldDef>, self: String? = null): Problem? {
        if (expression.isBlank()) return Problem("empty")
        val types = types(defs, self)
        val node = try {
            Formula.parse(expression)
        } catch (e: Formula.FormulaError) {
            return named(e, "syntax")
        }
        val reads = Formula.dependencies(node)
        if (self != null) {
            if (self in reads) return Problem("loop", self)
            val deps = defs.filter { it.type == "formula" && !it.archived && it.key != self }
                .associate { it.key to deps(it.expression).toSet() } + (self to reads)
            Formula.findCycle(deps)?.takeIf { self in it }?.let { return Problem("loop", it.joinToString(" → ")) }
        }
        (reads - types.keys).firstOrNull()?.let { return Problem("field", it) }
        return try {
            if (Formula.check(node, types) == Formula.Type.EMPTY) Problem("kind") else null
        } catch (e: Formula.FormulaError) {
            named(e, "kind")
        }
    }

    private fun named(e: Formula.FormulaError, otherwise: String): Problem {
        val m = e.message.orEmpty()
        return if (m.startsWith("Unknown function: ")) Problem("function", m.substringAfter(": ").trimEnd('.')) else Problem(otherwise)
    }

    private fun day(d: LocalDate) = Formula.Day(d.toEpochDay())

    private fun dayOf(at: String, zone: ZoneId): Formula.Day? {
        val t = runCatching { OffsetDateTime.parse(at.replace(' ', 'T')).toInstant() }.recoverCatching { Instant.parse(at) }.getOrNull()
        return t?.let { day(it.atZone(zone).toLocalDate()) }
    }

    private fun value(f: FieldDef, v: JsonElement?): Any? {
        val p = v as? JsonPrimitive ?: return null
        if (p is JsonNull || p.contentOrNull.isNullOrEmpty()) return null
        return when (typeOf(f)) {
            Formula.Type.NUMBER -> p.doubleOrNull
            Formula.Type.BOOL -> p.booleanOrNull
            Formula.Type.DATE -> runCatching { day(LocalDate.parse(p.content)) }.getOrNull()
            Formula.Type.TEXT -> if (f.type ==
                "dropdown"
            ) {
                f.options.firstOrNull { it.key == p.content }?.labelEn ?: p.content
            } else {
                p.content
            }
            else -> null
        }
    }

    /**
     * [custom] with every calculated field of [defs] worked out. One that cannot be worked out is empty, and what may be kept under
     * its key is never shown.
     */
    fun fill(defs: List<FieldDef>, custom: JsonObject, facts: Facts, zone: ZoneId, now: Instant = Instant.now()): JsonObject {
        val formulas = defs.filter { it.type == "formula" }
        if (formulas.isEmpty()) return custom
        val byKey = defs.associateBy { it.key }
        val today = day(now.atZone(zone).toLocalDate())
        val known = mutableMapOf<String, Any?>(
            "name" to facts.name?.ifBlank { null },
            "score" to facts.score?.toDouble(),
            "created_at" to facts.createdAt?.let { at -> dayOf(at, zone) }
        )

        fun find(key: String, depth: Int): Any? {
            if (key in known) return known[key]
            val f = byKey[key]
            if (f == null || depth > MAX_DEPTH) return null
            val v = if (f.type != "formula") {
                value(f, custom[key])
            } else {
                parse(f.expression)?.let { node ->
                    val inputs = Formula.dependencies(node).associateWith { find(it, depth + 1) }
                    // a value of another kind than the formula was made for leaves the result empty
                    runCatching { Formula.eval(node, inputs, today) }.getOrNull()
                }
            }
            known[key] = v
            return v
        }
        return JsonObject(custom + formulas.associate { it.key to json(find(it.key, 0)) })
    }

    private fun json(v: Any?): JsonElement = when (v) {
        is Double -> if (v.isFinite()) JsonPrimitive(v) else JsonNull
        is Boolean -> JsonPrimitive(v)
        null -> JsonNull
        else -> JsonPrimitive(v.toString())
    }

    /** "3.33", "12500", without a long tail. */
    fun number(v: String): String? = v.toDoubleOrNull()?.takeIf { it.isFinite() }?.let {
        val n = BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP)
        if (n.signum() == 0) "0" else n.stripTrailingZeros().toPlainString()
    }

    /** Values to try a formula with while it is written: what each field it reads is taken to be, then the result. */
    fun sample(expression: String, defs: List<FieldDef>, today: LocalDate): Pair<Map<String, String>, String?> {
        val types = types(defs)
        val values = deps(expression).associateWith { k ->
            when (types[k]) {
                Formula.Type.NUMBER -> if (k == "score") 60.0 else 5.0
                Formula.Type.BOOL -> true
                Formula.Type.DATE -> day(if (k == "created_at") today.minusDays(10) else today.minusYears(16))
                Formula.Type.TEXT -> defs.firstOrNull { it.key == k }?.options?.firstOrNull()?.labelEn ?: "ABC"
                else -> null
            }
        }
        fun said(v: Any?) = (v as? Double)?.let { number(it.toString()) } ?: v?.toString()
        val out = parse(expression)?.let { runCatching { Formula.eval(it, values, day(today)) }.getOrNull() }
        return values.mapValues { said(it.value).orEmpty() } to said(out)
    }

    private const val MAX_DEPTH = 6
}
