package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Switch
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AcademicYear
import com.sparcleads.atracker.core.model.AdmissionBatch
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.SectionRef
import com.sparcleads.atracker.core.model.StudentIdRule
import com.sparcleads.atracker.core.model.YearLevel
import com.sparcleads.atracker.core.model.YearLevels
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import java.time.LocalDate
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

private fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull

private fun JsonObject.bool(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default

private fun JsonObject.obj(key: String): JsonObject = this[key] as? JsonObject ?: JsonObject(emptyMap())

private fun JsonObject.plus(key: String, value: JsonElement) = JsonObject(this + (key to value))

/** A who-rule as one of three simple choices: everyone, admins and Team Leads, admins only. */
internal fun whoKey(rule: JsonObject): String = when (rule.str("mode") ?: "all") {
    "all" -> "all"
    "roles" -> {
        val roles = (rule["roles"] as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
        if ("team_lead" in roles) "leads" else "admins"
    }
    else -> "custom"
}

internal fun whoRule(key: String): JsonObject = when (key) {
    "all" -> buildJsonObject { put("mode", "all") }
    "leads" -> JsonObject(
        mapOf(
            "mode" to JsonPrimitive("roles"),
            "roles" to JsonArray(listOf(JsonPrimitive("admin"), JsonPrimitive("team_lead")))
        )
    )
    else -> JsonObject(mapOf("mode" to JsonPrimitive("roles"), "roles" to JsonArray(listOf(JsonPrimitive("admin")))))
}

/** How a pattern looks with this year, the course code SCI and the number 1 (the server's ref_format). */
internal fun samplePattern(pattern: String, year: Int): String {
    val zeros = Regex("\\{(0+)\\}").find(pattern)?.groupValues?.get(1)
    var out = pattern
        .replace("{YYYY}", year.toString())
        .replace("{YY}", (year % 100).toString().padStart(2, '0'))
        .replace("{SESSION}", "$year-" + ((year + 1) % 100).toString().padStart(2, '0'))
        .replace("{CODE}", "SCI")
    out = if (zeros == null) out + "1" else out.replace("{$zeros}", "1".padStart(zeros.length, '0'))
    return out
}

@Composable
internal fun Toggle(title: String, checked: Boolean, hint: String? = null, onChange: (Boolean) -> Unit) {
    ListLine(title = title, sub = hint, onClick = { onChange(!checked) }) {
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

@Composable
internal fun Picker(title: String, options: List<Pair<String, String>>, selected: String, onPick: (String) -> Unit) {
    Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, style = At.type.body, color = At.colors.textBody)
        Segmented(options, selected = selected, onSelect = onPick)
    }
}

/**
 * Settings → Admission rules (§3.3 1.8, mockup #98): who may admit and cancel, batches and seats,
 * the student ID, and the sections of each batch (§3.6 4.6).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AdmissionRulesScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.settings().onSuccess { all ->
            all["admission"]?.let { (v, ver) ->
                cfg = v
                version = ver
            } ?: run { cfg = JsonObject(emptyMap()) }
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.adm_rules_title), onBack = onBack)
        val a = cfg
        if (a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun edit(key: String, value: JsonElement) {
            cfg = a.plus(key, value)
            saved = false
        }
        val sid = a.obj("student_id")
        fun editId(key: String, value: String) = edit("student_id", sid.plus(key, JsonPrimitive(value)))
        val idMode = sid.str("mode") ?: "auto"
        val pattern = sid.str("pattern") ?: "{YY}{000}"
        val patternOk = Regex("\\{0+\\}").containsMatchIn(pattern) && pattern.length <= 40
        val who = listOf(
            "all" to stringResource(S.string.adm_who_all),
            "leads" to stringResource(S.string.adm_who_leads),
            "admins" to stringResource(S.string.adm_who_admins)
        )
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            CapText(stringResource(S.string.adm_who))
            RowGroup(
                rows = listOf<@Composable () -> Unit>(
                    { Picker(stringResource(S.string.adm_who_mark), who, whoKey(a.obj("mark"))) { edit("mark", whoRule(it)) } },
                    {
                        Picker(
                            stringResource(S.string.adm_who_cancel),
                            who.drop(1),
                            whoKey(a.obj("cancel")).takeIf { it != "all" } ?: "admins"
                        ) {
                            edit("cancel", whoRule(it))
                        }
                    }
                )
            )
            CapText(stringResource(S.string.adm_batches))
            RowGroup(
                rows = listOf<@Composable () -> Unit>(
                    {
                        Toggle(stringResource(S.string.adm_batch_required), a.bool("batch_required", false)) {
                            edit("batch_required", JsonPrimitive(it))
                        }
                    },
                    {
                        Toggle(
                            stringResource(S.string.adm_overbooking),
                            a.bool("allow_overbooking", false),
                            stringResource(S.string.adm_overbooking_hint)
                        ) { edit("allow_overbooking", JsonPrimitive(it)) }
                    }
                )
            )
            CapText(stringResource(S.string.admit_id))
            RowGroup(
                rows = buildList<@Composable () -> Unit> {
                    add {
                        Picker(
                            stringResource(S.string.adm_id_how),
                            listOf(
                                "auto" to stringResource(S.string.adm_id_auto),
                                "manual" to stringResource(S.string.adm_id_manual),
                                "off" to stringResource(S.string.adm_id_off)
                            ),
                            idMode
                        ) { editId("mode", it) }
                    }
                    if (idMode == "auto") {
                        add {
                            Column(
                                Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                OutlinedTextField(
                                    value = pattern,
                                    onValueChange = { editId("pattern", it.take(40)) },
                                    label = { Text(stringResource(S.string.adm_pattern)) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                Text(
                                    if (patternOk) {
                                        stringResource(S.string.adm_pattern_sample, samplePattern(pattern, LocalDate.now().year))
                                    } else {
                                        stringResource(S.string.adm_pattern_bad)
                                    },
                                    style = At.type.bodySmall,
                                    color = if (patternOk) c.textMuted else c.danger.fg
                                )
                                Text(stringResource(S.string.adm_pattern_help), style = At.type.bodySmall, color = c.textMuted)
                            }
                        }
                        add {
                            Picker(
                                stringResource(S.string.adm_year_from),
                                listOf(
                                    "admission" to stringResource(S.string.adm_year_admission),
                                    "batch" to stringResource(S.string.adm_year_batch)
                                ),
                                sid.str("year_from") ?: "admission"
                            ) { editId("year_from", it) }
                        }
                    }
                }
            )
            if (idMode == "auto") StudentIdRules(repo, lookups, pattern)
            CapText(stringResource(S.string.papers_title))
            RowGroup(
                rows = listOf<@Composable () -> Unit>({
                    Picker(
                        stringResource(S.string.adm_papers_rule),
                        listOf(
                            "block" to stringResource(S.string.adm_papers_block),
                            "warn" to stringResource(S.string.adm_papers_warn),
                            "allow" to stringResource(S.string.adm_papers_allow)
                        ),
                        a.str("papers_on_admit") ?: "warn"
                    ) { edit("papers_on_admit", JsonPrimitive(it)) }
                })
            )
            ApplicantAndWaitlist(repo)
            SectionsEditor(repo, lookups)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.asg_saved), c.ok, icon = AtIcons.CircleCheck)
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.common_save),
                {
                    busy = true
                    error = null
                    scope.launch {
                        repo.setSetting("admission", a, version).onSuccess {
                            saved = true
                            reload++
                        }.onFailure { error = it.message }
                        busy = false
                    }
                },
                Modifier.weight(1f),
                enabled = !busy && (idMode != "auto" || patternOk)
            )
        }
    }
}

/**
 * Who applies (§3.1 0.9.2 item 3: the person, or a child with guardians) and the waitlist
 * (§3.1 0.9.2 item 1: on or off, how long a freed seat is held). Each change saves at once.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ApplicantAndWaitlist(repo: LeadRepository) {
    val scope = rememberCoroutineScope()
    var all by remember { mutableStateOf<Map<String, Pair<JsonObject, Int>>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    LaunchedEffect(reload) { repo.settings().onSuccess { all = it }.onFailure { error = it.message } }
    val m = all ?: return
    fun save(key: String, value: JsonObject) {
        scope.launch {
            repo.setSetting(key, value, m[key]?.second ?: 0).onSuccess { reload++ }.onFailure { error = it.message }
        }
    }
    val applicant = m["applicant"]?.first ?: JsonObject(emptyMap())
    val wait = m["waitlist"]?.first ?: JsonObject(emptyMap())
    CapText(stringResource(S.string.adm_applicant))
    RowGroup(
        rows = listOf<@Composable () -> Unit>({
            Picker(
                stringResource(S.string.adm_applicant_hint),
                listOf("self" to stringResource(S.string.adm_applicant_self), "child" to stringResource(S.string.adm_applicant_child)),
                applicant.str("model") ?: "self"
            ) { save("applicant", JsonObject(applicant + ("model" to JsonPrimitive(it)))) }
        })
    )
    CapText(stringResource(S.string.wl_title))
    val on = (wait["enabled"] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: true
    RowGroup(
        rows = listOf<@Composable () -> Unit>({
            Toggle(stringResource(S.string.adm_waitlist_on), on, stringResource(S.string.adm_waitlist_on_hint)) {
                save("waitlist", JsonObject(wait + ("enabled" to JsonPrimitive(it))))
            }
        })
    )
    if (on) {
        val hours = (wait["offer_hours"] as? JsonPrimitive)?.content?.toIntOrNull() ?: 48
        Text(stringResource(S.string.adm_waitlist_hold), style = At.type.bodySmall, color = At.colors.textMuted)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(12, 24, 48, 72).forEach { h ->
                FilterPill(stringResource(S.string.adm_hours, h), selected = hours == h, onClick = {
                    save("waitlist", JsonObject(wait + ("offer_hours" to JsonPrimitive(h))))
                })
            }
        }
    }
    error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
}

/**
 * Student ID rules (§3.5, D272): for one course at a time, the course itself, each batch and each section can have
 * its own pattern or number range, or use the wider rule. Each change saves at once (`student_id_rule_save`).
 */
@Composable
private fun StudentIdRules(repo: LeadRepository, lookups: Lookups, general: String) {
    val scope = rememberCoroutineScope()
    val courses = lookups.courses.filter { it.isActive }
    var course by remember { mutableStateOf(courses.firstOrNull()?.id) }
    var batches by remember { mutableStateOf<List<AdmissionBatch>?>(null) }
    var rules by remember { mutableStateOf<List<StudentIdRule>>(emptyList()) }
    var reload by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    // (level, id, name) being edited
    var editing by remember { mutableStateOf<Triple<String, String, String>?>(null) }
    LaunchedEffect(reload) { repo.studentIdRules().onSuccess { rules = it }.onFailure { error = it.message } }
    LaunchedEffect(course) {
        batches = null
        course?.let { batches = repo.admissionBatches(it).getOrDefault(emptyList()) }
    }
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CapText(stringResource(S.string.sid_rules))
        if (courses.isEmpty()) return@Column
        ChoiceButton("", courses.map { it.id to it.displayName() }, course, null, Modifier.fillMaxWidth()) { course = it }
        val cid = course ?: return@Column
        val courseName = courses.firstOrNull { it.id == cid }?.displayName().orEmpty()
        val places = buildList {
            add(Triple("course", cid, stringResource(S.string.sid_whole_course)) to 0)
            batches.orEmpty().forEach { b ->
                add(Triple("batch", b.id, b.name) to 1)
                b.sections.forEach { sec -> add(Triple("section", sec.id, b.name + " · " + sec.name) to 2) }
            }
        }
        RowGroup(
            rows = places.map<Pair<Triple<String, String, String>, Int>, @Composable () -> Unit> { (place, depth) ->
                {
                    val own = StudentIdRule.at(rules, place.first, place.second)
                    ListLine(
                        title = place.third,
                        sub = ruleText(own) ?: stringResource(S.string.sid_uses_wider),
                        onClick = { editing = place },
                        modifier = Modifier.padding(start = (depth * 16).dp)
                    ) {
                        if (own !=
                            null
                        ) {
                            Pill(
                                stringResource(
                                    if (own.kind ==
                                        "range"
                                    ) {
                                        S.string.sid_kind_range
                                    } else {
                                        S.string.sid_kind_pattern
                                    }
                                ),
                                c.info
                            )
                        }
                    }
                }
            }
        )
        if (batches == null) CircularProgressIndicator()
        Text(stringResource(S.string.sid_rules_hint), style = At.type.bodySmall, color = c.textMuted)
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        editing?.let { place ->
            StudentIdRuleSheet(place, courseName, StudentIdRule.at(rules, place.first, place.second), general, onDismiss = {
                editing = null
            }) { kind, pattern, start, end, done ->
                scope.launch {
                    repo.saveStudentIdRule(place.first, place.second, kind, pattern, start, end)
                        .onSuccess {
                            editing = null
                            error = null
                            reload++
                        }
                        .onFailure { done(it.message) }
                }
            }
        }
    }
}

@Composable
private fun ruleText(r: StudentIdRule?): String? = when {
    r == null -> null
    r.kind == "range" -> stringResource(S.string.sid_range_x, r.rangeStart?.toString().orEmpty(), r.rangeEnd?.toString().orEmpty())
    else -> stringResource(S.string.sid_pattern_x, r.pattern.orEmpty())
}

@Composable
private fun StudentIdRuleSheet(
    place: Triple<String, String, String>,
    courseName: String,
    own: StudentIdRule?,
    general: String,
    onDismiss: () -> Unit,
    onSave: (String, String?, Long?, Long?, (String?) -> Unit) -> Unit
) {
    val c = At.colors
    var kind by remember { mutableStateOf(own?.kind ?: "inherit") }
    var pattern by remember { mutableStateOf(own?.pattern ?: general) }
    var start by remember { mutableStateOf(own?.rangeStart?.toString().orEmpty()) }
    var end by remember { mutableStateOf(own?.rangeEnd?.toString().orEmpty()) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val problem = StudentIdRule.problem(kind, pattern, start, end)
    AtSheet(
        title = place.third,
        subtitle = courseName,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && problem == null, onClick = {
                busy = true
                onSave(
                    kind,
                    pattern.trim().takeIf { kind == "pattern" },
                    start.trim().toLongOrNull().takeIf { kind == "range" },
                    end.trim().toLongOrNull().takeIf { kind == "range" }
                ) { e ->
                    error = e
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        Segmented(
            listOf(
                "inherit" to stringResource(S.string.sid_kind_inherit),
                "pattern" to stringResource(S.string.sid_kind_pattern),
                "range" to stringResource(S.string.sid_kind_range)
            ),
            selected = kind,
            onSelect = { kind = it }
        )
        when (kind) {
            "pattern" -> {
                OutlinedTextField(
                    value = pattern,
                    onValueChange = { pattern = it.take(40) },
                    label = { Text(stringResource(S.string.adm_pattern)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Text(
                    if (problem == null) {
                        stringResource(S.string.adm_pattern_sample, samplePattern(pattern, LocalDate.now().year))
                    } else {
                        stringResource(S.string.adm_pattern_bad)
                    },
                    style = At.type.bodySmall,
                    color = if (problem == null) c.textMuted else c.danger.fg
                )
                Text(stringResource(S.string.adm_pattern_help), style = At.type.bodySmall, color = c.textMuted)
            }
            "range" -> {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = start,
                        onValueChange = { v -> start = v.latinDigits().filter { it.isDigit() }.take(12) },
                        label = { Text(stringResource(S.string.sid_first)) },
                        singleLine = true,
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                            keyboardType = androidx.compose.ui.text.input.KeyboardType.Number
                        ),
                        modifier = Modifier.weight(1f)
                    )
                    OutlinedTextField(
                        value = end,
                        onValueChange = { v -> end = v.latinDigits().filter { it.isDigit() }.take(12) },
                        label = { Text(stringResource(S.string.sid_last)) },
                        singleLine = true,
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                            keyboardType = androidx.compose.ui.text.input.KeyboardType.Number
                        ),
                        modifier = Modifier.weight(1f)
                    )
                }
                Text(
                    stringResource(if (problem == null) S.string.sid_range_hint else S.string.sid_range_bad),
                    style = At.type.bodySmall,
                    color = if (problem == null || start.isBlank() || end.isBlank()) c.textMuted else c.danger.fg
                )
            }
            else -> Text(stringResource(S.string.sid_rules_hint), style = At.type.bodySmall, color = c.textMuted)
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    }
}

/** Sections of the batches of one course (§3.6 4.6): add, rename, switch off. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SectionsEditor(repo: LeadRepository, lookups: Lookups) {
    val scope = rememberCoroutineScope()
    val courses = lookups.courses.filter { it.isActive }
    var course by remember { mutableStateOf(courses.firstOrNull()?.id) }
    var batches by remember { mutableStateOf<List<AdmissionBatch>?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    // (batch, section or null for a new one)
    var editing by remember { mutableStateOf<Pair<AdmissionBatch, SectionRef?>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(course, reload) {
        batches = null
        course?.let { batches = repo.admissionBatches(it).getOrDefault(emptyList()) }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CapText(stringResource(S.string.adm_sections))
        if (courses.isEmpty()) {
            Text(stringResource(S.string.admit_no_courses), style = At.type.bodySmall, color = At.colors.textMuted)
            return@Column
        }
        ChoiceButton("", courses.map { it.id to it.displayName() }, course, null, Modifier.fillMaxWidth()) { course = it }
        val list = batches
        when {
            list == null -> CircularProgressIndicator()
            list.isEmpty() -> Text(stringResource(S.string.admit_no_batches), style = At.type.bodySmall, color = At.colors.textMuted)
            else -> RowGroup(
                rows = list.map<AdmissionBatch, @Composable () -> Unit> { b ->
                    {
                        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(b.name, style = At.type.name, modifier = Modifier.weight(1f))
                                b.seatCapacity?.let { Pill(stringResource(S.string.adm_seats_n, b.taken, it), At.colors.neutral) }
                            }
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                b.sections.forEach { s -> FilterPill(s.name, selected = false, onClick = { editing = b to s }) }
                                FilterPill(stringResource(S.string.adm_add_section), selected = false, onClick = {
                                    editing = b to null
                                }, icon = AtIcons.Plus)
                            }
                        }
                    }
                }
            )
        }
        Text(stringResource(S.string.adm_sections_hint), style = At.type.bodySmall, color = At.colors.textMuted)
    }
    editing?.let { (b, s) ->
        var name by remember(b.id, s?.id) { mutableStateOf(s?.name.orEmpty()) }
        var busy by remember { mutableStateOf(false) }
        fun save(active: Boolean) {
            busy = true
            error = null
            scope.launch {
                repo.saveSection(s?.id, b.id, name.trim(), active).onSuccess {
                    editing = null
                    reload++
                }.onFailure { error = it.message }
                busy = false
            }
        }
        AtSheet(
            title = stringResource(if (s == null) S.string.adm_add_section else S.string.adm_edit_section),
            subtitle = b.name,
            onDismiss = { editing = null },
            buttons = {
                if (s != null) {
                    OutlinedButton(onClick = { save(false) }, enabled = !busy) { Text(stringResource(S.string.adm_section_off)) }
                } else {
                    OutlinedButton(onClick = { editing = null }) { Text(stringResource(S.string.common_cancel)) }
                }
                Button(enabled = !busy && name.isNotBlank(), onClick = { save(true) }) { Text(stringResource(S.string.common_save)) }
            }
        ) {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(40) },
                placeholder = { Text(stringResource(S.string.adm_section_hint)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            error?.let { Text(it, color = At.colors.danger.fg) }
        }
    }
}

/** Settings → Academic years (§3.2 0.10.1): the list, add and change a year, make one current. */
@Composable
fun AcademicYearsScreen(repo: LeadRepository, canClose: Boolean, onWaitlist: () -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var years by remember { mutableStateOf<List<AcademicYear>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<AcademicYear?>(null) }
    var adding by remember { mutableStateOf(false) }
    var actions by remember { mutableStateOf<AcademicYear?>(null) }
    var nextFrom by remember { mutableStateOf<AcademicYear?>(null) }
    var closing by remember { mutableStateOf<AcademicYear?>(null) }
    var reopenAsked by remember { mutableStateOf(false) }
    var levels by remember { mutableStateOf(YearLevels()) }
    var pickLevel by remember { mutableStateOf<YearLevel?>(null) }
    var moving by remember { mutableStateOf<AcademicYear?>(null) }
    LaunchedEffect(reload) {
        repo.yearLevels().onSuccess { levels = it }
        repo.academicYears().onSuccess { years = it }.onFailure { error = it.message }
    }
    closing?.let { y ->
        CloseYearScreen(repo, y, onDone = {
            closing = null
            reload++
        }, onBack = { closing = null })
        return
    }
    BackHandler(onBack = onBack)
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.years_title), onBack = onBack, subtitle = stringResource(S.string.years_subtitle))
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val list = years
            when {
                list == null && error == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                list.isNullOrEmpty() -> EmptyState(stringResource(S.string.years_none), icon = AtIcons.CalendarDays)
                else -> RowGroup(
                    rows = list.map<AcademicYear, @Composable () -> Unit> { y ->
                        {
                            ListLine(
                                title = y.name,
                                sub = "${y.startDate} → ${y.endDate} · " + stringResource(S.string.years_counts, y.leads, y.admitted),
                                onClick = { actions = y }
                            ) {
                                y.level?.let { Pill(it, c.info) }
                                if (y.isCurrent) Pill(stringResource(S.string.years_current), c.ok)
                                if (y.status != "open") Pill(yearStatus(y.status), if (y.status == "planning") c.info else c.neutral)
                            }
                        }
                    }
                )
            }
            if (levels.useful) YearLevelList(levels, onOpen = { pickLevel = it })
            RowGroup(
                rows = listOf<@Composable () -> Unit>({
                    ListLine(
                        stringResource(S.string.wl_title),
                        stringResource(S.string.wl_subtitle),
                        leading = { androidx.compose.material3.Icon(AtIcons.Clock, null, tint = c.textMuted) },
                        onClick = onWaitlist
                    )
                })
            )
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (reopenAsked) Banner(stringResource(S.string.appr_year_sent), c.warn, icon = AtIcons.ShieldCheck)
            Text(stringResource(S.string.years_hint), style = At.type.bodySmall, color = c.textMuted)
        }
        BottomActionBar {
            AtButton(stringResource(S.string.years_add), { adding = true }, Modifier.weight(1f), icon = AtIcons.Plus)
        }
    }
    actions?.let { y ->
        YearActionsSheet(
            y,
            canClose,
            onEdit = {
                actions = null
                editing = y
            },
            onNext = {
                actions = null
                nextFrom = y
            },
            onOpenAdmission = {
                actions = null
                scope.launch {
                    repo.yearOpen(y.id, makeCurrent = true).onSuccess { reload++ }.onFailure { error = it.message }
                }
            },
            onClose = {
                actions = null
                closing = y
            },
            onMoveLevel = {
                actions = null
                moving = y
            },
            onDismiss = { actions = null }
        )
    }
    pickLevel?.let { v ->
        LevelClassesSheet(repo, levels, v, onDone = {
            pickLevel = null
            reload++
        }, onDismiss = { pickLevel = null })
    }
    moving?.let { y ->
        MoveLevelSheet(repo, y, onDone = {
            moving = null
            reload++
        }, onDismiss = { moving = null })
    }
    nextFrom?.let { y ->
        NextYearSheet(repo, y, onDone = {
            nextFrom = null
            reload++
        }, onDismiss = { nextFrom = null })
    }
    if (adding || editing != null) {
        YearSheet(
            year = editing,
            canClose = canClose,
            levels = levels,
            save = { row ->
                val was = editing
                repo.saveAcademicYear(was?.id, row).map { id ->
                    // Reopening a closed year may wait for an approval flow (§3.14): the year stays closed until then
                    reopenAsked = was?.status == "closed" && (row["status"] as? JsonPrimitive)?.content != "closed" &&
                        repo.academicYears().getOrNull()?.find { it.id == id }?.status == "closed"
                }
            },
            makeCurrent = { id -> repo.setCurrentYear(id) },
            onDone = {
                adding = false
                editing = null
                reload++
            },
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }
}

@Composable
private fun yearStatus(s: String) = stringResource(
    when (s) {
        "planning" -> S.string.years_s_planning
        "closed" -> S.string.years_s_closed
        "archived" -> S.string.years_s_archived
        else -> S.string.years_s_open
    }
)

@Composable
private fun YearSheet(
    year: AcademicYear?,
    canClose: Boolean,
    levels: YearLevels,
    save: suspend (JsonObject) -> Result<Unit>,
    makeCurrent: suspend (String) -> Result<Unit>,
    onDone: () -> Unit,
    onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val next = LocalDate.now().year + 1
    var name by remember { mutableStateOf(year?.name ?: next.toString()) }
    var start by remember { mutableStateOf(year?.startDate ?: "$next-01-01") }
    var end by remember { mutableStateOf(year?.endDate ?: "$next-12-31") }
    var opens by remember { mutableStateOf(year?.admissionOpens.orEmpty()) }
    var closes by remember { mutableStateOf(year?.admissionCloses.orEmpty()) }
    var status by remember { mutableStateOf(year?.status ?: "planning") }
    var level by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val statuses = buildList {
        add("planning" to yearStatus("planning"))
        add("open" to yearStatus("open"))
        if (canClose || year?.status == "closed") add("closed" to yearStatus("closed"))
    }
    AtSheet(
        title = stringResource(if (year == null) S.string.years_add else S.string.years_edit),
        onDismiss = onDismiss,
        buttons = {
            if (year != null && !year.isCurrent && year.status in listOf("planning", "open")) {
                OutlinedButton(enabled = !busy, onClick = {
                    busy = true
                    scope.launch {
                        makeCurrent(year.id).onSuccess { onDone() }.onFailure { error = it.message }
                        busy = false
                    }
                }) { Text(stringResource(S.string.years_make_current)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && name.isNotBlank(), onClick = {
                busy = true
                error = null
                val row = buildJsonObject {
                    put("name", name.trim())
                    put("start_date", start.trim())
                    put("end_date", end.trim())
                    put("admission_opens", opens.trim().ifEmpty { null })
                    put("admission_closes", closes.trim().ifEmpty { null })
                    put("status", status)
                    // the level is chosen once, with the new year
                    if (year == null) level?.let { put("level_id", it) }
                }
                scope.launch {
                    save(row).onSuccess { onDone() }.onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = { name = it.take(40) },
            label = { Text(stringResource(S.string.years_name)) },
            placeholder = { Text("2026–27") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        if (year == null && levels.useful) YearLevelPick(levels, level, onPick = { level = it })
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            DateField(stringResource(S.string.years_start), start, Modifier.weight(1f)) { start = it }
            DateField(stringResource(S.string.years_end), end, Modifier.weight(1f)) { end = it }
        }
        CapText(stringResource(S.string.years_admission_window))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            DateField(stringResource(S.string.years_opens), opens, Modifier.weight(1f)) { opens = it }
            DateField(stringResource(S.string.years_closes), closes, Modifier.weight(1f)) { closes = it }
        }
        CapText(stringResource(S.string.years_status))
        Segmented(statuses, selected = status, onSelect = { status = it })
        if (status == "closed" && year?.status != "closed") {
            Banner(stringResource(S.string.years_close_hint), At.colors.warn, icon = AtIcons.Lock)
        }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@Composable
private fun DateField(label: String, value: String, modifier: Modifier, onChange: (String) -> Unit) {
    OutlinedTextField(
        value = value,
        onValueChange = { v -> onChange(v.latinDigits().filter { it.isDigit() || it == '-' }.take(10)) },
        label = { Text(label) },
        placeholder = { Text("2027-01-01") },
        singleLine = true,
        modifier = modifier
    )
}
