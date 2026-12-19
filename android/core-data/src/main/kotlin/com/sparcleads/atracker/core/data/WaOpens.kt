package com.sparcleads.atracker.core.data

import android.content.Context
import com.sparcleads.atracker.core.model.WaOp
import com.sparcleads.atracker.core.model.WaOpen
import com.sparcleads.atracker.core.model.WaReturn
import com.sparcleads.atracker.core.model.WaRules
import kotlin.random.Random
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/**
 * WhatsApp opens on this phone (D242). [opened] keeps the open as pending and queues it; when the app
 * comes back, [returned] decides whether to ask "What happened on WhatsApp?" ([asking]); [answer] queues
 * the answer. The queue lives in SharedPreferences and goes out in order ([flush]), so an answer never
 * reaches the server before its open, and nothing is lost offline.
 */
object WaOpens {
    private const val FILE = "wa_opens"
    private const val QUEUE = "queue"
    private const val PENDING = "pending"
    private val json = Json { ignoreUnknownKeys = true }
    private val listSer = ListSerializer(WaOp.serializer())
    private val sending = Mutex()

    private val askingState = MutableStateFlow<WaReturn.Ask?>(null)

    /** The open the return sheet is asking about, if any. */
    val asking: StateFlow<WaReturn.Ask?> = askingState.asStateFlow()

    private val changesState = MutableStateFlow(0)

    /** Bumped whenever an answer reached the server, so open lead pages can reload their card. */
    val changes: StateFlow<Int> = changesState.asStateFlow()

    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    @Synchronized
    private fun queue(context: Context): List<WaOp> = prefs(context).getString(QUEUE, null)
        ?.let { runCatching { json.decodeFromString(listSer, it) }.getOrNull() } ?: emptyList()

    @Synchronized
    private fun push(context: Context, op: WaOp) {
        val q = WaRules.enqueue(queue(context), op)
        prefs(context).edit().putString(QUEUE, json.encodeToString(listSer, q)).apply()
    }

    @Synchronized
    private fun dropFirst(context: Context, op: WaOp) {
        val q = queue(context)
        if (q.firstOrNull() == op) prefs(context).edit().putString(QUEUE, json.encodeToString(listSer, q.drop(1))).apply()
    }

    @Synchronized
    private fun pending(context: Context): WaOpen? = prefs(context).getString(PENDING, null)
        ?.let { runCatching { json.decodeFromString(WaOpen.serializer(), it) }.getOrNull() }

    @Synchronized
    private fun setPending(context: Context, o: WaOpen?) {
        prefs(context).edit().apply {
            if (o ==
                null
            ) {
                remove(PENDING)
            } else {
                putString(PENDING, json.encodeToString(WaOpen.serializer(), o))
            }
        }.apply()
    }

    /** WhatsApp was opened for a lead. A second tap on the same lead within 4 s is the same open. */
    fun opened(
        context: Context,
        leadId: String,
        leadName: String,
        source: String,
        withText: Boolean,
        templateId: String? = null,
        templateName: String? = null,
        edited: Boolean = false,
        now: Long = System.currentTimeMillis()
    ) {
        val prev = pending(context)
        if (WaRules.isRepeat(prev, leadId, now)) return
        // an earlier open still waiting for its answer: no answer then
        prev?.let { push(context, WaOp("result", it, result = "unknown")) }
        val o = WaOpen(
            clientId = WaRules.clientId(now, Random.nextLong()),
            leadId = leadId,
            leadName = leadName,
            source = source,
            templateId = templateId,
            templateName = templateName,
            withText = withText,
            edited = edited,
            openedAt = now
        )
        push(context, WaOp("open", o))
        setPending(context, o)
    }

    /** The app went to the background. */
    fun left(context: Context, now: Long = System.currentTimeMillis()) {
        val p = pending(context) ?: return
        if (p.leftAt == null) setPending(context, p.copy(leftAt = now))
    }

    /** The app came back: ask, record the time away, or forget. */
    fun returned(context: Context, askAfter: Boolean, now: Long = System.currentTimeMillis()) {
        val p = pending(context) ?: return
        when (val r = WaRules.onReturn(p, now, askAfter)) {
            is WaReturn.Ask -> askingState.value = r
            is WaReturn.Unknown -> {
                push(context, WaOp("result", r.open, result = "unknown", awaySec = r.awaySec, returnedAt = now))
                setPending(context, null)
            }
            WaReturn.Forget -> {
                push(context, WaOp("result", p, result = "unknown"))
                setPending(context, null)
            }
            WaReturn.Wait -> Unit
        }
    }

    /** The answer from the sheet: sent, called, nothing, or unknown ("Later"). */
    fun answer(context: Context, result: String, now: Long = System.currentTimeMillis()) {
        val a = askingState.value ?: return
        push(context, WaOp("result", a.open, result = result, awaySec = a.awaySec, returnedAt = now))
        askingState.value = null
        setPending(context, null)
    }

    /** Sends the queue in order; stops at the first failure and tries again later. */
    suspend fun flush(context: Context, leads: LeadRepository) {
        sending.withLock {
            var sentResult = false
            while (true) {
                val op = queue(context).firstOrNull() ?: break
                val r = if (op.kind == "open") {
                    leads.logWaOpen(op.open)
                } else {
                    leads.setWaOpenResult(op.open.clientId, op.result ?: "unknown", op.awaySec, op.returnedAt)
                }
                if (r.isFailure) {
                    // a lead that is gone or no longer visible never succeeds: drop it, keep the rest
                    val msg = r.exceptionOrNull()?.message.orEmpty()
                    if ("not found" !in msg.lowercase()) break
                }
                dropFirst(context, op)
                if (op.kind == "result") sentResult = true
            }
            if (sentResult) changesState.value++
        }
    }
}
