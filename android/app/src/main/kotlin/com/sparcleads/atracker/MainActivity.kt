package com.sparcleads.atracker

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.MotionEvent
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.fragment.app.FragmentActivity
import com.sparcleads.atracker.core.data.DraftStore
import com.sparcleads.atracker.core.data.EventStore
import com.sparcleads.atracker.core.data.FileStore
import com.sparcleads.atracker.core.data.HomeCache
import com.sparcleads.atracker.core.data.LocalePrefs
import com.sparcleads.atracker.core.data.ThemePrefs
import com.sparcleads.atracker.core.data.VoiceStore
import com.sparcleads.atracker.core.model.BootStatus
import com.sparcleads.atracker.core.model.NoticeRoute
import com.sparcleads.atracker.feature.auth.AuthRoot
import com.sparcleads.atracker.feature.auth.BootViewModel
import com.sparcleads.atracker.feature.auth.DARK_WINDOW
import com.sparcleads.atracker.feature.auth.InviteLinks
import com.sparcleads.atracker.feature.auth.LIGHT_WINDOW
import com.sparcleads.atracker.feature.leads.OfflineCapture
import io.github.jan.supabase.auth.handleDeeplinks
import kotlinx.coroutines.flow.MutableStateFlow

class MainActivity : FragmentActivity() {
    private val container get() = (application as AdmissionTrackerApp).container
    private val pendingLead = MutableStateFlow<String?>(null)

    private val boot: BootViewModel by viewModels {
        BootViewModel.factory(container.tenantRepository, container.securityRepository, installedVersionCode()) {
            container.notificationRepository.forgetThisDevice()
            // call-log data and the lead directory never outlive the sign-in (§5.5)
            CallSyncWorker.cancel(this)
            container.callSync.clear()
            // leads captured without internet stay, unreadable, until this person signs in again (D319)
            runCatching { EventStore.get(this).signedOut() }
            // voice notes that were not sent stay too; the audio kept for playing goes (D369)
            runCatching { VoiceStore.get(this).signedOut() }
            // files for leads that were not sent stay as well, unread, until this person signs in again (D375)
            runCatching { FileStore.get(this).load() }
        }
    }

    // The app language chosen in the app (§1.31), before the first frame.
    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(LocalePrefs.wrap(newBase))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // the splash (cap on brand blue) stays while the session is read, at most 2.5 s (D299)
        val started = SystemClock.uptimeMillis()
        installSplashScreen().setKeepOnScreenCondition {
            boot.state.value.status is BootStatus.Loading && SystemClock.uptimeMillis() - started < 2_500
        }
        super.onCreate(savedInstanceState)
        // the chosen theme's background from the first frame, so there is no light flash in dark mode (D223)
        window.setBackgroundDrawable(ColorDrawable(if (ThemePrefs.isDark(this)) DARK_WINDOW else LIGHT_WINDOW))
        enableEdgeToEdge()
        handleLink(intent)
        setContent {
            val openLead by pendingLead.collectAsState()
            val justCreated by boot.justCreated.collectAsState()
            // no internet at start-up: the events kept on the phone still open for capture (D319)
            val events = remember { EventStore.get(this) }
            val box by events.box.collectAsState()
            val offline: (
                @Composable (
                    () -> Unit
                ) -> Unit
            )? = events.owner?.institutionId?.takeIf { box.events.isNotEmpty() }?.let { inst ->
                { onClose ->
                    AppLockGate(container.securityRepository, inst, onSignOut = {
                        AppLockStore.clear(this)
                        boot.signOut()
                    }) { OfflineCapture(container.leadRepository, onClose) }
                }
            }
            AuthRoot(vm = boot, onOpenStore = ::openStore, offline = offline) { status, onSwitch, onSignOut ->
                val signOutHere = {
                    // drafts, the cache and the app lock PIN never outlive the session (§2.55 item 8, D247)
                    runCatching { DraftStore(this).clearAll() }
                    runCatching { HomeCache(this).clearAll() }
                    AppLockStore.clear(this)
                    onSignOut()
                }
                AppLockGate(container.securityRepository, status.bootstrap.institution.id, onSignOut = signOutHere) {
                    WithTerms(status.bootstrap.institution.id, container.leadRepository) {
                        WithStaffPhotos(status.bootstrap.institution.id, container.securityRepository) {
                            HomeScreen(
                                status = status,
                                notifications = container.notificationRepository,
                                security = container.securityRepository,
                                leads = container.leadRepository,
                                tenant = container.tenantRepository,
                                me = container.currentUserId(),
                                callSync = container.callSync,
                                openLead = openLead,
                                typeStep = justCreated == status.bootstrap.institution.id,
                                onTypeStepDone = boot::typeStepDone,
                                onLeadOpened = { pendingLead.value = null },
                                setupChecklist = { container.tenantRepository.setupChecklist() },
                                onSwitch = onSwitch,
                                onEnterInstitution = { boot.choose(it) },
                                onSignOut = signOutHere,
                                onLanguageSaved = { language, digits ->
                                    LocalePrefs.save(this, language, digits)
                                    boot.saveLanguage(language, digits)
                                    recreate()
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    // a call placed from a lead page: remember that the app went away for it (D276)
    override fun onStop() {
        super.onStop()
        com.sparcleads.atracker.core.data.PendingCallStore.markLeft(this)
    }

    // every touch keeps the app-time session alive (§4.1 4.2)
    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (ev.actionMasked == MotionEvent.ACTION_DOWN) TouchClock.touch()
        return super.dispatchTouchEvent(ev)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleLink(intent)
    }

    private fun handleLink(intent: Intent?) {
        // from the after-call notification: open that lead
        intent?.getStringExtra(EXTRA_LEAD_ID)?.let { pendingLead.value = "lead/$it" }
        // from a push notice: its data says where it opens (a hand over, the list, or a lead)
        NoticeRoute.fromPayload(intent?.getStringExtra(EXTRA_PAYLOAD))?.let { pendingLead.value = it }
        val data = intent?.data ?: return
        if (data.scheme == "admissiontracker" && data.host == "auth") {
            container.supabase.handleDeeplinks(intent)
            return
        }
        InviteLinks.tokenFrom(data.toString())?.let(boot::setPendingInvite)
    }

    /** market:// first, the web page as the fallback (§1.19). */
    private fun openStore(androidPackage: String?) {
        val id = androidPackage ?: packageName
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$id")))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$id")))
        }
    }

    private fun installedVersionCode(): Int {
        val info = packageManager.getPackageInfo(packageName, 0)
        @Suppress("DEPRECATION")
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode.toInt() else info.versionCode
    }

    companion object {
        const val EXTRA_LEAD_ID = "lead_id"

        /** The push message's data (`payload`, JSON), also set by Android when it shows the notice itself. */
        const val EXTRA_PAYLOAD = "payload"
    }
}
