package com.peelpage.penguinjournal.core.domain

import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.economy.EconomyRules
import com.peelpage.penguinjournal.core.domain.economy.JournalEntryKind
import com.peelpage.penguinjournal.core.domain.economy.JournalRewardInput
import com.peelpage.penguinjournal.core.domain.economy.RewardCalculator
import com.peelpage.penguinjournal.core.domain.items.ItemPricing
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseBlock
import com.peelpage.penguinjournal.core.domain.items.RewardRules
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.BeakExpression
import com.peelpage.penguinjournal.core.domain.penguin.BoneTransform
import com.peelpage.penguinjournal.core.domain.penguin.EyeExpression
import com.peelpage.penguinjournal.core.domain.penguin.IsoTimestamps
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAdventureState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinBoneID
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFoodMetadata
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinGrowthStage
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinMood
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitMetadata
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitSlot
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.penguin.RigPoint
import com.peelpage.penguinjournal.core.domain.penguin.RigPose
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonClipEvaluator
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonFK
import com.peelpage.penguinjournal.core.domain.penguin.SpringBoneState
import com.peelpage.penguinjournal.core.domain.policy.DisplayCode
import com.peelpage.penguinjournal.core.domain.policy.FontPolicy
import com.peelpage.penguinjournal.core.domain.policy.JournalContentPolicy
import com.peelpage.penguinjournal.core.domain.policy.MoodStickerPolicy
import com.peelpage.penguinjournal.core.domain.policy.PaperPolicy
import com.peelpage.penguinjournal.core.domain.policy.PhotoPolicy
import com.peelpage.penguinjournal.core.domain.policy.PromptPolicy
import com.peelpage.penguinjournal.core.domain.pricing.DualPrice
import com.peelpage.penguinjournal.core.domain.pricing.PackPrice
import com.peelpage.penguinjournal.core.domain.pricing.ProPerks
import com.peelpage.penguinjournal.core.domain.pricing.PurchaseBlock
import com.peelpage.penguinjournal.core.domain.pricing.SalePricing
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestKind
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.progress.GachaPoolEntry
import com.peelpage.penguinjournal.core.domain.progress.GachaRarity
import com.peelpage.penguinjournal.core.domain.progress.QuestCatalog
import com.peelpage.penguinjournal.core.domain.progress.StreakCalculator
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import com.peelpage.penguinjournal.core.domain.world.RoomDecorMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomLayoutHelper
import com.peelpage.penguinjournal.core.domain.world.RoomSlot
import com.peelpage.penguinjournal.core.domain.world.RoomWeather
import com.peelpage.penguinjournal.core.domain.world.SeasonalEvent
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventEngine
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventProgress
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventTier
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.ZoneOffset
import java.util.TimeZone
import kotlin.math.abs
import kotlin.random.Random

class PenguinCoreChecksTest {
    @Test
    fun checkRewards() {
        val rules = EconomyRules.p0Default
        val first = RewardCalculator.decide(
            rules,
            JournalRewardInput(
                dateKey = "2026-11-21",
                entryID = "a",
                journalsRewardedToday = 0,
                fishEarnedFromJournalsToday = 0,
                alreadyClaimedForThisEntry = false,
                streakDays = 1,
                streakBonusAlreadyGranted = false,
                isPro = false
            )
        )
        assertEquals(listOf(30), first.grants.map { it.delta })
        assertEquals("journal:2026-11-21:a", first.grants.single().idempotencyKey)

        var earned = 30
        val subsequent = (1..4).map { idx ->
            val d = RewardCalculator.decide(
                rules,
                JournalRewardInput(
                    dateKey = "2026-11-21",
                    entryID = "e$idx",
                    journalsRewardedToday = idx,
                    fishEarnedFromJournalsToday = earned,
                    alreadyClaimedForThisEntry = false,
                    streakDays = 1,
                    streakBonusAlreadyGranted = false,
                    isPro = false
                )
            )
            earned += d.totalFish
            d.totalFish
        }
        assertEquals(listOf(10, 10, 10, 0), subsequent)
        assertEquals(60, earned)

        val proFirst = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "p1", 0, 0, false, 1, false, true)
        )
        assertEquals(45, proFirst.totalFish)
        val proSecond = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "p2", 1, 45, false, 1, false, true)
        )
        assertEquals(15, proSecond.totalFish)
        val proFourth = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "p4", 3, 75, false, 1, false, true)
        )
        assertEquals(15, proFourth.totalFish)
        val proFifth = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "p5", 4, 90, false, 1, false, true)
        )
        assertEquals(0, proFifth.totalFish)

        val checkIn = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "c1", 0, 0, false, 1, false, false, JournalEntryKind.QUICK_CHECK_IN)
        )
        assertEquals(10, checkIn.totalFish)
        val secondCheckIn = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "c2", 1, 10, false, 1, false, false, JournalEntryKind.QUICK_CHECK_IN)
        )
        assertEquals(0, secondCheckIn.totalFish)
        val topUp = RewardCalculator.decide(
            rules,
            JournalRewardInput(
                dateKey = "2026-11-21",
                entryID = "j1",
                journalsRewardedToday = 1,
                fishEarnedFromJournalsToday = 10,
                alreadyClaimedForThisEntry = false,
                streakDays = 1,
                streakBonusAlreadyGranted = false,
                isPro = false,
                entryKind = JournalEntryKind.FULL_JOURNAL,
                fullJournalsRewardedToday = 0
            )
        )
        assertEquals(20, topUp.totalFish)

        val streakOnly = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "s7", 2, 60, true, 7, false, false)
        )
        assertEquals(listOf("streak_bonus"), streakOnly.grants.map { it.reasonType })
        assertEquals(100, streakOnly.totalFish)
        assertEquals("streak7:2026-11-21:7", streakOnly.grants.single().idempotencyKey)

        val alreadyGranted = RewardCalculator.decide(
            rules,
            JournalRewardInput("2026-11-21", "s7", 2, 60, true, 7, true, false)
        )
        assertTrue(alreadyGranted.grants.isEmpty())
        assertEquals(0, alreadyGranted.totalFish)
    }

    @Test
    fun checkPrices() {
        val pack = PackPrice(regularPriceFish = 300, proPriceFish = 0, isProExclusive = false)
        assertEquals("fish_regular", DualPrice.quote(pack, isPro = false, balance = 320, alreadyOwned = false).acquiredVia)
        assertEquals("pro_free", DualPrice.quote(pack, isPro = true, balance = 0, alreadyOwned = false).acquiredVia)
        assertEquals(PurchaseBlock.INSUFFICIENT_FISH, DualPrice.quote(pack, isPro = false, balance = 10, alreadyOwned = false).block)

        val discount = PackPrice(300, 100, isProExclusive = false)
        val dq = DualPrice.quote(discount, isPro = true, balance = 100, alreadyOwned = false)
        assertEquals(100, dq.finalPrice)
        assertEquals("fish_pro_discount", dq.acquiredVia)

        val exclusive = PackPrice(0, 0, isProExclusive = true)
        assertEquals(PurchaseBlock.PRO_REQUIRED, DualPrice.quote(exclusive, isPro = false, balance = 999, alreadyOwned = false).block)
        assertEquals("pro_free", DualPrice.quote(exclusive, isPro = true, balance = 0, alreadyOwned = false).acquiredVia)

        val freePack = PackPrice(0, 0, isProExclusive = false)
        assertEquals("free_claim", DualPrice.quote(freePack, isPro = false, balance = 0, alreadyOwned = false).acquiredVia)
        assertEquals("already_owned", DualPrice.quote(freePack, isPro = false, balance = 0, alreadyOwned = true).status)

        val unavail = PackPrice(10, 10, isProExclusive = false, isAvailable = false)
        assertEquals(PurchaseBlock.UNAVAILABLE, DualPrice.quote(unavail, isPro = true, balance = 999, alreadyOwned = false).block)

        assertFalse(DualPrice.isProActive(true, 1000L, 1000L))
        assertTrue(DualPrice.isProActive(true, 2000L, 1000L))
        assertTrue(DualPrice.isProActive(true, null, 1000L))
        assertFalse(DualPrice.isProActive(false, null, 1000L))
    }

    @Test
    fun checkDatesAndCanvas() {
        val dates = setOf("2026-01-30", "2026-01-31", "2026-02-01", "2026-02-02")
        assertEquals(4, DateKeys.currentStreak(dates, "2026-02-02"))
        assertEquals(4, DateKeys.currentStreak(dates, "2026-02-03"))
        assertEquals(0, DateKeys.currentStreak(dates, "2026-02-04"))
        assertEquals("2026-02-28", DateKeys.addingDays("2026-03-01", -1))
        assertEquals("2026-11", DateKeys.month("2026-11-21"))
        assertNull(DateKeys.parse("2026-02-31"))
        assertNotNull(DateKeys.parse("2024-02-29"))
        assertNull(DateKeys.parse("2025-02-29"))

        val tokyoInstant = Instant.parse("2026-11-20T15:30:00Z").toEpochMilli()
        assertEquals("2026-11-21", DateKeys.day(tokyoInstant, TimeZone.getTimeZone("Asia/Tokyo")))
        assertEquals("2026-11-20", DateKeys.day(tokyoInstant, TimeZone.getTimeZone("America/Los_Angeles")))

        val doc = CanvasDocument(
            version = 0,
            canvasReferenceWidth = -5.0,
            items = listOf(
                CanvasItem(
                    id = "item_1",
                    type = "text_box",
                    stickerId = "stk_test",
                    x = 1.4,
                    y = -0.2,
                    widthRatio = 0.02,
                    isPreviewLocked = true,
                    caption = "Hello scrapbook",
                    fontID = "avenir",
                    fontSize = 64.0,
                    textColorToken = "lavender",
                    textAlignment = "center",
                    isBold = true,
                    isItalic = false
                ),
                CanvasItem(
                    id = "item_2",
                    type = "sticker",
                    stickerId = "stk_other",
                    x = 0.5,
                    y = 0.6,
                    widthRatio = 0.25,
                    isPreviewLocked = true
                ),
                CanvasItem(
                    id = "item_3",
                    type = "sticker",
                    stickerId = "stk_free",
                    x = 0.3,
                    y = 0.4,
                    widthRatio = 0.2,
                    isPreviewLocked = null
                )
            )
        )
        val roundTrip = CanvasDocument.decodeJSON(CanvasDocument.encodeJSON(doc))
        assertEquals(1, roundTrip.version)
        assertEquals(390.0, roundTrip.canvasReferenceWidth, 1e-6)
        val firstItem = roundTrip.items.first()
        assertEquals(1.0, firstItem.x, 1e-6)
        assertEquals(0.0, firstItem.y, 1e-6)
        assertEquals(0.08, firstItem.widthRatio, 1e-6)
        assertEquals("Hello scrapbook", firstItem.caption)
        assertEquals("avenir", firstItem.fontID)
        assertEquals(48.0, firstItem.fontSize ?: 0.0, 1e-6)
        assertEquals("lavender", firstItem.textColorToken)
        assertEquals("center", firstItem.textAlignment)
        assertEquals(true, firstItem.isBold)
        assertEquals(false, firstItem.isItalic)
        assertEquals(listOf("item_1", "item_2"), roundTrip.lockedItemIDs)

        val partiallyCleared = roundTrip.clearingLocks(setOf("stk_test"))
        assertEquals(listOf("item_2"), partiallyCleared.lockedItemIDs)
        assertEquals(false, partiallyCleared.items.first().isPreviewLocked)
        assertTrue(roundTrip.clearingLocks(setOf("stk_test", "stk_other")).lockedItemIDs.isEmpty())

        val withoutLocked = partiallyCleared.removingLockedItems()
        assertEquals(listOf("item_1", "item_3"), withoutLocked.items.map { it.id })
        assertTrue(withoutLocked.lockedItemIDs.isEmpty())

        // Legacy canvas JSON backward-compat decode (missing optional fontID / fontSize / text traits)
        val legacyCanvasJson = """
            {"version":1,"canvasReferenceWidth":390,"items":[{"id":"s1","type":"sticky_note","caption":"old","x":0.5,"y":0.5,"widthRatio":0.35,"rotationDeg":0,"zIndex":1}]}
        """.trimIndent()
        val decodedLegacy = CanvasItem.decodeJSON(legacyCanvasJson)
        assertEquals(1, decodedLegacy.items.size)
        assertEquals("s1", decodedLegacy.items.single().id)
        assertEquals("old", decodedLegacy.items.single().caption)
        assertNull(decodedLegacy.items.single().fontID)
        assertNull(decodedLegacy.items.single().fontSize)
        assertNull(decodedLegacy.items.single().isBold)
        assertNull(decodedLegacy.items.single().isItalic)
        assertEquals(CanvasDocument.empty, CanvasDocument.decodeJSON("not json"))

        // Long-strip decode preserves y > 1.0 up to MAX_LONG_STRIP_NORMALIZED_Y (40.0)
        val longStripDoc = CanvasDocument(
            items = listOf(
                CanvasItem(id = "mid", type = "sticker", x = 0.5, y = 3.75, widthRatio = 0.2),
                CanvasItem(id = "edge", type = "sticker", x = 0.5, y = 40.0, widthRatio = 0.2),
                CanvasItem(id = "over", type = "sticker", x = 0.5, y = 55.0, widthRatio = 0.2),
                CanvasItem(id = "under", type = "sticker", x = 0.5, y = -0.5, widthRatio = 0.2)
            )
        )
        val longStripJson = CanvasDocument.encodeLongStrip(longStripDoc)
        val decodedLongStrip = CanvasDocument.decodeLongStrip(longStripJson)
        assertEquals(3.75, decodedLongStrip.items[0].y, 1e-6)
        assertEquals(40.0, decodedLongStrip.items[1].y, 1e-6)
        assertEquals(40.0, decodedLongStrip.items[2].y, 1e-6)
        assertEquals(0.0, decodedLongStrip.items[3].y, 1e-6)

        // Standard single-page decode clamps y > 1.0 to 1.0
        val decodedStandard = CanvasDocument.decodeJSON(longStripJson)
        assertEquals(1.0, decodedStandard.items[0].y, 1e-6)
    }

    @Test
    fun checkPolicies() {
        assertTrue(PhotoPolicy.canAddPhoto(0, isPro = false))
        assertTrue(PhotoPolicy.canAddPhoto(2, isPro = false))
        assertFalse(PhotoPolicy.canAddPhoto(3, isPro = false))
        assertTrue(PhotoPolicy.canAddPhoto(9, isPro = true))

        assertFalse(PromptPolicy.isLocked(0, isPro = false))
        assertFalse(PromptPolicy.isLocked(3, isPro = false))
        assertTrue(PromptPolicy.isLocked(4, isPro = false))
        assertFalse(PromptPolicy.isLocked(7, isPro = true))

        assertEquals(
            setOf(
                "paper_cream_default",
                "paper_oat_ruled",
                "paper_blush_floral",
                "paper_glacier_lined"
            ),
            PaperPolicy.freeThemeIDs
        )
        assertFalse(PaperPolicy.isLocked(PaperPolicy.FREE_THEME_ID, isPro = false))
        assertFalse(PaperPolicy.isLocked("paper_oat_ruled", isPro = false))
        assertFalse(PaperPolicy.isLocked("paper_blush_floral", isPro = false))
        assertFalse(PaperPolicy.isLocked("paper_glacier_lined", isPro = false))
        assertTrue(PaperPolicy.isLocked("paper_kraft", isPro = false))
        assertFalse(PaperPolicy.isLocked("paper_kraft", isPro = true))
        assertTrue(PaperPolicy.isLocked("paper_botanical_herb", isPro = false))
        assertFalse(PaperPolicy.isLocked("paper_botanical_herb", isPro = true))

        assertFalse(FontPolicy.isLocked("system", isPro = false))
        assertFalse(FontPolicy.isLocked("rounded", isPro = false))
        assertFalse(FontPolicy.isLocked("avenir", isPro = false))
        assertTrue(FontPolicy.isLocked("noteworthy", isPro = false))
        assertFalse(FontPolicy.isLocked("noteworthy", isPro = true))
        assertTrue(FontPolicy.isLocked("script", isPro = false))
        assertFalse(FontPolicy.isLocked("script", isPro = true))
        assertEquals(7, MoodStickerPolicy.freeMoodStickerIDs.size)
        assertEquals("stk_mood_happy", MoodStickerPolicy.DEFAULT_ONBOARDING_GIFT_STICKER_ID)
        assertTrue(MoodStickerPolicy.isFreeMood("stk_mood_happy"))
        assertFalse(MoodStickerPolicy.isFreeMood("stk_mood_cozy"))
        assertFalse(JournalContentPolicy.isFullJournalEligible("", "hi", 0, 0))
        assertTrue(JournalContentPolicy.isFullJournalEligible("", "今天和企鹅一起散步了很开心", 0, 0))
        assertTrue(JournalContentPolicy.isFullJournalEligible("", "", 1, 0))

        val code = DisplayCode.make(Random(7))
        assertTrue(code.startsWith("PG-"))
        assertEquals(9, code.length)
        assertFalse(code.substring(3).any { it in setOf('0', 'O', '1', 'I') })
        assertEquals(code, DisplayCode.make(Random(7)))

        val snakeJson = """
            {"welcome_bonus_fish":50,"daily_first_journal_fish":30,"extra_journal_fish":10,"daily_journal_fish_cap":60,"streak_7_bonus_fish":100,"pro_fish_multiplier":1.5}
        """.trimIndent()
        assertEquals(EconomyRules.p0Default, Json.decodeFromString<EconomyRules>(snakeJson))
        assertEquals(EconomyRules.p0Default, Json.decodeFromString<EconomyRules>("{}"))
    }

    @Test
    fun checkItemsAndRewardRules() {
        val now = Instant.parse("2026-12-10T00:00:00Z").toEpochMilli()
        val food = ShopItem(
            id = "food_test",
            kind = ShopItemKind.FOOD,
            regularPriceFish = 50,
            proPriceFish = 30,
            salePriceFish = 20,
            saleUntilIso = "2026-12-20T00:00:00+00:00",
            stackable = true,
            maxOwned = 10
        )
        val qSale = ItemPricing.quote(food, quantity = 2, isPro = false, balance = 100, currentOwned = 0, nowEpochMillis = now)
        assertTrue(qSale.canPurchase)
        assertEquals(20, qSale.unitPrice)
        assertEquals(40, qSale.totalPrice)
        assertEquals("sale", qSale.acquiredVia)

        // Timed sale with non-UTC offset (-05:00): 2026-12-09T20:00:00-05:00 == 2026-12-10T01:00:00Z (1h in future)
        val offsetSaleFood = food.copy(saleUntilIso = "2026-12-09T20:00:00-05:00")
        val qOffsetActive = ItemPricing.quote(offsetSaleFood, quantity = 1, isPro = false, balance = 100, currentOwned = 0, nowEpochMillis = now)
        assertEquals(20, qOffsetActive.unitPrice)
        assertEquals("sale", qOffsetActive.acquiredVia)
        val qOffsetExpired = ItemPricing.quote(
            offsetSaleFood,
            quantity = 1,
            isPro = false,
            balance = 100,
            currentOwned = 0,
            nowEpochMillis = now + 7_200_000L
        )
        assertEquals(50, qOffsetExpired.unitPrice)
        assertEquals("fish_regular", qOffsetExpired.acquiredVia)

        val afterSale = Instant.parse("2026-12-25T00:00:00Z").toEpochMilli()
        val qExpired = ItemPricing.quote(food, quantity = 1, isPro = true, balance = 100, currentOwned = 0, nowEpochMillis = afterSale)
        assertEquals(30, qExpired.unitPrice)
        assertEquals("fish_pro_discount", qExpired.acquiredVia)

        val qMax = ItemPricing.quote(food, quantity = 3, isPro = true, balance = 500, currentOwned = 9, nowEpochMillis = now)
        assertEquals(ItemPurchaseBlock.MAX_OWNED_REACHED, qMax.block)

        val outfit = ShopItem(
            id = "outfit_crown",
            kind = ShopItemKind.OUTFIT,
            regularPriceFish = 200,
            proPriceFish = 0,
            isProExclusive = true,
            stackable = false
        )
        assertEquals(
            ItemPurchaseBlock.PRO_REQUIRED,
            ItemPricing.quote(outfit, quantity = 1, isPro = false, balance = 500, currentOwned = 0, nowEpochMillis = now).block
        )
        val ownedQuote = ItemPricing.quote(outfit, quantity = 1, isPro = true, balance = 0, currentOwned = 1, nowEpochMillis = now)
        assertEquals("already_owned", ownedQuote.status)
        assertNull(ownedQuote.block)
        assertFalse(ownedQuote.canPurchase)
        assertEquals(
            ItemPurchaseBlock.INVALID_QUANTITY,
            ItemPricing.quote(outfit, quantity = 2, isPro = true, balance = 0, currentOwned = 0, nowEpochMillis = now).block
        )
        assertEquals(
            ItemPurchaseBlock.INVALID_QUANTITY,
            ItemPricing.quote(food, quantity = 0, isPro = true, balance = 500, currentOwned = 0, nowEpochMillis = now).block
        )
        val unavailableItem = outfit.copy(isAvailable = false)
        assertEquals(
            ItemPurchaseBlock.UNAVAILABLE,
            ItemPricing.quote(unavailableItem, quantity = 1, isPro = true, balance = 500, currentOwned = 0, nowEpochMillis = now).block
        )

        val rewardJson = """{"quest":{"amount":15,"daily_cap":45},"friend_greeting":{"amount":5,"daily_cap":15}}"""
        val decodedRules = RewardRules.decodeJSON(rewardJson)
        assertEquals(15, decodedRules["quest"]?.amount)
        assertEquals(45, decodedRules["quest"]?.dailyCap)
        assertEquals(5, decodedRules["friend_greeting"]?.amount)
        assertEquals(15, decodedRules["friend_greeting"]?.dailyCap)
        assertNull(decodedRules["unknown_reason"])

        val grantClamped = decodedRules.decide("quest", "q1", earnedTodayForReason = 35, alreadyClaimed = false)
        assertNotNull(grantClamped)
        assertEquals(10, grantClamped?.delta)
        assertEquals("reward:quest:q1", grantClamped?.idempotencyKey)
        assertNull(decodedRules.decide("quest", "q2", earnedTodayForReason = 45, alreadyClaimed = false))
        assertNull(decodedRules.decide("quest", "q1", earnedTodayForReason = 0, alreadyClaimed = true))
        assertEquals(RewardRules.p0Default, RewardRules.decodeJSON("invalid json"))
        val rules = RewardRules.p0Default
        val defaultGrant = rules.decide("quest", "q1", earnedTodayForReason = 25, alreadyClaimed = false)
        assertNotNull(defaultGrant)
        assertEquals(10, defaultGrant?.delta)
        assertNull(rules.decide("quest", "q2", earnedTodayForReason = 35, alreadyClaimed = false))
        assertNull(rules.decide("quest", "q1", earnedTodayForReason = 0, alreadyClaimed = true))
        assertEquals(10, rules["penguin_energized_bonus"]?.amount)
        assertEquals(15, rules["ad_fish_topup"]?.dailyCap)

        val childA = ShopItem(id = "decor_a", kind = ShopItemKind.DECOR, regularPriceFish = 100, proPriceFish = 60, stackable = false)
        val childB = ShopItem(id = "decor_b", kind = ShopItemKind.DECOR, regularPriceFish = 200, proPriceFish = 120, stackable = false)
        val bundle = ShopItem(
            id = "bundle_ab",
            kind = ShopItemKind.BUNDLE,
            regularPriceFish = 240,
            proPriceFish = 150,
            stackable = false,
            metadataJSON = """{"item_ids":["decor_a","decor_b"]}"""
        )
        val bqPartial = ItemPricing.quoteBundle(bundle, listOf(childA, childB, bundle), setOf("decor_a"), false, 500, 0, now)
        assertEquals(1, bqPartial.ownedChildCount)
        assertEquals(160, bqPartial.quote.totalPrice)
        val bqAll = ItemPricing.quoteBundle(bundle, listOf(childA, childB, bundle), setOf("decor_a", "decor_b"), false, 500, 0, now)
        assertEquals("already_owned", bqAll.quote.status)
    }

    @Test
    fun checkPenguinState() {
        val raw = """
            {"name":"Mochi","hunger":150,"adoptedAt":"2026-12-01T08:30:00+00:00","outfit":{"neck":"scarf_red"},"room":{"wallpaper":"wp_aurora","slots":{"desk":"decor_lamp"}}}
        """.trimIndent()
        val decoded = PenguinState.decodeJSON(raw)
        assertEquals("Mochi", decoded.name)
        assertEquals(100, decoded.hunger)
        assertEquals(Instant.parse("2026-12-01T08:30:00Z").toEpochMilli(), decoded.adoptedAtEpochMillis)
        assertEquals("scarf_red", decoded.outfit["neck"])
        assertEquals("wp_aurora", decoded.room.wallpaper)
        assertEquals("decor_lamp", decoded.room.slots["desk"])
        assertEquals(decoded, PenguinState.decodeJSON(decoded.encodeJSON()))
        assertEquals(PenguinState.CURRENT_VERSION, PenguinState.decodeJSON("bad json").version)
    }

    @Test
    fun checkWorld() {
        val utc = TimeZone.getTimeZone("UTC")
        val morning = Instant.parse("2026-12-12T10:00:00Z").toEpochMilli()
        val night = Instant.parse("2026-12-12T21:00:00Z").toEpochMilli()
        assertEquals(DayPhase.MORNING, DayPhase.from(morning, utc))
        assertEquals(DayPhase.NIGHT, DayPhase.from(night, utc))
        assertEquals(RoomWeather.SNOW, RoomWeather.from("stk_mood_rainy", DayPhase.MORNING))
        assertEquals(RoomWeather.AURORA, RoomWeather.from("stk_mood_happy", DayPhase.NIGHT))

        var layout = PenguinRoomLayout()
        layout = RoomLayoutHelper.equip(layout, RoomSlot.WALLPAPER, "decor_wallpaper_aurora")
        layout = RoomLayoutHelper.equip(layout, RoomSlot.LAMP, "decor_lamp_warm")
        layout = RoomLayoutHelper.equip(layout, RoomSlot.KEEPSAKE, "gacha_aurora_seal")
        assertEquals("decor_wallpaper_aurora", RoomLayoutHelper.equippedItem(layout, RoomSlot.WALLPAPER))
        assertEquals("decor_lamp_warm", RoomLayoutHelper.equippedItem(layout, RoomSlot.LAMP))
        assertEquals("gacha_aurora_seal", RoomLayoutHelper.equippedItem(layout, RoomSlot.KEEPSAKE))

        val keepsakeMeta = RoomDecorMetadata.parse("""{"slot":"keepsake","set_id":"gacha","theme_tag":"aurora"}""")
        assertNotNull(keepsakeMeta)
        assertEquals(RoomSlot.KEEPSAKE, keepsakeMeta?.resolvedSlot)
        assertEquals("gacha", keepsakeMeta?.setID)
        assertEquals("aurora", keepsakeMeta?.themeTag)

        val unequipped = RoomLayoutHelper.unequip(layout, RoomSlot.LAMP)
        assertEquals("", RoomLayoutHelper.equippedItem(unequipped, RoomSlot.LAMP))

        val catalog = listOf(
            ShopItem(
                id = "decor_floor_ice",
                kind = ShopItemKind.DECOR,
                regularPriceFish = 100,
                proPriceFish = 50,
                metadataJSON = """{"slot":"floor"}"""
            )
        )
        val bundle = ShopItem(
            id = "bundle_test",
            kind = ShopItemKind.BUNDLE,
            regularPriceFish = 200,
            proPriceFish = 100,
            metadataJSON = """{"item_ids":["decor_floor_ice"]}"""
        )
        val (appliedLayout, count) = RoomLayoutHelper.applyThemeSet(bundle, catalog, layout)
        assertEquals(1, count)
        assertEquals("decor_floor_ice", appliedLayout.floor)

        // All 8 Antarctica landmarks use .sub subtitle keys matching shared/copy/copy_world.tsv
        assertEquals(8, AdventureCatalog.landmarks.size)
        for (landmark in AdventureCatalog.landmarks) {
            assertEquals("world.landmark.${landmark.id}.title", landmark.titleKey)
            assertEquals("world.landmark.${landmark.id}.sub", landmark.detailKey)
        }

        val post = AdventureCatalog.landmark("glacier_post")!!
        assertEquals(7200.0, AdventureEngine.effectiveDurationSeconds(post, isPro = false), 1e-6)
        assertEquals(3600.0, AdventureEngine.effectiveDurationSeconds(post, isPro = true), 1e-6)

        val advPro = PenguinAdventureState.create(
            destinationID = post.id,
            startedAtEpochMillis = morning,
            returnsAtEpochMillis = morning + 3_600_000L,
            seed = 42uL
        )
        assertEquals(0.0, AdventureEngine.progress(advPro, morning - 1_000L), 1e-6)
        assertEquals(0.5, AdventureEngine.progress(advPro, morning + 1_800_000L), 1e-6)
        assertEquals(1.0, AdventureEngine.progress(advPro, morning + 3_600_000L), 1e-6)
        assertFalse(AdventureEngine.isReadyToClaim(advPro, morning + 1_800_000L))
        assertTrue(AdventureEngine.isReadyToClaim(advPro, morning + 3_600_000L))
        assertFalse(AdventureEngine.isReadyToClaim(advPro.copy(claimed = true), morning + 3_600_000L))
        assertEquals(1800.0, AdventureEngine.remainingSeconds(advPro, morning + 1_800_000L), 1e-6)
        assertEquals(0.0, AdventureEngine.remainingSeconds(advPro, morning + 5_000_000L), 1e-6)
        for (seed in 0uL..25uL) {
            val freeReward = AdventureEngine.rewardFishRange(seed, isPro = false)
            val proReward = AdventureEngine.rewardFishRange(seed, isPro = true)
            assertTrue(freeReward in 10..20)
            assertTrue(proReward in 20..30)
        }
        assertEquals(2, AdventureEngine.collectedLandmarkCount(listOf("glacier_post", "glacier_post:2", "whale_bay")))
        assertEquals(1, AdventureEngine.postcardsCount(isPro = false))
        assertEquals(2, AdventureEngine.postcardsCount(isPro = true))

        val dec5 = Instant.parse("2026-12-05T12:00:00Z").toEpochMilli()
        val dec10 = Instant.parse("2026-12-10T12:00:00Z").toEpochMilli()
        val evtA = SeasonalEventEngine.defaultActiveEvent(dec5, ZoneOffset.UTC)
        val evtB = SeasonalEventEngine.defaultActiveEvent(dec10, ZoneOffset.UTC)
        assertEquals(evtA.availableFromEpochMillis, evtB.availableFromEpochMillis)
        assertEquals(evtA.availableUntilEpochMillis, evtB.availableUntilEpochMillis)
        assertEquals(5, evtA.daysRemaining(dec5) - evtB.daysRemaining(dec10))

        // Dec 31 last-day seasonal event boundary
        val dec31 = Instant.parse("2026-12-31T18:00:00Z").toEpochMilli()
        val decEvent = SeasonalEventEngine.defaultActiveEvent(dec31, ZoneOffset.UTC)
        assertTrue(decEvent.isActive(dec31))
        assertEquals(1, decEvent.daysRemaining(dec31))
        val jan2 = Instant.parse("2027-01-02T00:00:00Z").toEpochMilli()
        assertFalse(decEvent.isActive(jan2))
        assertEquals(0, decEvent.daysRemaining(jan2))

        val prog = SeasonalEventProgress(evtA.id, points = 55, claimedFreeTiers = setOf(1))
        assertFalse(SeasonalEventEngine.canClaimFree(evtA.tiers[0], prog))
        assertTrue(SeasonalEventEngine.canClaimFree(evtA.tiers[1], prog))
        assertFalse(SeasonalEventEngine.canClaimPro(evtA.tiers[0], prog, isPro = false))
        assertTrue(SeasonalEventEngine.canClaimPro(evtA.tiers[0], prog, isPro = true))
    }

    @Test
    fun checkSeasonalEventTierSortingAcrossConstructionCopyAndJson() {
        val tier1 = SeasonalEventTier(1, 20, 15, null, 25, null)
        val tier2 = SeasonalEventTier(2, 50, 20, "decor_lamp_warm", 30, null)
        val tier3 = SeasonalEventTier(3, 90, 25, null, 35, "decor_window_arch")
        val tier4 = SeasonalEventTier(4, 140, 30, null, 45, null)

        val directUnsorted = SeasonalEvent(
            id = "evt_sort_test",
            slug = "sort-test",
            titleI18n = mapOf("en" to "Winter Gala", "zh" to "冬日盛典"),
            badgeAssetKey = "stk_ui_event_lantern",
            availableFromEpochMillis = 1_700_000_000_000L,
            availableUntilEpochMillis = 1_701_000_000_000L,
            tiers = listOf(tier3, tier1, tier4, tier2)
        )
        assertEquals(listOf(1, 2, 3, 4), directUnsorted.tiers.map { it.tier })

        val directSorted = SeasonalEvent(
            id = "evt_sort_test",
            slug = "sort-test",
            titleI18n = mapOf("en" to "Winter Gala", "zh" to "冬日盛典"),
            badgeAssetKey = "stk_ui_event_lantern",
            availableFromEpochMillis = 1_700_000_000_000L,
            availableUntilEpochMillis = 1_701_000_000_000L,
            tiers = listOf(tier1, tier2, tier3, tier4)
        )
        assertEquals(directSorted, directUnsorted)
        assertEquals(directSorted.hashCode(), directUnsorted.hashCode())

        val copiedUnsorted = directSorted.copy(tiers = listOf(tier4, tier2, tier1))
        assertEquals(listOf(1, 2, 4), copiedUnsorted.tiers.map { it.tier })

        val rawUnsortedJson = """
            {
              "id": "evt_json_sort",
              "slug": "json-sort",
              "title_i18n": {"en": "Aurora Night"},
              "badge_asset_key": "stk_ui_winter_star",
              "available_from": 1700000000000,
              "available_until": 1702000000000,
              "tiers": [
                {"tier": 3, "points_required": 90, "free_reward_fish": 25, "pro_reward_fish": 35, "pro_reward_item_id": "decor_window_arch"},
                {"tier": 1, "points_required": 20, "free_reward_fish": 15, "pro_reward_fish": 25},
                {"tier": 2, "points_required": 50, "free_reward_fish": 20, "free_reward_item_id": "decor_lamp_warm", "pro_reward_fish": 30}
              ]
            }
        """.trimIndent()
        val decoded = Json.decodeFromString<SeasonalEvent>(rawUnsortedJson)
        assertEquals(listOf(1, 2, 3), decoded.tiers.map { it.tier })
        assertEquals("Aurora Night", decoded.title("en"))
        assertEquals("stk_ui_winter_star", decoded.badgeAssetKey)

        val reEncoded = Json.encodeToString(decoded)
        assertTrue(reEncoded.contains("\"title_i18n\""))
        assertTrue(reEncoded.contains("\"badge_asset_key\""))
        assertTrue(reEncoded.contains("\"available_from\""))
        assertTrue(reEncoded.contains("\"available_until\""))
        assertTrue(reEncoded.contains("\"points_required\""))
        val roundTripped = Json.decodeFromString<SeasonalEvent>(reEncoded)
        assertEquals(decoded, roundTripped)
        assertEquals(decoded.hashCode(), roundTripped.hashCode())
    }

    @Test
    fun checkPenguinCareAndLeveling() {
        val p0 = PenguinLeveling.progress(0)
        assertEquals(1, p0.level)
        assertEquals(PenguinGrowthStage.CHICK, p0.stage)
        assertEquals(25, p0.neededForNext)

        val p25 = PenguinLeveling.progress(25)
        assertEquals(2, p25.level)
        assertEquals(0, p25.currentInLevel)

        val p275 = PenguinLeveling.progress(275)
        assertEquals(6, p275.level)
        assertEquals(PenguinGrowthStage.JUNIOR, p275.stage)

        val pMax = PenguinLeveling.progress(100_000)
        assertEquals(20, pMax.level)
        assertEquals(PenguinGrowthStage.EXPLORER, pMax.stage)
        assertEquals(1.0, pMax.fraction, 1e-6)

        val t0 = 1_700_000_000_000L
        assertEquals(70, PenguinCare.decayedHunger(80, t0, t0 + 10L * 3_600_000L))
        assertEquals(15, PenguinCare.decayedHunger(80, t0, t0 + 168L * 3_600_000L))
        assertEquals(10, PenguinCare.ENERGIZED_JOURNAL_BONUS_FISH)
        assertEquals(30, PenguinCare.HUNGRY_THRESHOLD)

        // Effective mood transitions: hungry vs fed happy vs sleepy
        val weekAgoIso = IsoTimestamps.format(t0 - 168L * 3_600_000L)
        val nowIso = IsoTimestamps.format(t0)
        val decayedHungry = PenguinState(hunger = 80, hungerUpdatedAt = weekAgoIso, mood = "happy")
        assertEquals(PenguinMood.HUNGRY, PenguinCare.effectiveMood(decayedHungry, t0))

        val fedHappy = PenguinState(hunger = 90, hungerUpdatedAt = nowIso, mood = "happy")
        assertEquals(PenguinMood.HAPPY, PenguinCare.effectiveMood(fedHappy, t0))

        val fedSleepy = PenguinState(hunger = 72, hungerUpdatedAt = nowIso, mood = "sleepy")
        assertEquals(PenguinMood.SLEEPY, PenguinCare.effectiveMood(fedSleepy, t0))

        val peckishSleepy = PenguinState(hunger = 45, hungerUpdatedAt = nowIso, mood = "sleepy")
        assertEquals(PenguinMood.SLEEPY, PenguinCare.effectiveMood(peckishSleepy, t0))

        val peckishDefault = PenguinState(hunger = 45, hungerUpdatedAt = nowIso, mood = "happy")
        assertEquals(PenguinMood.CALM, PenguinCare.effectiveMood(peckishDefault, t0))

        assertFalse(PenguinCare.shouldOfferReturnGift(t0, t0 + 2L * 86_400_000L))
        assertTrue(PenguinCare.shouldOfferReturnGift(t0, t0 + 3L * 86_400_000L))

        val foodMeta = PenguinFoodMetadata.parse(
            """{"hunger_gain":35,"affection_gain":20,"pose":"cheer","line_key":"penguin.feed.line.salmon"}"""
        )
        assertEquals(35, foodMeta.hungerGain)
        assertEquals(20, foodMeta.affectionGain)
        assertEquals("cheer", foodMeta.pose)
        assertEquals("penguin.feed.line.salmon", foodMeta.lineKey)

        val clampedFood = PenguinFoodMetadata.parse("""{"hunger_gain":-5,"affection_gain":-10}""")
        assertEquals(1, clampedFood.hungerGain)
        assertEquals(0, clampedFood.affectionGain)

        val outfitMeta = PenguinOutfitMetadata.parse("""{"slot":"head","unlock_level":3}""")
        assertEquals(PenguinOutfitSlot.HEAD, outfitMeta?.slot)
        assertEquals(3, outfitMeta?.unlockLevel)

        assertEquals(PenguinFullnessTier.HUNGRY, PenguinCare.fullnessTier(20))
        assertEquals(PenguinFullnessTier.PECKISH, PenguinCare.fullnessTier(45))
        assertEquals(PenguinFullnessTier.COZY, PenguinCare.fullnessTier(72))
        assertEquals(PenguinFullnessTier.ENERGIZED, PenguinCare.fullnessTier(90))
        assertEquals(5, PenguinCare.petAffectionXP(70))
        assertEquals(8, PenguinCare.petAffectionXP(88))

        val p18 = PenguinLeveling.progress(18)
        assertEquals(7, p18.remainingXP)
        assertTrue(p18.isCloseToLevelUp)
        assertTrue(p18.willLevelUp(10))
    }

    @Test
    fun checkProgress() {
        val daily = QuestCatalog.dailyQuests("2026-11-24")
        assertEquals(3, daily.size)
        assertTrue(daily.all { it.rewardFish in 10..15 })
        assertTrue(daily.sumOf { it.rewardFish } <= 45)
        assertEquals(
            listOf("write_journal", "place_sticker", "care_penguin", "mood_checkin", "extra_journal"),
            QuestCatalog.allDailyPool.map { it.id }
        )
        assertEquals(
            listOf(
                "first_page",
                "ten_pages",
                "fifty_pages",
                "hundred_pages",
                "five_moods",
                "streak_7",
                "streak_30",
                "night_owl",
                "collector"
            ),
            QuestCatalog.achievements.map { it.id }
        )

        // DailyQuestKind.resolve whitespace/newline trimming & case-insensitivity
        assertEquals(DailyQuestKind.WRITE_JOURNAL, DailyQuestKind.resolve("  write_journal \n"))
        assertEquals(DailyQuestKind.WRITE_JOURNAL, DailyQuestKind.resolve("\tJOURNAL_SAVE\r\n"))
        assertEquals(DailyQuestKind.PLACE_STICKER, DailyQuestKind.resolve("  Place_Sticker "))
        assertEquals(DailyQuestKind.PLACE_STICKER, DailyQuestKind.resolve(" sticker_place\n"))
        assertEquals(DailyQuestKind.CARE_PENGUIN, DailyQuestKind.resolve("  CARE_PENGUIN\t"))
        assertEquals(DailyQuestKind.CARE_PENGUIN, DailyQuestKind.resolve(" penguin_care "))
        assertEquals(DailyQuestKind.MOOD_CHECK_IN, DailyQuestKind.resolve("  MOOD_CHECKIN\n"))
        assertEquals(DailyQuestKind.EXTRA_JOURNAL, DailyQuestKind.resolve("  extra_journal  "))
        assertEquals(DailyQuestKind.WRITE_JOURNAL, DailyQuestKind.resolve("   unknown_kind  "))
        assertEquals(35, daily.sumOf { it.rewardFish })
        assertEquals("gacha_ice_tea", GachaEngine.canonicalPrizeID("gacha_aurora_tea"))

        val dates = setOf("2026-11-20", "2026-11-21", "2026-11-22", "2026-11-24")
        val noFreeze = StreakCalculator.evaluate(dates, emptySet(), 0, "2026-11-24")
        assertEquals(1, noFreeze.streakDays)
        assertTrue(noFreeze.newlyFrozenDates.isEmpty())

        val bridged = StreakCalculator.evaluate(dates, emptySet(), 1, "2026-11-24")
        assertEquals(5, bridged.streakDays)
        assertEquals(setOf("2026-11-23"), bridged.newlyFrozenDates)

        // Missed yesterday with freeze bridges to 2026-11-22
        val missedYesterday = StreakCalculator.evaluate(
            entryDates = setOf("2026-11-21", "2026-11-22"),
            frozenDates = emptySet(),
            availableFreezes = 1,
            today = "2026-11-24"
        )
        assertEquals(3, missedYesterday.streakDays)
        assertEquals(setOf("2026-11-23"), missedYesterday.newlyFrozenDates)

        // Isolated day must not waste a streak freeze
        val isolated = StreakCalculator.evaluate(
            entryDates = setOf("2026-11-24"),
            frozenDates = emptySet(),
            availableFreezes = 2,
            today = "2026-11-24"
        )
        assertEquals(1, isolated.streakDays)
        assertTrue(isolated.newlyFrozenDates.isEmpty())

        // Yesterday backfill counts naturally without freezes
        val backfilled = StreakCalculator.evaluate(
            entryDates = setOf("2026-11-21", "2026-11-22", "2026-11-23"),
            frozenDates = emptySet(),
            availableFreezes = 0,
            today = "2026-11-24"
        )
        assertEquals(3, backfilled.streakDays)
        assertTrue(backfilled.newlyFrozenDates.isEmpty())

        // Gacha pool, reward mappings, and canonical alias duplicate detection
        assertEquals(16, GachaEngine.defaultPool.size)
        assertEquals(272, GachaEngine.defaultPool.sumOf { it.weight })
        assertTrue(GachaEngine.defaultPool.all { it.rewardShopItemID.isNotBlank() })
        assertEquals("gacha_ice_tea", GachaEngine.canonicalPrizeID("gacha_aurora_tea"))
        assertEquals("outfit_head_beanie", GachaEngine.fallbackRewardItemID("gacha_knit_hat"))
        assertEquals("decor_lamp_warm", GachaEngine.fallbackRewardItemID("gacha_star_lantern"))
        assertEquals("decor_window_arch", GachaEngine.fallbackRewardItemID("gacha_crystal_igloo"))
        assertEquals("food_cocoa", GachaEngine.fallbackRewardItemID("gacha_ice_tea"))
        assertEquals("food_cocoa", GachaEngine.fallbackRewardItemID("gacha_aurora_tea"))

        val legacyPoolEntry = Json.decodeFromString<GachaPoolEntry>(
            """{"id":"gacha_ice_tea","rarity":"common","weight":10,"asset_key":"stk_item_gacha_tea"}"""
        )
        assertEquals("", legacyPoolEntry.rewardShopItemID)
        assertEquals("food_cocoa", legacyPoolEntry.resolvedRewardShopItemID)

        assertEquals(60, GachaEngine.effectivePullPrice(isPro = false))
        assertEquals(45, GachaEngine.effectivePullPrice(isPro = true))
        val firstDraw = GachaEngine.draw(ownedIDs = emptySet(), seed = 42uL)!!
        assertFalse(firstDraw.isDuplicate)
        assertFalse(firstDraw.pityTriggered)
        assertEquals(0, firstDraw.refundFish)
        val dupDraw = GachaEngine.draw(ownedIDs = setOf(firstDraw.prize.id), seed = 42uL)!!
        assertTrue(dupDraw.isDuplicate)
        assertTrue(dupDraw.refundFish in 15..20)
        val allExceptLast = GachaEngine.defaultPool.dropLast(1).map { it.id }.toSet()
        val pityDraw = GachaEngine.draw(
            ownedIDs = allExceptLast,
            consecutiveDuplicates = GachaEngine.PITY_UNOWNED_THRESHOLD - 1,
            seed = 42uL
        )!!
        assertFalse(pityDraw.isDuplicate)
        assertTrue(pityDraw.pityTriggered)
        assertEquals(GachaEngine.defaultPool.last().id, pityDraw.prize.id)

        // Canonical alias duplicate detection: owning legacy "gacha_aurora_tea" flags "gacha_ice_tea" as duplicate
        val teaPool = listOf(GachaEngine.defaultPool.first { it.id == "gacha_ice_tea" })
        val aliasDup = GachaEngine.draw(pool = teaPool, ownedIDs = setOf("gacha_aurora_tea"), seed = 7uL)!!
        assertTrue(aliasDup.isDuplicate)
        assertEquals(GachaRarity.COMMON.duplicateRefundFish, aliasDup.refundFish)

        assertTrue(ProPerks.canClaimMonthlyGift(true, "2026-12", emptySet()))
        assertFalse(ProPerks.canClaimMonthlyGift(false, "2026-12", emptySet()))
        assertFalse(ProPerks.canClaimMonthlyFreeze(true, "2026-12", emptySet(), ownedFreezes = 2))
        assertTrue(SalePricing.isSaleActive(20, 2000L, 50, 1000L))
        assertFalse(SalePricing.isSaleActive(20, 500L, 50, 1000L))
    }

    @Test
    fun checkSkeletonRig() {
        val order = PenguinBoneID.topologicalOrder
        assertEquals(19, order.size)
        assertEquals(19, order.toSet().size)
        val seen = mutableSetOf<PenguinBoneID>()
        for (bone in order) {
            val parent = bone.parent
            if (parent == null) {
                assertEquals(PenguinBoneID.ROOT, bone)
            } else {
                assertTrue(seen.contains(parent))
            }
            seen += bone
        }

        val restWorld = SkeletonFK.evaluateWorldTransforms(RigPose.rest)
        assertEquals(0.40, restWorld.getValue(PenguinBoneID.ROOT).y, 1e-6)
        assertEquals(0.04, restWorld.getValue(PenguinBoneID.TORSO).y, 1e-6)
        assertTrue(restWorld.getValue(PenguinBoneID.HEAD_SOCKET).y < restWorld.getValue(PenguinBoneID.TORSO).y)

        val rotatedTorso = SkeletonFK.evaluateWorldTransforms(
            RigPose(bones = mapOf(PenguinBoneID.TORSO to BoneTransform(rotationDeg = 90.0)))
        )
        assertEquals(0.18, rotatedTorso.getValue(PenguinBoneID.HEAD).x, 1e-5)
        assertEquals(0.04, rotatedTorso.getValue(PenguinBoneID.HEAD).y, 1e-5)
        assertEquals(90.0, rotatedTorso.getValue(PenguinBoneID.HEAD_SOCKET).rotationDeg, 1e-5)

        // Squash pinned at root FK check
        val squashWorld = SkeletonFK.evaluateWorldTransforms(
            RigPose(bones = mapOf(PenguinBoneID.ROOT to BoneTransform(scaleX = 1.15, scaleY = 0.85)))
        )
        assertEquals(0.40, squashWorld.getValue(PenguinBoneID.ROOT).y, 1e-6)
        assertTrue(squashWorld.getValue(PenguinBoneID.HEAD).y > restWorld.getValue(PenguinBoneID.HEAD).y)

        // Crossfade blend clamping & midpoint interpolation
        val poseA = SkeletonClipEvaluator.evaluate(PenguinAnimState.IDLE, 0.5, enableBlink = false)
        val poseB = SkeletonClipEvaluator.evaluate(PenguinAnimState.WAVING, 0.5, enableBlink = false)
        val blend0 = SkeletonClipEvaluator.blend(poseA, poseB, progress = -0.5)
        val blend1 = SkeletonClipEvaluator.blend(poseA, poseB, progress = 1.5)
        val blendMid = SkeletonClipEvaluator.blend(poseA, poseB, progress = 0.5, eased = false)
        assertEquals(poseA.eyes, blend0.eyes)
        assertEquals(
            poseA.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg,
            blend0.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg,
            1e-6
        )
        assertEquals(poseB.eyes, blend1.eyes)
        assertEquals(
            poseB.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg,
            blend1.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg,
            1e-6
        )
        val expectedMidFlipper = (
            poseA.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg +
                poseB.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg
            ) * 0.5
        assertEquals(expectedMidFlipper, blendMid.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg, 1e-6)

        // Autonomous blink determinism, interval [2.78, 5.52]s, and duration [0.12, 0.16]s
        assertEquals(
            SkeletonClipEvaluator.blinkFactor(4.15, 12345uL),
            SkeletonClipEvaluator.blinkFactor(4.15, 12345uL),
            0.0
        )
        val blinkStarts = mutableListOf<Double>()
        val blinkDurations = mutableListOf<Double>()
        var inBlink = false
        var currentStart = 0.0
        val dtSample = 0.01
        for (i in 0 until 12_000) {
            val sampleTime = i * dtSample
            val factor = SkeletonClipEvaluator.blinkFactor(sampleTime, 0x5049_5032uL)
            assertTrue(factor in 0.0..1.0)
            if (factor > 0.01 && !inBlink) {
                inBlink = true
                currentStart = sampleTime
                blinkStarts += sampleTime
            } else if (factor <= 0.01 && inBlink) {
                inBlink = false
                blinkDurations += (sampleTime - currentStart)
            }
        }
        assertTrue("expected >= 20 blinks in 120s, got ${blinkStarts.size}", blinkStarts.size >= 20)
        for (i in 1 until blinkStarts.size) {
            val gap = blinkStarts[i] - blinkStarts[i - 1]
            assertTrue("blink interval $gap outside [2.78, 5.52]", gap in 2.78..5.52)
        }
        for (dur in blinkDurations) {
            assertTrue("blink duration $dur outside [0.12, 0.16]", dur in 0.12..0.16)
        }
        assertFalse(SkeletonClipEvaluator.blinkFactor(1_700_000_000.5, 99uL).isNaN())

        val spring = SpringBoneState()
        spring.triggerScarfImpulse(180.0)
        spring.triggerSquashImpulse(-1.8)
        spring.step(1.0 / 60.0, targetGaze = RigPoint(0.5, -0.3))
        val activePose = spring.apply(RigPose.rest)
        val rootAfter = activePose.transform(PenguinBoneID.ROOT)
        assertEquals(1.0, rootAfter.scaleX * rootAfter.scaleX * rootAfter.scaleY, 1e-4)

        repeat(210) {
            spring.step(1.0 / 60.0, targetGaze = RigPoint.zero)
        }
        assertTrue(abs(spring.angle1Deg) < 0.05)
        assertTrue(abs(spring.angle2Deg) < 0.05)
        assertTrue(abs(spring.squashOffset) < 0.005)

        spring.step(5.0)
        assertFalse(spring.angle1Deg.isNaN())

        assertEquals(12, PenguinAnimState.entries.size)
        for (state in PenguinAnimState.entries) {
            for (sample in listOf(0.0, 0.25, 0.68, 2.35, 11.4)) {
                val world = SkeletonFK.evaluateWorldTransforms(SkeletonClipEvaluator.evaluate(state, sample))
                assertEquals(PenguinBoneID.entries.size, world.size)
                assertTrue(world.values.all { it.x.isFinite() && it.y.isFinite() && it.rotationDeg.isFinite() })
            }
        }

        // Walking alternating foot lift stays visible below belly
        val walkA = SkeletonClipEvaluator.evaluate(PenguinAnimState.WALKING, 0.17, enableBlink = false)
        val walkB = SkeletonClipEvaluator.evaluate(PenguinAnimState.WALKING, 0.51, enableBlink = false)
        assertTrue(walkA.transform(PenguinBoneID.LEFT_FOOT).dy < -0.01)
        assertTrue(walkB.transform(PenguinBoneID.RIGHT_FOOT).dy < -0.01)
        assertTrue(walkA.transform(PenguinBoneID.LEFT_FOOT).dy >= -0.020)
        assertTrue(walkB.transform(PenguinBoneID.RIGHT_FOOT).dy >= -0.020)

        val wavePose = SkeletonClipEvaluator.evaluate(PenguinAnimState.WAVING, 0.25, enableBlink = false)
        assertEquals(EyeExpression.HAPPY, wavePose.eyes)
        assertTrue(wavePose.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg < -70.0)

        // Eating alternates CHOMP / CLOSED
        val eatOpen = SkeletonClipEvaluator.evaluate(PenguinAnimState.EATING, 0.105, enableBlink = false)
        val eatClose = SkeletonClipEvaluator.evaluate(PenguinAnimState.EATING, 0.315, enableBlink = false)
        assertEquals(BeakExpression.CHOMP, eatOpen.beak)
        assertEquals(BeakExpression.CLOSED, eatClose.beak)

        val danglePose = SkeletonClipEvaluator.evaluate(PenguinAnimState.DRAGGED_DANGLE, 0.06, enableBlink = false)
        assertEquals(BeakExpression.O_MOUTH, danglePose.beak)
        assertTrue(abs(danglePose.transform(PenguinBoneID.LEFT_FOOT).rotationDeg) > 15.0)
    }

    @Test
    fun checkCrossPlatformParityFixes() {
        // 1. IsoTimestamps.format truncates milliseconds for iOS JSONDecoder(.iso8601) compatibility
        val formatted = IsoTimestamps.format(1_797_107_445_987L)
        assertFalse("formatted timestamp must not contain fractional seconds: $formatted", formatted.contains("."))
        assertTrue(formatted.endsWith("Z"))
        // 2. IsoTimestamps.parseOrNull accepts fractional seconds and +00:00 offsets
        assertNotNull(IsoTimestamps.parseOrNull("2026-12-12T20:30:45.123Z"))
        assertNotNull(IsoTimestamps.parseOrNull("2026-12-12T20:30:45+00:00"))
        // 3. DailyQuestKind.resolve trims whitespace matching Swift
        assertEquals(DailyQuestKind.CARE_PENGUIN, DailyQuestKind.resolve("  penguin_care \n"))
        // 4. AntarcticaLandmark subtitleKey / detailKey point to real .sub copy key
        val landmark = AdventureCatalog.landmark("glacier_post")!!
        assertEquals("world.landmark.glacier_post.sub", landmark.subtitleKey)
        assertEquals("world.landmark.glacier_post.sub", landmark.detailKey)
        // 5. Invalid calendar date rejected consistently
        assertNull(DateKeys.parse("2026-02-31"))
        // 6. Legacy alias gacha_aurora_tea deduplicates against gacha_ice_tea
        val singlePool = listOf(GachaEngine.defaultPool.first { it.id == "gacha_ice_tea" })
        val draw = GachaEngine.draw(pool = singlePool, ownedIDs = setOf("gacha_aurora_tea"), seed = 1uL)!!
        assertTrue(draw.isDuplicate)
        assertEquals(15, draw.refundFish)
    }
}

