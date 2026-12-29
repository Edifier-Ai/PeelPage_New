package com.peelpage.penguinjournal

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.FrameLayout
import androidx.activity.OnBackPressedCallback
import androidx.activity.enableEdgeToEdge
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.peelpage.penguinjournal.core.platform.ads.TopOnSplashCallbacks
import com.peelpage.penguinjournal.core.platform.ads.TopOnSplashSession

class SplashActivity : AppCompatActivity(), TopOnSplashCallbacks {
    private val mainHandler = Handler(Looper.getMainLooper())

    private var splashContainer: FrameLayout? = null
    private var splashSession: TopOnSplashSession? = null
    private var isHotStart: Boolean = false
    private var isForegroundResumed: Boolean = false
    private var pendingShowWhenResumed: Boolean = false
    private var pendingFinishWhenResumed: Boolean = false
    private var hasNavigatedAway: Boolean = false
    private var adShown: Boolean = false

    private val hardTimeoutRunnable = Runnable {
        if (!adShown) {
            navigateForward()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        isHotStart = intent.getBooleanExtra(EXTRA_HOT_START, false)
        val peelApp = application as PeelPageApplication
        val adManager = peelApp.topOnAdManager
        val umpManager = peelApp.umpConsentManager
        adManager.beginSession()

        if (shouldSkipSplash(peelApp)) {
            navigateForward()
            return
        }

        setContentView(R.layout.activity_splash)
        val root = findViewById<android.view.View>(R.id.splash_root)
        val container = findViewById<FrameLayout>(R.id.splash_ad_container)
        val footer = findViewById<android.view.View>(R.id.splash_brand_footer)
        splashContainer = container

        val baseBottomPadding = footer.paddingBottom
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val systemBars = insets.getInsets(
                WindowInsetsCompat.Type.statusBars() or WindowInsetsCompat.Type.displayCutout()
            )
            val navBars = insets.getInsets(WindowInsetsCompat.Type.navigationBars())
            view.setPadding(view.paddingLeft, systemBars.top, view.paddingRight, view.paddingBottom)
            footer.setPadding(footer.paddingLeft, footer.paddingTop, footer.paddingRight, baseBottomPadding + navBars.bottom)
            insets
        }

        onBackPressedDispatcher.addCallback(
            this,
            object : OnBackPressedCallback(true) {
                override fun handleOnBackPressed() = Unit
            }
        )

        val needsBlockingUmp = !isHotStart &&
            adManager.config.enableUmpConsent &&
            (!adManager.isInitialized || !umpManager.canRequestAds)
        if (needsBlockingUmp) {
            umpManager.requestConsentAndShowIfRequired(this) { consentState ->
                if (hasNavigatedAway || isFinishing || isDestroyed) return@requestConsentAndShowIfRequired
                peelApp.ensureAdsInitialized(consentState)
                if (!consentState.canRequestAds) {
                    navigateForward()
                } else {
                    startSplashAdFlow(peelApp, container)
                }
            }
        } else {
            peelApp.ensureAdsInitialized(umpManager.currentConsentState())
            startSplashAdFlow(peelApp, container)
        }
    }

    private fun startSplashAdFlow(peelApp: PeelPageApplication, container: FrameLayout) {
        val adManager = peelApp.topOnAdManager
        val session = adManager.createSplashSession(this, this)
        if (session == null) {
            navigateForward()
            return
        }
        splashSession = session
        adManager.setAdPresentationActive(true)

        val hardTimeoutMillis = adManager.config.splashTimeoutMillis.toLong() + SAFETY_TIMEOUT_BUFFER_MILLIS
        mainHandler.postDelayed(hardTimeoutRunnable, hardTimeoutMillis)

        container.post {
            if (hasNavigatedAway || isFinishing || isDestroyed) return@post
            if (session.isReady) {
                showSplashAd()
            } else {
                session.load(container.width, container.height)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        isForegroundResumed = true
        if (pendingFinishWhenResumed) {
            pendingFinishWhenResumed = false
            navigateForward()
            return
        }
        if (pendingShowWhenResumed) {
            pendingShowWhenResumed = false
            showSplashAd()
        }
    }

    override fun onPause() {
        super.onPause()
        isForegroundResumed = false
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(hardTimeoutRunnable)
        splashContainer?.removeAllViews()
        splashContainer = null
        splashSession?.destroy()
        splashSession = null
        super.onDestroy()
    }

    override fun onSplashReady(isTimeout: Boolean) {
        if (hasNavigatedAway || isFinishing || isDestroyed) return
        if (!isForegroundResumed) {
            pendingShowWhenResumed = true
            return
        }
        showSplashAd()
    }

    override fun onSplashShown(networkName: String) {
        adShown = true
        mainHandler.removeCallbacks(hardTimeoutRunnable)
    }

    override fun onSplashFinished(reason: String) {
        if (hasNavigatedAway) return
        if (!isForegroundResumed) {
            pendingFinishWhenResumed = true
            return
        }
        navigateForward()
    }

    private fun shouldSkipSplash(peelApp: PeelPageApplication): Boolean {
        val adManager = peelApp.topOnAdManager
        if (!adManager.config.isSplashConfigured) return true
        if (!adManager.isSplashAdsEnabled) return true
        if (adManager.isFullscreenAdsSuppressedForCurrentSession()) return true
        if (isHotStart && !adManager.isInitialized) return true
        if (adManager.isCachedProUser()) return true
        if (!isHotStart && intent?.data != null) return true
        return false
    }

    private fun showSplashAd() {
        val session = splashSession
        val container = splashContainer
        if (session == null || container == null || !session.isReady) {
            navigateForward()
            return
        }
        runCatching {
            session.show(this, container)
        }.onFailure {
            navigateForward()
        }
    }

    private fun navigateForward() {
        if (hasNavigatedAway) return
        hasNavigatedAway = true
        mainHandler.removeCallbacks(hardTimeoutRunnable)
        val peelApp = application as PeelPageApplication
        peelApp.topOnAdManager.setAdPresentationActive(false)
        peelApp.preloadPostSplashAdsIfNeeded()
        if (!isHotStart) {
            // Only forward deep-link URI data; never forward arbitrary external intent extras.
            val mainIntent = Intent(this, MainActivity::class.java).apply {
                data = intent?.data
            }
            startActivity(mainIntent)
        }
        finish()
    }

    companion object {
        private const val EXTRA_HOT_START = "peel.splash.hot_start"
        private const val SAFETY_TIMEOUT_BUFFER_MILLIS = 1500L

        fun createHotStartIntent(context: Context): Intent =
            Intent(context, SplashActivity::class.java).apply {
                putExtra(EXTRA_HOT_START, true)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
    }
}
