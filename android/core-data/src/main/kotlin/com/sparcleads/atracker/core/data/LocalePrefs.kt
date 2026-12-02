package com.sparcleads.atracker.core.data

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

/**
 * The app language and digits chosen on this phone (§1.31). Read synchronously, because the
 * activity needs it before its first frame; mirrored to the profile on the server.
 */
object LocalePrefs {
    private const val FILE = "locale"
    private const val LANGUAGE = "language"
    private const val DIGITS = "digits"

    /** "bn", "en", or null = follow the phone. */
    fun language(context: Context): String? = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(LANGUAGE, null)

    /** "bn", "en", or null = follow the language. */
    fun digits(context: Context): String? = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(DIGITS, null)

    fun save(context: Context, language: String?, digits: String?) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putString(LANGUAGE, language)
            .putString(DIGITS, digits)
            .apply()
    }

    /** A context in the chosen language, for Activity.attachBaseContext. */
    fun wrap(base: Context): Context {
        val language = language(base) ?: return base
        val config = Configuration(base.resources.configuration)
        config.setLocale(Locale.forLanguageTag(language))
        return base.createConfigurationContext(config)
    }
}
