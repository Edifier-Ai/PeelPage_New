package com.peelpage.penguinjournal.core.platform.analytics

import android.content.Context
import android.os.Bundle
import com.google.firebase.FirebaseApp
import com.google.firebase.analytics.FirebaseAnalytics
import com.google.firebase.crashlytics.FirebaseCrashlytics
import com.peelpage.penguinjournal.core.data.supabase.AnalyticsEventPayloadDto
import com.peelpage.penguinjournal.core.data.supabase.SupabaseRemoteClient
import com.peelpage.penguinjournal.core.platform.ads.UmpConsentState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.time.Instant
import java.util.EnumMap

object AnalyticsEventName {
    const val SCREEN_VIEW = "screen_view"
    const val APP_OPEN = "app_open"
    const val ONBOARDING_ADOPT = "onboarding_adopt"
    const val JOURNAL_SAVE = "journal_save"
    const val MOOD_CHECKIN_SAVE = "mood_checkin_save"
    const val EDITOR_TOOL_USE = "editor_tool_use"
    const val PENGUIN_INTERACT = "penguin_interact"
    const val ADVENTURE_START = "adventure_start"
    const val ADVENTURE_CLAIM = "adventure_claim"
    const val MARKET_PURCHASE_PACK = "market_purchase_pack"
    const val MARKET_PURCHASE_ITEM = "market_purchase_item"
    const val GACHA_PULL = "gacha_pull"
    const val REWARDED_BENEFIT_CLAIM = "rewarded_benefit_claim"
    const val PAYWALL_VIEW = "paywall_view"
    const val PAYWALL_PURCHASE_TAP = "paywall_purchase_tap"
    const val PAYWALL_PURCHASE_SUCCESS = "paywall_purchase_success"
    const val STARTER_PACK_PURCHASE_SUCCESS = "starter_pack_purchase_success"
    const val AD_REQUEST = "ad_request"
    const val AD_LOADED = "ad_loaded"
    const val AD_LOAD_FAIL = "ad_load_fail"
    const val AD_SHOW = "ad_show"
    const val AD_CLICK = "ad_click"
    const val AD_DISMISS = "ad_dismiss"
    const val AD_REWARD_EARNED = "ad_reward_earned"
}

object AnalyticsParamKey {
    const val SCREEN_NAME = "screen_name"
    const val SCREEN_CLASS = "screen_class"
    const val IS_PRO = "is_pro"
    const val ELEMENT_COUNT = "element_count"
    const val FISH_EARNED = "fish_earned"
    const val FISH_SPENT = "fish_spent"
    const val PAPER_ID = "paper_id"
    const val MOOD_COUNT = "mood_count"
    const val ACTIVITY_COUNT = "activity_count"
    const val PURE_JAR_DROP = "pure_jar_drop"
    const val TOOL_TYPE = "tool_type"
    const val LOCKED_PREVIEW = "locked_preview"
    const val TEMPLATE_ID = "template_id"
    const val ACTION = "action"
    const val SLOT = "slot"
    const val ENERGIZED = "energized"
    const val PENGUIN_LEVEL = "penguin_level"
    const val LANDMARK_ID = "landmark_id"
    const val PACK_ID = "pack_id"
    const val ITEM_ID = "item_id"
    const val ITEM_KIND = "item_kind"
    const val QUANTITY = "quantity"
    const val PRIZE_ID = "prize_id"
    const val RARITY = "rarity"
    const val IS_DUPLICATE = "is_duplicate"
    const val VIA_VOUCHER = "via_voucher"
    const val PLACEMENT = "placement"
    const val VIA_PRO_BYPASS = "via_pro_bypass"
    const val OFFER_ID = "offer_id"
    const val IS_LIFETIME = "is_lifetime"
    const val AD_FORMAT = "ad_format"
    const val PLACEMENT_ID = "placement_id"
    const val NETWORK_NAME = "network_name"
    const val ERROR_CODE = "error_code"
    const val SCENARIO = "scenario"
}

@Serializable
data class AnalyticsEventRecord(
    val name: String,
    val properties: Map<String, String>,
    val createdAtEpochMillis: Long,
    val appVersion: String = DEFAULT_APP_VERSION,
    val platform: String = PLATFORM_ANDROID
) {
    companion object {
        const val DEFAULT_APP_VERSION = "2.2.3"
        const val PLATFORM_ANDROID = "android"
    }
}

class AnalyticsService(context: Context) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("peel.analytics", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    @Volatile
    private var currentUserId: String? = null

    val isFirebaseConfigured: Boolean
        get() = resolveFirebaseAnalytics() != null

    fun setOptedOut(optedOut: Boolean, adConsentGranted: Boolean = !optedOut) {
        val state = if (adConsentGranted) UmpConsentState.unrestricted else UmpConsentState.restricted
        setOptedOut(optedOut = optedOut, consentState = state)
    }

    fun setOptedOut(optedOut: Boolean, consentState: UmpConsentState) {
        val firebase = resolveFirebaseAnalytics()
        firebase?.setAnalyticsCollectionEnabled(!optedOut)
        firebase?.setConsent(buildConsentMap(optedOut = optedOut, consentState = consentState))
        resolveCrashlytics()?.setCrashlyticsCollectionEnabled(!optedOut)
        if (optedOut) {
            firebase?.setUserId(null)
            resolveCrashlytics()?.setUserId("")
            currentUserId = null
            clearBuffer()
        }
    }

    fun syncUserId(rawUserId: String, optedOut: Boolean) {
        if (optedOut) {
            setOptedOut(true)
            return
        }
        val trimmed = rawUserId.trim()
        val normalized = if (trimmed.isEmpty() || trimmed == "local-user") null else trimmed.take(64)
        if (currentUserId == normalized) return
        currentUserId = normalized
        resolveFirebaseAnalytics()?.setUserId(normalized)
        if (normalized != null) {
            resolveCrashlytics()?.setUserId(normalized)
        }
    }

    fun syncUserProperties(
        isPro: Boolean,
        languageCode: String,
        optedOut: Boolean
    ) {
        if (optedOut) return
        val versionName = resolveAppVersion()
        val firebase = resolveFirebaseAnalytics()
        if (firebase != null) {
            firebase.setUserProperty("is_pro", isPro.toString())
            firebase.setUserProperty("app_language", languageCode.take(16))
            firebase.setUserProperty("app_version", versionName.take(24))
        }
        resolveCrashlytics()?.let { crashlytics ->
            crashlytics.setCustomKey("is_pro", isPro)
            crashlytics.setCustomKey("app_language", languageCode.take(16))
        }
    }

    fun trackScreen(screenName: String, screenClass: String, optedOut: Boolean) {
        track(
            eventName = AnalyticsEventName.SCREEN_VIEW,
            props = mapOf(
                AnalyticsParamKey.SCREEN_NAME to screenName,
                AnalyticsParamKey.SCREEN_CLASS to screenClass
            ),
            optedOut = optedOut
        )
    }

    fun track(eventName: String, props: Map<String, String> = emptyMap(), optedOut: Boolean) {
        if (optedOut) {
            setOptedOut(true)
            return
        }
        val cleanName = normalizeGa4Identifier(eventName)
        if (cleanName.isEmpty()) return

        val scrubbed = sanitizeParameters(props)
        val firebase = resolveFirebaseAnalytics()
        if (firebase != null) {
            firebase.setAnalyticsCollectionEnabled(true)
            val bundle = Bundle()
            for ((key, value) in scrubbed) {
                bundle.putString(key, value)
            }
            firebase.logEvent(cleanName, bundle)
        }

        appendToBuffer(cleanName, scrubbed)
    }

    fun trackPurchase(
        productId: String,
        priceAmountMicros: Long,
        currencyCode: String,
        transactionId: String,
        isSubscription: Boolean,
        optedOut: Boolean
    ) {
        if (optedOut || productId.isBlank()) return
        val value = (priceAmountMicros.coerceAtLeast(0L)).toDouble() / 1_000_000.0
        val cleanCurrency = currencyCode.ifBlank { "USD" }.take(8)
        val cleanTxId = transactionId.take(GA4_VALUE_LIMIT)
        val firebase = resolveFirebaseAnalytics()
        if (firebase != null) {
            firebase.setAnalyticsCollectionEnabled(true)
            val itemBundle = Bundle().apply {
                putString(FirebaseAnalytics.Param.ITEM_ID, productId.take(GA4_VALUE_LIMIT))
                putString(
                    FirebaseAnalytics.Param.ITEM_CATEGORY,
                    if (isSubscription) "subscription" else "inapp"
                )
                putDouble(FirebaseAnalytics.Param.PRICE, value)
                putLong(FirebaseAnalytics.Param.QUANTITY, 1L)
            }
            val purchaseBundle = Bundle().apply {
                putString(FirebaseAnalytics.Param.CURRENCY, cleanCurrency)
                putDouble(FirebaseAnalytics.Param.VALUE, value)
                if (cleanTxId.isNotEmpty()) {
                    putString(FirebaseAnalytics.Param.TRANSACTION_ID, cleanTxId)
                }
                putParcelableArray(FirebaseAnalytics.Param.ITEMS, arrayOf(itemBundle))
            }
            firebase.logEvent(FirebaseAnalytics.Event.PURCHASE, purchaseBundle)
        }

        val props = sanitizeParameters(
            mapOf(
                AnalyticsParamKey.OFFER_ID to productId,
                FirebaseAnalytics.Param.CURRENCY to cleanCurrency,
                FirebaseAnalytics.Param.VALUE to value.toString(),
                "is_subscription" to isSubscription.toString()
            )
        )
        appendToBuffer(FirebaseAnalytics.Event.PURCHASE, props)
    }

    fun trackAdLifecycle(
        eventName: String,
        adFormat: String,
        placementId: String,
        scenario: String = "",
        networkName: String = "",
        errorCode: String = "",
        optedOut: Boolean
    ) {
        if (optedOut) return
        val props = LinkedHashMap<String, String>()
        props[AnalyticsParamKey.AD_FORMAT] = adFormat
        if (placementId.isNotBlank()) props[AnalyticsParamKey.PLACEMENT_ID] = placementId
        if (scenario.isNotBlank()) props[AnalyticsParamKey.SCENARIO] = scenario
        if (networkName.isNotBlank()) props[AnalyticsParamKey.NETWORK_NAME] = networkName
        if (errorCode.isNotBlank()) props[AnalyticsParamKey.ERROR_CODE] = errorCode
        track(eventName = eventName, props = props, optedOut = false)
    }

    fun trackAdImpression(
        adPlatform: String,
        adSource: String,
        adFormat: String,
        adUnitName: String,
        currency: String,
        value: Double,
        optedOut: Boolean
    ) {
        if (optedOut) return
        val firebase = resolveFirebaseAnalytics()
        if (firebase != null) {
            firebase.setAnalyticsCollectionEnabled(true)
            val bundle = Bundle().apply {
                putString(FirebaseAnalytics.Param.AD_PLATFORM, adPlatform.take(GA4_VALUE_LIMIT))
                putString(FirebaseAnalytics.Param.AD_SOURCE, adSource.take(GA4_VALUE_LIMIT))
                putString(FirebaseAnalytics.Param.AD_FORMAT, adFormat.take(GA4_VALUE_LIMIT))
                putString(FirebaseAnalytics.Param.AD_UNIT_NAME, adUnitName.take(GA4_VALUE_LIMIT))
                putString(FirebaseAnalytics.Param.CURRENCY, currency.take(GA4_VALUE_LIMIT))
                putDouble(FirebaseAnalytics.Param.VALUE, value)
            }
            firebase.logEvent(FirebaseAnalytics.Event.AD_IMPRESSION, bundle)
        }

        val props = sanitizeParameters(
            mapOf(
                FirebaseAnalytics.Param.AD_PLATFORM to adPlatform,
                FirebaseAnalytics.Param.AD_SOURCE to adSource,
                FirebaseAnalytics.Param.AD_FORMAT to adFormat,
                FirebaseAnalytics.Param.AD_UNIT_NAME to adUnitName,
                FirebaseAnalytics.Param.CURRENCY to currency,
                FirebaseAnalytics.Param.VALUE to value.toString()
            )
        )
        appendToBuffer(FirebaseAnalytics.Event.AD_IMPRESSION, props)
    }

    suspend fun flush(remoteClient: SupabaseRemoteClient, optedOut: Boolean): Int =
        withContext(Dispatchers.IO) {
            if (optedOut) {
                setOptedOut(true)
                return@withContext 0
            }
            if (!remoteClient.isConfigured) return@withContext 0
            val snapshot = synchronized(bufferLock) { loadBuffer() }
            if (snapshot.isEmpty()) return@withContext 0

            val batch = snapshot.take(FLUSH_BATCH_SIZE)
            val payloads = batch.map { record ->
                AnalyticsEventPayloadDto(
                    eventName = record.name,
                    properties = sanitizeParameters(record.properties),
                    appVersion = record.appVersion.ifBlank { resolveAppVersion() },
                    platform = AnalyticsEventRecord.PLATFORM_ANDROID,
                    createdAtIso = Instant.ofEpochMilli(record.createdAtEpochMillis).toString()
                )
            }
            val uploaded = remoteClient.recordAnalyticsEvents(payloads)
            if (!uploaded) return@withContext 0

            synchronized(bufferLock) {
                val current = loadBuffer()
                val remaining = if (current.size > batch.size) current.drop(batch.size) else emptyList()
                saveBuffer(remaining)
            }
            batch.size
        }

    fun clearBuffer() {
        synchronized(bufferLock) {
            prefs.edit().remove(KEY_BUFFER).apply()
        }
    }

    fun bufferedEvents(): List<AnalyticsEventRecord> = synchronized(bufferLock) {
        loadBuffer()
    }

    private fun appendToBuffer(cleanName: String, props: Map<String, String>) {
        val versionName = resolveAppVersion()
        synchronized(bufferLock) {
            val current = loadBuffer().toMutableList()
            current += AnalyticsEventRecord(
                name = cleanName,
                properties = props,
                createdAtEpochMillis = System.currentTimeMillis(),
                appVersion = versionName,
                platform = AnalyticsEventRecord.PLATFORM_ANDROID
            )
            saveBuffer(current.takeLast(MAX_BUFFERED_EVENTS))
        }
    }

    private fun resolveFirebaseAnalytics(): FirebaseAnalytics? {
        // Skip FirebaseAnalytics when google-services.json has not been provisioned yet in local dev builds.
        if (!hasFirebaseApp()) return null
        return runCatching { FirebaseAnalytics.getInstance(appContext) }.getOrNull()
    }

    private fun resolveCrashlytics(): FirebaseCrashlytics? {
        if (!hasFirebaseApp()) return null
        return runCatching { FirebaseCrashlytics.getInstance() }.getOrNull()
    }

    private fun hasFirebaseApp(): Boolean = runCatching {
        FirebaseApp.getApps(appContext).isNotEmpty() || FirebaseApp.initializeApp(appContext) != null
    }.getOrDefault(false)

    private fun buildConsentMap(
        optedOut: Boolean,
        consentState: UmpConsentState
    ): Map<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus> {
        val consent = EnumMap<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus>(
            FirebaseAnalytics.ConsentType::class.java
        )
        val granted = FirebaseAnalytics.ConsentStatus.GRANTED
        val denied = FirebaseAnalytics.ConsentStatus.DENIED
        consent[FirebaseAnalytics.ConsentType.ANALYTICS_STORAGE] = if (optedOut) denied else granted
        consent[FirebaseAnalytics.ConsentType.AD_STORAGE] =
            if (optedOut || !consentState.adStorageGranted) denied else granted
        consent[FirebaseAnalytics.ConsentType.AD_USER_DATA] =
            if (optedOut || !consentState.adUserDataGranted) denied else granted
        consent[FirebaseAnalytics.ConsentType.AD_PERSONALIZATION] =
            if (optedOut || !consentState.adPersonalizationGranted) denied else granted
        return consent
    }

    private fun loadBuffer(): List<AnalyticsEventRecord> {
        val raw = prefs.getString(KEY_BUFFER, null) ?: return emptyList()
        return runCatching { json.decodeFromString<List<AnalyticsEventRecord>>(raw) }.getOrDefault(emptyList())
    }

    private fun saveBuffer(events: List<AnalyticsEventRecord>) {
        prefs.edit().putString(KEY_BUFFER, json.encodeToString(events)).apply()
    }

    private fun resolveAppVersion(): String =
        runCatching {
            appContext.packageManager.getPackageInfo(appContext.packageName, 0)?.versionName
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: AnalyticsEventRecord.DEFAULT_APP_VERSION

    companion object {
        private const val KEY_BUFFER = "peel.analytics.buffer"
        private const val MAX_BUFFERED_EVENTS = 200
        private const val FLUSH_BATCH_SIZE = 50
        private const val GA4_IDENTIFIER_LIMIT = 40
        private const val GA4_VALUE_LIMIT = 100
        private val bufferLock = Any()

        private val forbiddenKeySubstrings = listOf(
            "text", "body", "content", "title", "diary", "journal", "photo", "note", "entry", "mood_text"
        )
        private val reservedPrefixes = listOf("firebase_", "google_", "ga_")

        fun normalizeGa4Identifier(raw: String): String {
            val trimmed = raw.trim().lowercase()
            if (trimmed.isEmpty()) return ""
            val sb = StringBuilder(trimmed.length)
            var prevUnderscore = false
            for (ch in trimmed) {
                val isAlphaNum = (ch in 'a'..'z') || (ch in '0'..'9')
                if (isAlphaNum) {
                    sb.append(ch)
                    prevUnderscore = false
                } else if (!prevUnderscore && sb.isNotEmpty()) {
                    sb.append('_')
                    prevUnderscore = true
                }
            }
            var cleaned = sb.toString().trim('_')
            if (cleaned.isEmpty()) return ""
            if (cleaned.first() !in 'a'..'z') {
                cleaned = "e_$cleaned"
            }
            if (reservedPrefixes.any { cleaned.startsWith(it) }) {
                cleaned = "app_$cleaned"
            }
            return cleaned.take(GA4_IDENTIFIER_LIMIT)
        }

        fun sanitizeParameters(props: Map<String, String>): Map<String, String> {
            val scrubbed = LinkedHashMap<String, String>()
            for ((rawKey, rawVal) in props) {
                val lowerKey = rawKey.lowercase()
                if (forbiddenKeySubstrings.any { lowerKey.contains(it) }) continue
                val cleanKey = normalizeGa4Identifier(rawKey)
                if (cleanKey.isEmpty()) continue
                scrubbed[cleanKey] = rawVal.take(GA4_VALUE_LIMIT)
            }
            return scrubbed
        }
    }
}

object OnDevicePenguinNoteGenerator {
    fun isDeviceAiAvailable(context: Context): Boolean = context.packageName.isNotBlank()

    fun generateLocalWarmNote(moodStickerId: String, languageCode: String): String {
        val isRainy = moodStickerId.contains("rain") || moodStickerId.contains("sleep") ||
            moodStickerId.contains("sad") || moodStickerId.contains("tired")
        return when (languageCode.take(2).lowercase()) {
            "zh" -> if (isRainy) "今天辛苦啦，把心事留在纸上，早点休息吧。" else "谢谢你把今天的日常记下来，我会一直陪着你的。"
            "ja" -> if (isRainy) "今日もお疲れさま。ページに預けてゆっくり休んでね。" else "今日の小さな瞬間を残してくれてありがとう。そばにいるよ。"
            "ko" -> if (isRainy) "오늘도 수고 많았어요. 페이지에 맡기고 포근히 쉬어요." else "오늘의 따뜻한 순간을 기록해 줘서 고마워요."
            "de" -> if (isRainy) "Ruh dich heute Abend sanft aus — deine Seite hält den Tag für dich fest." else "Danke, dass du diesen ruhigen Moment heute festgehalten hast."
            "fr" -> if (isRainy) "Repose-toi doucement ce soir, ton carnet garde cette journée en sécurité." else "Merci d'avoir glissé ce petit moment d'aujourd'hui sur la page."
            "es" -> if (isRainy) "Descansa con calma esta noche; tu página guarda este día por ti." else "Gracias por guardar este pequeño momento de hoy en tu diario."
            else -> if (isRainy) "You worked hard today. Leave it on the page and get some good rest." else "Thanks for sharing today's page with me. I'm right here with you."
        }
    }
}
