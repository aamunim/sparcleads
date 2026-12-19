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
