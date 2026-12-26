package com.sparcleads.atracker.feature.auth

import android.graphics.BitmapFactory
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.NotConfiguredException
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.data.SupabaseConfig
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.data.TotpSetup
import com.sparcleads.atracker.core.model.AcceptResult
import com.sparcleads.atracker.core.model.BootDecision
import com.sparcleads.atracker.core.model.BootInput
import com.sparcleads.atracker.core.model.BootResolver
import com.sparcleads.atracker.core.model.BootStatus
import com.sparcleads.atracker.core.model.Bootstrap
import com.sparcleads.atracker.core.model.Brand
import com.sparcleads.atracker.core.model.InvitePreview
import com.sparcleads.atracker.core.model.Membership
import com.sparcleads.atracker.core.model.MfaMethods
import io.github.jan.supabase.auth.status.SessionStatus
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** What the root of the app shows. */
data class BootUiState(
    val status: BootStatus = BootStatus.Loading,
    /** All active memberships, for the switcher. */
    val memberships: List<Membership> = emptyList(),
    /** The switcher is open on top of the current institution. */
    val switcherOpen: Boolean = false,
    /** An invite link opened the app; shown once the person is signed in. */
    val pendingInviteToken: String? = null,
    val notConfigured: Boolean = !SupabaseConfig.isConfigured,
    /** The brand of the institution in use, or of the last one on this phone before sign-in (§1.19). */
    val brand: Brand? = null,
    /** The brand's logo for the sign-in page (D393). */
    val brandLogo: ImageBitmap? = null
)

/**
 * Runs the status machine (spec §1.7 §1.1): watches the session, reads boot_info, enters the
 * institution the rules pick, and re-resolves after every change.
 */
class BootViewModel(
    private val repo: TenantRepository,
    /** Two-step sign-in (§1.26); null in tests. */
    private val security: SecurityRepository? = null,
    /** The installed versionCode, checked against the platform minimum (§1.19). */
    private val versionCode: Int = Int.MAX_VALUE,
    /** Runs before sign-out, e.g. so this phone stops getting the person's pushes (§1.15 §3.9). */
    private val beforeSignOut: suspend () -> Unit = {}
) : ViewModel() {
    private val _state = MutableStateFlow(BootUiState())
    val state: StateFlow<BootUiState> = _state.asStateFlow()

    // the institution just created on this phone: Home opens on its type step first (D291)
    private val _justCreated = MutableStateFlow<String?>(null)
    val justCreated: StateFlow<String?> = _justCreated.asStateFlow()

    fun typeStepDone() {
        _justCreated.value = null
    }

    private var input = BootInput(sessionKnown = false, signedIn = false, versionCode = versionCode)
    private var resolveJob: Job? = null

    init {
        viewModelScope.launch {
            repo.versionPolicy().onSuccess { policy -> update(input.copy(policy = policy)) }
            repo.lastInstitutionOnDevice()?.let { loadBrand(it) }
        }
        viewModelScope.launch {
            repo.sessionStatus.collect { session ->
                when (session) {
                    // a session that is already in an institution re-checks quietly, without sending the app back to Loading (D276)
                    is SessionStatus.Initializing -> if (input.bootstrap == null) {
                        update(input.copy(sessionKnown = false, signedIn = false))
                    }
                    is SessionStatus.NotAuthenticated -> update(
                        BootInput(sessionKnown = true, signedIn = false, versionCode = versionCode, policy = input.policy)
                    )
                    is SessionStatus.RefreshFailure -> if (input.bootInfo == null) {
                        update(input.copy(sessionKnown = true, signedIn = true, bootInfoError = ""))
                    }
                    is SessionStatus.Authenticated -> if (!input.signedIn || input.bootInfo == null) refresh()
                }
            }
        }
    }

    /** Re-reads boot_info and enters an institution when the rules say so. */
    fun refresh() {
        resolveJob?.cancel()
        resolveJob = viewModelScope.launch {
            val device = repo.lastInstitutionOnDevice()
            repo.bootInfo()
                .onSuccess { info ->
                    val keep = input.bootstrap?.takeIf { b -> info.memberships.any { it.institutionId == b.institution.id } }
                    update(
                        input.copy(
                            sessionKnown = true,
                            signedIn = true,
                            bootInfo = info,
                            bootInfoError = null,
                            bootstrap = keep,
                            deviceLastInstitutionId = device
                        )
                    )
                }
                .onFailure { e ->
                    update(
                        input.copy(
                            sessionKnown = true,
                            signedIn = true,
                            bootInfo = null,
                            bootInfoError = e.messageForBoot(),
                            bootstrap = null,
                            deviceLastInstitutionId = device
                        )
                    )
                }
        }
    }

    fun openSwitcher() = _state.value.let { _state.value = it.copy(switcherOpen = true) }

    fun closeSwitcher() = _state.value.let { _state.value = it.copy(switcherOpen = false) }

    /** From a blocked institution or the 2FA notice: pick another institution. */
    fun openSwitcherFromBlocked() {
        _state.value = _state.value.copy(status = BootStatus.ChooseInstitution(_state.value.memberships))
    }

    /** Enter another institution (switcher or "Open it"). */
    fun choose(institutionId: String) {
        _state.value = _state.value.copy(switcherOpen = false, status = BootStatus.Loading)
        enter(institutionId)
    }

    fun setPendingInvite(token: String?) {
        _state.value = _state.value.copy(pendingInviteToken = token)
    }

    fun dismissInvite() = setPendingInvite(null)

    suspend fun signIn(email: String, password: String) = repo.signIn(email, password)

    suspend fun otpLoginReady() = repo.otpLoginReady().getOrDefault(false)

    suspend fun otpLoginSend(phone: String) = repo.otpLoginSend(phone)

    suspend fun otpLoginVerify(phone: String, code: String) = repo.otpLoginVerify(phone, code)

    suspend fun signUp(name: String, email: String, password: String) = repo.signUp(name, email, password)

    suspend fun sendPasswordReset(email: String) = repo.sendPasswordReset(email)

    suspend fun changePassword(password: String): Result<Unit> = repo.changePassword(password).onSuccess { refresh() }

    fun signOut() {
        viewModelScope.launch {
            runCatching { beforeSignOut() }
            repo.signOut()
            input = BootInput(sessionKnown = true, signedIn = false, versionCode = versionCode, policy = input.policy)
            _state.value = BootUiState(
                status = BootStatus.SignedOut,
                pendingInviteToken = _state.value.pendingInviteToken,
                brand = _state.value.brand,
                brandLogo = _state.value.brandLogo
            )
        }
    }

    suspend fun previewInvite(token: String?, code: String?): Result<InvitePreview> = repo.invitePreview(token, code)

    /** Accepts, then enters the institution it belongs to. */
    suspend fun acceptInvite(token: String?, code: String?): Result<AcceptResult> = repo.acceptInvite(token, code).onSuccess { r ->
        if (r.joined || r.alreadyMember) {
            setPendingInvite(null)
            r.institutionId?.let { id ->
                repo.bootInfo().onSuccess { info -> input = input.copy(bootInfo = info, bootstrap = null) }
                choose(id)
            }
        }
    }

    suspend fun verifiedAuthenticator(): Result<String?> = security?.verifiedAuthenticator() ?: Result.success(null)

    suspend fun startAuthenticator(): Result<TotpSetup> =
        security?.startAuthenticator() ?: Result.failure(IllegalStateException("not available"))

    /** After a good code the institution is entered again, now at aal2 (§1.26). */
    suspend fun verifyCode(factorId: String, code: String): Result<Unit> =
        (security?.verify(factorId, code) ?: Result.failure(IllegalStateException("not available")))
            .onSuccess { reenterCurrent() }

    suspend fun useRecoveryCode(code: String): Result<Int?> =
        (security?.useRecoveryCode(code) ?: Result.success(null)).onSuccess { left -> if (left != null) reenterCurrent() }

    suspend fun mfaMethods(): Result<MfaMethods> = security?.mfaMethods() ?: Result.success(MfaMethods())

    /** Sends an email or SMS code: (masked address, null) or (null, error key). */
    suspend fun sendCode(method: String): Result<Pair<String?, String?>> =
        security?.sendCode(method) ?: Result.failure(IllegalStateException("not available"))

    /** Null when the code worked (and the institution is entered again), else the error key. */
    suspend fun verifySentCode(code: String): Result<String?> =
        (security?.verifySentCode(code) ?: Result.success("wrong")).onSuccess { err -> if (err == null) reenterCurrent() }

    private fun reenterCurrent() {
        input.bootstrap?.institution?.id?.let { choose(it) }
    }

    suspend fun slugAvailable(slug: String): Boolean? = repo.slugAvailable(slug).getOrNull()

    /** Creates the institution and enters it (§1.30). */
    suspend fun createInstitution(name: String, slug: String, phone: String, termsVersion: String): Result<String> =
        repo.createInstitution(name, slug, phone, termsVersion).onSuccess { id ->
            _justCreated.value = id
            repo.bootInfo().onSuccess { info -> input = input.copy(bootInfo = info, bootstrap = null) }
            choose(id)
        }

    /** Saves the language on the profile; the phone already uses it (§1.31). */
    fun saveLanguage(language: String?, digits: String?) {
        viewModelScope.launch { repo.setMyLanguage(language, digits) }
    }

    private suspend fun loadBrand(institutionId: String) {
        repo.brand(institutionId).onSuccess { b ->
            val same = b.logoPath == _state.value.brand?.logoPath
            _state.value = _state.value.copy(brand = b, brandLogo = _state.value.brandLogo.takeIf { same })
            val path = b.logoPath
            if (path != null && _state.value.brandLogo == null) {
                repo.brandLogo(path).onSuccess { bytes ->
                    val image = runCatching { BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap() }.getOrNull()
                    if (_state.value.brand?.logoPath == path) _state.value = _state.value.copy(brandLogo = image)
                }
            }
        }
    }

    private fun enter(institutionId: String) {
        resolveJob?.cancel()
        resolveJob = viewModelScope.launch {
            repo.switchInstitution(institutionId)
                .onSuccess { b: Bootstrap ->
                    update(input.copy(bootstrap = b))
                    loadBrand(b.institution.id)
                }
                .onFailure { e -> update(input.copy(bootstrap = null, bootInfoError = e.messageForBoot(), bootInfo = null)) }
        }
    }

    private fun update(next: BootInput) {
        input = next
        val memberships = next.bootInfo?.memberships.orEmpty().filter { it.membershipStatus == "active" }
        when (val decision = BootResolver.decide(next)) {
            is BootDecision.Show -> _state.value = _state.value.copy(status = decision.status, memberships = memberships)
            is BootDecision.Enter -> {
                _state.value = _state.value.copy(status = BootStatus.Loading, memberships = memberships)
                enter(decision.institutionId)
            }
        }
    }

    private fun Throwable.messageForBoot(): String = when (this) {
        is NotConfiguredException -> message.orEmpty()
        else -> message.orEmpty()
    }

    companion object {
        fun factory(repo: TenantRepository, security: SecurityRepository, versionCode: Int, beforeSignOut: suspend () -> Unit = {}) =
            viewModelFactory { initializer { BootViewModel(repo, security, versionCode, beforeSignOut) } }
    }
}
