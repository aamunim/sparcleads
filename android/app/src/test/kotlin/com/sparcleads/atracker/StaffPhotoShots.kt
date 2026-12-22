package com.sparcleads.atracker

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.LocalStaffPhotos
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StaffAvatar
import com.sparcleads.atracker.core.ui.StaffPhotos
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Colleagues with and without a photo, and the email dialog (D310), with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h700dp-xhdpi")
class StaffPhotoShots {
    @get:Rule val rule = createComposeRule()

    private val picture = ImageBitmap(64, 64).also { b ->
        val canvas = Canvas(b)
        canvas.drawRect(0f, 0f, 64f, 64f, Paint().apply { color = Color(0xFF7DD3FC) })
        canvas.drawCircle(androidx.compose.ui.geometry.Offset(32f, 26f), 12f, Paint().apply { color = Color(0xFF7C4A2D) })
        canvas.drawCircle(androidx.compose.ui.geometry.Offset(32f, 62f), 22f, Paint().apply { color = Color(0xFF1D4ED8) })
    }
    private val photos = object : StaffPhotos {
        override fun cached(userId: String) = if (userId == "a") picture else null
        override suspend fun load(userId: String) = cached(userId)
    }

    @Test fun list() {
        rule.setContent {
            AppTheme {
                CompositionLocalProvider(LocalStaffPhotos provides photos) {
                    Column(Modifier.background(At.colors.background).padding(16.dp)) {
                        RowGroup(
                            rows = listOf(
                                { ListLine("রাকিব হাসান", "কাউন্সেলর", leading = { StaffAvatar("a", "রাকিব হাসান") }) },
                                { ListLine("নুসরাত জাহান", "হিসাব", leading = { StaffAvatar("b", "নুসরাত জাহান") }) }
                            )
                        )
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/staff-photos.png")
    }

    @Test
    fun email() {
        rule.setContent {
            AppTheme {
                MemberEmailDialog(MemberRow("u1", "রাকিব হাসান", "rakib@example.com", roleKey = "counsellor", status = "active"), {
                    null
                }, {})
            }
        }
        rule.onNode(isDialog()).captureRoboImage("build/outputs/roborazzi/app/member-email.png")
    }
}
