package com.sparcleads.atracker.core.model

import java.util.UUID

/**
 * One id for one save, however often it is sent (D395): the same content keeps its id until [done], so the
 * server knows a second try after a lost answer. Other content is another save.
 */
class OnceKey {
    private var content: Any? = null
    private var id: String? = null

    fun of(content: Any): String {
        val kept = id
        if (kept != null && content == this.content) return kept
        this.content = content
        return UUID.randomUUID().toString().also { id = it }
    }

    fun done() {
        content = null
        id = null
    }
}
