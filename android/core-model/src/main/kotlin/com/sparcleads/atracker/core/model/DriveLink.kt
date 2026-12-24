package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Settings → Google Drive (`drive_get`, D371). [state]: none, working, ready, broken, full or removing. */
@Serializable
data class DriveLink(
    val state: String = "none",
    val email: String = "",
    val at: String? = null,
    val by: String? = null,
    @SerialName("checked_at") val checkedAt: String? = null,
    val error: String? = null,
    /** The address of the folder in Google Drive. */
    val folder: String? = null
) {
    val connected: Boolean get() = state != "none"

    /** The server is still busy with it, so look again in a moment. */
    val busy: Boolean get() = state == "working" || state == "removing"
}
