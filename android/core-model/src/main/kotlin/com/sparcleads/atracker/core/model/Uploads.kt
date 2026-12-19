package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Upload rules and lead files (§2.48, §9.6, D251).

@Serializable
data class UploadDefaults(
    @SerialName("img_max_side") val imgMaxSide: Int = 1600,
    @SerialName("img_max_kb") val imgMaxKb: Int = 500,
    @SerialName("pdf_max_kb") val pdfMaxKb: Int = 2048,
    @SerialName("auto_tick") val autoTick: Boolean = false
) {
    val ok: Boolean get() = imgMaxSide in 320..6000 && imgMaxKb in 20..20480 && pdfMaxKb in 50..51200
}

@Serializable
data class PaperRule(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val accept: String = "any",
    @SerialName("img_width") val imgWidth: Int? = null,
    @SerialName("img_height") val imgHeight: Int? = null,
    @SerialName("img_max_kb") val imgMaxKb: Int? = null,
    @SerialName("pdf_max_kb") val pdfMaxKb: Int? = null,
    val passport: Boolean = false,
    @SerialName("passport_bg") val passportBg: String = "#CFE6FA",
    @SerialName("passport_face_pct") val passportFacePct: Int = 55
) {
    val exactSize: Boolean get() = imgWidth != null && imgHeight != null

    /** Width and height go together; passport needs them; limits in range. */
    val ok: Boolean get() = (imgWidth == null) == (imgHeight == null) &&
        (imgWidth == null || imgWidth in 16..4000) && (imgHeight == null || imgHeight in 16..4000) &&
        (imgMaxKb == null || imgMaxKb in 20..20480) && (pdfMaxKb == null || pdfMaxKb in 50..51200) &&
        (!passport || exactSize)

    /** Anything set beyond "any file, default limits". */
    val custom: Boolean get() = accept != "any" || exactSize || imgMaxKb != null || pdfMaxKb != null || passport

    companion object {
        val ACCEPTS = listOf("any", "image", "pdf")
        val BACKGROUNDS = listOf("#CFE6FA", "#FFFFFF", "#E53935", "#1E88E5", "#D9D9D9")
        val FACE_PCTS = listOf(45, 50, 55, 60, 65)
    }
}

@Serializable
data class UploadRules(
    @SerialName("can_edit") val canEdit: Boolean = false,
    val defaults: UploadDefaults = UploadDefaults(),
    val papers: List<PaperRule> = emptyList()
) {
    /** The rule a file for this paper follows: the paper's own values, else the defaults. */
    fun ruleFor(paperId: String?): EffectiveRule {
        val p = papers.firstOrNull { it.id == paperId }
        return EffectiveRule(
            accept = p?.accept ?: "any",
            width = p?.imgWidth,
            height = p?.imgHeight,
            maxSide = defaults.imgMaxSide,
            imgMaxKb = p?.imgMaxKb ?: defaults.imgMaxKb,
            pdfMaxKb = p?.pdfMaxKb ?: defaults.pdfMaxKb,
            passport = p?.passport == true && p.exactSize
        )
    }
}

data class EffectiveRule(
    val accept: String,
    val width: Int?,
    val height: Int?,
    val maxSide: Int,
    val imgMaxKb: Int,
    val pdfMaxKb: Int,
    val passport: Boolean
)

@Serializable
data class LeadFile(
    val id: String,
    val name: String,
    val mime: String,
    @SerialName("size_bytes") val sizeBytes: Long = 0,
    @SerialName("original_bytes") val originalBytes: Long? = null,
    val width: Int? = null,
    val height: Int? = null,
    val path: String,
    @SerialName("paper_id") val paperId: String? = null,
    val paper: String? = null,
    @SerialName("paper_bn") val paperBn: String? = null,
    val by: String? = null,
    @SerialName("created_at") val createdAt: String? = null
) {
    val isPdf: Boolean get() = mime == "application/pdf"
}

@Serializable
data class LeadFiles(
    @SerialName("can_edit") val canEdit: Boolean = false,
    /** `<institution>/<lead>`: where this lead's files go in storage. */
    val folder: String? = null,
    val files: List<LeadFile> = emptyList()
)

@Serializable
data class LeadFileAdded(
    val id: String? = null,
    val over: Boolean = false,
    @SerialName("limit_kb") val limitKb: Int? = null,
    val error: String? = null
)

/** Where a picked file goes before upload. */
enum class FileKind { Image, Pdf, Other }

/** The plan for one picture: the crop box in the source, then the final size. */
data class ImagePlan(val cropX: Int, val cropY: Int, val cropW: Int, val cropH: Int, val width: Int, val height: Int)

object UploadPlan {
    /** JPEG quality, highest first; the app stops at the first one under the limit. */
    val QUALITY_STEPS = listOf(90, 82, 74, 66, 58, 50, 42, 35)

    private val IMAGE_MIMES = setOf("image/jpeg", "image/png", "image/webp", "image/heic", "image/heif", "image/bmp", "image/gif")

    fun kindOf(mime: String?, name: String? = null): FileKind {
        val m = mime?.lowercase()
        val ext = name?.substringAfterLast('.', "")?.lowercase()
        return when {
            m == "application/pdf" || ext == "pdf" -> FileKind.Pdf
            m in IMAGE_MIMES || (m == null && ext in setOf("jpg", "jpeg", "png", "webp", "heic", "heif")) -> FileKind.Image
            else -> FileKind.Other
        }
    }

    /** Null when the kind is allowed, else the error key the server would give. */
    fun acceptError(rule: EffectiveRule, kind: FileKind): String? = when {
        kind == FileKind.Other -> "bad_type"
        rule.accept == "image" && kind != FileKind.Image -> "only_image"
        rule.accept == "pdf" && kind != FileKind.Pdf -> "only_pdf"
        else -> null
    }

    /**
     * Exact size: crop the middle to the target's shape, then scale to W×H.
     * Otherwise keep the whole picture and shrink its longest side to [EffectiveRule.maxSide] (never enlarge).
     */
    fun plan(srcW: Int, srcH: Int, rule: EffectiveRule): ImagePlan {
        require(srcW > 0 && srcH > 0)
        val w = rule.width
        val h = rule.height
        if (w != null && h != null) {
            val target = w.toDouble() / h
            val src = srcW.toDouble() / srcH
            return if (src > target) {
                val cw = (srcH * target).toInt().coerceIn(1, srcW)
                ImagePlan((srcW - cw) / 2, 0, cw, srcH, w, h)
            } else {
                val ch = (srcW / target).toInt().coerceIn(1, srcH)
                ImagePlan(0, (srcH - ch) / 2, srcW, ch, w, h)
            }
        }
        val longest = maxOf(srcW, srcH)
        val scale = if (longest > rule.maxSide) rule.maxSide.toDouble() / longest else 1.0
        return ImagePlan(0, 0, srcW, srcH, (srcW * scale).toInt().coerceAtLeast(1), (srcH * scale).toInt().coerceAtLeast(1))
    }

    /** Power-of-two decode step so the decoded picture is still at least the needed size. */
    fun sampleSize(cropW: Int, cropH: Int, outW: Int, outH: Int): Int {
        var s = 1
        while (cropW / (s * 2) >= outW && cropH / (s * 2) >= outH) s *= 2
        return s
    }

    /** "1.2 MB", "340 KB". */
    fun sizeText(bytes: Long): String = if (bytes >= 1024 * 1024) {
        String.format(java.util.Locale.US, "%.1f MB", bytes / (1024.0 * 1024.0))
    } else {
        "${(bytes + 1023) / 1024} KB"
    }
}
