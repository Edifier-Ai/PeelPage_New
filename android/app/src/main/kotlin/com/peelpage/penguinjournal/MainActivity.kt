package com.peelpage.penguinjournal

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.lifecycleScope
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTheme
import com.peelpage.penguinjournal.navigation.DeepLinkParser
import com.peelpage.penguinjournal.navigation.PeelDeepLink
import com.peelpage.penguinjournal.ui.RootScreen
import kotlinx.coroutines.launch

class MainActivity : AppCompatActivity() {
    private var pendingDeepLink by mutableStateOf<PeelDeepLink?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        val peelApp = application as PeelPageApplication
        val appStore = peelApp.appStore
        val billingWrapper = peelApp.billingWrapper
        val rewardedAdService = peelApp.rewardedAdService
        val interstitialAdManager = peelApp.interstitialAdManager
        val umpConsentManager = peelApp.umpConsentManager
        val analyticsService = peelApp.analyticsService

        if (savedInstanceState == null && peelApp.topOnAdManager.config.enableUmpConsent) {
            if (!peelApp.topOnAdManager.isInitialized) {
                umpConsentManager.requestConsentAndShowIfRequired(this) { allowed ->
                    peelApp.ensureAdsInitialized(personalizedAdsAllowed = allowed)
                    peelApp.preloadPostSplashAdsIfNeeded()
                }
            } else {
                umpConsentManager.requestConsentAndShowIfRequired(this) { allowed ->
                    peelApp.ensureAdsInitialized(personalizedAdsAllowed = allowed)
                }
            }
        }
        peelApp.preloadPostSplashAdsIfNeeded()

        if (savedInstanceState == null) {
            dispatchDeepLink(intent?.data)
        }

        setContent {
            val appState by appStore.state.collectAsState()
            val lifecycleOwner = LocalLifecycleOwner.current

            DisposableEffect(lifecycleOwner) {
                val observer = LifecycleEventObserver { _, event ->
                    when (event) {
                        Lifecycle.Event.ON_RESUME -> {
                            appStore.setPrivacyShield(false)
                            appStore.syncOnForeground()
                            val optedOut = appStore.state.value.analyticsOptOut
                            analyticsService.track(
                                eventName = "app_open",
                                optedOut = optedOut
                            )
                            lifecycleOwner.lifecycleScope.launch {
                                analyticsService.flush(appStore.remoteClient, optedOut)
                            }
                        }
                        Lifecycle.Event.ON_PAUSE -> {
                            if (!peelApp.topOnAdManager.isAdPresentationActive) {
                                appStore.setPrivacyShield(true)
                            }
                            val optedOut = appStore.state.value.analyticsOptOut
                            lifecycleOwner.lifecycleScope.launch {
                                analyticsService.flush(appStore.remoteClient, optedOut)
                            }
                        }
                        Lifecycle.Event.ON_STOP -> {
                            if (!peelApp.topOnAdManager.isAdPresentationActive) {
                                appStore.lockAppIfEnabled()
                            }
                        }
                        else -> Unit
                    }
                }
                lifecycleOwner.lifecycle.addObserver(observer)
                onDispose {
                    lifecycleOwner.lifecycle.removeObserver(observer)
                }
            }

            PeelTheme(
                languageCode = appState.languageCode,
                quietMode = appState.penguinState.quietMode
            ) {
                RootScreen(
                    appStore = appStore,
                    appState = appState,
                    billingWrapper = billingWrapper,
                    rewardedAdService = rewardedAdService,
                    interstitialAdManager = interstitialAdManager,
                    umpConsentManager = umpConsentManager,
                    pendingDeepLink = pendingDeepLink,
                    onConsumeDeepLink = { pendingDeepLink = null }
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        dispatchDeepLink(intent.data)
    }

    fun dispatchDeepLink(uri: Uri?) {
        val parsed = DeepLinkParser.parse(uri)
        if (parsed != null) {
            pendingDeepLink = parsed
        }
    }
}
