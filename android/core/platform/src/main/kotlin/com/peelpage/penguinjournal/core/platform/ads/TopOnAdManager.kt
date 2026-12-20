package com.peelpage.penguinjournal.core.platform.ads

import android.app.Activity
import android.app.ActivityManager
import android.app.Application
import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import android.view.ViewGroup
import android.webkit.WebView
import com.secmtp.sdk.core.api.ATAdConst
import com.secmtp.sdk.core.api.ATAdInfo
import com.secmtp.sdk.core.api.ATAdRevenueListener
import com.secmtp.sdk.core.api.ATSDK
import com.secmtp.sdk.core.api.AdError
import com.secmtp.sdk.splashad.api.ATSplashAd
import com.secmtp.sdk.splashad.api.ATSplashAdExtraInfo
import com.secmtp.sdk.splashad.api.ATSplashAdListener
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicBoolean

interface TopOnSplashCallbacks {
    fun onSplashReady(isTimeout: Boolean)
    fun onSplashShown(networkName: String)
    fun onSplashFinished(reason: String)
}

class TopOnSplashSession internal constructor(
    private val splashAd: ATSplashAd,
    private val onRelease: () -> Unit
) {
    private val released = AtomicBoolean(false)

    val isReady: Boolean
        get() = runCatching { splashAd.isAdReady }.getOrDefault(false)

    fun load(widthPx: Int, heightPx: Int) {
        if (widthPx > 0 && heightPx > 0) {
            val localExtra = hashMapOf<String, Any>(
                ATAdConst.KEY.AD_WIDTH to widthPx,
                ATAdConst.KEY.AD_HEIGHT to heightPx
            )
            splashAd.setLocalExtra(localExtra)
        }
        splashAd.loadAd()
    }

    fun show(activity: Activity, container: ViewGroup) {
        splashAd.show(activity, container)
    }

    fun destroy() {
        if (!released.compareAndSet(false, true)) return
        runCatching {
            splashAd.setAdListener(null)
            splashAd.setAdRevenueListener(null)
            splashAd.setAdSourceStatusListener(null)
            splashAd.setAdDownloadListener(null)
        }
        onRelease()
    }
}

class TopOnAdManager(
    private val application: Application,
    val config: TopOnAdConfig = TopOnAdConfigLoader.load(application)
) {
    private val appContext: Context = application.applicationContext
    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val initialized = AtomicBoolean(false)

    @Volatile
    private var currentActivityRef: WeakReference<Activity>? = null

    @Volatile
    private var adPresentationActive: Boolean = false

    @Volatile
    private var lastBackgroundedAtMillis: Long = 0L

    @Volatile
    private var lastSplashShownAtMillis: Long = 0L

    @Volatile
    private var sessionActive: Boolean = false

    @Volatile
    private var currentSessionAdsSuppressed: Boolean = false

    @Volatile
    private var preloadSplashAd: ATSplashAd? = null

    @Volatile
    private var adRevenueObserver: ((AdRevenueEvent) -> Unit)? = null

    val isInitialized: Boolean
        get() = initialized.get()

    val isAdPresentationActive: Boolean
        get() = adPresentationActive

    val currentActivity: Activity?
        get() = currentActivityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }

    val sdkVersionName: String
        get() = runCatching { ATSDK.getSDKVersionName() }.getOrDefault("")

    private val activityCallbacks = object : Application.ActivityLifecycleCallbacks {
        override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
            currentActivityRef = WeakReference(activity)
        }

        override fun onActivityStarted(activity: Activity) {
            currentActivityRef = WeakReference(activity)
        }

        override fun onActivityResumed(activity: Activity) {
            currentActivityRef = WeakReference(activity)
        }

        override fun onActivityPaused(activity: Activity) = Unit

        override fun onActivityStopped(activity: Activity) = Unit

        override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit

        override fun onActivityDestroyed(activity: Activity) {
            if (currentActivityRef?.get() === activity) {
                currentActivityRef = null
            }
        }
    }

    fun initialize(personalizedAdsAllowed: Boolean = true): Boolean {
        if (!config.isSdkConfigured) {
            Log.w(TAG, "TopOn SDK config missing valid appId/appKey; skipping initialization.")
            return false
        }
        if (!isMainProcess(appContext)) {
            return false
        }
        if (!initialized.compareAndSet(false, true)) {
            return true
        }

        application.registerActivityLifecycleCallbacks(activityCallbacks)

        val isDebuggable = (appContext.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val debugLogs = config.enableNetworkLogDebug || isDebuggable
        ATSDK.setNetworkLogDebug(debugLogs)
        if (isDebuggable) {
            ATSDK.integrationChecking(appContext)
        }
        setPersonalizedAdsAllowed(personalizedAdsAllowed)
        ATSDK.init(appContext, config.appId, config.appKey)
        Log.i(
            TAG,
            "TopOn SDK initialized (version=$sdkVersionName, appId=${config.appId}, " +
                "splash=${config.splashPlacementId}, interstitial=${config.interstitialPlacementId}, " +
                "rewarded=${config.defaultRewardedPlacementId})"
        )
        return true
    }

    fun setPersonalizedAdsAllowed(allowed: Boolean) {
        val status = if (allowed) {
            ATAdConst.PRIVACY.PERSIONALIZED_ALLOW_STATUS
        } else {
            ATAdConst.PRIVACY.PERSIONALIZED_LIMIT_STATUS
        }
        runCatching { ATSDK.setPersonalizedAdStatus(status) }
    }

    fun setAdRevenueObserver(observer: ((AdRevenueEvent) -> Unit)?) {
        adRevenueObserver = observer
    }

    fun setAdPresentationActive(active: Boolean) {
        adPresentationActive = active
    }

    fun updateCachedProStatus(isPro: Boolean) {
        prefs.edit().putBoolean(KEY_CACHED_IS_PRO, isPro).apply()
    }

    fun isCachedProUser(): Boolean = prefs.getBoolean(KEY_CACHED_IS_PRO, false)

    /** Starts one foreground session and consumes one of the new-user ad-free sessions. */
    @Synchronized
    fun beginSession(): Boolean {
        if (sessionActive) return currentSessionAdsSuppressed
        sessionActive = true
        val used = prefs.getInt(KEY_FULLSCREEN_AD_FREE_SESSIONS_USED, 0)
        currentSessionAdsSuppressed = used < INTRO_AD_FREE_SESSIONS
        if (currentSessionAdsSuppressed) {
            prefs.edit().putInt(KEY_FULLSCREEN_AD_FREE_SESSIONS_USED, used + 1).apply()
        }
        return currentSessionAdsSuppressed
    }

    fun isFullscreenAdsSuppressedForCurrentSession(): Boolean = currentSessionAdsSuppressed

    fun onAppBackgrounded(nowMillis: Long = System.currentTimeMillis()) {
        if (!adPresentationActive) {
            lastBackgroundedAtMillis = nowMillis
            sessionActive = false
            currentSessionAdsSuppressed = false
        }
    }

    fun shouldShowHotStartSplash(
        isPro: Boolean,
        isLocked: Boolean,
        nowMillis: Long = System.currentTimeMillis()
    ): Boolean {
        if (!isInitialized || !config.isSplashConfigured || isPro || isLocked || adPresentationActive ||
            isFullscreenAdsSuppressedForCurrentSession()
        ) {
            return false
        }
        if (lastBackgroundedAtMillis <= 0L) return false
        val cooldownMillis = config.hotStartSplashCooldownSeconds.coerceAtLeast(1L) * MILLIS_PER_SECOND
        val backgroundElapsed = nowMillis - lastBackgroundedAtMillis
        val sinceLastSplash = nowMillis - lastSplashShownAtMillis
        return backgroundElapsed >= cooldownMillis && sinceLastSplash >= cooldownMillis && isSplashPreloaded()
    }

    fun markSplashShown(nowMillis: Long = System.currentTimeMillis()) {
        lastSplashShownAtMillis = nowMillis
        lastBackgroundedAtMillis = 0L
    }

    fun isSplashPreloaded(): Boolean =
        runCatching { preloadSplashAd?.isAdReady == true }.getOrDefault(false)

    fun preloadSplashAd() {
        if (!isInitialized || !config.isSplashConfigured || isCachedProUser() ||
            isFullscreenAdsSuppressedForCurrentSession()
        ) return
        mainHandler.post {
            val existing = preloadSplashAd
            if (existing != null && runCatching { existing.isAdReady }.getOrDefault(false)) {
                return@post
            }
            val loader = ATSplashAd(
                appContext,
                config.splashPlacementId,
                object : ATSplashAdListener {
                    override fun onAdLoaded(isTimeout: Boolean) {
                        Log.i(TAG, "Preloaded splash ad ready (isTimeout=$isTimeout)")
                    }

                    override fun onAdLoadTimeout() {
                        Log.w(TAG, "Preloaded splash ad timed out")
                    }

                    override fun onNoAdError(adError: AdError) {
                        Log.w(TAG, "Preloaded splash ad failed: ${adError.fullErrorInfo}")
                    }

                    override fun onAdShow(entity: ATAdInfo) = Unit

                    override fun onAdClick(entity: ATAdInfo) = Unit

                    override fun onAdDismiss(entity: ATAdInfo, splashAdExtraInfo: ATSplashAdExtraInfo) = Unit
                },
                config.splashTimeoutMillis
            )
            preloadSplashAd = loader
            val metrics = appContext.resources.displayMetrics
            loader.setLocalExtra(
                hashMapOf<String, Any>(
                    ATAdConst.KEY.AD_WIDTH to metrics.widthPixels,
                    ATAdConst.KEY.AD_HEIGHT to metrics.heightPixels
                )
            )
            loader.loadAd()
        }
    }

    fun createSplashSession(
        activity: Activity,
        callbacks: TopOnSplashCallbacks
    ): TopOnSplashSession? {
        if (!isInitialized || !config.isSplashConfigured) return null

        val listener = object : ATSplashAdListener {
            override fun onAdLoaded(isTimeout: Boolean) {
                Log.i(TAG, "Splash onAdLoaded (isTimeout=$isTimeout)")
                callbacks.onSplashReady(isTimeout)
            }

            override fun onAdLoadTimeout() {
                Log.w(TAG, "Splash onAdLoadTimeout")
                callbacks.onSplashFinished("timeout")
            }

            override fun onNoAdError(adError: AdError) {
                Log.w(TAG, "Splash onNoAdError: ${adError.fullErrorInfo}")
                callbacks.onSplashFinished("no_ad:${adError.code}")
            }

            override fun onAdShow(entity: ATAdInfo) {
                markSplashShown()
                Log.i(TAG, "Splash onAdShow network=${entity.networkName} placement=${entity.placementId}")
                callbacks.onSplashShown(entity.networkName.orEmpty())
            }

            override fun onAdClick(entity: ATAdInfo) {
                Log.i(TAG, "Splash onAdClick network=${entity.networkName}")
            }

            override fun onAdDismiss(entity: ATAdInfo, splashAdExtraInfo: ATSplashAdExtraInfo) {
                Log.i(
                    TAG,
                    "Splash onAdDismiss type=${splashAdExtraInfo.dismissType} network=${entity.networkName}"
                )
                callbacks.onSplashFinished("dismiss:${splashAdExtraInfo.dismissType}")
            }
        }

        val splashAd = ATSplashAd(activity, config.splashPlacementId, listener, config.splashTimeoutMillis)
        splashAd.setAdRevenueListener(
            ATAdRevenueListener { adInfo ->
                if (adInfo != null) {
                    adRevenueObserver?.invoke(adInfo.toAdRevenueEvent())
                }
            }
        )
        return TopOnSplashSession(
            splashAd = splashAd,
            onRelease = {
                setAdPresentationActive(false)
            }
        )
    }

    companion object {
        private const val TAG = "TopOnAdManager"
        private const val PREFS_NAME = "peel.topon.ads"
        private const val KEY_CACHED_IS_PRO = "cached_is_pro"
        private const val KEY_FULLSCREEN_AD_FREE_SESSIONS_USED = "fullscreen_ad_free_sessions_used"
        private const val INTRO_AD_FREE_SESSIONS = 3
        private const val MILLIS_PER_SECOND = 1000L

        fun configureProcessWebView(application: Application) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val processName = Application.getProcessName()
                if (!processName.isNullOrBlank() && application.packageName != processName) {
                    WebView.setDataDirectorySuffix(processName)
                }
            }
        }

        fun isMainProcess(context: Context): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                return context.packageName == Application.getProcessName()
            }
            val pid = Process.myPid()
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return true
            val processName = manager.runningAppProcesses?.firstOrNull { it.pid == pid }?.processName
            return processName == null || processName == context.packageName
        }
    }
}
