package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.TermValue
import com.sparcleads.atracker.core.model.TermWords
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The institution's renamed words in the app's own texts (D246): "লিড" → "ছাত্র", "ভর্তি" → "এনরোলমেন্ট". */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h2400dp-xhdpi")
class TermsShots {
    @get:Rule val rule = createComposeRule()

    private val words = TermWords.replacer(
        mapOf(
            "term.lead" to TermValue("Student", "Students", "ছাত্র", true),
            "term.admission" to TermValue("Enrolment", "Enrolments", "এনরোলমেন্ট", true)
        )
    )

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { ProvideWords(words, content) } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Test fun hub() = shot("terms-hub") {
        SettingsHubScreen(listOf("*"), writable = true, onOpen = {}, onBack = {})
    }

    @Config(qualifiers = "en-w390dp-h2400dp-xhdpi")
    @Test
    fun hubEnglish() = shot("terms-hub-en") {
        SettingsHubScreen(listOf("*"), writable = true, onOpen = {}, onBack = {})
    }
}
