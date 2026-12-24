package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

// Files on a lead, kept in the institution's own Google Drive (§2.45, D372).

@Serializable
data class LeadFile(
    val id: String,
    val name: String,
    val mime: String = "",
    @SerialName("size_bytes") val sizeBytes: Long = 0,
    val paper: String? = null,
    @SerialName("paper_bn") val paperBn: String? = null,
    val at: String? = null,
    val by: String? = null,
    /** waiting (on its way to Drive), saved, failed, or elsewhere (in an earlier Google account). */
    val state: String = "saved",
    @SerialName("can_delete") val canDelete: Boolean = false
)

@Serializable
data class FilePaper(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("has_file") val hasFile: Boolean = false
)

/** `lead_files_list`; [on] is false when files are turned off or no Drive is connected. */
@Serializable
data class LeadFiles(
    val on: Boolean = false,
    /** ready, working, full or broken. */
    val drive: String = "ready",
    /** `<institution>/<lead>/files`: where a new file goes first. */
    val folder: String = "",
    @SerialName("can_add") val canAdd: Boolean = false,
    val papers: List<FilePaper> = emptyList(),
    val files: List<LeadFile> = emptyList()
)

@Serializable
data class LeadFileAdded(val id: String, @SerialName("paper_ticked") val paperTicked: Boolean = false)

/** `lead_files_zip`: what goes into one ZIP. [path] is where a voice note is; other files are asked for by [id]. */
@Serializable
data class LeadZip(val name: String, val files: List<ZipItem> = emptyList())

@Serializable
data class ZipItem(val id: String, val kind: String = "file", val name: String, val folder: String, val path: String? = null)

/** `app_settings.files`: files on or off, and who sees the files that others added. */
data class FilesConfig(val on: Boolean = true, val who: WhoAccess = WhoAccess("roles")) {
    /** Some roles with none picked means only admins, so it can be saved. */
    fun problem(): String? = if (on && who.mode == "users") who.problem() else null

    fun toJson(): JsonObject = JsonObject(mapOf("on" to JsonPrimitive(on), "who" to who.toJson()))

    companion object {
        fun from(o: JsonObject) = FilesConfig(
            on = (o["on"] as? JsonPrimitive)?.booleanOrNull ?: true,
            who = WhoAccess.from(
                o["who"] as? JsonObject ?: JsonObject(mapOf("mode" to JsonPrimitive("roles"), "roles" to JsonArray(emptyList())))
            )
        )
    }
}

/** What happens to a picked file before it is sent. */
object FilePlan {
    /** As the server and the bucket allow. */
    const val MAX_BYTES = 35L * 1024 * 1024
    const val MAX_SIDE = 2000
    const val JPEG_QUALITY = 85

    private val PICTURES = setOf("jpg", "jpeg", "png", "webp", "heic", "heif", "bmp", "gif")
    private val SOUNDS = mapOf(
        "mp3" to "audio/mpeg",
        "m4a" to "audio/mp4",
        "aac" to "audio/aac",
        "ogg" to "audio/ogg",
        "opus" to "audio/ogg",
        "wav" to "audio/wav",
        "amr" to "audio/amr"
    )

    fun extension(name: String): String = name.substringAfterLast('.', "").lowercase().filter { it in 'a'..'z' || it in '0'..'9' }.take(5)

    /** image, pdf or audio; null when it cannot be added. The name decides when the phone does not know the type. */
    fun kindOf(mime: String?, name: String): String? {
        val m = mime.orEmpty().lowercase()
        val ext = extension(name)
        return when {
            m.startsWith("image/") && m != "image/svg+xml" -> "image"
            m == "application/pdf" -> "pdf"
            m.startsWith("audio/") -> "audio"
            ext in PICTURES -> "image"
            ext == "pdf" -> "pdf"
            ext in SOUNDS -> "audio"
            else -> null
        }
    }

    fun audioMime(mime: String?, name: String): String =
        mime?.lowercase()?.substringBefore(';')?.takeIf { it.startsWith("audio/") && it != "audio/*" } ?: SOUNDS[extension(name)]
            ?: "audio/mpeg"

    /** The size a picture is sent in: the longest side at most [MAX_SIDE], never made bigger. */
    fun fit(width: Int, height: Int): Pair<Int, Int> {
        val long = maxOf(width, height)
        if (long <= MAX_SIDE) return width to height
        val f = MAX_SIDE.toDouble() / long
        return maxOf(1, (width * f).toInt()) to maxOf(1, (height * f).toInt())
    }

    /** How much smaller the picture may be read already (a power of two), so that a big photo fits in memory. */
    fun sample(width: Int, height: Int): Int {
        var s = 1
        while (maxOf(width, height) / (s * 2) >= MAX_SIDE) s *= 2
        return s
    }

    /** Names inside the ZIP, each once: "Papers/SSC.jpg", "Papers/SSC (2).jpg". */
    fun zipNames(items: List<ZipItem>): List<String> {
        val used = mutableSetOf<String>()
        return items.map { i ->
            val clean = i.name.replace(Regex("[/\\\\:*?\"<>|\\p{Cntrl}]+"), " ").trimStart('.', ' ').trimEnd().ifBlank { "file" }
            val ext = clean.substringAfterLast('.', "").takeIf { it.isNotEmpty() && it.length <= 5 }?.let { ".$it" }.orEmpty()
            val stem = clean.removeSuffix(ext)
            var n = 1
            var name = "${i.folder}/$clean"
            while (!used.add(name.lowercase())) name = "${i.folder}/$stem (${++n})$ext"
            name
        }
    }

    fun sizeText(bytes: Long): String = when {
        bytes >= 1024 * 1024 -> String.format(java.util.Locale.US, "%.1f MB", bytes / 1048576.0)
        else -> "${maxOf(1, bytes / 1024)} KB"
    }
}

/** A file on the phone that the server does not have yet (D375). */
@Serializable
data class WaitingFile(
    /** Made on the phone; the server keeps an id once, however often it is sent. */
    val id: String,
    val leadId: String,
    /** `<institution>/<lead>/files`. */
    val folder: String,
    val name: String,
    val mime: String,
    val extension: String,
    val sizeBytes: Long,
    val paperId: String? = null,
    val at: String,
    /** The server's answer when it did not accept the file. */
    val error: String? = null
) {
    val path: String get() = "$folder/$id.$extension"
}

/** What waits for this lead, newest first; a file that just arrived shows once, from the server. */
fun waitingFor(waiting: List<WaitingFile>, sent: List<LeadFile>, leadId: String): List<WaitingFile> {
    val known = sent.map { it.id }.toSet()
    return waiting.filter { it.leadId == leadId && it.id !in known }.sortedByDescending { it.at }
}
