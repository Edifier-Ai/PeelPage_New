package com.peelpage.penguinjournal.core.domain.economy

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@Serializable
enum class JournalEntryKind(val rawValue: String) {
    @SerialName("full_journal") FULL_JOURNAL("full_journal"),
    @SerialName("quick_checkin") QUICK_CHECK_IN("quick_checkin")
}

@Serializable
data class EconomyRules(
    @SerialName("welcome_bonus_fish") val welcomeBonusFish: Int = 50,
    @SerialName("daily_first_journal_fish") val dailyFirstJournalFish: Int = 30,
    @SerialName("extra_journal_fish") val extraJournalFish: Int = 10,
    @SerialName("daily_journal_fish_cap") val dailyJournalFishCap: Int = 60,
    @SerialName("pro_daily_journal_fish_cap") val proDailyJournalFishCap: Int = 75,
    @SerialName("quick_checkin_fish") val quickCheckInFish: Int = 10,
    @SerialName("streak_7_bonus_fish") val streak7BonusFish: Int = 100,
    @SerialName("pro_fish_multiplier") val proFishMultiplier: Double = 1.25
) {
    fun effectiveDailyCap(isPro: Boolean): Int =
        if (isPro) max(dailyJournalFishCap, proDailyJournalFishCap) else dailyJournalFishCap

    companion object {
        val p0Default = EconomyRules()
    }
}

data class JournalRewardInput(
    val dateKey: String,
    val entryID: String,
    val journalsRewardedToday: Int,
    val fishEarnedFromJournalsToday: Int,
    val alreadyClaimedForThisEntry: Boolean,
    val streakDays: Int,
    val streakBonusAlreadyGranted: Boolean,
    val isPro: Boolean,
    val entryKind: JournalEntryKind = JournalEntryKind.FULL_JOURNAL,
    val fullJournalsRewardedToday: Int? = null
)

data class FishGrant(
    val delta: Int,
    val reasonType: String,
    val idempotencyKey: String,
    val refID: String
)

data class JournalRewardDecision(
    val grants: List<FishGrant>
) {
    val totalFish: Int
        get() = grants.sumOf { it.delta }
}

object RewardCalculator {
    const val JOURNAL_REASON = "journal_reward"
    const val STREAK_REASON = "streak_bonus"
    const val WELCOME_REASON = "welcome_gift"
    const val PENGUIN_ENERGIZED_BONUS_REASON = "penguin_energized_bonus"
    const val AD_FISH_TOPUP_REASON = "ad_fish_topup"
    const val PENGUIN_LEVEL_GIFT_REASON = "penguin_level_gift"
    const val PENGUIN_LEVEL_GIFT_DOUBLE_REASON = "penguin_level_gift_double"

    fun welcomeGrant(rules: EconomyRules, userID: String): FishGrant = FishGrant(
        delta = max(0, rules.welcomeBonusFish),
        reasonType = WELCOME_REASON,
        idempotencyKey = "welcome:$userID",
        refID = "welcome"
    )

    fun decide(rules: EconomyRules, input: JournalRewardInput): JournalRewardDecision {
        val grants = mutableListOf<FishGrant>()

        if (!input.alreadyClaimedForThisEntry) {
            val fullCount = input.fullJournalsRewardedToday ?: input.journalsRewardedToday
            val base: Int
            val keyPrefix: String
            when (input.entryKind) {
                JournalEntryKind.QUICK_CHECK_IN -> {
                    base = if (input.journalsRewardedToday == 0) rules.quickCheckInFish else 0
                    keyPrefix = "checkin"
                }
                JournalEntryKind.FULL_JOURNAL -> {
                    base = when {
                        input.journalsRewardedToday == 0 -> rules.dailyFirstJournalFish
                        fullCount == 0 -> max(0, rules.dailyFirstJournalFish - rules.quickCheckInFish)
                        else -> rules.extraJournalFish
                    }
                    keyPrefix = "journal"
                }
            }
            val multiplier = if (input.isPro) rules.proFishMultiplier else 1.0
            val scaled = (max(0, base).toDouble() * multiplier).roundToInt()
            val dailyCap = rules.effectiveDailyCap(input.isPro)
            val room = max(0, dailyCap - max(0, input.fishEarnedFromJournalsToday))
            val fish = min(max(0, scaled), room)
            if (fish > 0) {
                grants += FishGrant(
                    delta = fish,
                    reasonType = JOURNAL_REASON,
                    idempotencyKey = "$keyPrefix:${input.dateKey}:${input.entryID}",
                    refID = "day:${input.dateKey}"
                )
            }
        }

        val isSevenMultiple = input.streakDays > 0 && input.streakDays % 7 == 0
        if (isSevenMultiple && !input.streakBonusAlreadyGranted) {
            val bonus = max(0, rules.streak7BonusFish)
            if (bonus > 0) {
                grants += FishGrant(
                    delta = bonus,
                    reasonType = STREAK_REASON,
                    idempotencyKey = "streak7:${input.dateKey}:${input.streakDays}",
                    refID = "streak:${input.streakDays}"
                )
            }
        }

        return JournalRewardDecision(grants)
    }
}
