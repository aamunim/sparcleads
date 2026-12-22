package com.sparcleads.atracker

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AppLockPolicy
import com.sparcleads.atracker.core.model.Branch
import com.sparcleads.atracker.core.model.BrandingForm
import com.sparcleads.atracker.core.model.InstitutionProfile
import com.sparcleads.atracker.core.model.InstitutionRules
import com.sparcleads.atracker.core.model.ModuleRow
import com.sparcleads.atracker.core.model.SecurityForm
import com.sparcleads.atracker.core.model.TermValue
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject

// Settings → Institution (D228): profile, branches, branding, words, modules and the security policy.

private fun bangla() = java.util.Locale.getDefault().language == "bn"

/** The Settings hub tiles that open a screen in this file. */
internal val INSTITUTION_TILES =
    setOf("instprofile", "branches", "branding", "terms", "modules", "securitypolicy", "helpsettings", "dataclosing")

@Composable
internal fun SetLoading() {
    Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

@Composable
internal fun SetLoadFailed(error: String, onRetry: () -> Unit) {
    Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.common_retry), onAction = onRetry)
}

@Composable
internal fun SetField(
    label: String,
    value: String,
    onChange: (String) -> Unit,
    hint: String? = null,
    error: Boolean = false,
    enabled: Boolean = true,
    keyboard: KeyboardType = KeyboardType.Text,
    single: Boolean = true
) {
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        label = { Text(label) },
        singleLine = single,
        enabled = enabled,
        isError = error,
        supportingText = hint?.let { { Text(it) } },
        keyboardOptions = KeyboardOptions(keyboardType = keyboard),
        modifier = Modifier.fillMaxWidth()
    )
}

@Composable
internal fun SetSaveBar(saved: Boolean, enabled: Boolean, busy: Boolean, onSave: () -> Unit) {
    val c = At.colors
    BottomActionBar {
        Text(
            stringResource(if (saved) S.string.acc_saved else S.string.is_save_hint),
            style = At.type.bodySmall,
            color = if (saved) c.ok.fg else c.textMuted,
            modifier = Modifier.weight(1f)
        )
        AtButton(stringResource(S.string.common_save), onSave, enabled = enabled && !busy)
    }
}

/** A row with a title, an optional line under it and a switch. */
@Composable
internal fun SetSwitchLine(title: String, sub: String?, on: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = At.type.name, color = At.colors.text)
            if (sub != null) Text(sub, style = At.type.bodySmall, color = At.colors.textMuted)
        }
        Switch(on, onCheckedChange = onChange, enabled = enabled)
    }
}

// ------------------------------------------------------------------------------------------- Profile

@Composable
fun InstitutionProfileScreen(leads: LeadRepository, onBranding: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var loaded by remember { mutableStateOf<InstitutionProfile?>(null) }
    var form by remember { mutableStateOf<InstitutionProfile?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        leads.institutionProfile().onSuccess {
            loaded = it
            form = it
        }.onFailure { loadError = it.message }
    }
    InstitutionProfileBody(
        form = form,
        changed = form != loaded,
        loadError = loadError,
        busy = busy,
        error = error,
        saved = saved,
        onChange = {
            form = it
            saved = false
        },
        onRetry = {
            loadError = null
            tries++
        },
        onSave = {
            val f = form ?: return@InstitutionProfileBody
            busy = true
            error = null
            scope.launch {
                leads.saveInstitutionProfile(f).onSuccess {
                    loaded = it
                    form = it
                    saved = true
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onBranding = onBranding,
        onBack = onBack
    )
}

@Composable
internal fun InstitutionProfileBody(
    form: InstitutionProfile?,
    changed: Boolean,
    loadError: String?,
    busy: Boolean,
    error: String?,
    saved: Boolean,
    onChange: (InstitutionProfile) -> Unit,
    onRetry: () -> Unit,
    onSave: () -> Unit,
    onBranding: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    var districtOpen by remember { mutableStateOf(false) }
    val problem = form?.let { InstitutionRules.profileProblem(it) }
    AtScreen(
        stringResource(S.string.is_profile_title),
        onBack = onBack,
        subtitle = stringResource(S.string.is_profile_sub),
        bottomBar = if (form?.canEdit == true) {
            { SetSaveBar(saved, changed && problem == null, busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) SetLoadFailed(loadError, onRetry)
            if (form == null && loadError == null) SetLoading()
            if (form != null) {
                val edit = form.canEdit
                AtCard(onClick = if (form.canBrand) onBranding else null) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Monogram(initials(form.name), c.info.fg, 52)
                        Column(Modifier.weight(1f)) {
                            Text(form.nameBn?.ifBlank { null } ?: form.name, style = At.type.title, color = c.text)
                            if (form.canBrand) {
                                Text(stringResource(S.string.is_profile_brand_link), style = At.type.bodySmall, color = c.textMuted)
                            }
                        }
                    }
                }
                if (!edit) Banner(stringResource(S.string.is_read_only), c.info, icon = AtIcons.Info)
                AtCard {
                    SetField(
                        stringResource(S.string.is_name_en),
                        form.name,
                        { onChange(form.copy(name = it.take(120))) },
                        error = problem == "name",
                        enabled = edit
                    )
                    SetField(stringResource(S.string.is_name_bn), form.nameBn.orEmpty(), {
                        onChange(form.copy(nameBn = it.take(120)))
                    }, enabled = edit)
                    SetField(
                        stringResource(S.string.is_short_name),
                        form.shortName.orEmpty(),
                        { onChange(form.copy(shortName = it.take(20))) },
                        hint = stringResource(S.string.is_short_name_hint),
                        enabled = edit && form.canBrand
                    )
                }
                CapText(stringResource(S.string.is_contact), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    SetField(
                        stringResource(S.string.is_phone),
                        form.phone.orEmpty(),
                        { onChange(form.copy(phone = InstitutionRules.digits(it).take(14))) },
                        hint = stringResource(if (problem == "phone") S.string.is_phone_wrong else S.string.is_phone_hint),
                        error = problem == "phone" && !form.phone.isNullOrBlank(),
                        enabled = edit,
                        keyboard = KeyboardType.Phone
                    )
                    SetField(
                        stringResource(S.string.is_email),
                        form.email.orEmpty(),
                        { onChange(form.copy(email = it.take(254))) },
                        error = problem == "email",
                        enabled = edit,
                        keyboard = KeyboardType.Email
                    )
                    SetField(
                        stringResource(S.string.is_address),
                        form.address.orEmpty(),
                        { onChange(form.copy(address = it.take(300))) },
                        enabled = edit,
                        single = false
                    )
                    NavRow(
                        stringResource(S.string.is_district),
                        subtitle = form.district ?: stringResource(S.string.is_district_none),
                        icon = AtIcons.MapPin,
                        tone = c.neutral,
                        onClick = if (edit) ({ districtOpen = true }) else null
                    )
                    SetField(
                        stringResource(S.string.is_website),
                        form.website.orEmpty(),
                        { onChange(form.copy(website = it.take(200))) },
                        error = problem == "website",
                        enabled = edit,
                        keyboard = KeyboardType.Uri
                    )
                }
                CapText(stringResource(S.string.is_money), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    SetField(
                        stringResource(S.string.is_receipt_name),
                        form.receiptName.orEmpty(),
                        { onChange(form.copy(receiptName = it.take(120))) },
                        hint = stringResource(S.string.is_receipt_hint),
                        enabled = edit
                    )
                    NavRow(
                        stringResource(S.string.is_time_zone),
                        subtitle = form.timeZone + " · " + stringResource(S.string.is_time_zone_fixed),
                        icon = AtIcons.Clock,
                        tone = c.neutral
                    )
                }
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            }
        }
    }
    if (districtOpen && form != null) {
        var q by remember { mutableStateOf("") }
        AtSheet(stringResource(S.string.is_district), onDismiss = { districtOpen = false }) {
            AtSearchField(q, { q = it }, stringResource(S.string.is_district_search))
            InstitutionRules.districts.filter { it.contains(q.trim(), ignoreCase = true) }.forEach { d ->
                Text(
                    d,
                    style = At.type.body,
                    color = if (d == form.district) c.info.fg else c.text,
                    fontWeight = if (d == form.district) FontWeight.Bold else null,
                    modifier = Modifier.fillMaxWidth().clickable {
                        onChange(form.copy(district = d))
                        districtOpen = false
                    }.padding(vertical = 8.dp)
                )
            }
        }
    }
}

@Composable
private fun Monogram(text: String, color: Color, size: Int) {
    Box(
        Modifier.size(size.dp).clip(RoundedCornerShape((size / 4).dp)).background(color),
        contentAlignment = Alignment.Center
    ) {
        Text(text.take(3), style = At.type.title, color = Color.White, fontWeight = FontWeight.Bold)
    }
}

// ------------------------------------------------------------------------------------------- Branches

@Composable
fun BranchesScreen(leads: LeadRepository, canModules: Boolean, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var rows by remember { mutableStateOf<List<Branch>?>(null) }
    var moduleOn by remember { mutableStateOf<Boolean?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<Branch?>(null) }
    var adding by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var sheetError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        leads.branchList().onSuccess { rows = it }.onFailure { error = it.message }
        leads.modules().onSuccess { all -> moduleOn = all.firstOrNull { it.key == "branches" }?.on }
    }
    fun reload() {
        tries++
    }
    BranchesBody(
        rows = rows,
        error = error,
        moduleOn = moduleOn,
        canTurnOn = canModules,
        onAdd = {
            sheetError = null
            adding = true
        },
        onEdit = {
            sheetError = null
            editing = it
        },
        onTurnOn = {
            scope.launch {
                leads.setModule("branches", true).onSuccess { moduleOn = true }.onFailure { error = it.message }
            }
        },
        onRetry = {
            error = null
            reload()
        },
        onBack = onBack
    )
    if (adding || editing != null) {
        BranchSheet(
            branch = editing,
            busy = busy,
            error = sheetError,
            onSave = { name, code ->
                busy = true
                sheetError = null
                scope.launch {
                    leads.branchSave(editing?.id, name, code).onSuccess {
                        adding = false
                        editing = null
                        reload()
                    }.onFailure { sheetError = it.message }
                    busy = false
                }
            },
            onActive = { on ->
                val b = editing ?: return@BranchSheet
                busy = true
                sheetError = null
                scope.launch {
                    leads.branchSetActive(b.id, on).onSuccess {
                        editing = null
                        reload()
                    }.onFailure { sheetError = it.message }
                    busy = false
                }
            },
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }
}

@Composable
internal fun BranchesBody(
    rows: List<Branch>?,
    error: String?,
    moduleOn: Boolean?,
    canTurnOn: Boolean,
    onAdd: () -> Unit,
    onEdit: (Branch) -> Unit,
    onTurnOn: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val open = rows?.count { it.active } ?: 0
    val closed = rows?.count { !it.active } ?: 0
    AtScreen(
        stringResource(S.string.is_branches_title),
        onBack = onBack,
        subtitle = rows?.let { stringResource(S.string.is_branches_sub, open, closed) },
        bottomBar = {
            BottomActionBar { AtButton(stringResource(S.string.is_branch_add), onAdd, Modifier.weight(1f), icon = AtIcons.Plus) }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (moduleOn == false) {
                Banner(
                    stringResource(S.string.is_branches_module_off),
                    c.warn,
                    icon = AtIcons.Info,
                    action = if (canTurnOn) stringResource(S.string.is_turn_on) else null,
                    onAction = if (canTurnOn) onTurnOn else null
                )
            }
            if (error != null) SetLoadFailed(error, onRetry)
            if (rows == null && error == null) SetLoading()
            if (rows != null && rows.isEmpty()) {
                Text(stringResource(S.string.is_branches_empty), style = At.type.body, color = c.textMuted)
            }
            if (!rows.isNullOrEmpty()) {
                RowGroup(
                    rows = rows.map<Branch, @Composable () -> Unit> { b ->
                        {
                            NavRow(
                                b.name + (b.code?.let { " · $it" } ?: ""),
                                subtitle = stringResource(S.string.is_branch_line, b.leads, b.teams),
                                icon = AtIcons.Building2,
                                tone = if (b.active) c.ok else c.neutral,
                                trailing = if (b.active) null else ({ Pill(stringResource(S.string.is_branch_closed), c.neutral) }),
                                onClick = { onEdit(b) }
                            )
                        }
                    }
                )
            }
            Text(stringResource(S.string.is_branches_note), style = At.type.caption, color = c.textMuted)
        }
    }
}

@Composable
internal fun BranchSheet(
    branch: Branch?,
    busy: Boolean,
    error: String?,
    onSave: (String, String?) -> Unit,
    onActive: (Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    var name by remember(branch) { mutableStateOf(branch?.name.orEmpty()) }
    var code by remember(branch) { mutableStateOf(branch?.code.orEmpty()) }
    val codeOk = InstitutionRules.branchCode(code) != null
    AtSheet(
        stringResource(if (branch == null) S.string.is_branch_new else S.string.is_branch_edit),
        onDismiss = onDismiss,
        buttons = {
            if (branch != null) {
                AtButton(
                    stringResource(if (branch.active) S.string.is_branch_close else S.string.is_branch_open),
                    { onActive(!branch.active) },
                    kind = if (branch.active) ButtonKind.DangerOutline else ButtonKind.Outline,
                    enabled = !busy
                )
            }
            AtButton(
                stringResource(if (branch == null) S.string.is_branch_add_short else S.string.common_save),
                { onSave(name.trim(), InstitutionRules.branchCode(code)?.ifEmpty { null }) },
                enabled = !busy && name.isNotBlank() && codeOk
            )
        }
    ) {
        SetField(stringResource(S.string.is_branch_name), name, { name = it.take(120) })
        SetField(
            stringResource(S.string.is_branch_code),
            code,
            { code = it.uppercase().take(12) },
            hint = stringResource(S.string.is_branch_code_hint),
            error = !codeOk
        )
        if (branch != null && branch.active) {
            Text(stringResource(S.string.is_branch_close_note), style = At.type.bodySmall, color = At.colors.textMuted)
        }
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

// ------------------------------------------------------------------------------------------- Branding

@Composable
fun BrandingScreen(leads: LeadRepository, institutionId: String, institutionName: String, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    var base by remember { mutableStateOf<Pair<JsonObject, Int>?>(null) }
    var form by remember { mutableStateOf<BrandingForm?>(null) }
    var logo by remember { mutableStateOf<ImageBitmap?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var uploading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        leads.settings().onSuccess { all ->
            val b = all["branding"] ?: (JsonObject(emptyMap()) to 0)
            base = b
            val f = BrandingForm.from(b.first)
            form = f
            f.logoPath?.let { p -> leads.brandingLogo(institutionId, p).onSuccess { logo = decode(it) } }
        }.onFailure { loadError = it.message }
    }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        uploading = true
        error = null
        scope.launch {
            val png = squarePng(context, uri)
            if (png == null) {
                error = context.getString(S.string.is_logo_bad)
            } else {
                leads.brandingLogoUpload(institutionId, png).onSuccess { path ->
                    form = form?.copy(logoPath = path)
                    logo = decode(png)
                    saved = false
                }.onFailure { error = it.message }
            }
            uploading = false
        }
    }
    BrandingBody(
        form = form,
        name = institutionName,
        logo = logo,
        changed = base != null && form != BrandingForm.from(base?.first),
        loadError = loadError,
        busy = busy || uploading,
        uploading = uploading,
        error = error,
        saved = saved,
        onChange = {
            form = it
            saved = false
        },
        onPickLogo = { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
        onRemoveLogo = {
            form = form?.copy(logoPath = null)
            logo = null
            saved = false
        },
        onRetry = {
            loadError = null
            tries++
        },
        onSave = {
            val f = form ?: return@BrandingBody
            val b = base ?: return@BrandingBody
            busy = true
            error = null
            scope.launch {
                val value = f.into(b.first)
                leads.setSetting("branding", value, b.second).onSuccess {
                    base = value to b.second + 1
                    saved = true
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onBack = onBack
    )
}

private fun decode(bytes: ByteArray): ImageBitmap? = runCatching {
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
}.getOrNull()

/** The picked picture cut to a centred square of at most 512 px, as PNG (bucket limit 1 MB). */
private suspend fun squarePng(context: Context, uri: Uri): ByteArray? = withContext(Dispatchers.IO) {
    runCatching {
        val bmp = context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) } ?: return@runCatching null
        val side = minOf(bmp.width, bmp.height)
        if (side < 64) return@runCatching null
        val sq = Bitmap.createBitmap(bmp, (bmp.width - side) / 2, (bmp.height - side) / 2, side, side)
        val out = if (side > 512) Bitmap.createScaledBitmap(sq, 512, 512, true) else sq
        ByteArrayOutputStream().use { s ->
            out.compress(Bitmap.CompressFormat.PNG, 100, s)
            s.toByteArray()
        }.takeIf { it.size <= 1_000_000 }
    }.getOrNull()
}

private fun parseColor(hex: String): Color =
    runCatching { Color(android.graphics.Color.parseColor(hex.trim())) }.getOrDefault(Color(0xFF1D3FA8))

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun BrandingBody(
    form: BrandingForm?,
    name: String,
    logo: ImageBitmap?,
    changed: Boolean,
    loadError: String?,
    busy: Boolean,
    uploading: Boolean,
    error: String?,
    saved: Boolean,
    onChange: (BrandingForm) -> Unit,
    onPickLogo: () -> Unit,
    onRemoveLogo: () -> Unit,
    onRetry: () -> Unit,
    onSave: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    var hex by remember(form?.color) { mutableStateOf(form?.color.orEmpty()) }
    AtScreen(
        stringResource(S.string.is_brand_title),
        onBack = onBack,
        subtitle = stringResource(S.string.is_brand_sub),
        bottomBar = if (form != null) {
            { SetSaveBar(saved, changed, busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) SetLoadFailed(loadError, onRetry)
            if (form == null && loadError == null) SetLoading()
            if (form != null) {
                val brand = parseColor(form.color)
                CapText(stringResource(S.string.is_brand_preview), Modifier.padding(start = 4.dp))
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).border(1.dp, c.outline, RoundedCornerShape(16.dp))) {
                    Column(
                        Modifier.fillMaxWidth().background(brand).padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        LogoBox(logo, initials(name), brand, 48, light = true)
                        Text(
                            form.loginTitle.ifBlank { stringResource(S.string.is_brand_default_title, name) },
                            style = At.type.title,
                            color = Color.White
                        )
                        Text(
                            form.loginNote.ifBlank { stringResource(S.string.is_brand_default_note) },
                            style = At.type.bodySmall,
                            color = Color.White.copy(alpha = 0.85f)
                        )
                    }
                    Column(Modifier.fillMaxWidth().background(c.surface).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(999.dp)).background(brand).padding(vertical = 10.dp),
                            contentAlignment = Alignment.Center
                        ) { Text(stringResource(S.string.is_brand_sign_in), style = At.type.label, color = Color.White) }
                    }
                }
                CapText(stringResource(S.string.is_brand_logo), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        LogoBox(logo, initials(name), brand, 52, light = false)
                        Text(
                            stringResource(if (uploading) S.string.is_logo_uploading else S.string.is_logo_hint),
                            style = At.type.bodySmall,
                            color = c.textMuted,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AtButton(
                            stringResource(S.string.is_logo_pick),
                            onPickLogo,
                            kind = ButtonKind.Outline,
                            icon = AtIcons.Upload,
                            enabled = !busy,
                            compact = true
                        )
                        if (form.logoPath != null) {
                            AtButton(
                                stringResource(S.string.is_logo_remove),
                                onRemoveLogo,
                                kind = ButtonKind.Ghost,
                                enabled = !busy,
                                compact = true
                            )
                        }
                    }
                }
                CapText(stringResource(S.string.is_brand_color), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        InstitutionRules.swatches.forEach { s ->
                            val sel = s.equals(form.color, ignoreCase = true)
                            Box(
                                Modifier.size(36.dp).clip(CircleShape).background(parseColor(s))
                                    .border(if (sel) 3.dp else 0.dp, if (sel) c.text else Color.Transparent, CircleShape)
                                    .clickable { onChange(form.copy(color = s)) },
                                contentAlignment = Alignment.Center
                            ) {
                                if (sel) {
                                    androidx.compose.material3.Icon(
                                        AtIcons.Check,
                                        null,
                                        tint = Color.White,
                                        modifier = Modifier.size(18.dp)
                                    )
                                }
                            }
                        }
                    }
                    SetField(
                        stringResource(S.string.is_brand_hex),
                        hex,
                        {
                            hex = it.take(7)
                            if (InstitutionRules.hexOk(hex)) onChange(form.copy(color = hex.uppercase()))
                        },
                        error = hex.isNotBlank() && !InstitutionRules.hexOk(hex)
                    )
                }
                CapText(stringResource(S.string.is_brand_texts), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    SetField(
                        stringResource(S.string.is_short_name),
                        form.shortName,
                        { onChange(form.copy(shortName = it.take(20))) },
                        hint = stringResource(S.string.is_short_name_hint)
                    )
                    SetField(stringResource(S.string.is_brand_login_title), form.loginTitle, {
                        onChange(form.copy(loginTitle = it.take(120)))
                    })
                    SetField(
                        stringResource(S.string.is_brand_login_note),
                        form.loginNote,
                        { onChange(form.copy(loginNote = it.take(200))) },
                        hint = stringResource(S.string.is_brand_empty_hint)
                    )
                }
                CapText(stringResource(S.string.is_brand_home), Modifier.padding(start = 4.dp, top = 4.dp))
                RowGroup(
                    rows = listOf {
                        SetSwitchLine(
                            stringResource(S.string.is_brand_greeting),
                            stringResource(S.string.is_brand_greeting_sub),
                            form.homeGreeting
                        ) { onChange(form.copy(homeGreeting = it)) }
                    }
                )
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            }
        }
    }
}

@Composable
private fun LogoBox(logo: ImageBitmap?, text: String, brand: Color, size: Int, light: Boolean) {
    val shape = RoundedCornerShape((size / 4).dp)
    if (logo != null) {
        Image(logo, null, Modifier.size(size.dp).clip(shape).background(Color.White))
    } else {
        Box(Modifier.size(size.dp).clip(shape).background(if (light) Color.White else brand), contentAlignment = Alignment.Center) {
            Text(text.take(3), style = At.type.title, color = if (light) brand else Color.White, fontWeight = FontWeight.Bold)
        }
    }
}

// ------------------------------------------------------------------------------------------- Words

@Composable
fun TermsScreen(leads: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var terms by remember { mutableStateOf<Map<String, TermValue>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var query by remember { mutableStateOf("") }
    var open by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var sheetError by remember { mutableStateOf<String?>(null) }
    var confirmAll by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) { leads.terms().onSuccess { terms = it }.onFailure { error = it.message } }
    fun run(block: suspend () -> Result<Unit>) {
        busy = true
        sheetError = null
        scope.launch {
            block().onSuccess {
                open = null
                tries++
                TermsBus.changed()
            }.onFailure { sheetError = it.message }
            busy = false
        }
    }
    TermsBody(
        terms = terms,
        error = error,
        query = query,
        onQuery = { query = it },
        onOpen = {
            sheetError = null
            open = it
        },
        onResetAll = { confirmAll = true },
        onRetry = {
            error = null
            tries++
        },
        onBack = onBack
    )
    open?.let { key ->
        terms?.get(key)?.let { v ->
            TermSheet(
                key,
                v,
                busy,
                sheetError,
                onSave = { en, pl, bn -> run { leads.setTerm(key, en, pl, bn) } },
                onReset = { run { leads.resetTerms(listOf(key)) } },
                onDismiss = { open = null }
            )
        }
    }
    if (confirmAll) {
        AlertDialog(
            onDismissRequest = { confirmAll = false },
            title = { Text(stringResource(S.string.is_terms_reset_all_q)) },
            text = { Text(stringResource(S.string.is_terms_reset_all_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmAll = false
                    scope.launch {
                        leads.resetTerms(null).onSuccess {
                            tries++
                            TermsBus.changed()
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.is_terms_reset_all)) }
            },
            dismissButton = { TextButton(onClick = { confirmAll = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

@Composable
private fun groupName(g: String) = stringResource(
    when (g) {
        "people" -> S.string.is_terms_people
        "structure" -> S.string.is_terms_structure
        "pipeline" -> S.string.is_terms_pipeline
        else -> S.string.is_terms_money
    }
)

@Composable
internal fun TermsBody(
    terms: Map<String, TermValue>?,
    error: String?,
    query: String,
    onQuery: (String) -> Unit,
    onOpen: (String) -> Unit,
    onResetAll: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val changed = terms?.values?.count { it.overridden } ?: 0
    AtScreen(
        stringResource(S.string.is_terms_title),
        onBack = onBack,
        subtitle = if (terms ==
            null
        ) {
            null
        } else if (changed ==
            0
        ) {
            stringResource(S.string.is_terms_none_changed)
        } else {
            stringResource(S.string.is_terms_changed, changed)
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtSearchField(query, onQuery, stringResource(S.string.is_terms_search))
            if (error != null) SetLoadFailed(error, onRetry)
            if (terms == null && error == null) SetLoading()
            if (terms != null) {
                val q = query.trim()
                InstitutionRules.termGroups.forEach { (group, keys) ->
                    val shown = keys.mapNotNull { k -> terms[k]?.let { k to it } }.filter { (_, v) ->
                        q.isEmpty() || listOf(v.en, v.enPlural.orEmpty(), v.bn).any { it.contains(q, ignoreCase = true) }
                    }
                    if (shown.isNotEmpty()) {
                        CapText(groupName(group), Modifier.padding(start = 4.dp, top = 4.dp))
                        RowGroup(
                            rows = shown.map<Pair<String, TermValue>, @Composable () -> Unit> { (k, v) ->
                                {
                                    NavRow(
                                        v.bn,
                                        subtitle = v.en + (v.enPlural?.takeIf { it != v.en }?.let { " / $it" } ?: ""),
                                        trailing = if (v.overridden) {
                                            (
                                                {
                                                    Pill(stringResource(S.string.is_terms_changed_pill), c.info)
                                                }
                                                )
                                        } else {
                                            null
                                        },
                                        onClick = { onOpen(k) }
                                    )
                                }
                            }
                        )
                    }
                }
                Text(stringResource(S.string.is_terms_note), style = At.type.caption, color = c.textMuted)
                if (changed > 0) {
                    AtButton(stringResource(S.string.is_terms_reset_all), onResetAll, kind = ButtonKind.Outline, icon = AtIcons.RotateCcw)
                }
            }
        }
    }
}

@Composable
internal fun TermSheet(
    key: String,
    value: TermValue,
    busy: Boolean,
    error: String?,
    onSave: (String, String, String) -> Unit,
    onReset: () -> Unit,
    onDismiss: () -> Unit
) {
    var en by remember(key) { mutableStateOf(value.en) }
    var pl by remember(key) { mutableStateOf(value.enPlural.orEmpty()) }
    var bn by remember(key) { mutableStateOf(value.bn) }
    AtSheet(
        stringResource(S.string.is_term_edit),
        onDismiss = onDismiss,
        subtitle = stringResource(S.string.is_term_sub),
        buttons = {
            if (value.overridden) {
                AtButton(stringResource(S.string.is_term_reset), onReset, kind = ButtonKind.Outline, enabled = !busy)
            }
            AtButton(
                stringResource(S.string.common_save),
                { onSave(en.trim(), pl.trim(), bn.trim()) },
                enabled = !busy && listOf(en, bn).all { it.isNotBlank() }
            )
        }
    ) {
        SetField(stringResource(S.string.is_term_en), en, { en = it.take(60) })
        SetField(stringResource(S.string.is_term_plural), pl, { pl = it.take(60) })
        SetField(stringResource(S.string.is_term_bn), bn, { bn = it.take(60) })
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

// ------------------------------------------------------------------------------------------- Modules

@Composable
fun ModulesScreen(leads: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var rows by remember { mutableStateOf<List<ModuleRow>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var actionError by remember { mutableStateOf<String?>(null) }
    var busyKey by remember { mutableStateOf<String?>(null) }
    var confirmOff by remember { mutableStateOf<ModuleRow?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) { leads.modules().onSuccess { rows = it }.onFailure { error = it.message } }
    fun set(m: ModuleRow, on: Boolean) {
        busyKey = m.key
        actionError = null
        scope.launch {
            leads.setModule(m.key, on).onSuccess { rows = rows?.map { if (it.key == m.key) it.copy(on = on) else it } }
                .onFailure { actionError = it.message }
            busyKey = null
        }
    }
    ModulesBody(
        rows = rows,
        error = error,
        actionError = actionError,
        busyKey = busyKey,
        onToggle = { m, on -> if (on) set(m, true) else confirmOff = m },
        onRetry = {
            error = null
            tries++
        },
        onBack = onBack
    )
    confirmOff?.let { m ->
        AlertDialog(
            onDismissRequest = { confirmOff = null },
            title = { Text(stringResource(S.string.is_mod_off_q, m.name(bangla()))) },
            text = { Text(stringResource(S.string.is_mod_off_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmOff = null
                    set(m, false)
                }) { Text(stringResource(S.string.is_mod_off), color = At.colors.danger.fg) }
            },
            dismissButton = { TextButton(onClick = { confirmOff = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

private fun moduleText(key: String): Int? = when (key) {
    "fees" -> S.string.is_mod_d_fees
    "workflow_rules" -> S.string.is_mod_d_workflow_rules
    "messaging_consent" -> S.string.is_mod_d_messaging_consent
    "help_notes" -> S.string.is_mod_d_help_notes
    "practice" -> S.string.is_mod_d_practice
    "lead_bank" -> S.string.is_mod_d_lead_bank
    "referrals" -> S.string.is_mod_d_referrals
    "credits" -> S.string.is_mod_d_credits
    "scorecard" -> S.string.is_mod_d_scorecard
    "team_activity" -> S.string.is_mod_d_team_activity
    "branches" -> S.string.is_mod_d_branches
    "sms" -> S.string.is_mod_d_sms
    "whatsapp" -> S.string.is_mod_d_whatsapp
    "email" -> S.string.is_mod_d_email
    "call_sync" -> S.string.is_mod_d_call_sync
    "missed_calls" -> S.string.is_mod_d_missed_calls
    "ai" -> S.string.is_mod_d_ai
    "supervisor" -> S.string.is_mod_d_supervisor
    "voice_notes" -> S.string.is_mod_d_voice_notes
    "events" -> S.string.is_mod_d_events
    "public_forms" -> S.string.is_mod_d_public_forms
    "self_service" -> S.string.is_mod_d_self_service
    "online_payment" -> S.string.is_mod_d_online_payment
    "merit_offers" -> S.string.is_mod_d_merit_offers
    "admission_tests" -> S.string.is_mod_d_admission_tests
    "lottery" -> S.string.is_mod_d_lottery
    "calendar_sync" -> S.string.is_mod_d_calendar_sync
    "web_console" -> S.string.is_mod_d_web_console
    else -> null
}

@Composable
internal fun ModulesBody(
    rows: List<ModuleRow>?,
    error: String?,
    actionError: String?,
    busyKey: String?,
    onToggle: (ModuleRow, Boolean) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bn = bangla()
    AtScreen(stringResource(S.string.is_mod_title), onBack = onBack, subtitle = stringResource(S.string.is_mod_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) SetLoadFailed(error, onRetry)
            if (rows == null && error == null) SetLoading()
            if (actionError != null) Banner(actionError, c.danger, icon = AtIcons.TriangleAlert)
            if (rows != null) {
                CapText(stringResource(S.string.is_mod_core), Modifier.padding(start = 4.dp))
                AtCard {
                    Text(rows.filter { it.core }.joinToString(" · ") { it.name(bn) }, style = At.type.body, color = c.text)
                    Text(stringResource(S.string.is_mod_core_sub), style = At.type.bodySmall, color = c.textMuted)
                }
                CapText(stringResource(S.string.is_mod_optional), Modifier.padding(start = 4.dp, top = 4.dp))
                RowGroup(
                    rows = rows.filter { !it.core }.map<ModuleRow, @Composable () -> Unit> { m ->
                        {
                            val blocked = InstitutionRules.blockedBy(m, rows)
                            val needed = InstitutionRules.neededBy(m, rows)
                            val note = when {
                                !m.planAllowed -> stringResource(S.string.is_mod_not_in_plan)
                                !m.on && blocked.isNotEmpty() -> stringResource(S.string.is_mod_needs, blocked.joinToString { it.name(bn) })
                                m.on && needed.isNotEmpty() -> stringResource(
                                    S.string.is_mod_needed_by,
                                    needed.joinToString {
                                        it.name(bn)
                                    }
                                )
                                else -> null
                            }
                            Column {
                                SetSwitchLine(
                                    m.name(bn),
                                    moduleText(m.key)?.let { stringResource(it) },
                                    m.on,
                                    enabled = busyKey == null && m.planAllowed &&
                                        (if (m.on) needed.isEmpty() else blocked.isEmpty())
                                ) { onToggle(m, it) }
                                if (note != null) {
                                    Text(
                                        note,
                                        style = At.type.caption,
                                        color = if (!m.planAllowed) c.danger.fg else c.warn.fg,
                                        modifier = Modifier.padding(start = 14.dp, end = 14.dp, bottom = 10.dp)
                                    )
                                }
                            }
                        }
                    }
                )
            }
        }
    }
}

// ------------------------------------------------------------------------------------------- Security policy

@Composable
fun SecurityPolicyScreen(leads: LeadRepository, tenant: TenantRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var base by remember { mutableStateOf<Pair<JsonObject, Int>?>(null) }
    var form by remember { mutableStateOf<SecurityForm?>(null) }
    var roles by remember { mutableStateOf<List<Pair<String, String>>>(emptyList()) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        leads.settings().onSuccess { all ->
            val b = all["security_policy"] ?: (JsonObject(emptyMap()) to 0)
            base = b
            form = SecurityForm.from(b.first)
        }.onFailure { loadError = it.message }
        tenant.members().onSuccess { m ->
            roles = m.roles.map { it.key to (if (bangla()) it.nameBn ?: it.name else it.name) }
        }
    }
    SecurityPolicyBody(
        form = form,
        roles = roles,
        changed = base != null && form != SecurityForm.from(base?.first),
        loadError = loadError,
        busy = busy,
        error = error,
        saved = saved,
        onChange = {
            form = it
            saved = false
        },
        onRetry = {
            loadError = null
            tries++
        },
        onSave = {
            val f = form ?: return@SecurityPolicyBody
            val b = base ?: return@SecurityPolicyBody
            busy = true
            error = null
            scope.launch {
                val value = f.into(b.first)
                leads.setSetting("security_policy", value, b.second).onSuccess {
                    base = value to b.second + 1
                    saved = true
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onBack = onBack
    )
}

@Composable
private fun days(n: Int) = if (n == 0) stringResource(S.string.is_sec_never) else stringResource(S.string.is_sec_days, n)

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SecurityPolicyBody(
    form: SecurityForm?,
    roles: List<Pair<String, String>>,
    changed: Boolean,
    loadError: String?,
    busy: Boolean,
    error: String?,
    saved: Boolean,
    onChange: (SecurityForm) -> Unit,
    onRetry: () -> Unit,
    onSave: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val rolesOk = form == null || form.mode != "required_some_roles" || form.roles.isNotEmpty()
    val waysOk = form == null || form.mode == "off" || form.byAuthenticator || form.byEmail || form.bySms
    AtScreen(
        stringResource(S.string.is_sec_title),
        onBack = onBack,
        subtitle = stringResource(S.string.is_sec_sub),
        bottomBar = if (form != null) {
            { SetSaveBar(saved, changed && rolesOk && waysOk, busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) SetLoadFailed(loadError, onRetry)
            if (form == null && loadError == null) SetLoading()
            if (form != null) {
                CapText(stringResource(S.string.is_sec_two_step), Modifier.padding(start = 4.dp))
                AtCard {
                    Segmented(
                        SecurityForm.modes.map {
                            it to stringResource(
                                when (it) {
                                    "off" -> S.string.is_sec_mode_off
                                    "optional" -> S.string.is_sec_mode_optional
                                    "required_some_roles" -> S.string.is_sec_mode_some
                                    else -> S.string.is_sec_mode_all
                                }
                            )
                        },
                        form.mode,
                        { onChange(form.copy(mode = it)) }
                    )
                    Text(
                        stringResource(
                            when (form.mode) {
                                "off" -> S.string.is_sec_mode_off_d
                                "optional" -> S.string.is_sec_mode_optional_d
                                "required_some_roles" -> S.string.is_sec_mode_some_d
                                else -> S.string.is_sec_mode_all_d
                            }
                        ),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    if (form.mode == "required_some_roles") {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            roles.ifEmpty { form.roles.map { it to it } }.forEach { (k, label) ->
                                val on = k in form.roles
                                FilterPill(label, on, {
                                    onChange(form.copy(roles = if (on) form.roles - k else form.roles + k))
                                }, icon = if (on) AtIcons.Check else null)
                            }
                        }
                        if (!rolesOk) Text(stringResource(S.string.is_sec_pick_role), style = At.type.caption, color = c.danger.fg)
                    }
                    if (form.mode.startsWith("required")) {
                        Text(stringResource(S.string.is_sec_grace), style = At.type.label, color = c.text)
                        Segmented(
                            SecurityForm.graceChoices.map {
                                "$it" to
                                    if (it == 0) stringResource(S.string.is_sec_now) else stringResource(S.string.is_sec_days, it)
                            },
                            "${form.graceDays}",
                            {
                                onChange(form.copy(graceDays = it.toInt()))
                            }
                        )
                    }
                }
                if (form.mode != "off") {
                    CapText(stringResource(S.string.is_sec_ways), Modifier.padding(start = 4.dp, top = 4.dp))
                    RowGroup(
                        rows = listOf(
                            {
                                SetSwitchLine(stringResource(S.string.is_sec_way_app), null, form.byAuthenticator) {
                                    onChange(form.copy(byAuthenticator = it))
                                }
                            },
                            {
                                SetSwitchLine(
                                    stringResource(S.string.is_sec_way_email),
                                    stringResource(S.string.is_sec_way_email_sub),
                                    form.byEmail
                                ) {
                                    onChange(form.copy(byEmail = it))
                                }
                            },
                            {
                                SetSwitchLine(
                                    stringResource(S.string.is_sec_way_sms),
                                    stringResource(S.string.is_sec_way_sms_sub),
                                    form.bySms
                                ) {
                                    onChange(form.copy(bySms = it))
                                }
                            }
                        )
                    )
                    if (!form.byAuthenticator && !form.byEmail && !form.bySms) {
                        Text(stringResource(S.string.is_sec_way_none), style = At.type.caption, color = c.danger.fg)
                    }
                }
                if (form.mode != "off") {
                    RowGroup(
                        rows = listOf {
                            SetSwitchLine(stringResource(S.string.is_sec_new_device), null, form.askOnNewDevice) {
                                onChange(form.copy(askOnNewDevice = it))
                            }
                        }
                    )
                }
                RowGroup(
                    rows = listOf {
                        SetSwitchLine(
                            stringResource(S.string.is_sec_sms_sign_in),
                            stringResource(S.string.is_sec_sms_sign_in_sub),
                            form.smsSignIn
                        ) {
                            onChange(form.copy(smsSignIn = it))
                        }
                    }
                )
                CapText(stringResource(S.string.is_sec_app_lock), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    Segmented(
                        AppLockPolicy.modes.map {
                            it to stringResource(
                                when (it) {
                                    "off" -> S.string.is_sec_lock_off
                                    "optional" -> S.string.is_sec_lock_optional
                                    else -> S.string.is_sec_lock_required
                                }
                            )
                        },
                        form.appLockMode,
                        { onChange(form.copy(appLockMode = it)) }
                    )
                    Text(
                        stringResource(
                            when (form.appLockMode) {
                                "off" -> S.string.is_sec_lock_off_d
                                "optional" -> S.string.is_sec_lock_optional_d
                                else -> S.string.is_sec_lock_required_d
                            }
                        ),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    if (form.appLockMode != "off") {
                        Text(stringResource(S.string.is_sec_lock_max), style = At.type.label, color = c.text)
                        Segmented(
                            AppLockPolicy.maxChoices.map { "$it" to stringResource(S.string.is_sec_minutes, it) },
                            "${form.appLockMaxMin}",
                            { onChange(form.copy(appLockMaxMin = it.toInt())) }
                        )
                    }
                }
                CapText(stringResource(S.string.is_sec_sessions), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    Text(stringResource(S.string.is_sec_absolute), style = At.type.label, color = c.text)
                    Segmented(SecurityForm.absoluteChoices.map { "$it" to days(it) }, "${form.absoluteDays}", {
                        onChange(form.copy(absoluteDays = it.toInt()))
                    })
                    Text(stringResource(S.string.is_sec_idle), style = At.type.label, color = c.text)
                    Segmented(SecurityForm.idleChoices.map { "$it" to days(it) }, "${form.idleDays}", {
                        onChange(form.copy(idleDays = it.toInt()))
                    })
                }
                CapText(stringResource(S.string.is_sec_passwords), Modifier.padding(start = 4.dp, top = 4.dp))
                RowGroup(
                    rows = listOf(
                        {
                            Stepper(stringResource(S.string.is_sec_min_length), form.minLength, 8..64) {
                                onChange(form.copy(minLength = it))
                            }
                        },
                        {
                            SetSwitchLine(stringResource(S.string.is_sec_block_common), null, form.blockCommon) {
                                onChange(form.copy(blockCommon = it))
                            }
                        }
                    )
                )
                AtCard {
                    Text(stringResource(S.string.is_sec_reuse), style = At.type.label, color = c.text)
                    Segmented(
                        SecurityForm.reuseChoices.map {
                            "$it" to if (it == 0) stringResource(S.string.is_sec_reuse_any) else stringResource(S.string.is_sec_reuse_n, it)
                        },
                        "${form.noReuseLast}",
                        { onChange(form.copy(noReuseLast = it.toInt())) }
                    )
                    Text(stringResource(S.string.is_sec_expiry), style = At.type.label, color = c.text)
                    Segmented(SecurityForm.expiryChoices.map { "$it" to days(it) }, "${form.expiryDays}", {
                        onChange(form.copy(expiryDays = it.toInt()))
                    })
                    Text(stringResource(S.string.is_sec_password_note), style = At.type.caption, color = c.textMuted)
                }
                CapText(stringResource(S.string.is_sec_failed), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    Stepper(stringResource(S.string.is_sec_lock_after), form.lockAfter, 3..10, inset = false) {
                        onChange(form.copy(lockAfter = it))
                    }
                    Text(stringResource(S.string.is_sec_lock_for), style = At.type.label, color = c.text)
                    Segmented(
                        SecurityForm.lockMinuteChoices.map {
                            "$it" to stringResource(S.string.is_sec_minutes, it)
                        },
                        "${form.lockMinutes}",
                        {
                            onChange(form.copy(lockMinutes = it.toInt()))
                        }
                    )
                }
                CapText(stringResource(S.string.is_sec_screen), Modifier.padding(start = 4.dp, top = 4.dp))
                RowGroup(
                    rows = listOf {
                        SetSwitchLine(
                            stringResource(S.string.is_sec_screenshots),
                            stringResource(S.string.is_sec_screenshots_sub),
                            form.blockScreenshots
                        ) { onChange(form.copy(blockScreenshots = it)) }
                    }
                )
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            }
        }
    }
}

@Composable
private fun Stepper(title: String, value: Int, range: IntRange, inset: Boolean = true, onChange: (Int) -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = if (inset) 14.dp else 0.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(title, style = At.type.name, color = At.colors.text, modifier = Modifier.weight(1f))
        AtButton("−", { onChange(value - 1) }, kind = ButtonKind.Outline, enabled = value > range.first, compact = true)
        Text(
            stringResource(S.string.is_num, value),
            style = At.type.title,
            color = At.colors.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.size(width = 36.dp, height = 28.dp)
        )
        AtButton("+", { onChange(value + 1) }, kind = ButtonKind.Outline, enabled = value < range.last, compact = true)
    }
}
