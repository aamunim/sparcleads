package com.sparcleads.atracker.shared

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class ProductTest {
    @Test
    fun publicPathUsesTheInstitutionSlug() {
        assertEquals("/i/greenfield/apply", Product.publicPath("greenfield", "apply"))
        assertEquals("/i/greenfield/refer/K7QM", Product.publicPath("greenfield", "/refer/K7QM"))
    }

    @Test
    fun invalidSlugsAreRefused() {
        assertFailsWith<IllegalArgumentException> { Product.publicPath("Green Field", "apply") }
        assertFailsWith<IllegalArgumentException> { Product.publicPath("ab", "apply") }
    }
}
