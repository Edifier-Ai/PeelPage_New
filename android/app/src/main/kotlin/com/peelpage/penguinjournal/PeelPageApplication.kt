package com.peelpage.penguinjournal

import android.app.Application
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.platform.ads.AdLifecycleEvent
import com.peelpage.penguinjournal.core.platform.ads.AdRevenueEvent
import com.peelpage.penguinjournal.core.platform.ads.AdjustAttributionManager
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
import com.peelpage.penguinjournal.core.platform.ads.TopOnAdManager
import com.peelpage.penguinjournal.core.platform.ads.TopOnInterstitialAdManager
import com.peelpage.penguinjournal.core.platform.ads.TopOnRewardedAdProvider
import com.peelpage.penguinjournal.core.platform.ads.UmpConsentManager
import com.peelpage.penguinjournal.core.platform.ads.UmpConsentState
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.analytics.OnDevicePenguinNoteGenerator
import com.peelpage.penguinjournal.core.platform.auth.GoogleAccountSignInManager
import com.peelpage.penguinjournal.core.platform.billing.BillingClientWrapper
import com.peelpage.penguinjournal.core.platform.billing.VerifiedPurchaseAnalyticsEvent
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
    lateinit var googleSignInManager: GoogleAccountSignInManager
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
        billingWrapper = BillingClientWrapper(this, appStore).apply {
            onVerifiedPurchaseCompleted = ::handleVerifiedPurchaseCompleted
        }
        googleSignInManager = GoogleAccountSignInManager(this)
        analyticsService = AnalyticsService(this)
        topOnAdManager = TopOnAdManager(this).apply {
            setAdLifecycleObserver(::handleAdLifecycleEvent)
        }
        adjustAttributionManager = AdjustAttributionManager(
            context = this,
            appToken = topOnAdManager.config.adjustAppToken,
            eventTokens = topOnAdManager.config.adjustEventTokens
        )
        umpConsentManager = UmpConsentManager(this, topOnAdManager.config.enableUmpConsent).apply {
            onConsentStateUpdated = ::applyConsentStateToSdks
            refreshPrivacyOptionsStatus()
        }
        interstitialAdManager = TopOnInterstitialAdManager(
            context = this,
            adManager = topOnAdManager,
            onAdRevenuePaid = ::handleAdRevenuePaid
        )
        rewardedAdService = RewardedAdService(this).apply {
            isRewardedAdsEnabledProvider = { topOnAdManager.isRewardedAdsEnabled }
        }

        // Wait for UMP consent before initializing Adjust and ad mediation when consent is pending.
        val initialConsent = umpConsentManager.currentConsentState()
        if (!topOnAdManager.config.enableUmpConsent || initialConsent.canRequestAds) {
            ensureAdsInitialized(initialConsent)
        } else {
            analyticsService.setOptedOut(
                optedOut = appStore.state.value.analyticsOptOut,
                consentState = initialConsent
            )
        }

        val firstJournalTrackedPrefs = getSharedPreferences("peel.adjust.milestones", MODE_PRIVATE)
        appStore.analyticsObserver = { eventName, props ->
            val optedOut = appStore.state.value.analyticsOptOut
            analyticsService.track(
                eventName = eventName,
                props = props,
                optedOut = optedOut
            )
            if (!optedOut) {
                when (eventName) {
                    AnalyticsEventName.ONBOARDING_ADOPT -> {
                        adjustAttributionManager.trackEvent(AdjustAttributionManager.EVENT_ONBOARDING_ADOPT)
                    }
                    AnalyticsEventName.JOURNAL_SAVE -> {
                        if (!firstJournalTrackedPrefs.getBoolean(KEY_FIRST_JOURNAL_SENT, false)) {
                            firstJournalTrackedPrefs.edit().putBoolean(KEY_FIRST_JOURNAL_SENT, true).apply()
                            adjustAttributionManager.trackEvent(AdjustAttributionManager.EVENT_FIRST_JOURNAL_SAVE)
                        }
                    }
                }
            }
        }

        appScope.launch {
            appStore.state
                .map { Triple(it.profile.revenuecatAppUserId, it.analyticsOptOut, it.isPro to it.languageCode) }
                .distinctUntilChanged()
                .collect { (userId, optedOut, proAndLang) ->
                    analyticsService.setOptedOut(
                        optedOut = optedOut,
                        consentState = umpConsentManager.currentConsentState()
                    )
                    analyticsService.syncUserId(userId, optedOut)
                    analyticsService.syncUserProperties(
                        isPro = proAndLang.first,
                        languageCode = proAndLang.second,
                        optedOut = optedOut
                    )
                }
        }

        appScope.launch {
            appStore.state
                .map { it.clientOpsConfig }
                .distinctUntilChanged()
                .collect { ops ->
                    topOnAdManager.applyRemoteOpsConfig(ops)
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

        appScope.launch {
            appStore.state
                .map { state ->
                    val membership = state.proMembership
                    ProExpiryScheduleKey(
                        isPro = membership.isPro,
                        isLifetime = membership.isLifetime,
                        expiresAtMillis = membership.expiresAtEpochMillis,
                        isAutoRenewing = membership.isAutoRenewing,
                        languageCode = state.languageCode,
                        penguinName = state.penguinDisplayName,
                        quietMode = state.penguinState.quietMode
                    )
                }
                .distinctUntilChanged()
                .collect { key ->
                    ReminderScheduler.syncProExpiryReminders(
                        context = this@PeelPageApplication,
                        isPro = key.isPro,
                        isLifetime = key.isLifetime,
                        expiresAtMillis = key.expiresAtMillis,
                        isAutoRenewing = key.isAutoRenewing,
                        languageCode = key.languageCode,
                        penguinName = key.penguinName,
                        quietMode = key.quietMode
                    )
                }
        }
    }

    private data class ProExpiryScheduleKey(
        val isPro: Boolean,
        val isLifetime: Boolean,
        val expiresAtMillis: Long?,
        val isAutoRenewing: Boolean,
        val languageCode: String,
        val penguinName: String,
        val quietMode: Boolean
    )

    private fun applyConsentStateToSdks(consentState: UmpConsentState) {
        analyticsService.setOptedOut(
            optedOut = appStore.state.value.analyticsOptOut,
            consentState = consentState
        )
        adjustAttributionManager.updateConsent(consentState)
        if (topOnAdManager.isInitialized) {
            topOnAdManager.setPersonalizedAdsAllowed(consentState.adPersonalizationGranted)
        }
    }

    fun ensureAdsInitialized(consentState: UmpConsentState = umpConsentManager.currentConsentState()): Boolean {
        applyConsentStateToSdks(consentState)
        adjustAttributionManager.initialize(consentState)
        if (!consentState.canRequestAds || !topOnAdManager.isAdsEnabled) {
            return false
        }
        topOnAdManager.setAdRevenueObserver(::handleAdRevenuePaid)
        topOnAdManager.setAdLifecycleObserver(::handleAdLifecycleEvent)
        val ready = topOnAdManager.initialize(personalizedAdsAllowed = consentState.adPersonalizationGranted)
        if (!ready) return false
        topOnAdManager.setPersonalizedAdsAllowed(consentState.adPersonalizationGranted)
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
        if (appStore.state.value.isPro || !umpConsentManager.canRequestAds || !topOnAdManager.isAdsEnabled) return
        rewardedAdService.preloadAll()
        interstitialAdManager.preload()
    }

    private fun handleAdLifecycleEvent(event: AdLifecycleEvent) {
        analyticsService.trackAdLifecycle(
            eventName = event.eventName,
            adFormat = event.adFormat,
            placementId = event.placementId,
            scenario = event.scenario,
            networkName = event.networkName,
            errorCode = event.errorCode,
            optedOut = appStore.state.value.analyticsOptOut
        )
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

    private fun handleVerifiedPurchaseCompleted(event: VerifiedPurchaseAnalyticsEvent) {
        val optedOut = appStore.state.value.analyticsOptOut
        analyticsService.trackPurchase(
            productId = event.productId,
            priceAmountMicros = event.priceAmountMicros,
            currencyCode = event.currencyCode,
            transactionId = event.orderId.ifBlank { event.purchaseToken.take(32) },
            isSubscription = event.isSubscription,
            optedOut = optedOut
        )
        if (optedOut) return
        val revenueDouble = event.priceAmountMicros.toDouble() / 1_000_000.0
        if (event.isSubscription) {
            if (event.priceAmountMicros > 0L) {
                adjustAttributionManager.trackPlayStoreSubscription(
                    priceAmountMicros = event.priceAmountMicros,
                    currencyCode = event.currencyCode,
                    sku = event.productId,
                    orderId = event.orderId,
                    signature = event.signature,
                    purchaseToken = event.purchaseToken,
                    purchaseTimeMillis = event.purchaseTimeMillis
                )
            }
            // Send milestone event without duplicate revenue since trackPlayStoreSubscription carries Play revenue.
            adjustAttributionManager.trackEvent(
                eventKey = AdjustAttributionManager.EVENT_SUBSCRIPTION_PURCHASE,
                revenueAmount = null,
                currencyCode = null,
                orderId = event.orderId
            )
        } else {
            val eventKey = if (event.productId == BillingClientWrapper.STARTER_PACK_PRODUCT_ID) {
                AdjustAttributionManager.EVENT_STARTER_PACK_PURCHASE
            } else {
                AdjustAttributionManager.EVENT_LIFETIME_PURCHASE
            }
            adjustAttributionManager.trackEvent(
                eventKey = eventKey,
                revenueAmount = revenueDouble,
                currencyCode = event.currencyCode,
                orderId = event.orderId
            )
        }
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
                    topOnAdManager.beginSession()
                    val shouldShow = topOnAdManager.shouldShowHotStartSplash(
                        isPro = state.isPro,
                        isLocked = state.isLocked
                    )
                    if (shouldShow && topOnAdManager.currentActivity is MainActivity) {
                        startActivity(SplashActivity.createHotStartIntent(this@PeelPageApplication))
                    }
                    appScope.launch {
                        analyticsService.flush(appStore.remoteClient, state.analyticsOptOut)
                    }
                }
            }
        )
    }

    companion object {
        private const val KEY_FIRST_JOURNAL_SENT = "first_journal_save_sent"
    }
}
