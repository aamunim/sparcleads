package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsHubTest {
    @Test
    fun tilesFollowPermissions() {
        assertEquals(listOf("language", "callsync"), SettingsHub.visible(emptyList(), writable = true).map { it.key })
        assertEquals(
            listOf("language", "templates", "callsync"),
            SettingsHub.visible(listOf("config.templates"), writable = true).map { it.key }
        )
        assertEquals(SettingsHub.tiles.size, SettingsHub.visible(listOf("*"), writable = true).size)
        // read-only institutions keep only what does not write
        assertFalse(SettingsHub.visible(listOf("*"), writable = false).any { it.key == "calendar" })
        assertTrue(SettingsHub.visible(listOf("*"), writable = false).any { it.key == "export" })
        // a closing institution can still export and cancel closing
        assertTrue(SettingsHub.visible(listOf("*"), writable = false).any { it.key == "dataclosing" })
    }

    @Test
    fun searchMatchesEveryWord() {
        assertTrue(SettingsHub.matches("hol", "Working days & holidays", "Weekly off days"))
        assertTrue(SettingsHub.matches("OFF days", "Working days & holidays", "Weekly off days"))
        assertFalse(SettingsHub.matches("sms", "Working days & holidays", "Weekly off days"))
        assertTrue(SettingsHub.matches("  ", "Anything", ""))
    }

    @Test
    fun searchKnowsBothSpellingsOfBanglaLetters() {
        assertTrue(SettingsHub.matches("\u099B\u09BE\u09DC", "\u099B\u09BE\u09A1\u09BC", ""))
        assertTrue(SettingsHub.matches("\u09B8\u09AE\u09AF\u09BC", "\u09B8\u09AE\u09DF", ""))
    }
}
