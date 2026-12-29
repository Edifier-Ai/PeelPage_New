package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.secmtp.sdk.core.api.ATAdInfo
import com.secmtp.sdk.core.api.ATAdRevenueListener
import com.secmtp.sdk.core.api.ATShowConfig
import com.secmtp.sdk.core.api.AdError
import com.secmtp.sdk.interstitial.api.ATInterstitial
import com.secmtp.sdk.interstitial.api.ATInterstitialListener
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.TimeUnit
import kotlin.math.min
import kotlin.math.pow

class TopOnInterstitialAdManager(
    context: Context,
    private val adManager: TopOnAdManager,
    private val onAdRevenuePaid: (AdRevenueEvent) -> Unit = {}
) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val mainHandler = Handler(Looper.getMainLooper())

    private val _isReady = MutableStateFlow(false)
    val isReady: StateFlow<Boolean> = _isReady.asStateFlow()

    private var interstitialAd: ATInterstitial? = null
    private var isLoading: Boolean = false
    private var retryAttempt: Int = 0
    private var lastShownAtMillis: Long = 0L
    private var activeScenario: String = ""

    private val retryRunnable = Runnable {
        loadInternal()
    }

    fun preload() {
        if (!adManager.isInitialized || !adManager.config.isInterstitialConfigured || !adManager.isInterstitialAdsEnabled) return
        if (adManager.isCachedProUser()) return
        mainHandler.post {
            val ad = ensureInterstitialAd() ?: return@post
            if (ad.isAdReady) {
                _isReady.value = true
                return@post
            }
            if (isLoading) return@post
            mainHandler.removeCallbacks(retryRunnable)
            retryAttempt = 0
            loadInternal()
        }
    }

    fun isInterstitialReady(): Boolean {
        if (!adManager.isInitialized || !adManager.config.isInterstitialConfigured || !adManager.isInterstitialAdsEnabled) return false
        return runCatching { interstitialAd?.isAdReady == true }.getOrDefault(false)
    }

    fun showIfReady(
        scenario: String,
        isPro: Boolean,
        bypassCooldown: Boolean = false,
        nowMillis: Long = System.currentTimeMillis()
    ): Boolean {
        if (isPro || adManager.isFullscreenAdsSuppressedForCurrentSession() ||
            !adManager.isInitialized || !adManager.config.isInterstitialConfigured ||
            !adManager.isInterstitialAdsEnabled
        ) {
            return false
        }
        if (adManager.isAdPresentationActive) return false

        val dailyCap = adManager.effectiveInterstitialDailyCap
        if (dailyCap <= 0 || shownCountToday(nowMillis) >= dailyCap) {
            return false
        }

        val cooldownMillis = adManager.effectiveInterstitialCooldownSeconds * MILLIS_PER_SECOND
        if (!bypassCooldown && lastShownAtMillis > 0L && nowMillis - lastShownAtMillis < cooldownMillis) {
            return false
        }

        val activity = adManager.currentActivity ?: return false
        val ad = interstitialAd
        if (ad == null || !runCatching { ad.isAdReady }.getOrDefault(false)) {
            preload()
            return false
        }

        activeScenario = scenario
        adManager.setAdPresentationActive(true)
        val showConfig = ATShowConfig.Builder()
            .scenarioId(scenario)
            .build()
        return runCatching {
            ad.entryAdScenario(scenario)
            ad.show(activity, showConfig)
            true
        }.onFailure { error ->
            Log.e(TAG, "Failed to show interstitial for scenario=$scenario", error)
            adManager.setAdPresentationActive(false)
            preload()
        }.getOrDefault(false)
    }

    private fun shownCountToday(nowMillis: Long): Int =
        prefs.getInt(dailyCountKey(DateKeys.day(nowMillis)), 0)

    private fun incrementShownCountToday(nowMillis: Long) {
        val key = dailyCountKey(DateKeys.day(nowMillis))
        val next = prefs.getInt(key, 0) + 1
        prefs.edit().putInt(key, next).apply()
    }

    private fun dailyCountKey(dayKey: String): String = "interstitial_shown_$dayKey"

    private fun ensureInterstitialAd(): ATInterstitial? {
        interstitialAd?.let { return it }
        val placementId = adManager.config.interstitialPlacementId
        if (placementId.isBlank()) return null

        val ad = ATInterstitial(appContext, placementId)
        ad.setAdRevenueListener(
            ATAdRevenueListener { adInfo ->
                if (adInfo != null) {
                    onAdRevenuePaid(adInfo.toAdRevenueEvent())
                }
            }
        )
        ad.setAdListener(object : ATInterstitialListener {
            override fun onInterstitialAdLoaded() {
                isLoading = false
                retryAttempt = 0
                _isReady.value = true
                adManager.emitLifecycle(
                    AdLifecycleEvent(
                        eventName = AnalyticsEventName.AD_LOADED,
                        adFormat = FORMAT_INTERSTITIAL,
                        placementId = placementId
                    )
                )
                Log.i(TAG, "Interstitial ad loaded for placement=$placementId")
            }

            override fun onInterstitialAdLoadFail(adError: AdError) {
                isLoading = false
                _isReady.value = false
                adManager.emitLifecycle(
                    AdLifecycleEvent(
                        eventName = AnalyticsEventName.AD_LOAD_FAIL,
                        adFormat = FORMAT_INTERSTITIAL,
                        placementId = placementId,
                        errorCode = adError.code.orEmpty()
                    )
                )
                Log.w(TAG, "Interstitial ad load failed placement=$placementId: ${adError.fullErrorInfo}")
                scheduleBackoffRetry()
            }

            override fun onInterstitialAdClicked(adInfo: ATAdInfo) {
                adManager.emitLifecycle(
                    AdLifecycleEvent(
                        eventName = AnalyticsEventName.AD_CLICK,
                        adFormat = FORMAT_INTERSTITIAL,
                        placementId = placementId,
                        scenario = activeScenario,
                        networkName = adInfo.networkName.orEmpty()
                    )
                )
                Log.i(TAG, "Interstitial ad clicked network=${adInfo.networkName}")
            }

            override fun onInterstitialAdShow(adInfo: ATAdInfo) {
                val now = System.currentTimeMillis()
                lastShownAtMillis = now
                incrementShownCountToday(now)
                _isReady.value = false
                adManager.emitLifecycle(
                    AdLifecycleEvent(
                        eventName = AnalyticsEventName.AD_SHOW,
                        adFormat = FORMAT_INTERSTITIAL,
                        placementId = placementId,
                        scenario = activeScenario,
                        networkName = adInfo.networkName.orEmpty()
                    )
                )
                Log.i(TAG, "Interstitial ad show placement=$placementId network=${adInfo.networkName}")
            }

            override fun onInterstitialAdClose(adInfo: ATAdInfo) {
                Log.i(TAG, "Interstitial ad closed placement=$placementId")
                adManager.emitLifecycle(
                    AdLifecycleEvent(
                        eventName = AnalyticsEventName.AD_DISMISS,
                        adFormat = FORMAT_INTERSTITIAL,
                        placementId = placementId,
                        scenario = activeScenario,
                        networkName = adInfo.networkName.orEmpty()
                    )
                )
                adManager.setAdPresentationActive(false)
                _isReady.value = false
                preload()
            }

            override fun onInterstitialAdVideoStart(adInfo: ATAdInfo) = Unit

            override fun onInterstitialAdVideoEnd(adInfo: ATAdInfo) = Unit

            override fun onInterstitialAdVideoError(adError: AdError) {
                Log.e(TAG, "Interstitial ad video error: ${adError.fullErrorInfo}")
                adManager.setAdPresentationActive(false)
                _isReady.value = false
                preload()
            }
        })
        interstitialAd = ad
        return ad
    }

    private fun loadInternal() {
        val ad = ensureInterstitialAd() ?: return
        if (isLoading || ad.isAdReady) return
        isLoading = true
        adManager.emitLifecycle(
            AdLifecycleEvent(
                eventName = AnalyticsEventName.AD_REQUEST,
                adFormat = FORMAT_INTERSTITIAL,
                placementId = adManager.config.interstitialPlacementId
            )
        )
        ad.load()
    }

    private fun scheduleBackoffRetry() {
        if (retryAttempt >= MAX_RETRY_ATTEMPTS) return
        retryAttempt += 1
        val exponent = min(MAX_RETRY_ATTEMPTS, retryAttempt).toDouble()
        val delayMillis = TimeUnit.SECONDS.toMillis(2.0.pow(exponent).toLong())
        mainHandler.removeCallbacks(retryRunnable)
        mainHandler.postDelayed(retryRunnable, delayMillis)
    }

    companion object {
        private const val TAG = "TopOnInterstitialAd"
        private const val PREFS_NAME = "peel.topon.interstitial"
        private const val FORMAT_INTERSTITIAL = "interstitial"
        private const val MAX_RETRY_ATTEMPTS = 3
        private const val MILLIS_PER_SECOND = 1000L
    }
}
