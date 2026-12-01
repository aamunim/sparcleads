package com.sparcleads.atracker.feature.auth

/** Reads the invite token from https://<host>/join/<token> or admissiontracker://join/<token> (§1.29.4). */
object InviteLinks {
    private val TOKEN = Regex("^[A-Za-z0-9_-]{32,64}$")

    fun tokenFrom(uri: String?): String? {
        if (uri.isNullOrBlank()) return null
        val path = uri.substringAfter("://", "").substringAfter('/', "")
        val custom = uri.startsWith("admissiontracker://join/")
        val token = when {
            custom -> uri.removePrefix("admissiontracker://join/")
            path.startsWith("join/") -> path.removePrefix("join/")
            else -> return null
        }.substringBefore('?').substringBefore('#').trimEnd('/')
        return token.takeIf { TOKEN.matches(it) }
    }

    /** Typed codes: dash optional, any case (K7QM-2XPA, k7qm2xpa). */
    fun normaliseCode(code: String): String? {
        val clean = code.uppercase().filter { it.isLetterOrDigit() }
        return clean.takeIf { it.length == 8 }
    }
}
