package com.peelpage.penguinjournal.core.platform.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AnalyticsSanitizationTest {

    @Test
    fun registeredCatalogIdentifiersComplyWithGa4Rules() {
        val events = listOf(
            AnalyticsEventName.SCREEN_VIEW,
            AnalyticsEventName.APP_OPEN,
            AnalyticsEventName.ONBOARDING_ADOPT,
            AnalyticsEventName.JOURNAL_SAVE,
            AnalyticsEventName.MOOD_CHECKIN_SAVE,
            AnalyticsEventName.EDITOR_TOOL_USE,
            AnalyticsEventName.PENGUIN_INTERACT,
            AnalyticsEventName.ADVENTURE_START,
            AnalyticsEventName.ADVENTURE_CLAIM,
            AnalyticsEventName.MARKET_PURCHASE_PACK,
            AnalyticsEventName.MARKET_PURCHASE_ITEM,
            AnalyticsEventName.GACHA_PULL,
            AnalyticsEventName.REWARDED_BENEFIT_CLAIM,
            AnalyticsEventName.PAYWALL_VIEW,
            AnalyticsEventName.PAYWALL_PURCHASE_TAP,
            AnalyticsEventName.PAYWALL_PURCHASE_SUCCESS
        )
        for (event in events) {
            assertEquals(event, AnalyticsService.normalizeGa4Identifier(event))
            assertTrue(event.length <= 40)
        }
    }

    @Test
    fun sanitizeParametersStripsAllSensitivePrivacyKeysAndTruncatesLongValues() {
        val longAllowedValue = "v".repeat(145)
        val raw = mapOf(
            AnalyticsParamKey.TOOL_TYPE to "text_box",
            AnalyticsParamKey.ELEMENT_COUNT to "5",
            "long_tag" to longAllowedValue,
            "diary_body" to "private diary paragraph",
            "entry_title" to "secret title",
            "quick_note" to "private note",
            "photo_caption" to "vacation",
            "mood_text" to "feeling tired",
            "raw_content" to "hidden"
        )

        val sanitized = AnalyticsService.sanitizeParameters(raw)
        assertEquals("text_box", sanitized[AnalyticsParamKey.TOOL_TYPE])
        assertEquals("5", sanitized[AnalyticsParamKey.ELEMENT_COUNT])
        assertEquals(100, sanitized["long_tag"]?.length)
        assertFalse(sanitized.containsKey("diary_body"))
        assertFalse(sanitized.containsKey("entry_title"))
        assertFalse(sanitized.containsKey("quick_note"))
        assertFalse(sanitized.containsKey("photo_caption"))
        assertFalse(sanitized.containsKey("mood_text"))
        assertFalse(sanitized.containsKey("raw_content"))
    }

    @Test
    fun normalizeGa4IdentifierHandlesLeadingDigitsAndReservedPrefixes() {
        assertEquals("e_7d_streak", AnalyticsService.normalizeGa4Identifier("7d-streak"))
        assertEquals("app_firebase_custom", AnalyticsService.normalizeGa4Identifier("firebase_custom"))
        assertEquals("app_ga_metric", AnalyticsService.normalizeGa4Identifier("ga_metric"))
        assertEquals(40, AnalyticsService.normalizeGa4Identifier("a".repeat(60)).length)
    }
}
