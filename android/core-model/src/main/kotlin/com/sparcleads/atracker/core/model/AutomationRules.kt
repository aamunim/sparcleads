package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put

// Settings → Rules, second part (D232): automation rules. A rule reads WHEN (one trigger) → ONLY IF
// (conditions, all or any must match) → THEN (actions, in order, with Wait and Branch steps; D266) → LIMITS.

private fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull
private fun JsonObject.num(key: String): Int? = (this[key] as? JsonPrimitive)?.intOrNull
private fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull
private fun JsonObject.list(key: String): List<String> =
    (this[key] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull } ?: emptyList()

private fun JsonObject.objects(key: String): List<JsonObject> = (this[key] as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList()

private fun strings(v: List<String>) = buildJsonArray { v.forEach { add(JsonPrimitive(it)) } }

/** WHEN: one event. Only the fields its type uses are set. */
data class RuleTrigger(
    val type: String,
    val sourceId: String? = null,
    val to: String? = null,
    val outcome: String? = null,
    val days: Int? = null,
    val hours: Int? = null,
    val status: String? = null,
    val full: Boolean? = null
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("type", type)
        when (type) {
            "lead_added" -> sourceId?.let { put("source_id", it) }
            "stage_changed" -> to?.let { put("to", it) }
            "call_saved" -> outcome?.let { put("outcome", it) }
            "no_contact" -> put("days", days ?: 3)
            "overdue", "not_called" -> put("hours", hours ?: 4)
            "visit" -> put("status", status ?: "missed")
            "fee_paid" -> if (full == true) put("full", true)
        }
    }

    companion object {
        val TYPES = listOf(
            "lead_added", "stage_changed", "call_saved", "no_contact", "overdue", "not_called", "visit", "fee_paid", "admitted",
            "admission_cancelled", "referral"
        )
        val OUTCOMES = listOf("connected", "no_answer", "busy", "switched_off", "wrong_number", "call_back", "missed", "rejected")
        val VISIT = listOf("planned", "visited", "missed")

        /** A new trigger of a type, with sensible numbers. */
        fun of(type: String) = when (type) {
            "no_contact" -> RuleTrigger(type, days = 3)
            "overdue", "not_called" -> RuleTrigger(type, hours = 4)
            "visit" -> RuleTrigger(type, status = "missed")
            else -> RuleTrigger(type)
        }

        fun from(o: JsonObject) = RuleTrigger(
            type = o.str("type") ?: "lead_added",
            sourceId = o.str("source_id"),
            to = o.str("to"),
            outcome = o.str("outcome"),
            days = o.num("days"),
            hours = o.num("hours"),
            status = o.str("status"),
            full = o.bool("full")
        )
    }
}

/** ONLY IF: one condition. */
data class RuleCondition(
    val type: String,
    val ids: List<String> = emptyList(),
    val values: List<String> = emptyList(),
    val id: String? = null,
    val has: Boolean = true,
    val key: String? = null,
    val op: String = "eq",
    val value: String? = null,
    val from: String = "09:00",
    val to: String = "18:00",
    val working: Boolean = true
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("type", type)
        when (type) {
            "stage", "course", "source", "branch", "owner" -> put("ids", strings(ids))
            "rating" -> put("values", strings(values))
            "tag" -> {
                id?.let { put("id", it) }
                put("has", has)
            }
            "field" -> {
                key?.let { put("key", it) }
                put("op", op)
                if (op == "eq") put("value", value.orEmpty())
            }
            "time" -> {
                put("from", from)
                put("to", to)
            }
            "day" -> put("working", working)
        }
    }

    /** Whether every choice is made (the server checks it again). */
    val complete: Boolean
        get() = when (type) {
            "stage", "course", "source", "branch", "owner" -> ids.isNotEmpty()
            "rating" -> values.isNotEmpty()
            "tag" -> id != null
            "field" -> key != null && (op != "eq" || !value.isNullOrBlank())
            else -> true
        }

    companion object {
        val TYPES = listOf("stage", "rating", "course", "source", "branch", "owner", "tag", "field", "time", "day")
        val RATINGS = listOf("hot", "warm", "cold")

        fun from(o: JsonObject) = RuleCondition(
            type = o.str("type") ?: "rating",
            ids = o.list("ids"),
            values = o.list("values"),
            id = o.str("id"),
            has = o.bool("has") ?: true,
            key = o.str("key"),
            op = o.str("op") ?: "eq",
            value = o.str("value"),
            from = o.str("from") ?: "09:00",
            to = o.str("to") ?: "18:00",
            working = o.bool("working") ?: true
        )
    }
}

/** THEN: one action. */
data class RuleAction(
    val type: String,
    val unit: String = "days",
    val n: Int = 1,
    val at: String = "10:00",
    val note: String? = null,
    val stageId: String? = null,
    val to: String = "owner",
    val userId: String? = null,
    val teamId: String? = null,
    val tagId: String? = null,
    val key: String? = null,
    val value: String? = null,
    val templateId: String? = null,
    val text: String? = null,
    /** Branch: how its conditions combine (all / any), the conditions, and the yes / otherwise actions. */
    val op: String = "all",
    val conditions: List<RuleCondition> = emptyList(),
    val then: List<RuleAction> = emptyList(),
    val otherwise: List<RuleAction> = emptyList()
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("type", type)
        when (type) {
            "wait" -> {
                put("unit", unit)
                put("n", n)
            }
            "branch" -> {
                put("op", op)
                put("conditions", JsonArray(conditions.map { it.toJson() }))
                put("then", JsonArray(then.map { it.toJson() }))
                put("else", JsonArray(otherwise.map { it.toJson() }))
            }
            "next_call" -> {
                put("unit", unit)
                put("n", n)
                if (unit == "days") put("at", at)
                note?.takeIf { it.isNotBlank() }?.let { put("note", it.trim()) }
            }
            "stage" -> stageId?.let { put("stage_id", it) }
            "assign" -> {
                put("to", to)
                if (to == "user") userId?.let { put("user_id", it) } else teamId?.let { put("team_id", it) }
            }
            "tag_add", "tag_remove" -> tagId?.let { put("tag_id", it) }
            "field" -> {
                key?.let { put("key", it) }
                put("value", value.orEmpty())
            }
            "sms", "email" -> templateId?.let { put("template_id", it) }
            "notify" -> {
                put("to", to)
                if (to == "user") userId?.let { put("user_id", it) }
                text?.takeIf { it.isNotBlank() }?.let { put("text", it.trim()) }
            }
        }
    }

    val complete: Boolean
        get() = when (type) {
            "stage" -> stageId != null
            "assign" -> if (to == "user") userId != null else teamId != null
            "tag_add", "tag_remove" -> tagId != null
            "field" -> key != null && !value.isNullOrBlank()
            "sms", "email" -> templateId != null
            "notify" -> to != "user" || userId != null
            "wait" -> n in waitRange(unit)
            "branch" -> conditions.isNotEmpty() && conditions.all { it.complete } && (then + otherwise).isNotEmpty() &&
                (then + otherwise).all { it.complete }
            else -> true
        }

    val sendsMessage: Boolean get() = type in MESSAGES || (then + otherwise).any { it.sendsMessage }

    /** How many actions this step counts as (a branch counts itself and the actions on both sides). */
    val weight: Int get() = 1 + then.size + otherwise.size

    companion object {
        val TYPES = listOf(
            "next_call", "stage", "assign", "tag_add", "tag_remove", "field", "sms", "email", "self_link", "notify", "escalate", "wait",
            "branch"
        )

        /** The actions that send the lead a message, so the daily limit counts them. */
        val MESSAGES = setOf("sms", "email", "self_link")

        /** What a branch side may hold: no waits and no branches inside a branch. */
        val PLAIN = TYPES - setOf("wait", "branch")
        const val MAX_SIDE = 10
        const val MAX_BRANCH_CONDITIONS = 5

        fun waitRange(unit: String) = when (unit) {
            "minutes" -> 1..1440
            "hours" -> 1..720
            else -> 1..90
        }

        /** A new action of a type; next call defaults to tomorrow 10 AM, notify to the lead's owner, a wait to 1 day. */
        fun of(type: String) = when (type) {
            "assign" -> RuleAction(type, to = "round_robin")
            "notify" -> RuleAction(type, to = "owner")
            else -> RuleAction(type)
        }

        fun from(o: JsonObject): RuleAction = RuleAction(
            type = o.str("type") ?: "notify",
            unit = o.str("unit") ?: "days",
            n = o.num("n") ?: 1,
            at = o.str("at") ?: "10:00",
            note = o.str("note"),
            stageId = o.str("stage_id"),
            to = o.str("to") ?: if (o.str("type") == "assign") "round_robin" else "owner",
            userId = o.str("user_id"),
            teamId = o.str("team_id"),
            tagId = o.str("tag_id"),
            key = o.str("key"),
            value = o.str("value"),
            templateId = o.str("template_id"),
            text = o.str("text"),
            op = o.str("op") ?: "all",
            conditions = o.objects("conditions").map { RuleCondition.from(it) },
            then = o.objects("then").map { from(it) },
            otherwise = o.objects("else").map { from(it) }
        )
    }
}

/** The rule being edited. */
data class RuleDraft(
    val id: String? = null,
    val name: String = "",
    val trigger: RuleTrigger = RuleTrigger("lead_added"),
    val conditions: List<RuleCondition> = emptyList(),
    /** all: every condition must match; any: one is enough. */
    val match: String = "all",
    val actions: List<RuleAction> = emptyList(),
    val onceDays: Int = 0,
    val maxMessages: Int = 500,
    val version: Int? = null,
    val status: String = "draft",
    val starterKey: String? = null
) {
    val sendsMessages: Boolean get() = actions.any { it.sendsMessage }

    /** What is missing before the rule can be turned on (null when ready). */
    val missing: String?
        get() = when {
            name.isBlank() -> "name"
            actions.isEmpty() -> "action"
            conditions.any { !it.complete } -> "condition"
            actions.any { !it.complete } -> "choice"
            actions.last().type == "wait" -> "wait"
            else -> null
        }

    /** Actions counted as the server counts them (up to 20). */
    val actionCount: Int get() = actions.sumOf { it.weight }

    val waits: Int get() = actions.count { it.type == "wait" }

    /** The conditions as sent: a plain list, or one any-group. */
    fun conditionsJson(): JsonArray = if (match == "any" && conditions.size > 1) {
        buildJsonArray {
            add(
                buildJsonObject {
                    put("type", "group")
                    put("op", "any")
                    put("items", JsonArray(conditions.map { it.toJson() }))
                }
            )
        }
    } else {
        JsonArray(conditions.map { it.toJson() })
    }

    fun toJson(status: String? = null): JsonObject = buildJsonObject {
        id?.let { put("id", it) }
        put("name", name.trim())
        put("trigger", trigger.toJson())
        put("conditions", conditionsJson())
        put("actions", JsonArray(actions.map { it.toJson() }))
        put(
            "limits",
            buildJsonObject {
                put("once_days", onceDays)
                if (sendsMessages) put("max_messages", maxMessages)
            }
        )
        status?.let { put("status", it) }
        starterKey?.let { put("starter_key", it) }
    }

    fun move(i: Int, by: Int): RuleDraft {
        val j = i + by
        if (i !in actions.indices || j !in actions.indices) return this
        val l = actions.toMutableList()
        val a = l.removeAt(i)
        l.add(j, a)
        return copy(actions = l)
    }

    companion object {
        val ONCE_DAYS = 0..365
        val MAX_MESSAGES = 1..500
        const val MAX_CONDITIONS = 10
        const val MAX_ACTIONS = 20
        const val MAX_WAITS = 5

        /** Reads saved conditions: a plain list, or groups (their items are taken in, with the first group's op). */
        fun readConditions(l: List<JsonObject>): Pair<String, List<RuleCondition>> {
            val group = l.firstOrNull { it.str("type") == "group" }
            val items = l.flatMap { if (it.str("type") == "group") it.objects("items") else listOf(it) }.map { RuleCondition.from(it) }
            val match = if (group != null && l.size == 1 && group.str("op") == "any") "any" else "all"
            return match to items
        }

        fun from(r: AutoRule) = RuleDraft(
            id = r.id,
            name = r.name,
            trigger = RuleTrigger.from(r.trigger),
            match = readConditions(r.conditions).first,
            conditions = readConditions(r.conditions).second,
            actions = r.actions.map { RuleAction.from(it) },
            onceDays = r.limits.num("once_days") ?: 0,
            maxMessages = r.limits.num("max_messages") ?: 500,
            version = r.version,
            status = r.status,
            starterKey = r.starterKey
        )

        fun from(s: RuleStarter, bangla: Boolean) = RuleDraft(
            name = if (bangla) s.nameBn else s.nameEn,
            trigger = RuleTrigger.from(s.trigger),
            match = readConditions(s.conditions).first,
            conditions = readConditions(s.conditions).second,
            actions = s.actions.map { RuleAction.from(it) },
            onceDays = s.limits.num("once_days") ?: 0,
            maxMessages = s.limits.num("max_messages") ?: 500,
            starterKey = s.key
        )
    }
}

@Serializable
data class RuleVersion(
    val version: Int,
    @SerialName("saved_at") val savedAt: String? = null,
    @SerialName("saved_by") val savedBy: String? = null
)

/** A saved rule, with today's counts. */
@Serializable
data class AutoRule(
    val id: String,
    val name: String,
    val status: String = "draft",
    val trigger: JsonObject = JsonObject(emptyMap()),
    val conditions: List<JsonObject> = emptyList(),
    val actions: List<JsonObject> = emptyList(),
    val limits: JsonObject = JsonObject(emptyMap()),
    val version: Int = 1,
    @SerialName("starter_key") val starterKey: String? = null,
    @SerialName("fail_streak") val failStreak: Int = 0,
    @SerialName("last_error") val lastError: String? = null,
    @SerialName("last_run_at") val lastRunAt: String? = null,
    @SerialName("runs_today") val runsToday: Int = 0,
    @SerialName("errors_today") val errorsToday: Int = 0,
    val versions: List<RuleVersion> = emptyList()
) {
    val isOn: Boolean get() = status == "active"
}

/** A ready-made rule offered on the list (off until added and turned on). */
@Serializable
data class RuleStarter(
    val key: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String,
    val trigger: JsonObject = JsonObject(emptyMap()),
    val conditions: List<JsonObject> = emptyList(),
    val actions: List<JsonObject> = emptyList(),
    val limits: JsonObject = JsonObject(emptyMap())
)

@Serializable
data class RulesList(
    val rules: List<AutoRule> = emptyList(),
    val starters: List<RuleStarter> = emptyList(),
    val active: Int = 0,
    @SerialName("auto_paused") val autoPaused: Int = 0,
    @SerialName("runs_today") val runsToday: Int = 0
)

@Serializable
data class RuleOption(val id: String, val name: String, val kind: String? = null)

@Serializable
data class RuleTemplateOption(val id: String, val name: String, val channels: List<String> = emptyList())

@Serializable
data class RuleFieldOption(
    val key: String,
    @SerialName("label_en") val labelEn: String,
    @SerialName("label_bn") val labelBn: String,
    val type: String = "text",
    val options: JsonElement? = null
)

@Serializable
data class RuleCan(
    val assign: Boolean = false,
    val edit: Boolean = false,
    val sms: Boolean = false,
    val email: Boolean = false,
    /** Applicant self-service is on and the website has an address (D355). */
    @SerialName("self_link") val selfLink: Boolean? = null
)

/** What the editor's pickers offer (`rule_options`). */
@Serializable
data class RuleOptions(
    val stages: List<RuleOption> = emptyList(),
    val sources: List<RuleOption> = emptyList(),
    val courses: List<RuleOption> = emptyList(),
    val branches: List<RuleOption> = emptyList(),
    val tags: List<RuleOption> = emptyList(),
    val members: List<RuleOption> = emptyList(),
    val teams: List<RuleOption> = emptyList(),
    val templates: List<RuleTemplateOption> = emptyList(),
    val fields: List<RuleFieldOption> = emptyList(),
    val can: RuleCan = RuleCan()
) {
    fun stage(id: String?) = stages.firstOrNull { it.id == id }?.name
    fun source(id: String?) = sources.firstOrNull { it.id == id }?.name
    fun tag(id: String?) = tags.firstOrNull { it.id == id }?.name
    fun member(id: String?) = members.firstOrNull { it.id == id }?.name
    fun team(id: String?) = teams.firstOrNull { it.id == id }?.name
    fun template(id: String?) = templates.firstOrNull { it.id == id }?.name
    fun field(key: String?) = fields.firstOrNull { it.key == key }

    /** The items a condition of this type picks from. */
    fun forCondition(type: String): List<RuleOption> = when (type) {
        "stage" -> stages
        "course" -> courses
        "source" -> sources
        "branch" -> branches
        "owner" -> members
        "tag" -> tags
        else -> emptyList()
    }

    /** Whether the author may add this action (the server checks again). */
    fun allows(type: String) = when (type) {
        "assign" -> can.assign
        "stage", "tag_add", "tag_remove", "field", "next_call" -> can.edit
        else -> true
    }
}

/** One action's result in a run or a test: done / skipped / error, or would (test). */
@Serializable
data class RuleStepResult(val type: String, val status: String? = null, val code: String? = null, val text: String? = null)

@Serializable
data class RuleRun(
    val id: Long,
    @SerialName("lead_id") val leadId: String? = null,
    val lead: String? = null,
    val status: String,
    val reason: String? = null,
    val steps: List<RuleStepResult> = emptyList(),
    val version: Int = 1,
    @SerialName("ran_at") val ranAt: String
)

@Serializable
data class RuleRuns(val rule: AutoRule, val runs: List<RuleRun> = emptyList())

/** Test on a lead: what would happen, or why the rule would skip it. */
@Serializable
data class RuleTestResult(
    val lead: String? = null,
    val skipped: String? = null,
    val condition: String? = null,
    val steps: List<RuleStepResult> = emptyList()
)
