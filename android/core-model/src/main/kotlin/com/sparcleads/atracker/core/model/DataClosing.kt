package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One file of a ready export (`institution_lifecycle()` → jobs[].files). */
@Serializable
data class ExportFile(val path: String, val table: String, val rows: Int = 0, val bytes: Long = 0) {
    /** The file name shown and saved: the last part of the path. */
    val name: String get() = path.substringAfterLast('/')
}

/** One institution export (§1.27). */
@Serializable
data class ExportJob(
    val id: String,
    val status: String,
    val progress: Int = 0,
    val format: String = "csv",
    val files: List<ExportFile> = emptyList(),
    val rows: Long = 0,
    val error: String? = null,
    @SerialName("created_at") val createdAt: String,
    @SerialName("ready_at") val readyAt: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
    val downloads: Int = 0,
    val by: String = ""
) {
    val running: Boolean get() = status == "queued" || status == "running"
    val ready: Boolean get() = status == "ready"
    val bytes: Long get() = files.sumOf { it.bytes }
}

/** Settings → Institution → Data & closing (`institution_lifecycle()`, D244). */
@Serializable
data class InstitutionLifecycle(
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val status: String,
    @SerialName("paid_until") val paidUntil: String? = null,
    @SerialName("closing_at") val closingAt: String? = null,
    @SerialName("deletion_after") val deletionAfter: String? = null,
    @SerialName("pending_days") val pendingDays: Int = 7,
    @SerialName("can_export") val canExport: Boolean = false,
    @SerialName("can_close") val canClose: Boolean = false,
    @SerialName("can_close_now") val canCloseNow: Boolean = false,
    /** This sign-in already passed two-step (aal2 or a second-factor grant). */
    val confirmed: Boolean = false,
    @SerialName("keep_days") val keepDays: Int = 7,
    @SerialName("exports_today") val exportsToday: Int = 0,
    val jobs: List<ExportJob> = emptyList()
) {
    val closing: Boolean get() = status == "closing"
    val running: ExportJob? get() = jobs.firstOrNull { it.running }

    /** A new export can start: none running and under 3 in the last day. */
    val canStartExport: Boolean get() = canExport && running == null && exportsToday < MAX_EXPORTS_A_DAY

    /** The typed name confirms closing when it matches the English or Bangla name, any case, outer spaces ignored. */
    fun nameMatches(typed: String): Boolean {
        val t = typed.trim().lowercase()
        return t.isNotEmpty() && (t == name.lowercase() || t == (nameBn ?: name).lowercase())
    }

    companion object {
        const val MAX_EXPORTS_A_DAY = 3

        /** "12.4 MB", "820 KB", "96 B". */
        fun size(bytes: Long): String = when {
            bytes >= 1_000_000 -> String.format(java.util.Locale.US, "%.1f MB", bytes / 1_000_000.0)
            bytes >= 1_000 -> "${bytes / 1_000} KB"
            else -> "$bytes B"
        }
    }
}
