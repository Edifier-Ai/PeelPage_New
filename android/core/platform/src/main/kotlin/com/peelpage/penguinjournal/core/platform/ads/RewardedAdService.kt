package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsParamKey
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import kotlinx.coroutines.delay
import kotlin.math.max

enum class RewardedAdPlacement(val rawKey: String, val dailyLimit: Int?) {
    DAILY_FREE_TREAT("daily_free_treat", 2),
    FISH_SHORTFALL_TOP_UP("fish_shortfall_topup", 3),
    LEVEL_UP_DOUBLE_GIFT("level_up_double_gift", null);

    companion object {
        const val FREE_TREAT_HUNGER_GAIN = 25
        const val FREE_TREAT_AFFECTION_GAIN = 15
        const val SHORTFALL_FISH_GRANT = 20
    }
}

sealed interface RewardedAdOutcome {
    data class Rewarded(val viaProBypass: Boolean) : RewardedAdOutcome
    data object QuotaExhausted : RewardedAdOutcome
}

class RewardedAdService(context: Context) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("peel.rewarded.ads", Context.MODE_PRIVATE)
    private val appPrefs = appContext.getSharedPreferences("peel.app.prefs", Context.MODE_PRIVATE)

    fun usedCountToday(
        userId: String,
        placement: RewardedAdPlacement,
        nowMillis: Long = System.currentTimeMillis()
    ): Int {
        val dayKey = DateKeys.day(nowMillis)
        return prefs.getInt(quotaKey(userId, placement, dayKey), 0)
    }

    fun remainingToday(
        userId: String,
        placement: RewardedAdPlacement,
        nowMillis: Long = System.currentTimeMillis()
    ): Int {
        val limit = placement.dailyLimit ?: return Int.MAX_VALUE
        return max(0, limit - usedCountToday(userId, placement, nowMillis))
    }

    suspend fun presentOrBypass(
        userId: String,
        placement: RewardedAdPlacement,
        isPro: Boolean
    ): RewardedAdOutcome {
        val now = System.currentTimeMillis()
        val limit = placement.dailyLimit
        val dayKey = DateKeys.day(now)
        val key = quotaKey(userId, placement, dayKey)
        val used = prefs.getInt(key, 0)
        if (limit != null && used >= limit) {
            return RewardedAdOutcome.QuotaExhausted
        }

        if (!isPro) {
            presentPlatformRewardedAd(placement)
        }
        prefs.edit().putInt(key, used + 1).apply()
        val optedOut = appPrefs.getBoolean("peel.analytics.optOut", false)
        AnalyticsService(appContext).track(
            eventName = AnalyticsEventName.REWARDED_BENEFIT_CLAIM,
            props = mapOf(
                AnalyticsParamKey.PLACEMENT to placement.rawKey,
                AnalyticsParamKey.VIA_PRO_BYPASS to isPro.toString()
            ),
            optedOut = optedOut
        )
        return RewardedAdOutcome.Rewarded(viaProBypass = isPro)
    }

    // Hook point for AdMob / AppLovin MAX rewarded video callback
    private suspend fun presentPlatformRewardedAd(@Suppress("UNUSED_PARAMETER") placement: RewardedAdPlacement) {
        delay(320L)
    }

    private fun quotaKey(userId: String, placement: RewardedAdPlacement, dayKey: String): String =
        "peel.rewardedAd.daily.${userId.ifBlank { "local" }}.${placement.rawKey}.$dayKey"
}
