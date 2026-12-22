package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** This month's AI use of one provider (§7 AI). */
@Serializable
data class AiMonth(
    val runs: Long = 0,
    @SerialName("tokens_in") val tokensIn: Long = 0,
    @SerialName("tokens_out") val tokensOut: Long = 0,
    val cost: Double = 0.0
)

/**
 * One AI provider (Claude or Gemini) as admins see it: never the key, only a hint.
 * [state] is ready / module_off / off / no_key / refused / no_credit / resting / no_model.
 */
@Serializable
data class AiProvider(
    val state: String = "no_key",
    @SerialName("key_set") val keySet: Boolean = false,
    @SerialName("key_hint") val keyHint: String? = null,
    @SerialName("key_set_at") val keySetAt: String? = null,
    @SerialName("last_ok_at") val lastOkAt: String? = null,
    @SerialName("last_problem") val lastProblem: String? = null,
    @SerialName("last_problem_at") val lastProblemAt: String? = null,
    @SerialName("last_error") val lastError: String? = null,
    @SerialName("paused_until") val pausedUntil: String? = null,
    @SerialName("test_state") val testState: String = "none",
    @SerialName("test_at") val testAt: String? = null,
    val models: List<String> = emptyList(),
    val model: String? = null,
    val month: AiMonth = AiMonth(),
    val today: Long = 0
) {
    /** A key test is waiting for or being run by the worker. */
    val testing: Boolean get() = testState == "pending" || testState == "working"
}

/** Settings → AI (§7.1): module state, the two providers, and this month's Claude spend against the budget. */
@Serializable
data class AiAdmin(
    @SerialName("module_on") val moduleOn: Boolean = false,
    val worker: Boolean = true,
    val settings: JsonObject = JsonObject(emptyMap()),
    val claude: AiProvider = AiProvider(),
    val gemini: AiProvider = AiProvider(),
    @SerialName("month_spent") val monthSpent: Double = 0.0,
    val budget: Double = 80.0,
    @SerialName("budget_ok") val budgetOk: Boolean = true,
    val platform: PlatformService = PlatformService()
)

object AiKeys {
    private val claude = Regex("^sk-ant-[A-Za-z0-9_-]{20,250}$")
    private val gemini = Regex("^AIza[A-Za-z0-9_-]{20,100}$")

    /** The same shape check the server makes, so a pasted key with a typo is caught before it is sent. */
    fun looksRight(provider: String, key: String): Boolean = when (provider) {
        "claude" -> claude.matches(key.trim())
        "gemini" -> gemini.matches(key.trim())
        else -> false
    }

    /** The budget choices in dollars; 0 means no limit. */
    val budgets = listOf(20, 50, 80, 150, 300, 0)
}

/** An objection the AI heard (§7.1 6.4): fee, family, distance, time, other_college, job, doubt, documents, other. */
@Serializable
data class ChanceObjection(val kind: String = "other", val detail: String = "")

@Serializable
data class ChanceAction(val action: String = "", val why: String = "")

/** "💬 What to say": a situation with short Bangla lines. */
@Serializable
data class ChanceScript(val situation: String = "", val lines: List<String> = emptyList())

/** One AI's answer, as kept per provider (compare tabs, §7.2). */
@Serializable
data class ChanceAnswer(
    val provider: String = "claude",
    val chance: Int = 0,
    val level: String = "cold",
    val model: String? = null,
    @SerialName("done_at") val doneAt: String? = null,
    val summary: String? = null,
    val good: List<String> = emptyList(),
    val risks: List<String> = emptyList(),
    val objections: List<ChanceObjection> = emptyList(),
    val actions: List<ChanceAction> = emptyList(),
    val script: List<ChanceScript> = emptyList(),
    @SerialName("best_time") val bestTime: String? = null,
    @SerialName("next_call_days") val nextCallDays: Int? = null,
    @SerialName("next_call_why") val nextCallWhy: String? = null
)

/** The lead page's chance card (`ai_chance_get` / `ai_chance_request`). */
@Serializable
data class LeadChance(
    val status: String = "idle",
    val queued: Boolean = false,
    val chance: Int? = null,
    val level: String? = null,
    @SerialName("prev_chance") val prevChance: Int? = null,
    val summary: String? = null,
    val good: List<String> = emptyList(),
    val risks: List<String> = emptyList(),
    val objections: List<ChanceObjection> = emptyList(),
    val actions: List<ChanceAction> = emptyList(),
    val script: List<ChanceScript> = emptyList(),
    @SerialName("best_time") val bestTime: String? = null,
    @SerialName("next_call_days") val nextCallDays: Int? = null,
    @SerialName("next_call_why") val nextCallWhy: String? = null,
    val provider: String? = null,
    val model: String? = null,
    @SerialName("done_at") val doneAt: String? = null,
    val error: String? = null,
    @SerialName("side_note") val sideNote: String? = null,
    @SerialName("today_same") val todaySame: Boolean = false,
    val answers: List<ChanceAnswer> = emptyList(),
    val ready: Boolean = false,
    /** Only in the answer of a request: false when it was not asked (already looked at today, nothing new). */
    val asked: Boolean? = null
) {
    /** Change from the previous chance, e.g. +8 or -5; null when there was none. */
    val change: Int? get() = if (chance != null && prevChance != null) chance - prevChance else null
}

/** A row of Home "Call these first" (`ai_chance_today`). */
@Serializable
data class ChanceToday(
    @SerialName("lead_id") val leadId: String,
    val name: String = "",
    val phone: String? = null,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    val chance: Int = 0,
    val level: String = "warm",
    val action: String? = null,
    @SerialName("best_time") val bestTime: String? = null
)

@Serializable
data class ChanceMonth(val runs: Long = 0, val cost: Double = 0.0)

@Serializable
data class ChanceLevelCount(val admitted: Int = 0, val lost: Int = 0)

/** Settings → AI → Chance of admission numbers (`ai_chance_counts`). */
@Serializable
data class ChanceCounts(
    val ready: Boolean = false,
    val open: Int = 0,
    val never: Int = 0,
    val changed: Int = 0,
    val older: Int = 0,
    val today: Int = 0,
    @SerialName("older_days") val olderDays: Int = 15,
    val waiting: Int = 0,
    val working: Int = 0,
    val done: Int = 0,
    val failed: Int = 0,
    @SerialName("done_today") val doneToday: Int = 0,
    @SerialName("auto_today") val autoToday: Int = 0,
    @SerialName("last_error") val lastError: String? = null,
    @SerialName("avg_cost") val avgCost: Double = 0.03,
    val month: ChanceMonth = ChanceMonth(),
    @SerialName("budget_ok") val budgetOk: Boolean = true,
    val accuracy: Map<String, ChanceLevelCount> = emptyMap()
)

object ChanceLevels {
    /** hot ≥ 60, warm ≥ 30, cold below (the server's rule). */
    fun of(chance: Int): String = when {
        chance >= 60 -> "hot"
        chance >= 30 -> "warm"
        else -> "cold"
    }

    fun icon(level: String?): String = when (level) {
        "hot" -> "🔥"
        "warm" -> "🌤"
        else -> "❄️"
    }

    /** Estimated cost of [count] looks, e.g. "~$1.50"; "" when free. */
    fun cost(count: Int, avg: Double): String = if (avg <= 0.0) "" else "~$" + String.format(java.util.Locale.ENGLISH, "%.2f", count * avg)
}

// ---------------------------------------------------------------- AI admission credit (§7.1 6.3)

@Serializable
data class CreditShare(
    @SerialName("user_id") val userId: String = "",
    val name: String = "—",
    val share: Int = 0,
    val reason: String? = null
)

@Serializable
data class CreditAnswer(
    val provider: String = "claude",
    val decisive: String? = null,
    val confidence: String? = null,
    val model: String? = null,
    @SerialName("done_at") val doneAt: String? = null,
    val shares: List<CreditShare> = emptyList()
)

/** The AI part of a student's contribution page (`ai_credit_get`). */
@Serializable
data class AiCredit(
    val ready: Boolean = false,
    @SerialName("can_redo") val canRedo: Boolean = false,
    val status: String = "none",
    val queued: Boolean = false,
    val decisive: String? = null,
    val confidence: String? = null,
    val provider: String? = null,
    val model: String? = null,
    @SerialName("done_at") val doneAt: String? = null,
    val error: String? = null,
    @SerialName("side_note") val sideNote: String? = null,
    val manual: Boolean = false,
    val answers: List<CreditAnswer> = emptyList()
)

/** Settings → AI → Admission credit numbers (`ai_credit_overview`). */
@Serializable
data class CreditOverview(
    val ready: Boolean = false,
    val pending: Int = 0,
    val done: Int = 0,
    val failed: Int = 0,
    val manual: Int = 0,
    @SerialName("not_queued") val notQueued: Int = 0,
    @SerialName("last_error") val lastError: String? = null,
    val month: ChanceMonth = ChanceMonth(),
    @SerialName("budget_ok") val budgetOk: Boolean = true
)

object CreditText {
    fun confidenceIcon(c: String?): String = when (c) {
        "high" -> "●●●"
        "medium" -> "●●○"
        "low" -> "●○○"
        else -> ""
    }
}
