package com.sparcleads.atracker

import androidx.compose.ui.graphics.ImageBitmap
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** When colleagues' photos are fetched (D310). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34])
class StaffPhotoStoreTest {
    private var people = mapOf("a" to "1")
    private var clock = 0L
    private var listed = 0
    private val fetched = mutableListOf<String>()
    private val store = StaffPhotoStore(
        list = {
            listed++
            Result.success(people)
        },
        fetch = {
            fetched += it
            Result.success(ImageBitmap(1, 1))
        },
        now = { clock }
    )

    @Test
    fun aPhotoIsFetchedOnceAndOnlyForSomeoneWhoHasOne() = runBlocking {
        assertNotNull(store.load("a"))
        assertNotNull(store.load("a"))
        assertNull(store.load("b"))
        assertEquals(listOf("a"), fetched)
        assertEquals(1, listed)
    }

    @Test
    fun aNewPhotoIsFetchedAndARemovedOneGoes() = runBlocking {
        store.load("a")
        people = mapOf("a" to "2")
        clock = 10 * 60_000L
        store.load("a")
        assertEquals(listOf("a", "a"), fetched)
        people = emptyMap()
        clock = 20 * 60_000L
        assertNull(store.load("a"))
        assertNull(store.cached("a"))
    }
}
