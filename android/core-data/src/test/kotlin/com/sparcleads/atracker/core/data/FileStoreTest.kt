package com.sparcleads.atracker.core.data

import java.io.IOException
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FileStoreTest {
    private val refused = UserFacingException("This lead was deleted.", RuntimeException())

    @Test
    fun `without internet or with a busy server the file waits`() {
        assertTrue(FileStore.shouldWait(IOException("offline"), null))
        assertTrue(FileStore.shouldWait(refused, IOException("offline")))
        assertTrue(FileStore.shouldWait(refused, IllegalStateException("The file could not be sent (503).")))
    }

    @Test
    fun `an answer of the server is shown`() {
        assertFalse(FileStore.shouldWait(refused, null))
        assertFalse(FileStore.shouldWait(refused, IllegalStateException("The file could not be sent (400).")))
    }
}
