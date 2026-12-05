package com.sparcleads.atracker.core.model

import java.net.URLEncoder
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** A message template (§5.1). */
@Serializable
data class MessageTemplate(
    val id: String,
    val name: String,
    val body: String,
    val lang: String = "bn",
    val channels: List<String> = listOf("whatsapp", "sms"),
    val category: String = "other",
    @SerialName("course_ids") val courseIds: List<String> = emptyList(),
    @SerialName("is_shared") val isShared: Boolean = false,
    val mine: Boolean = false,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("use_count") val useCount: Int = 0,
    val version: Int = 1,
    val subject: String? = null
)

/** `templates_list`: the templates plus what the app needs to know about the settings. */
@Serializable
data class TemplateList(
    val enabled: Boolean = true,
    val tap: String = "sheet",
    @SerialName("can_use") val canUse: Boolean = false,
    @SerialName("can_manage") val canManage: Boolean = false,
    val settings: JsonObject? = null,
    val templates: List<MessageTemplate> = emptyList()
)

@Serializable
data class ContextLead(
    val id: String,
    val name: String,
    val phone: String? = null,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    @SerialName("whatsapp_username") val whatsappUsername: String? = null
)

@Serializable
data class TemplateValues(
    val name: String? = null,
    @SerialName("first_name") val firstName: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("visit_at") val visitAt: String? = null,
    @SerialName("next_call_at") val nextCallAt: String? = null,
    @SerialName("my_name") val myName: String? = null,
    @SerialName("my_phone") val myPhone: String? = null,
    val institute: String? = null,
    val address: String? = null,
    @SerialName("map_link") val mapLink: String? = null,
    @SerialName("office_phone") val officePhone: String? = null,
    @SerialName("time_zone") val timeZone: String? = null,
    val batch: String? = null,
    @SerialName("batch_start") val batchStart: String? = null,
    @SerialName("fee_items") val feeItems: List<FeeLine> = emptyList(),
    @SerialName("full_fee") val fullFee: Double? = null,
    val discount: Double? = null,
    @SerialName("final_fee") val finalFee: Double? = null,
    val paid: Double? = null,
    @SerialName("fee_due") val feeDue: Double? = null,
    @SerialName("papers_missing") val papersMissing: List<String> = emptyList(),
    @SerialName("papers_missing_en") val papersMissingEn: List<String> = emptyList(),
    @SerialName("student_id") val studentId: String? = null,
    val section: String? = null
)

/** One line of the fee list for {fee}. */
@Serializable
data class FeeLine(val name: String = "", val amount: Double = 0.0)

@Serializable
data class ConsentGate(val allow: Boolean = true, val reason: String? = null)

@Serializable
data class TemplateContext(
    val lead: ContextLead,
    val values: TemplateValues = TemplateValues(),
    val consent: Map<String, ConsentGate> = emptyMap()
)

/** A team member with a WhatsApp number ("💬 Send to X"). */
@Serializable
data class SharePerson(@SerialName("user_id") val userId: String, val name: String, val whatsapp: String)

/** The share fields of one lead (`lead_share_info`). */
@Serializable
data class ShareLead(
    val id: String,
    val name: String,
    val phones: List<String> = emptyList(),
    val whatsapp: String? = null,
    @SerialName("whatsapp_username") val whatsappUsername: String? = null,
    val course: String? = null,
    val stage: String? = null,
    @SerialName("stage_bn") val stageBn: String? = null,
    val source: String? = null,
    val area: String? = null,
    val guardian: String? = null,
    @SerialName("next_call_at") val nextCallAt: String? = null,
    @SerialName("last_note") val lastNote: String? = null,
    @SerialName("assigned_to") val assignedTo: String? = null
)

/** Dates and numbers the way a message shows them, in English or Bangla. */
object MessageDates {
    private val monthsEn = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")
    private val monthsBn = listOf(
        "জানুয়ারি", "ফেব্রুয়ারি", "মার্চ", "এপ্রিল", "মে", "জুন", "জুলাই", "আগস্ট", "সেপ্টেম্বর", "অক্টোবর", "নভেম্বর", "ডিসেম্বর"
    )

    fun bnDigits(s: String): String = s.map { if (it in '0'..'9') '০' + (it - '0') else it }.joinToString("")

    fun day(d: LocalDate, bangla: Boolean): String = if (bangla) {
        bnDigits("${d.dayOfMonth}") + " " + monthsBn[d.monthValue - 1] + " " + bnDigits("${d.year}")
    } else {
        "${d.dayOfMonth} ${monthsEn[d.monthValue - 1]} ${d.year}"
    }

    /** "5 Jan 2027, 3:40 PM" / "৫ জানুয়ারি ২০২৭, বিকাল ৩:৪০". */
    fun dateTime(iso: String?, zone: ZoneId, bangla: Boolean): String? {
        val t = iso?.let { runCatching { OffsetDateTime.parse(it).toInstant() }.getOrNull() } ?: return null
        val z = t.atZone(zone)
        val h12 = (z.hour + 11) % 12 + 1
        val mm = z.minute.toString().padStart(2, '0')
        return if (bangla) {
            val part = when (z.hour) {
                in 4..11 -> "সকাল"
                in 12..15 -> "দুপুর"
                in 16..17 -> "বিকাল"
                in 18..19 -> "সন্ধ্যা"
                else -> "রাত"
            }
            day(z.toLocalDate(), true) + ", " + part + " " + bnDigits("$h12:$mm")
        } else {
            day(z.toLocalDate(), false) + ", $h12:$mm " + if (z.hour < 12) "AM" else "PM"
        }
    }
}

/** Filling a template (§7.3 fillTemplate). */
object TemplateFill {
    /** Every detail the editor offers; `institution_name` and `counsellor_name` are aliases. */
    val KEYS = listOf(
        "first_name", "name", "course", "batch", "batch_start", "fee", "full_fee", "discount", "final_fee", "paid", "fee_due",
        "visit_time", "next_call", "papers_missing", "student_id", "section", "my_name", "my_phone",
        "institute", "address", "map_link", "office_phone", "today"
    )
    private val ALIASES = mapOf("institution_name" to "institute", "counsellor_name" to "my_name")

    data class Filled(val text: String, val missing: List<String>)

    fun values(ctx: TemplateContext, bangla: Boolean, today: LocalDate): Map<String, String?> {
        val v = ctx.values
        val zone = runCatching { ZoneId.of(v.timeZone ?: "Asia/Dhaka") }.getOrDefault(ZoneId.of("Asia/Dhaka"))
        return mapOf(
            "name" to v.name,
            "first_name" to v.firstName,
            "course" to if (bangla) v.courseBn ?: v.course else v.course,
            "visit_time" to MessageDates.dateTime(v.visitAt, zone, bangla),
            "next_call" to MessageDates.dateTime(v.nextCallAt, zone, bangla),
            "batch" to v.batch,
            "batch_start" to v.batchStart?.let { d -> runCatching { MessageDates.day(LocalDate.parse(d), bangla) }.getOrNull() },
            "fee" to feeList(v.feeItems, bangla),
            "full_fee" to v.fullFee?.let { taka(it, bangla) },
            "discount" to v.discount?.takeIf { it > 0 }?.let { taka(it, bangla) },
            "final_fee" to v.finalFee?.let { taka(it, bangla) },
            "paid" to v.paid?.let { taka(it, bangla) },
            "fee_due" to v.feeDue?.let { taka(it, bangla) },
            "papers_missing" to (if (bangla) v.papersMissing else v.papersMissingEn).takeIf { it.isNotEmpty() }
                ?.joinToString("\n") { "• $it" },
            "student_id" to v.studentId,
            "section" to v.section,
            "my_name" to v.myName,
            "my_phone" to v.myPhone,
            "institute" to v.institute,
            "address" to v.address,
            "map_link" to v.mapLink,
            "office_phone" to v.officePhone,
            "today" to MessageDates.day(today, bangla)
        )
    }

    /** "৳5,000" (Bangla digits in Bangla). */
    fun taka(v: Double, bangla: Boolean): String = "৳" + DocumentText.money(v).let { if (bangla) MessageDates.bnDigits(it) else it }

    /** "• Admission: ৳5,000" lines, then the total when there is more than one line. */
    fun feeList(items: List<FeeLine>, bangla: Boolean): String? {
        if (items.isEmpty()) return null
        val lines = items.map { "• ${it.name}: ${taka(it.amount, bangla)}" }
        return if (items.size > 1) {
            (lines + ((if (bangla) "মোট: " else "Total: ") + taka(items.sumOf { it.amount }, bangla))).joinToString("\n")
        } else {
            lines.single()
        }
    }

    /**
     * Unknown `{x}` stay as typed; known ones with no value become empty and are listed in
     * [Filled.missing]; three or more newlines become two; the text is trimmed.
     */
    fun fill(body: String, values: Map<String, String?>): Filled {
        val missing = linkedSetOf<String>()
        val text = Regex("\\{([a-z_]+)\\}").replace(body) { m ->
            val raw = m.groupValues[1]
            val key = ALIASES[raw] ?: raw
            if (key !in KEYS) {
                m.value
            } else {
                val value = values[key]?.takeIf { it.isNotBlank() }
                if (value == null) missing += key
                value ?: ""
            }
        }
        return Filled(text.replace(Regex("\n{3,}"), "\n\n").trim(), missing.toList())
    }

    /** The editor's checks: an open brace is an error; an unknown detail only a warning. */
    fun openBrace(body: String): String? = Regex("\\{[a-z_]*(?![a-z_}])").find(body)?.value

    fun unknown(body: String): List<String> = Regex("\\{([a-z_]+)\\}").findAll(body).map { it.groupValues[1] }
        .filter { it !in KEYS && it !in ALIASES }.distinct().toList()
}

/** WhatsApp numbers and links (§2.41 §6.1). */
object WhatsAppLink {
    /** `01…` → `8801…`; `+…` → without the plus. */
    fun digits(number: String?): String? {
        val n = number?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return when {
            n.startsWith("+") -> n.drop(1).filter { it.isDigit() }
            n.startsWith("0") -> "88" + n.filter { it.isDigit() }
            else -> n.filter { it.isDigit() }
        }.takeIf { it.length >= 8 }
    }

    fun encode(text: String): String = URLEncoder.encode(text, "UTF-8").replace("+", "%20")

    /** `https://wa.me/<d>?text=…`, or null when the encoded text is 2,000 characters or more. */
    fun waMe(digits: String, text: String?): String? {
        if (text.isNullOrEmpty()) return "https://wa.me/$digits"
        val enc = encode(text)
        return if (enc.length < 2000) "https://wa.me/$digits?text=$enc" else null
    }
}

/** The share message (§2.20.1). */
object ShareFormat {
    enum class Field(val key: String, val en: String, val bn: String) {
        NAME("name", "Name", "নাম"),
        PHONE("phone", "Phone", "ফোন"),
        WHATSAPP("whatsapp", "WhatsApp", "হোয়াটসঅ্যাপ"),
        COURSE("course", "Course", "কোর্স"),
        STAGE("stage", "Stage", "ধাপ"),
        SOURCE("source", "Source", "উৎস"),
        AREA("area", "Area", "এলাকা"),
        GUARDIAN("guardian", "Guardian", "অভিভাবক"),
        NEXT_CALL("next_call", "Next call", "পরের কল"),
        LAST_NOTE("last_note", "Last note", "শেষ নোট"),
        ASSIGNED("assigned", "Assigned to", "দায়িত্বে");

        companion object {
            val DEFAULTS = setOf(NAME, PHONE, WHATSAPP, COURSE, STAGE, NEXT_CALL)
            fun of(key: String) = entries.firstOrNull { it.key == key }
        }
    }

    private fun lines(l: ShareLead, fields: Set<Field>, bangla: Boolean, zone: ZoneId): List<String> {
        fun label(f: Field) = "*" + (if (bangla) f.bn else f.en) + ":* "
        val out = mutableListOf<String>()
        for (f in Field.entries) {
            if (f !in fields || f == Field.NAME) continue
            val value = when (f) {
                Field.PHONE -> l.phones.distinct().joinToString(", ").ifEmpty { null }
                Field.WHATSAPP -> l.whatsapp ?: l.whatsappUsername?.let { "@$it" }
                Field.COURSE -> l.course
                Field.STAGE -> if (bangla) l.stageBn ?: l.stage else l.stage
                Field.SOURCE -> l.source
                Field.AREA -> l.area
                Field.GUARDIAN -> l.guardian
                Field.NEXT_CALL -> MessageDates.dateTime(l.nextCallAt, zone, bangla)
                Field.LAST_NOTE -> l.lastNote?.replace(Regex("\\s+"), " ")?.take(200)
                Field.ASSIGNED -> l.assignedTo
                Field.NAME -> null
            }
            if (!value.isNullOrBlank()) out += label(f) + value
        }
        return out
    }

    /**
     * One lead: `*Name*` then its lines. Several: `*N leads*` / `*Nটি লিড*`, then numbered blocks
     * separated by blank lines. An optional heading goes first, and an optional note last in quotes.
     */
    fun build(
        leads: List<ShareLead>,
        fields: Set<Field>,
        bangla: Boolean,
        heading: String? = null,
        note: String? = null,
        zone: ZoneId = ZoneId.of("Asia/Dhaka")
    ): String {
        val parts = mutableListOf<String>()
        heading?.trim()?.takeIf { it.isNotEmpty() }?.let { parts += "*$it*" }
        if (leads.size == 1) {
            val l = leads[0]
            parts += (listOf("*${l.name}*") + lines(l, fields, bangla, zone)).joinToString("\n")
        } else if (leads.size > 1) {
            parts += if (bangla) "*" + MessageDates.bnDigits("${leads.size}") + "টি লিড*" else "*${leads.size} leads*"
            leads.forEachIndexed { i, l ->
                val n = if (bangla) MessageDates.bnDigits("${i + 1}") else "${i + 1}"
                parts += (listOf("*$n. ${l.name}*") + lines(l, fields, bangla, zone)).joinToString("\n")
            }
        }
        note?.trim()?.takeIf { it.isNotEmpty() }?.let { parts += "\"$it\"" }
        return parts.joinToString("\n\n")
    }
}

/** A row of the WhatsApp calls screen (§2.41 6.3). */
@Serializable
data class WaRow(
    val id: String,
    val at: String,
    @SerialName("lead_id") val leadId: String,
    val lead: String,
    val contact: String? = null,
    val user: String? = null,
    val direction: String = "outgoing",
    val media: String? = null,
    val outcome: String = "message",
    @SerialName("duration_sec") val durationSec: Int? = null,
    val notes: String? = null,
    @SerialName("can_delete") val canDelete: Boolean = false
)

@Serializable
data class WaSummary(val calls: Int = 0, val connected: Int = 0, val messages: Int = 0)

@Serializable
data class WaLog(val rows: List<WaRow> = emptyList(), val summary: WaSummary = WaSummary())

@Serializable
data class WaTotals(
    val calls: Int = 0,
    val outgoing: Int = 0,
    val incoming: Int = 0,
    val video: Int = 0,
    val connected: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    val missed: Int = 0,
    @SerialName("messages_sent") val messagesSent: Int = 0,
    @SerialName("messages_received") val messagesReceived: Int = 0,
    val leads: Int = 0
)

@Serializable
data class WaPerson(
    @SerialName("user_id") val userId: String,
    @SerialName("full_name") val fullName: String? = null,
    val calls: Int = 0,
    val connected: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    val messages: Int = 0,
    val leads: Int = 0
)

@Serializable
data class WaReport(
    val totals: WaTotals = WaTotals(),
    val people: List<WaPerson> = emptyList(),
    @SerialName("sees_others") val seesOthers: Boolean = false
)

/** The template report (`template_report`, §5.1 7.6). */
@Serializable
data class TemplateTotals(
    val sent: Int = 0,
    val whatsapp: Int = 0,
    val sms: Int = 0,
    val leads: Int = 0,
    val edited: Int = 0,
    val replied: Int = 0,
    val moved: Int = 0,
    val admitted: Int = 0
)

@Serializable
data class TemplateUse(
    @SerialName("template_id") val templateId: String,
    val name: String = "",
    val personal: Boolean = false,
    val sent: Int = 0,
    val leads: Int = 0,
    val edited: Int = 0,
    val replied: Int = 0,
    val moved: Int = 0,
    val admitted: Int = 0
)

@Serializable
data class TemplatePersonUse(
    @SerialName("user_id") val userId: String,
    @SerialName("full_name") val fullName: String? = null,
    val sent: Int = 0,
    val top: String? = null
)

@Serializable
data class TemplateUnused(@SerialName("template_id") val templateId: String, val name: String = "")

@Serializable
data class TemplateReport(
    val totals: TemplateTotals = TemplateTotals(),
    val templates: List<TemplateUse> = emptyList(),
    val people: List<TemplatePersonUse> = emptyList(),
    val unused: List<TemplateUnused> = emptyList()
)
