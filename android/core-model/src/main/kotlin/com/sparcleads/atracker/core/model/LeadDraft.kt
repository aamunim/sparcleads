package com.sparcleads.atracker.core.model

import kotlinx.serialization.Serializable

/** An Add lead form not saved yet, kept on the phone (§2.55). Times are epoch milliseconds. */
@Serializable
data class LeadDraft(val id: String, val createdAt: Long, val updatedAt: Long, val form: LeadForm)

/** The rules of the draft list: what is worth keeping, at most 20, nothing older than 30 days. */
object LeadDrafts {
    const val MAX = 20
    const val MAX_AGE_MS = 30L * 24 * 60 * 60 * 1000

    /** A draft is kept only when it has at least a phone number or a name. */
    fun keepable(form: LeadForm): Boolean = form.phone.isNotBlank() || form.name.isNotBlank()

    /** Drops drafts older than 30 days (by creation time). */
    fun prune(list: List<LeadDraft>, now: Long): List<LeadDraft> = list.filter { now - it.createdAt < MAX_AGE_MS }

    /**
     * Adds or replaces [id] with [form]; an empty form removes it. The newest come first and only
     * the newest 20 stay. The creation time of an existing draft is kept.
     */
    fun upsert(list: List<LeadDraft>, id: String, form: LeadForm, now: Long): List<LeadDraft> {
        val old = list.firstOrNull { it.id == id }
        val rest = list.filter { it.id != id }
        if (!keepable(form)) return prune(rest, now)
        val draft = LeadDraft(id, old?.createdAt ?: now, now, form)
        return prune(listOf(draft) + rest, now).sortedByDescending { it.updatedAt }.take(MAX)
    }

    /** "01X… · name" for banners and the list. */
    fun label(d: LeadDraft): String = listOf(d.form.phone.trim(), d.form.name.trim()).filter { it.isNotEmpty() }.joinToString(" · ")
}
