package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

// Contact developer (§8.1): one chat with support, topics with a status, pictures, reactions and seen marks.

@Serializable
data class SupportFile(val path: String = "", val type: String = "image")

@Serializable
data class SupportMsg(
    val id: String = "",
    val mine: Boolean = false,
    @SerialName("from_support") val fromSupport: Boolean = false,
    /** text, topic or status. */
    val kind: String = "text",
    val body: String = "",
    @SerialName("topic_id") val topicId: String? = null,
    @SerialName("reply_to") val replyTo: String? = null,
    val files: List<SupportFile> = emptyList(),
    val reactions: Map<String, List<String>> = emptyMap(),
    val deleted: Boolean = false,
    @SerialName("created_at") val createdAt: String? = null
) {
    /** For a quote: the words, else a sign for what was sent. */
    fun shortText(): String = body.ifBlank { if (files.any { it.type == "voice" }) "🎙" else "📷" }
}

@Serializable
data class SupportTopic(
    val id: String = "",
    /** bug, idea or question. */
    val kind: String = "bug",
    val message: String = "",
    /** new, seen, working, done or wont. */
    val status: String = "new",
    @SerialName("created_at") val createdAt: String? = null
) {
    val open: Boolean get() = status in setOf("new", "seen", "working")
}

@Serializable
data class SupportChat(
    @SerialName("chat_user") val chatUser: String = "",
    val me: String = "",
    @SerialName("seen_up_to") val seenUpTo: String? = null,
    val messages: List<SupportMsg> = emptyList(),
    val topics: List<SupportTopic> = emptyList(),
    val person: JsonObject? = null
) {
    fun message(id: String?): SupportMsg? = id?.let { i -> messages.firstOrNull { it.id == i } }

    fun topic(id: String?): SupportTopic? = id?.let { i -> topics.firstOrNull { it.id == i } }

    /** My newest message support has seen. */
    fun lastSeenMine(): String? {
        val seen = SupportText.instant(seenUpTo) ?: return null
        return messages.lastOrNull { m -> m.mine && !m.deleted && SupportText.instant(m.createdAt)?.let { it <= seen } == true }?.id
    }
}

object SupportText {
    /** The longest voice note in the support chat. */
    const val VOICE_MINUTES = 3

    fun instant(iso: String?): java.time.Instant? = iso?.let { runCatching { java.time.OffsetDateTime.parse(it).toInstant() }.getOrNull() }

    val REACTIONS = listOf("👍", "❤️", "😂", "😮", "😢", "🙏")

    fun topicEmoji(kind: String): String = when (kind) {
        "idea" -> "💡"
        "question" -> "❓"
        else -> "🐞"
    }

    /** A crash's place: the first frame in our own code, else the first frame. */
    fun crashLocation(frames: List<String>): String =
        (frames.firstOrNull { it.startsWith("com.sparcleads.") } ?: frames.firstOrNull() ?: "").take(300)

    /** Whether a message can still be deleted (own, within 5 minutes). */
    fun canDelete(m: SupportMsg, nowMillis: Long, sentMillis: Long?): Boolean =
        m.mine && !m.deleted && m.kind != "status" && sentMillis != null && nowMillis - sentMillis < 5 * 60_000
}
