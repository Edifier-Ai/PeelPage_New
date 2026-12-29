package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.secmtp.sdk.core.api.ATAdConst
import com.secmtp.sdk.core.api.ATAdInfo
import com.secmtp.sdk.core.api.ATAdRevenueListener
import com.secmtp.sdk.core.api.ATShowConfig
import com.secmtp.sdk.core.api.AdError
import com.secmtp.sdk.rewardvideo.api.ATRewardVideoAd
import com.secmtp.sdk.rewardvideo.api.ATRewardVideoListener
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.math.min
import kotlin.math.pow

class TopOnRewardedAdProvider(
    context: Context,
    private val adManager: TopOnAdManager,
    private val onAdRevenuePaid: (AdRevenueEvent) -> Unit = {}
) : RewardedAdProvider {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val slotsByPlacementId = ConcurrentHashMap<String, RewardedPlacementSlot>()

    @Volatile
    override var onReadinessChanged: (() -> Unit)? = null

    override fun isReady(placement: RewardedAdPlacement): Boolean {
        val placementId = adManager.config.rewardedPlacementIdFor(placement)
        if (!adManager.isInitialized || !adManager.isRewardedAdsEnabled || placementId.isEmpty()) return false
        val slot = slotsByPlacementId[placementId] ?: return false
        return runCatching { slot.ad.isAdReady }.getOrDefault(false)
    }

    override fun preload(placement: RewardedAdPlacement) {
        val placementId = adManager.config.rewardedPlacementIdFor(placement)
        if (!adManager.isInitialized || !adManager.isRewardedAdsEnabled || placementId.isEmpty()) return
        mainHandler.post {
            val slot = getOrCreateSlot(placementId)
            slot.resetRetryAndLoad()
        }
    }

    override suspend fun present(placement: RewardedAdPlacement): Boolean {
        val placementId = adManager.config.rewardedPlacementIdFor(placement)
        if (!adManager.isInitialized || !adManager.isRewardedAdsEnabled || placementId.isEmpty()) return false
        val activity = adManager.currentActivity ?: return false

        return suspendCancellableCoroutine { continuation ->
            mainHandler.post {
                val slot = getOrCreateSlot(placementId)
                if (!slot.ad.isAdReady) {
                    slot.resetRetryAndLoad()
                    if (continuation.isActive) continuation.resume(false)
                    return@post
                }
                if (slot.activePresentation != null) {
                    if (continuation.isActive) continuation.resume(false)
                    return@post
                }

                val presentation = ActivePresentation(
                    placement = placement,
                    continuation = continuation
                )
                slot.activePresentation = presentation
                adManager.setAdPresentationActive(true)
                slot.schedulePresentationTimeout(presentation)

                continuation.invokeOnCancellation {
                    mainHandler.post {
                        if (slot.activePresentation === presentation) {
                            slot.cancelPresentationTimeout()
                            slot.activePresentation = null
                            adManager.setAdPresentationActive(false)
                        }
                    }
                }

                val showConfig = ATShowConfig.Builder()
                    .scenarioId(placement.rawKey)
                    .build()
                runCatching {
                    slot.ad.entryAdScenario(placement.rawKey)
                    slot.ad.show(activity, showConfig)
                }.onFailure { error ->
                    Log.e(TAG, "Failed to show rewarded ad for ${placement.rawKey}", error)
                    slot.finishPresentation(rewarded = false)
                }
            }
        }
    }

    private fun getOrCreateSlot(placementId: String): RewardedPlacementSlot {
        slotsByPlacementId[placementId]?.let { return it }
        val created = RewardedPlacementSlot(placementId)
        slotsByPlacementId[placementId] = created
        return created
    }

    private fun notifyReadinessChanged() {
        onReadinessChanged?.invoke()
    }

    private class ActivePresentation(
        val placement: RewardedAdPlacement,
        val continuation: CancellableContinuation<Boolean>,
        var rewardEarned: Boolean = false
    )

    private inner class RewardedPlacementSlot(private val placementId: String) {
        val ad: ATRewardVideoAd = ATRewardVideoAd(appContext, placementId)
        var isLoading: Boolean = false
        var retryAttempt: Int = 0
        var activePresentation: ActivePresentation? = null

        private val retryRunnable = Runnable {
            loadInternal()
        }

        private var timeoutRunnable: Runnable? = null

        fun schedulePresentationTimeout(target: ActivePresentation) {
            cancelPresentationTimeout()
            val runnable = Runnable {
                if (activePresentation === target) {
                    Log.w(TAG, "Rewarded ad presentation timed out for placement=$placementId")
                    finishPresentation(rewarded = target.rewardEarned)
                }
            }
            timeoutRunnable = runnable
            mainHandler.postDelayed(runnable, PRESENTATION_TIMEOUT_MILLIS)
        }

        fun cancelPresentationTimeout() {
            timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            timeoutRunnable = null
        }

        init {
            ad.setAdRevenueListener(
                ATAdRevenueListener { adInfo ->
                    if (adInfo != null) {
                        onAdRevenuePaid(adInfo.toAdRevenueEvent())
                    }
                }
            )
            ad.setAdListener(object : ATRewardVideoListener {
                override fun onRewardedVideoAdLoaded() {
                    isLoading = false
                    retryAttempt = 0
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_LOADED,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId
                        )
                    )
                    Log.i(TAG, "Rewarded ad loaded for placement=$placementId")
                    notifyReadinessChanged()
                }

                override fun onRewardedVideoAdFailed(adError: AdError) {
                    isLoading = false
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_LOAD_FAIL,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId,
                            errorCode = adError.code.orEmpty()
                        )
                    )
                    Log.w(TAG, "Rewarded ad load failed placement=$placementId: ${adError.fullErrorInfo}")
                    notifyReadinessChanged()
                    scheduleBackoffRetry()
                }

                override fun onRewardedVideoAdPlayStart(adInfo: ATAdInfo) {
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_SHOW,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId,
                            scenario = activePresentation?.placement?.rawKey.orEmpty(),
                            networkName = adInfo.networkName.orEmpty()
                        )
                    )
                    Log.i(TAG, "Rewarded ad play start placement=$placementId network=${adInfo.networkName}")
                }

                override fun onRewardedVideoAdPlayEnd(adInfo: ATAdInfo) {
                    Log.i(TAG, "Rewarded ad play end placement=$placementId")
                }

                override fun onRewardedVideoAdPlayFailed(adError: AdError, adInfo: ATAdInfo) {
                    Log.e(TAG, "Rewarded ad play failed placement=$placementId: ${adError.fullErrorInfo}")
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_LOAD_FAIL,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId,
                            scenario = activePresentation?.placement?.rawKey.orEmpty(),
                            networkName = adInfo.networkName.orEmpty(),
                            errorCode = adError.code.orEmpty()
                        )
                    )
                    finishPresentation(rewarded = false)
                    resetRetryAndLoad()
                }

                override fun onRewardedVideoAdClosed(adInfo: ATAdInfo) {
                    val earned = activePresentation?.rewardEarned == true
                    val scenario = activePresentation?.placement?.rawKey.orEmpty()
                    Log.i(TAG, "Rewarded ad closed placement=$placementId earned=$earned")
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_DISMISS,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId,
                            scenario = scenario,
                            networkName = adInfo.networkName.orEmpty()
                        )
                    )
                    finishPresentation(rewarded = earned)
                    resetRetryAndLoad()
                }

                override fun onRewardedVideoAdPlayClicked(adInfo: ATAdInfo) {
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_CLICK,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId,
                            scenario = activePresentation?.placement?.rawKey.orEmpty(),
                            networkName = adInfo.networkName.orEmpty()
                        )
                    )
                    Log.i(TAG, "Rewarded ad clicked placement=$placementId")
                }

                override fun onReward(adInfo: ATAdInfo) {
                    Log.i(TAG, "Rewarded ad onReward placement=$placementId network=${adInfo.networkName}")
                    activePresentation?.rewardEarned = true
                    adManager.emitLifecycle(
                        AdLifecycleEvent(
                            eventName = AnalyticsEventName.AD_REWARD_EARNED,
                            adFormat = FORMAT_REWARDED,
                            placementId = placementId,
                            scenario = activePresentation?.placement?.rawKey.orEmpty(),
                            networkName = adInfo.networkName.orEmpty()
                        )
                    )
                }
            })
        }

        fun resetRetryAndLoad() {
            if (ad.isAdReady) {
                notifyReadinessChanged()
                return
            }
            if (isLoading) return
            mainHandler.removeCallbacks(retryRunnable)
            retryAttempt = 0
            loadInternal()
        }

        fun finishPresentation(rewarded: Boolean) {
            cancelPresentationTimeout()
            val presentation = activePresentation ?: return
            activePresentation = null
            adManager.setAdPresentationActive(false)
            notifyReadinessChanged()
            if (presentation.continuation.isActive) {
                presentation.continuation.resume(rewarded)
            }
        }

        private fun loadInternal() {
            if (isLoading || ad.isAdReady) return
            isLoading = true
            adManager.emitLifecycle(
                AdLifecycleEvent(
                    eventName = AnalyticsEventName.AD_REQUEST,
                    adFormat = FORMAT_REWARDED,
                    placementId = placementId
                )
            )
            val localExtra = hashMapOf<String, Any>(
                ATAdConst.KEY.USER_CUSTOM_DATA to "peelpage_android"
            )
            ad.setLocalExtra(localExtra)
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
    }

    companion object {
        private const val TAG = "TopOnRewardedAd"
        private const val FORMAT_REWARDED = "rewarded"
        private const val MAX_RETRY_ATTEMPTS = 3
        private const val PRESENTATION_TIMEOUT_MILLIS = 60_000L
    }
}
