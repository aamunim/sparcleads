package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive

/** `institution_profile()` (D228). */
@Serializable
data class InstitutionProfile(
    val name: String = "",
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("short_name") val shortName: String? = null,
    val phone: String? = null,
    val email: String? = null,
    val address: String? = null,
    val district: String? = null,
    val website: String? = null,
    @SerialName("receipt_name") val receiptName: String? = null,
    @SerialName("time_zone") val timeZone: String = "Asia/Dhaka",
    @SerialName("can_edit") val canEdit: Boolean = false,
    @SerialName("can_brand") val canBrand: Boolean = false
)

/** A row of `branches_list()`. */
@Serializable
data class Branch(
    val id: String,
    val name: String,
    val code: String? = null,
    val active: Boolean = true,
    val leads: Int = 0,
    val teams: Int = 0
)

/** One word of `get_terms()`: the built-in text merged with this institution's override. */
@Serializable
data class TermValue(val en: String, @SerialName("en_plural") val enPlural: String? = null, val bn: String, val overridden: Boolean = false)

/** A row of `get_modules()`. */
@Serializable
data class ModuleRow(
    val key: String,
    @SerialName("name_en") val nameEn: String,
    @SerialName("name_bn") val nameBn: String,
    val core: Boolean = false,
    val on: Boolean = false,
    @SerialName("plan_allowed") val planAllowed: Boolean = true,
    @SerialName("depends_on") val dependsOn: List<String> = emptyList()
) {
    fun name(bangla: Boolean) = if (bangla) nameBn else nameEn
}

object InstitutionRules {
    /** The quick-screen words (§1.13), grouped as the server's `terminology_keys`. */
    val termGroups = listOf(
        "people" to listOf("term.lead", "term.applicant", "term.student", "term.guardian", "term.counsellor"),
        "structure" to listOf("term.course", "term.batch", "term.section", "term.branch", "term.roll"),
        "pipeline" to listOf("term.stage", "term.not_now"),
        "money" to listOf("term.admission")
    )

    /** The 64 districts (§1.30.4), English names as stored. */
    val districts = listOf(
        "Bagerhat", "Bandarban", "Barguna", "Barishal", "Bhola", "Bogura", "Brahmanbaria", "Chandpur", "Chapai Nawabganj",
        "Chattogram", "Chuadanga", "Cox's Bazar", "Cumilla", "Dhaka", "Dinajpur", "Faridpur", "Feni", "Gaibandha", "Gazipur",
        "Gopalganj", "Habiganj", "Jamalpur", "Jashore", "Jhalokathi", "Jhenaidah", "Joypurhat", "Khagrachhari", "Khulna",
        "Kishoreganj", "Kurigram", "Kushtia", "Lakshmipur", "Lalmonirhat", "Madaripur", "Magura", "Manikganj", "Meherpur",
        "Moulvibazar", "Munshiganj", "Mymensingh", "Naogaon", "Narail", "Narayanganj", "Narsingdi", "Natore", "Netrokona",
        "Nilphamari", "Noakhali", "Pabna", "Panchagarh", "Patuakhali", "Pirojpur", "Rajbari", "Rajshahi", "Rangamati",
        "Rangpur", "Satkhira", "Shariatpur", "Sherpur", "Sirajganj", "Sunamganj", "Sylhet", "Tangail", "Thakurgaon"
    )

    /** The 8 brand swatches (§1.30.4); the first is the default. */
    val swatches = listOf("#1D3FA8", "#0F766E", "#7C3AED", "#B42318", "#C2410C", "#15803D", "#0369A1", "#1B1F2A")

    private val bnDigits = "০১২৩৪৫৬৭৮৯"

    /** Bangla digits to ASCII, other characters dropped. */
    fun digits(s: String): String = s.map { c -> bnDigits.indexOf(c).takeIf { it >= 0 }?.let { '0' + it } ?: c }
        .filter { it.isDigit() }.joinToString("")

    /** What is wrong with the profile before saving, as a key the screen turns into words; null when it can be saved. */
    fun profileProblem(p: InstitutionProfile): String? {
        val phone = digits(p.phone.orEmpty()).let { if (it.startsWith("880")) "0" + it.drop(3) else it }
        return when {
            p.name.trim().length !in 2..120 -> "name"
            !Regex("^(01[3-9][0-9]{8}|0[2-9][0-9]{6,9})$").matches(phone) -> "phone"
            !p.email.isNullOrBlank() && !Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$").matches(p.email.trim()) -> "email"
            (p.shortName?.trim()?.length ?: 0) > 20 -> "short"
            !p.website.isNullOrBlank() && !p.website.trim().contains('.') -> "website"
            else -> null
        }
    }

    /** A branch code as saved: capitals, at most 12 of A-Z, 0-9 and "-"; null when it is not one. */
    fun branchCode(s: String): String? = s.trim().uppercase().takeIf { it.isEmpty() || Regex("^[A-Z0-9-]{1,12}$").matches(it) }

    fun hexOk(s: String) = Regex("^#[0-9A-Fa-f]{6}$").matches(s.trim())

    /** A module may be switched on only when what it needs is on (§1.14). */
    fun blockedBy(m: ModuleRow, all: List<ModuleRow>): List<ModuleRow> = m.dependsOn.mapNotNull { k ->
        all.firstOrNull {
            it.key == k &&
                !it.on
        }
    }

    /** Modules that need this one and are on: turn those off first. */
    fun neededBy(m: ModuleRow, all: List<ModuleRow>): List<ModuleRow> = all.filter { m.key in it.dependsOn && it.on }
}

/** The `branding` setting (§1.19): only the fields the app edits; the rest are kept as they are. */
data class BrandingForm(
    val shortName: String = "",
    val loginTitle: String = "",
    val loginNote: String = "",
    val color: String = InstitutionRules.swatches.first(),
    val logoPath: String? = null,
    val homeGreeting: Boolean = true
) {
    /** Merges into the stored value: empty texts are removed so the built-in words show. */
    fun into(base: JsonObject): JsonObject {
        val m = base.toMutableMap()
        fun text(k: String, v: String) {
            if (v.isBlank()) m.remove(k) else m[k] = JsonPrimitive(v.trim())
        }
        text("short_name", shortName)
        text("login_title", loginTitle)
        text("login_note", loginNote)
        m["hero_color"] = JsonPrimitive(color.uppercase())
        m["accent_color"] = JsonPrimitive(color.uppercase())
        if (logoPath == null) m.remove("logo_path") else m["logo_path"] = JsonPrimitive(logoPath)
        m["home_greeting"] = JsonPrimitive(homeGreeting)
        return JsonObject(m)
    }

    companion object {
        fun from(o: JsonObject?) = BrandingForm(
            shortName = o.str("short_name"),
            loginTitle = o.str("login_title"),
            loginNote = o.str("login_note"),
            color = o.str("hero_color").ifBlank { o.str("accent_color") }.ifBlank { InstitutionRules.swatches.first() },
            logoPath = o.str("logo_path").ifBlank { null },
            homeGreeting = o?.get("home_greeting")?.jsonPrimitive?.booleanOrNull ?: true
        )
    }
}

/** The `security_policy` setting (§1.26.2). Parts this form does not show (integrity) are kept untouched. */
data class SecurityForm(
    val mode: String = "optional",
    val roles: List<String> = listOf("owner", "admin"),
    val graceDays: Int = 7,
    val askOnNewDevice: Boolean = true,
    val byAuthenticator: Boolean = true,
    val byEmail: Boolean = true,
    val bySms: Boolean = false,
    /** Members may sign in with a code to their mobile instead of a password (D313). */
    val smsSignIn: Boolean = false,
    val appLockMode: String = "optional",
    val appLockMaxMin: Int = 15,
    val absoluteDays: Int = 30,
    val idleDays: Int = 0,
    val minLength: Int = 8,
    val blockCommon: Boolean = true,
    val noReuseLast: Int = 0,
    val expiryDays: Int = 0,
    val lockAfter: Int = 5,
    val lockMinutes: Int = 15,
    val blockScreenshots: Boolean = false
) {
    fun into(base: JsonObject): JsonObject {
        fun part(k: String, vararg kv: Pair<String, JsonElement>) = JsonObject((base[k] as? JsonObject).orEmpty() + kv)
        return JsonObject(
            base + mapOf(
                "two_step" to part(
                    "two_step",
                    "mode" to JsonPrimitive(mode),
                    "roles" to JsonArray(roles.distinct().map { JsonPrimitive(it) }),
                    "grace_days" to JsonPrimitive(graceDays),
                    "ask_on_new_device" to JsonPrimitive(askOnNewDevice),
                    "methods" to JsonObject(
                        mapOf(
                            "authenticator" to JsonPrimitive(byAuthenticator),
                            "email" to JsonPrimitive(byEmail),
                            "sms" to JsonPrimitive(bySms)
                        )
                    )
                ),
                "app_lock" to part("app_lock", "mode" to JsonPrimitive(appLockMode), "max_timeout_min" to JsonPrimitive(appLockMaxMin)),
                "sessions" to part("sessions", "absolute_days" to JsonPrimitive(absoluteDays), "idle_days" to JsonPrimitive(idleDays)),
                "passwords" to part(
                    "passwords",
                    "min_length" to JsonPrimitive(minLength),
                    "block_common" to JsonPrimitive(blockCommon),
                    "no_reuse_last" to JsonPrimitive(noReuseLast),
                    "expiry_days" to JsonPrimitive(expiryDays)
                ),
                "failed_sign_ins" to part(
                    "failed_sign_ins",
                    "lock_after" to JsonPrimitive(lockAfter),
                    "lock_minutes" to JsonPrimitive(lockMinutes)
                ),
                "sms_sign_in" to JsonPrimitive(smsSignIn),
                "screen_protection" to part("screen_protection", "block_screenshots" to JsonPrimitive(blockScreenshots))
            )
        )
    }

    companion object {
        val modes = listOf("off", "optional", "required_some_roles", "required_everyone")
        val graceChoices = listOf(0, 3, 7, 14)
        val absoluteChoices = listOf(7, 30, 90)
        val idleChoices = listOf(0, 7, 14)
        val lockMinuteChoices = listOf(15, 30, 60)
        val reuseChoices = listOf(0, 3, 5, 10)
        val expiryChoices = listOf(0, 90, 180)

        fun from(o: JsonObject?): SecurityForm {
            val d = SecurityForm()
            val two = o?.get("two_step") as? JsonObject
            val ses = o?.get("sessions") as? JsonObject
            val pw = o?.get("passwords") as? JsonObject
            val fail = o?.get("failed_sign_ins") as? JsonObject
            val scr = o?.get("screen_protection") as? JsonObject
            val ways = two?.get("methods") as? JsonObject
            val lock = o?.get("app_lock") as? JsonObject
            return SecurityForm(
                mode = two.str("mode").ifBlank { d.mode },
                roles = (two?.get("roles") as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull } ?: d.roles,
                graceDays = two.int("grace_days") ?: d.graceDays,
                askOnNewDevice = two?.get("ask_on_new_device")?.jsonPrimitive?.booleanOrNull ?: d.askOnNewDevice,
                byAuthenticator = ways?.get("authenticator")?.jsonPrimitive?.booleanOrNull ?: d.byAuthenticator,
                byEmail = ways?.get("email")?.jsonPrimitive?.booleanOrNull ?: d.byEmail,
                bySms = ways?.get("sms")?.jsonPrimitive?.booleanOrNull ?: d.bySms,
                smsSignIn = o?.get("sms_sign_in")?.jsonPrimitive?.booleanOrNull ?: d.smsSignIn,
                appLockMode = lock.str("mode").ifBlank { d.appLockMode },
                appLockMaxMin = lock.int("max_timeout_min") ?: d.appLockMaxMin,
                absoluteDays = ses.int("absolute_days") ?: d.absoluteDays,
                idleDays = ses.int("idle_days") ?: d.idleDays,
                minLength = pw.int("min_length") ?: d.minLength,
                blockCommon = pw?.get("block_common")?.jsonPrimitive?.booleanOrNull ?: d.blockCommon,
                noReuseLast = pw.int("no_reuse_last") ?: d.noReuseLast,
                expiryDays = pw.int("expiry_days") ?: d.expiryDays,
                lockAfter = fail.int("lock_after") ?: d.lockAfter,
                lockMinutes = fail.int("lock_minutes") ?: d.lockMinutes,
                blockScreenshots = scr?.get("block_screenshots")?.jsonPrimitive?.booleanOrNull ?: d.blockScreenshots
            )
        }
    }
}

private fun JsonObject?.str(k: String): String = (this?.get(k) as? JsonPrimitive)?.contentOrNull.orEmpty()

private fun JsonObject?.int(k: String): Int? = (this?.get(k) as? JsonPrimitive)?.intOrNull
