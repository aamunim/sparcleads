package com.sparcleads.atracker

import android.content.Context
import android.content.ContextWrapper
import android.content.res.Resources
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.model.TermValue
import com.sparcleads.atracker.core.model.TermWords
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/** Bumped when Settings → Words saves, so the app's texts follow at once. */
object TermsBus {
    val tick = MutableStateFlow(0)

    fun changed() {
        tick.value++
    }
}

/** The last words of each institution, so the renamed words show from the first frame. */
private object TermsPrefs {
    private val json = Json { ignoreUnknownKeys = true }
    private fun prefs(c: Context) = c.getSharedPreferences("terms", Context.MODE_PRIVATE)

    fun load(c: Context, inst: String): Map<String, TermValue> = runCatching {
        prefs(c).getString(inst, null)?.let { json.decodeFromString<Map<String, TermValue>>(it) }
    }.getOrNull() ?: emptyMap()

    fun save(c: Context, inst: String, terms: Map<String, TermValue>) {
        runCatching { prefs(c).edit().putString(inst, json.encodeToString(terms)).apply() }
    }
}

/** App resources whose texts carry the institution's words (D246). */
@Suppress("DEPRECATION")
private class TermsResources(private val base: Resources, private val words: TermWords.Replacer) :
    Resources(base.assets, base.displayMetrics, base.configuration) {
    private val cache = HashMap<Int, CharSequence>()

    override fun getText(id: Int): CharSequence = cache.getOrPut(id) {
        val t = base.getText(id)
        val out = words.apply(t.toString())
        if (out == t.toString()) t else out
    }

    override fun getQuantityText(id: Int, quantity: Int): CharSequence = words.apply(base.getQuantityText(id, quantity).toString())
}

private class TermsContext(base: Context, words: TermWords.Replacer) : ContextWrapper(base) {
    private val res = TermsResources(base.resources, words)
    override fun getResources(): Resources = res
}

/** Gives everything inside the institution's renamed words; nothing changes when none was renamed. */
@Composable
fun WithTerms(institutionId: String, leads: LeadRepository, content: @Composable () -> Unit) {
    val context = LocalContext.current
    var terms by remember(institutionId) { mutableStateOf(TermsPrefs.load(context.applicationContext, institutionId)) }
    val tick by TermsBus.tick.collectAsState()
    LaunchedEffect(institutionId, tick) {
        leads.terms().onSuccess {
            terms = it
            TermsPrefs.save(context, institutionId, it)
        }
    }
    val words = remember(terms) { TermWords.replacer(terms) }
    ProvideWords(words, content)
}

/** The app's texts with these words; null leaves them as they are. Always the same structure, so screens keep their state. */
@Composable
internal fun ProvideWords(words: TermWords.Replacer?, content: @Composable () -> Unit) {
    val context = LocalContext.current
    val wrapped = remember(context, words) { words?.let { TermsContext(context, it) } ?: context }
    CompositionLocalProvider(LocalContext provides wrapped, LocalResources provides wrapped.resources) { content() }
}
