package com.aquariumchecker

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SupportedBrandTest {
    @Test
    fun `supports Chihiros and EHEIM`() {
        assertEquals(listOf("Chihiros", "EHEIM"), SupportedBrand.entries.map { it.displayName })
    }

    @Test
    fun `fromName ignores case and whitespace`() {
        assertEquals(SupportedBrand.EHEIM, SupportedBrand.fromName("  eheim "))
        assertEquals(SupportedBrand.CHIHIROS, SupportedBrand.fromName("CHIHIROS"))
    }

    @Test
    fun `fromName returns null for unknown brands`() {
        assertNull(SupportedBrand.fromName("Unknown"))
    }
}
