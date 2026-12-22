package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

// Settings → Communication, first part (D233): the Messaging rules screen (§1.25.7 item 2).

private fun JsonObject.obj(key: String): JsonObject = this[key] as? JsonObject ?: JsonObject(emptyMap())
private fun JsonObject.flag(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default
private fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull
private fun JsonObject.words(key: String): List<String> =
    (this[key] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()

/** The SMS reply link: the token in the URL the SMS company forwards replies to. */
@Serializable
data class MessagingInbound(
    val token: String = "",
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("last_received_at") val lastReceivedAt: String? = null,
    @SerialName("last_report_at") val lastReportAt: String? = null
)

@Serializable
data class MessagingStats(
    @SerialName("opted_out") val optedOut: Int = 0,
    @SerialName("suppressed_7d") val suppressed7d: Int = 0,
    val waiting: Int = 0
)

/** What `messaging_rules()` returns. */
@Serializable
data class MessagingRulesInfo(
    val policy: JsonObject = JsonObject(emptyMap()),
    val version: Int = 0,
    val defaults: JsonObject = JsonObject(emptyMap()),
    @SerialName("can_edit") val canEdit: Boolean = false,
    val inbound: MessagingInbound? = null,
    @SerialName("stop_link_example") val stopLinkExample: String? = null,
    val stats: MessagingStats = MessagingStats()
)

/** The messaging policy being edited. Keys the screen does not show are kept as they are. */
data class MessagingPolicy(
    val optInOnly: Map<String, Boolean>,
    val blocksTransactional: Boolean,
    val stop: List<String>,
    val stopAll: List<String>,
    val start: List<String>,
    val confirmBn: String,
    val confirmEn: String,
    val promoStart: Int,
    val promoEnd: Int,
    val promoDays: List<String>,
    val holdOnHolidays: Boolean,
    val txStart: Int,
    val txEnd: Int,
    val caps: Map<String, Int>,
    val capAction: String,
    val stopLink: Boolean,
    private val rest: JsonObject = JsonObject(emptyMap())
) {
    fun words(list: String): List<String> = when (list) {
        "stop" -> stop
        "stop_all" -> stopAll
        else -> start
    }

    fun cap(key: String): Int = caps[key] ?: 0

    fun withCap(key: String, v: Int) = copy(caps = caps + (key to v.coerceIn(CAP_RANGE)))

    fun withOptIn(channel: String, on: Boolean) = copy(optInOnly = optInOnly + (channel to on))

    fun withDay(day: String, on: Boolean) = copy(
        promoDays = if (on) DAYS.filter { it in promoDays || it == day } else promoDays.filter { it != day }
    )

    /** Why a word cannot be added to [list], or null when it can (then it is added by [withWord]). */
    fun wordProblem(list: String, raw: String): String? {
        val w = norm(raw)
        return when {
            w.isEmpty() -> null
            w.length > MAX_WORD -> "long"
            words(list).size >= MAX_WORDS -> "many"
            w in words(list) -> "have"
            LISTS.any { it != list && w in words(it) } -> "other"
            else -> null
        }
    }

    fun withWord(list: String, raw: String): MessagingPolicy {
        val w = norm(raw)
        if (w.isEmpty() || wordProblem(list, w) != null) return this
        return withList(list, words(list) + w)
    }

    fun withoutWord(list: String, w: String) = withList(list, words(list).filter { it != w })

    private fun withList(list: String, ws: List<String>) = when (list) {
        "stop" -> copy(stop = ws)
        "stop_all" -> copy(stopAll = ws)
        else -> copy(start = ws)
    }

    /** The first thing that stops saving, as a key the screen turns into words; null when fine. */
    fun problem(): String? = when {
        promoEnd <= promoStart || txEnd <= txStart -> "order"
        promoEnd - promoStart < 60 || txEnd - txStart < 60 -> "short"
        promoDays.isEmpty() -> "days"
        stop.isEmpty() -> "nostop"
        confirmBn.isBlank() || confirmEn.isBlank() -> "noconfirm"
        confirmBn.length > BN_MAX || confirmEn.length > EN_MAX -> "longconfirm"
        else -> null
    }

    fun toJson(): JsonObject {
        fun list(ws: List<String>) = JsonArray(ws.map { JsonPrimitive(it) })
        return JsonObject(
            rest + mapOf(
                "promo_requires_opt_in" to JsonObject(CHANNELS.associateWith { JsonPrimitive(optInOnly[it] ?: false) }),
                "optout_blocks_transactional" to JsonPrimitive(blocksTransactional),
                "keywords" to JsonObject(mapOf("stop" to list(stop), "stop_all" to list(stopAll), "start" to list(start))),
                "confirm_text" to JsonObject(mapOf("en" to JsonPrimitive(confirmEn.trim()), "bn" to JsonPrimitive(confirmBn.trim()))),
                "promo_window" to JsonObject(
                    mapOf(
                        "start" to JsonPrimitive(QuietHours.clock(promoStart)),
                        "end" to JsonPrimitive(QuietHours.clock(promoEnd)),
                        "days" to list(DAYS.filter { it in promoDays }),
                        "hold_on_holidays" to JsonPrimitive(holdOnHolidays)
                    )
                ),
                "transactional_window" to JsonObject(
                    mapOf("start" to JsonPrimitive(QuietHours.clock(txStart)), "end" to JsonPrimitive(QuietHours.clock(txEnd)))
                ),
                "caps" to JsonObject(CAPS.associateWith { JsonPrimitive(cap(it)) }),
                "freq_cap_action" to JsonPrimitive(capAction),
                "optout_link_in_promo" to JsonPrimitive(stopLink)
            )
        )
    }

    companion object {
        val CHANNELS = listOf("sms", "whatsapp", "email")
        val LISTS = listOf("stop", "stop_all", "start")
        val DAYS = listOf("sat", "sun", "mon", "tue", "wed", "thu", "fri")
        val CAPS = listOf("sms_promo_day", "sms_promo_7d", "sms_promo_30d", "wa_promo_day", "wa_promo_7d", "all_day", "transactional_day")
        val CAP_RANGE = 0..50
        const val MAX_WORD = 20
        const val MAX_WORDS = 20
        const val BN_MAX = 70
        const val EN_MAX = 160

        fun norm(w: String): String = w.trim().lowercase()

        fun from(o: JsonObject): MessagingPolicy {
            val kw = o.obj("keywords")
            val confirm = o.obj("confirm_text")
            val promo = o.obj("promo_window")
            val tx = o.obj("transactional_window")
            val caps = o.obj("caps")
            return MessagingPolicy(
                optInOnly = CHANNELS.associateWith { o.obj("promo_requires_opt_in").flag(it, false) },
                blocksTransactional = o.flag("optout_blocks_transactional", false),
                stop = kw.words("stop"),
                stopAll = kw.words("stop_all"),
                start = kw.words("start"),
                confirmBn = confirm.text("bn").orEmpty(),
                confirmEn = confirm.text("en").orEmpty(),
                promoStart = QuietHours.parse(promo.text("start")) ?: (9 * 60),
                promoEnd = QuietHours.parse(promo.text("end")) ?: (20 * 60),
                promoDays = DAYS.filter { it in promo.words("days") },
                holdOnHolidays = promo.flag("hold_on_holidays", false),
                txStart = QuietHours.parse(tx.text("start")) ?: (7 * 60),
                txEnd = QuietHours.parse(tx.text("end")) ?: (22 * 60),
                caps = CAPS.associateWith { (caps[it] as? JsonPrimitive)?.intOrNull ?: 0 },
                capAction = o.text("freq_cap_action") ?: "skip",
                stopLink = o.flag("optout_link_in_promo", false),
                rest = o
            )
        }
    }
}
