package com.sparcleads.atracker

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BootStatus

/** Placeholder for the signed-in app until Stage 2 brings the lead screens. */
@Composable
fun HomeScreen(status: BootStatus.Active, onSwitch: () -> Unit, onSignOut: () -> Unit) {
    val institution = status.bootstrap.institution
    Surface(modifier = Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier.safeDrawingPadding().padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (!institution.writable) {
                Text(
                    stringResource(S.string.home_read_only_banner, institution.name),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodyMedium
                )
            }
            Text(institution.name, style = MaterialTheme.typography.headlineSmall)
            Text(stringResource(S.string.home_role, status.bootstrap.roleKey), style = MaterialTheme.typography.bodyMedium)
            Text(stringResource(S.string.home_next_steps), style = MaterialTheme.typography.bodyMedium)
            if (status.canSwitch) TextButton(onClick = onSwitch) { Text(stringResource(S.string.switcher_switch)) }
            TextButton(onClick = onSignOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
    }
}
