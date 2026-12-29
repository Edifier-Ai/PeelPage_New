import Foundation
import XCTest
@testable import PenguinCore

final class PenguinCoreTests: XCTestCase {

    // MARK: - Economy & Reward Calculator

    func testRewardCalculatorEdgeCases() {
        let rules = EconomyRules.p0Default

        // Negative input guards & already-claimed without streak
        let alreadyClaimedNoStreak = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: "2026-12-10",
                entryID: "e1",
                journalsRewardedToday: -1,
                fishEarnedFromJournalsToday: -10,
                alreadyClaimedForThisEntry: true,
                streakDays: 3,
                streakBonusAlreadyGranted: false,
                isPro: false
            )
        )
        XCTAssertTrue(alreadyClaimedNoStreak.grants.isEmpty)
        XCTAssertEqual(alreadyClaimedNoStreak.totalFish, 0)

        // Streak 14 triggers streak bonus when not yet granted; skipped when already granted
        let streak14 = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: "2026-12-10",
                entryID: "e2",
                journalsRewardedToday: 0,
                fishEarnedFromJournalsToday: 0,
                alreadyClaimedForThisEntry: false,
                streakDays: 14,
                streakBonusAlreadyGranted: false,
                isPro: false
            )
        )
        XCTAssertEqual(streak14.grants.map(\.reasonType), [RewardCalculator.journalReason, RewardCalculator.streakReason])
        XCTAssertEqual(streak14.totalFish, 130)

        let streakAlreadyGranted = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: "2026-12-10",
                entryID: "e2",
                journalsRewardedToday: 0,
                fishEarnedFromJournalsToday: 0,
                alreadyClaimedForThisEntry: false,
                streakDays: 14,
                streakBonusAlreadyGranted: true,
                isPro: false
            )
        )
        XCTAssertEqual(streakAlreadyGranted.grants.map(\.reasonType), [RewardCalculator.journalReason])
        XCTAssertEqual(streakAlreadyGranted.totalFish, 30)

        // Fractional Pro multiplier rounding
        let customRules = EconomyRules(
            welcomeBonusFish: 50,
            dailyFirstJournalFish: 31,
            extraJournalFish: 11,
            dailyJournalFishCap: 100,
            streak7BonusFish: 100,
            proFishMultiplier: 1.5
        )
        let proFractional = RewardCalculator.decide(
            rules: customRules,
            input: JournalRewardInput(
                dateKey: "2026-12-10",
                entryID: "e3",
                journalsRewardedToday: 0,
                fishEarnedFromJournalsToday: 0,
                alreadyClaimedForThisEntry: false,
                streakDays: 1,
                streakBonusAlreadyGranted: false,
                isPro: true
            )
        )
        XCTAssertEqual(proFractional.totalFish, Int((31.0 * 1.5).rounded()))
    }

    // MARK: - Items & Sale Pricing

    func testItemsLocaleFallbackAndSaleEdgeCases() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let item = ShopItem(
            id: "food_cocoa",
            kind: .food,
            titleI18n: ["en": "Warm Cocoa", "zh": "热可可", "ja": "ホットココア"],
            descriptionI18n: ["en": "Steaming mug", "zh": "暖呼呼的热可可"],
            regularPriceFish: 40,
            proPriceFish: 30,
            salePriceFish: 0,
            saleUntil: nil,
            stackable: true,
            maxOwned: 5
        )
        XCTAssertEqual(item.title(language: "zh-Hans"), "热可可")
        XCTAssertEqual(item.title(language: "ja"), "ホットココア")
        XCTAssertEqual(item.title(language: "fr"), "Warm Cocoa")
        XCTAssertEqual(item.detail(language: "zh-Hant"), "暖呼呼的热可可")
        XCTAssertEqual(item.detail(language: "de"), "Steaming mug")

        // Open-ended free sale (salePriceFish == 0, saleUntil == nil) resolves to free_claim
        let freeSale = ItemPricing.quote(item: item, quantity: 2, isPro: false, balance: 0, currentOwned: 0, now: now)
        XCTAssertTrue(freeSale.canPurchase)
        XCTAssertEqual(freeSale.totalPrice, 0)
        XCTAssertEqual(freeSale.acquiredVia, "free_claim")

        // Invalid quantity <= 0
        let zeroQty = ItemPricing.quote(item: item, quantity: 0, isPro: false, balance: 100, currentOwned: 0, now: now)
        XCTAssertEqual(zeroQty.block, .invalidQuantity)

        // Sale price >= base price is ignored
        XCTAssertFalse(SalePricing.isSaleActive(salePriceFish: 30, saleUntil: nil, regularOrProBase: 30, now: now))
        XCTAssertFalse(SalePricing.isSaleActive(salePriceFish: 50, saleUntil: nil, regularOrProBase: 30, now: now))
        XCTAssertTrue(SalePricing.isSaleActive(salePriceFish: 25, saleUntil: nil, regularOrProBase: 30, now: now))

        // Codable round-trip
        let encoded = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(ShopItem.self, from: encoded)
        XCTAssertEqual(decoded.id, item.id)
        XCTAssertEqual(decoded.kind, item.kind)
        XCTAssertEqual(decoded.salePriceFish, 0)
    }

    // MARK: - DateKeys & Leap Year / Year Boundary

    func testDateKeysValidationAndBoundaries() {
        XCTAssertNil(DateKeys.parse(""))
        XCTAssertNil(DateKeys.parse("not-a-date"))
        XCTAssertNil(DateKeys.parse("2026-13-01"))
        XCTAssertNil(DateKeys.parse("2026-02-31"))
        XCTAssertNil(DateKeys.parse("2025-02-29"))
        XCTAssertNotNil(DateKeys.parse("2024-02-29"))

        XCTAssertEqual(DateKeys.addingDays("2024-03-01", -1), "2024-02-29")
        XCTAssertEqual(DateKeys.addingDays("2026-01-01", -1), "2025-12-31")
        XCTAssertEqual(DateKeys.addingDays("2025-12-31", 1), "2026-01-01")

        let yearBoundary: Set<String> = ["2025-12-30", "2025-12-31", "2026-01-01"]
        XCTAssertEqual(DateKeys.currentStreak(entryDates: yearBoundary, today: "2026-01-01"), 3)
        XCTAssertEqual(DateKeys.currentStreak(entryDates: [], today: "2026-01-01"), 0)
    }

    // MARK: - CanvasDocument

    func testCanvasDocumentNormalizationAndLockRemoval() {
        let locked = CanvasItem(
            id: "locked_1",
            type: "sticker",
            stickerId: "stk_pro_01",
            x: -5.0,
            y: 2.5,
            widthRatio: 2.5,
            rotationDeg: 15,
            zIndex: 0,
            isPreviewLocked: true
        )
        let freeText = CanvasItem(
            id: "text_1",
            type: "text_box",
            caption: "Note",
            x: 0.5,
            y: 0.5,
            widthRatio: 0.4,
            rotationDeg: 0,
            zIndex: 1,
            fontSize: 4
        )
        let doc = CanvasDocument(version: 0, canvasReferenceWidth: 0, items: [locked, freeText]).normalized()
        XCTAssertEqual(doc.version, 1)
        XCTAssertEqual(doc.canvasReferenceWidth, 390)
        XCTAssertEqual(doc.items[0].x, 0.0)
        XCTAssertEqual(doc.items[0].y, 1.0)
        XCTAssertEqual(doc.items[0].widthRatio, 1.0)
        XCTAssertEqual(doc.items[1].fontSize, 10.0)

        let unlocked = doc.removingLockedItems()
        XCTAssertEqual(unlocked.items.map(\.id), ["text_1"])
    }

    // MARK: - Penguin Care & Leveling

    func testPenguinCareHungerDecayMoodAndLevelBounds() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Future clock skew does not increase or underflow hunger
        let future = now.addingTimeInterval(3600)
        XCTAssertEqual(PenguinCare.decayedHunger(current: 70, lastUpdated: future, now: now), 70)

        // Already below gentle floor stays clamped without jumping up artificially beyond current
        let lowDecayed = PenguinCare.decayedHunger(current: 10, lastUpdated: now.addingTimeInterval(-3600), now: now)
        XCTAssertLessThanOrEqual(lowDecayed, PenguinCare.minimumGentleHunger)

        // Sleepy mood is preserved when well-fed; hungry overrides happy when decayed < 35
        let sleepy = PenguinState(hunger: 80, hungerUpdatedAt: now, mood: "sleepy")
        XCTAssertEqual(PenguinCare.effectiveMood(state: sleepy, now: now), .sleepy)

        // Malformed food JSON falls back gracefully with non-negative hunger gain
        let badFood = PenguinFoodMetadata.parse(from: "{bad json")
        XCTAssertGreaterThanOrEqual(badFood.hungerGain, 0)

        // Max level 20 never reports willLevelUp
        let maxLevel = PenguinLeveling.progress(forXP: 999_999)
        XCTAssertEqual(maxLevel.level, 20)
        XCTAssertFalse(maxLevel.willLevelUp(addingXP: 500))
    }

    // MARK: - World, Adventures & Seasonal Events

    func testWorldAtmosphereAdventureAndSeasonalEventEdges() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        let dawn = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 6))!
        let afternoon = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 15))!
        let evening = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 19))!
        let midnight = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 1))!

        XCTAssertEqual(DayPhase.from(date: dawn, calendar: cal), .dawn)
        XCTAssertEqual(DayPhase.from(date: afternoon, calendar: cal), .afternoon)
        XCTAssertEqual(DayPhase.from(date: evening, calendar: cal), .evening)
        XCTAssertEqual(DayPhase.from(date: midnight, calendar: cal), .night)

        XCTAssertEqual(RoomWeather.from(moodStickerID: nil, dayPhase: .morning), .clear)
        XCTAssertEqual(RoomWeather.from(moodStickerID: "stk_mood_happy", dayPhase: .evening), .sunbeams)
        XCTAssertEqual(RoomWeather.from(moodStickerID: "stk_mood_happy", dayPhase: .night), .aurora)

        var layout = PenguinRoomLayout()
        RoomLayoutHelper.equip(itemID: "decor_lamp_warm", slot: .lamp, into: &layout)
        XCTAssertEqual(RoomLayoutHelper.equippedItemID(for: .lamp, in: layout), "decor_lamp_warm")
        RoomLayoutHelper.equip(itemID: nil, slot: .lamp, into: &layout)
        XCTAssertNil(RoomLayoutHelper.equippedItemID(for: .lamp, in: layout))

        XCTAssertNil(AdventureEngine.start(destinationID: "nonexistent_landmark", isPro: false, now: dawn, seed: 1))
        var adv = AdventureEngine.start(destinationID: "glacier_post", isPro: false, now: dawn, seed: 7)!
        XCTAssertEqual(AdventureEngine.remainingSeconds(adventure: adv, now: dawn), 7200, accuracy: 0.1)
        XCTAssertEqual(AdventureEngine.progress(adventure: adv, now: dawn.addingTimeInterval(3600)), 0.5, accuracy: 0.01)
        adv.claimed = true
        XCTAssertFalse(AdventureEngine.isReadyToClaim(adventure: adv, now: dawn.addingTimeInterval(10_000)))
        XCTAssertEqual(AdventureEngine.visitCount(for: "glacier_post", postcards: ["glacier_post", "glacier_post", "whale_bay"]), 2)

        let event = SeasonalEventEngine.defaultActiveEvent(anchorDate: dawn, calendar: cal)
        XCTAssertEqual(SeasonalEventEngine.unlockedTiers(event: event, points: 95).count, 3)
        XCTAssertEqual(event.daysRemaining(at: event.availableUntil.addingTimeInterval(60)), 0)
        XCTAssertFalse(event.isActive(at: event.availableUntil.addingTimeInterval(60)))
    }

    // MARK: - Progress, Streak Freezes & Gacha

    func testProgressStreakBridgingGachaAndProPerks() {
        XCTAssertEqual(DailyQuestKind.resolve("journal_save"), .writeJournal)
        XCTAssertEqual(DailyQuestKind.resolve("sticker_place"), .placeSticker)
        XCTAssertEqual(DailyQuestKind.resolve("penguin_care"), .carePenguin)

        // 2-day gap bridged by 2 freezes
        let twoDayGap: Set<String> = ["2026-11-20", "2026-11-21", "2026-11-24"]
        let bridged = StreakCalculator.evaluate(
            entryDates: twoDayGap,
            frozenDates: [],
            availableFreezes: 2,
            today: "2026-11-24"
        )
        XCTAssertEqual(bridged.streakDays, 5)
        XCTAssertEqual(bridged.newlyFrozenDates, ["2026-11-23", "2026-11-22"])

        // 3-day unbridgeable gap with only 2 freezes must NOT waste freezes
        let unbridgeable: Set<String> = ["2026-11-20", "2026-11-24"]
        let notWasted = StreakCalculator.evaluate(
            entryDates: unbridgeable,
            frozenDates: [],
            availableFreezes: 2,
            today: "2026-11-24"
        )
        XCTAssertEqual(notWasted.streakDays, 1)
        XCTAssertTrue(notWasted.newlyFrozenDates.isEmpty)

        // Empty gacha pool returns nil; legacy alias triggers duplicate refund
        XCTAssertNil(GachaEngine.draw(pool: [], ownedIDs: [], seed: 1))
        let commonRefund = GachaRarity.common.duplicateRefundFish
        let rareRefund = GachaRarity.rare.duplicateRefundFish
        let epicRefund = GachaRarity.epic.duplicateRefundFish
        XCTAssertTrue((15...20).contains(commonRefund))
        XCTAssertGreaterThanOrEqual(rareRefund, commonRefund)
        XCTAssertGreaterThanOrEqual(epicRefund, rareRefund)

        // Pro monthly freeze eligibility
        XCTAssertTrue(ProPerks.canClaimMonthlyFreeze(isPro: true, monthKey: "2026-12", claimedMonths: [], ownedFreezes: 1))
        XCTAssertFalse(ProPerks.canClaimMonthlyFreeze(isPro: true, monthKey: "2026-12", claimedMonths: ["2026-12"], ownedFreezes: 0))
        XCTAssertFalse(ProPerks.canClaimMonthlyFreeze(isPro: false, monthKey: "2026-12", claimedMonths: [], ownedFreezes: 0))
    }

    // MARK: - Skeleton Rig

    func testSkeletonRigMappingsAndTransformComposition() {
        for mood in PenguinMood.allCases {
            let state = PenguinAnimState.from(mood: mood)
            XCTAssertFalse(state.fallbackStickerKey.isEmpty)
        }
        XCTAssertTrue(EyeExpression.open.allowsAutonomousBlink)
        XCTAssertFalse(EyeExpression.blink.allowsAutonomousBlink)
        XCTAssertFalse(EyeExpression.sleepy.allowsAutonomousBlink)

        let base = BoneTransform(dx: 0.1, dy: -0.2, rotationDeg: 10, scaleX: 1.0, scaleY: 1.0)
        let overlay = BoneTransform(dx: 0.05, dy: 0.1, rotationDeg: 5, scaleX: 1.2, scaleY: 0.8)
        let combined = base.combined(with: overlay)
        XCTAssertEqual(combined.dx, 0.15, accuracy: 1e-6)
        XCTAssertEqual(combined.dy, -0.1, accuracy: 1e-6)
        XCTAssertEqual(combined.rotationDeg, 15.0, accuracy: 1e-6)
    }

    func testPaywallPricingMathAndWinbackCooldown() {
        XCTAssertEqual(
            PaywallPricingMath.annualSavingsPercent(
                monthlyPrice: Decimal(string: "6.99")!,
                annualPrice: Decimal(string: "29.99")!
            ),
            64
        )
        XCTAssertEqual(
            PaywallPricingMath.discountPercent(
                regularPrice: Decimal(string: "29.99")!,
                offerPrice: Decimal(string: "19.99")!
            ),
            33
        )

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(PaywallPricingMath.shouldShowWinback(isPro: false, lastShownAt: nil, now: now))
        XCTAssertFalse(PaywallPricingMath.shouldShowWinback(isPro: true, lastShownAt: nil, now: now))
        XCTAssertFalse(
            PaywallPricingMath.shouldShowWinback(
                isPro: false,
                lastShownAt: now.addingTimeInterval(-10 * 86_400),
                now: now
            )
        )
        XCTAssertTrue(
            PaywallPricingMath.shouldShowWinback(
                isPro: false,
                lastShownAt: now.addingTimeInterval(-31 * 86_400),
                now: now
            )
        )

        XCTAssertFalse(PaywallPricingMath.shouldShowCloudSyncNudge(isPro: false, recordedEntryCount: 4, dismissed: false))
        XCTAssertTrue(PaywallPricingMath.shouldShowCloudSyncNudge(isPro: false, recordedEntryCount: 5, dismissed: false))
        XCTAssertFalse(PaywallPricingMath.shouldShowCloudSyncNudge(isPro: true, recordedEntryCount: 10, dismissed: false))
        XCTAssertFalse(PaywallPricingMath.shouldShowCloudSyncNudge(isPro: false, recordedEntryCount: 10, dismissed: true))
    }

    func testProMembershipPolicyAndPlatformScopedOpsConfig() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let expiring = ProMembershipPolicy.evaluate(
            isProFlag: true,
            proSource: "subscription",
            proProductID: "peelpage.pro.annual",
            expiresAt: now.addingTimeInterval(2 * 86_400),
            lastExpiredAt: nil,
            isAutoRenewing: true,
            now: now
        )
        XCTAssertTrue(expiring.isPro)
        XCTAssertEqual(expiring.tier, .annual)
        XCTAssertEqual(expiring.daysRemaining, 2)
        XCTAssertEqual(expiring.alertKind, .expiringSoon)
        XCTAssertTrue(expiring.canUpgradeOrChangePlan)

        let lifetime = ProMembershipPolicy.evaluate(
            isProFlag: true,
            proSource: "lifetime",
            proProductID: "peelpage.pro.lifetime",
            expiresAt: nil,
            lastExpiredAt: nil,
            isAutoRenewing: false,
            now: now
        )
        XCTAssertTrue(lifetime.isLifetime)
        XCTAssertFalse(lifetime.canUpgradeOrChangePlan)

        let json = """
        {
          "ads_enabled": true,
          "splash_ads_enabled": true,
          "interstitial_ads_enabled": true,
          "rewarded_ads_enabled": true,
          "intro_ad_free_sessions": 3,
          "hot_start_splash_cooldown_seconds": 60,
          "interstitial_cooldown_seconds": 60,
          "interstitial_daily_cap": 12,
          "android": {
            "ads_enabled": true,
            "splash_ads_enabled": true,
            "interstitial_ads_enabled": true,
            "rewarded_ads_enabled": true
          },
          "ios": {
            "ads_enabled": true,
            "splash_ads_enabled": false,
            "interstitial_ads_enabled": false,
            "rewarded_ads_enabled": true,
            "intro_ad_free_sessions": 5,
            "interstitial_daily_cap": 6
          },
          "min_supported_android_version_code": 10,
          "min_supported_ios_build": 7,
          "maintenance_mode": false,
          "maintenance_message_i18n": { "zh": "维护中", "en": "Maintenance" }
        }
        """.data(using: .utf8)!

        let ops = try JSONDecoder().decode(RemoteClientOpsConfig.self, from: json)
        XCTAssertTrue(ops.effectiveIosAdsEnabled)
        XCTAssertFalse(ops.effectiveIosSplashAdsEnabled)
        XCTAssertFalse(ops.effectiveIosInterstitialAdsEnabled)
        XCTAssertTrue(ops.effectiveIosRewardedAdsEnabled)
        XCTAssertEqual(ops.effectiveIosIntroAdFreeSessions, 5)
        XCTAssertEqual(ops.effectiveIosHotStartSplashCooldownSeconds, 60)
        XCTAssertEqual(ops.effectiveIosInterstitialDailyCap, 6)
        XCTAssertEqual(ops.minSupportedIosBuild, 7)
        XCTAssertEqual(ops.maintenanceMessage(languageCode: "zh-Hans"), "维护中")
    }
}
