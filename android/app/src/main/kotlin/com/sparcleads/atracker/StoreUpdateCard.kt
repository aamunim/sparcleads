package com.sparcleads.atracker

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.ButtonKind

/** The Play-store update card (§9.3, D298). [onLater] is null on Notification check, where it cannot be hidden. */
@Composable
fun StoreUpdateCard(version: String, onOpen: () -> Unit, onLater: (() -> Unit)?, modifier: Modifier = Modifier) {
    val c = At.colors
    AtCard(modifier, color = c.warn.bg, border = c.warn.fg.copy(alpha = 0.35f)) {
        Text(stringResource(S.string.su_title), style = At.type.heading, color = c.text)
        Text(stringResource(S.string.su_body, version), style = At.type.bodySmall, color = c.textMuted)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AtButton(stringResource(S.string.su_open), onOpen, Modifier.weight(1f), icon = AtIcons.Download)
            if (onLater != null) AtButton(stringResource(S.string.su_later), onLater, kind = ButtonKind.Outline)
        }
    }
}

/** market:// first, the web page as the fallback (§1.19). */
fun openPlayStore(context: Context, androidPackage: String?) {
    val id = androidPackage ?: context.packageName
    val flags = Intent.FLAG_ACTIVITY_NEW_TASK
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$id")).addFlags(flags))
    } catch (_: ActivityNotFoundException) {
        runCatching {
            context.startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$id")).addFlags(flags)
            )
        }
    }
}

/** Home's Later on the update card: kept per minimum, so a raised minimum shows the card again. */
object StoreUpdatePrefs {
    private const val FILE = "store_update"
    private const val KEY = "later_for"

    fun laterFor(context: Context): Int? = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getInt(KEY, -1).takeIf { it >= 0 }

    fun setLater(context: Context, minPush: Int) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().putInt(KEY, minPush).apply()
    }
}
