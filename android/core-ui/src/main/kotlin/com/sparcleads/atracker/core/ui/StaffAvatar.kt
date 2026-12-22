package com.sparcleads.atracker.core.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.produceState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Colleagues' photos (D310); null while there is none, or before it is loaded. */
interface StaffPhotos {
    /** The photo if it is in memory already. */
    fun cached(userId: String): ImageBitmap?
    suspend fun load(userId: String): ImageBitmap?
}

val LocalStaffPhotos = staticCompositionLocalOf<StaffPhotos?> { null }

/** A colleague: their photo, or the initials when they have none. */
@Composable
fun StaffAvatar(
    userId: String,
    name: String,
    modifier: Modifier = Modifier,
    tone: Tone = toneFor(name),
    size: Dp = 44.dp,
    letters: Int = 2
) {
    val photos = LocalStaffPhotos.current
    val photo = produceState(photos?.cached(userId), userId, photos) { value = photos?.load(userId) }
    Avatar(name, modifier, tone = tone, size = size, letters = letters, photo = photo.value)
}
