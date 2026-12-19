package com.peelpage.penguinjournal.core.domain.progress

import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max

@Serializable
enum class DailyQuestKind(val rawValue: String) {
    @SerialName("write_journal") WRITE_JOURNAL("write_journal"),
    @SerialName("place_sticker") PLACE_STICKER("place_sticker"),
    @SerialName("care_penguin") CARE_PENGUIN("care_penguin"),
    @SerialName("mood_checkin") MOOD_CHECK_IN("mood_checkin"),
    @SerialName("extra_journal") EXTRA_JOURNAL("extra_journal");

    companion object {
        fun resolve(raw: String): DailyQuestKind = when (raw.trim().lowercase()) {
            "journal_save", "write_journal" -> WRITE_JOURNAL
            "sticker_place", "place_sticker" -> PLACE_STICKER
            "penguin_care", "care_penguin" -> CARE_PENGUIN
            "mood_checkin" -> MOOD_CHECK_IN
            "extra_journal" -> EXTRA_JOURNAL
            else -> WRITE_JOURNAL
        }
    }
}

@Serializable
data class DailyQuestDefinition(
    val id: String,
    val kind: DailyQuestKind,
    val rewardFish: Int,
    val targetCount: Int,
    val titleKey: String,
    val isActive: Boolean = true,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap()
) {
    fun resolveTitle(language: String, fallback: String): String =
        ShopItem.resolveLocalized(titleI18n, language) ?: fallback
}

@Serializable
enum class AchievementMetric(val rawValue: String) {
    @SerialName("total_entries") TOTAL_ENTRIES("total_entries"),
    @SerialName("unique_moods") UNIQUE_MOODS("unique_moods"),
    @SerialName("streak_days") STREAK_DAYS("streak_days"),
    @SerialName("midnight_entry") MIDNIGHT_ENTRY("midnight_entry"),
    @SerialName("owned_collection") OWNED_COLLECTION("owned_collection");

    companion object {
        fun inferred(achievementID: String): AchievementMetric {
            val lower = achievementID.lowercase()
            return when {
                lower.contains("mood") -> UNIQUE_MOODS
                lower.contains("streak") -> STREAK_DAYS
                lower.contains("night") || lower.contains("midnight") -> MIDNIGHT_ENTRY
                lower.contains("collect") -> OWNED_COLLECTION
                else -> TOTAL_ENTRIES
            }
        }
    }
}

@Serializable
data class AchievementDefinition(
    val id: String,
    val metric: AchievementMetric,
    val targetCount: Int,
    val rewardFish: Int,
    val assetKey: String,
    val titleKey: String,
    val detailKey: String,
    val isActive: Boolean = true,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap()
) {
    fun resolveTitle(language: String, fallback: String): String =
        ShopItem.resolveLocalized(titleI18n, language) ?: fallback
}

object QuestCatalog {
    val allDailyPool: List<DailyQuestDefinition> = listOf(
        DailyQuestDefinition(
            id = "write_journal",
            kind = DailyQuestKind.WRITE_JOURNAL,
            rewardFish = 15,
            targetCount = 1,
            titleKey = "progress.quest.write_journal"
        ),
        DailyQuestDefinition(
            id = "place_sticker",
            kind = DailyQuestKind.PLACE_STICKER,
            rewardFish = 10,
            targetCount = 1,
            titleKey = "progress.quest.place_sticker"
        ),
        DailyQuestDefinition(
            id = "care_penguin",
            kind = DailyQuestKind.CARE_PENGUIN,
            rewardFish = 10,
            targetCount = 1,
            titleKey = "progress.quest.care_penguin"
        ),
        DailyQuestDefinition(
            id = "mood_checkin",
            kind = DailyQuestKind.MOOD_CHECK_IN,
            rewardFish = 10,
            targetCount = 1,
            titleKey = "progress.quest.mood_checkin"
        ),
        DailyQuestDefinition(
            id = "extra_journal",
            kind = DailyQuestKind.EXTRA_JOURNAL,
            rewardFish = 10,
            targetCount = 2,
            titleKey = "progress.quest.extra_journal"
        )
    )

    val achievements: List<AchievementDefinition> = listOf(
        AchievementDefinition(
            id = "first_page",
            metric = AchievementMetric.TOTAL_ENTRIES,
            targetCount = 1,
            rewardFish = 20,
            assetKey = "stk_ach_first_page",
            titleKey = "progress.ach.first_page.title",
            detailKey = "progress.ach.first_page.detail"
        ),
        AchievementDefinition(
            id = "ten_pages",
            metric = AchievementMetric.TOTAL_ENTRIES,
            targetCount = 10,
            rewardFish = 50,
            assetKey = "stk_ach_ten_pages",
            titleKey = "progress.ach.ten_pages.title",
            detailKey = "progress.ach.ten_pages.detail"
        ),
        AchievementDefinition(
            id = "fifty_pages",
            metric = AchievementMetric.TOTAL_ENTRIES,
            targetCount = 50,
            rewardFish = 150,
            assetKey = "stk_ach_fifty_pages",
            titleKey = "progress.ach.fifty_pages.title",
            detailKey = "progress.ach.fifty_pages.detail"
        ),
        AchievementDefinition(
            id = "hundred_pages",
            metric = AchievementMetric.TOTAL_ENTRIES,
            targetCount = 100,
            rewardFish = 300,
            assetKey = "stk_ach_hundred_pages",
            titleKey = "progress.ach.hundred_pages.title",
            detailKey = "progress.ach.hundred_pages.detail"
        ),
        AchievementDefinition(
            id = "five_moods",
            metric = AchievementMetric.UNIQUE_MOODS,
            targetCount = 5,
            rewardFish = 30,
            assetKey = "stk_ach_five_moods",
            titleKey = "progress.ach.five_moods.title",
            detailKey = "progress.ach.five_moods.detail"
        ),
        AchievementDefinition(
            id = "streak_7",
            metric = AchievementMetric.STREAK_DAYS,
            targetCount = 7,
            rewardFish = 50,
            assetKey = "stk_ach_streak_7",
            titleKey = "progress.ach.streak_7.title",
            detailKey = "progress.ach.streak_7.detail"
        ),
        AchievementDefinition(
            id = "streak_30",
            metric = AchievementMetric.STREAK_DAYS,
            targetCount = 30,
            rewardFish = 150,
            assetKey = "stk_ach_streak_30",
            titleKey = "progress.ach.streak_30.title",
            detailKey = "progress.ach.streak_30.detail"
        ),
        AchievementDefinition(
            id = "night_owl",
            metric = AchievementMetric.MIDNIGHT_ENTRY,
            targetCount = 1,
            rewardFish = 25,
            assetKey = "stk_ach_night_owl",
            titleKey = "progress.ach.night_owl.title",
            detailKey = "progress.ach.night_owl.detail"
        ),
        AchievementDefinition(
            id = "collector",
            metric = AchievementMetric.OWNED_COLLECTION,
            targetCount = 5,
            rewardFish = 40,
            assetKey = "stk_ach_collector",
            titleKey = "progress.ach.collector.title",
            detailKey = "progress.ach.collector.detail"
        )
    )

    fun dailyQuests(
        dateKey: String,
        pool: List<DailyQuestDefinition> = allDailyPool
    ): List<DailyQuestDefinition> {
        val activePool = pool.filter { it.isActive }
        if (activePool.isEmpty()) return emptyList()
        if (activePool.size <= 3) return activePool

        val primary = activePool.firstOrNull { it.kind == DailyQuestKind.WRITE_JOURNAL } ?: activePool[0]
        val rotating = activePool.filter { it.id != primary.id }
        if (rotating.size <= 2) return listOf(primary) + rotating

        var dayHash = 0L
        for (codePoint in dateKey.codePoints().toArray()) {
            dayHash = dayHash * 31L + codePoint.toLong()
        }
        val idxA = (abs(dayHash) % rotating.size.toLong()).toInt()
        val idxB = (idxA + 1) % rotating.size
        return listOf(primary, rotating[idxA], rotating[idxB])
    }
}

data class StreakEvaluation(
    val streakDays: Int,
    val newlyFrozenDates: Set<String>,
    val combinedFrozenDates: Set<String>
)

object StreakCalculator {
    const val FREEZE_ITEM_ID = "item_streak_freeze"
    const val FREEZE_PRICE_FISH = 50
    const val MAX_OWNED_FREEZES = 2

    fun canBridge(
        missedDay: String,
        activeDates: Set<String>,
        freezesAvailable: Int
    ): Boolean {
        if (freezesAvailable <= 0) return false
        var check = missedDay
        repeat(freezesAvailable) {
            val prev = DateKeys.addingDays(check, -1) ?: return false
            if (activeDates.contains(prev)) return true
            check = prev
        }
        return false
    }

    fun evaluate(
        entryDates: Set<String>,
        frozenDates: Set<String>,
        availableFreezes: Int,
        today: String
    ): StreakEvaluation {
        val activeDates = entryDates + frozenDates
        if (activeDates.isEmpty()) {
            return StreakEvaluation(0, emptySet(), frozenDates)
        }
        var remainingFreezes = max(0, availableFreezes)
        val combinedFrozen = frozenDates.toMutableSet()
        val newlyFrozen = mutableSetOf<String>()

        val startCursor: String = if (activeDates.contains(today)) {
            today
        } else {
            val yesterday = DateKeys.addingDays(today, -1)
                ?: return StreakEvaluation(0, emptySet(), frozenDates)
            if (activeDates.contains(yesterday) ||
                (remainingFreezes > 0 && canBridge(yesterday, activeDates, remainingFreezes))
            ) {
                yesterday
            } else {
                return StreakEvaluation(0, emptySet(), frozenDates)
            }
        }

        var count = 0
        var cursor: String? = startCursor
        while (cursor != null) {
            val current = cursor
            val currentActive = entryDates + combinedFrozen
            if (entryDates.contains(current) || combinedFrozen.contains(current)) {
                count += 1
            } else if (remainingFreezes > 0 && canBridge(current, currentActive, remainingFreezes)) {
                remainingFreezes -= 1
                newlyFrozen += current
                combinedFrozen += current
                count += 1
            } else {
                break
            }
            cursor = DateKeys.addingDays(current, -1)
        }

        return StreakEvaluation(count, newlyFrozen, combinedFrozen)
    }
}

@Serializable
enum class GachaRarity(val rawValue: String, val duplicateRefundFish: Int) {
    @SerialName("common") COMMON("common", 15),
    @SerialName("rare") RARE("rare", 18),
    @SerialName("epic") EPIC("epic", 20);

    val titleKey: String
        get() = "progress.gacha.rarity.$rawValue"
}

@Serializable
data class GachaPoolEntry(
    val id: String,
    val rarity: GachaRarity,
    val weight: Int,
    @SerialName("asset_key") val assetKey: String,
    @SerialName("reward_shop_item_id") val rewardShopItemID: String = ""
) {
    val canonicalId: String
        get() = GachaEngine.canonicalPrizeID(id)

    val resolvedRewardShopItemID: String
        get() = rewardShopItemID.ifBlank { GachaEngine.fallbackRewardItemID(canonicalId) }
}

data class GachaDrawResult(
    val prize: GachaPoolEntry,
    val isDuplicate: Boolean,
    val refundFish: Int,
    val pityTriggered: Boolean = false
)

object GachaEngine {
    const val PULL_ITEM_ID = "gacha_antarctic_box"
    const val PULL_PRICE_FISH = 60
    const val PRO_PULL_PRICE_FISH = 45
    const val PITY_UNOWNED_THRESHOLD = 10

    fun effectivePullPrice(isPro: Boolean): Int =
        if (isPro) PRO_PULL_PRICE_FISH else PULL_PRICE_FISH

    fun canonicalPrizeID(id: String): String =
        if (id == "gacha_aurora_tea") "gacha_ice_tea" else id

    fun fallbackRewardItemID(prizeId: String): String =
        defaultPool.firstOrNull { it.id == canonicalPrizeID(prizeId) }?.rewardShopItemID ?: prizeId

    val defaultPool: List<GachaPoolEntry> = listOf(
        GachaPoolEntry("gacha_aurora_seal", GachaRarity.COMMON, 30, "stk_item_gacha_seal", "decor_shelf_jar"),
        GachaPoolEntry("gacha_ice_tea", GachaRarity.COMMON, 30, "stk_item_gacha_tea", "food_cocoa"),
        GachaPoolEntry("gacha_snow_globe", GachaRarity.COMMON, 30, "stk_item_gacha_globe", "item_aurora_snow_charm"),
        GachaPoolEntry("gacha_polaroid_aurora", GachaRarity.RARE, 15, "stk_item_gacha_frame", "decor_wallpaper_aurora"),
        GachaPoolEntry("gacha_knit_hat", GachaRarity.RARE, 15, "stk_outfit_head_knit", "outfit_head_beanie"),
        GachaPoolEntry("gacha_star_lantern", GachaRarity.RARE, 15, "stk_decor_slot_lantern", "decor_lamp_warm"),
        GachaPoolEntry("gacha_crown_penguin", GachaRarity.EPIC, 5, "stk_item_gacha_crown", "outfit_aura_star"),
        GachaPoolEntry("gacha_crystal_igloo", GachaRarity.EPIC, 5, "stk_decor_window_crystal", "decor_window_arch"),
        GachaPoolEntry("gacha_igloo_teapot", GachaRarity.COMMON, 25, "stk_item_gacha_teapot", "decor_shelf_books"),
        GachaPoolEntry("gacha_aurora_muffin", GachaRarity.COMMON, 25, "stk_item_gacha_muffin", "food_berry_tart"),
        GachaPoolEntry("gacha_wooden_sled", GachaRarity.COMMON, 25, "stk_item_gacha_sled", "decor_rug_cream"),
        GachaPoolEntry("gacha_message_bottle", GachaRarity.RARE, 14, "stk_item_gacha_bottle", "decor_keepsake_gramophone"),
        GachaPoolEntry("gacha_sailor_collar", GachaRarity.RARE, 14, "stk_outfit_neck_sailor", "outfit_neck_bowtie"),
        GachaPoolEntry("gacha_music_carousel", GachaRarity.RARE, 14, "stk_item_gacha_carousel", "decor_lamp_lantern"),
        GachaPoolEntry("gacha_celestial_orrery", GachaRarity.EPIC, 5, "stk_item_gacha_orrery", "decor_desk_walnut"),
        GachaPoolEntry("gacha_aurora_wings", GachaRarity.EPIC, 5, "stk_outfit_aura_aurora", "outfit_aura_petals")
    )

    fun draw(
        pool: List<GachaPoolEntry> = defaultPool,
        ownedIDs: Set<String>,
        consecutiveDuplicates: Int = 0,
        seed: ULong
    ): GachaDrawResult? {
        if (pool.isEmpty()) return null
        val normalizedOwned = ownedIDs.map { canonicalPrizeID(it) }.toSet()
        val unownedPool = pool.filter { !normalizedOwned.contains(it.canonicalId) }
        val pityTriggered = consecutiveDuplicates >= (PITY_UNOWNED_THRESHOLD - 1) && unownedPool.isNotEmpty()
        val activePool = if (pityTriggered) unownedPool else pool
        val totalWeight = activePool.sumOf { max(1, it.weight) }
        if (totalWeight <= 0) return null

        val z0 = seed + 0x9E3779B97F4A7C15uL
        val z1 = (z0 xor (z0 shr 30)) * 0xBF58476D1CE4E5B9uL
        val z2 = (z1 xor (z1 shr 27)) * 0x94D049BB133111EBuL
        val z3 = z2 xor (z2 shr 31)
        val roll = (z3 % totalWeight.toULong()).toInt()

        var cumulative = 0
        var chosen = activePool.last()
        for (entry in activePool) {
            cumulative += max(1, entry.weight)
            if (roll < cumulative) {
                chosen = entry
                break
            }
        }
        val isDuplicate = normalizedOwned.contains(chosen.canonicalId)
        val refund = if (isDuplicate) chosen.rarity.duplicateRefundFish else 0
        return GachaDrawResult(chosen, isDuplicate, refund, pityTriggered)
    }
}
