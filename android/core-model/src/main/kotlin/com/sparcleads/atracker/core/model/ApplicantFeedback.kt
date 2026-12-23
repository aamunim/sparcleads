package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

// Settings → Applicant feedback (§2.59 D, decisions D241).

/** `app_settings.applicant_feedback`. Unknown values fall back to the defaults. */
data class ApplicantFeedbackConfig(
    val enabled: Boolean = false,
    val askAfter: List<String> = listOf("visit", "counselling"),
    val delay: String = "3h",
    val channel: String = SMS,
    val messageEn: String = DEFAULT_MESSAGE_EN,
    val messageBn: String = DEFAULT_MESSAGE_BN,
    val questionEn: String = DEFAULT_QUESTION_EN,
    val questionBn: String = DEFAULT_QUESTION_BN,
    val testMessageEn: String = DEFAULT_TEST_MESSAGE_EN,
    val testMessageBn: String = DEFAULT_TEST_MESSAGE_BN,
    val testQuestionEn: String = DEFAULT_TEST_QUESTION_EN,
    val testQuestionBn: String = DEFAULT_TEST_QUESTION_BN,
    val askComment: Boolean = true,
    val lowAlert: Int = 2,
    val capDays: Int = 30
) {
    enum class Problem { NO_LINK, MESSAGE_LONG, QUESTION_EMPTY, QUESTION_LONG, NO_ASK }

    val afterVisit get() = VISIT in askAfter
    val afterTest get() = TEST in askAfter
    val bySms get() = channel != EMAIL
    val byEmail get() = channel != SMS

    fun withVisit(on: Boolean) = withKind(VISIT, on)

    fun withTest(on: Boolean) = withKind(TEST, on)

    private fun withKind(kind: String, on: Boolean) = copy(askAfter = if (on) (askAfter + kind).distinct() else askAfter - kind)

    private val messages get() = listOf(messageEn, messageBn, testMessageEn, testMessageBn)
    private val questions get() = listOf(questionEn, questionBn, testQuestionEn, testQuestionBn)

    /** The first thing that stops a save, checked as the server checks it. */
    fun problem(): Problem? = when {
        messages.any { LINK !in it } -> Problem.NO_LINK
        messages.any { it.length > MESSAGE_MAX } -> Problem.MESSAGE_LONG
        questions.any { it.isBlank() } -> Problem.QUESTION_EMPTY
        questions.any { it.length > QUESTION_MAX } -> Problem.QUESTION_LONG
        enabled && askAfter.isEmpty() -> Problem.NO_ASK
        else -> null
    }

    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "enabled" to JsonPrimitive(enabled),
            "ask_after" to JsonArray(askAfter.map { JsonPrimitive(it) }),
            "delay" to JsonPrimitive(delay),
            "channel" to JsonPrimitive(channel),
            "message_en" to JsonPrimitive(messageEn.trim()),
            "message_bn" to JsonPrimitive(messageBn.trim()),
            "question_en" to JsonPrimitive(questionEn.trim()),
            "question_bn" to JsonPrimitive(questionBn.trim()),
            "test_message_en" to JsonPrimitive(testMessageEn.trim()),
            "test_message_bn" to JsonPrimitive(testMessageBn.trim()),
            "test_question_en" to JsonPrimitive(testQuestionEn.trim()),
            "test_question_bn" to JsonPrimitive(testQuestionBn.trim()),
            "ask_comment" to JsonPrimitive(askComment),
            "low_alert" to JsonPrimitive(lowAlert),
            "cap_days" to JsonPrimitive(capDays)
        )
    )

    companion object {
        const val LINK = "{feedback_link}"
        const val VISIT = "visit"
        const val TEST = "test"
        const val SMS = "sms"
        const val EMAIL = "email"

        /** By email, or by SMS to a lead without a working email address. */
        const val EMAIL_SMS = "email_sms"
        val CHANNELS = listOf(SMS, EMAIL, EMAIL_SMS)
        const val MESSAGE_MAX = 300
        const val QUESTION_MAX = 120
        val KINDS = listOf("visit", "counselling", "tour", "test")
        val DELAYS = listOf("1h", "3h", "next_morning")
        val LOW_ALERTS = listOf(2, 1, 0)
        val CAPS = listOf(7, 14, 30, 60, 90)
        const val DEFAULT_MESSAGE_EN = "Thank you for visiting {institution_name}. Please tell us how it went: {feedback_link}"
        const val DEFAULT_MESSAGE_BN = "{institution_name}-এ আসার জন্য ধন্যবাদ। আপনার অভিজ্ঞতা জানান: {feedback_link}"
        const val DEFAULT_QUESTION_EN = "How was your visit to {institution_name}?"
        const val DEFAULT_QUESTION_BN = "{institution_name}-এ আপনার ভিজিট কেমন ছিল?"

        const val DEFAULT_TEST_MESSAGE_EN =
            "Thank you for sitting the admission test at {institution_name}. Please tell us how it went: {feedback_link}"
        const val DEFAULT_TEST_MESSAGE_BN =
            "{institution_name}-এর ভর্তি পরীক্ষায় অংশ নেওয়ার জন্য ধন্যবাদ। আপনার অভিজ্ঞতা জানান: {feedback_link}"
        const val DEFAULT_TEST_QUESTION_EN = "How was the admission test at {institution_name}?"
        const val DEFAULT_TEST_QUESTION_BN = "{institution_name}-এর ভর্তি পরীক্ষার ব্যবস্থা কেমন ছিল?"

        private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }

        fun from(o: JsonObject): ApplicantFeedbackConfig {
            val d = ApplicantFeedbackConfig()
            return ApplicantFeedbackConfig(
                enabled = (o["enabled"] as? JsonPrimitive)?.booleanOrNull ?: d.enabled,
                askAfter = (o["ask_after"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
                    ?.filter { it in KINDS }?.distinct() ?: d.askAfter,
                delay = o.text("delay")?.takeIf { it in DELAYS } ?: d.delay,
                channel = o.text("channel")?.takeIf { it in CHANNELS } ?: d.channel,
                messageEn = o.text("message_en") ?: d.messageEn,
                messageBn = o.text("message_bn") ?: d.messageBn,
                questionEn = o.text("question_en") ?: d.questionEn,
                questionBn = o.text("question_bn") ?: d.questionBn,
                testMessageEn = o.text("test_message_en") ?: d.testMessageEn,
                testMessageBn = o.text("test_message_bn") ?: d.testMessageBn,
                testQuestionEn = o.text("test_question_en") ?: d.testQuestionEn,
                testQuestionBn = o.text("test_question_bn") ?: d.testQuestionBn,
                askComment = (o["ask_comment"] as? JsonPrimitive)?.booleanOrNull ?: d.askComment,
                lowAlert = (o["low_alert"] as? JsonPrimitive)?.intOrNull?.takeIf { it in LOW_ALERTS } ?: d.lowAlert,
                capDays = (o["cap_days"] as? JsonPrimitive)?.intOrNull?.takeIf { it in 1..365 } ?: d.capDays
            )
        }
    }
}

/** The last 30 days: requests sent, answers, the average and how many gave 1…5 stars. */
@Serializable
data class FeedbackSummary(val sent: Int = 0, val answered: Int = 0, val average: Double? = null, val counts: List<Int> = emptyList()) {
    /** Answers as a whole percent of requests sent; null before anything was sent. */
    val responseRate: Int? get() = if (sent > 0) Math.round(answered * 100.0 / sent).toInt() else null

    fun count(stars: Int): Int = counts.getOrNull(stars - 1) ?: 0
}

/** One recent answer on a lead the person may see. */
@Serializable
data class FeedbackAnswer(
    @SerialName("lead_id") val leadId: String = "",
    val lead: String? = null,
    val rating: Int = 0,
    val comment: String? = null,
    @SerialName("contact_ok") val contactOk: Boolean = false,
    val at: String? = null
)

/** What `applicant_feedback_settings()` returns. */
@Serializable
data class ApplicantFeedbackInfo(
    val value: JsonObject = JsonObject(emptyMap()),
    val version: Int = 0,
    @SerialName("can_edit") val canEdit: Boolean = false,
    @SerialName("sms_ready") val smsReady: Boolean = false,
    @SerialName("email_ready") val emailReady: Boolean = false,
    @SerialName("link_ready") val linkReady: Boolean = false,
    val summary: FeedbackSummary = FeedbackSummary(),
    val latest: List<FeedbackAnswer> = emptyList()
)

// Reports → Applicant feedback (§2.59 9, decisions D243).

/** `feedback_report`: one period of applicant feedback. */
@Serializable
data class FeedbackReport(
    val sent: Int = 0,
    @SerialName("answered_of_sent") val answeredOfSent: Int = 0,
    val expired: Int = 0,
    val answered: Int = 0,
    val average: Double? = null,
    val before: Double? = null,
    val low: Int = 0,
    @SerialName("contact_ok") val contactOk: Int = 0,
    @SerialName("comments_n") val commentsN: Int = 0,
    val counts: List<Int> = emptyList(),
    val days: List<FeedbackDay> = emptyList(),
    val hosts: List<FeedbackHost> = emptyList(),
    val kinds: List<FeedbackKind> = emptyList(),
    val skipped: List<FeedbackSkip> = emptyList(),
    val answers: List<FeedbackReportAnswer> = emptyList()
) {
    fun count(stars: Int): Int = counts.getOrNull(stars - 1) ?: 0

    /** Answered out of those sent in the period, in percent. */
    val responseRate: Int? get() = if (sent > 0) Math.round(answeredOfSent * 100.0 / sent).toInt() else null

    /** The change of the average against the period before, one decimal; null when either is missing. */
    val change: Double? get() = if (average != null && before != null) Math.round((average - before) * 10) / 10.0 else null

    /** The answers to show: low ratings only, or with a comment only, or all. */
    fun answersFor(filter: String): List<FeedbackReportAnswer> = when (filter) {
        LOW -> answers.filter { it.rating <= 2 }
        COMMENTS -> answers.filter { !it.comment.isNullOrBlank() }
        CALL_ME -> answers.filter { it.contactOk }
        else -> answers
    }

    companion object {
        const val ALL = "all"
        const val LOW = "low"
        const val COMMENTS = "comments"
        const val CALL_ME = "call_me"
        val FILTERS = listOf(ALL, LOW, COMMENTS, CALL_ME)
    }
}

@Serializable
data class FeedbackDay(val day: String, val answered: Int = 0, val average: Double? = null)

@Serializable
data class FeedbackHost(
    @SerialName("user_id") val userId: String? = null,
    val name: String? = null,
    val sent: Int = 0,
    val answered: Int = 0,
    val average: Double? = null,
    val low: Int = 0
)

@Serializable
data class FeedbackKind(val kind: String, val answered: Int = 0, val average: Double? = null)

@Serializable
data class FeedbackSkip(val reason: String, val n: Int = 0)

@Serializable
data class FeedbackReportAnswer(
    @SerialName("lead_id") val leadId: String = "",
    val lead: String? = null,
    val rating: Int = 0,
    val comment: String? = null,
    @SerialName("contact_ok") val contactOk: Boolean = false,
    val at: String? = null,
    val kind: String? = null,
    val host: String? = null
)
