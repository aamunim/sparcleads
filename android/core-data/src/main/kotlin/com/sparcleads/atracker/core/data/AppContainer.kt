package com.sparcleads.atracker.core.data

import android.content.Context
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.postgrest.Postgrest

/**
 * The app's long-lived objects, created once by the Application (decisions D23: plain
 * constructor wiring until the AGP 9 upgrade step brings Hilt).
 */
class AppContainer(context: Context) {
    private val appContext = context.applicationContext

    val supabase: SupabaseClient by lazy {
        createSupabaseClient(
            supabaseUrl = BuildConfig.SUPABASE_URL.ifBlank { "https://not-configured.invalid" },
            supabaseKey = BuildConfig.SUPABASE_ANON_KEY.ifBlank { "not-configured" }
        ) {
            install(Auth) {
                sessionManager = KeystoreSessionManager(appContext)
                scheme = "admissiontracker"
                host = "auth"
            }
            install(Postgrest)
        }
    }

    val devicePrefs: DevicePrefs by lazy { DevicePrefs(appContext) }

    val rpc: SupabaseRpc by lazy { SupabaseRpc(supabase) }

    val tenantRepository: TenantRepository by lazy { TenantRepository(rpc, devicePrefs) }

    val notificationRepository: NotificationRepository by lazy { NotificationRepository(rpc, devicePrefs) }

    val securityRepository: SecurityRepository by lazy { SecurityRepository(rpc, devicePrefs) }

    val leadRepository: LeadRepository by lazy { LeadRepository(rpc) }

    val callSync: CallSync by lazy { CallSync(appContext, rpc, devicePrefs) }

    /** The signed-in person, for "My list" and similar. */
    fun currentUserId(): String? = if (SupabaseConfig.isConfigured) supabase.auth.currentUserOrNull()?.id else null
}

object SupabaseConfig {
    /** False until the build has a Supabase URL and anon key for its environment. */
    val isConfigured: Boolean
        get() = BuildConfig.SUPABASE_URL.isNotBlank() && BuildConfig.SUPABASE_ANON_KEY.isNotBlank()
}
