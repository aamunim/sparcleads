package com.sparcleads.atracker.feature.auth

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.shared.Product
import kotlinx.coroutines.launch

/** Version of the Terms and DPA a person accepts when creating an institution (§1.30). */
const val TERMS_VERSION = "2026-12"

/**
 * Self-serve creation (§1.30, D36): name, phone, web address and the Terms. The rest of the setup
 * continues in the wizard after entering the institution.
 */
@Composable
fun CreateInstitutionScreen(vm: BootViewModel, onBack: () -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var phone by rememberSaveable { mutableStateOf("") }
    var slug by rememberSaveable { mutableStateOf("") }
    var slugEdited by rememberSaveable { mutableStateOf(false) }
    var terms by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val errName = stringResource(S.string.create_error_name)
    val errTerms = stringResource(S.string.create_error_terms)
    val errTaken = stringResource(S.string.create_slug_taken)

    AuthPage(stringResource(S.string.create_title)) {
        OutlinedTextField(
            value = name,
            onValueChange = {
                name = it.take(120)
                if (!slugEdited) slug = Product.slugFromName(it)
            },
            label = { Text(stringResource(S.string.create_name)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = phone,
            onValueChange = { phone = it.take(20) },
            label = { Text(stringResource(S.string.create_phone)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = slug,
            onValueChange = {
                slug = it.lowercase().filter { c -> c in 'a'..'z' || c in '0'..'9' || c == '-' }.take(40)
                slugEdited = true
            },
            label = { Text(stringResource(S.string.create_slug)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = terms, onCheckedChange = { terms = it })
            Text(stringResource(S.string.create_terms))
        }
        ErrorText(error)
        BusyButton(stringResource(S.string.create_button), busy) {
            error = when {
                name.trim().length !in 2..120 -> errName
                !terms -> errTerms
                else -> null
            }
            if (error != null) return@BusyButton
            busy = true
            scope.launch {
                if (vm.slugAvailable(slug) == false) {
                    error = errTaken
                } else {
                    vm.createInstitution(name.trim(), slug, phone, TERMS_VERSION).onFailure { error = it.message }
                }
                busy = false
            }
        }
        TextButton(onClick = onBack) { Text(stringResource(S.string.auth_back)) }
    }
}
