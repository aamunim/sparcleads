package com.sparcleads.atracker.feature.auth

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.PasswordRejected

/** Turns a failed password change into words: the institution's rule that was missed (D247), else the error's own message. */
@Composable
fun rememberPasswordProblem(): (Throwable) -> String? {
    val res = LocalContext.current.resources
    return remember(res) {
        { e ->
            if (e is PasswordRejected) {
                when (e.check.problem) {
                    "short" -> res.getString(S.string.pw_rule_short, e.check.minLength)
                    "reused" -> res.getString(S.string.pw_rule_reused, e.check.noReuseLast)
                    else -> res.getString(S.string.pw_rule_common)
                }
            } else {
                e.message
            }
        }
    }
}
