package com.peelpage.penguinjournal.core.data.supabase

import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.economy.EconomyRules
import com.peelpage.penguinjournal.core.domain.items.RewardRule
import com.peelpage.penguinjournal.core.domain.items.RewardRules
import com.peelpage.penguinjournal.core.domain.policy.PaperPolicy
import com.peelpage.penguinjournal.core.domain.progress.AchievementDefinition
import com.peelpage.penguinjournal.core.domain.progress.AchievementMetric
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestDefinition
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestKind
import com.peelpage.penguinjournal.core.domain.progress.QuestCatalog
import com.peelpage.penguinjournal.core.domain.world.SeasonalEvent
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventTier
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import java.time.Instant
import java.time.OffsetDateTime
import kotlin.math.max

object RemoteTimestamps {
    fun parseEpochMillis(iso: String?): Long? {
        val trimmed = iso?.trim().orEmpty()
        if (trimmed.isEmpty()) return null
        return runCatching { OffsetDateTime.parse(trimmed).toInstant().toEpochMilli() }.getOrNull()
            ?: runCatching { Instant.parse(trimmed).toEpochMilli() }.getOrNull()
    }

    fun formatIso(epochMillis: Long): String = Instant.ofEpochMilli(epochMillis).toString()
}

object AppVersionComparator {
    fun isSatisfied(currentVersion: String, minimumVersion: String?): Boolean {
        val minClean = minimumVersion?.trim().orEmpty()
        if (minClean.isEmpty()) return true
        val curParts = parseParts(currentVersion)
        val minParts = parseParts(minClean)
        val count = max(curParts.size, minParts.size)
        for (idx in 0 until count) {
            val c = curParts.getOrElse(idx) { 0 }
            val m = minParts.getOrElse(idx) { 0 }
            if (c != m) return c > m
        }
        return true
    }

    private fun parseParts(version: String): List<Int> =
        version.trim().split('.').map { segment ->
            segment.filter { it.isDigit() }.toIntOrNull() ?: 0
        }
}

@Serializable
data class RemoteConfigRowDto(
    @SerialName("config_key") val configKey: String,
    @SerialName("config_value") val configValue: JsonElement
)

@Serializable
data class RemoteQuestDefinitionDto(
    val id: String,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap(),
    @SerialName("trigger_type") val triggerType: String = "",
    @SerialName("target_count") val targetCount: Int = 1,
    @SerialName("reward_fish") val rewardFish: Int = 10,
    @SerialName("is_active") val isActive: Boolean = true
) {
    fun toDomain(): DailyQuestDefinition {
        val resolvedKind = DailyQuestKind.resolve(triggerType.ifBlank { id })
        return DailyQuestDefinition(
            id = id,
            kind = resolvedKind,
            rewardFish = max(0, rewardFish),
            targetCount = max(1, targetCount),
            titleKey = "progress.quest.${resolvedKind.rawValue}",
            isActive = isActive,
            titleI18n = titleI18n,
            descriptionI18n = descriptionI18n
        )
    }
}

@Serializable
data class RemoteAchievementDefinitionDto(
    val id: String,
    val metric: String? = null,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap(),
    @SerialName("badge_asset_key") val badgeAssetKey: String = "",
    val threshold: Int = 1,
    @SerialName("reward_fish") val rewardFish: Int = 20,
    @SerialName("is_active") val isActive: Boolean = true
) {
    fun toDomain(): AchievementDefinition {
        val resolvedMetric = metric
            ?.let { raw -> AchievementMetric.entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) } }
            ?: AchievementMetric.inferred(id)
        val fallbackAsset = QuestCatalog.achievements.firstOrNull { it.id == id }?.assetKey ?: "stk_ach_first_page"
        return AchievementDefinition(
            id = id,
            metric = resolvedMetric,
            targetCount = max(1, threshold),
            rewardFish = max(0, rewardFish),
            assetKey = badgeAssetKey.ifBlank { fallbackAsset },
            titleKey = "progress.ach.$id.title",
            detailKey = "progress.ach.$id.detail",
            isActive = isActive,
            titleI18n = titleI18n,
            descriptionI18n = descriptionI18n
        )
    }
}

@Serializable
data class RemotePaywallConfig(
    @SerialName("default_trial_days") val defaultTrialDays: Int = 7,
    @SerialName("highlight_plan") val highlightPlan: String = "annual",
    @SerialName("show_weekly_option") val showWeeklyOption: Boolean = false,
    @SerialName("show_lifetime_option") val showLifetimeOption: Boolean = true,
    @SerialName("winback_cooldown_days") val winbackCooldownDays: Int = 30
)

@Serializable
data class RemotePlatformAdOpsConfig(
    @SerialName("ads_enabled") val adsEnabled: Boolean? = null,
    @SerialName("splash_ads_enabled") val splashAdsEnabled: Boolean? = null,
    @SerialName("interstitial_ads_enabled") val interstitialAdsEnabled: Boolean? = null,
    @SerialName("rewarded_ads_enabled") val rewardedAdsEnabled: Boolean? = null,
    @SerialName("intro_ad_free_sessions") val introAdFreeSessions: Int? = null,
    @SerialName("hot_start_splash_cooldown_seconds") val hotStartSplashCooldownSeconds: Long? = null,
    @SerialName("interstitial_cooldown_seconds") val interstitialCooldownSeconds: Long? = null,
    @SerialName("interstitial_daily_cap") val interstitialDailyCap: Int? = null
)

@Serializable
data class RemoteClientOpsConfig(
    @SerialName("ads_enabled") val adsEnabled: Boolean = true,
    @SerialName("splash_ads_enabled") val splashAdsEnabled: Boolean = true,
    @SerialName("interstitial_ads_enabled") val interstitialAdsEnabled: Boolean = true,
    @SerialName("rewarded_ads_enabled") val rewardedAdsEnabled: Boolean = true,
    @SerialName("intro_ad_free_sessions") val introAdFreeSessions: Int = 3,
    @SerialName("hot_start_splash_cooldown_seconds") val hotStartSplashCooldownSeconds: Long = 60L,
    @SerialName("interstitial_cooldown_seconds") val interstitialCooldownSeconds: Long = 60L,
    @SerialName("interstitial_daily_cap") val interstitialDailyCap: Int = 12,
    @SerialName("android") val android: RemotePlatformAdOpsConfig? = null,
    @SerialName("ios") val ios: RemotePlatformAdOpsConfig? = null,
    @SerialName("min_supported_android_version_code") val minSupportedAndroidVersionCode: Int = 1,
    @SerialName("min_supported_ios_build") val minSupportedIosBuild: Int = 1,
    @SerialName("maintenance_mode") val maintenanceMode: Boolean = false,
    @SerialName("maintenance_message_i18n") val maintenanceMessageI18n: Map<String, String> = emptyMap()
) {
    val effectiveAndroidAdsEnabled: Boolean
        get() = android?.adsEnabled ?: adsEnabled

    val effectiveAndroidSplashAdsEnabled: Boolean
        get() = android?.splashAdsEnabled ?: splashAdsEnabled

    val effectiveAndroidInterstitialAdsEnabled: Boolean
        get() = android?.interstitialAdsEnabled ?: interstitialAdsEnabled

    val effectiveAndroidRewardedAdsEnabled: Boolean
        get() = android?.rewardedAdsEnabled ?: rewardedAdsEnabled

    val effectiveAndroidIntroAdFreeSessions: Int
        get() = android?.introAdFreeSessions ?: introAdFreeSessions

    val effectiveAndroidHotStartSplashCooldownSeconds: Long
        get() = android?.hotStartSplashCooldownSeconds ?: hotStartSplashCooldownSeconds

    val effectiveAndroidInterstitialCooldownSeconds: Long
        get() = android?.interstitialCooldownSeconds ?: interstitialCooldownSeconds

    val effectiveAndroidInterstitialDailyCap: Int
        get() = android?.interstitialDailyCap ?: interstitialDailyCap

    fun maintenanceMessage(languageCode: String): String =
        com.peelpage.penguinjournal.core.domain.items.ShopItem.resolveLocalized(
            maintenanceMessageI18n,
            languageCode
        ).orEmpty()
}

@Serializable
data class RemoteConfigBundle(
    val economyRules: EconomyRules? = null,
    val rewardRulesMap: Map<String, RewardRule>? = null,
    val questPool: List<DailyQuestDefinition>? = null,
    val achievements: List<AchievementDefinition>? = null,
    val paywallConfig: RemotePaywallConfig? = null,
    val clientOpsConfig: RemoteClientOpsConfig? = null
) {
    fun resolvedRewardRules(): RewardRules? {
        val incoming = rewardRulesMap ?: return null
        val merged = LinkedHashMap<String, RewardRule>(RewardRules.p0Default.rules)
        merged.putAll(incoming)
        return RewardRules(merged)
    }

    companion object {
        fun parseRows(rows: List<RemoteConfigRowDto>, json: Json): RemoteConfigBundle {
            var economy: EconomyRules? = null
            var rewards: Map<String, RewardRule>? = null
            var quests: List<DailyQuestDefinition>? = null
            var achievements: List<AchievementDefinition>? = null
            var paywall: RemotePaywallConfig? = null
            var clientOps: RemoteClientOpsConfig? = null

            for (row in rows) {
                when (row.configKey) {
                    "economy_rules" -> {
                        economy = runCatching {
                            json.decodeFromJsonElement<EconomyRules>(row.configValue)
                        }.getOrNull()
                    }
                    "reward_rules" -> {
                        rewards = runCatching {
                            json.decodeFromJsonElement<Map<String, RewardRule>>(row.configValue)
                        }.getOrNull()
                    }
                    "quest_definitions" -> {
                        quests = runCatching {
                            json.decodeFromJsonElement<List<RemoteQuestDefinitionDto>>(row.configValue)
                                .map { it.toDomain() }
                        }.getOrNull()
                    }
                    "achievement_definitions" -> {
                        achievements = runCatching {
                            json.decodeFromJsonElement<List<RemoteAchievementDefinitionDto>>(row.configValue)
                                .map { it.toDomain() }
                        }.getOrNull()
                    }
                    "paywall_config" -> {
                        paywall = runCatching {
                            json.decodeFromJsonElement<RemotePaywallConfig>(row.configValue)
                        }.getOrNull()
                    }
                    "client_ops_config" -> {
                        clientOps = runCatching {
                            json.decodeFromJsonElement<RemoteClientOpsConfig>(row.configValue)
                        }.getOrNull()
                    }
                }
            }
            return RemoteConfigBundle(
                economyRules = economy,
                rewardRulesMap = rewards,
                questPool = quests,
                achievements = achievements,
                paywallConfig = paywall,
                clientOpsConfig = clientOps
            )
        }
    }
}

@Serializable
data class RemoteStickerPackDto(
    val id: String,
    val slug: String,
    val category: String = "stickers",
    val status: String = "published",
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap(),
    @SerialName("cover_asset_key") val coverAssetKey: String = "",
    @SerialName("cover_image_url") val coverImageUrl: String? = null,
    @SerialName("badge_tag") val badgeTag: String? = null,
    @SerialName("regular_price_fish") val regularPriceFish: Int = 0,
    @SerialName("pro_price_fish") val proPriceFish: Int = 0,
    @SerialName("sale_price_fish") val salePriceFish: Int? = null,
    @SerialName("sale_until") val saleUntilIso: String? = null,
    @SerialName("is_pro_exclusive") val isProExclusive: Boolean = false,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("available_from") val availableFromIso: String? = null,
    @SerialName("available_until") val availableUntilIso: String? = null,
    @SerialName("author_name") val authorName: String? = null,
    @SerialName("author_url") val authorUrl: String? = null,
    val items: List<StickerItem> = emptyList(),
    @SerialName("sticker_items") val stickerItems: List<StickerItem> = emptyList()
) {
    fun toDomain(): StickerPack {
        val resolvedItems = (items.ifEmpty { stickerItems }).sortedBy { it.sortOrder }
        return StickerPack(
            id = id.lowercase(),
            slug = slug,
            category = category,
            status = status,
            titleI18n = titleI18n,
            descriptionI18n = descriptionI18n,
            coverAssetKey = coverAssetKey,
            coverImageUrl = coverImageUrl,
            badgeTag = badgeTag,
            regularPriceFish = regularPriceFish,
            proPriceFish = proPriceFish,
            salePriceFish = salePriceFish,
            saleUntilIso = saleUntilIso,
            isProExclusive = isProExclusive,
            sortOrder = sortOrder,
            availableFromIso = availableFromIso,
            availableUntilIso = availableUntilIso,
            authorName = authorName,
            authorUrl = authorUrl,
            items = resolvedItems
        )
    }
}

@Serializable
data class RemoteSeasonalEventDto(
    val id: String,
    val slug: String,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("badge_asset_key") val badgeAssetKey: String = "stk_ui_event_lantern",
    @SerialName("available_from") val availableFromIso: String,
    @SerialName("available_until") val availableUntilIso: String,
    @SerialName("is_active") val isActive: Boolean = true,
    val tiers: List<SeasonalEventTier> = emptyList()
) {
    fun toDomain(): SeasonalEvent? {
        if (!isActive) return null
        val fromMs = RemoteTimestamps.parseEpochMillis(availableFromIso) ?: return null
        val untilMs = RemoteTimestamps.parseEpochMillis(availableUntilIso) ?: return null
        return SeasonalEvent(
            id = id,
            slug = slug,
            titleI18n = titleI18n,
            badgeAssetKey = badgeAssetKey.ifBlank { "stk_ui_event_lantern" },
            availableFromEpochMillis = fromMs,
            availableUntilEpochMillis = untilMs,
            tiers = tiers.sortedBy { it.tier }
        )
    }
}

@Serializable
data class RemoteEventProgressDto(
    val points: Int = 0,
    @SerialName("claimed_free_tiers") val claimedFreeTiers: List<Int> = emptyList(),
    @SerialName("claimed_pro_tiers") val claimedProTiers: List<Int> = emptyList()
)

@Serializable
data class RemoteSeasonalEventSnapshot(
    val activeEvent: SeasonalEvent?,
    val remoteProgress: RemoteEventProgressDto? = null
)

@Serializable
data class RemoteAnnouncementDto(
    val id: String,
    val kind: String = "announcement",
    @SerialName("min_app_version") val minAppVersion: String? = null,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("body_i18n") val bodyI18n: Map<String, String> = emptyMap(),
    @SerialName("gift_fish") val giftFish: Int = 0,
    @SerialName("gift_item_id") val giftItemId: String? = null,
    @SerialName("starts_at") val startsAtIso: String? = null,
    @SerialName("ends_at") val endsAtIso: String? = null,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("created_at") val createdAtIso: String? = null
) {
    fun toLetterIfEligible(
        nowEpochMillis: Long,
        appVersion: String,
        isRead: Boolean,
        giftClaimed: Boolean
    ): AnnouncementLetter? {
        if (!isActive) return null
        val cleanKind = kind.trim().ifEmpty { "announcement" }
        if (cleanKind !in ALLOWED_KINDS) return null
        if (!AppVersionComparator.isSatisfied(appVersion, minAppVersion)) return null

        val startsMs = RemoteTimestamps.parseEpochMillis(startsAtIso)
        if (startsMs != null && startsMs > nowEpochMillis) return null
        val endsMs = RemoteTimestamps.parseEpochMillis(endsAtIso)
        if (endsMs != null && endsMs <= nowEpochMillis) return null

        val hasContent = titleI18n.values.any { it.isNotBlank() } || bodyI18n.values.any { it.isNotBlank() }
        if (!hasContent) return null

        val createdMs = RemoteTimestamps.parseEpochMillis(createdAtIso) ?: startsMs ?: nowEpochMillis
        return AnnouncementLetter(
            id = id,
            kind = cleanKind,
            titleI18n = titleI18n,
            bodyI18n = bodyI18n,
            giftFish = max(0, giftFish),
            giftItemID = giftItemId?.trim()?.takeIf { it.isNotEmpty() },
            createdAtEpochMillis = createdMs,
            isRead = isRead,
            giftClaimed = giftClaimed
        )
    }

    companion object {
        private val ALLOWED_KINDS = setOf("announcement", "penguin_letter", "compensation")
    }
}

@Serializable
data class RemoteAnnouncementClaimRowDto(
    @SerialName("announcement_id") val announcementId: String
)

@Serializable
data class RemoteTemplateDto(
    val id: String,
    val category: String = "daily",
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap(),
    @SerialName("preview_asset_key") val previewAssetKey: String = "",
    @SerialName("prompt_i18n") val promptI18n: Map<String, String> = emptyMap(),
    @SerialName("canvas_json") val canvasJson: CanvasDocument? = null,
    @SerialName("is_pro_only") val isProOnly: Boolean = false,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("sort_order") val sortOrder: Int = 100
) {
    fun toDomain(): JournalTemplate = JournalTemplate(
        id = id,
        titleI18n = titleI18n.ifEmpty { mapOf("en" to id) },
        subtitleI18n = descriptionI18n,
        bodyOutlineI18n = promptI18n,
        paperThemeId = PaperPolicy.FREE_THEME_ID,
        moodStickerId = previewAssetKey.ifBlank { "stk_mood_calm" },
        previewAssetKey = previewAssetKey,
        isPro = isProOnly,
        sortOrder = sortOrder,
        items = (canvasJson ?: CanvasDocument.empty).normalized().items
    )

    companion object {
        fun mergeWithBundled(
            bundled: List<JournalTemplate>,
            remote: List<JournalTemplate>
        ): List<JournalTemplate> {
            if (remote.isEmpty()) return bundled
            val byId = LinkedHashMap<String, JournalTemplate>()
            bundled.forEach { byId[it.id] = it }
            remote.forEach { byId[it.id] = it }
            return byId.values.sortedWith(compareBy({ it.sortOrder }, { it.id }))
        }
    }
}

@Serializable
data class RemoteUserProfileDto(
    val id: String,
    @SerialName("display_code") val displayCode: String,
    @SerialName("fish_balance") val fishBalance: Int,
    @SerialName("is_pro") val isPro: Boolean = false,
    @SerialName("pro_source") val proSource: String? = null,
    @SerialName("pro_expires_at") val proExpiresAtIso: String? = null,
    @SerialName("apple_sub") val appleSub: String? = null,
    @SerialName("penguin_state") val penguinStateJson: JsonObject? = null
)

@Serializable
data class RemoteInventoryPackDto(
    @SerialName("pack_id") val packId: String,
    @SerialName("acquired_via") val acquiredVia: String = "fish_regular",
    @SerialName("paid_fish") val paidFish: Int = 0
)

@Serializable
data class RemoteUserItemDto(
    @SerialName("item_id") val itemId: String,
    val quantity: Int = 0
)

@Serializable
data class RemoteFishLedgerDto(
    @SerialName("idempotency_key") val idempotencyKey: String,
    val delta: Int,
    @SerialName("balance_after") val balanceAfter: Int,
    @SerialName("reason_type") val reasonType: String,
    @SerialName("ref_id") val refId: String? = null,
    val note: String? = null,
    @SerialName("created_at") val createdAtIso: String? = null
)

@Serializable
data class RewardRpcResponseDto(
    val status: String = "",
    val delta: Int? = null,
    @SerialName("fish_balance") val fishBalance: Int
)

@Serializable
data class PackPurchaseRpcResponseDto(
    val status: String,
    @SerialName("paid_fish") val paidFish: Int? = null,
    @SerialName("acquired_via") val acquiredVia: String? = null,
    @SerialName("fish_balance") val fishBalance: Int
)

@Serializable
data class ItemPurchaseRpcResponseDto(
    val status: String,
    @SerialName("paid_fish") val paidFish: Int? = null,
    @SerialName("acquired_via") val acquiredVia: String? = null,
    @SerialName("fish_balance") val fishBalance: Int,
    val quantity: Int? = null
)

@Serializable
data class GachaPullRpcResponseDto(
    val status: String,
    @SerialName("item_id") val itemId: String = "",
    val rarity: String = "common",
    @SerialName("is_duplicate") val isDuplicate: Boolean = false,
    @SerialName("refund_fish") val refundFish: Int = 0,
    @SerialName("fish_balance") val fishBalance: Int,
    @SerialName("pity_triggered") val pityTriggered: Boolean = false,
    @SerialName("consecutive_duplicates") val consecutiveDuplicates: Int? = null
)

@Serializable
data class ConsumeItemRpcResponseDto(
    val status: String = "",
    val quantity: Int
)

@Serializable
data class StreakFreezeRpcResponseDto(
    val status: String = "",
    val remaining: Int
)

@Serializable
data class ProMonthlyPerksRpcResponseDto(
    val status: String = "",
    @SerialName("granted_freeze") val grantedFreeze: Boolean? = null
)

@Serializable
data class ClaimEventTierRpcResponseDto(
    val status: String? = null,
    val delta: Int? = null,
    @SerialName("item_id") val itemId: String? = null,
    @SerialName("fish_balance") val fishBalance: Int? = null
)

@Serializable
data class ClaimAnnouncementGiftRpcResponseDto(
    val status: String? = null,
    @SerialName("gift_fish") val giftFish: Int? = null,
    @SerialName("gift_item_id") val giftItemId: String? = null,
    @SerialName("fish_balance") val fishBalance: Int? = null
)

@Serializable
data class AnalyticsEventPayloadDto(
    @SerialName("event_name") val eventName: String,
    val properties: Map<String, String> = emptyMap(),
    @SerialName("app_version") val appVersion: String,
    val platform: String = "android",
    @SerialName("created_at") val createdAtIso: String
)

@Serializable
data class RemoteLinkedAliasDto(
    @SerialName("alias_user_id") val aliasUserId: String
)
