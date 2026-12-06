package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

// Settings → Integrations: outgoing webhooks and API keys (§8.3).

@Serializable
data class Webhook(
    val id: String = "",
    val name: String = "",
    val url: String = "",
    val events: List<String> = emptyList(),
    val active: Boolean = true,
    @SerialName("last_ok_at") val lastOkAt: String? = null,
    @SerialName("last_error") val lastError: String? = null,
    @SerialName("disabled_reason") val disabledReason: String? = null,
    @SerialName("fail_streak") val failStreak: Int = 0,
    val waiting: Int = 0,
    @SerialName("ok_7d") val ok7d: Int = 0,
    @SerialName("dead_7d") val dead7d: Int = 0
) {
    /** ok, failing (errors but still on) or off. */
    val health: String get() = when {
        !active -> "off"
        lastError != null || dead7d > 0 -> "failing"
        else -> "ok"
    }
}

@Serializable
data class ApiKeyRow(
    val id: String = "",
    val name: String = "",
    val prefix: String = "",
    val scopes: List<String> = emptyList(),
    val source: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("created_by") val createdBy: String? = null,
    @SerialName("last_used_at") val lastUsedAt: String? = null,
    @SerialName("use_count") val useCount: Int = 0,
    @SerialName("revoked_at") val revokedAt: String? = null
) {
    val revoked: Boolean get() = revokedAt != null
}

@Serializable
data class Integrations(
    val events: List<String> = emptyList(),
    val webhooks: List<Webhook> = emptyList(),
    @SerialName("api_keys") val apiKeys: List<ApiKeyRow> = emptyList()
)

@Serializable
data class WebhookDelivery(
    val id: String = "",
    val event: String = "",
    /** pending, sent, ok, failed (will retry) or dead. */
    val status: String = "pending",
    val attempts: Int = 0,
    @SerialName("next_at") val nextAt: String? = null,
    @SerialName("response_code") val responseCode: Int? = null,
    @SerialName("response_text") val responseText: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    val payload: JsonObject? = null
)

/** A secret or key that is shown once. */
@Serializable
data class ShownOnce(val id: String = "", val secret: String? = null, val key: String? = null)

object IntegrationText {
    /** The lead API address for a project URL. */
    fun apiUrl(projectUrl: String): String {
        val base = if (projectUrl.startsWith("http")) projectUrl else "https://$projectUrl"
        return base.trimEnd('/') + "/functions/v1/lead-api"
    }

    /** A curl example people can hand to a web developer. */
    fun curlExample(url: String, key: String = "atk_…"): String =
        "curl -X POST $url \\\n  -H \"Authorization: Bearer $key\" \\\n  -H \"Content-Type: application/json\" \\\n" +
            "  -d '{\"name\": \"Rahim Uddin\", \"phone\": \"01300000000\", \"course\": \"BBA\"}'"

    /** https and a host with a dot; the server checks the rest. */
    fun urlLooksOk(url: String): Boolean = Regex("^https://[A-Za-z0-9.-]+\\.[A-Za-z]{2,}(:[0-9]{2,5})?(/\\S*)?$").matches(url.trim())
}
