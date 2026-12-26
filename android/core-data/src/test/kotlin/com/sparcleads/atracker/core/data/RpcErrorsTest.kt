package com.sparcleads.atracker.core.data

import java.net.UnknownHostException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** What a failed call says to the person (D392). */
class RpcErrorsTest {
    @Serializable
    private data class Answer(val queued: Boolean = false, val note: String? = null)

    @Test
    fun noInternetSaysSoWithoutTheServersAddress() = runBlocking {
        val r = SupabaseRpc.attempt<Unit> { throw UnknownHostException("Unable to resolve host \"abc.supabase.co\"") }
        assertEquals(ErrorTexts.connection(), r.exceptionOrNull()?.message)
        // the queues (recordings, files, event leads) try again only when it is not the server's "no"
        assertFalse(r.exceptionOrNull() is UserFacingException)
    }

    @Test
    fun anAnswerOfAnotherShapeIsNotShownToThePerson() = runBlocking {
        val r = SupabaseRpc.attempt { SupabaseRpc.lenient.decodeFromString<Answer>("""{"queued":"01300000001"}""") }
        assertEquals(ErrorTexts.unreadable(), r.exceptionOrNull()?.message)
    }

    @Test
    fun aNullYesNoTakesItsDefault() {
        assertEquals(Answer(), SupabaseRpc.lenient.decodeFromString<Answer>("""{"queued":null,"note":null}"""))
    }

    @Test
    fun otherWordsStay() {
        val e = IllegalStateException("Sign in first.")
        assertSame(e, SupabaseRpc.forPeople(e))
        val first = SupabaseRpc.forPeople(UnknownHostException("x"))
        assertSame(first, SupabaseRpc.forPeople(first))
    }

    @Test
    fun leavingThePageIsNotAnError() = runBlocking {
        var shown: Throwable? = null
        val page = launch { SupabaseRpc.attempt<Unit> { awaitCancellation() }.onFailure { shown = it } }
        yield()
        page.cancel(CancellationException("The coroutine scope left the composition"))
        page.join()
        assertTrue(page.isCancelled)
        assertEquals(null, shown)
    }
}
