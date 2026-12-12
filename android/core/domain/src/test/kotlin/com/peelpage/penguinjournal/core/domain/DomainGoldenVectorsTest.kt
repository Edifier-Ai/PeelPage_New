package com.peelpage.penguinjournal.core.domain

import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.economy.EconomyRules
import com.peelpage.penguinjournal.core.domain.economy.JournalRewardInput
import com.peelpage.penguinjournal.core.domain.economy.RewardCalculator
import com.peelpage.penguinjournal.core.domain.items.ItemPricing
import com.peelpage.penguinjournal.core.domain.items.RewardRules
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.BoneTransform
import com.peelpage.penguinjournal.core.domain.penguin.IsoTimestamps
import com.peelpage.penguinjournal.core.domain.penguin.PenguinBoneID
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.penguin.RigPose
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonFK
import com.peelpage.penguinjournal.core.domain.policy.FontPolicy
import com.peelpage.penguinjournal.core.domain.policy.PaperPolicy
import com.peelpage.penguinjournal.core.domain.policy.PhotoPolicy
import com.peelpage.penguinjournal.core.domain.policy.PromptPolicy
import com.peelpage.penguinjournal.core.domain.pricing.DualPrice
import com.peelpage.penguinjournal.core.domain.pricing.PackPrice
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.progress.QuestCatalog
import com.peelpage.penguinjournal.core.domain.progress.StreakCalculator
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.WorldAtmosphere
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.BeforeClass
import org.junit.Test
import java.io.File
import java.time.Instant
import java.util.TimeZone

@Serializable
private data class DomainGoldenSuite(
    val schemaVersion: Int,
    val rewards: List<RewardVector>,
    val dualPrice: List<DualPriceVector>,
    val itemPricing: List<ItemPricingVector>,
    val rewardRules: List<RewardRuleVector>,
    val streaks: List<StreakVector>,
    val dailyQuests: List<DailyQuestVector>,
    val gacha: List<GachaVector>,
    val penguinLeveling: List<LevelingVector>,
    val penguinCare: List<CareVector>,
    val worldAtmosphere: List<AtmosphereVector>,
    val adventures: List<AdventureVector>,
    val policies: List<PolicyVector>,
    val canvas: List<CanvasVector>,
    val skeletonFK: List<SkeletonFKVector>
)

@Serializable
private data class RewardVector(val name: String, val input: RewardInputDto, val expected: RewardExpectedDto)

@Serializable
private data class RewardInputDto(
    val dateKey: String,
    val entryID: String,
    val journalsRewardedToday: Int,
    val fishEarnedFromJournalsToday: Int,
    val alreadyClaimedForThisEntry: Boolean,
    val streakDays: Int,
    val streakBonusAlreadyGranted: Boolean,
    val isPro: Boolean
)

@Serializable
private data class RewardGrantDto(
    val delta: Int,
    val reasonType: String,
    val idempotencyKey: String,
    val refID: String
)

@Serializable
private data class RewardExpectedDto(val totalFish: Int, val grants: List<RewardGrantDto>)

@Serializable
private data class PackPriceDto(
    val regularPriceFish: Int,
    val proPriceFish: Int,
    val isProExclusive: Boolean,
    val isAvailable: Boolean = true
)

@Serializable
private data class DualPriceExpectedDto(
    val status: String,
    val finalPrice: Int,
    val acquiredVia: String,
    val block: String? = null,
    val canPurchase: Boolean
)

@Serializable
private data class DualPriceVector(
    val name: String,
    val pack: PackPriceDto,
    val isPro: Boolean,
    val balance: Int,
    val alreadyOwned: Boolean,
    val expected: DualPriceExpectedDto
)

@Serializable
private data class ShopItemDto(
    val id: String,
    val kind: String,
    val regularPriceFish: Int,
    val proPriceFish: Int,
    val salePriceFish: Int? = null,
    val saleUntilIso: String? = null,
    val isProExclusive: Boolean = false,
    val isAvailable: Boolean = true,
    val stackable: Boolean = false,
    val maxOwned: Int? = null
)

@Serializable
private data class ItemPricingExpectedDto(
    val status: String,
    val unitPrice: Int,
    val totalPrice: Int,
    val acquiredVia: String,
    val block: String? = null,
    val canPurchase: Boolean
)

@Serializable
private data class ItemPricingVector(
    val name: String,
    val item: ShopItemDto,
    val quantity: Int,
    val isPro: Boolean,
    val balance: Int,
    val currentOwned: Int,
    val nowIso: String,
    val expected: ItemPricingExpectedDto
)

@Serializable
private data class RewardRuleVector(
    val name: String,
    val reason: String,
    val refID: String,
    val earnedTodayForReason: Int,
    val alreadyClaimed: Boolean,
    val expectedDelta: Int? = null,
    val expectedIdempotencyKey: String? = null
)

@Serializable
private data class StreakVector(
    val name: String,
    val entryDates: List<String>,
    val frozenDates: List<String>,
    val availableFreezes: Int,
    val today: String,
    val expectedStreakDays: Int,
    val expectedNewlyFrozen: List<String>
)

@Serializable
private data class DailyQuestVector(val dateKey: String, val expectedIDs: List<String>)

@Serializable
private data class GachaVector(
    val name: String,
    val seed: ULong,
    val ownedIDs: List<String>,
    val expectedPrizeID: String,
    val expectedRarity: String,
    val expectedRewardShopItemID: String,
    val expectedIsDuplicate: Boolean,
    val expectedRefundFish: Int
)

@Serializable
private data class LevelingVector(
    val xp: Int,
    val expectedLevel: Int,
    val expectedStage: String,
    val expectedCurrentInLevel: Int,
    val expectedNeededForNext: Int,
    val expectedRemainingXP: Int,
    val expectedIsCloseToLevelUp: Boolean
)

@Serializable
private data class CareVector(
    val name: String,
    val hunger: Int,
    val elapsedHours: Int,
    val storedMood: String,
    val daysAway: Int,
    val expectedDecayedHunger: Int,
    val expectedTier: String,
    val expectedPetXP: Int,
    val expectedEffectiveMood: String,
    val expectedReturnGift: Boolean
)

@Serializable
private data class AtmosphereVector(
    val utcIso: String,
    val moodStickerID: String? = null,
    val expectedPhase: String,
    val expectedWeather: String
)

@Serializable
private data class AdventureVector(
    val landmarkID: String,
    val isPro: Boolean,
    val seed: ULong,
    val expectedDurationSeconds: Double,
    val expectedRewardFish: Int
)

@Serializable
private data class PolicyVector(
    val kind: String,
    val existingPhotoCount: Int? = null,
    val index: Int? = null,
    val themeID: String? = null,
    val fontID: String? = null,
    val isPro: Boolean,
    val expectedAllowed: Boolean? = null,
    val expectedLocked: Boolean? = null
)

@Serializable
private data class CanvasFirstExpectedDto(
    val x: Double,
    val y: Double,
    val widthRatio: Double,
    val fontSize: Double? = null,
    val isPreviewLocked: Boolean? = null
)

@Serializable
private data class CanvasVector(
    val name: String,
    val mode: String,
    val rawJSON: String,
    val expectedVersion: Int,
    val expectedReferenceWidth: Double,
    val expectedItemCount: Int,
    val expectedFirst: CanvasFirstExpectedDto? = null
)

@Serializable
private data class BoneOverrideDto(
    val dx: Double = 0.0,
    val dy: Double = 0.0,
    val rotationDeg: Double = 0.0,
    val scaleX: Double = 1.0,
    val scaleY: Double = 1.0
)

@Serializable
private data class BoneCheckDto(
    val bone: String,
    val x: Double,
    val y: Double,
    val rotationDeg: Double
)

@Serializable
private data class SkeletonFKVector(
    val name: String,
    val overrides: Map<String, BoneOverrideDto>,
    val checks: List<BoneCheckDto>
)

class DomainGoldenVectorsTest {
    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        private lateinit var suite: DomainGoldenSuite

        @JvmStatic
        @BeforeClass
        fun loadGoldenSuite() {
            var dir: File? = File(System.getProperty("user.dir") ?: ".").canonicalFile
            var goldenFile: File? = null
            while (dir != null) {
                val candidate = File(dir, "shared/tests/domain-golden.json")
                if (candidate.isFile) {
                    goldenFile = candidate
                    break
                }
                dir = dir.parentFile
            }
            val file = requireNotNull(goldenFile) {
                "Could not locate shared/tests/domain-golden.json from ${System.getProperty("user.dir")}"
            }
            suite = json.decodeFromString<DomainGoldenSuite>(file.readText(Charsets.UTF_8))
            assertEquals(1, suite.schemaVersion)
        }
    }

    @Test
    fun verifyRewardGoldenVectors() {
        val rules = EconomyRules.p0Default
        for (v in suite.rewards) {
            val decision = RewardCalculator.decide(
                rules,
                JournalRewardInput(
                    dateKey = v.input.dateKey,
                    entryID = v.input.entryID,
                    journalsRewardedToday = v.input.journalsRewardedToday,
                    fishEarnedFromJournalsToday = v.input.fishEarnedFromJournalsToday,
                    alreadyClaimedForThisEntry = v.input.alreadyClaimedForThisEntry,
                    streakDays = v.input.streakDays,
                    streakBonusAlreadyGranted = v.input.streakBonusAlreadyGranted,
                    isPro = v.input.isPro
                )
            )
            assertEquals("rewards[${v.name}].totalFish", v.expected.totalFish, decision.totalFish)
            assertEquals("rewards[${v.name}].grants.size", v.expected.grants.size, decision.grants.size)
            for (i in v.expected.grants.indices) {
                val exp = v.expected.grants[i]
                val act = decision.grants[i]
                assertEquals("rewards[${v.name}].grants[$i].delta", exp.delta, act.delta)
                assertEquals("rewards[${v.name}].grants[$i].reasonType", exp.reasonType, act.reasonType)
                assertEquals("rewards[${v.name}].grants[$i].idempotencyKey", exp.idempotencyKey, act.idempotencyKey)
                assertEquals("rewards[${v.name}].grants[$i].refID", exp.refID, act.refID)
            }
        }
    }

    @Test
    fun verifyDualPriceGoldenVectors() {
        for (v in suite.dualPrice) {
            val pack = PackPrice(
                regularPriceFish = v.pack.regularPriceFish,
                proPriceFish = v.pack.proPriceFish,
                isProExclusive = v.pack.isProExclusive,
                isAvailable = v.pack.isAvailable
            )
            val quote = DualPrice.quote(pack, v.isPro, v.balance, v.alreadyOwned)
            assertEquals("dualPrice[${v.name}].status", v.expected.status, quote.status)
            assertEquals("dualPrice[${v.name}].finalPrice", v.expected.finalPrice, quote.finalPrice)
            assertEquals("dualPrice[${v.name}].acquiredVia", v.expected.acquiredVia, quote.acquiredVia)
            assertEquals("dualPrice[${v.name}].block", v.expected.block, quote.block?.rawValue)
            assertEquals("dualPrice[${v.name}].canPurchase", v.expected.canPurchase, quote.canPurchase)
        }
    }

    @Test
    fun verifyItemPricingGoldenVectors() {
        for (v in suite.itemPricing) {
            val kind = ShopItemKind.entries.first { it.rawValue == v.item.kind }
            val item = ShopItem(
                id = v.item.id,
                kind = kind,
                regularPriceFish = v.item.regularPriceFish,
                proPriceFish = v.item.proPriceFish,
                salePriceFish = v.item.salePriceFish,
                saleUntilIso = v.item.saleUntilIso,
                isProExclusive = v.item.isProExclusive,
                isAvailable = v.item.isAvailable,
                stackable = v.item.stackable,
                maxOwned = v.item.maxOwned
            )
            val nowMs = Instant.parse(v.nowIso).toEpochMilli()
            val quote = ItemPricing.quote(
                item = item,
                quantity = v.quantity,
                isPro = v.isPro,
                balance = v.balance,
                currentOwned = v.currentOwned,
                nowEpochMillis = nowMs
            )
            assertEquals("itemPricing[${v.name}].status", v.expected.status, quote.status)
            assertEquals("itemPricing[${v.name}].unitPrice", v.expected.unitPrice, quote.unitPrice)
            assertEquals("itemPricing[${v.name}].totalPrice", v.expected.totalPrice, quote.totalPrice)
            assertEquals("itemPricing[${v.name}].acquiredVia", v.expected.acquiredVia, quote.acquiredVia)
            assertEquals("itemPricing[${v.name}].block", v.expected.block, quote.block?.rawValue)
            assertEquals("itemPricing[${v.name}].canPurchase", v.expected.canPurchase, quote.canPurchase)
        }
    }

    @Test
    fun verifyRewardRulesGoldenVectors() {
        val rules = RewardRules.p0Default
        for (v in suite.rewardRules) {
            val grant = rules.decide(v.reason, v.refID, v.earnedTodayForReason, v.alreadyClaimed)
            if (v.expectedDelta == null) {
                assertNull("rewardRules[${v.name}] expected null", grant)
            } else {
                assertNotNull("rewardRules[${v.name}] expected grant", grant)
                assertEquals("rewardRules[${v.name}].delta", v.expectedDelta, grant?.delta)
                assertEquals("rewardRules[${v.name}].key", v.expectedIdempotencyKey, grant?.idempotencyKey)
            }
        }
    }

    @Test
    fun verifyStreakAndQuestGoldenVectors() {
        for (v in suite.streaks) {
            val eval = StreakCalculator.evaluate(
                entryDates = v.entryDates.toSet(),
                frozenDates = v.frozenDates.toSet(),
                availableFreezes = v.availableFreezes,
                today = v.today
            )
            assertEquals("streaks[${v.name}].streakDays", v.expectedStreakDays, eval.streakDays)
            assertEquals("streaks[${v.name}].newlyFrozen", v.expectedNewlyFrozen.toSet(), eval.newlyFrozenDates)
        }

        for (v in suite.dailyQuests) {
            val ids = QuestCatalog.dailyQuests(v.dateKey).map { it.id }
            assertEquals("dailyQuests[${v.dateKey}]", v.expectedIDs, ids)
        }
    }

    @Test
    fun verifyGachaGoldenVectors() {
        for (v in suite.gacha) {
            val result = GachaEngine.draw(ownedIDs = v.ownedIDs.toSet(), seed = v.seed)
            assertNotNull("gacha[${v.name}] expected draw result", result)
            val draw = result!!
            assertEquals("gacha[${v.name}].prize.id", v.expectedPrizeID, draw.prize.id)
            assertEquals("gacha[${v.name}].rarity", v.expectedRarity, draw.prize.rarity.rawValue)
            assertEquals(
                "gacha[${v.name}].rewardShopItemID",
                v.expectedRewardShopItemID,
                draw.prize.resolvedRewardShopItemID
            )
            assertEquals("gacha[${v.name}].isDuplicate", v.expectedIsDuplicate, draw.isDuplicate)
            assertEquals("gacha[${v.name}].refundFish", v.expectedRefundFish, draw.refundFish)
        }
    }

    @Test
    fun verifyPenguinLevelingAndCareGoldenVectors() {
        for (v in suite.penguinLeveling) {
            val p = PenguinLeveling.progress(v.xp)
            assertEquals("leveling[${v.xp}].level", v.expectedLevel, p.level)
            assertEquals("leveling[${v.xp}].stage", v.expectedStage, p.stage.rawValue)
            assertEquals("leveling[${v.xp}].currentInLevel", v.expectedCurrentInLevel, p.currentInLevel)
            assertEquals("leveling[${v.xp}].neededForNext", v.expectedNeededForNext, p.neededForNext)
            assertEquals("leveling[${v.xp}].remainingXP", v.expectedRemainingXP, p.remainingXP)
            assertEquals("leveling[${v.xp}].isCloseToLevelUp", v.expectedIsCloseToLevelUp, p.isCloseToLevelUp)
        }

        val anchorNow = 1_700_000_000_000L
        for (v in suite.penguinCare) {
            val updatedAt = anchorNow - v.elapsedHours.toLong() * 3_600_000L
            val decayed = PenguinCare.decayedHunger(v.hunger, updatedAt, anchorNow)
            assertEquals("care[${v.name}].decayedHunger", v.expectedDecayedHunger, decayed)
            assertEquals("care[${v.name}].tier", v.expectedTier, PenguinCare.fullnessTier(decayed).rawValue)
            assertEquals("care[${v.name}].petXP", v.expectedPetXP, PenguinCare.petAffectionXP(decayed))

            val state = PenguinState(
                hunger = v.hunger,
                hungerUpdatedAt = IsoTimestamps.format(updatedAt),
                mood = v.storedMood
            )
            assertEquals(
                "care[${v.name}].effectiveMood",
                v.expectedEffectiveMood,
                PenguinCare.effectiveMood(state, anchorNow).rawValue
            )
            val lastOpened = anchorNow - v.daysAway.toLong() * 86_400_000L
            assertEquals(
                "care[${v.name}].returnGift",
                v.expectedReturnGift,
                PenguinCare.shouldOfferReturnGift(lastOpened, anchorNow)
            )
        }
    }

    @Test
    fun verifyWorldAdventurePolicyCanvasAndSkeletonGoldenVectors() {
        val utc = TimeZone.getTimeZone("UTC")
        for (v in suite.worldAtmosphere) {
            val epochMs = Instant.parse(v.utcIso).toEpochMilli()
            val atm = WorldAtmosphere.evaluate(epochMs, v.moodStickerID, utc)
            assertEquals("worldAtmosphere[${v.utcIso}].phase", v.expectedPhase, atm.dayPhase.rawValue)
            assertEquals("worldAtmosphere[${v.utcIso}].weather", v.expectedWeather, atm.weather.rawValue)
        }

        for (v in suite.adventures) {
            val lm = requireNotNull(AdventureCatalog.landmark(v.landmarkID))
            assertEquals(
                "adventure[${v.landmarkID}].duration",
                v.expectedDurationSeconds,
                AdventureEngine.effectiveDurationSeconds(lm, v.isPro),
                1e-6
            )
            assertEquals(
                "adventure[${v.landmarkID}].rewardFish",
                v.expectedRewardFish,
                AdventureEngine.rewardFishRange(v.seed, v.isPro)
            )
        }

        for (v in suite.policies) {
            when (v.kind) {
                "photo" -> assertEquals(
                    v.expectedAllowed,
                    PhotoPolicy.canAddPhoto(requireNotNull(v.existingPhotoCount), v.isPro)
                )
                "prompt" -> assertEquals(
                    v.expectedLocked,
                    PromptPolicy.isLocked(requireNotNull(v.index), v.isPro)
                )
                "paper" -> assertEquals(
                    v.expectedLocked,
                    PaperPolicy.isLocked(requireNotNull(v.themeID), v.isPro)
                )
                "font" -> assertEquals(
                    v.expectedLocked,
                    FontPolicy.isLocked(requireNotNull(v.fontID), v.isPro)
                )
                else -> error("Unknown policy vector kind: ${v.kind}")
            }
        }

        for (v in suite.canvas) {
            val doc = if (v.mode == "longStrip") {
                CanvasDocument.decodeLongStrip(v.rawJSON)
            } else {
                CanvasDocument.decodeJSON(v.rawJSON)
            }
            assertEquals("canvas[${v.name}].version", v.expectedVersion, doc.version)
            assertEquals("canvas[${v.name}].refWidth", v.expectedReferenceWidth, doc.canvasReferenceWidth, 1e-6)
            assertEquals("canvas[${v.name}].itemCount", v.expectedItemCount, doc.items.size)
            val expFirst = v.expectedFirst
            if (expFirst != null) {
                val item = doc.items.first()
                assertEquals("canvas[${v.name}].x", expFirst.x, item.x, 1e-6)
                assertEquals("canvas[${v.name}].y", expFirst.y, item.y, 1e-6)
                assertEquals("canvas[${v.name}].widthRatio", expFirst.widthRatio, item.widthRatio, 1e-6)
                if (expFirst.fontSize == null) {
                    assertNull("canvas[${v.name}].fontSize", item.fontSize)
                } else {
                    assertEquals("canvas[${v.name}].fontSize", expFirst.fontSize, item.fontSize ?: -1.0, 1e-6)
                }
                assertEquals("canvas[${v.name}].isPreviewLocked", expFirst.isPreviewLocked, item.isPreviewLocked)
            }
        }

        val boneByRaw = PenguinBoneID.entries.associateBy { it.rawValue }
        for (v in suite.skeletonFK) {
            val overrides = v.overrides.map { (raw, dto) ->
                boneByRaw.getValue(raw) to BoneTransform(dto.dx, dto.dy, dto.rotationDeg, dto.scaleX, dto.scaleY)
            }.toMap()
            val world = SkeletonFK.evaluateWorldTransforms(RigPose(bones = overrides))
            for (chk in v.checks) {
                val wt = world.getValue(boneByRaw.getValue(chk.bone))
                assertEquals("skeletonFK[${v.name}].${chk.bone}.x", chk.x, wt.x, 1e-5)
                assertEquals("skeletonFK[${v.name}].${chk.bone}.y", chk.y, wt.y, 1e-5)
                assertEquals("skeletonFK[${v.name}].${chk.bone}.rot", chk.rotationDeg, wt.rotationDeg, 1e-5)
            }
        }
    }
}
