package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** One level of the institution (§0.13, §1.30 step 2): its type and the preset it took, if any. */
@Serializable
data class InstitutionLevel(
    val key: String,
    val name: String,
    @SerialName("institution_type") val type: String,
    @SerialName("pack_id") val packId: String? = null,
    @SerialName("pack_version") val packVersion: String? = null,
    @SerialName("pack_applied_at") val packAppliedAt: String? = null
)

/** A published preset (`config_packs`). */
@Serializable
data class PackInfo(
    @SerialName("pack_id") val packId: String,
    val version: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String
)

/** `onboarding_get()`: what the type screens need. */
@Serializable
data class TypesState(val levels: List<InstitutionLevel> = emptyList(), val packs: List<PackInfo> = emptyList())

@Serializable
data class PackModule(
    val key: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String,
    val added: Boolean = false
)

@Serializable
data class PackStage(
    val key: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String,
    val kind: String = "open",
    val exists: Boolean = false
)

/** A lead field a preset adds (D286); [exists] when the institution has a field with that key. */
@Serializable
data class PackField(
    val key: String,
    val type: String = "text",
    @SerialName("label_en") val labelEn: String,
    @SerialName("label_bn") val labelBn: String,
    val exists: Boolean = false
)

/** A shared message template a preset adds (D286); [exists] when one with that name is there. */
@Serializable
data class PackTemplate(val name: String, val category: String = "other", val exists: Boolean = false)

/** A starter rule a preset adds as a draft (D286); [exists] when the institution already has it. */
@Serializable
data class PackRule(
    val key: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String,
    val exists: Boolean = false
)

/** `apply_pack(level, pack, preview)`: what a preset adds, or what it just added. */
@Serializable
data class PackPreview(
    @SerialName("pack_id") val packId: String,
    val version: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String,
    val modules: List<PackModule> = emptyList(),
    val stages: List<PackStage> = emptyList(),
    @SerialName("stages_added") val stagesAdded: Int = 0,
    val fields: List<PackField> = emptyList(),
    val templates: List<PackTemplate> = emptyList(),
    val rules: List<PackRule> = emptyList(),
    @SerialName("fields_added") val fieldsAdded: Int = 0,
    @SerialName("templates_added") val templatesAdded: Int = 0,
    @SerialName("rules_added") val rulesAdded: Int = 0,
    @SerialName("already_applied") val alreadyApplied: Boolean = false
) {
    val modulesAdded: Int get() = modules.count { it.added }

    /** Stages the preset would add: open ones the institution does not have (won and lost are never added). */
    val newStages: List<PackStage> get() = stages.filter { !it.exists && it.kind == "open" }
}

/** A level being added in the type screens: the preset is null for "start blank". */
data class LevelDraft(val key: String, val type: String, val name: String, val packId: String?)

object InstitutionTypes {
    /** The cards of §1.30 step 2, in order (`institution_levels.institution_type`). */
    val all = listOf("kg", "primary", "high_school", "college", "polytechnic", "university", "coaching")

    /** The official preset of a type (D37: primary and high school share the school pack). */
    fun packFor(type: String): String = when (type) {
        "primary", "high_school" -> "school"
        else -> type
    }

    /** A level key for a new level of [type]: the type itself, or with a number when taken. */
    fun newKey(type: String, taken: Collection<String>): String {
        if (type !in taken) return type
        var n = 2
        while ("${type}_$n" in taken) n++
        return "${type}_$n"
    }

    /** The newest published version of a preset. */
    fun latest(packs: List<PackInfo>, packId: String): PackInfo? =
        packs.filter { it.packId == packId }.maxWithOrNull { a, b -> versionOrder.compare(a.version, b.version) }

    /** A newer version of the level's preset, when one is published. */
    fun update(level: InstitutionLevel, packs: List<PackInfo>): PackInfo? {
        val id = level.packId ?: return null
        val newest = latest(packs, id) ?: return null
        val current = level.packVersion ?: return newest
        return newest.takeIf { versionOrder.compare(it.version, current) > 0 }
    }

    /** "1.10.0" after "1.9.0". */
    val versionOrder: Comparator<String> = Comparator { a, b ->
        val x = a.split('.').map { it.toIntOrNull() ?: 0 }
        val y = b.split('.').map { it.toIntOrNull() ?: 0 }
        (0 until maxOf(x.size, y.size)).map { (x.getOrElse(it) { 0 }).compareTo(y.getOrElse(it) { 0 }) }.firstOrNull { it != 0 } ?: 0
    }

    /**
     * The body of `onboarding_save_step('types', …)`: every level in order (the server sorts by position),
     * with a preset only on levels that should take one now.
     */
    fun saveBody(levels: List<LevelDraft>): JsonObject = buildJsonObject {
        put(
            "levels",
            buildJsonArray {
                levels.forEach { l ->
                    add(
                        buildJsonObject {
                            put("key", l.key)
                            put("type", l.type)
                            put("name", l.name.trim())
                            if (l.packId != null) put("pack_id", l.packId)
                        }
                    )
                }
            }
        )
    }

    /** Existing levels as drafts that keep their preset as it is (no pack is applied again on save). */
    fun keep(levels: List<InstitutionLevel>): List<LevelDraft> = levels.map { LevelDraft(it.key, it.type, it.name, null) }
}
