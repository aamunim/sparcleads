package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One channel's agreement on the Consent card (`consent_get().status`, §1.25.7, D275). */
@Serializable
data class ConsentState(val status: String = "unknown", val method: String? = null, val at: String? = null) {
    val stopped: Boolean get() = status == "opted_out" || status == "opted_out_all"
}

/** One line of the consent history, newest first. */
@Serializable
data class ConsentEvent(
    val channel: String,
    val action: String,
    val method: String,
    val applied: Boolean = true,
    val note: String? = null,
    val by: String? = null,
    val at: String? = null
)

/** `consent_get(kind, value)`: status per channel and the history of a number or email. */
@Serializable
data class ConsentInfo(
    @SerialName("contact_point_id") val contactPointId: String? = null,
    val status: Map<String, ConsentState> = emptyMap(),
    val history: List<ConsentEvent> = emptyList()
) {
    fun of(channel: String): ConsentState = status[channel] ?: ConsentState()

    companion object {
        /** Channels a number can carry; an email carries email only. */
        val PHONE_CHANNELS = listOf("sms", "whatsapp", "call")
        val EMAIL_CHANNELS = listOf("email")
        val ACTIONS = listOf("opt_out", "opt_in", "opt_out_all")
        val METHODS = listOf("staff_verbal", "staff_written")

        fun channelsFor(kind: String) = if (kind == "email") EMAIL_CHANNELS else PHONE_CHANNELS

        /**
         * What the sheet sends: a stop of everything covers every channel of the kind; a note is
         * needed when an agreement would lift a stop (the server checks it too).
         */
        fun problem(kind: String, action: String, channels: Set<String>, method: String, note: String, current: ConsentInfo?): String? {
            val chosen = if (action == "opt_out_all") channelsFor(kind).toSet() else channels
            if (chosen.isEmpty()) return "channels"
            if (action == "opt_in" && current != null && chosen.any { current.of(it).stopped }) {
                if (method != "staff_written" || note.isBlank()) return "note"
            }
            return null
        }
    }
}

/** The newest published agreement text of a public form (`consent_texts`). */
@Serializable
data class ConsentText(
    val id: String,
    @SerialName("form_key") val formKey: String,
    val version: Int,
    @SerialName("text_en") val textEn: String,
    @SerialName("text_bn") val textBn: String,
    val channels: List<String> = emptyList()
)
