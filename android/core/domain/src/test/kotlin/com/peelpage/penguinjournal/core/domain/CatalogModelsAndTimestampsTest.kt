package com.peelpage.penguinjournal.core.domain

import com.peelpage.penguinjournal.core.domain.catalog.ActivityCatalog
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.JournalTypeface
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.catalog.PaperThemeCatalog
import com.peelpage.penguinjournal.core.domain.catalog.PromptCatalog
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.catalog.WordCounter
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.IsoTimestamps
import com.peelpage.penguinjournal.core.domain.policy.PaperPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class CatalogModelsAndTimestampsTest {
    @Test
    fun isoTimestampsParseOffsetsFractionalSecondsAndInvalidInputs() {
        val expectedBase = Instant.parse("2026-12-12T10:00:00Z").toEpochMilli()
        assertEquals(expectedBase, IsoTimestamps.parseOrNull("2026-12-12T10:00:00Z"))
        assertEquals(expectedBase, IsoTimestamps.parseOrNull("2026-12-12T10:00:00+00:00"))
        assertEquals(expectedBase, IsoTimestamps.parseOrNull("2026-12-12T05:00:00-05:00"))
        assertEquals(expectedBase, IsoTimestamps.parseOrNull("2026-12-12T19:00:00+09:00"))
        assertEquals(expectedBase, IsoTimestamps.parseOrNull("  2026-12-12T10:00:00+00:00  "))

        val expectedMillis = Instant.parse("2026-12-12T10:00:00.123Z").toEpochMilli()
        assertEquals(expectedMillis, IsoTimestamps.parseOrNull("2026-12-12T10:00:00.123Z"))
        assertEquals(expectedMillis, IsoTimestamps.parseOrNull("2026-12-12T10:00:00.123456+00:00"))
        assertEquals(expectedMillis, IsoTimestamps.parseOrNull("2026-12-12T05:00:00.123-05:00"))

        assertNull(IsoTimestamps.parseOrNull(null))
        assertNull(IsoTimestamps.parseOrNull(""))
        assertNull(IsoTimestamps.parseOrNull("   "))
        assertNull(IsoTimestamps.parseOrNull("not-an-iso-timestamp"))
        assertNull(IsoTimestamps.parseOrNull("2026-12-12"))

        assertEquals(0L, IsoTimestamps.parseOrZero(null))
        assertEquals(0L, IsoTimestamps.parseOrZero("invalid"))
        assertEquals(expectedBase, IsoTimestamps.parseOrZero("2026-12-12T10:00:00+00:00"))
        assertEquals(expectedMillis, IsoTimestamps.parseOrNull(IsoTimestamps.format(expectedMillis)))
    }

    @Test
    fun shopItemAndStickerPackSaleAndAvailabilityWindowsHandleAllIsoFormats() {
        val tBase = Instant.parse("2026-12-15T12:00:00Z").toEpochMilli()
        val tPlusHour = Instant.parse("2026-12-15T13:00:00Z").toEpochMilli()

        val shopPlusZero = ShopItem(
            id = "item_plus_zero",
            kind = ShopItemKind.FOOD,
            regularPriceFish = 40,
            proPriceFish = 30,
            salePriceFish = 20,
            saleUntilIso = "2026-12-15T13:00:00+00:00"
        )
        assertEquals(tPlusHour, shopPlusZero.saleUntilEpochMillis)
        assertEquals(tPlusHour, shopPlusZero.copy(saleUntilIso = "2026-12-15T08:00:00-05:00").saleUntilEpochMillis)
        assertEquals(tPlusHour, shopPlusZero.copy(saleUntilIso = "2026-12-15T13:00:00Z").saleUntilEpochMillis)
        assertNull(shopPlusZero.copy(saleUntilIso = "malformed").saleUntilEpochMillis)
        assertNull(shopPlusZero.copy(saleUntilIso = null).saleUntilEpochMillis)

        val localizedItem = shopPlusZero.copy(
            titleI18n = mapOf("en" to "Warm Cocoa", "zh" to "热可可", "ja" to "ホットココア")
        )
        assertEquals("热可可", localizedItem.title("zh-Hans"))
        assertEquals("Warm Cocoa", localizedItem.title("fr"))
        assertEquals("item_plus_zero", shopPlusZero.title("en"))

        val activePack = StickerPack(
            id = "pack_1",
            slug = "winter-cozy",
            status = "published",
            salePriceFish = 100,
            saleUntilIso = "2026-12-15T13:00:00+00:00",
            availableFromIso = "2026-12-15T07:00:00-05:00", // 12:00:00Z
            availableUntilIso = "2026-12-15T22:00:00+09:00", // 13:00:00Z
            creatorName = "Studio Fallback",
            authorName = "Polar Artist"
        )
        assertEquals(tPlusHour, activePack.saleUntilEpochMillis)
        assertEquals("Polar Artist", activePack.resolvedAuthorName)
        assertEquals("Studio Fallback", activePack.copy(authorName = "   ").resolvedAuthorName)
        assertNull(activePack.copy(authorName = "", creatorName = " ").resolvedAuthorName)

        assertFalse(activePack.isAvailableAt(tBase - 1L))
        assertTrue(activePack.isAvailableAt(tBase))
        assertTrue(activePack.isAvailableAt(tBase + 1_800_000L))
        assertTrue(activePack.isAvailableAt(tPlusHour))
        assertFalse(activePack.isAvailableAt(tPlusHour + 1L))

        val zPack = activePack.copy(
            availableFromIso = "2026-12-15T12:00:00Z",
            availableUntilIso = "2026-12-15T13:00:00Z",
            saleUntilIso = "2026-12-15T13:00:00Z"
        )
        assertEquals(tPlusHour, zPack.saleUntilEpochMillis)
        assertTrue(zPack.isAvailableAt(tBase + 1000L))
        assertFalse(zPack.isAvailableAt(tPlusHour + 1000L))

        // Draft / archived packs are never available even inside date range
        assertFalse(activePack.copy(status = "draft").isAvailableAt(tBase + 1000L))
        assertFalse(activePack.copy(status = "archived").isAvailableAt(tBase + 1000L))

        // Malformed ISO dates degrade gracefully without throwing
        val malformedPack = activePack.copy(
            availableFromIso = "bad-date",
            availableUntilIso = "also-bad",
            saleUntilIso = "bad-sale"
        )
        assertNull(malformedPack.saleUntilEpochMillis)
        assertTrue(malformedPack.isAvailableAt(tBase))
    }

    @Test
    fun stickerItemTypefaceAndStaticCatalogsResolveCorrectly() {
        val fullItem = StickerItem(
            itemKey = "stk_test",
            imageUrl = "https://cdn.example/full.png",
            thumbnailUrl = "https://cdn.example/thumb.png",
            assetUrl = "https://cdn.example/asset.png",
            titleI18n = mapOf("en" to "Star", "ja" to "星")
        )
        assertEquals("https://cdn.example/full.png", fullItem.resolvedRemoteUrl)
        assertEquals("https://cdn.example/thumb.png", fullItem.copy(imageUrl = "  ").resolvedRemoteUrl)
        assertEquals("https://cdn.example/asset.png", fullItem.copy(imageUrl = null, thumbnailUrl = "").resolvedRemoteUrl)
        assertNull(fullItem.copy(imageUrl = null, thumbnailUrl = null, assetUrl = " ").resolvedRemoteUrl)
        assertEquals("星", fullItem.title("ja"))
        assertEquals("stk_test", fullItem.copy(titleI18n = emptyMap()).title("en"))

        assertEquals(JournalTypeface.SYSTEM, JournalTypeface.fromId("system"))
        assertEquals(JournalTypeface.ROUNDED, JournalTypeface.fromId("rounded"))
        assertEquals(JournalTypeface.AVENIR, JournalTypeface.fromId("avenir"))
        assertEquals(JournalTypeface.NOTEWORTHY, JournalTypeface.fromId("noteworthy"))
        assertEquals(JournalTypeface.SCRIPT, JournalTypeface.fromId("script"))
        assertEquals(JournalTypeface.ROUNDED, JournalTypeface.fromId("unknown"))
        assertEquals(JournalTypeface.ROUNDED, JournalTypeface.fromId(null))

        assertEquals(16, MoodCatalog.all.size)
        assertEquals(16, MoodCatalog.all.map { it.stickerId }.toSet().size)
        assertEquals("butterSoft", MoodCatalog.colorName("stk_mood_happy"))
        assertEquals("mood.rainy", MoodCatalog.titleKey("stk_mood_rainy"))
        assertEquals("mood.calm", MoodCatalog.titleKey("stk_mood_unknown"))
        assertEquals("glacierSoft", MoodCatalog.colorName("stk_mood_unknown"))

        assertEquals(10, ActivityCatalog.all.size)
        assertTrue(ActivityCatalog.all.all { it.stickerId == "stk_act_${it.id}" && it.titleKey == "journal.act.${it.id}" })

        assertEquals(14, PaperThemeCatalog.all.size)
        assertEquals(14, PaperThemeCatalog.all.map { it.id }.toSet().size)
        assertTrue(PaperThemeCatalog.all.map { it.id }.containsAll(PaperPolicy.freeThemeIDs))

        assertEquals(8, PromptCatalog.keys.size)
        assertEquals("prompt.0", PromptCatalog.keys.first())
        assertEquals("prompt.7", PromptCatalog.keys.last())

        assertEquals(5, JournalTemplate.bundledPresets.size)
        assertEquals(5, JournalTemplate.bundledPresets.map { it.id }.toSet().size)
        val gratitude = JournalTemplate.bundledPresets.first { it.id == "tpl_gratitude" }
        assertEquals("Three Small Gratitudes", gratitude.title("en"))
        assertEquals("三件感恩小事", gratitude.title("zh"))
        assertTrue(gratitude.bodyOutline("en").contains("☐"))
        assertEquals("stk_mood_star", gratitude.effectiveArtworkKey)
        assertEquals("custom_preview", gratitude.copy(previewAssetKey = "custom_preview").effectiveArtworkKey)
    }

    @Test
    fun wordCounterCountsLatinCjkContractionsHyphensAndMixedContent() {
        assertEquals(0, WordCounter.countCJKAndWords(""))
        assertEquals(0, WordCounter.countCJKAndWords("   \n\t  "))
        assertEquals(0, WordCounter.countCJKAndWords("... !!! --- '' "))

        assertEquals(5, WordCounter.countCJKAndWords("Hello, world! This is PeelPage."))
        assertEquals(3, WordCounter.countCJKAndWords("don't can't it’s"))
        assertEquals(2, WordCounter.countCJKAndWords("co-op well-known"))
        assertEquals(6, WordCounter.countCJKAndWords("今天天气真好"))
        assertEquals(11, WordCounter.countCJKAndWords("こんにちはペンギン日記"))
        assertEquals(7, WordCounter.countCJKAndWords("안녕하세요 펭귄"))
        // Mixed: "Hello"(1) + "世界"(2) + "co-op"(1) + "日記"(2) + "don't"(1) + "2026"(1) = 8
        assertEquals(8, WordCounter.countCJKAndWords("Hello世界 co-op日記 don't 2026"))
    }
}
