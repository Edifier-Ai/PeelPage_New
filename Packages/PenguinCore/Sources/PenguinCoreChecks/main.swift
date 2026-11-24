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
    expect(proFirst.totalFish == 45, "pro first is 45")
    let proSecond = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "b",
            journalsRewardedToday: 1, fishEarnedFromJournalsToday: 45,
            alreadyClaimedForThisEntry: false, streakDays: 2,
            streakBonusAlreadyGranted: false, isPro: true
        )
    )
    expect(proSecond.totalFish == 15, "pro second fills the cap")
    let proThird = RewardCalculator.decide(
        rules: rules,
        input: JournalRewardInput(
            dateKey: "2026-11-21", entryID: "c",
            journalsRewardedToday: 2, fishEarnedFromJournalsToday: 60,
            alreadyClaimedForThisEntry: false, streakDays: 2,
            streakBonusAlreadyGranted: false, isPro: true
        )
    )
    expect(proThird.totalFish == 0, "pro third is capped")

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
}

func checkPolicies() {
    expect(PhotoPolicy.canAddPhoto(existingPhotoCount: 2, isPro: false), "photo under cap")
    expect(!PhotoPolicy.canAddPhoto(existingPhotoCount: 3, isPro: false), "photo cap")
    expect(PhotoPolicy.canAddPhoto(existingPhotoCount: 9, isPro: true), "pro photos")
    expect(!PromptPolicy.isLocked(index: 3, isPro: false) && PromptPolicy.isLocked(index: 4, isPro: false), "prompt gate")
    expect(!PaperPolicy.isLocked(themeID: PaperPolicy.freeThemeID, isPro: false), "cream paper")
    expect(PaperPolicy.isLocked(themeID: "paper_kraft", isPro: false), "kraft locked")
    expect(!FontPolicy.isLocked(fontID: "rounded", isPro: false) && FontPolicy.isLocked(fontID: "noteworthy", isPro: false), "fonts")

    var generator = SplitMix64(seed: 7)
    let code = DisplayCode.make(random: &generator)
    expect(code.hasPrefix("PG-") && code.count == 9, "display code \(code)")
    expect(!code.contains("0") && !code.contains("O") && !code.contains("I") && !code.contains("1"), "unambiguous code \(code)")

    let json = """
    {"welcome_bonus_fish":50,"daily_first_journal_fish":30,"extra_journal_fish":10,"daily_journal_fish_cap":60,"streak_7_bonus_fish":100,"pro_fish_multiplier":1.5}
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
    expect(RoomLayoutHelper.equippedItemID(for: .wallpaper, in: layout) == "decor_wp_aurora", "equip wallpaper")
    expect(RoomLayoutHelper.equippedItemID(for: .lamp, in: layout) == "decor_lamp_warm", "equip lamp")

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

    let event = SeasonalEventEngine.defaultActiveEvent(anchorDate: morning, calendar: cal)
    expect(event.isActive(at: morning), "seasonal event active")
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
    expect(PenguinCare.decayedHunger(current: 80, lastUpdated: tenHoursAgo, now: now) == 60, "gentle hunger decay 2/hr")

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
    // B4: Daily 3 quests (10-15 fish each, <= 45/day) & achievements
    let quests = QuestCatalog.dailyQuests(for: "2026-11-24")
    expect(quests.count == 3, "daily quests count is 3")
    expect(quests.allSatisfy { (10...15).contains($0.rewardFish) }, "quest rewards 10-15")
    expect(quests.reduce(0) { $0 + $1.rewardFish } <= 45, "quest daily sum <= 45")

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

    // B6: Gacha draw + duplicate refund (15-20 fish)
    let firstDraw = GachaEngine.draw(ownedIDs: [], seed: 42)
    expect(firstDraw != nil && !firstDraw!.isDuplicate && firstDraw!.refundFish == 0, "fresh gacha draw")
    let dupDraw = GachaEngine.draw(ownedIDs: [firstDraw!.entry.id], seed: 42)
    expect(dupDraw != nil && dupDraw!.isDuplicate && (15...20).contains(dupDraw!.refundFish), "duplicate gacha refund 15-20")

    // E2 & E3: Pro perks & timed sales
    expect(ProPerks.canClaimMonthlyGift(isPro: true, monthKey: "2026-11", claimedMonths: []), "pro can claim monthly gift")
    expect(!ProPerks.canClaimMonthlyGift(isPro: false, monthKey: "2026-11", claimedMonths: []), "free cannot claim pro gift")
    expect(!ProPerks.canClaimMonthlyFreeze(isPro: true, monthKey: "2026-11", claimedMonths: [], ownedFreezes: 2), "freeze cap 2 blocks free claim")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    expect(SalePricing.isSaleActive(salePriceFish: 90, saleUntil: now.addingTimeInterval(3600), regularOrProBase: 120, now: now), "active sale")
    expect(!SalePricing.isSaleActive(salePriceFish: 90, saleUntil: now.addingTimeInterval(-10), regularOrProBase: 120, now: now), "expired sale")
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

if failures.isEmpty {
    print("PenguinCore checks passed")
} else {
    for failure in failures { print("FAIL \(failure)") }
    exit(1)
}
