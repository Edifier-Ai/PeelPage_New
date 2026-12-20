import Foundation
import PenguinCore

var failures: [String] = []

func expect(_ condition: Bool, _ message: String) {
    if !condition { failures.append(message) }
}

func checkRewards() {
    let rules = EconomyRules.p0Default
    let first = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "a",
            journalsRewardedToday: 0, fishEarnedFromJournalsToday: 0,
            alreadyClaimedForThisEntry: false, streakDays: 1,
            streakBonusAlreadyGranted: false, isPro: false
        )
    )
    expect(first.grants.map(\.delta) == [30], "first journal should pay 30, got \(first.grants.map(\.delta))")
    expect(first.grants.first?.idempotencyKey == "journal:2026-11-21:a", "journal idempotency key")

    var earned = 30
    var count = 1
    var extras: [Int] = []
    for id in ["b", "c", "d", "e"] {
        let decision = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: "2026-11-21", entryID: id,
                journalsRewardedToday: count, fishEarnedFromJournalsToday: earned,
                alreadyClaimedForThisEntry: false, streakDays: 1,
                streakBonusAlreadyGranted: false, isPro: false
            )
        )
        extras.append(decision.totalFish)
        earned += decision.totalFish
        if decision.totalFish > 0 { count += 1 }
    }
    expect(extras == [10, 10, 10, 0], "extras until cap, got \(extras)")
    expect(earned == 60, "daily cap 60, got \(earned)")

    let proFirst = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "a",
            journalsRewardedToday: 0, fishEarnedFromJournalsToday: 0,
            alreadyClaimedForThisEntry: false, streakDays: 2,
            streakBonusAlreadyGranted: false, isPro: true
        )
    )
    expect(proFirst.totalFish == 38, "pro first is 38")
    let proSecond = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "b",
            journalsRewardedToday: 1, fishEarnedFromJournalsToday: 38,
            alreadyClaimedForThisEntry: false, streakDays: 2,
            streakBonusAlreadyGranted: false, isPro: true
        )
    )
    expect(proSecond.totalFish == 13, "pro second earns 13")
    let proFourth = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "d",
            journalsRewardedToday: 3, fishEarnedFromJournalsToday: 75,
            alreadyClaimedForThisEntry: false, streakDays: 2,
            streakBonusAlreadyGranted: false, isPro: true
        )
    )
    expect(proFourth.totalFish == 0, "pro fourth reaches cap 75")
    let proFifth = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "e",
            journalsRewardedToday: 4, fishEarnedFromJournalsToday: 75,
            alreadyClaimedForThisEntry: false, streakDays: 2,
            streakBonusAlreadyGranted: false, isPro: true
        )
    )
    expect(proFifth.totalFish == 0, "pro fifth is capped at 75")

    // Quick check-in shares first-entry daily quota and full journal tops up the difference
    let checkIn = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "c1",
            journalsRewardedToday: 0, fishEarnedFromJournalsToday: 0,
            alreadyClaimedForThisEntry: false, streakDays: 1,
            streakBonusAlreadyGranted: false, isPro: false,
            entryKind: .quickCheckIn
        )
    )
    expect(checkIn.totalFish == 10, "first quick check-in pays 10, got \(checkIn.totalFish)")
    let secondCheckIn = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "c2",
            journalsRewardedToday: 1, fishEarnedFromJournalsToday: 10,
            alreadyClaimedForThisEntry: false, streakDays: 1,
            streakBonusAlreadyGranted: false, isPro: false,
            entryKind: .quickCheckIn
        )
    )
    expect(secondCheckIn.totalFish == 0, "second quick check-in pays 0")
    let topUpJournal = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "j1",
            journalsRewardedToday: 1, fishEarnedFromJournalsToday: 10,
            alreadyClaimedForThisEntry: false, streakDays: 1,
            streakBonusAlreadyGranted: false, isPro: false,
            entryKind: .fullJournal,
            fullJournalsRewardedToday: 0
        )
    )
    expect(topUpJournal.totalFish == 20, "first full journal after check-in tops up 20 to reach 30, got \(topUpJournal.totalFish)")

    let streak = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "a",
            journalsRewardedToday: 1, fishEarnedFromJournalsToday: 60,
            alreadyClaimedForThisEntry: true, streakDays: 7,
            streakBonusAlreadyGranted: false, isPro: false
        )
    )
    expect(streak.grants.map(\.reasonType) == ["streak_bonus"], "streak only")
    expect(streak.totalFish == 100, "streak bonus 100")
    expect(streak.grants.first?.idempotencyKey == "streak7:2026-11-21:7", "streak key")
}

func checkPrices() {
    let paid = PackPrice(regularPriceFish: 300, proPriceFish: 0, isProExclusive: false)
    expect(DualPrice.quote(pack: paid, isPro: false, balance: 320, alreadyOwned: false).acquiredVia == "fish_regular", "regular buy")
    expect(DualPrice.quote(pack: paid, isPro: true, balance: 0, alreadyOwned: false).acquiredVia == "pro_free", "pro free")
    expect(DualPrice.quote(pack: paid, isPro: false, balance: 10, alreadyOwned: false).block == .insufficientFish, "too few fish")

    let discount = PackPrice(regularPriceFish: 300, proPriceFish: 100, isProExclusive: false)
    let proQuote = DualPrice.quote(pack: discount, isPro: true, balance: 100, alreadyOwned: false)
    expect(proQuote.finalPrice == 100 && proQuote.acquiredVia == "fish_pro_discount", "pro discount")

    let exclusive = PackPrice(regularPriceFish: 0, proPriceFish: 0, isProExclusive: true)
    expect(DualPrice.quote(pack: exclusive, isPro: false, balance: 999, alreadyOwned: false).block == .proRequired, "pro gate")
    expect(DualPrice.quote(pack: exclusive, isPro: true, balance: 0, alreadyOwned: false).acquiredVia == "pro_free", "pro claims exclusive")

    let free = PackPrice(regularPriceFish: 0, proPriceFish: 0, isProExclusive: false)
    expect(DualPrice.quote(pack: free, isPro: false, balance: 0, alreadyOwned: false).acquiredVia == "free_claim", "free claim")
    expect(DualPrice.quote(pack: free, isPro: false, balance: 0, alreadyOwned: true).status == "already_owned", "owned")

    let hidden = PackPrice(regularPriceFish: 10, proPriceFish: 0, isProExclusive: false, isAvailable: false)
    expect(DualPrice.quote(pack: hidden, isPro: true, balance: 10, alreadyOwned: false).block == .unavailable, "hidden pack")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    expect(!DualPrice.isProActive(isPro: true, expiresAt: now, now: now), "expires now is inactive")
    expect(DualPrice.isProActive(isPro: true, expiresAt: now.addingTimeInterval(1), now: now), "future expiry")
    expect(DualPrice.isProActive(isPro: true, expiresAt: nil, now: now), "lifetime")
    expect(!DualPrice.isProActive(isPro: false, expiresAt: nil, now: now), "not pro")
}

func checkDatesAndCanvas() {
    let dates: Set<String> = ["2026-01-30", "2026-01-31", "2026-02-01", "2026-02-02"]
    expect(DateKeys.currentStreak(entryDates: dates, today: "2026-02-02") == 4, "streak today")
    expect(DateKeys.currentStreak(entryDates: dates, today: "2026-02-03") == 4, "streak yesterday still counts")
    expect(DateKeys.currentStreak(entryDates: dates, today: "2026-02-04") == 0, "gap breaks streak")
    expect(DateKeys.addingDays("2026-03-01", -1) == "2026-02-28", "non leap february")
    expect(DateKeys.month(fromDayKey: "2026-11-21") == "2026-11", "month key")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let parts = DateComponents(year: 2026, month: 11, day: 21, hour: 0, minute: 30)
    let date = calendar.date(from: parts)!
    expect(DateKeys.day(date, timeZone: TimeZone(identifier: "Asia/Tokyo")!) == "2026-11-21", "tokyo key")
    expect(DateKeys.day(date, timeZone: TimeZone(identifier: "America/Los_Angeles")!) == "2026-11-20", "la key")

    let item = CanvasItem(
        id: "item_1", type: "sticker", stickerId: "stk_penguin_scarf_01",
        x: 1.4, y: -0.2, widthRatio: 0.02, rotationDeg: -8.5, zIndex: 3, isPreviewLocked: true
    )
    let decoded = CanvasItem.decodeJSON(CanvasItem.encodeJSON(CanvasDocument(items: [item])))
    expect(decoded.version == 1, "version")
    expect(decoded.items[0].x == 1 && decoded.items[0].y == 0, "clamped origin")
    expect(decoded.items[0].widthRatio == 0.08, "min width")
    expect(decoded.lockedItemIDs == ["item_1"], "locked ids")
    expect(decoded.clearingLocks(for: ["stk_penguin_scarf_01"]).items[0].isPreviewLocked == false, "clear lock")
    expect(CanvasItem.decodeJSON("not json").items.isEmpty, "bad json")

    let textBox = CanvasItem(
        id: "txt_1", type: "text_box", frameStyleId: "paper_card", caption: "Hello scrapbook",
        x: 0.72, y: 0.35, widthRatio: 0.44, rotationDeg: -3, zIndex: 4,
        fontID: "avenir", fontSize: 64, textColorToken: "lavender", textAlignment: "center",
        isBold: true, isItalic: false
    )
    let decodedText = CanvasItem.decodeJSON(CanvasItem.encodeJSON(CanvasDocument(items: [textBox])))
    expect(decodedText.items.count == 1 && decodedText.items[0].type == "text_box", "text box round trip")
    expect(decodedText.items[0].caption == "Hello scrapbook" && decodedText.items[0].fontSize == 48, "text box caption & clamped size")
    expect(decodedText.items[0].textColorToken == "lavender" && decodedText.items[0].textAlignment == "center", "text box color & alignment")
    expect(decodedText.items[0].isBold == true && decodedText.items[0].isItalic == false, "text box traits")
    let legacyCanvasJSON = #"{"version":1,"canvasReferenceWidth":390,"items":[{"id":"s1","type":"sticky_note","caption":"old","x":0.5,"y":0.5,"widthRatio":0.35,"rotationDeg":0,"zIndex":1}]}"#
    let decodedLegacyCanvas = CanvasItem.decodeJSON(legacyCanvasJSON)
    expect(decodedLegacyCanvas.items.count == 1 && decodedLegacyCanvas.items[0].fontID == nil && decodedLegacyCanvas.items[0].fontSize == nil, "legacy canvas json decodes cleanly")
}

func checkPolicies() {
    expect(PhotoPolicy.canAddPhoto(existingPhotoCount: 2, isPro: false), "photo under cap")
    expect(!PhotoPolicy.canAddPhoto(existingPhotoCount: 3, isPro: false), "photo cap")
    expect(PhotoPolicy.canAddPhoto(existingPhotoCount: 9, isPro: true), "pro photos")
    expect(!PromptPolicy.isLocked(index: 3, isPro: false) && PromptPolicy.isLocked(index: 4, isPro: false), "prompt gate")
    expect(PaperPolicy.freeThemeIDs.count >= 3, "at least 3 free paper themes")
    expect(!PaperPolicy.isLocked(themeID: PaperPolicy.freeThemeID, isPro: false), "cream paper free")
    expect(!PaperPolicy.isLocked(themeID: "paper_oat_ruled", isPro: false), "oat ruled paper free")
    expect(!PaperPolicy.isLocked(themeID: "paper_blush_floral", isPro: false), "blush floral paper free")
    expect(!PaperPolicy.isLocked(themeID: "paper_glacier_lined", isPro: false), "glacier lined paper free")
    expect(PaperPolicy.isLocked(themeID: "paper_kraft", isPro: false), "kraft locked for free")
    expect(PaperPolicy.isLocked(themeID: "paper_botanical_herb", isPro: false), "botanical herb locked for free")
    expect(!PaperPolicy.isLocked(themeID: "paper_botanical_herb", isPro: true), "botanical herb unlocked for pro")
    expect(!FontPolicy.isLocked(fontID: "rounded", isPro: false) && FontPolicy.isLocked(fontID: "noteworthy", isPro: false), "fonts")
    expect(MoodStickerPolicy.freeMoodStickerIDs.count == 7, "7 free mood stickers")
    expect(MoodStickerPolicy.defaultOnboardingGiftStickerID == "stk_mood_happy", "onboarding gift is free mood happy")
    expect(MoodStickerPolicy.isFreeMood("stk_mood_happy") && !MoodStickerPolicy.isFreeMood("stk_mood_cozy"), "free vs paid mood gate")
    expect(!JournalContentPolicy.isFullJournalEligible(title: "", body: "hi", photoCount: 0, freeTextBoxCount: 0), "short body is quick check-in")
    expect(JournalContentPolicy.isFullJournalEligible(title: "", body: "今天和企鹅一起散步了很开心", photoCount: 0, freeTextBoxCount: 0), "10+ chars is full journal")
    expect(JournalContentPolicy.isFullJournalEligible(title: "", body: "", photoCount: 1, freeTextBoxCount: 0), "photo makes full journal")

    var generator = SplitMix64(seed: 7)
    let code = DisplayCode.make(random: &generator)
    expect(code.hasPrefix("PG-") && code.count == 9, "display code \(code)")
    expect(!code.contains("0") && !code.contains("O") && !code.contains("I") && !code.contains("1"), "unambiguous code \(code)")

    let json = """
    {"welcome_bonus_fish":50,"daily_first_journal_fish":30,"extra_journal_fish":10,"daily_journal_fish_cap":60,"streak_7_bonus_fish":100,"pro_fish_multiplier":1.25}
    """
    let rules = try! JSONDecoder().decode(EconomyRules.self, from: Data(json.utf8))
    expect(rules == .p0Default, "economy json")
}

func checkItemsAndRewardRules() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let food = ShopItem(
        id: "food_salmon",
        kind: .food,
        regularPriceFish: 40,
        proPriceFish: 30,
        salePriceFish: 20,
        saleUntil: now.addingTimeInterval(3600),
        stackable: true,
        maxOwned: 10
    )
    let saleQuote = ItemPricing.quote(item: food, quantity: 2, isPro: false, balance: 100, currentOwned: 1, now: now)
    expect(saleQuote.canPurchase && saleQuote.unitPrice == 20 && saleQuote.totalPrice == 40 && saleQuote.acquiredVia == "sale", "active sale quote")

    let expiredSaleQuote = ItemPricing.quote(item: food, quantity: 1, isPro: true, balance: 100, currentOwned: 0, now: now.addingTimeInterval(7200))
    expect(expiredSaleQuote.canPurchase && expiredSaleQuote.unitPrice == 30 && expiredSaleQuote.acquiredVia == "fish_pro_discount", "expired sale falls back to pro price")

    let capQuote = ItemPricing.quote(item: food, quantity: 3, isPro: false, balance: 1000, currentOwned: 9, now: now)
    expect(capQuote.block == .maxOwnedReached, "maxOwned cap enforced")

    let outfit = ShopItem(
        id: "outfit_crown",
        kind: .outfit,
        regularPriceFish: 200,
        proPriceFish: 0,
        isProExclusive: true,
        stackable: false
    )
    expect(ItemPricing.quote(item: outfit, isPro: false, balance: 500, currentOwned: 0, now: now).block == .proRequired, "pro exclusive item")
    expect(ItemPricing.quote(item: outfit, isPro: true, balance: 0, currentOwned: 1, now: now).status == "already_owned", "non-stackable already owned")
    expect(ItemPricing.quote(item: outfit, quantity: 2, isPro: true, balance: 0, currentOwned: 0, now: now).block == .invalidQuantity, "non-stackable quantity > 1 blocked")

    let rewardJSON = #"{"quest":{"amount":15,"daily_cap":45},"friend_greeting":{"amount":5,"daily_cap":15}}"#
    let rewardRules = try! JSONDecoder().decode(RewardRules.self, from: Data(rewardJSON.utf8))
    expect(rewardRules["quest"]?.amount == 15 && rewardRules["quest"]?.dailyCap == 45, "reward rules decode")
    expect(RewardRules.p0Default["quest"]?.dailyCap == 35, "p0Default quest daily cap is 35")
    expect(RewardRules.p0Default["penguin_energized_bonus"]?.amount == 10, "p0Default energized bonus is 10")
    expect(RewardRules.p0Default["ad_fish_topup"]?.amount == 15 && RewardRules.p0Default["ad_fish_topup"]?.dailyCap == 15, "p0Default ad topup 15/15")

    // Bundle proportional owned-item deduction
    let childA = ShopItem(id: "decor_a", kind: .decor, regularPriceFish: 100, proPriceFish: 60, stackable: false)
    let childB = ShopItem(id: "decor_b", kind: .decor, regularPriceFish: 200, proPriceFish: 120, stackable: false)
    let bundle = ShopItem(
        id: "bundle_ab",
        kind: .bundle,
        regularPriceFish: 240,
        proPriceFish: 150,
        stackable: false,
        metadataJSON: #"{"item_ids":["decor_a","decor_b"]}"#
    )
    let bqPartial = ItemPricing.quoteBundle(
        bundle: bundle,
        catalog: [childA, childB, bundle],
        ownedItemIDs: ["decor_a"],
        isPro: false,
        balance: 500,
        currentOwned: 0,
        now: now
    )
    expect(bqPartial.ownedChildCount == 1 && bqPartial.quote.totalPrice == 160, "bundle deducts owned child proportionally, got \(bqPartial.quote.totalPrice)")
    let bqAllOwned = ItemPricing.quoteBundle(
        bundle: bundle,
        catalog: [childA, childB, bundle],
        ownedItemIDs: ["decor_a", "decor_b"],
        isPro: false,
        balance: 500,
        currentOwned: 0,
        now: now
    )
    expect(bqAllOwned.quote.status == "already_owned", "bundle with all children owned is already_owned")

    let q1 = rewardRules.decide(reason: "quest", refID: "q1", earnedTodayForReason: 35, alreadyClaimed: false)
    expect(q1?.delta == 10, "reward rule clamps to daily cap, got \(String(describing: q1?.delta))")
    let q2 = rewardRules.decide(reason: "quest", refID: "q2", earnedTodayForReason: 45, alreadyClaimed: false)
    expect(q2 == nil, "reward rule returns nil when daily cap reached")
    let qReplay = rewardRules.decide(reason: "quest", refID: "q1", earnedTodayForReason: 0, alreadyClaimed: true)
    expect(qReplay == nil, "reward rule skips already claimed")
}

func checkPenguinState() {
    let raw = #"{"version":1,"name":"Mochi","hunger":150,"outfit":{"neck":"scarf_red"},"room":{"wallpaper":"wp_aurora","slots":{"desk":"decor_lamp"}}}"#
    let decoded = PenguinState.decodeJSON(raw)
    expect(decoded.name == "Mochi", "penguin name")
    expect(decoded.hunger == 100, "hunger clamped to 100")
    expect(decoded.outfit["neck"] == "scarf_red", "outfit slot")
    expect(decoded.room.wallpaper == "wp_aurora" && decoded.room.slots["desk"] == "decor_lamp", "room layout")

    let roundTrip = PenguinState.decodeJSON(decoded.encodeJSON())
    expect(roundTrip == decoded, "penguin state round trip")
    expect(PenguinState.decodeJSON("not json").version == PenguinState.currentVersion, "bad penguin json fallback")
}

func checkWorld() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let morning = Date(timeIntervalSince1970: 1_700_042_400) // 10:00 UTC
    let night = Date(timeIntervalSince1970: 1_700_082_000)   // 21:00 UTC
    expect(DayPhase.from(date: morning, calendar: cal) == .morning, "morning phase")
    expect(DayPhase.from(date: night, calendar: cal) == .night, "night phase")
    expect(RoomWeather.from(moodStickerID: "stk_mood_rainy", dayPhase: .morning) == .snow, "rainy mood -> snow")
    expect(RoomWeather.from(moodStickerID: "stk_mood_happy", dayPhase: .night) == .aurora, "night happy -> aurora")

    var layout = PenguinRoomLayout()
    RoomLayoutHelper.equip(itemID: "decor_wp_aurora", slot: .wallpaper, into: &layout)
    RoomLayoutHelper.equip(itemID: "decor_lamp_warm", slot: .lamp, into: &layout)
    RoomLayoutHelper.equip(itemID: "gacha_aurora_seal", slot: RoomDecorSlot.keepsake, into: &layout)
    expect(RoomLayoutHelper.equippedItemID(for: .wallpaper, in: layout) == "decor_wp_aurora", "equip wallpaper")
    expect(RoomLayoutHelper.equippedItemID(for: .lamp, in: layout) == "decor_lamp_warm", "equip lamp")
    expect(RoomLayoutHelper.equippedItemID(for: .keepsake, in: layout) == "gacha_aurora_seal", "equip keepsake")
    let keepsakeDecor = ShopItem(id: "gacha_aurora_seal", kind: .decor, regularPriceFish: 0, proPriceFish: 0, isAvailable: false, metadataJSON: #"{"slot":"keepsake"}"#)
    expect(RoomLayoutHelper.slot(for: keepsakeDecor) == .keepsake, "keepsake slot decode")

    let decorItem = ShopItem(id: "decor_floor_oak", kind: .decor, regularPriceFish: 120, proPriceFish: 80, metadataJSON: #"{"slot":"floor"}"#)
    let bundleItem = ShopItem(id: "bundle_cozy_cottage", kind: .bundle, regularPriceFish: 900, proPriceFish: 600, metadataJSON: #"{"item_ids":["decor_floor_oak"]}"#)
    let applied = RoomLayoutHelper.applyThemeSet(bundle: bundleItem, catalog: [decorItem], into: &layout)
    expect(applied == 1 && layout.floor == "decor_floor_oak", "apply room theme bundle")

    expect(AdventureCatalog.landmarks.count == 8, "8 antarctica landmarks")
    let advFree = AdventureEngine.start(destinationID: "glacier_post", isPro: false, now: morning, seed: 42)!
    let advPro = AdventureEngine.start(destinationID: "glacier_post", isPro: true, now: morning, seed: 42)!
    expect(advPro.returnsAt.timeIntervalSince(morning) == 3600, "pro half duration")
    expect(advFree.returnsAt.timeIntervalSince(morning) == 7200, "free full duration")
    expect(!AdventureEngine.isReadyToClaim(adventure: advPro, now: morning.addingTimeInterval(1800)), "not ready before return")
    expect(AdventureEngine.isReadyToClaim(adventure: advPro, now: morning.addingTimeInterval(3600)), "ready at return")
    expect(AdventureEngine.collectedLandmarkCount(postcards: ["glacier_post", "glacier_post:2", "whale_bay"]) == 2, "landmark count")
    expect(AdventureEngine.postcardsCount(isPro: false) == 1 && AdventureEngine.postcardsCount(isPro: true) == 2, "pro double postcards")

    let event = SeasonalEventEngine.defaultActiveEvent(anchorDate: morning, calendar: cal)
    expect(event.isActive(at: morning), "seasonal event active")
    let fiveDaysLater = morning.addingTimeInterval(5 * 86_400)
    let eventLater = SeasonalEventEngine.defaultActiveEvent(anchorDate: fiveDaysLater, calendar: cal)
    expect(event.availableFrom == eventLater.availableFrom && event.availableUntil == eventLater.availableUntil,
           "seasonal event window is calendar-anchored within month")
    expect(event.daysRemaining(at: morning) - eventLater.daysRemaining(at: fiveDaysLater) == 5,
           "seasonal event daysRemaining counts down deterministically")
    let decEnd = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 18, minute: 0))!
    let decEvent = SeasonalEventEngine.defaultActiveEvent(anchorDate: decEnd, calendar: cal)
    expect(decEvent.isActive(at: decEnd) && decEvent.daysRemaining(at: decEnd) == 1,
           "seasonal event active on last day of month with 1 day remaining")
    let progress = SeasonalEventProgress(eventID: event.id, points: 55, claimedFreeTiers: [1], claimedProTiers: [])
    expect(!SeasonalEventEngine.canClaimFree(tier: event.tiers[0], progress: progress), "tier 1 already claimed")
    expect(SeasonalEventEngine.canClaimFree(tier: event.tiers[1], progress: progress), "tier 2 free claimable")
    expect(!SeasonalEventEngine.canClaimPro(tier: event.tiers[0], progress: progress, isPro: false), "pro track gated")
    expect(SeasonalEventEngine.canClaimPro(tier: event.tiers[0], progress: progress, isPro: true), "pro track claimable")
}

func checkPenguinCareAndLeveling() {
    let lv1 = PenguinLeveling.progress(forXP: 0)
    expect(lv1.level == 1 && lv1.stage == .chick && lv1.neededForNext == 25, "level 1 chick")

    let lv2 = PenguinLeveling.progress(forXP: 25)
    expect(lv2.level == 2 && lv2.stage == .chick && lv2.currentInLevel == 0, "level 2 threshold")

    let lv6 = PenguinLeveling.progress(forXP: 25 + 40 + 55 + 70 + 85)
    expect(lv6.level == 6 && lv6.stage == .junior, "level 6 junior")

    let lvMax = PenguinLeveling.progress(forXP: 100_000)
    expect(lvMax.level == 20 && lvMax.stage == .explorer && lvMax.fraction == 1.0, "level 20 cap")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let tenHoursAgo = now.addingTimeInterval(-10 * 3600)
    expect(PenguinCare.decayedHunger(current: 80, lastUpdated: tenHoursAgo, now: now) == 70, "gentle hunger decay 1/hr")
    expect(PenguinCare.energizedJournalBonusFish == 10, "energized journal bonus is 10")
    expect(PenguinCare.hungryThreshold == 30, "hungry threshold is 30")

    let weekAgo = now.addingTimeInterval(-168 * 3600)
    expect(PenguinCare.decayedHunger(current: 80, lastUpdated: weekAgo, now: now) == PenguinCare.minimumGentleHunger, "never starves below floor")

    var state = PenguinState(hunger: 80, hungerUpdatedAt: weekAgo, mood: "happy")
    expect(PenguinCare.effectiveMood(state: state, now: now) == .hungry, "hungry when decayed below 35")
    state.hunger = 90
    state.hungerUpdatedAt = now
    expect(PenguinCare.effectiveMood(state: state, now: now) == .happy, "retains mood when fed")

    expect(!PenguinCare.shouldOfferReturnGift(lastOpenedAt: now.addingTimeInterval(-2 * 86_400), now: now), "2 days no return gift")
    expect(PenguinCare.shouldOfferReturnGift(lastOpenedAt: now.addingTimeInterval(-3 * 86_400), now: now), "3 days triggers return gift")

    let food = PenguinFoodMetadata.parse(from: "{\"hunger_gain\":35,\"affection_gain\":20,\"pose\":\"cheer\",\"line_key\":\"penguin.feed.line.salmon\"}")
    expect(food.hungerGain == 35 && food.affectionGain == 20 && food.pose == "cheer", "food metadata parse")
    let outfit = PenguinOutfitMetadata.parse(from: "{\"slot\":\"head\",\"unlock_level\":3}")
    expect(outfit?.slot == .head && outfit?.unlockLevel == 3, "outfit metadata parse")

    expect(PenguinCare.fullnessTier(for: 20) == .hungry, "tier hungry")
    expect(PenguinCare.fullnessTier(for: 45) == .peckish, "tier peckish")
    expect(PenguinCare.fullnessTier(for: 72) == .cozy, "tier cozy")
    expect(PenguinCare.fullnessTier(for: 90) == .energized, "tier energized")
    expect(PenguinCare.petAffectionGain(for: 70) == 5 && PenguinCare.petAffectionGain(for: 88) == 8, "energized pet bonus")

    let nearLv2 = PenguinLeveling.progress(forXP: 18)
    expect(nearLv2.remainingXP == 7 && nearLv2.isCloseToLevelUp && nearLv2.willLevelUp(addingXP: 10), "near level up helpers")
}

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z &>> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z &>> 27)) &* 0x94D049BB133111EB
        return z ^ (z &>> 31)
    }
}

func checkProgress() {
    // B4: Daily 3 quests (10-15 fish each, == 35/day) & achievements
    let quests = QuestCatalog.dailyQuests(for: "2026-11-24")
    expect(quests.count == 3, "daily quests count is 3")
    expect(quests.allSatisfy { (10...15).contains($0.rewardFish) }, "quest rewards 10-15")
    expect(quests.reduce(0) { $0 + $1.rewardFish } == 35, "quest daily sum == 35")
    expect(QuestCatalog.allDailyPool.map(\.id) == ["write_journal", "place_sticker", "care_penguin", "mood_checkin", "extra_journal"], "5 canonical daily quest IDs")
    expect(QuestCatalog.achievements.map(\.id) == ["first_page", "ten_pages", "fifty_pages", "hundred_pages", "five_moods", "streak_7", "streak_30", "night_owl", "collector"], "9 canonical achievement IDs")
    expect(GachaEngine.canonicalPrizeID("gacha_aurora_tea") == "gacha_ice_tea", "canonical gacha_ice_tea ID")

    let achInput = AchievementProgressInput(
        totalEntries: 12, uniqueMoodCount: 5, currentStreak: 7, hasMidnightEntry: true, ownedCollectionCount: 5
    )
    let firstAch = QuestCatalog.achievements.first { $0.id == "ten_pages" }!
    expect(QuestCatalog.progressValue(for: firstAch, input: achInput) == 12, "ten_pages progress")
    let owlAch = QuestCatalog.achievements.first { $0.id == "night_owl" }!
    expect(QuestCatalog.progressValue(for: owlAch, input: achInput) == 1, "night_owl progress")

    // B5: Streak freeze auto-apply + yesterday backfill
    let entriesWithGap: Set<String> = ["2026-11-20", "2026-11-21", "2026-11-22", "2026-11-24"]
    let evalNoFreeze = StreakCalculator.evaluate(
        entryDates: entriesWithGap, frozenDates: [], availableFreezes: 0, today: "2026-11-24"
    )
    expect(evalNoFreeze.streakDays == 1 && evalNoFreeze.newlyFrozenDates.isEmpty, "gap without freeze breaks")

    let evalWithFreeze = StreakCalculator.evaluate(
        entryDates: entriesWithGap, frozenDates: [], availableFreezes: 1, today: "2026-11-24"
    )
    expect(evalWithFreeze.streakDays == 5, "freeze bridges 2026-11-23 -> streak 5, got \(evalWithFreeze.streakDays)")
    expect(evalWithFreeze.newlyFrozenDates == ["2026-11-23"], "newly frozen 2026-11-23")

    // Missed yesterday, has freeze, bridges to 2026-11-22
    let missedYesterday: Set<String> = ["2026-11-21", "2026-11-22"]
    let evalMissedYesterday = StreakCalculator.evaluate(
        entryDates: missedYesterday, frozenDates: [], availableFreezes: 1, today: "2026-11-24"
    )
    expect(evalMissedYesterday.streakDays == 3 && evalMissedYesterday.newlyFrozenDates == ["2026-11-23"], "freeze bridges yesterday")

    // Do not waste freeze if no earlier entries exist
    let evalIsolated = StreakCalculator.evaluate(
        entryDates: ["2026-11-24"], frozenDates: [], availableFreezes: 2, today: "2026-11-24"
    )
    expect(evalIsolated.streakDays == 1 && evalIsolated.newlyFrozenDates.isEmpty, "no wasted freeze on isolated day")

    // Yesterday backfill counts naturally
    let backfilled = StreakCalculator.evaluate(
        entryDates: ["2026-11-21", "2026-11-22", "2026-11-23"], frozenDates: [], availableFreezes: 0, today: "2026-11-24"
    )
    expect(backfilled.streakDays == 3, "yesterday backfill counts")

    // B6: Gacha draw + duplicate refund (15-20 fish) + Pro 45 price + 10-pull pity
    expect(GachaEngine.effectivePullPrice(isPro: false) == 60 && GachaEngine.effectivePullPrice(isPro: true) == 45, "gacha Pro 45 / Free 60")
    let firstDraw = GachaEngine.draw(ownedIDs: [], seed: 42)
    expect(firstDraw != nil && !firstDraw!.isDuplicate && firstDraw!.refundFish == 0 && !firstDraw!.pityTriggered, "fresh gacha draw")
    let dupDraw = GachaEngine.draw(ownedIDs: [firstDraw!.entry.id], seed: 42)
    expect(dupDraw != nil && dupDraw!.isDuplicate && (15...20).contains(dupDraw!.refundFish), "duplicate gacha refund 15-20")
    let allExceptOne = Set(GachaEngine.defaultPool.dropLast().map(\.id))
    let pityDraw = GachaEngine.draw(ownedIDs: allExceptOne, consecutiveDuplicates: GachaEngine.pityUnownedThreshold - 1, seed: 42)
    expect(pityDraw != nil && !pityDraw!.isDuplicate && pityDraw!.pityTriggered && pityDraw!.entry.id == GachaEngine.defaultPool.last!.id, "10-pull pity forces unowned prize")

    let legacyEntry = GachaPoolEntry(id: "gacha_legacy", assetKey: "stk_test", titleKey: "test", rarity: .common, weight: 10)
    expect(legacyEntry.rewardShopItemID == nil, "backward-compatible GachaPoolEntry init defaults rewardShopItemID to nil")
    expect(GachaEngine.defaultPool.count == 16, "16 gacha pool collectibles")
    expect(GachaEngine.defaultPool.allSatisfy { ($0.rewardShopItemID ?? "").isEmpty == false }, "all default gacha pool items map to a real shop item ID")
    expect(GachaEngine.rewardShopItemID(for: "gacha_knit_hat") == "outfit_head_beanie", "gacha_knit_hat -> outfit_head_beanie")
    expect(GachaEngine.rewardShopItemID(for: "gacha_star_lantern") == "decor_lamp_warm", "gacha_star_lantern -> decor_lamp_warm")
    expect(GachaEngine.rewardShopItemID(for: "gacha_crystal_igloo") == "decor_window_arch", "gacha_crystal_igloo -> decor_window_arch")
    expect(GachaEngine.rewardShopItemID(for: "gacha_ice_tea") == "food_cocoa", "gacha_ice_tea -> food_cocoa")
    expect(GachaEngine.rewardShopItemID(for: "gacha_aurora_tea") == "food_cocoa", "gacha_aurora_tea alias -> food_cocoa")
    let legacyJSON = #"{"id":"gacha_old","assetKey":"stk_old","titleKey":"k","rarity":"rare","weight":10}"#
    let decodedLegacy = try? JSONDecoder().decode(GachaPoolEntry.self, from: Data(legacyJSON.utf8))
    expect(decodedLegacy?.id == "gacha_old" && decodedLegacy?.rewardShopItemID == nil, "legacy GachaPoolEntry JSON decodes cleanly")

    // E2 & E3: Pro perks & timed sales
    expect(ProPerks.canClaimMonthlyGift(isPro: true, monthKey: "2026-11", claimedMonths: []), "pro can claim monthly gift")
    expect(!ProPerks.canClaimMonthlyGift(isPro: false, monthKey: "2026-11", claimedMonths: []), "free cannot claim pro gift")
    expect(!ProPerks.canClaimMonthlyFreeze(isPro: true, monthKey: "2026-11", claimedMonths: [], ownedFreezes: 2), "freeze cap 2 blocks free claim")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    expect(SalePricing.isSaleActive(salePriceFish: 90, saleUntil: now.addingTimeInterval(3600), regularOrProBase: 120, now: now), "active sale")
    expect(!SalePricing.isSaleActive(salePriceFish: 90, saleUntil: now.addingTimeInterval(-10), regularOrProBase: 120, now: now), "expired sale")
}

func checkSkeletonRig() {
    // 1. Bone tree topological order & hierarchy integrity
    let order = PenguinBoneID.topologicalOrder
    expect(order.count == PenguinBoneID.allCases.count, "topologicalOrder has all \(PenguinBoneID.allCases.count) bones, got \(order.count)")
    expect(Set(order).count == PenguinBoneID.allCases.count, "topologicalOrder has no duplicates")
    var seen = Set<PenguinBoneID>()
    for bone in order {
        if let parent = bone.parent {
            expect(seen.contains(parent), "parent \(parent.rawValue) must precede child \(bone.rawValue)")
        } else {
            expect(bone == .root, "only root has nil parent")
        }
        seen.insert(bone)
    }

    // 2. FK rest pose & rotation propagation
    let restWorld = SkeletonFK.evaluateWorldTransforms(for: .rest)
    expect(restWorld.count == PenguinBoneID.allCases.count, "FK evaluates every bone")
    let rootW = restWorld[.root]!
    let torsoW = restWorld[.torso]!
    let headSocketW = restWorld[.headSocket]!
    expect(abs(rootW.x - 0.0) < 1e-6 && abs(rootW.y - 0.40) < 1e-6, "root anchored at (0, 0.40)")
    expect(abs(torsoW.y - 0.04) < 1e-6, "torso rest y == 0.04, got \(torsoW.y)")
    expect(headSocketW.y < torsoW.y, "headSocket sits above torso")

    var rotatedPose = RigPose.rest
    rotatedPose.set(.torso, BoneTransform(rotationDeg: 90))
    let rotWorld = SkeletonFK.evaluateWorldTransforms(for: rotatedPose)
    let rotHead = rotWorld[.head]!
    // Head rest offset from torso is (0, -0.18); rotating +90° clockwise maps (0, -0.18) -> (+0.18, 0)
    expect(abs(rotHead.x - (torsoW.x + 0.18)) < 1e-5 && abs(rotHead.y - torsoW.y) < 1e-5,
           "90deg torso rotation moves head to (0.18, 0.04), got (\(rotHead.x), \(rotHead.y))")
    expect(abs(rotWorld[.headSocket]!.rotationDeg - 90.0) < 1e-5, "headSocket inherits torso 90deg rotation")

    var squashedPose = RigPose.rest
    squashedPose.set(.root, BoneTransform(scaleX: 1.15, scaleY: 0.85))
    let squashWorld = SkeletonFK.evaluateWorldTransforms(for: squashedPose)
    expect(abs(squashWorld[.root]!.y - 0.40) < 1e-6, "squash keeps root pinned at rug y=0.40")
    expect(squashWorld[.head]!.y > restWorld[.head]!.y, "squash brings head closer to rug")

    // 3. Crossfade blending bounds & interpolation
    let poseA = SkeletonClipEvaluator.evaluate(state: .idle, time: 0.5, enableBlink: false)
    let poseB = SkeletonClipEvaluator.evaluate(state: .waving, time: 0.5, enableBlink: false)
    let blend0 = SkeletonClipEvaluator.blend(from: poseA, to: poseB, progress: -0.5)
    let blend1 = SkeletonClipEvaluator.blend(from: poseA, to: poseB, progress: 1.5)
    let blendMid = SkeletonClipEvaluator.blend(from: poseA, to: poseB, progress: 0.5, eased: false)
    expect(blend0.eyes == poseA.eyes && abs(blend0.transform(for: .rightFlipper).rotationDeg - poseA.transform(for: .rightFlipper).rotationDeg) < 1e-6, "blend clamps progress <= 0")
    expect(blend1.eyes == poseB.eyes && abs(blend1.transform(for: .rightFlipper).rotationDeg - poseB.transform(for: .rightFlipper).rotationDeg) < 1e-6, "blend clamps progress >= 1")
    let expectedMidFlipper = (poseA.transform(for: .rightFlipper).rotationDeg + poseB.transform(for: .rightFlipper).rotationDeg) * 0.5
    expect(abs(blendMid.transform(for: .rightFlipper).rotationDeg - expectedMidFlipper) < 1e-6, "blend midpoint interpolates bones accurately")

    // 4. Autonomous blink determinism & interval/duration bounds (2.8..5.5s, 0.14s duration)
    let b1 = SkeletonClipEvaluator.blinkFactor(at: 4.15, seed: 12345)
    let b2 = SkeletonClipEvaluator.blinkFactor(at: 4.15, seed: 12345)
    expect(b1 == b2, "blinkFactor is deterministic")

    var blinkStarts: [Double] = []
    var blinkDurations: [Double] = []
    var inBlink = false
    var currentStart = 0.0
    let dtSample = 0.01
    for i in 0..<12_000 {
        let t = Double(i) * dtSample
        let v = SkeletonClipEvaluator.blinkFactor(at: t, seed: 0x5049_5032)
        expect(v >= 0.0 && v <= 1.0, "blink factor in [0,1]")
        if v > 0.01 && !inBlink {
            inBlink = true
            currentStart = t
            blinkStarts.append(t)
        } else if v <= 0.01 && inBlink {
            inBlink = false
            blinkDurations.append(t - currentStart)
        }
    }
    expect(blinkStarts.count >= 20, "found at least 20 blinks in 120s, got \(blinkStarts.count)")
    for i in 1..<blinkStarts.count {
        let gap = blinkStarts[i] - blinkStarts[i - 1]
        expect(gap >= 2.78 && gap <= 5.52, "blink interval \(gap) within [2.8, 5.5]s")
    }
    for dur in blinkDurations {
        expect(dur >= 0.12 && dur <= 0.16, "blink duration \(dur) approx 0.14s")
    }
    // Large timestamp safety
    let epochBlink = SkeletonClipEvaluator.blinkFactor(at: 1_700_000_000.5, seed: 99)
    expect(epochBlink >= 0.0 && epochBlink <= 1.0 && !epochBlink.isNaN, "epoch timestamp blink safe")

    // 5. 2-bone damped spring physics convergence & stability
    var spring = SpringBoneState()
    spring.triggerScarfImpulse(180.0)
    spring.triggerSquashImpulse(-2.2)
    spring.step(dt: 0.05, horizontalAccel: 1.5, verticalAccel: 0.5, windDeg: 6.0, targetGaze: RigPoint(x: 0.8, y: -0.4))
    expect(abs(spring.angle1Deg) > 1.0 && abs(spring.squashOffset) > 0.01, "spring reacts to impulse")
    expect(spring.gazeX > 0.1 && spring.gazeY < -0.05, "gaze smoothly tracks target")

    // Let spring settle with zero external forcing over 3.5s
    for _ in 0..<210 {
        spring.step(dt: 1.0 / 60.0, horizontalAccel: 0, verticalAccel: 0, windDeg: 0, targetGaze: .zero)
    }
    expect(abs(spring.angle1Deg) < 0.05 && abs(spring.angle2Deg) < 0.05, "2-bone scarf spring converges: \(spring.angle1Deg), \(spring.angle2Deg)")
    expect(abs(spring.squashOffset) < 0.005 && abs(spring.squashVelocity) < 0.05, "squash spring converges: \(spring.squashOffset)")
    expect(abs(spring.gazeX) < 0.01 && abs(spring.gazeY) < 0.01, "gaze returns to center")

    // Large dt stability guard
    var spikeSpring = SpringBoneState()
    spikeSpring.triggerScarfImpulse(120)
    spikeSpring.step(dt: 5.0)
    expect(!spikeSpring.angle1Deg.isNaN && !spikeSpring.angle2Deg.isNaN && !spikeSpring.squashOffset.isNaN, "large dt never produces NaN")

    // Apply preserves approximate root area
    var appliedPose = RigPose.rest
    var squashOnly = SpringBoneState(squashOffset: -0.15)
    squashOnly.apply(to: &appliedPose)
    let rootT = appliedPose.transform(for: .root)
    expect(abs(rootT.scaleX * rootT.scaleX * rootT.scaleY - 1.0) < 1e-5, "squash-and-stretch preserves volume")
    squashOnly.step(dt: 0.016)

    // 6. All 12 PenguinAnimState clips evaluate cleanly
    expect(PenguinAnimState.allCases.count == 12, "exactly 12 animation states")
    for animState in PenguinAnimState.allCases {
        for sampleT in [0.0, 0.25, 0.68, 2.35, 11.4] {
            let p = SkeletonClipEvaluator.evaluate(state: animState, time: sampleT)
            let w = SkeletonFK.evaluateWorldTransforms(for: p)
            expect(w.count == PenguinBoneID.allCases.count, "\(animState.rawValue) evaluates all bones")
            for (_, wt) in w {
                expect(!wt.x.isNaN && !wt.y.isNaN && !wt.rotationDeg.isNaN && !wt.scaleX.isNaN && !wt.scaleY.isNaN,
                       "\(animState.rawValue) finite FK at t=\(sampleT)")
            }
        }
    }

    // Specific clip motion signatures
    let walkA = SkeletonClipEvaluator.evaluate(state: .walking, time: 0.17, enableBlink: false)
    let walkB = SkeletonClipEvaluator.evaluate(state: .walking, time: 0.51, enableBlink: false)
    expect(walkA.transform(for: .leftFoot).dy < -0.01 && walkB.transform(for: .rightFoot).dy < -0.01, "walking alternates feet")
    expect(walkA.transform(for: .leftFoot).dy >= -0.020 && walkB.transform(for: .rightFoot).dy >= -0.020, "walking foot lift stays visible below belly")

    let wavePose = SkeletonClipEvaluator.evaluate(state: .waving, time: 0.2, enableBlink: false)
    expect(wavePose.transform(for: .rightFlipper).rotationDeg < -70.0 && wavePose.eyes == .happy, "waving raises right flipper")

    let eatOpen = SkeletonClipEvaluator.evaluate(state: .eating, time: 0.105, enableBlink: false)
    let eatClose = SkeletonClipEvaluator.evaluate(state: .eating, time: 0.315, enableBlink: false)
    expect(eatOpen.beak == .chomp && eatClose.beak == .closed, "eating alternates chomp/closed")

    let danglePose = SkeletonClipEvaluator.evaluate(state: .draggedDangle, time: 0.06, enableBlink: false)
    expect(danglePose.beak == .oMouth && abs(danglePose.transform(for: .leftFoot).rotationDeg) > 15.0, "draggedDangle kicks feet")
}

func checkCrossPlatformParityFixes() {
    // 1. Fractional-second ISO-8601 emitted by older Android builds must decode cleanly instead of resetting PenguinState
    let androidJson = #"{"version":1,"name":"Pip","adoptedAt":"2026-12-12T20:30:45.123Z","hunger":88,"hungerUpdatedAt":"2026-12-12T20:30:45.999Z","affectionXP":120,"mood":"happy","lastOpenedAt":"2026-12-12T20:30:45.001Z"}"#
    let decodedState = PenguinState.decodeJSON(androidJson)
    expect(decodedState.name == "Pip", "fractional ISO-8601 PenguinState preserves name")
    expect(decodedState.affectionXP == 120 && decodedState.hunger == 88, "fractional ISO-8601 PenguinState preserves XP and hunger")
    expect(decodedState.adoptedAt != nil && decodedState.lastOpenedAt != nil, "fractional ISO-8601 PenguinState parses dates")

    // 2. Legacy alias gacha_aurora_tea ownedID triggers duplicate refund when drawing gacha_ice_tea
    let iceTeaOnlyPool = [
        GachaPoolEntry(
            id: "gacha_ice_tea",
            assetKey: "stk_item_gacha_tea",
            titleKey: "progress.gacha.item.ice_tea",
            rarity: .common,
            weight: 30,
            rewardShopItemID: "food_cocoa"
        )
    ]
    let aliasDraw = GachaEngine.draw(pool: iceTeaOnlyPool, ownedIDs: ["gacha_aurora_tea"], seed: 1)
    expect(aliasDraw?.isDuplicate == true && aliasDraw?.refundFish == 15, "gacha_aurora_tea alias recognized as duplicate in Swift GachaEngine.draw")

    // 3. Invalid Gregorian dates return nil matching Kotlin LocalDate.of
    expect(DateKeys.parse("2026-02-31") == nil, "DateKeys.parse rejects Feb 31")
    expect(DateKeys.parse("2025-02-29") == nil, "DateKeys.parse rejects non-leap Feb 29")
    expect(DateKeys.parse("2024-02-29") != nil, "DateKeys.parse accepts leap Feb 29")

    // 4. Long-strip CanvasDocument preserves y > 1.0 up to 40.0
    let longStripJson = #"{"version":1,"canvasReferenceWidth":390,"items":[{"id":"ls1","type":"sticker","x":0.5,"y":2.5,"widthRatio":0.25,"rotationDeg":0,"zIndex":0},{"id":"ls2","type":"sticker","x":0.5,"y":55.0,"widthRatio":0.25,"rotationDeg":0,"zIndex":1}]}"#
    let longDoc = CanvasDocument.decodeLongStrip(longStripJson)
    expect(longDoc.items.count == 2 && longDoc.items[0].y == 2.5 && longDoc.items[1].y == 40.0, "CanvasDocument.decodeLongStrip clamps y to 40.0")
}

checkRewards()
checkPrices()
checkDatesAndCanvas()
checkPolicies()
checkItemsAndRewardRules()
checkPenguinState()
checkWorld()
checkProgress()
checkPenguinCareAndLeveling()
checkSkeletonRig()
checkCrossPlatformParityFixes()

if failures.isEmpty {
    print("PenguinCore checks passed")
} else {
    for failure in failures { print("FAIL \(failure)") }
    exit(1)
}
