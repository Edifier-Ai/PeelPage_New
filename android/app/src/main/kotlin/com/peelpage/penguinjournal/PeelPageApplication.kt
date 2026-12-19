package com.peelpage.penguinjournal

import android.app.Application
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.platform.ads.AdRevenueEvent
import com.peelpage.penguinjournal.core.platform.ads.AdjustAttributionManager
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
import com.peelpage.penguinjournal.core.platform.ads.TopOnAdManager
import com.peelpage.penguinjournal.core.platform.ads.TopOnInterstitialAdManager
import com.peelpage.penguinjournal.core.platform.ads.TopOnRewardedAdProvider
import com.peelpage.penguinjournal.core.platform.ads.UmpConsentManager
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.analytics.OnDevicePenguinNoteGenerator
import com.peelpage.penguinjournal.core.platform.billing.BillingClientWrapper
import com.peelpage.penguinjournal.core.platform.notification.ReminderScheduler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean

class PeelPageApplication : Application() {
    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val postInitAdsConfigured = AtomicBoolean(false)

    lateinit var appStore: PeelAppStore
        private set
    lateinit var billingWrapper: BillingClientWrapper
        private set
    lateinit var topOnAdManager: TopOnAdManager
        private set
    lateinit var adjustAttributionManager: AdjustAttributionManager
        private set
    lateinit var umpConsentManager: UmpConsentManager
        private set
    lateinit var interstitialAdManager: TopOnInterstitialAdManager
        private set
    lateinit var rewardedAdService: RewardedAdService
        private set
    lateinit var analyticsService: AnalyticsService
        private set

    override fun onCreate() {
        super.onCreate()
        TopOnAdManager.configureProcessWebView(this)
        if (!TopOnAdManager.isMainProcess(this)) {
            return
        }

        L10n.ensureLoaded(this)
        SoundPlayer.initialize(this)
        ReminderScheduler.ensureChannel(this)

        appStore = PeelAppStore(this).apply {
            lockedMemoryRedactionProvider = { lang -> L10n.text("widget.memoryLocked", lang) }
            fallbackMemoryProvider = { lang -> L10n.text("widget.memoryFallback", lang) }
            setDeviceAiSupported(OnDevicePenguinNoteGenerator.isDeviceAiAvailable(this@PeelPageApplication))
        }
        billingWrapper = BillingClientWrapper(this, appStore)
        analyticsService = AnalyticsService(this)
        topOnAdManager = TopOnAdManager(this)
        adjustAttributionManager = AdjustAttributionManager(this, topOnAdManager.config.adjustAppToken)
        adjustAttributionManager.initialize()
        umpConsentManager = UmpConsentManager(this, topOnAdManager.config.enableUmpConsent)
        umpConsentManager.refreshPrivacyOptionsStatus()
        interstitialAdManager = TopOnInterstitialAdManager(
            context = this,
            adManager = topOnAdManager,
            onAdRevenuePaid = ::handleAdRevenuePaid
        )
        rewardedAdService = RewardedAdService(this)

        if (!topOnAdManager.config.enableUmpConsent || umpConsentManager.canRequestAds) {
            ensureAdsInitialized(personalizedAdsAllowed = umpConsentManager.canRequestAds)
        }

        appStore.analyticsObserver = { eventName, props ->
            analyticsService.track(
                eventName = eventName,
                props = props,
                optedOut = appStore.state.value.analyticsOptOut
            )
        }

        appScope.launch {
            appStore.state
                .map { it.profile.revenuecatAppUserId to it.analyticsOptOut }
                .distinctUntilChanged()
                .collect { (userId, optedOut) ->
                    analyticsService.setOptedOut(
                        optedOut = optedOut,
                        adConsentGranted = umpConsentManager.canRequestAds
                    )
                    analyticsService.syncUserId(userId, optedOut)
                }
        }

        appScope.launch {
            appStore.state
                .map { it.isPro }
                .distinctUntilChanged()
                .collect { isPro ->
                    topOnAdManager.updateCachedProStatus(isPro)
                }
        }

        appScope.launch {
            appStore.state
                .map { it.penguinState.quietMode }
                .distinctUntilChanged()
                .collect { quiet ->
                    PeelHaptics.isQuietMode = quiet
                    SoundPlayer.isQuietMode = quiet
                }
        }
    }

    fun ensureAdsInitialized(personalizedAdsAllowed: Boolean = umpConsentManager.canRequestAds): Boolean {
        analyticsService.setOptedOut(
            optedOut = appStore.state.value.analyticsOptOut,
            adConsentGranted = personalizedAdsAllowed
        )
        topOnAdManager.setAdRevenueObserver(::handleAdRevenuePaid)
        val ready = topOnAdManager.initialize(personalizedAdsAllowed = personalizedAdsAllowed)
        if (!ready) return false
        topOnAdManager.setPersonalizedAdsAllowed(personalizedAdsAllowed)
        if (postInitAdsConfigured.compareAndSet(false, true)) {
            // Defer rewarded and interstitial preloading until SplashActivity finishes so cold-start splash gets full bandwidth.
            rewardedAdService.configure(
                provider = TopOnRewardedAdProvider(
                    context = this,
                    adManager = topOnAdManager,
                    onAdRevenuePaid = ::handleAdRevenuePaid
                ),
                preloadImmediately = false
            )
            registerHotStartSplashObserver()
        }
        return true
    }

    fun preloadPostSplashAdsIfNeeded() {
        if (!::topOnAdManager.isInitialized || !topOnAdManager.isInitialized) return
        if (appStore.state.value.isPro || !umpConsentManager.canRequestAds) return
        rewardedAdService.preloadAll()
        interstitialAdManager.preload()
    }

    private fun handleAdRevenuePaid(event: AdRevenueEvent) {
        adjustAttributionManager.trackTopOnAdRevenue(event)
        analyticsService.trackAdImpression(
            adPlatform = event.adPlatform,
            adSource = event.adSource,
            adFormat = event.adFormat,
            adUnitName = event.placementId.ifBlank { event.adUnitName },
            currency = event.currency,
            value = event.revenue,
            optedOut = appStore.state.value.analyticsOptOut
        )
    }

    private fun registerHotStartSplashObserver() {
        ProcessLifecycleOwner.get().lifecycle.addObserver(
            object : DefaultLifecycleObserver {
                override fun onStop(owner: LifecycleOwner) {
                    topOnAdManager.onAppBackgrounded()
                    topOnAdManager.preloadSplashAd()
                }

                override fun onStart(owner: LifecycleOwner) {
                    val state = appStore.state.value
                    val shouldShow = topOnAdManager.shouldShowHotStartSplash(
                        isPro = state.isPro,
                        isLocked = state.isLocked
                    )
                    if (shouldShow && topOnAdManager.currentActivity is MainActivity) {
                        startActivity(SplashActivity.createHotStartIntent(this@PeelPageApplication))
                    }
                }
            }
        )
    }
}
