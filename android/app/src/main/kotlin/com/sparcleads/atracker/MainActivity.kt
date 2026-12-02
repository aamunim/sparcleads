package com.sparcleads.atracker

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.sparcleads.atracker.core.data.LocalePrefs
import com.sparcleads.atracker.feature.auth.AuthRoot
import com.sparcleads.atracker.feature.auth.BootViewModel
import com.sparcleads.atracker.feature.auth.InviteLinks
import io.github.jan.supabase.auth.handleDeeplinks

class MainActivity : ComponentActivity() {
    private val container get() = (application as AdmissionTrackerApp).container

    private val boot: BootViewModel by viewModels {
        BootViewModel.factory(container.tenantRepository, container.securityRepository, installedVersionCode()) {
            container.notificationRepository.forgetThisDevice()
        }
    }

    // The app language chosen in the app (§1.31), before the first frame.
    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(LocalePrefs.wrap(newBase))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleLink(intent)
        setContent {
            AuthRoot(vm = boot, onOpenStore = ::openStore) { status, onSwitch, onSignOut ->
                HomeScreen(
                    status = status,
                    notifications = container.notificationRepository,
                    security = container.securityRepository,
                    leads = container.leadRepository,
                    me = container.currentUserId(),
                    setupChecklist = { container.tenantRepository.setupChecklist() },
                    onSwitch = onSwitch,
                    onSignOut = onSignOut,
                    onLanguageSaved = { language, digits ->
                        LocalePrefs.save(this, language, digits)
                        boot.saveLanguage(language, digits)
                        recreate()
                    }
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleLink(intent)
    }

    private fun handleLink(intent: Intent?) {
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
}
