package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SupportTest {
    private val json = Json { ignoreUnknownKeys = true }

    private val chat = json.decodeFromString(
        SupportChat.serializer(),
        """{"chat_user": "u1", "me": "u1", "seen_up_to": "2026-12-05T10:05:00+00:00",
           "messages": [
             {"id": "m1", "mine": true, "kind": "topic", "body": "List does not load", "topic_id": "t1",
              "created_at": "2026-12-05T10:00:00.123+00:00", "files": [{"path": "u1/a.jpg", "type": "image"}]},
             {"id": "m2", "mine": false, "from_support": true, "body": "Looking", "topic_id": "t1", "reply_to": "m1",
              "reactions": {"👍": ["u1"]}, "created_at": "2026-12-05T10:04:00+00:00"},
             {"id": "m3", "mine": true, "body": "Thanks", "created_at": "2026-12-05T10:06:00+00:00"}],
           "topics": [{"id": "t1", "kind": "bug", "message": "List does not load", "status": "working"}]}"""
    )

    @Test
    fun chatParses() {
        assertEquals(3, chat.messages.size)
        assertEquals("u1/a.jpg", chat.messages[0].files.single().path)
        assertEquals(listOf("u1"), chat.message("m2")?.reactions?.get("👍"))
        assertTrue(chat.topic("t1")!!.open)
        assertNull(chat.topic(null))
    }

    @Test
    fun seenMarkIsOnMyNewestSeenMessage() {
        // m3 was sent after support's seen mark, so the mark sits on m1
        assertEquals("m1", chat.lastSeenMine())
        assertNull(chat.copy(seenUpTo = null).lastSeenMine())
    }

    @Test
    fun deleteOnlyOwnWithinFiveMinutes() {
        val mine = chat.messages[2]
        val sent = SupportText.instant(mine.createdAt)!!.toEpochMilli()
        assertTrue(SupportText.canDelete(mine, sent + 60_000, sent))
        assertFalse(SupportText.canDelete(mine, sent + 6 * 60_000, sent))
        assertFalse(SupportText.canDelete(chat.messages[1], sent, sent))
    }

    @Test
    fun crashLocationPrefersOurCode() {
        assertEquals(
            "com.sparcleads.atracker.X.y(X.kt:3)",
            SupportText.crashLocation(listOf("java.util.List.get(List.java:1)", "com.sparcleads.atracker.X.y(X.kt:3)"))
        )
        assertEquals("a.b(c:1)", SupportText.crashLocation(listOf("a.b(c:1)")))
        assertEquals("", SupportText.crashLocation(emptyList()))
        assertEquals("💡", SupportText.topicEmoji("idea"))
    }

    @Test
    fun feedbackNoticeOpensTheChat() {
        assertEquals("support", NoticeRoute.destination(json.parseToJsonElement("""{"route": "/feedback"}""").jsonObject))
        assertEquals("emailsettings", NoticeRoute.destination(json.parseToJsonElement("""{"route": "/email"}""").jsonObject))
    }
}
