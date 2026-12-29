package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import android.content.pm.ApplicationInfo
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsParamKey
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.max

interface RewardedAdProvider {
    var onReadinessChanged: (() -> Unit)?
        get() = null
        set(_) {}

    fun isReady(placement: RewardedAdPlacement): Boolean
    fun preload(placement: RewardedAdPlacement) {}
    suspend fun present(placement: RewardedAdPlacement): Boolean
}

enum class RewardedAdPlacement(val rawKey: String, val dailyLimit: Int?) {
    DAILY_FREE_TREAT("daily_free_treat", 1),
    FISH_SHORTFALL_TOP_UP("fish_shortfall_topup", 1),
    LEVEL_UP_DOUBLE_GIFT("level_up_double_gift", null);

    companion object {
        const val FREE_TREAT_HUNGER_GAIN = PenguinCare.FREE_TREAT_HUNGER_GAIN
        const val FREE_TREAT_AFFECTION_GAIN = PenguinCare.FREE_TREAT_AFFECTION_GAIN
        const val PRO_FREE_TREAT_BONUS_AFFECTION_GAIN = PenguinCare.PRO_FREE_TREAT_BONUS_AFFECTION_GAIN
        const val SHORTFALL_FISH_GRANT = 15

        fun freeTreatAffectionGain(isPro: Boolean): Int =
            PenguinCare.freeTreatAffectionGain(isPro)
    }
}

sealed interface RewardedAdOutcome {
    data class Rewarded(val viaProBypass: Boolean) : RewardedAdOutcome
    data object QuotaExhausted : RewardedAdOutcome
    data object AdUnavailable : RewardedAdOutcome
    data object DismissedOrFailed : RewardedAdOutcome
}

class RewardedAdService(context: Context) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("peel.rewarded.ads", Context.MODE_PRIVATE)
    private val appPrefs = appContext.getSharedPreferences("peel.app.prefs", Context.MODE_PRIVATE)

    @Volatile
    private var provider: RewardedAdProvider? = null

    @Volatile
    var isRewardedAdsEnabledProvider: () -> Boolean = { true }

    private val _adReadinessVersion = MutableStateFlow(0)
    val adReadinessVersion: StateFlow<Int> = _adReadinessVersion.asStateFlow()

    var allowDebugPlaceholder: Boolean =
        (appContext.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    val isAdSDKIntegrated: Boolean
        get() = provider != null

    fun configure(provider: RewardedAdProvider?, preloadImmediately: Boolean = true) {
        this.provider?.onReadinessChanged = null
        this.provider = provider
        if (provider != null) {
            provider.onReadinessChanged = {
                _adReadinessVersion.value += 1
            }
            if (preloadImmediately) {
                preloadAll()
            }
        }
        _adReadinessVersion.value += 1
    }

    fun preloadAll() {
        val activeProvider = provider ?: return
        RewardedAdPlacement.entries.forEach { activeProvider.preload(it) }
    }

    fun preload(placement: RewardedAdPlacement) {
        provider?.preload(placement)
    }

    fun isPlacementReady(placement: RewardedAdPlacement, isPro: Boolean): Boolean {
        if (isPro) return true
        if (!isRewardedAdsEnabledProvider()) return false
        val activeProvider = provider
        if (activeProvider != null) return activeProvider.isReady(placement)
        return allowDebugPlaceholder
    }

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
            if (!isPlacementReady(placement, isPro = false)) {
                return RewardedAdOutcome.AdUnavailable
            }
            val completed = presentPlatformRewardedAd(placement)
            if (!completed) {
                return RewardedAdOutcome.DismissedOrFailed
            }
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

    private suspend fun presentPlatformRewardedAd(placement: RewardedAdPlacement): Boolean {
        val activeProvider = provider
        if (activeProvider != null) {
            val completed = activeProvider.present(placement)
            activeProvider.preload(placement)
            return completed
        }
        if (!allowDebugPlaceholder) return false
        delay(320L)
        return true
    }

    private fun quotaKey(userId: String, placement: RewardedAdPlacement, dayKey: String): String =
        "peel.rewardedAd.daily.${userId.ifBlank { "local" }}.${placement.rawKey}.$dayKey"
}
