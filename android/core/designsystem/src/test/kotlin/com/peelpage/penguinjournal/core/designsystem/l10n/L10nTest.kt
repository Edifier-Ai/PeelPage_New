package com.peelpage.penguinjournal.core.designsystem.l10n

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

class L10nTest {
    @Test
    fun systemLanguageResolvesSupportedLocalesAndFallback() {
        assertEquals("zh", L10n.systemLanguage(Locale.SIMPLIFIED_CHINESE))
        assertEquals("ja", L10n.systemLanguage(Locale.JAPANESE))
        assertEquals("ko", L10n.systemLanguage(Locale.KOREAN))
        assertEquals("de", L10n.systemLanguage(Locale.GERMAN))
        assertEquals("fr", L10n.systemLanguage(Locale.FRENCH))
        assertEquals("es", L10n.systemLanguage(Locale.forLanguageTag("es-MX")))
        assertEquals("en", L10n.systemLanguage(Locale.forLanguageTag("pt-BR")))
    }

    @Test
    fun deviceAdaptedTextReplacesAppleDeviceNamesWithAndroid() {
        val adapted = L10n.deviceAdaptedText("On this iPhone and iPad", "en", "Android")
        assertFalse(adapted.contains("iPhone"))
        assertFalse(adapted.contains("iPad"))
        assertTrue(adapted.contains("Android"))
    }
}
