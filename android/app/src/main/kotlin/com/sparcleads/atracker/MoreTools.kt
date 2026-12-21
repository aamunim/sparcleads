package com.sparcleads.atracker

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.NotificationRepository
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FormEntry
import com.sparcleads.atracker.core.model.MyPushStatus
import com.sparcleads.atracker.core.model.OptOut
import com.sparcleads.atracker.core.model.OptOutCsv
import com.sparcleads.atracker.core.model.PushHealthRow
import com.sparcleads.atracker.core.model.PushLast
import com.sparcleads.atracker.core.model.PushRules
import com.sparcleads.atracker.core.model.PushVerdict
import com.sparcleads.atracker.core.model.SpeedRules
import com.sparcleads.atracker.core.model.SpeedStep
import com.sparcleads.atracker.core.model.StoreUpdate
import com.sparcleads.atracker.core.model.VersionPolicy
import com.sparcleads.atracker.core.model.WhatsNewEntry
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.core.ui.Tone
import com.sparcleads.atracker.feature.notifications.NoticeFormat
import com.sparcleads.atracker.feature.notifications.NoticeTime
import java.time.Instant
import kotlin.system.measureTimeMillis
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// ---------------------------------------------------------------------------------------------
// Shared bits
// ---------------------------------------------------------------------------------------------

/** "5 min ago", "3 h ago" or a date. */
@Composable
internal fun agoText(at: String, now: Instant = Instant.now()): String = when (val t = NoticeFormat.time(at, now)) {
    NoticeTime.Now -> stringResource(S.string.mt_just_now)
    is NoticeTime.Minutes -> stringResource(S.string.inbox_time_minutes, t.n)
    is NoticeTime.Hours -> stringResource(S.string.inbox_time_hours, t.n)
    is NoticeTime.Date -> t.text
}

@Composable
private fun Loading() {
    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

@Composable
private fun LoadError(text: String, onRetry: () -> Unit) {
    Banner(text, At.colors.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.common_retry), onAction = onRetry)
}

private fun Context.open(intent: Intent) {
    runCatching { startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}

private fun appSettings(context: Context) =
    context.open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + context.packageName)))

// ---------------------------------------------------------------------------------------------
// Notification check (§1.15 §3.7)
// ---------------------------------------------------------------------------------------------

/** What the Notification check shows: this phone's own state plus the server's [server] half. */
data class PushCheckView(
    val permission: Boolean,
    val channelOn: Boolean,
    val server: MyPushStatus?,
    val brand: String,
    /** This app's version when it is below `min_push_version_code`: the Play-store card shows first (§9.3). */
    val updateVersion: String? = null
)

@Composable
fun PushCheckScreen(notifications: NotificationRepository, tenant: TenantRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var policy by remember { mutableStateOf<VersionPolicy?>(null) }
    LaunchedEffect(Unit) { tenant.versionPolicy().onSuccess { policy = it } }
    var server by remember { mutableStateOf<MyPushStatus?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    val sentTo = stringResource(S.string.mt_test_sent)
    val sentOthers = stringResource(S.string.mt_test_others)
    val notRegistered = stringResource(S.string.mt_test_not_registered)
    LaunchedEffect(tries) {
        // the full check: the token from Google, then the server's view
        runCatching { Push.checkIn(context, notifications) }
        notifications.myPushStatus().onSuccess {
            server = it
            loadError = null
        }.onFailure { loadError = it.message }
    }
    PushCheckBody(
        view = PushCheckView(
            Push.permissionGranted(context),
            Push.channelOn(context),
            server,
            Build.MANUFACTURER.orEmpty(),
            updateVersion = BuildConfig.VERSION_NAME.takeIf { StoreUpdate.needed(BuildConfig.VERSION_CODE, policy) }
        ),
        loadError = loadError,
        onUpdate = { openPlayStore(context, policy?.androidPackage) },
        busy = busy,
        message = message,
        onFixPermission = {
            context.open(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))
        },
        onFixChannel = {
            context.open(
                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, Push.CHANNEL_LEADS)
            )
        },
        onAppSettings = { appSettings(context) },
        onTest = {
            busy = true
            message = null
            scope.launch {
                runCatching { Push.checkIn(context, notifications) }
                val (token, _) = runCatching { Push.token() }.getOrDefault(null to null)
                notifications.sendTestPush().onSuccess { r ->
                    val phones = r["phones"]?.toString()?.toIntOrNull() ?: 0
                    message = when {
                        phones == 0 -> notRegistered to false
                        token == null -> sentOthers to false
                        else -> sentTo.format(phones) to true
                    }
                }.onFailure { message = (it.message ?: "") to false }
                busy = false
                tries++
                // a test takes up to a minute: read the result again (§3.7)
                delay(70_000)
                tries++
            }
        },
        onAgain = { tries++ },
        onBack = onBack
    )
}

@Composable
internal fun PushCheckBody(
    view: PushCheckView,
    loadError: String?,
    busy: Boolean,
    message: Pair<String, Boolean>?,
    onFixPermission: () -> Unit,
    onFixChannel: () -> Unit,
    onAppSettings: () -> Unit,
    onTest: () -> Unit,
    onAgain: () -> Unit,
    onBack: () -> Unit,
    onUpdate: () -> Unit = {}
) {
    val c = At.colors
    AtScreen(stringResource(S.string.mt_check_title), onBack = onBack, subtitle = stringResource(S.string.mt_check_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            // shown first and cannot be hidden here (§3.7)
            view.updateVersion?.let { StoreUpdateCard(it, onOpen = onUpdate, onLater = null) }
            if (loadError != null) LoadError(loadError, onAgain)
            val s = view.server
            val reached = PushRules.reached(s?.last)
            RowGroup(
                rows = listOf(
                    {
                        CheckLine(
                            view.permission,
                            stringResource(if (view.permission) S.string.mt_allowed else S.string.mt_not_allowed),
                            stringResource(if (view.permission) S.string.mt_allowed_sub else S.string.mt_not_allowed_sub),
                            fix = stringResource(S.string.mt_fix_allow).takeIf { !view.permission },
                            onFix = onFixPermission
                        )
                    },
                    {
                        CheckLine(
                            view.channelOn,
                            stringResource(if (view.channelOn) S.string.mt_channel_on else S.string.mt_channel_off),
                            stringResource(if (view.channelOn) S.string.mt_channel_on_sub else S.string.mt_channel_off_sub),
                            fix = stringResource(S.string.mt_fix_turn_on).takeIf { !view.channelOn },
                            onFix = onFixChannel
                        )
                    },
                    {
                        val phones = s?.phones ?: 0
                        val oldApp = s?.devices?.any { it.tokenError?.contains("firebase", true) == true } == true
                        CheckLine(
                            if (s == null) null else phones > 0,
                            stringResource(if (phones > 0) S.string.mt_registered else S.string.mt_not_registered),
                            when {
                                s == null -> stringResource(S.string.mt_checking)
                                oldApp -> stringResource(S.string.mt_old_app)
                                else -> stringResource(S.string.mt_phones_n, phones)
                            },
                            fix = stringResource(S.string.mt_try_again).takeIf { s != null && phones == 0 },
                            onFix = onAgain
                        )
                    },
                    {
                        CheckLine(
                            reached,
                            stringResource(S.string.mt_last_reached),
                            when (reached) {
                                null -> stringResource(S.string.mt_last_unknown)
                                true -> stringResource(S.string.mt_last_yes, agoText(s?.last?.at ?: ""))
                                false -> stringResource(S.string.mt_last_no, pushStatusText(s?.last, s?.lastError))
                            }
                        )
                    }
                )
            )
            AtCard {
                Text(stringResource(S.string.mt_test_title), style = At.type.heading, color = c.text)
                Text(stringResource(S.string.mt_test_body), style = At.type.bodySmall, color = c.textMuted)
                s?.lastTest?.let { t ->
                    Text(
                        stringResource(S.string.mt_test_last, agoText(t.at ?: ""), pushStatusText(t, null)),
                        style = At.type.bodySmall,
                        color = if (PushRules.reached(t) == true) c.ok.fg else c.textMuted
                    )
                }
                message?.let { (text, good) ->
                    Banner(text, if (good) c.ok else c.warn, icon = if (good) AtIcons.CircleCheck else AtIcons.TriangleAlert)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AtButton(stringResource(S.string.mt_test_send), onTest, Modifier.weight(1f), icon = AtIcons.Bell, enabled = !busy)
                    AtButton(stringResource(S.string.mt_check_again), onAgain, kind = ButtonKind.Outline, icon = AtIcons.RefreshCw)
                }
            }
            AtCard {
                Text(stringResource(S.string.mt_battery_title, batteryBrandName(view.brand)), style = At.type.heading, color = c.text)
                batterySteps(view.brand).forEachIndexed { i, step ->
                    Text("${i + 1}. " + stringResource(step), style = At.type.body, color = c.text)
                }
                AtButton(stringResource(S.string.mt_open_app_settings), onAppSettings, kind = ButtonKind.Outline, icon = AtIcons.Settings)
            }
        }
    }
}

@Composable
private fun CheckLine(ok: Boolean?, title: String, sub: String, fix: String? = null, onFix: () -> Unit = {}) {
    val c = At.colors
    NavRow(
        title,
        subtitle = sub,
        icon = when (ok) {
            true -> AtIcons.CircleCheck
            false -> AtIcons.CircleX
            null -> AtIcons.Minus
        },
        tone = when (ok) {
            true -> c.ok
            false -> c.danger
            null -> c.neutral
        },
        trailing = fix?.let { { AtButton(it, onFix, kind = ButtonKind.Outline, compact = true) } }
    )
}

@Composable
private fun pushStatusText(last: PushLast?, error: String?): String = when (last?.status) {
    "accepted", "delivered" -> stringResource(S.string.mt_status_ok)
    "partly" -> stringResource(S.string.mt_status_partly)
    "no_device" -> stringResource(S.string.mt_status_no_device)
    "no_push_service" -> stringResource(S.string.mt_status_no_service)
    else -> error?.take(80) ?: stringResource(S.string.mt_status_failed)
}

private fun brandKey(brand: String): String {
    val b = brand.lowercase()
    return when {
        b.contains("xiaomi") || b.contains("redmi") || b.contains("poco") -> "xiaomi"
        b.contains("oppo") || b.contains("realme") || b.contains("oneplus") -> "oppo"
        b.contains("vivo") || b.contains("iqoo") -> "vivo"
        b.contains("samsung") -> "samsung"
        b.contains("infinix") || b.contains("tecno") || b.contains("itel") || b.contains("transsion") -> "transsion"
        b.contains("huawei") || b.contains("honor") -> "huawei"
        else -> "other"
    }
}

@Composable
private fun batteryBrandName(brand: String): String = when (brandKey(brand)) {
    "xiaomi" -> "Xiaomi / Redmi / POCO"
    "oppo" -> "Oppo / Realme / OnePlus"
    "vivo" -> "Vivo / iQOO"
    "samsung" -> "Samsung"
    "transsion" -> "Infinix / Tecno / itel"
    "huawei" -> "Huawei / Honor"
    else -> stringResource(S.string.mt_battery_other)
}

private fun batterySteps(brand: String): List<Int> = when (brandKey(brand)) {
    "xiaomi" -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_xiaomi_saver, S.string.mt_bat_autostart)
    "oppo" -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_oppo_battery, S.string.mt_bat_background)
    "vivo" -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_vivo_battery, S.string.mt_bat_autostart)
    "samsung" -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_samsung_battery, S.string.mt_bat_samsung_sleeping)
    "transsion" -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_transsion, S.string.mt_bat_autostart)
    "huawei" -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_huawei, S.string.mt_bat_background)
    else -> listOf(S.string.mt_bat_open_app, S.string.mt_bat_generic)
}

// ---------------------------------------------------------------------------------------------
// Push health (§1.15 §3.8)
// ---------------------------------------------------------------------------------------------

@Composable
fun PushHealthScreen(notifications: NotificationRepository, roleName: @Composable (String) -> String, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var rows by remember { mutableStateOf<List<PushHealthRow>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var all by remember { mutableStateOf(false) }
    LaunchedEffect(tries) {
        notifications.pushHealth().onSuccess {
            rows = it
            error = null
        }.onFailure { error = it.message }
    }
    PushHealthBody(rows, error, all, onAll = { all = it }, onRetry = { tries++ }, roleName = roleName, onBack = onBack)
}

@Composable
internal fun PushHealthBody(
    rows: List<PushHealthRow>?,
    error: String?,
    all: Boolean,
    onAll: (Boolean) -> Unit,
    onRetry: () -> Unit,
    roleName: @Composable (String) -> String,
    onBack: () -> Unit,
    now: Instant = Instant.now()
) {
    val c = At.colors
    AtScreen(stringResource(S.string.mt_health_title), onBack = onBack, subtitle = stringResource(S.string.mt_health_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) LoadError(error, onRetry)
            if (rows == null && error == null) Loading()
            if (rows != null) {
                val problems = rows.filter { PushRules.problem(it) }
                if (problems.isEmpty()) {
                    Banner(stringResource(S.string.mt_health_all_ok), c.ok, icon = AtIcons.CircleCheck)
                } else {
                    Banner(
                        stringResource(S.string.mt_health_problems, problems.size, rows.size),
                        c.warn,
                        icon = AtIcons.TriangleAlert
                    )
                }
                Segmented(
                    listOf(
                        "problems" to stringResource(S.string.mt_health_seg_problems, problems.size),
                        "all" to stringResource(S.string.mt_health_seg_all, rows.size)
                    ),
                    if (all) "all" else "problems",
                    onSelect = { onAll(it == "all") }
                )
                val shown = if (all) rows else problems
                if (shown.isEmpty()) EmptyState(stringResource(S.string.mt_health_none), icon = AtIcons.CircleCheck)
                shown.forEach { r -> PushPersonCard(r, roleName(r.roleKey), now) }
            }
        }
    }
}

@Composable
private fun PushPersonCard(r: PushHealthRow, role: String, now: Instant) {
    val c = At.colors
    val v = PushRules.verdict(r)
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                Text(r.name ?: "—", style = At.type.name, color = c.text)
                Text(
                    listOfNotNull(role, r.appOpenAt?.let { stringResource(S.string.mt_app_opened, agoText(it, now)) }).joinToString(" · "),
                    style = At.type.caption,
                    color = c.textMuted
                )
            }
            Pill(stringResource(verdictLabel(v)), verdictTone(v))
        }
        Text(verdictReason(r, v, now), style = At.type.bodySmall, color = c.text)
        r.devices.take(3).forEach { d ->
            Text(
                listOfNotNull(
                    d.label ?: d.platform,
                    d.appVersion?.let { "v$it" },
                    when {
                        d.permission == "denied" -> stringResource(S.string.mt_dev_denied)
                        !d.channelOn -> stringResource(S.string.mt_dev_channel_off)
                        d.hasToken -> stringResource(S.string.mt_dev_token)
                        else -> stringResource(S.string.mt_dev_no_token)
                    }
                ).joinToString(" · "),
                style = At.type.caption,
                color = c.textMuted
            )
        }
        Text(
            stringResource(S.string.mt_week, r.week.sent, r.week.ok, r.week.failed, r.week.noDevice),
            style = At.type.caption,
            color = c.textMuted
        )
    }
}

private fun verdictLabel(v: PushVerdict): Int = when (v) {
    PushVerdict.BLOCKED -> S.string.mt_v_blocked
    PushVerdict.CHANNEL_OFF -> S.string.mt_v_channel_off
    PushVerdict.OLD_APP -> S.string.mt_v_old_app
    PushVerdict.NOT_REGISTERED -> S.string.mt_v_not_registered
    PushVerdict.NO_TOKEN -> S.string.mt_v_no_token
    PushVerdict.FAILING -> S.string.mt_v_failing
    PushVerdict.SOME_FAIL -> S.string.mt_v_some_fail
    PushVerdict.OK -> S.string.mt_v_ok
}

@Composable
private fun verdictTone(v: PushVerdict): Tone = when (v) {
    PushVerdict.OK -> At.colors.ok
    PushVerdict.SOME_FAIL, PushVerdict.OLD_APP, PushVerdict.NOT_REGISTERED, PushVerdict.NO_TOKEN -> At.colors.warn
    else -> At.colors.danger
}

@Composable
private fun verdictReason(r: PushHealthRow, v: PushVerdict, now: Instant): String = when (v) {
    PushVerdict.BLOCKED -> stringResource(S.string.mt_r_blocked)
    PushVerdict.CHANNEL_OFF -> stringResource(S.string.mt_r_channel_off)
    PushVerdict.OLD_APP -> stringResource(S.string.mt_r_old_app)
    PushVerdict.NOT_REGISTERED -> stringResource(S.string.mt_r_not_registered)
    PushVerdict.NO_TOKEN -> stringResource(S.string.mt_r_no_token)
    PushVerdict.FAILING -> stringResource(S.string.mt_r_failing, r.lastError?.take(80) ?: stringResource(S.string.mt_status_failed))
    PushVerdict.SOME_FAIL -> stringResource(S.string.mt_r_some_fail, r.week.failed, r.week.sent)
    PushVerdict.OK -> r.lastOkAt?.let { stringResource(S.string.mt_r_ok, agoText(it, now)) } ?: stringResource(S.string.mt_r_ok_unknown)
}

// ---------------------------------------------------------------------------------------------
// What's new (§9.1)
// ---------------------------------------------------------------------------------------------

@Composable
fun WhatsNewScreen(leads: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var entries by remember { mutableStateOf<List<WhatsNewEntry>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    LaunchedEffect(tries) {
        leads.whatsNewList(BuildConfig.VERSION_CODE).onSuccess { list ->
            entries = list
            error = null
            // opening the list counts as seeing every entry in it
            list.filter { !it.seen }.forEach { leads.markSeen("whats_new:" + it.key) }
        }.onFailure { error = it.message }
    }
    WhatsNewBody(entries, error, onRetry = { tries++ }, onBack = onBack)
}

@Composable
internal fun WhatsNewBody(entries: List<WhatsNewEntry>?, error: String?, onRetry: () -> Unit, onBack: () -> Unit) {
    val c = At.colors
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    AtScreen(stringResource(S.string.mt_new_title), onBack = onBack, subtitle = "Admission Tracker · v" + BuildConfig.VERSION_NAME) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) LoadError(error, onRetry)
            if (entries == null && error == null) Loading()
            if (entries?.isEmpty() == true) EmptyState(stringResource(S.string.mt_new_none), icon = AtIcons.Sparkles)
            entries?.forEach { e ->
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(e.title(bangla), style = At.type.heading, color = c.text, modifier = Modifier.weight(1f))
                        if (!e.seen) Pill(stringResource(S.string.mt_new_pill), c.info)
                    }
                    Text(
                        NoticeFormat.day(e.releasedOn + "T00:00:00Z")?.let {
                            formatDay(it)
                        } ?: e.releasedOn,
                        style = At.type.caption,
                        color = c.textMuted
                    )
                    e.items(bangla).forEach { Text("•  $it", style = At.type.body, color = c.text) }
                }
            }
        }
    }
}

@Composable
private fun formatDay(d: java.time.LocalDate): String =
    d.format(java.time.format.DateTimeFormatter.ofPattern("d MMMM yyyy", LocalConfiguration.current.locales[0]))

/** Shown once after an update (§9.1): the newest entry this version has that I have not seen. */
@Composable
fun WhatsNewSheet(entry: WhatsNewEntry, onGotIt: () -> Unit, onSeeAll: () -> Unit) {
    val c = At.colors
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    AlertDialog(
        onDismissRequest = onGotIt,
        icon = { androidx.compose.material3.Icon(AtIcons.Sparkles, null, tint = c.primary) },
        title = { Text(stringResource(S.string.mt_new_sheet_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(entry.title(bangla), style = At.type.heading, color = c.text)
                entry.items(bangla).forEach { Text("•  $it", style = At.type.body, color = c.text) }
            }
        },
        confirmButton = { TextButton(onClick = onGotIt) { Text(stringResource(S.string.mt_new_got_it)) } },
        dismissButton = { TextButton(onClick = onSeeAll) { Text(stringResource(S.string.mt_new_see_all)) } }
    )
}

// ---------------------------------------------------------------------------------------------
// Opted out (§1.25.7 item 3)
// ---------------------------------------------------------------------------------------------

@Composable
fun OptOutsScreen(leads: LeadRepository, canExport: Boolean, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    var exporting by remember { mutableStateOf(false) }
    val shareTitle = stringResource(S.string.mt_opt_export)
    val nothing = stringResource(S.string.mt_opt_none)
    var channel by remember { mutableStateOf<String?>(null) }
    var rows by remember { mutableStateOf<List<OptOut>?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var search by remember { mutableStateOf("") }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(channel, tries) {
        rows = null
        leads.optOuts(channel).onSuccess {
            rows = it
            more = it.size >= 50
            error = null
        }.onFailure { error = it.message }
    }
    OptOutsBody(
        rows = rows,
        error = error,
        channel = channel,
        search = search,
        hasMore = more,
        onChannel = { channel = it },
        onSearch = { search = it },
        onMore = {
            val last = rows?.lastOrNull() ?: return@OptOutsBody
            scope.launch {
                leads.optOuts(channel, last.at).onSuccess { page ->
                    rows = rows.orEmpty() + page
                    more = page.size >= 50
                }.onFailure { error = it.message }
            }
        },
        onRetry = { tries++ },
        onOpenLead = onOpenLead,
        onBack = onBack,
        exporting = exporting,
        onExport = if (!canExport) {
            null
        } else {
            {
                exporting = true
                scope.launch {
                    leads.optOutsExport(channel).onSuccess { list ->
                        if (list.isEmpty()) {
                            android.widget.Toast.makeText(context, nothing, android.widget.Toast.LENGTH_SHORT).show()
                        } else {
                            val file = withContext(Dispatchers.IO) {
                                val dir = java.io.File(context.cacheDir, "exports").apply {
                                    mkdirs()
                                    listFiles()?.filter { it.name.startsWith("opted-out-") }?.forEach { it.delete() }
                                }
                                java.io.File(dir, OptOutCsv.fileName(java.time.LocalDate.now().toString(), channel))
                                    .apply { writeText(OptOutCsv.build(list)) }
                            }
                            val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".files", file)
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/csv"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            runCatching { context.startActivity(Intent.createChooser(send, shareTitle)) }
                        }
                    }.onFailure { error = it.message }
                    exporting = false
                }
            }
        }
    )
}

@Composable
internal fun OptOutsBody(
    rows: List<OptOut>?,
    error: String?,
    channel: String?,
    search: String,
    hasMore: Boolean,
    onChannel: (String?) -> Unit,
    onSearch: (String) -> Unit,
    onMore: () -> Unit,
    onRetry: () -> Unit,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit,
    exporting: Boolean = false,
    onExport: (() -> Unit)? = null
) {
    val c = At.colors
    AtScreen(stringResource(S.string.mt_opt_title), onBack = onBack, subtitle = stringResource(S.string.mt_opt_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtSearchField(search, onSearch, stringResource(S.string.mt_opt_search))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    null to S.string.mt_opt_all,
                    "sms" to S.string.mt_ch_sms,
                    "whatsapp" to S.string.mt_ch_whatsapp,
                    "email" to S.string.mt_ch_email
                )
                    .forEach { (key, label) -> FilterPill(stringResource(label), channel == key, onClick = { onChannel(key) }) }
            }
            if (error != null) LoadError(error, onRetry)
            if (rows == null && error == null) Loading()
            val digits = search.filter { it.isLetterOrDigit() || it == '@' || it == '.' }
            val shown = rows?.filter { r ->
                digits.isEmpty() || r.value.orEmpty().contains(digits, ignoreCase = true) ||
                    r.leadName.orEmpty().contains(search.trim(), true)
            }
            if (shown?.isEmpty() == true) EmptyState(stringResource(S.string.mt_opt_none), icon = AtIcons.Ban)
            if (!shown.isNullOrEmpty()) {
                RowGroup(
                    rows = shown.map<OptOut, @Composable () -> Unit> { r ->
                        {
                            ListLine(
                                title = r.value ?: "—",
                                sub = listOf(
                                    if (r.status ==
                                        "opted_out_all"
                                    ) {
                                        stringResource(S.string.mt_ch_all)
                                    } else {
                                        stringResource(channelLabel(r.channel))
                                    },
                                    stringResource(methodLabel(r.method)),
                                    NoticeFormat.day(r.at)?.let { d ->
                                        d.format(
                                            java.time.format.DateTimeFormatter.ofPattern("d MMM", LocalConfiguration.current.locales[0])
                                        )
                                    }
                                        ?: ""
                                ).joinToString(" · "),
                                onClick = r.leadId?.let { id -> { onOpenLead(id) } }
                            ) {
                                Text(
                                    r.leadName ?: stringResource(S.string.mt_opt_no_lead),
                                    style = At.type.bodySmall,
                                    color = if (r.leadId != null) c.primary else c.textMuted
                                )
                            }
                        }
                    }
                )
            }
            if (hasMore) AtButton(stringResource(S.string.mt_load_more), onMore, Modifier.fillMaxWidth(), kind = ButtonKind.Outline)
            if (onExport != null && !shown.isNullOrEmpty()) {
                // every row of the chosen channel, not only the loaded ones (D298)
                AtButton(
                    stringResource(if (exporting) S.string.mt_opt_exporting else S.string.mt_opt_export),
                    onExport,
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Outline,
                    icon = AtIcons.Download,
                    enabled = !exporting
                )
            }
            Text(stringResource(S.string.mt_opt_note), style = At.type.caption, color = c.textMuted)
        }
    }
}

private fun channelLabel(ch: String): Int = when (ch) {
    "sms" -> S.string.mt_ch_sms
    "whatsapp" -> S.string.mt_ch_whatsapp
    "email" -> S.string.mt_ch_email
    else -> S.string.mt_ch_all
}

private fun methodLabel(m: String?): Int = when (m) {
    "sms_keyword" -> S.string.mt_m_sms_keyword
    "wa_keyword", "wa_button" -> S.string.mt_m_wa
    "optout_page" -> S.string.mt_m_page
    "staff_verbal" -> S.string.mt_m_verbal
    "staff_written" -> S.string.mt_m_written
    "public_form" -> S.string.mt_m_form
    "import_declared" -> S.string.mt_m_import
    else -> S.string.mt_m_other
}

// ---------------------------------------------------------------------------------------------
// Form inbox (§1.28.7)
// ---------------------------------------------------------------------------------------------

@Composable
fun FormInboxScreen(leads: LeadRepository, canBlock: Boolean, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var tab by remember { mutableStateOf("held") }
    var rows by remember { mutableStateOf<List<FormEntry>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var marked by remember { mutableStateOf(emptySet<String>()) }
    var busy by remember { mutableStateOf(false) }
    var confirmBlock by remember { mutableStateOf<List<String>?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tab, tries) {
        leads.formEntries(tab).onSuccess {
            rows = it
            error = null
        }.onFailure { error = it.message }
    }
    fun act(ids: List<String>, action: String) {
        busy = true
        scope.launch {
            leads.formReview(ids, action).onSuccess {
                marked = marked - ids.toSet()
                tries++
            }.onFailure { error = it.message }
            busy = false
        }
    }
    FormInboxBody(
        tab = tab,
        rows = rows,
        error = error,
        marked = marked,
        busy = busy,
        canBlock = canBlock,
        onTab = {
            tab = it
            rows = null
            marked = emptySet()
        },
        onMark = { id -> marked = if (id in marked) marked - id else marked + id },
        onAct = { ids, action -> if (action == "reject_block") confirmBlock = ids else act(ids, action) },
        onRetry = { tries++ },
        onBack = onBack
    )
    confirmBlock?.let { ids ->
        AlertDialog(
            onDismissRequest = { confirmBlock = null },
            title = { Text(stringResource(S.string.mt_form_block_q)) },
            text = { Text(stringResource(S.string.mt_form_block_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmBlock = null
                    act(ids, "reject_block")
                }) { Text(stringResource(S.string.mt_form_reject_block)) }
            },
            dismissButton = { TextButton(onClick = { confirmBlock = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

@Composable
internal fun FormInboxBody(
    tab: String,
    rows: List<FormEntry>?,
    error: String?,
    marked: Set<String>,
    busy: Boolean,
    canBlock: Boolean,
    onTab: (String) -> Unit,
    onMark: (String) -> Unit,
    onAct: (List<String>, String) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    now: Instant = Instant.now()
) {
    val c = At.colors
    val held = tab == "held"
    AtScreen(
        stringResource(S.string.mt_form_title),
        onBack = onBack,
        subtitle = stringResource(S.string.mt_form_sub),
        bottomBar = if (held && marked.isNotEmpty()) {
            {
                BottomActionBar {
                    Text(
                        stringResource(S.string.mt_form_marked, marked.size),
                        style = At.type.bodySmall,
                        color = c.textMuted,
                        modifier = Modifier.weight(1f)
                    )
                    AtButton(stringResource(S.string.mt_form_reject), {
                        onAct(marked.toList(), "reject")
                    }, kind = ButtonKind.Outline, enabled = !busy)
                    AtButton(stringResource(S.string.mt_form_approve), { onAct(marked.toList(), "approve") }, enabled = !busy)
                }
            }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Segmented(
                listOf(
                    "held" to
                        if (held &&
                            rows != null
                        ) {
                            stringResource(S.string.mt_form_tab_held_n, rows.size)
                        } else {
                            stringResource(S.string.mt_form_tab_held)
                        },
                    "dropped" to stringResource(S.string.mt_form_tab_dropped),
                    "approved" to stringResource(S.string.mt_form_tab_approved)
                ),
                tab,
                onSelect = onTab
            )
            if (error != null) LoadError(error, onRetry)
            if (rows == null && error == null) Loading()
            if (rows?.isEmpty() == true) {
                EmptyState(stringResource(if (held) S.string.mt_form_none else S.string.mt_form_none_tab), icon = AtIcons.ShieldCheck)
            }
            rows?.forEach { e ->
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (held || tab == "dropped") Checkbox(checked = e.id in marked, onCheckedChange = { onMark(e.id) })
                        Column(Modifier.weight(1f)) {
                            Text(e.name ?: "—", style = At.type.name, color = c.text)
                            Text(
                                listOfNotNull(e.phone, stringResource(formLabel(e.formKey)), agoText(e.createdAt, now)).joinToString(" · "),
                                style = At.type.caption,
                                color = c.textMuted
                            )
                        }
                        Pill(
                            stringResource(if (e.score >= 70) S.string.mt_form_junk else S.string.mt_form_doubtful),
                            if (e.score >= 70) c.danger else c.warn
                        )
                    }
                    if (e.reasons.isNotEmpty()) {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            e.reasons.take(3).forEach { Pill(stringResource(reasonLabel(it)), c.neutral, bold = false) }
                        }
                    }
                    e.note?.takeIf { it.isNotBlank() }?.let { Text("“$it”", style = At.type.bodySmall, color = c.text, maxLines = 2) }
                    if (tab == "dropped") {
                        e.deletedInDays?.let {
                            Text(stringResource(S.string.mt_form_deleted_in, it), style = At.type.caption, color = c.textMuted)
                        }
                    }
                    if (tab != "approved") {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            AtButton(stringResource(S.string.mt_form_approve), {
                                onAct(listOf(e.id), "approve")
                            }, compact = true, enabled = !busy)
                            AtButton(
                                stringResource(S.string.mt_form_reject),
                                { onAct(listOf(e.id), "reject") },
                                kind = ButtonKind.Outline,
                                compact = true,
                                enabled = !busy
                            )
                            if (canBlock && e.phone != null) {
                                AtButton(
                                    stringResource(S.string.mt_form_reject_block),
                                    { onAct(listOf(e.id), "reject_block") },
                                    kind = ButtonKind.DangerOutline,
                                    compact = true,
                                    enabled = !busy
                                )
                            }
                        }
                    }
                }
            }
            if (tab == "dropped") Text(stringResource(S.string.mt_form_dropped_note), style = At.type.caption, color = c.textMuted)
        }
    }
}

private fun formLabel(key: String): Int = if (key == "public_refer") S.string.mt_form_refer else S.string.mt_form_apply

private fun reasonLabel(r: String): Int = when (r) {
    "bad_name" -> S.string.mt_reason_bad_name
    "blocked_word" -> S.string.mt_reason_blocked_word
    "link_in_note" -> S.string.mt_reason_link
    "busy_device", "device_limit" -> S.string.mt_reason_busy_device
    "number_other_name" -> S.string.mt_reason_number_other
    "disposable_email" -> S.string.mt_reason_email
    "too_fast" -> S.string.mt_reason_too_fast
    "code_not_sent" -> S.string.mt_reason_code_not_sent
    else -> S.string.mt_reason_other
}

// ---------------------------------------------------------------------------------------------
// Speed check (§1.20 review, platform flag `speed_check`)
// ---------------------------------------------------------------------------------------------

@Composable
fun SpeedCheckScreen(leads: LeadRepository, notifications: NotificationRepository, me: String?, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var steps by remember { mutableStateOf<List<SpeedStep>>(emptyList()) }
    var running by remember { mutableStateOf(false) }
    var runs by remember { mutableIntStateOf(0) }
    var sent by remember { mutableStateOf<Boolean?>(null) }
    var sending by remember { mutableStateOf(false) }
    val network = networkName(context)
    LaunchedEffect(runs) {
        running = true
        sent = null
        val done = mutableListOf<SpeedStep>()
        suspend fun time(key: String, call: suspend () -> Result<*>) {
            var ok = true
            val ms = measureTimeMillis { ok = call().isSuccess }
            done += SpeedStep(key, ms, ok)
            steps = done.toList()
        }
        steps = emptyList()
        time("ping") { notifications.unreadCounts() }
        time("home") { leads.homeSummary() }
        time("lists") { leads.lookups() }
        time("leads") { leads.page(LeadQuery(), me, 0) }
        time("calls") { leads.dueCalls(false) }
        running = false
    }
    SpeedCheckBody(
        steps = steps,
        running = running,
        network = network,
        sent = sent,
        sending = sending,
        onAgain = { runs++ },
        onSend = {
            sending = true
            scope.launch {
                val text = SpeedRules.report(steps, network, BuildConfig.VERSION_NAME, "${Build.MANUFACTURER} ${Build.MODEL}")
                sent = leads.supportSend(text, topicKind = "bug", info = mapOf("source" to "speed_check")).isSuccess
                sending = false
            }
        },
        onBack = onBack
    )
}

private fun networkName(context: Context): String {
    val cm = context.getSystemService(ConnectivityManager::class.java) ?: return "unknown"
    val caps = runCatching { cm.getNetworkCapabilities(cm.activeNetwork) }.getOrNull() ?: return "offline"
    return when {
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile data"
        else -> "other"
    }
}

@Composable
internal fun SpeedCheckBody(
    steps: List<SpeedStep>,
    running: Boolean,
    network: String,
    sent: Boolean?,
    sending: Boolean,
    onAgain: () -> Unit,
    onSend: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.mt_speed_title),
        onBack = onBack,
        subtitle = stringResource(S.string.mt_speed_sub),
        bottomBar = {
            BottomActionBar {
                AtButton(
                    stringResource(S.string.mt_speed_again),
                    onAgain,
                    Modifier.weight(1f),
                    kind = ButtonKind.Outline,
                    enabled = !running
                )
                AtButton(
                    stringResource(S.string.mt_speed_send),
                    onSend,
                    Modifier.weight(1f),
                    icon = AtIcons.Send,
                    enabled = !running && !sending && steps.isNotEmpty() && sent != true
                )
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtCard {
                Column(
                    Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    if (running) {
                        CircularProgressIndicator()
                        Text(stringResource(S.string.mt_speed_running), style = At.type.bodySmall, color = c.textMuted)
                    } else {
                        val g = SpeedRules.overall(steps)
                        Text(stringResource(gradeLabel(g)), style = At.type.title, color = gradeTone(g).fg)
                        Text(
                            stringResource(S.string.mt_speed_total, steps.sumOf { it.ms } / 1000.0, network),
                            style = At.type.bodySmall,
                            color = c.textMuted,
                            textAlign = TextAlign.Center
                        )
                    }
                }
            }
            if (steps.isNotEmpty()) {
                AtCard {
                    val max = maxOf(2000L, steps.maxOf { it.ms })
                    steps.forEach { s ->
                        val g = if (s.ok) SpeedRules.grade(s.ms) else SpeedRules.Grade.SLOW
                        Column(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(stringResource(stepLabel(s.key)), style = At.type.body, color = c.text, modifier = Modifier.weight(1f))
                                Text(
                                    if (s.ok) {
                                        stringResource(
                                            S.string.mt_speed_ms,
                                            s.ms.toInt()
                                        )
                                    } else {
                                        stringResource(S.string.mt_speed_failed)
                                    },
                                    style = At.type.label,
                                    color = gradeTone(g).fg
                                )
                            }
                            Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(c.divider)) {
                                Box(
                                    Modifier.fillMaxWidth((s.ms.toFloat() / max).coerceIn(0.02f, 1f))
                                        .height(6.dp).clip(RoundedCornerShape(3.dp)).background(gradeTone(g).fg)
                                )
                            }
                        }
                    }
                }
            }
            when (sent) {
                true -> Banner(stringResource(S.string.mt_speed_sent), c.ok, icon = AtIcons.CircleCheck)
                false -> Banner(stringResource(S.string.mt_speed_send_failed), c.danger, icon = AtIcons.TriangleAlert)
                null -> {}
            }
            Text(stringResource(S.string.mt_speed_note), style = At.type.caption, color = c.textMuted)
        }
    }
}

private fun gradeLabel(g: SpeedRules.Grade): Int = when (g) {
    SpeedRules.Grade.FAST -> S.string.mt_speed_fast
    SpeedRules.Grade.OK -> S.string.mt_speed_ok
    SpeedRules.Grade.SLOW -> S.string.mt_speed_slow
}

@Composable
private fun gradeTone(g: SpeedRules.Grade): Tone = when (g) {
    SpeedRules.Grade.FAST -> At.colors.ok
    SpeedRules.Grade.OK -> At.colors.warn
    SpeedRules.Grade.SLOW -> At.colors.danger
}

private fun stepLabel(key: String): Int = when (key) {
    "ping" -> S.string.mt_step_ping
    "home" -> S.string.mt_step_home
    "lists" -> S.string.mt_step_lists
    "leads" -> S.string.mt_step_leads
    else -> S.string.mt_step_calls
}
