package com.peelpage.penguinjournal.core.domain.penguin

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.OffsetDateTime
import kotlin.math.max
import kotlin.math.min

enum class PenguinGrowthStage(val rawValue: String, val scaleMultiplier: Double) {
    CHICK("chick", 0.90),
    JUNIOR("junior", 0.95),
    EXPLORER("explorer", 1.00);

    val titleKey: String
        get() = "penguin.stage.$rawValue"
}

enum class PenguinPose(val rawValue: String) {
    IDLE("idle"),
    HAPPY("happy"),
    EATING("eating"),
    HUNGRY("hungry"),
    PETTED("petted"),
    SLEEPY("sleepy"),
    WAVING("waving"),
    WRITING("writing"),
    CHEER("cheer"),
    READING("reading"),
    BACKPACK("backpack");

    val assetKey: String
        get() = "stk_penguin_$rawValue"

    companion object {
        fun fromRaw(raw: String?): PenguinPose =
            entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) } ?: IDLE
    }
}

enum class PenguinMood(val rawValue: String, val defaultPose: PenguinPose) {
    CALM("calm", PenguinPose.IDLE),
    HAPPY("happy", PenguinPose.HAPPY),
    COZY("cozy", PenguinPose.READING),
    HUNGRY("hungry", PenguinPose.HUNGRY),
    SLEEPY("sleepy", PenguinPose.SLEEPY),
    EXCITED("excited", PenguinPose.CHEER);

    val titleKey: String
        get() = "penguin.mood.$rawValue"

    companion object {
        fun fromRaw(raw: String?): PenguinMood? =
            entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) }
    }
}

enum class PenguinFullnessTier(val rawValue: String) {
    HUNGRY("hungry"),
    PECKISH("peckish"),
    COZY("cozy"),
    ENERGIZED("energized");

    val titleKey: String
        get() = "penguin.tier.$rawValue"
}

@Serializable
data class PenguinFoodMetadata(
    @SerialName("hunger_gain") val rawHungerGain: Int = 25,
    @SerialName("affection_gain") val rawAffectionGain: Int = 15,
    val pose: String = "eating",
    @SerialName("line_key") val lineKey: String = "penguin.feed.line.default"
) {
    val hungerGain: Int
        get() = max(1, rawHungerGain)

    val affectionGain: Int
        get() = max(0, rawAffectionGain)

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun parse(metadataJSON: String): PenguinFoodMetadata =
            runCatching { json.decodeFromString<PenguinFoodMetadata>(metadataJSON) }
                .getOrDefault(PenguinFoodMetadata())
    }
}

@Serializable
enum class PenguinOutfitSlot(val rawValue: String) {
    @SerialName("head") HEAD("head"),
    @SerialName("neck") NECK("neck"),
    @SerialName("body") BODY("body"),
    @SerialName("hand") HAND("hand"),
    @SerialName("aura") AURA("aura");

    val titleKey: String
        get() = "penguin.slot.$rawValue"

    companion object {
        fun fromRaw(raw: String?): PenguinOutfitSlot? =
            entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) }
    }
}

@Serializable
data class PenguinOutfitMetadata(
    val slot: PenguinOutfitSlot,
    @SerialName("unlock_level") val unlockLevel: Int? = null
) {
    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun parse(metadataJSON: String): PenguinOutfitMetadata? =
            runCatching { json.decodeFromString<PenguinOutfitMetadata>(metadataJSON) }
                .getOrNull()
    }
}

data class PenguinLevelProgress(
    val level: Int,
    val stage: PenguinGrowthStage,
    val currentInLevel: Int,
    val neededForNext: Int,
    val fraction: Double
) {
    val remainingXP: Int
        get() = max(0, neededForNext - currentInLevel)

    val isCloseToLevelUp: Boolean
        get() = level < PenguinLeveling.MAX_LEVEL && neededForNext > 0 &&
            (fraction >= 0.75 || remainingXP <= 10)

    fun willLevelUp(addingXP: Int): Boolean =
        level < PenguinLeveling.MAX_LEVEL && neededForNext > 0 &&
            (currentInLevel + max(0, addingXP)) >= neededForNext
}

object PenguinLeveling {
    const val MAX_LEVEL = 20

    fun xpForNextLevel(fromLevel: Int): Int {
        if (fromLevel >= MAX_LEVEL) return 0
        val clamped = max(1, fromLevel)
        return 25 + (clamped - 1) * 15
    }

    fun stage(forLevel: Int): PenguinGrowthStage = when {
        forLevel <= 5 -> PenguinGrowthStage.CHICK
        forLevel <= 12 -> PenguinGrowthStage.JUNIOR
        else -> PenguinGrowthStage.EXPLORER
    }

    fun level(forXP: Int): Int = progress(forXP).level

    fun progress(forXP: Int): PenguinLevelProgress {
        var remaining = max(0, forXP)
        var lvl = 1
        while (lvl < MAX_LEVEL) {
            val needed = xpForNextLevel(lvl)
            if (remaining < needed) {
                val frac = (remaining.toDouble() / needed.toDouble()).coerceIn(0.0, 1.0)
                return PenguinLevelProgress(
                    level = lvl,
                    stage = stage(lvl),
                    currentInLevel = remaining,
                    neededForNext = needed,
                    fraction = frac
                )
            }
            remaining -= needed
            lvl += 1
        }
        return PenguinLevelProgress(
            level = MAX_LEVEL,
            stage = PenguinGrowthStage.EXPLORER,
            currentInLevel = 0,
            neededForNext = 0,
            fraction = 1.0
        )
    }
}

object PenguinCare {
    const val MINIMUM_GENTLE_HUNGER = 15
    const val HUNGRY_THRESHOLD = 30
    const val PECKISH_THRESHOLD = 60
    const val ENERGIZED_THRESHOLD = 85
    const val INITIAL_ADOPT_HUNGER = 95
    const val HUNGER_DECAY_PER_HOUR = 1.0
    const val MAX_DAILY_PET_AFFECTION = 3
    const val BASE_PET_AFFECTION_XP = 5
    const val ENERGIZED_PET_AFFECTION_XP = 8
    const val ENERGIZED_JOURNAL_BONUS_FISH = 10
    const val LEVEL_UP_GIFT_BASE_FISH = 15
    const val RETURN_GIFT_DAYS_THRESHOLD = 3
    const val FREE_TREAT_HUNGER_GAIN = 12
    const val FREE_TREAT_AFFECTION_GAIN = 8
    const val PRO_FREE_TREAT_BONUS_AFFECTION_GAIN = 4

    fun freeTreatAffectionGain(isPro: Boolean): Int =
        FREE_TREAT_AFFECTION_GAIN + if (isPro) PRO_FREE_TREAT_BONUS_AFFECTION_GAIN else 0

    fun fullnessTier(forHunger: Int): PenguinFullnessTier {
        val clamped = forHunger.coerceIn(0, 100)
        return when {
            clamped < HUNGRY_THRESHOLD -> PenguinFullnessTier.HUNGRY
            clamped < PECKISH_THRESHOLD -> PenguinFullnessTier.PECKISH
            clamped < ENERGIZED_THRESHOLD -> PenguinFullnessTier.COZY
            else -> PenguinFullnessTier.ENERGIZED
        }
    }

    fun petAffectionXP(forHunger: Int): Int =
        if (fullnessTier(forHunger) == PenguinFullnessTier.ENERGIZED) {
            ENERGIZED_PET_AFFECTION_XP
        } else {
            BASE_PET_AFFECTION_XP
        }

    fun decayedHunger(current: Int, lastUpdatedEpochMillis: Long, nowEpochMillis: Long): Int {
        val clamped = current.coerceIn(0, 100)
        if (lastUpdatedEpochMillis <= 0L || nowEpochMillis <= lastUpdatedEpochMillis) {
            return clamped
        }
        val elapsedHours = (nowEpochMillis - lastUpdatedEpochMillis).toDouble() / 3_600_000.0
        val decay = (elapsedHours * HUNGER_DECAY_PER_HOUR).toInt()
        if (decay <= 0 || clamped <= MINIMUM_GENTLE_HUNGER) {
            return clamped
        }
        return max(MINIMUM_GENTLE_HUNGER, clamped - decay)
    }

    fun effectiveFullnessTier(
        state: PenguinState,
        nowEpochMillis: Long = System.currentTimeMillis()
    ): PenguinFullnessTier = fullnessTier(
        decayedHunger(state.clampedHunger, state.hungerUpdatedEpochMillis, nowEpochMillis)
    )

    fun effectiveMood(
        state: PenguinState,
        nowEpochMillis: Long = System.currentTimeMillis()
    ): PenguinMood {
        val hunger = decayedHunger(state.clampedHunger, state.hungerUpdatedEpochMillis, nowEpochMillis)
        val parsed = PenguinMood.fromRaw(state.mood)
        return when (fullnessTier(hunger)) {
            PenguinFullnessTier.HUNGRY -> PenguinMood.HUNGRY
            PenguinFullnessTier.PECKISH -> if (parsed == PenguinMood.SLEEPY) PenguinMood.SLEEPY else PenguinMood.CALM
            PenguinFullnessTier.COZY -> if (parsed == PenguinMood.SLEEPY) PenguinMood.SLEEPY else PenguinMood.COZY
            PenguinFullnessTier.ENERGIZED -> if (parsed != null && parsed != PenguinMood.HUNGRY) parsed else PenguinMood.HAPPY
        }
    }

    fun daysSinceLastOpen(lastOpenedEpochMillis: Long?, nowEpochMillis: Long): Int {
        val last = lastOpenedEpochMillis ?: return 0
        if (nowEpochMillis <= last) return 0
        return ((nowEpochMillis - last).toDouble() / 86_400_000.0).toInt()
    }

    fun shouldOfferReturnGift(lastOpenedEpochMillis: Long?, nowEpochMillis: Long): Boolean =
        daysSinceLastOpen(lastOpenedEpochMillis, nowEpochMillis) >= RETURN_GIFT_DAYS_THRESHOLD
}

@Serializable
data class PenguinRoomLayout(
    val wallpaper: String = "",
    val floor: String = "",
    val window: String = "",
    val slots: Map<String, String> = emptyMap()
)

@Serializable
data class PenguinAdventureState(
    val destinationID: String,
    val startedAt: String,
    val returnsAt: String,
    val seed: ULong,
    val claimed: Boolean = false
) {
    val startedAtEpochMillis: Long
        get() = IsoTimestamps.parseOrZero(startedAt)

    val returnsAtEpochMillis: Long
        get() = IsoTimestamps.parseOrZero(returnsAt)

    companion object {
        fun create(
            destinationID: String,
            startedAtEpochMillis: Long,
            returnsAtEpochMillis: Long,
            seed: ULong,
            claimed: Boolean = false
        ): PenguinAdventureState = PenguinAdventureState(
            destinationID = destinationID,
            startedAt = IsoTimestamps.format(startedAtEpochMillis),
            returnsAt = IsoTimestamps.format(returnsAtEpochMillis),
            seed = seed,
            claimed = claimed
        )
    }
}

@Serializable
data class PenguinState(
    val version: Int = CURRENT_VERSION,
    val name: String = "",
    val adoptedAt: String? = null,
    val outfit: Map<String, String> = emptyMap(),
    val affectionXP: Int = 0,
    val hunger: Int = 70,
    val hungerUpdatedAt: String = "1970-01-01T00:00:00Z",
    val mood: String = "calm",
    val petCountToday: Int = 0,
    val lastPetDay: String = "",
    val fedLog: List<String> = emptyList(),
    val legacyMeals: Int = 0,
    val room: PenguinRoomLayout = PenguinRoomLayout(),
    val adventure: PenguinAdventureState? = null,
    val postcards: List<String> = emptyList(),
    val lastOpenedAt: String? = null,
    val quietMode: Boolean = false
) {
    val clampedHunger: Int
        get() = min(100, max(0, hunger))

    val clampedAffectionXP: Int
        get() = max(0, affectionXP)

    val clampedPetCountToday: Int
        get() = max(0, petCountToday)

    val clampedLegacyMeals: Int
        get() = max(0, legacyMeals)

    val adoptedAtEpochMillis: Long?
        get() = adoptedAt?.let { IsoTimestamps.parseOrNull(it) }

    val hungerUpdatedEpochMillis: Long
        get() = IsoTimestamps.parseOrZero(hungerUpdatedAt)

    val lastOpenedEpochMillis: Long?
        get() = lastOpenedAt?.let { IsoTimestamps.parseOrNull(it) }

    fun normalized(): PenguinState = copy(
        version = if (version <= 0) CURRENT_VERSION else version,
        affectionXP = clampedAffectionXP,
        hunger = clampedHunger,
        petCountToday = clampedPetCountToday,
        legacyMeals = clampedLegacyMeals
    )

    fun encodeJSON(): String =
        runCatching { json.encodeToString(normalized()) }.getOrDefault(DEFAULT_JSON)

    companion object {
        const val CURRENT_VERSION = 1
        const val DEFAULT_JSON = "{}"

        private val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
            explicitNulls = false
        }

        fun decodeJSON(raw: String): PenguinState =
            runCatching { json.decodeFromString<PenguinState>(raw).normalized() }
                .getOrDefault(PenguinState())
    }
}

object IsoTimestamps {
    fun format(epochMillis: Long): String =
        Instant.ofEpochMilli(epochMillis)
            .truncatedTo(java.time.temporal.ChronoUnit.SECONDS)
            .toString()

    fun parseOrNull(iso: String?): Long? {
        val trimmed = iso?.trim().orEmpty()
        if (trimmed.isEmpty()) return null
        return runCatching { OffsetDateTime.parse(trimmed).toInstant().toEpochMilli() }
            .recoverCatching { Instant.parse(trimmed).toEpochMilli() }
            .getOrNull()
    }

    fun parseOrZero(iso: String?): Long = parseOrNull(iso) ?: 0L
}
