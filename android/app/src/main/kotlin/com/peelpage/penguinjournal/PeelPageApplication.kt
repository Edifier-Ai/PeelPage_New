package com.peelpage.penguinjournal

import android.app.Application
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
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

class PeelPageApplication : Application() {
    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    lateinit var appStore: PeelAppStore
        private set
    lateinit var billingWrapper: BillingClientWrapper
        private set
    lateinit var rewardedAdService: RewardedAdService
        private set
    lateinit var analyticsService: AnalyticsService
        private set

    override fun onCreate() {
        super.onCreate()
        L10n.ensureLoaded(this)
        SoundPlayer.initialize(this)
        ReminderScheduler.ensureChannel(this)

        appStore = PeelAppStore(this).apply {
            lockedMemoryRedactionProvider = { lang -> L10n.text("widget.memoryLocked", lang) }
            fallbackMemoryProvider = { lang -> L10n.text("widget.memoryFallback", lang) }
            setDeviceAiSupported(OnDevicePenguinNoteGenerator.isDeviceAiAvailable(this@PeelPageApplication))
        }
        billingWrapper = BillingClientWrapper(this, appStore)
        rewardedAdService = RewardedAdService(this)
        analyticsService = AnalyticsService(this)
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
                    analyticsService.setOptedOut(optedOut)
                    analyticsService.syncUserId(userId, optedOut)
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
}
