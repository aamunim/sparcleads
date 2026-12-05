package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LinkCourse
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.ReferLink
import com.sparcleads.atracker.core.model.ReferralLink
import com.sparcleads.atracker.core.model.ReferralLinks
import com.sparcleads.atracker.core.model.ReferrerPage
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch

// Share a referral link (§6.3 14.2): choose the courses on the page, show or hide the name,
// make the link, copy / share / send it to the referrer, and see every link with its numbers.

private fun shareText(context: Context, text: String) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    runCatching {
        context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

private fun linkCourseName(c: LinkCourse, bangla: Boolean) = if (bangla && !c.nameBn.isNullOrBlank()) c.nameBn!! else c.name

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ShareReferLinkDialog(
    repo: LeadRepository,
    referrer: ReferrerPage,
    lookups: Lookups,
    referBase: String?,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val scope = rememberCoroutineScope()
    val c = At.colors
    var data by remember { mutableStateOf<ReferralLinks?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val chosen = remember { mutableStateListOf<String>() }
    var showInfo by remember { mutableStateOf(true) }
    var hideName by remember { mutableStateOf(false) }
    var made by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(reload) { repo.referralLinks(referrer.id).onSuccess { data = it }.onFailure { error = it.message } }
    val courses = lookups.courses.filter { it.isActive }
    val copied = stringResource(S.string.rl_copied)
    fun copy(url: String) {
        copyText(context, url)
        Toast.makeText(context, copied, Toast.LENGTH_SHORT).show()
    }
    val first = ReferLink.firstName(referrer.name)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.rl_title)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                val d = data
                when {
                    referBase == null -> Banner(stringResource(S.string.rl_no_web), c.warn, icon = AtIcons.TriangleAlert)
                    d == null -> CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally))
                    !d.on -> Banner(stringResource(S.string.rl_off), c.warn, icon = AtIcons.TriangleAlert)
                    else -> {
                        CapText(stringResource(S.string.rl_courses))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterChip(selected = chosen.isEmpty(), onClick = {
                                chosen.clear()
                                made = null
                            }, label = { Text(stringResource(S.string.rl_all)) })
                            courses.forEach { co ->
                                FilterChip(
                                    selected = co.id in chosen,
                                    onClick = {
                                        if (co.id in chosen) chosen.remove(co.id) else chosen.add(co.id)
                                        made = null
                                    },
                                    label = { Text(if (bangla && !co.nameBn.isNullOrBlank()) co.nameBn!! else co.name) }
                                )
                            }
                        }
                        Text(
                            when (chosen.size) {
                                0 -> stringResource(S.string.rl_all_d)
                                1 -> stringResource(
                                    S.string.rl_one_d,
                                    courses.firstOrNull { it.id == chosen[0] }?.let {
                                        if (bangla &&
                                            !it.nameBn.isNullOrBlank()
                                        ) {
                                            it.nameBn!!
                                        } else {
                                            it.name
                                        }
                                    }.orEmpty()
                                )
                                else -> stringResource(S.string.rl_many_d, chosen.size)
                            },
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        SwitchLine(
                            stringResource(S.string.rl_show_info),
                            stringResource(S.string.rl_show_info_d),
                            showInfo && !hideName,
                            enabled = !hideName
                        ) {
                            showInfo = it
                            made = null
                        }
                        SwitchLine(
                            stringResource(S.string.rl_hide_name),
                            stringResource(S.string.rl_hide_name_d, first),
                            hideName
                        ) {
                            hideName = it
                            made = null
                        }
                        val url = made?.let { ReferLink.url(referBase, it) }
                        if (url == null) {
                            Button(onClick = {
                                busy = true
                                error = null
                                scope.launch {
                                    repo.referralLinkMake(referrer.id, chosen.toList(), showInfo && !hideName, hideName)
                                        .onSuccess {
                                            made = it.code
                                            reload++
                                        }
                                        .onFailure { error = it.message }
                                    busy = false
                                }
                            }, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.rl_make)) }
                        } else {
                            Text(url, style = At.type.body, color = c.text)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                OutlinedButton(onClick = {
                                    copy(url)
                                }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.rl_copy)) }
                                OutlinedButton(onClick = { shareText(context, url) }, modifier = Modifier.weight(1f)) {
                                    Text(stringResource(S.string.rl_share))
                                }
                            }
                            val waText = stringResource(S.string.rl_wa_text, first, url)
                            (referrer.whatsapp ?: referrer.phone)?.let { p ->
                                Button(onClick = {
                                    openLeadWhatsApp(context, p, null, waText).message?.let { error = it }
                                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.rl_send_wa, first)) }
                            }
                        }
                        if (d.links.isNotEmpty()) {
                            CapText(stringResource(S.string.rl_links))
                            Text(stringResource(S.string.rl_tap_copy), style = At.type.bodySmall, color = c.textMuted)
                            d.links.forEach { l -> LinkLine(l, referBase, bangla) { copy(it) } }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

@Composable
private fun LinkLine(l: ReferralLink, base: String, bangla: Boolean, onCopy: (String) -> Unit) {
    val url = ReferLink.url(base, l.code)
    val title = when {
        l.main -> stringResource(S.string.rl_main)
        l.wasMain -> stringResource(S.string.rl_old_main)
        l.courses.isEmpty() -> stringResource(S.string.rl_all)
        else -> l.courses.joinToString(", ") { linkCourseName(it, bangla) }
    } + if (l.hideName) " · " + stringResource(S.string.rl_hidden) else ""
    ListLine(
        title,
        url + "\n" + stringResource(S.string.rl_stats, l.opens, l.forms, l.admitted),
        onClick = { onCopy(url) }
    )
}

@Composable
private fun SwitchLine(title: String, desc: String, checked: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    val c = At.colors
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.weight(1f)) {
            Text(title, style = At.type.body, color = c.text)
            Text(desc, style = At.type.bodySmall, color = c.textMuted)
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}
