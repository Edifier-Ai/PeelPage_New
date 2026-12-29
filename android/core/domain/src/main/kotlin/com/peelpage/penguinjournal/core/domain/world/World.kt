package com.peelpage.penguinjournal.core.domain.world

import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAdventureState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.TimeZone
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

enum class DayPhase(val rawValue: String) {
    DAWN("dawn"),
    MORNING("morning"),
    AFTERNOON("afternoon"),
    EVENING("evening"),
    NIGHT("night");

    val titleKey: String
        get() = "world.cottage.phase.$rawValue"

    companion object {
        fun from(epochMillis: Long, timeZone: TimeZone = TimeZone.getDefault()): DayPhase {
            val hour = Instant.ofEpochMilli(epochMillis).atZone(timeZone.toZoneId()).hour
            return when (hour) {
                in 5..7 -> DAWN
                in 8..11 -> MORNING
                in 12..16 -> AFTERNOON
                in 17..19 -> EVENING
                else -> NIGHT
            }
        }
    }
}

enum class RoomWeather(val rawValue: String) {
    CLEAR("clear"),
    SUNBEAMS("sunbeams"),
    SNOW("snow"),
    AURORA("aurora"),
    SPARKLES("sparkles");

    val titleKey: String
        get() = "world.cottage.weather.$rawValue"

    companion object {
        fun from(moodStickerID: String?, dayPhase: DayPhase): RoomWeather {
            val mood = (moodStickerID ?: "").lowercase()
            return when {
                mood.contains("rainy") || mood.contains("sleepy") || mood.contains("cocoa") -> SNOW
                mood.contains("happy") || mood.contains("cheer") || mood.contains("coffee") ->
                    if (dayPhase == DayPhase.NIGHT) AURORA else SUNBEAMS
                mood.contains("star") || mood.contains("fish") -> SPARKLES
                dayPhase == DayPhase.NIGHT || dayPhase == DayPhase.EVENING -> AURORA
                else -> CLEAR
            }
        }
    }
}

data class WorldAtmosphere(
    val dayPhase: DayPhase,
    val weather: RoomWeather
) {
    companion object {
        fun evaluate(
            epochMillis: Long,
            latestMoodStickerID: String?,
            timeZone: TimeZone = TimeZone.getDefault()
        ): WorldAtmosphere {
            val phase = DayPhase.from(epochMillis, timeZone)
            val weather = RoomWeather.from(latestMoodStickerID, phase)
            return WorldAtmosphere(phase, weather)
        }
    }
}

@Serializable
enum class RoomSlot(val rawValue: String, val isBaseLayer: Boolean) {
    @SerialName("wallpaper") WALLPAPER("wallpaper", true),
    @SerialName("floor") FLOOR("floor", true),
    @SerialName("window") WINDOW("window", true),
    @SerialName("rug") RUG("rug", false),
    @SerialName("desk") DESK("desk", false),
    @SerialName("lamp") LAMP("lamp", false),
    @SerialName("plant") PLANT("plant", false),
    @SerialName("shelf") SHELF("shelf", false),
    @SerialName("keepsake") KEEPSAKE("keepsake", false);

    val titleKey: String
        get() = "world.decor.slot.$rawValue"

    companion object {
        fun fromRaw(raw: String?): RoomSlot? =
            entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) }
    }
}

@Serializable
data class RoomDecorMetadata(
    val slot: String = "",
    @SerialName("set_id") val setID: String? = null,
    @SerialName("theme_tag") val themeTag: String? = null
) {
    val resolvedSlot: RoomSlot?
        get() = RoomSlot.fromRaw(slot)

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun parse(metadataJSON: String): RoomDecorMetadata? =
            runCatching { json.decodeFromString<RoomDecorMetadata>(metadataJSON) }.getOrNull()
    }
}

@Serializable
data class RoomBundleMetadata(
    @SerialName("item_ids") val itemIDs: List<String> = emptyList(),
    @SerialName("theme_tag") val themeTag: String? = null
) {
    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun parse(metadataJSON: String): RoomBundleMetadata? =
            runCatching { json.decodeFromString<RoomBundleMetadata>(metadataJSON) }.getOrNull()
    }
}

object RoomLayoutHelper {
    fun equippedItem(layout: PenguinRoomLayout, slot: RoomSlot): String = when (slot) {
        RoomSlot.WALLPAPER -> layout.wallpaper
        RoomSlot.FLOOR -> layout.floor
        RoomSlot.WINDOW -> layout.window
        else -> layout.slots[slot.rawValue].orEmpty()
    }

    fun equip(layout: PenguinRoomLayout, slot: RoomSlot, itemID: String): PenguinRoomLayout = when (slot) {
        RoomSlot.WALLPAPER -> layout.copy(wallpaper = itemID)
        RoomSlot.FLOOR -> layout.copy(floor = itemID)
        RoomSlot.WINDOW -> layout.copy(window = itemID)
        else -> {
            val nextSlots = layout.slots.toMutableMap()
            if (itemID.isBlank()) {
                nextSlots.remove(slot.rawValue)
            } else {
                nextSlots[slot.rawValue] = itemID
            }
            layout.copy(slots = nextSlots)
        }
    }

    fun unequip(layout: PenguinRoomLayout, slot: RoomSlot): PenguinRoomLayout =
        equip(layout, slot, "")

    fun applyThemeSet(
        bundle: ShopItem,
        catalog: List<ShopItem>,
        layout: PenguinRoomLayout
    ): Pair<PenguinRoomLayout, Int> {
        if (bundle.kind != ShopItemKind.BUNDLE) return layout to 0
        val meta = RoomBundleMetadata.parse(bundle.metadataJSON) ?: return layout to 0
        val byId = catalog.associateBy { it.id }
        var updated = layout
        var applied = 0
        for (subId in meta.itemIDs) {
            val item = byId[subId]
            val slot = if (item?.kind == ShopItemKind.DECOR) {
                RoomDecorMetadata.parse(item.metadataJSON)?.resolvedSlot
            } else {
                null
            }
            if (item != null && slot != null) {
                updated = equip(updated, slot, item.id)
                applied += 1
            }
        }
        return updated to applied
    }
}

data class AntarcticaLandmark(
    val id: String,
    val durationSeconds: Double,
    val mapX: Double,
    val mapY: Double,
    val requiredVisits: Int = 3
) {
    val titleKey: String
        get() = "world.landmark.$id.title"

    val subtitleKey: String
        get() = "world.landmark.$id.sub"

    val detailKey: String
        get() = subtitleKey

    val mapAssetKey: String
        get() = "stk_map_$id"

    val postcardAssetKey: String
        get() = "stk_postcard_$id"
}

object AdventureCatalog {
    val landmarks: List<AntarcticaLandmark> = listOf(
        AntarcticaLandmark("glacier_post", 7200.0, 0.22, 0.28),
        AntarcticaLandmark("aurora_station", 10800.0, 0.72, 0.22),
        AntarcticaLandmark("cocoa_cabin", 7200.0, 0.38, 0.45),
        AntarcticaLandmark("whale_bay", 10800.0, 0.18, 0.64),
        AntarcticaLandmark("iceberg_cafe", 9000.0, 0.58, 0.48),
        AntarcticaLandmark("penguin_springs", 10800.0, 0.80, 0.56),
        AntarcticaLandmark("shipwreck_museum", 14400.0, 0.34, 0.78),
        AntarcticaLandmark("starlight_cape", 14400.0, 0.68, 0.76)
    )

    val routes: List<Pair<String, String>> = listOf(
        "glacier_post" to "cocoa_cabin",
        "cocoa_cabin" to "aurora_station",
        "cocoa_cabin" to "whale_bay",
        "cocoa_cabin" to "iceberg_cafe",
        "aurora_station" to "iceberg_cafe",
        "iceberg_cafe" to "penguin_springs",
        "whale_bay" to "shipwreck_museum",
        "iceberg_cafe" to "starlight_cape",
        "shipwreck_museum" to "starlight_cape"
    )

    fun landmark(id: String): AntarcticaLandmark? = landmarks.firstOrNull { it.id == id }
}

object AdventureEngine {
    fun effectiveDurationSeconds(landmark: AntarcticaLandmark, isPro: Boolean): Double =
        if (isPro) landmark.durationSeconds / 2.0 else landmark.durationSeconds

    fun progress(adventure: PenguinAdventureState, nowEpochMillis: Long): Double {
        val total = (adventure.returnsAtEpochMillis - adventure.startedAtEpochMillis).toDouble()
        if (total <= 0.0) return 1.0
        val elapsed = (nowEpochMillis - adventure.startedAtEpochMillis).toDouble()
        return (elapsed / total).coerceIn(0.0, 1.0)
    }

    fun isReadyToClaim(adventure: PenguinAdventureState, nowEpochMillis: Long): Boolean =
        !adventure.claimed && nowEpochMillis >= adventure.returnsAtEpochMillis

    fun remainingSeconds(adventure: PenguinAdventureState, nowEpochMillis: Long): Double =
        max(0.0, (adventure.returnsAtEpochMillis - nowEpochMillis).toDouble() / 1000.0)

    fun rewardFishRange(seed: ULong, isPro: Boolean): Int {
        val base = (seed % 11uL).toInt() + 10
        return if (isPro) min(30, base + 10) else base
    }

    fun postcardsCount(isPro: Boolean): Int = if (isPro) 2 else 1

    fun visitCount(landmarkID: String, postcards: List<String>): Int =
        postcards.count { it == landmarkID || it.startsWith("$landmarkID:") }

    fun collectedLandmarkCount(postcards: List<String>): Int =
        AdventureCatalog.landmarks.count { visitCount(it.id, postcards) > 0 }
}

@Serializable
data class SeasonalEventTier(
    val tier: Int,
    @SerialName("points_required") val pointsRequired: Int,
    @SerialName("free_reward_fish") val freeRewardFish: Int,
    @SerialName("free_reward_item_id") val freeRewardItemID: String? = null,
    @SerialName("pro_reward_fish") val proRewardFish: Int,
    @SerialName("pro_reward_item_id") val proRewardItemID: String? = null
)

@Serializable
private data class SeasonalEventSurrogate(
    val id: String,
    val slug: String,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("badge_asset_key") val badgeAssetKey: String = "stk_ui_event_lantern",
    @SerialName("available_from") val availableFromEpochMillis: Long,
    @SerialName("available_until") val availableUntilEpochMillis: Long,
    val tiers: List<SeasonalEventTier> = emptyList(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap()
)

object SeasonalEventSerializer : KSerializer<SeasonalEvent> {
    override val descriptor: SerialDescriptor = SeasonalEventSurrogate.serializer().descriptor

    override fun serialize(encoder: Encoder, value: SeasonalEvent) {
        val surrogate = SeasonalEventSurrogate(
            id = value.id,
            slug = value.slug,
            titleI18n = value.titleI18n,
            badgeAssetKey = value.badgeAssetKey,
            availableFromEpochMillis = value.availableFromEpochMillis,
            availableUntilEpochMillis = value.availableUntilEpochMillis,
            tiers = value.tiers,
            descriptionI18n = value.descriptionI18n
        )
        encoder.encodeSerializableValue(SeasonalEventSurrogate.serializer(), surrogate)
    }

    override fun deserialize(decoder: Decoder): SeasonalEvent {
        val surrogate = decoder.decodeSerializableValue(SeasonalEventSurrogate.serializer())
        return SeasonalEvent(
            id = surrogate.id,
            slug = surrogate.slug,
            titleI18n = surrogate.titleI18n,
            badgeAssetKey = surrogate.badgeAssetKey,
            availableFromEpochMillis = surrogate.availableFromEpochMillis,
            availableUntilEpochMillis = surrogate.availableUntilEpochMillis,
            tiers = surrogate.tiers,
            descriptionI18n = surrogate.descriptionI18n
        )
    }
}

@Serializable(with = SeasonalEventSerializer::class)
class SeasonalEvent(
    val id: String,
    val slug: String,
    val titleI18n: Map<String, String> = emptyMap(),
    val badgeAssetKey: String = "stk_ui_event_lantern",
    val availableFromEpochMillis: Long,
    val availableUntilEpochMillis: Long,
    tiers: List<SeasonalEventTier> = emptyList(),
    val descriptionI18n: Map<String, String> = emptyMap()
) {
    val tiers: List<SeasonalEventTier> = tiers.sortedBy { it.tier }

    fun isActive(nowEpochMillis: Long): Boolean =
        nowEpochMillis in availableFromEpochMillis..availableUntilEpochMillis

    fun daysRemaining(nowEpochMillis: Long): Int {
        if (nowEpochMillis > availableUntilEpochMillis) return 0
        val diffDays = (availableUntilEpochMillis - nowEpochMillis).toDouble() / 86_400_000.0
        return max(1, ceil(diffDays).toInt())
    }

    fun title(language: String): String =
        ShopItem.resolveLocalized(titleI18n, language) ?: slug

    fun detail(language: String): String =
        ShopItem.resolveLocalized(descriptionI18n, language) ?: ""

    fun copy(
        id: String = this.id,
        slug: String = this.slug,
        titleI18n: Map<String, String> = this.titleI18n,
        badgeAssetKey: String = this.badgeAssetKey,
        availableFromEpochMillis: Long = this.availableFromEpochMillis,
        availableUntilEpochMillis: Long = this.availableUntilEpochMillis,
        tiers: List<SeasonalEventTier> = this.tiers,
        descriptionI18n: Map<String, String> = this.descriptionI18n
    ): SeasonalEvent = SeasonalEvent(
        id = id,
        slug = slug,
        titleI18n = titleI18n,
        badgeAssetKey = badgeAssetKey,
        availableFromEpochMillis = availableFromEpochMillis,
        availableUntilEpochMillis = availableUntilEpochMillis,
        tiers = tiers,
        descriptionI18n = descriptionI18n
    )

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is SeasonalEvent) return false
        return id == other.id &&
            slug == other.slug &&
            titleI18n == other.titleI18n &&
            badgeAssetKey == other.badgeAssetKey &&
            availableFromEpochMillis == other.availableFromEpochMillis &&
            availableUntilEpochMillis == other.availableUntilEpochMillis &&
            tiers == other.tiers &&
            descriptionI18n == other.descriptionI18n
    }

    override fun hashCode(): Int {
        var result = id.hashCode()
        result = 31 * result + slug.hashCode()
        result = 31 * result + titleI18n.hashCode()
        result = 31 * result + badgeAssetKey.hashCode()
        result = 31 * result + availableFromEpochMillis.hashCode()
        result = 31 * result + availableUntilEpochMillis.hashCode()
        result = 31 * result + tiers.hashCode()
        result = 31 * result + descriptionI18n.hashCode()
        return result
    }

    override fun toString(): String =
        "SeasonalEvent(id=$id, slug=$slug, titleI18n=$titleI18n, badgeAssetKey=$badgeAssetKey, " +
            "availableFromEpochMillis=$availableFromEpochMillis, " +
            "availableUntilEpochMillis=$availableUntilEpochMillis, tiers=$tiers, " +
            "descriptionI18n=$descriptionI18n)"
}

@Serializable
data class SeasonalEventProgress(
    val eventID: String,
    val points: Int = 0,
    val claimedFreeTiers: Set<Int> = emptySet(),
    val claimedProTiers: Set<Int> = emptySet()
)

object SeasonalEventEngine {
    const val EVENT_DURATION_DAYS = 14
    const val POINTS_PER_JOURNAL_ENTRY = 20

    fun defaultActiveEvent(
        anchorEpochMillis: Long,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): SeasonalEvent {
        val anchorZdt = ZonedDateTime.ofInstant(Instant.ofEpochMilli(anchorEpochMillis), zoneId)
        val startOfMonth = anchorZdt.withDayOfMonth(1).withHour(0).withMinute(0).withSecond(0).withNano(0)
        val startOfNextMonth = startOfMonth.plusMonths(1)
        return SeasonalEvent(
            id = "evt_aurora_lantern_s1",
            slug = "aurora-lantern",
            titleI18n = mapOf(
                "en" to "Aurora Lantern Festival",
                "ja" to "オーロラランタン祭",
                "ko" to "오로라 등불 축제",
                "de" to "Polarlicht-Laternenfest",
                "fr" to "Festival des Lanternes Aurores",
                "es" to "Festival de Linternas Aurora",
                "zh" to "极光灯笼节"
            ),
            descriptionI18n = mapOf(
                "en" to "Journal daily during the 14-day festival to earn lantern points and cozy cottage rewards.",
                "ja" to "14日間のフェスティバル中に日記を書いて報酬を集めよう。",
                "ko" to "14일간의 축제 동안 매일 일기를 쓰고 보상을 모아보세요.",
                "de" to "Schreibe 14 Tage lang Tagebuch, um Laternenpunkte und Deko zu sammeln.",
                "fr" to "Écrivez chaque jour pendant 14 jours pour débloquer des récompenses d'aurore.",
                "es" to "Escribe cada día durante 14 días para desbloquear recompensas de aurora.",
                "zh" to "在 14 天极光节期间写手账攒积分，解锁免费与 Pro 专属小屋奖励。"
            ),
            badgeAssetKey = "stk_ui_event_lantern",
            availableFromEpochMillis = startOfMonth.toInstant().toEpochMilli(),
            availableUntilEpochMillis = startOfNextMonth.toInstant().toEpochMilli(),
            tiers = listOf(
                SeasonalEventTier(1, 20, 15, null, 25, null),
                SeasonalEventTier(2, 50, 20, "decor_lamp_warm", 30, null),
                SeasonalEventTier(3, 90, 25, null, 35, "decor_window_arch"),
                SeasonalEventTier(4, 140, 30, "decor_plant_fern", 45, null),
                SeasonalEventTier(5, 200, 40, null, 60, "decor_wallpaper_aurora"),
                SeasonalEventTier(6, 280, 50, null, 80, null)
            )
        )
    }

    fun canClaimFree(tier: SeasonalEventTier, progress: SeasonalEventProgress): Boolean =
        progress.points >= tier.pointsRequired && !progress.claimedFreeTiers.contains(tier.tier)

    fun canClaimPro(tier: SeasonalEventTier, progress: SeasonalEventProgress, isPro: Boolean): Boolean =
        isPro && progress.points >= tier.pointsRequired && !progress.claimedProTiers.contains(tier.tier)
}
