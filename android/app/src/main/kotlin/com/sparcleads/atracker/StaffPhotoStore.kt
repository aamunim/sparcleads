package com.sparcleads.atracker

import android.graphics.BitmapFactory
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.ui.LocalStaffPhotos
import com.sparcleads.atracker.core.ui.StaffPhotos
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * The photos of the people of one institution (D310). Kept in memory only, so nothing stays on the phone
 * after signing out; the list of who has one is asked again after [FRESH_MS].
 */
class StaffPhotoStore(
    private val list: suspend () -> Result<Map<String, String>>,
    private val fetch: suspend (String) -> Result<ImageBitmap?>,
    private val now: () -> Long = System::currentTimeMillis
) : StaffPhotos {
    private val lock = Mutex()
    private var versions: Map<String, String> = emptyMap()
    private var askedAt: Long? = null
    private val photos = ConcurrentHashMap<String, Pair<String, ImageBitmap>>()

    override fun cached(userId: String): ImageBitmap? = photos[userId]?.second

    override suspend fun load(userId: String): ImageBitmap? {
        // a whole list asks at once: the lock makes that one question, and one photo at a time
        lock.withLock {
            val last = askedAt
            if (last == null || now() - last > FRESH_MS) {
                askedAt = now()
                list().onSuccess { v ->
                    versions = v
                    photos.keys.retainAll(v.keys)
                }
            }
            val version = versions[userId] ?: return null
            photos[userId]?.let { (v, photo) -> if (v == version) return photo }
            fetch(userId).getOrNull()?.let { photos[userId] = version to it }
        }
        return cached(userId)
    }

    private companion object {
        const val FRESH_MS = 5 * 60_000L
    }
}

/** Gives every screen below the photos of this institution's people. */
@Composable
fun WithStaffPhotos(institutionId: String, security: SecurityRepository, content: @Composable () -> Unit) {
    val store = remember(institutionId) {
        StaffPhotoStore(
            list = { security.staffPhotos() },
            fetch = { id -> security.photo("$id/photo.jpg").map { decodeSmall(it) } }
        )
    }
    CompositionLocalProvider(LocalStaffPhotos provides store, content = content)
}

/** Half the stored 512 px is enough for a list and a quarter of the memory. */
private suspend fun decodeSmall(bytes: ByteArray): ImageBitmap? = withContext(Dispatchers.Default) {
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = 2 })?.asImageBitmap()
}
