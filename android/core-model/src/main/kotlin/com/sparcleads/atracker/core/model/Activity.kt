package com.sparcleads.atracker.core.model

import java.util.UUID
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** What the phone reports about one app session (§4.1 4.2). */
data class AppTimeReport(val id: String, val startedAt: Long, val lastSeenAt: Long, val activeSec: Int, val ended: Boolean)

/**
 * Counts app time (§4.1 4.2). A session starts on the first touch (or the app coming to the front) and
 * stops when the app goes to the background or after [idleMs] with no touch. Active time grows on each
 * tick, by at most two ticks per step, so a sleeping phone never adds hours at once.
 */
class AppTimeCounter(
    var idleMs: Long = 10 * 60_000L,
    private val tickMs: Long = 15_000L,
    private val newId: () -> String = {
        UUID.randomUUID().toString()
    }
) {
    private var id: String? = null
    private var startedAt = 0L
    private var lastSeen = 0L
    private var lastTouch = 0L
    private var lastTick = 0L
    private var activeMs = 0L

    val running: Boolean get() = id != null

    /** A touch, or the app coming to the front. Returns the report of a new session when one starts. */
    fun touch(now: Long): AppTimeReport? {
        if (id == null) {
            id = newId()
            startedAt = now
            lastSeen = now
            lastTick = now
            lastTouch = now
            activeMs = 0
            return report(false)
        }
        lastTouch = now
        return null
    }

    /** Called every [tickMs]; returns the ended session when the idle time ran out. */
    fun tick(now: Long): AppTimeReport? {
        if (id == null) return null
        if (now - lastTouch >= idleMs) {
            // the session ends at the last touch; idle time is not counted
            add(lastTouch.coerceAtLeast(lastTick))
            lastSeen = maxOf(lastSeen, lastTouch)
            return end()
        }
        add(now)
        lastSeen = now
        return null
    }

    /** The app went to the background. */
    fun stop(now: Long): AppTimeReport? {
        if (id == null) return null
        add(now)
        lastSeen = now
        return end()
    }

    /** The running session as it stands (the 5-minute report). */
    fun current(): AppTimeReport? = if (id == null) null else report(false)

    private fun add(now: Long) {
        val step = (now - lastTick).coerceIn(0, 2 * tickMs)
        activeMs += step
        lastTick = maxOf(lastTick, now)
    }

    private fun end(): AppTimeReport {
        val r = report(true)
        id = null
        return r
    }

    private fun report(ended: Boolean) = AppTimeReport(id!!, startedAt, lastSeen, (activeMs / 1000).toInt(), ended)
}

/** One person's numbers for a period (`private.person_numbers`). */
@Serializable
data class ActivityNumbers(
    @SerialName("app_sec") val appSec: Int = 0,
    val sessions: Int = 0,
    val calls: Int = 0,
    val connected: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    @SerialName("wa_calls") val waCalls: Int = 0,
    @SerialName("wa_connected") val waConnected: Int = 0,
    @SerialName("wa_messages") val waMessages: Int = 0,
    val actions: Int = 0,
    val admitted: Int = 0,
    @SerialName("not_now") val notNow: Int = 0,
    @SerialName("leads_added") val leadsAdded: Int = 0,
    @SerialName("leads_imported") val leadsImported: Int = 0,
    @SerialName("first_at") val firstAt: String? = null,
    @SerialName("last_at") val lastAt: String? = null
)

@Serializable
data class TeamPerson(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val role: String? = null,
    @SerialName("role_bn") val roleBn: String? = null,
    @SerialName("last_seen") val lastSeen: String? = null,
    val online: Boolean = false,
    @SerialName("idle_minutes") val idleMinutes: Int? = null,
    @SerialName("app_sec") val appSec: Int = 0,
    val sessions: Int = 0,
    val calls: Int = 0,
    val connected: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    @SerialName("wa_calls") val waCalls: Int = 0,
    @SerialName("wa_messages") val waMessages: Int = 0,
    val actions: Int = 0,
    val admitted: Int = 0,
    @SerialName("not_now") val notNow: Int = 0,
    @SerialName("leads_added") val leadsAdded: Int = 0,
    @SerialName("first_at") val firstAt: String? = null,
    @SerialName("last_at") val lastAt: String? = null
)

@Serializable
data class TeamActivity(
    val counting: Boolean = true,
    @SerialName("alert_minutes") val alertMinutes: Int = 60,
    val people: List<TeamPerson> = emptyList()
)

@Serializable
data class LostMove(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    @SerialName("lead_id") val leadId: String,
    val lead: String = "",
    val at: String = "",
    val note: String? = null,
    val reason: String? = null,
    @SerialName("reason_bn") val reasonBn: String? = null,
    val reopened: Boolean = false
)

@Serializable
data class TeamLost(val total: Int = 0, val shown: Int = 0, val rows: List<LostMove> = emptyList())

@Serializable
data class HourRow(val hour: Int, val calls: Int = 0, val changes: Int = 0, @SerialName("app_min") val appMin: Int = 0)

@Serializable
data class QuietGap(val from: String, val to: String, val minutes: Int)

@Serializable
data class CallNumbers(
    val outgoing: Int = 0,
    val incoming: Int = 0,
    val missed: Int = 0,
    val answered: Int = 0,
    @SerialName("avg_talk") val avgTalk: Int = 0,
    val longest: Int = 0,
    @SerialName("with_note") val withNote: Int = 0,
    @SerialName("no_answer") val noAnswer: Int = 0,
    val short: Int = 0
)

@Serializable
data class WaNumbers(
    val calls: Int = 0,
    val answered: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    val missed: Int = 0,
    val sent: Int = 0,
    val received: Int = 0,
    val templates: Int = 0
)

@Serializable
data class FollowUpNumbers(
    val due: Int = 0,
    @SerialName("on_time") val onTime: Int = 0,
    val late: Int = 0,
    @SerialName("not_done") val notDone: Int = 0,
    @SerialName("avg_late_min") val avgLateMin: Int = 0,
    @SerialName("overdue_now") val overdueNow: Int = 0
)

@Serializable
data class CountRow(
    val stage: String? = null,
    @SerialName("stage_bn") val stageBn: String? = null,
    val reason: String? = null,
    @SerialName("reason_bn") val reasonBn: String? = null,
    val count: Int = 0
)

@Serializable
data class PersonLeads(
    @SerialName("open_now") val openNow: Int = 0,
    @SerialName("by_stage") val byStage: List<CountRow> = emptyList(),
    @SerialName("not_now_reasons") val notNowReasons: List<CountRow> = emptyList()
)

@Serializable
data class DayRow(
    val day: String,
    @SerialName("app_sec") val appSec: Int = 0,
    val actions: Int = 0,
    val calls: Int = 0,
    val whatsapp: Int = 0
)

@Serializable
data class SessionRow(
    val device: String? = null,
    val version: String? = null,
    @SerialName("started_at") val startedAt: String = "",
    @SerialName("last_seen_at") val lastSeenAt: String = "",
    @SerialName("active_sec") val activeSec: Int = 0,
    val ended: Boolean = false
)

/** The person page (`user_activity_detail`). */
@Serializable
data class PersonActivity(
    @SerialName("user_id") val userId: String,
    val name: String? = null,
    val role: String? = null,
    @SerialName("role_bn") val roleBn: String? = null,
    @SerialName("last_seen") val lastSeen: String? = null,
    val now: ActivityNumbers = ActivityNumbers(),
    val before: ActivityNumbers = ActivityNumbers(),
    val hours: List<HourRow> = emptyList(),
    val gaps: List<QuietGap>? = null,
    val calls: CallNumbers = CallNumbers(),
    val whatsapp: WaNumbers = WaNumbers(),
    @SerialName("follow_ups") val followUps: FollowUpNumbers = FollowUpNumbers(),
    val leads: PersonLeads = PersonLeads(),
    val days: List<DayRow> = emptyList(),
    val sessions: List<SessionRow> = emptyList()
)

/** "2h 05m", "45m", "0m". */
object ActivityText {
    fun duration(sec: Int): String {
        val m = sec / 60
        return if (m >= 60) "${m / 60}h ${(m % 60).toString().padStart(2, '0')}m" else "${m}m"
    }

    /** ↑ / ↓ / "" comparing a number with the period before. */
    fun trend(now: Int, before: Int): String = when {
        now > before -> "↑"
        now < before -> "↓"
        else -> ""
    }
}
