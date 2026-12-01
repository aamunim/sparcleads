package com.sparcleads.atracker

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.auth.AuthRoot
import com.sparcleads.atracker.feature.auth.BootViewModel
import com.sparcleads.atracker.feature.auth.InviteLinks
import dagger.hilt.android.AndroidEntryPoint
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.handleDeeplinks
import javax.inject.Inject

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    @Inject lateinit var supabase: SupabaseClient

    private val boot: BootViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleLink(intent)
        setContent {
            AppTheme {
                AuthRoot(vm = boot) { status, onSwitch, onSignOut ->
                    HomeScreen(status, onSwitch, onSignOut)
                }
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
            supabase.handleDeeplinks(intent)
            return
        }
        InviteLinks.tokenFrom(data.toString())?.let(boot::setPendingInvite)
    }
}
