package com.peelpage.penguinjournal.core.platform.analytics

import android.content.Context
import android.os.Bundle
import com.google.firebase.FirebaseApp
import com.google.firebase.analytics.FirebaseAnalytics
import com.peelpage.penguinjournal.core.data.supabase.SupabaseRemoteClient
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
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
        const val DEFAULT_APP_VERSION = "2.2.2"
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
        val firebase = resolveFirebaseAnalytics()
        firebase?.setAnalyticsCollectionEnabled(!optedOut)
        firebase?.setConsent(buildConsentMap(optedOut = optedOut, adConsentGranted = adConsentGranted))
        if (optedOut) {
            firebase?.setUserId(null)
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

        val versionName = resolveAppVersion()
        synchronized(bufferLock) {
            val current = loadBuffer().toMutableList()
            current += AnalyticsEventRecord(
                name = cleanName,
                properties = scrubbed,
                createdAtEpochMillis = System.currentTimeMillis(),
                appVersion = versionName,
                platform = AnalyticsEventRecord.PLATFORM_ANDROID
            )
            saveBuffer(current.takeLast(MAX_BUFFERED_EVENTS))
        }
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
        val versionName = resolveAppVersion()
        synchronized(bufferLock) {
            val current = loadBuffer().toMutableList()
            current += AnalyticsEventRecord(
                name = FirebaseAnalytics.Event.AD_IMPRESSION,
                properties = props,
                createdAtEpochMillis = System.currentTimeMillis(),
                appVersion = versionName,
                platform = AnalyticsEventRecord.PLATFORM_ANDROID
            )
            saveBuffer(current.takeLast(MAX_BUFFERED_EVENTS))
        }
    }

    @Suppress("UNUSED_PARAMETER")
    suspend fun flush(remoteClient: SupabaseRemoteClient, optedOut: Boolean): Int =
        withContext(Dispatchers.IO) {
            if (optedOut) {
                setOptedOut(true)
            }
            0
        }

    fun clearBuffer() {
        synchronized(bufferLock) {
            prefs.edit().remove(KEY_BUFFER).apply()
        }
    }

    fun bufferedEvents(): List<AnalyticsEventRecord> = synchronized(bufferLock) {
        loadBuffer()
    }

    private fun resolveFirebaseAnalytics(): FirebaseAnalytics? {
        // Skip FirebaseAnalytics when google-services.json has not been provisioned yet in local dev builds.
        val hasApp = runCatching {
            FirebaseApp.getApps(appContext).isNotEmpty() || FirebaseApp.initializeApp(appContext) != null
        }.getOrDefault(false)
        if (!hasApp) return null
        return runCatching { FirebaseAnalytics.getInstance(appContext) }.getOrNull()
    }

    private fun buildConsentMap(
        optedOut: Boolean,
        adConsentGranted: Boolean
    ): Map<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus> {
        val consent = EnumMap<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus>(
            FirebaseAnalytics.ConsentType::class.java
        )
        val analyticsStatus = if (optedOut) {
            FirebaseAnalytics.ConsentStatus.DENIED
        } else {
            FirebaseAnalytics.ConsentStatus.GRANTED
        }
        val adStatus = if (optedOut || !adConsentGranted) {
            FirebaseAnalytics.ConsentStatus.DENIED
        } else {
            FirebaseAnalytics.ConsentStatus.GRANTED
        }
        consent[FirebaseAnalytics.ConsentType.ANALYTICS_STORAGE] = analyticsStatus
        consent[FirebaseAnalytics.ConsentType.AD_STORAGE] = adStatus
        consent[FirebaseAnalytics.ConsentType.AD_USER_DATA] = adStatus
        consent[FirebaseAnalytics.ConsentType.AD_PERSONALIZATION] = adStatus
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
    fun isDeviceAiAvailable(context: Context): Boolean =
        runCatching {
            context.packageManager.getPackageInfo("com.google.android.aicore", 0) != null
        }.getOrDefault(false)

    fun generateLocalWarmNote(moodStickerId: String, languageCode: String): String {
        val isRainy = moodStickerId.contains("rain") || moodStickerId.contains("sleep")
        return when (languageCode.lowercase()) {
            "zh" -> if (isRainy) "今天辛苦啦，把心事交给纸页，早点休息吧。" else "谢谢你把今天的微光收进手账里，我会一直陪着你。"
            "ja" -> if (isRainy) "今日もお疲れさま。ゆっくり休んでね。" else "今日の小さな瞬間を残してくれてありがとう。"
            "ko" -> if (isRainy) "오늘도 수고 많았어요. 포근히 쉬어요." else "오늘의 따뜻한 순간을 기록해 줘서 고마워요."
            else -> if (isRainy) "Rest gently tonight—your page is holding today safely for you." else "Thank you for tucking today's quiet moment onto the page."
        }
    }
}
