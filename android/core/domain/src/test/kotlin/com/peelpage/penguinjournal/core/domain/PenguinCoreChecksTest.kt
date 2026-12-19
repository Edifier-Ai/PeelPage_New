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
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.progress.QuestCatalog
import com.peelpage.penguinjournal.core.domain.progress.StreakCalculator
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import com.peelpage.penguinjournal.core.domain.world.RoomLayoutHelper
import com.peelpage.penguinjournal.core.domain.world.RoomSlot
import com.peelpage.penguinjournal.core.domain.world.RoomWeather
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventEngine
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventProgress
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
                    caption = "Hello",
                    fontSize = 64.0,
                    textColorToken = "lavender",
                    textAlignment = "center",
                    isBold = true,
                    isItalic = false
                )
            )
        )
        val roundTrip = CanvasDocument.decodeJSON(CanvasDocument.encodeJSON(doc))
        assertEquals(1, roundTrip.version)
        assertEquals(390.0, roundTrip.canvasReferenceWidth, 1e-6)
        val item = roundTrip.items.single()
        assertEquals(1.0, item.x, 1e-6)
        assertEquals(0.0, item.y, 1e-6)
        assertEquals(0.08, item.widthRatio, 1e-6)
        assertEquals(48.0, item.fontSize ?: 0.0, 1e-6)
        assertEquals(listOf("item_1"), roundTrip.lockedItemIDs)
        assertTrue(roundTrip.clearingLocks(setOf("stk_test")).lockedItemIDs.isEmpty())
        assertEquals(CanvasDocument.empty, CanvasDocument.decodeJSON("not json"))
    }

    @Test
    fun checkPolicies() {
        assertTrue(PhotoPolicy.canAddPhoto(2, isPro = false))
        assertFalse(PhotoPolicy.canAddPhoto(3, isPro = false))
        assertTrue(PhotoPolicy.canAddPhoto(9, isPro = true))

        assertFalse(PromptPolicy.isLocked(3, isPro = false))
        assertTrue(PromptPolicy.isLocked(4, isPro = false))

        assertTrue(PaperPolicy.freeThemeIDs.size >= 3)
        assertFalse(PaperPolicy.isLocked("paper_oat_ruled", isPro = false))
        assertTrue(PaperPolicy.isLocked("paper_kraft", isPro = false))
        assertFalse(PaperPolicy.isLocked("paper_kraft", isPro = true))

        assertFalse(FontPolicy.isLocked("rounded", isPro = false))
        assertTrue(FontPolicy.isLocked("noteworthy", isPro = false))
        assertEquals(7, MoodStickerPolicy.freeMoodStickerIDs.size)
        assertEquals("stk_mood_happy", MoodStickerPolicy.DEFAULT_ONBOARDING_GIFT_STICKER_ID)
        assertTrue(MoodStickerPolicy.isFreeMood("stk_mood_happy"))
        assertFalse(MoodStickerPolicy.isFreeMood("stk_mood_cozy"))
        assertFalse(JournalContentPolicy.isFullJournalEligible("", "hi", 0, 0))
        assertTrue(JournalContentPolicy.isFullJournalEligible("", "今天和企鹅一起散步了很开心", 0, 0))
        assertTrue(JournalContentPolicy.isFullJournalEligible("", "", 1, 0))

        val code = DisplayCode.make()
        assertTrue(code.startsWith("PG-"))
        assertEquals(9, code.length)
        assertFalse(code.substring(3).any { it in setOf('0', 'O', '1', 'I') })

        val decodedRules = Json.decodeFromString<EconomyRules>("{}")
        assertEquals(EconomyRules.p0Default, decodedRules)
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
            saleUntilIso = "2026-12-20T00:00:00Z",
            stackable = true,
            maxOwned = 10
        )
        val qSale = ItemPricing.quote(food, quantity = 2, isPro = false, balance = 100, currentOwned = 0, nowEpochMillis = now)
        assertEquals(20, qSale.unitPrice)
        assertEquals(40, qSale.totalPrice)
        assertEquals("sale", qSale.acquiredVia)

        val afterSale = Instant.parse("2026-12-25T00:00:00Z").toEpochMilli()
        val qExpired = ItemPricing.quote(food, quantity = 1, isPro = true, balance = 100, currentOwned = 0, nowEpochMillis = afterSale)
        assertEquals(30, qExpired.unitPrice)
        assertEquals("fish_pro_discount", qExpired.acquiredVia)

        val qMax = ItemPricing.quote(food, quantity = 3, isPro = true, balance = 500, currentOwned = 9, nowEpochMillis = now)
        assertEquals(ItemPurchaseBlock.MAX_OWNED_REACHED, qMax.block)

        val rules = RewardRules.p0Default
        val grantClamped = rules.decide("quest", "q1", earnedTodayForReason = 25, alreadyClaimed = false)
        assertNotNull(grantClamped)
        assertEquals(10, grantClamped?.delta)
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
        val raw = """{"name":"Mochi","hunger":150,"outfit":{"neck":"scarf_red"},"room":{"wallpaper":"wp_aurora","slots":{"desk":"decor_lamp"}}}"""
        val decoded = PenguinState.decodeJSON(raw)
        assertEquals("Mochi", decoded.name)
        assertEquals(100, decoded.hunger)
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
        layout = RoomLayoutHelper.equip(layout, RoomSlot.KEEPSAKE, "gacha_aurora_seal")
        assertEquals("decor_wallpaper_aurora", RoomLayoutHelper.equippedItem(layout, RoomSlot.WALLPAPER))
        assertEquals("gacha_aurora_seal", RoomLayoutHelper.equippedItem(layout, RoomSlot.KEEPSAKE))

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

        assertEquals(8, AdventureCatalog.landmarks.size)
        val post = AdventureCatalog.landmark("glacier_post")!!
        assertEquals(7200.0, AdventureEngine.effectiveDurationSeconds(post, isPro = false), 1e-6)
        assertEquals(3600.0, AdventureEngine.effectiveDurationSeconds(post, isPro = true), 1e-6)
        assertEquals(2, AdventureEngine.collectedLandmarkCount(listOf("glacier_post", "glacier_post:2", "whale_bay")))
        assertEquals(1, AdventureEngine.postcardsCount(isPro = false))
        assertEquals(2, AdventureEngine.postcardsCount(isPro = true))

        val dec5 = Instant.parse("2026-12-05T12:00:00Z").toEpochMilli()
        val dec10 = Instant.parse("2026-12-10T12:00:00Z").toEpochMilli()
        val evtA = SeasonalEventEngine.defaultActiveEvent(dec5, ZoneOffset.UTC)
        val evtB = SeasonalEventEngine.defaultActiveEvent(dec10, ZoneOffset.UTC)
        assertEquals(evtA.availableFromEpochMillis, evtB.availableFromEpochMillis)
        assertEquals(5, evtA.daysRemaining(dec5) - evtB.daysRemaining(dec10))

        val prog = SeasonalEventProgress(evtA.id, points = 55, claimedFreeTiers = setOf(1))
        assertFalse(SeasonalEventEngine.canClaimFree(evtA.tiers[0], prog))
        assertTrue(SeasonalEventEngine.canClaimFree(evtA.tiers[1], prog))
        assertFalse(SeasonalEventEngine.canClaimPro(evtA.tiers[0], prog, isPro = false))
        assertTrue(SeasonalEventEngine.canClaimPro(evtA.tiers[0], prog, isPro = true))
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

        assertFalse(PenguinCare.shouldOfferReturnGift(t0, t0 + 2L * 86_400_000L))
        assertTrue(PenguinCare.shouldOfferReturnGift(t0, t0 + 3L * 86_400_000L))

        val foodMeta = PenguinFoodMetadata.parse("""{"hunger_gain":30,"affection_gain":20}""")
        assertEquals(30, foodMeta.hungerGain)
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
        assertEquals(35, daily.sumOf { it.rewardFish })
        assertEquals("gacha_ice_tea", GachaEngine.canonicalPrizeID("gacha_aurora_tea"))

        val dates = setOf("2026-11-20", "2026-11-21", "2026-11-22", "2026-11-24")
        assertEquals(1, StreakCalculator.evaluate(dates, emptySet(), 0, "2026-11-24").streakDays)
        val bridged = StreakCalculator.evaluate(dates, emptySet(), 1, "2026-11-24")
        assertEquals(5, bridged.streakDays)
        assertEquals(setOf("2026-11-23"), bridged.newlyFrozenDates)

        assertEquals(16, GachaEngine.defaultPool.size)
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

        var blinkTransitions = 0
        var wasBlinking = false
        var t = 0.0
        while (t <= 120.0) {
            val f = SkeletonClipEvaluator.blinkFactor(t)
            assertTrue(f in 0.0..1.0)
            val isBlinking = f > 0.01
            if (isBlinking && !wasBlinking) blinkTransitions += 1
            wasBlinking = isBlinking
            t += 0.01
        }
        assertTrue(blinkTransitions >= 20)
        assertFalse(SkeletonClipEvaluator.blinkFactor(1_700_000_000.5).isNaN())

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

        for (state in PenguinAnimState.entries) {
            for (sample in listOf(0.0, 0.25, 0.68, 2.35, 11.4)) {
                val world = SkeletonFK.evaluateWorldTransforms(SkeletonClipEvaluator.evaluate(state, sample))
                assertTrue(world.values.all { it.x.isFinite() && it.y.isFinite() && it.rotationDeg.isFinite() })
            }
        }
        val wavePose = SkeletonClipEvaluator.evaluate(PenguinAnimState.WAVING, 0.25, enableBlink = false)
        assertEquals(EyeExpression.HAPPY, wavePose.eyes)
        assertTrue(wavePose.transform(PenguinBoneID.RIGHT_FLIPPER).rotationDeg < -70.0)

        val danglePose = SkeletonClipEvaluator.evaluate(PenguinAnimState.DRAGGED_DANGLE, 0.06, enableBlink = false)
        assertEquals(BeakExpression.O_MOUTH, danglePose.beak)
    }
}
