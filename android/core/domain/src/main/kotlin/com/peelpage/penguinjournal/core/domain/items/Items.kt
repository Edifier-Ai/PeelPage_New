package com.peelpage.penguinjournal.core.domain.items

import com.peelpage.penguinjournal.core.domain.economy.FishGrant
import com.peelpage.penguinjournal.core.domain.pricing.SalePricing
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.Instant
import kotlin.math.max
import kotlin.math.min

@Serializable
enum class ShopItemKind(val rawValue: String) {
    @SerialName("food") FOOD("food"),
    @SerialName("consumable") CONSUMABLE("consumable"),
    @SerialName("decor") DECOR("decor"),
    @SerialName("outfit") OUTFIT("outfit"),
    @SerialName("gacha") GACHA("gacha"),
    @SerialName("bundle") BUNDLE("bundle")
}

@Serializable
data class ShopItem(
    val id: String,
    val kind: ShopItemKind,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap(),
    @SerialName("asset_key") val assetKey: String = "",
    @SerialName("regular_price_fish") val regularPriceFish: Int,
    @SerialName("pro_price_fish") val proPriceFish: Int,
    @SerialName("sale_price_fish") val salePriceFish: Int? = null,
    @SerialName("sale_until") val saleUntilIso: String? = null,
    @SerialName("is_pro_exclusive") val isProExclusive: Boolean = false,
    @SerialName("is_available") val isAvailable: Boolean = true,
    val stackable: Boolean = false,
    @SerialName("max_owned") val maxOwned: Int? = null,
    @SerialName("sort_order") val sortOrder: Int = 100,
    @SerialName("metadata_json") val metadataJSON: String = "{}"
) {
    val saleUntilEpochMillis: Long?
        get() = saleUntilIso?.takeIf { it.isNotBlank() }?.let { raw ->
            runCatching { java.time.OffsetDateTime.parse(raw).toInstant().toEpochMilli() }
                .recoverCatching { Instant.parse(raw).toEpochMilli() }
                .getOrNull()
        }

    fun title(language: String): String =
        resolveLocalized(titleI18n, language) ?: id

    fun detail(language: String): String =
        resolveLocalized(descriptionI18n, language) ?: ""

    companion object {
        fun resolveLocalized(map: Map<String, String>, language: String): String? {
            val trimmed = language.trim()
            val lower = trimmed.lowercase()
            val prefix2 = if (lower.length >= 2) lower.substring(0, 2) else lower
            val candidates = listOf(trimmed, lower, prefix2, "en", "zh")
            for (key in candidates) {
                if (key.isEmpty()) continue
                val value = map[key]?.trim()
                if (!value.isNullOrEmpty()) return value
            }
            return null
        }
    }
}

enum class ItemPurchaseBlock(val rawValue: String) {
    UNAVAILABLE("unavailable"),
    PRO_REQUIRED("proRequired"),
    INSUFFICIENT_FISH("insufficientFish"),
    MAX_OWNED_REACHED("maxOwnedReached"),
    INVALID_QUANTITY("invalidQuantity")
}

data class ItemPurchaseQuote(
    val status: String,
    val unitPrice: Int,
    val totalPrice: Int,
    val quantity: Int,
    val acquiredVia: String,
    val block: ItemPurchaseBlock?
) {
    val canPurchase: Boolean
        get() = block == null && status == "purchased"
}

object ItemPricing {
    fun quote(
        item: ShopItem,
        quantity: Int = 1,
        isPro: Boolean,
        balance: Int,
        currentOwned: Int,
        nowEpochMillis: Long = System.currentTimeMillis()
    ): ItemPurchaseQuote {
        if (quantity < 1 || (!item.stackable && quantity > 1)) {
            return ItemPurchaseQuote("blocked", 0, 0, quantity, "none", ItemPurchaseBlock.INVALID_QUANTITY)
        }
        if (!item.stackable && currentOwned >= 1) {
            return ItemPurchaseQuote("already_owned", 0, 0, quantity, "already_owned", null)
        }
        if (!item.isAvailable) {
            return ItemPurchaseQuote("blocked", 0, 0, quantity, "none", ItemPurchaseBlock.UNAVAILABLE)
        }
        val maxOwned = item.maxOwned
        if (maxOwned != null && currentOwned + quantity > maxOwned) {
            return ItemPurchaseQuote("blocked", 0, 0, quantity, "none", ItemPurchaseBlock.MAX_OWNED_REACHED)
        }
        if (item.isProExclusive && !isPro) {
            return ItemPurchaseQuote(
                status = "blocked",
                unitPrice = item.proPriceFish,
                totalPrice = item.proPriceFish * quantity,
                quantity = quantity,
                acquiredVia = "none",
                block = ItemPurchaseBlock.PRO_REQUIRED
            )
        }

        val baseUnit = max(0, if (isPro) item.proPriceFish else item.regularPriceFish)
        val salePrice = item.salePriceFish
        val saleActive = SalePricing.isSaleActive(salePrice, item.saleUntilEpochMillis, baseUnit, nowEpochMillis)

        val unitPrice: Int
        val via: String
        if (saleActive && salePrice != null) {
            unitPrice = salePrice
            via = if (salePrice == 0) {
                if (isPro) "pro_free" else "free_claim"
            } else {
                "sale"
            }
        } else {
            unitPrice = baseUnit
            via = if (isPro) {
                if (unitPrice == 0) "pro_free" else "fish_pro_discount"
            } else {
                if (unitPrice == 0) "free_claim" else "fish_regular"
            }
        }

        val totalPrice = unitPrice * quantity
        return if (totalPrice > balance) {
            ItemPurchaseQuote("blocked", unitPrice, totalPrice, quantity, via, ItemPurchaseBlock.INSUFFICIENT_FISH)
        } else {
            ItemPurchaseQuote("purchased", unitPrice, totalPrice, quantity, via, null)
        }
    }
}

@Serializable
data class RewardRule(
    val amount: Int,
    @SerialName("daily_cap") val dailyCap: Int
)

data class RewardRules(
    val rules: Map<String, RewardRule>
) {
    operator fun get(reason: String): RewardRule? = rules[reason]

    fun decide(
        reason: String,
        refID: String,
        earnedTodayForReason: Int,
        alreadyClaimed: Boolean,
        idempotencyKey: String? = null
    ): FishGrant? {
        if (alreadyClaimed) return null
        val rule = rules[reason] ?: return null
        if (rule.amount <= 0) return null
        val room = max(0, rule.dailyCap - max(0, earnedTodayForReason))
        val fish = min(rule.amount, room)
        if (fish <= 0) return null
        val key = idempotencyKey ?: "reward:$reason:$refID"
        return FishGrant(delta = fish, reasonType = reason, idempotencyKey = key, refID = refID)
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        val p0Default = RewardRules(
            mapOf(
                "quest" to RewardRule(15, 45),
                "achievement" to RewardRule(50, 500),
                "friend_greeting" to RewardRule(5, 15),
                "adventure_return" to RewardRule(20, 60),
                "adventure_reward" to RewardRule(20, 60),
                "seasonal_event" to RewardRule(20, 100),
                "gacha_refund" to RewardRule(15, 120),
                "mood_jar" to RewardRule(50, 50),
                "return_gift" to RewardRule(30, 30),
                "penguin_energized_bonus" to RewardRule(5, 15),
                "ad_fish_topup" to RewardRule(20, 60),
                "penguin_level_gift" to RewardRule(15, 300),
                "penguin_level_gift_double" to RewardRule(30, 300)
            )
        )

        fun decodeJSON(raw: String): RewardRules =
            runCatching { RewardRules(json.decodeFromString<Map<String, RewardRule>>(raw)) }
                .getOrDefault(p0Default)
    }
}
