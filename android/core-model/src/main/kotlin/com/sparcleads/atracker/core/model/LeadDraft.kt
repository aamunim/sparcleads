package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile
import kotlinx.serialization.Serializable

/** An Add lead form not saved yet, kept on the phone (§2.55). Times are epoch milliseconds. */
@Serializable
data class LeadDraft(
    val id: String,
    val createdAt: Long,
    val updatedAt: Long,
    val form: LeadForm,
    /** Where it came from: "form" (a half-filled Add lead), "call_log" or "contacts" (D224). */
    val origin: String = ORIGIN_FORM,
    /** For a call-log number: the last call's kind (CallLog type) and time, and how many calls. */
    val callType: Int? = null,
    val callAt: Long? = null,
    val calls: Int = 0
) {
    companion object {
        const val ORIGIN_FORM = "form"
        const val ORIGIN_CALL_LOG = "call_log"
        const val ORIGIN_CONTACTS = "contacts"
    }
}

/** The rules of the draft list: what is worth keeping, at most 50, nothing older than 30 days. */
object LeadDrafts {
    const val MAX = 50
    const val MAX_AGE_MS = 30L * 24 * 60 * 60 * 1000

    /** A draft is kept only when it has at least a phone number or a name. */
    fun keepable(form: LeadForm): Boolean = form.phone.isNotBlank() || form.name.isNotBlank()

    /** Drops drafts older than 30 days (by creation time). */
    fun prune(list: List<LeadDraft>, now: Long): List<LeadDraft> = list.filter { now - it.createdAt < MAX_AGE_MS }

    /**
     * Adds or replaces [id] with [form]; an empty form removes it. The newest come first and only
     * the newest 50 stay. The creation time of an existing draft is kept.
     */
    fun upsert(list: List<LeadDraft>, id: String, form: LeadForm, now: Long): List<LeadDraft> {
        val old = list.firstOrNull { it.id == id }
        val rest = list.filter { it.id != id }
        if (!keepable(form)) return prune(rest, now)
        val draft = old?.copy(updatedAt = now, form = form) ?: LeadDraft(id, now, now, form)
        return prune(listOf(draft) + rest, now).sortedByDescending { it.updatedAt }.take(MAX)
    }

    /** "01X… · name" for banners and the list. */
    fun label(d: LeadDraft): String = listOf(d.form.phone.trim(), d.form.name.trim()).filter { it.isNotEmpty() }.joinToString(" · ")

    /**
     * Numbers picked from the call log or the phonebook become drafts: one per number not already
     * among the drafts (a number already there gets the new name and intro when it has none).
     */
    fun addNumbers(list: List<LeadDraft>, picked: List<LeadDraft>, now: Long): List<LeadDraft> {
        var out = list
        picked.forEach { p ->
            val key = BdMobile.normalize(p.form.phone) ?: p.form.phone.trim()
            val same = out.firstOrNull { (BdMobile.normalize(it.form.phone) ?: it.form.phone.trim()) == key }
            out = if (same == null) {
                listOf(p.copy(createdAt = now, updatedAt = now)) + out
            } else {
                val f = same.form
                val merged = f.copy(
                    name = f.name.ifBlank { p.form.name },
                    phoneIntro = f.phoneIntro.ifBlank { p.form.phoneIntro }
                )
                listOf(same.copy(form = merged, updatedAt = now)) + out.filter { it.id != same.id }
            }
        }
        return prune(out, now).sortedByDescending { it.updatedAt }.take(MAX)
    }
}
