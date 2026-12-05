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
    @SerialName("budget_ok") val budgetOk: Boolean = true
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
