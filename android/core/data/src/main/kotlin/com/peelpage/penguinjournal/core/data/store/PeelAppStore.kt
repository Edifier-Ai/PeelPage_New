package com.peelpage.penguinjournal.core.data.store

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import com.peelpage.penguinjournal.core.data.backup.PrivateCloudBackupManager
import com.peelpage.penguinjournal.core.data.catalog.CatalogLoader
import com.peelpage.penguinjournal.core.data.db.CommerceDatabase
import com.peelpage.penguinjournal.core.data.db.CommerceProfileEntity
import com.peelpage.penguinjournal.core.data.db.FishLedgerEntity
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalDatabase
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.JournalFolderEntity
import com.peelpage.penguinjournal.core.data.db.OwnedItemEntity
import com.peelpage.penguinjournal.core.data.db.OwnedPackEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.data.security.PinHashUtil
import com.peelpage.penguinjournal.core.data.supabase.AnnouncementLetter
import com.peelpage.penguinjournal.core.data.supabase.ClaimAnnouncementGiftRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.ClaimEventTierRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.FriendsSnapshot
import com.peelpage.penguinjournal.core.data.supabase.GachaPullRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.ItemPurchaseRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.PackPurchaseRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.ProMonthlyPerksRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.ProReceiptVerificationResult
import com.peelpage.penguinjournal.core.data.supabase.RemoteClientOpsConfig
import com.peelpage.penguinjournal.core.data.supabase.RemoteConfigBundle
import com.peelpage.penguinjournal.core.data.supabase.RemotePaywallConfig
import com.peelpage.penguinjournal.core.data.supabase.RemoteConfigCache
import com.peelpage.penguinjournal.core.data.supabase.RemoteSeasonalEventSnapshot
import com.peelpage.penguinjournal.core.data.supabase.RemoteTemplateDto
import com.peelpage.penguinjournal.core.data.supabase.SupabaseRemoteClient
import com.peelpage.penguinjournal.core.data.widget.WidgetDayMood
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshot
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshotStore
import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.economy.EconomyRules
import com.peelpage.penguinjournal.core.domain.economy.FishGrant
import com.peelpage.penguinjournal.core.domain.economy.JournalEntryKind
import com.peelpage.penguinjournal.core.domain.economy.JournalRewardInput
import com.peelpage.penguinjournal.core.domain.economy.RewardCalculator
import com.peelpage.penguinjournal.core.domain.items.ItemPricing
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseQuote
import com.peelpage.penguinjournal.core.domain.items.RewardRule
import com.peelpage.penguinjournal.core.domain.items.RewardRules
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.IsoTimestamps
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAdventureState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFoodMetadata
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLevelProgress
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitSlot
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.policy.DisplayCode
import com.peelpage.penguinjournal.core.domain.policy.JournalContentPolicy
import com.peelpage.penguinjournal.core.domain.policy.MoodStickerPolicy
import com.peelpage.penguinjournal.core.domain.pricing.DualPrice
import com.peelpage.penguinjournal.core.domain.pricing.ProMembershipPolicy
import com.peelpage.penguinjournal.core.domain.pricing.ProMembershipStatus
import com.peelpage.penguinjournal.core.domain.pricing.ProPerks
import com.peelpage.penguinjournal.core.domain.pricing.PurchaseQuote
import com.peelpage.penguinjournal.core.domain.progress.AchievementDefinition
import com.peelpage.penguinjournal.core.domain.progress.AchievementMetric
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestDefinition
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestKind
import com.peelpage.penguinjournal.core.domain.progress.GachaDrawResult
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.progress.GachaPoolEntry
import com.peelpage.penguinjournal.core.domain.progress.GachaRarity
import com.peelpage.penguinjournal.core.domain.progress.QuestCatalog
import com.peelpage.penguinjournal.core.domain.progress.StreakCalculator
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.RoomBundleMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomDecorMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomLayoutHelper
import com.peelpage.penguinjournal.core.domain.world.RoomSlot
import com.peelpage.penguinjournal.core.domain.world.SeasonalEvent
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventEngine
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventProgress
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File
import java.io.FileOutputStream
import java.time.Instant
import java.time.ZoneId
import java.util.Locale
import java.util.UUID
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.random.Random

@Serializable
data class CustomStickerEntry(
    val id: String,
    val uri: String,
    val createdAtEpochMillis: Long
)

@Serializable
data class CollageComboEntry(
    val id: String,
    val name: String,
    val items: List<CanvasItem>,
    val createdAtEpochMillis: Long
)

data class PetFeedbackResult(
    val gainedXP: Int,
    val countToday: Int,
    val maxDaily: Int,
    val isEnergized: Boolean,
    val capReached: Boolean
)

data class FeedFeedbackResult(
    val itemTitle: String,
    val hungerBefore: Int,
    val hungerAfter: Int,
    val affectionGain: Int,
    val lineKey: String,
    val leveledUpTo: Int?
)

data class SaveEntryResult(
    val totalFishEarned: Int,
    val streakBonusEarned: Int,
    val energizedBonusEarned: Int,
    val shortEntryTopUpHint: Int = 0,
    val claimableRewardCount: Int = 0
)

data class QuickCheckInResult(
    val moodIds: List<String>,
    val fishEarned: Int,
    val createdEntryId: String?
)

data class PeelAppState(
    val isInitialized: Boolean = false,
    val isRemoteConfigured: Boolean = false,
    val shopError: String? = null,
    val profile: CommerceProfileEntity = CommerceProfileEntity(
        revenuecatAppUserId = "local",
        displayCode = "PG-PEEL21"
    ),
    val isPro: Boolean = false,
    val proProductId: String? = null,
    val proAutoRenewing: Boolean = false,
    val proLastExpiredAtEpochMillis: Long? = null,
    val fishBalance: Int = 50,
    val languageCode: String = "en",
    val economyRules: EconomyRules = EconomyRules.p0Default,
    val rewardRules: RewardRules = RewardRules.p0Default,
    val paywallConfig: RemotePaywallConfig = RemotePaywallConfig(),
    val clientOpsConfig: RemoteClientOpsConfig = RemoteClientOpsConfig(),
    val penguinState: PenguinState = PenguinState(),
    val effectiveHunger: Int = 70,
    val fullnessTier: PenguinFullnessTier = PenguinFullnessTier.COZY,
    val levelProgress: PenguinLevelProgress = PenguinLeveling.progress(0),
    val catalogPacks: List<StickerPack> = emptyList(),
    val shopItems: List<ShopItem> = emptyList(),
    val templates: List<JournalTemplate> = JournalTemplate.bundledPresets,
    val ownedPackIds: Set<String> = emptySet(),
    val ownedStickerKeys: Set<String> = emptySet(),
    val ownedItemQuantities: Map<String, Int> = emptyMap(),
    val gachaOwnedIds: Set<String> = emptySet(),
    val gachaConsecutiveDuplicates: Int = 0,
    val day1GuideDismissed: Boolean = false,
    val cloudSyncNudgeDismissed: Boolean = false,
    val starterPackClaimed: Boolean = false,
    val ledger: List<FishLedgerEntity> = emptyList(),
    val folders: List<JournalFolderEntity> = emptyList(),
    val entries: List<JournalEntryEntity> = emptyList(),
    val attachmentsByEntry: Map<String, List<JournalAttachmentEntity>> = emptyMap(),
    val jarRecords: List<StickerJarRecordEntity> = emptyList(),
    val streakDays: Int = 0,
    val frozenDates: Set<String> = emptySet(),
    val dailyQuests: List<DailyQuestDefinition> = emptyList(),
    val achievements: List<AchievementDefinition> = QuestCatalog.achievements,
    val claimedDailyQuestIdsToday: Set<String> = emptySet(),
    val claimedAchievementIds: Set<String> = emptySet(),
    val claimedProPerkMonths: Set<String> = emptySet(),
    val claimedMoodJarMonths: Set<String> = emptySet(),
    val caredPenguinToday: Boolean = false,
    val unclaimedLevelUpGifts: List<Int> = emptyList(),
    val pendingReturnLetterDays: Int? = null,
    val seasonalEvent: SeasonalEvent = SeasonalEventEngine.defaultActiveEvent(System.currentTimeMillis()),
    val seasonalProgress: SeasonalEventProgress = SeasonalEventProgress("evt_aurora_lantern_s1"),
    val mailboxLetters: List<AnnouncementLetter> = emptyList(),
    val friendsSnapshot: FriendsSnapshot = FriendsSnapshot(),
    val customStickers: List<CustomStickerEntry> = emptyList(),
    val collageCombos: List<CollageComboEntry> = emptyList(),
    val cloudSyncEnabled: Boolean = false,
    val cloudSyncError: String? = null,
    val isLockEnabled: Boolean = false,
    val isBiometricEnabled: Boolean = false,
    val pinLength: Int = 4,
    val isLocked: Boolean = false,
    val isPrivacyShieldActive: Boolean = false,
    val remindersEnabled: Boolean = false,
    val reminderHour: Int = 20,
    val reminderMinute: Int = 0,
    val adventureReminderEnabled: Boolean = true,
    val analyticsOptOut: Boolean = false,
    val penguinNoteAiEnabled: Boolean = false,
    val isAiSupportedOnDevice: Boolean = false
) {
    val needsOnboarding: Boolean
        get() = isInitialized && penguinState.adoptedAt == null

    val penguinDisplayName: String
        get() = penguinState.name.ifBlank { "Pip" }

    val recordedEntries: List<JournalEntryEntity>
        get() = entries.filter { it.isRecorded(attachmentsByEntry[it.id]?.size ?: 0) }

    val standaloneJarDrops: List<StickerJarRecordEntity>
        get() = jarRecords.filter { it.entryId == null }

    val hasUnreadMail: Boolean
        get() = mailboxLetters.any { !it.isRead || ((it.giftFish > 0 || !it.giftItemID.isNullOrBlank()) && !it.giftClaimed) }

    val hasReadyAdventure: Boolean
        get() = penguinState.adventure?.let { AdventureEngine.isReadyToClaim(it, System.currentTimeMillis()) } == true

    val proMembership: ProMembershipStatus
        get() = ProMembershipPolicy.evaluate(
            isProFlag = profile.isProFlag,
            proSource = profile.proSource,
            proProductId = proProductId,
            expiresAtEpochMillis = profile.proExpiresAtEpochMillis,
            lastExpiredAtEpochMillis = proLastExpiredAtEpochMillis,
            isAutoRenewing = proAutoRenewing,
            nowEpochMillis = System.currentTimeMillis()
        )

    val dailyJournalFishRemaining: Int
        get() {
            val todayKey = DateKeys.day(System.currentTimeMillis())
            val earned = ledger
                .filter { it.reasonType == RewardCalculator.JOURNAL_REASON && it.refID == "day:$todayKey" }
                .sumOf { max(0, it.delta) }
            return max(0, economyRules.effectiveDailyCap(isPro) - earned)
        }
}

class PeelAppStore(
    private val context: Context,
    val journalDatabase: JournalDatabase = JournalDatabase.build(context),
    val commerceDatabase: CommerceDatabase = CommerceDatabase.build(context),
    val remoteClient: SupabaseRemoteClient = SupabaseRemoteClient.fromAssets(context)
) {
    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val journalDao = journalDatabase.journalDao()
    private val commerceDao = commerceDatabase.commerceDao()
    private val backupManager = PrivateCloudBackupManager(appContext)
    private val remoteCache = RemoteConfigCache(appContext)
    private val remoteSync = PeelRemoteSyncCoordinator(commerceDao, remoteClient)
    private val prefs = appContext.getSharedPreferences("peel.app.prefs", Context.MODE_PRIVATE)
    private val ledgerMutex = Mutex()
    private val remoteRefreshMutex = Mutex()
    private var pendingPenguinSaveJob: Job? = null
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    @Volatile
    var economyRules: EconomyRules = EconomyRules.p0Default
        private set

    @Volatile
    var rewardRules: RewardRules = RewardRules.p0Default
        private set

    @Volatile
    var paywallConfig: RemotePaywallConfig = RemotePaywallConfig()
        private set

    @Volatile
    var clientOpsConfig: RemoteClientOpsConfig = RemoteClientOpsConfig()
        private set

    @Volatile
    private var activeQuestPool: List<DailyQuestDefinition> = QuestCatalog.allDailyPool

    @Volatile
    private var activeAchievements: List<AchievementDefinition> = QuestCatalog.achievements

    @Volatile
    private var remoteSeasonalSnapshot: RemoteSeasonalEventSnapshot? = null

    @Volatile
    private var localSubscriptionActive: Boolean = false

    @Volatile
    private var localSubscriptionProductId: String? = null
    @Volatile
    private var localPurchaseToken: String? = null

    @Volatile
    private var cachedLinkedAccountAliases: Set<String> = emptySet()

    private fun resolveAppVersionName(): String =
        runCatching {
            appContext.packageManager.getPackageInfo(appContext.packageName, 0)?.versionName
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: APP_VERSION_NUMBER

    private val initialLockOn: Boolean = isLockEnabledInPrefs()
    private val _state = MutableStateFlow(
        PeelAppState(
            isRemoteConfigured = remoteClient.isConfigured,
            isLockEnabled = initialLockOn,
            isLocked = initialLockOn,
            isBiometricEnabled = prefs.getBoolean(KEY_BIOMETRIC_ON, false),
            pinLength = prefs.getInt(KEY_PIN_LEN, 4).coerceIn(4, 6)
        )
    )
    val state: StateFlow<PeelAppState> = _state.asStateFlow()

    var lockedMemoryRedactionProvider: ((String) -> String)? = null
    var fallbackMemoryProvider: ((String) -> String)? = null
    var analyticsObserver: ((String, Map<String, String>) -> Unit)? = null

    private fun emitAnalytics(eventName: String, props: Map<String, String> = emptyMap()) {
        if (!_state.value.analyticsOptOut) {
            analyticsObserver?.invoke(eventName, props)
        }
    }

    init {
        scope.launch {
            bootstrapAndObserve()
        }
    }

    private suspend fun bootstrapAndObserve() {
        val bundledPacks = CatalogLoader.bundledPacks(appContext)
        val bundledItems = CatalogLoader.bundledItems(appContext)
        val initialPacks = if (remoteClient.isConfigured) {
            CatalogLoader.mergePacks(bundledPacks, remoteCache.loadPacks())
        } else {
            bundledPacks
        }
        val initialItems = if (remoteClient.isConfigured) {
            CatalogLoader.mergeItems(bundledItems, remoteCache.loadItems())
        } else {
            bundledItems
        }
        val initialTemplates = if (remoteClient.isConfigured) {
            remoteCache.loadTemplates()?.takeIf { it.isNotEmpty() } ?: JournalTemplate.bundledPresets
        } else {
            JournalTemplate.bundledPresets
        }
        if (remoteClient.isConfigured) {
            remoteCache.loadConfigBundle()?.let { applyConfigBundleToFields(it) }
            remoteSeasonalSnapshot = remoteCache.loadSeasonalSnapshot()
        }

        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)

        var profile = commerceDao.getProfile()
        val sysLang = resolveInitialLanguage()
        if (profile == null) {
            val cachedRemoteUid = remoteClient.cachedSession()?.userId
            profile = CommerceProfileEntity(
                revenuecatAppUserId = cachedRemoteUid?.ifBlank { null } ?: UUID.randomUUID().toString(),
                displayCode = DisplayCode.make(),
                locale = sysLang,
                fishBalance = 0,
                welcomeGranted = false
            )
            commerceDao.upsertProfile(profile)
        }
        val sanitizedAuthSub = profile.authSub.trim()
            .takeIf { PeelRemoteSyncCoordinator.isAuthenticLinkedSub(it) }
            .orEmpty()
        if (profile.authSub != sanitizedAuthSub) {
            profile = profile.copy(authSub = sanitizedAuthSub)
            commerceDao.upsertProfile(profile)
        }
        remoteClient.hasLinkedIdentity = PeelRemoteSyncCoordinator.isAuthenticLinkedSub(profile.authSub)

        if (!profile.welcomeGranted) {
            val welcomeKey = if (remoteClient.isConfigured) "welcome:local" else "welcome:${profile.revenuecatAppUserId}"
            val welcome = FishGrant(
                delta = max(0, economyRules.welcomeBonusFish),
                reasonType = RewardCalculator.WELCOME_REASON,
                idempotencyKey = welcomeKey,
                refID = "welcome"
            )
            val newBal = profile.fishBalance + welcome.delta
            val inserted = commerceDao.insertLedgerIgnore(
                FishLedgerEntity(
                    idempotencyKey = welcome.idempotencyKey,
                    userId = profile.revenuecatAppUserId,
                    delta = welcome.delta,
                    balanceAfter = newBal,
                    reasonType = welcome.reasonType,
                    refID = welcome.refID,
                    createdAtEpochMillis = now,
                    remoteSynced = true
                )
            )
            profile = profile.copy(
                fishBalance = if (inserted != -1L) newBal else profile.fishBalance,
                welcomeGranted = true
            )
            commerceDao.upsertProfile(profile)
        }

        claimFreePacksInternal(profile.revenuecatAppUserId, initialPacks)
        purgeExpiredSoftDeletedInternal(now)

        val lockOn = prefs.getBoolean(KEY_LOCK_ON, false) && hasPinConfigured()
        val bioOn = prefs.getBoolean(KEY_BIOMETRIC_ON, false)
        val pinLen = prefs.getInt(KEY_PIN_LEN, 4).coerceIn(4, 6)

        _state.update { cur ->
            cur.copy(
                isRemoteConfigured = remoteClient.isConfigured,
                economyRules = economyRules,
                rewardRules = rewardRules,
                paywallConfig = paywallConfig,
                clientOpsConfig = clientOpsConfig,
                catalogPacks = initialPacks,
                shopItems = initialItems,
                templates = initialTemplates,
                languageCode = prefs.getString(KEY_LANGUAGE, profile.locale) ?: sysLang,
                dailyQuests = QuestCatalog.dailyQuests(today, activeQuestPool),
                achievements = activeAchievements.filter { it.isActive },
                gachaOwnedIds = loadStringSet(KEY_GACHA_OWNED),
                gachaConsecutiveDuplicates = max(0, prefs.getInt(KEY_GACHA_PITY, 0)),
                day1GuideDismissed = prefs.getBoolean(KEY_DAY1_GUIDE_DISMISSED, false),
                cloudSyncNudgeDismissed = prefs.getBoolean(KEY_CLOUD_SYNC_NUDGE_DISMISSED, false),
                starterPackClaimed = prefs.getBoolean(scopedPrefKey(KEY_STARTER_PACK_CLAIMED, profile.revenuecatAppUserId), false),
                frozenDates = loadStringSet(KEY_FROZEN_DATES),
                claimedDailyQuestIdsToday = loadStringSet("$KEY_CLAIMED_DAILY_PREFIX$today"),
                claimedAchievementIds = loadStringSet(KEY_CLAIMED_ACHIEVEMENTS),
                claimedProPerkMonths = loadStringSet(KEY_CLAIMED_PRO_MONTHS),
                claimedMoodJarMonths = loadStringSet(KEY_CLAIMED_JAR_MONTHS),
                caredPenguinToday = prefs.getString(KEY_LAST_CARE_DAY, "") == today,
                mailboxLetters = loadInitialMailboxLetters(now),
                friendsSnapshot = FriendsSnapshot(isRemoteConfigured = remoteClient.isConfigured),
                customStickers = loadCustomStickers(),
                collageCombos = loadCollageCombos(),
                cloudSyncEnabled = prefs.getBoolean(KEY_CLOUD_SYNC, false),
                isLockEnabled = lockOn,
                isBiometricEnabled = bioOn,
                pinLength = pinLen,
                isLocked = lockOn,
                remindersEnabled = prefs.getBoolean(KEY_REMINDERS_ON, false),
                reminderHour = prefs.getInt(KEY_REMINDER_HOUR, 20),
                reminderMinute = prefs.getInt(KEY_REMINDER_MINUTE, 0),
                adventureReminderEnabled = prefs.getBoolean(KEY_REMINDER_ADVENTURE, true),
                analyticsOptOut = prefs.getBoolean(KEY_ANALYTICS_OPT_OUT, false),
                penguinNoteAiEnabled = prefs.getBoolean(KEY_AI_NOTE_ON, false)
            )
        }

        if (remoteClient.isConfigured) {
            scope.launch {
                refreshRemote()
            }
        }

        val journalFlow = combine(
            journalDao.observeFolders(),
            journalDao.observeAllEntries(),
            journalDao.observeAllAttachments(),
            journalDao.observeAllJarRecords()
        ) { folders, entries, attachments, jars ->
            JournalBundle(folders, entries, attachments, jars)
        }

        val commerceFlow = combine(
            commerceDao.observeProfile(),
            commerceDao.observeOwnedPacks(),
            commerceDao.observeOwnedItems(),
            commerceDao.observeLedger()
        ) { prof, packs, items, ledger ->
            CommerceBundle(prof, packs, items, ledger)
        }

        combine(journalFlow, commerceFlow) { j, c -> j to c }.collect { (j, c) ->
            val currentNow = System.currentTimeMillis()
            val prof = c.profile ?: profile
            val curUid = prof.revenuecatAppUserId
            val penguin = PenguinState.decodeJSON(prof.penguinStateJSON)
            val decayedHunger = PenguinCare.decayedHunger(
                penguin.clampedHunger,
                penguin.hungerUpdatedEpochMillis,
                currentNow
            )
            val progress = PenguinLeveling.progress(penguin.clampedAffectionXP)
            val isProActive = DualPrice.isProActive(prof.isProFlag, prof.proExpiresAtEpochMillis, currentNow)
            val savedProProductId = prefs.getString(scopedPrefKey(KEY_PRO_PRODUCT_ID, curUid), null)
                ?.trim()?.takeIf { it.isNotEmpty() }
            val savedProAutoRenew = prefs.getBoolean(scopedPrefKey(KEY_PRO_AUTO_RENEWING, curUid), false)
            val savedProLastExpired = prefs.getLong(scopedPrefKey(KEY_PRO_LAST_EXPIRED_AT, curUid), 0L)
                .takeIf { it > 0L }
            val effectiveLastExpired = when {
                isProActive -> null
                prof.proExpiresAtEpochMillis != null && prof.proExpiresAtEpochMillis <= currentNow ->
                    prof.proExpiresAtEpochMillis
                else -> savedProLastExpired
            }
            if (!isProActive && prof.proExpiresAtEpochMillis != null &&
                prof.proExpiresAtEpochMillis <= currentNow &&
                savedProLastExpired != prof.proExpiresAtEpochMillis
            ) {
                prefs.edit()
                    .putLong(scopedPrefKey(KEY_PRO_LAST_EXPIRED_AT, curUid), prof.proExpiresAtEpochMillis)
                    .apply()
            }
            val ownedPackIdSet = c.ownedPacks
                .filter { it.userId.isBlank() || it.userId == curUid }
                .map { it.packID }
                .toSet()
            val currentPacks = _state.value.catalogPacks.ifEmpty { initialPacks }
            val ownedStickerKeySet = buildOwnedStickerKeySet(currentPacks, ownedPackIdSet, isProActive)
            val itemQtyMap = c.ownedItems
                .filter { (it.userId.isBlank() || it.userId == curUid) && it.quantity > 0 }
                .associate { it.itemID to it.quantity }
            val visibleLedger = filterVisibleLedger(c.ledger, curUid)
            val attachMap = j.attachments.groupBy { it.entryId }
            val visibleEntries = j.entries.filter { !it.isDeletedSoft }

            val todayKey = DateKeys.day(currentNow)
            val recordedDates = visibleEntries
                .filter { it.isRecorded(attachMap[it.id]?.size ?: 0) }
                .map { it.entryDateKey }
                .toSet()
            val standaloneDates = j.jars.filter { it.entryId == null }.map { it.dayKey }.toSet()
            val activeDates = recordedDates + standaloneDates
            val freezeCount = itemQtyMap[StreakCalculator.FREEZE_ITEM_ID] ?: 0
            val savedFrozen = loadStringSet(KEY_FROZEN_DATES)
            val streakEval = StreakCalculator.evaluate(activeDates, savedFrozen, freezeCount, todayKey)
            if (streakEval.newlyFrozenDates.isNotEmpty()) {
                saveStringSet(KEY_FROZEN_DATES, streakEval.combinedFrozenDates)
                consumeOwnedItemInternal(curUid, StreakCalculator.FREEZE_ITEM_ID, streakEval.newlyFrozenDates.size)
                if (remoteClient.isConfigured) {
                    syncAppliedFreezesRemoteAsync(curUid, streakEval.newlyFrozenDates)
                }
            }

            val (seasonalEvt, seasonalProg) = resolveSeasonalState(
                nowMillis = currentNow,
                visibleEntries = visibleEntries,
                attachMap = attachMap,
                jars = j.jars
            )

            val lastClaimedGiftLvl = max(
                prefs.getInt(scopedPrefKey(KEY_LAST_CLAIMED_GIFT_LEVEL, curUid), 1),
                prefs.getInt(KEY_LAST_CLAIMED_GIFT_LEVEL, 1)
            )
            val unclaimedLevels = if (penguin.adoptedAt != null && progress.level > lastClaimedGiftLvl) {
                ((lastClaimedGiftLvl + 1)..progress.level).toList()
            } else {
                emptyList()
            }

            val dismissedReturnDay = prefs.getString(KEY_RETURN_DISMISSED_DAY, "")
            val daysAway = PenguinCare.daysSinceLastOpen(penguin.lastOpenedEpochMillis, currentNow)
            val pendingReturn = if (
                penguin.adoptedAt != null &&
                daysAway >= PenguinCare.RETURN_GIFT_DAYS_THRESHOLD &&
                dismissedReturnDay != todayKey
            ) {
                daysAway
            } else {
                null
            }

            _state.update { cur ->
                cur.copy(
                    isInitialized = true,
                    isRemoteConfigured = remoteClient.isConfigured,
                    profile = prof,
                    isPro = isProActive,
                    proProductId = if (isProActive) savedProProductId else null,
                    proAutoRenewing = isProActive && savedProAutoRenew,
                    proLastExpiredAtEpochMillis = effectiveLastExpired,
                    fishBalance = prof.fishBalance,
                    economyRules = economyRules,
                    rewardRules = rewardRules,
                    penguinState = penguin,
                    effectiveHunger = decayedHunger,
                    fullnessTier = PenguinCare.fullnessTier(decayedHunger),
                    levelProgress = progress,
                    ownedPackIds = ownedPackIdSet,
                    ownedStickerKeys = ownedStickerKeySet,
                    ownedItemQuantities = itemQtyMap,
                    ledger = visibleLedger,
                    folders = j.folders,
                    entries = visibleEntries,
                    attachmentsByEntry = attachMap,
                    jarRecords = j.jars,
                    streakDays = streakEval.streakDays,
                    frozenDates = streakEval.combinedFrozenDates,
                    dailyQuests = QuestCatalog.dailyQuests(todayKey, activeQuestPool),
                    achievements = activeAchievements.filter { it.isActive },
                    claimedDailyQuestIdsToday = loadStringSet("$KEY_CLAIMED_DAILY_PREFIX$todayKey"),
                    unclaimedLevelUpGifts = unclaimedLevels,
                    pendingReturnLetterDays = pendingReturn,
                    seasonalEvent = seasonalEvt,
                    seasonalProgress = seasonalProg
                )
            }
            refreshWidgetSnapshotInternal()
        }
    }

    private data class JournalBundle(
        val folders: List<JournalFolderEntity>,
        val entries: List<JournalEntryEntity>,
        val attachments: List<JournalAttachmentEntity>,
        val jars: List<StickerJarRecordEntity>
    )

    private data class CommerceBundle(
        val profile: CommerceProfileEntity?,
        val ownedPacks: List<OwnedPackEntity>,
        val ownedItems: List<OwnedItemEntity>,
        val ledger: List<FishLedgerEntity>
    )

    private fun buildOwnedStickerKeySet(
        packs: List<StickerPack>,
        ownedPackIds: Set<String>,
        isPro: Boolean
    ): Set<String> {
        val keys = HashSet<String>()
        MoodStickerPolicy.freeMoodStickerIDs.forEach { keys += it }
        for (pack in packs) {
            val unlocked = ownedPackIds.contains(pack.id) ||
                (!pack.isProExclusive && pack.regularPriceFish == 0) ||
                (isPro && pack.proPriceFish == 0)
            if (unlocked) {
                pack.items.forEach { keys += it.itemKey }
            }
        }
        val gachaOwned = loadStringSet(KEY_GACHA_OWNED)
        for (prize in GachaEngine.defaultPool) {
            if (gachaOwned.contains(prize.id)) {
                keys += prize.assetKey
            }
        }
        val penguin = _state.value.penguinState
        for (pc in penguin.postcards) {
            val baseId = pc.substringBefore(":")
            AdventureCatalog.landmark(baseId)?.let { keys += it.postcardAssetKey }
        }
        return keys
    }

    private fun computeSeasonalPoints(
        entries: List<JournalEntryEntity>,
        attachMap: Map<String, List<JournalAttachmentEntity>>,
        jars: List<StickerJarRecordEntity>,
        event: SeasonalEvent
    ): Int {
        val recordedInWindow = entries.filter {
            it.isRecorded(attachMap[it.id]?.size ?: 0) &&
                it.createdAtEpochMillis in event.availableFromEpochMillis..event.availableUntilEpochMillis
        }
        val entryDays = recordedInWindow.map { it.entryDateKey }.toSet()
        val standaloneDropDays = jars
            .filter {
                it.entryId == null &&
                    it.createdAtEpochMillis in event.availableFromEpochMillis..event.availableUntilEpochMillis &&
                    !entryDays.contains(it.dayKey)
            }
            .map { it.dayKey }
            .toSet()
        return recordedInWindow.size + standaloneDropDays.size
    }

    private suspend fun claimFreePacksInternal(userId: String, packs: List<StickerPack>) {
        val existing = commerceDao.getOwnedPacksSnapshot().map { it.packID }.toSet()
        for (pack in packs) {
            if (pack.isAvailable && !pack.isProExclusive && pack.regularPriceFish == 0 && !existing.contains(pack.id)) {
                commerceDao.upsertOwnedPack(
                    OwnedPackEntity(
                        userId = userId,
                        packID = pack.id,
                        acquiredVia = "free_claim",
                        paidFish = 0
                    )
                )
            }
        }
    }

    private suspend fun purgeExpiredSoftDeletedInternal(nowMillis: Long) {
        val cutoff = nowMillis - 30L * 86_400_000L
        val expired = journalDao.getExpiredSoftDeleted(cutoff)
        for (e in expired) {
            journalDao.deleteJarRecordsForEntry(e.id)
            journalDao.hardDeleteEntry(e.id)
        }
    }

    fun syncOnForeground() {
        scope.launch {
            val pendingPets = WidgetSnapshotStore.consumePendingWidgetPets(appContext)
            repeat(pendingPets) {
                petPenguinInternal(System.currentTimeMillis())
            }
            val prof = commerceDao.getProfile()
            if (prof != null) {
                val penguin = PenguinState.decodeJSON(prof.penguinStateJSON)
                if (penguin.adoptedAt != null) {
                    val now = System.currentTimeMillis()
                    if (!PenguinCare.shouldOfferReturnGift(penguin.lastOpenedEpochMillis, now)) {
                        updatePenguinState { it.copy(lastOpenedAt = IsoTimestamps.format(now)) }
                    }
                }
            }
            if (remoteClient.isConfigured) {
                refreshRemote()
            }
            refreshWidgetSnapshotInternal()
        }
    }

    suspend fun refreshRemote() = withContext(Dispatchers.IO) {
        if (!remoteClient.isConfigured) return@withContext
        remoteRefreshMutex.withLock {
            _state.update { it.copy(shopError = null) }
            val now = System.currentTimeMillis()
            val today = DateKeys.day(now)
            val session = remoteClient.ensureAuthenticatedSession()

            if (session != null) {
                remoteSync.alignLocalUserWithSession(session.userId)
                if (localSubscriptionActive) {
                    remoteClient.syncClientProStatus(
                        productId = localSubscriptionProductId,
                        purchaseToken = localPurchaseToken
                    )
                }
            }

            remoteClient.fetchRemoteConfigBundle()?.let { bundle ->
                applyConfigBundleToFields(bundle)
                remoteCache.saveConfigBundle(bundle)
                _state.update { cur ->
                    cur.copy(
                        economyRules = economyRules,
                        rewardRules = rewardRules,
                        paywallConfig = paywallConfig,
                        clientOpsConfig = clientOpsConfig,
                        dailyQuests = QuestCatalog.dailyQuests(today, activeQuestPool),
                        achievements = activeAchievements.filter { it.isActive }
                    )
                }
            }

            val bundledPacks = CatalogLoader.bundledPacks(appContext)
            val bundledItems = CatalogLoader.bundledItems(appContext)
            val remotePacks = remoteClient.fetchRemotePacks()
            if (remotePacks != null) {
                remoteCache.savePacks(remotePacks)
            }
            val remoteItems = remoteClient.fetchRemoteShopItems()
            if (!remoteItems.isNullOrEmpty()) {
                remoteCache.saveItems(remoteItems)
            }
            val mergedPacks = CatalogLoader.mergePacks(bundledPacks, remotePacks ?: remoteCache.loadPacks())
            val mergedItems = CatalogLoader.mergeItems(bundledItems, remoteItems ?: remoteCache.loadItems())
            commerceDao.getProfile()?.let { prof ->
                claimFreePacksInternal(prof.revenuecatAppUserId, mergedPacks)
            }
            _state.update { cur ->
                cur.copy(
                    catalogPacks = mergedPacks,
                    shopItems = mergedItems
                )
            }

            remoteClient.fetchRemoteTemplates()?.let { remoteTemplates ->
                val resolvedTemplates = if (remoteTemplates.isEmpty()) {
                    remoteCache.clearTemplates()
                    JournalTemplate.bundledPresets
                } else {
                    val merged = RemoteTemplateDto.mergeWithBundled(JournalTemplate.bundledPresets, remoteTemplates)
                    remoteCache.saveTemplates(merged)
                    merged
                }
                _state.update { it.copy(templates = resolvedTemplates) }
            }

            if (session != null) {
                refreshAuthenticatedRemoteData(sessionUserId = session.userId, mergedItems = mergedItems, now = now)
            }
        }
    }

    private suspend fun refreshAuthenticatedRemoteData(
        sessionUserId: String,
        mergedItems: List<ShopItem>,
        now: Long
    ) {
        remoteClient.fetchActiveSeasonalEvent(now)?.let { snapshot ->
            remoteSeasonalSnapshot = snapshot
            remoteCache.saveSeasonalSnapshot(snapshot)
            val activeEvt = snapshot.activeEvent
            val remoteProg = snapshot.remoteProgress
            if (activeEvt != null && remoteProg != null) {
                val mergedFree = loadIntSet("${KEY_EVENT_FREE_PREFIX}${activeEvt.id}") + remoteProg.claimedFreeTiers.toSet()
                val mergedPro = loadIntSet("${KEY_EVENT_PRO_PREFIX}${activeEvt.id}") + remoteProg.claimedProTiers.toSet()
                saveIntSet("${KEY_EVENT_FREE_PREFIX}${activeEvt.id}", mergedFree)
                saveIntSet("${KEY_EVENT_PRO_PREFIX}${activeEvt.id}", mergedPro)
            }
            val curState = _state.value
            val (evt, prog) = resolveSeasonalState(now, curState.entries, curState.attachmentsByEntry, curState.jarRecords)
            _state.update { it.copy(seasonalEvent = evt, seasonalProgress = prog) }
        }

        val remoteAnnouncements = remoteClient.fetchRemoteAnnouncements()
        if (remoteAnnouncements != null) {
            val remoteClaimed = remoteClient.fetchClaimedAnnouncementIds().orEmpty()
            val localRead = loadStringSet(scopedPrefKey(KEY_MAILBOX_READ_IDS, sessionUserId))
            val localClaimed = loadStringSet(scopedPrefKey(KEY_MAILBOX_CLAIMED_IDS, sessionUserId))
            val letters = remoteSync.buildRemoteMailboxLetters(
                remoteRows = remoteAnnouncements,
                remoteClaimedIds = remoteClaimed,
                localReadIds = localRead,
                localClaimedIds = localClaimed,
                nowEpochMillis = now,
                appVersion = resolveAppVersionName()
            )
            saveMailboxLetters(letters)
            _state.update { it.copy(mailboxLetters = letters) }
        }

        remoteClient.fetchLinkedAccountAliases()?.let { aliases ->
            cachedLinkedAccountAliases = aliases
            saveStringSet(scopedPrefKey(KEY_LINKED_ALIASES, sessionUserId), aliases)
        }

        remoteSync.flushPendingLedger { prizeId ->
            grantLocalGachaPrizeInventory(sessionUserId, prizeId, now, includeStackableFood = true)
        }

        remoteClient.fetchUserProfile(sessionUserId)?.let { remoteProfile ->
            val shouldPushPenguin = remoteSync.applyRemoteProfile(
                remote = remoteProfile,
                hasLocalSubscriptionEntitlement = localSubscriptionActive,
                nowEpochMillis = now
            )
            if (shouldPushPenguin) {
                commerceDao.getProfile()?.penguinStateJSON?.let { stateJson ->
                    remoteClient.savePenguinState(stateJson)
                }
            }
        }

        val remoteOwnedPacks = remoteClient.fetchUserOwnedPacks()
        val remoteOwnedItems = remoteClient.fetchUserOwnedItems()
        remoteSync.applyRemoteInventory(
            userId = sessionUserId,
            packs = remoteOwnedPacks,
            items = remoteOwnedItems,
            shopCatalog = mergedItems,
            nowEpochMillis = now
        ) { discoveredGachaIds ->
            val updatedGacha = loadStringSet(KEY_GACHA_OWNED) + discoveredGachaIds
            saveStringSet(KEY_GACHA_OWNED, updatedGacha)
            _state.update { it.copy(gachaOwnedIds = updatedGacha) }
        }

        remoteClient.fetchUserLedger()?.let { remoteLedger ->
            remoteSync.applyRemoteLedger(sessionUserId, remoteLedger)
        }
    }

    private fun applyConfigBundleToFields(bundle: RemoteConfigBundle) {
        bundle.economyRules?.let { economyRules = it }
        bundle.resolvedRewardRules()?.let { rewardRules = it }
        bundle.questPool?.takeIf { it.isNotEmpty() }?.let { activeQuestPool = it }
        bundle.achievements?.takeIf { it.isNotEmpty() }?.let { activeAchievements = it }
        bundle.paywallConfig?.let { paywallConfig = it }
        bundle.clientOpsConfig?.let { clientOpsConfig = it }
    }

    private fun filterVisibleLedger(allRows: List<FishLedgerEntity>, currentUserId: String): List<FishLedgerEntity> {
        val result = ArrayList<FishLedgerEntity>(allRows.size)
        var seenWelcome = false
        for (row in allRows) {
            if (row.userId.isNotBlank() && currentUserId.isNotBlank() && row.userId != currentUserId) continue
            if (row.reasonType == RewardCalculator.WELCOME_REASON) {
                if (seenWelcome) continue
                seenWelcome = true
            }
            result += row
            if (result.size >= 200) break
        }
        return result
    }

    private fun resolveSeasonalState(
        nowMillis: Long,
        visibleEntries: List<JournalEntryEntity>,
        attachMap: Map<String, List<JournalAttachmentEntity>>,
        jars: List<StickerJarRecordEntity>
    ): Pair<SeasonalEvent, SeasonalEventProgress> {
        val snapshot = remoteSeasonalSnapshot
        if (remoteClient.isConfigured && snapshot != null) {
            val remoteEvt = snapshot.activeEvent
            if (remoteEvt == null) {
                val inactive = inactiveSeasonalPlaceholder()
                return inactive to SeasonalEventProgress(eventID = inactive.id)
            }
            val localUnits = computeSeasonalPoints(visibleEntries, attachMap, jars, remoteEvt)
            val localPoints = localUnits * SeasonalEventEngine.POINTS_PER_JOURNAL_ENTRY
            val remotePoints = snapshot.remoteProgress?.points ?: 0
            val claimedFree = loadIntSet("${KEY_EVENT_FREE_PREFIX}${remoteEvt.id}") +
                snapshot.remoteProgress?.claimedFreeTiers.orEmpty().toSet()
            val claimedPro = loadIntSet("${KEY_EVENT_PRO_PREFIX}${remoteEvt.id}") +
                snapshot.remoteProgress?.claimedProTiers.orEmpty().toSet()
            return remoteEvt to SeasonalEventProgress(
                eventID = remoteEvt.id,
                points = max(remotePoints, localPoints),
                claimedFreeTiers = claimedFree,
                claimedProTiers = claimedPro
            )
        }
        val fallbackEvt = SeasonalEventEngine.defaultActiveEvent(nowMillis)
        val units = computeSeasonalPoints(visibleEntries, attachMap, jars, fallbackEvt)
        return fallbackEvt to SeasonalEventProgress(
            eventID = fallbackEvt.id,
            points = units * SeasonalEventEngine.POINTS_PER_JOURNAL_ENTRY,
            claimedFreeTiers = loadIntSet("${KEY_EVENT_FREE_PREFIX}${fallbackEvt.id}"),
            claimedProTiers = loadIntSet("${KEY_EVENT_PRO_PREFIX}${fallbackEvt.id}")
        )
    }

    private fun inactiveSeasonalPlaceholder(): SeasonalEvent = SeasonalEvent(
        id = "evt_inactive",
        slug = "inactive",
        availableFromEpochMillis = 0L,
        availableUntilEpochMillis = 0L
    )

    private fun syncAppliedFreezesRemoteAsync(userId: String, newlyFrozenDates: Set<String>) {
        scope.launch {
            for (dayKey in newlyFrozenDates) {
                val res = remoteClient.applyStreakFreeze(
                    dayKey = dayKey,
                    idempotencyKey = "freeze:$userId:$dayKey"
                )
                if (res.isSuccess && res.body != null) {
                    runCatching {
                        remoteClient.json.decodeFromString<com.peelpage.penguinjournal.core.data.supabase.StreakFreezeRpcResponseDto>(res.body)
                    }.getOrNull()?.let { dto ->
                        setExactOwnedItemQuantityInternal(userId, StreakCalculator.FREEZE_ITEM_ID, dto.remaining)
                    }
                }
            }
        }
    }

    private fun flushPendingRewardsAsync() {
        if (!remoteClient.isConfigured) return
        scope.launch {
            remoteSync.flushPendingLedger { prizeId ->
                val uid = commerceDao.getProfile()?.revenuecatAppUserId ?: return@flushPendingLedger
                grantLocalGachaPrizeInventory(uid, prizeId, System.currentTimeMillis(), includeStackableFood = true)
            }
        }
    }

    suspend fun adoptPenguin(rawName: String) {
        val now = System.currentTimeMillis()
        val cleanName = rawName.trim().take(24).ifEmpty { "Pip" }
        val prof = commerceDao.getProfile() ?: return
        val current = PenguinState.decodeJSON(prof.penguinStateJSON)
        val nextOutfits = current.outfit.toMutableMap()
        if (nextOutfits[PenguinOutfitSlot.NECK.rawValue].isNullOrBlank()) {
            nextOutfits[PenguinOutfitSlot.NECK.rawValue] = "outfit_neck_sage"
        }
        val adopted = current.copy(
            name = cleanName,
            adoptedAt = IsoTimestamps.format(now),
            hunger = max(current.clampedHunger, PenguinCare.INITIAL_ADOPT_HUNGER),
            hungerUpdatedAt = IsoTimestamps.format(now),
            mood = "happy",
            outfit = nextOutfits,
            lastOpenedAt = IsoTimestamps.format(now)
        )
        commerceDao.upsertOwnedItem(
            OwnedItemEntity(
                userId = prof.revenuecatAppUserId,
                itemID = "outfit_neck_sage",
                quantity = 1,
                updatedAtEpochMillis = now
            )
        )
        val lvl = PenguinLeveling.level(adopted.clampedAffectionXP)
        prefs.edit()
            .putInt(scopedPrefKey(KEY_LAST_CLAIMED_GIFT_LEVEL, prof.revenuecatAppUserId), max(1, lvl))
            .putInt(KEY_LAST_CLAIMED_GIFT_LEVEL, max(1, lvl))
            .apply()
        commerceDao.upsertProfile(prof.copy(penguinStateJSON = adopted.encodeJSON()))
        emitAnalytics("onboarding_adopt", mapOf("is_pro" to _state.value.isPro.toString()))
    }

    suspend fun renamePenguin(rawName: String) {
        val clean = rawName.trim().take(24)
        if (clean.isEmpty()) return
        updatePenguinState { it.copy(name = clean) }
    }

    suspend fun setQuietMode(enabled: Boolean) {
        updatePenguinState { it.copy(quietMode = enabled) }
    }

    suspend fun petPenguin(): PetFeedbackResult = withContext(Dispatchers.IO) {
        petPenguinInternal(System.currentTimeMillis())
    }

    private suspend fun petPenguinInternal(nowMillis: Long): PetFeedbackResult {
        val today = DateKeys.day(nowMillis)
        var result = PetFeedbackResult(0, 0, PenguinCare.MAX_DAILY_PET_AFFECTION, false, true)
        updatePenguinState { state ->
            val currentHunger = PenguinCare.decayedHunger(state.clampedHunger, state.hungerUpdatedEpochMillis, nowMillis)
            val isEnergized = PenguinCare.fullnessTier(currentHunger) == PenguinFullnessTier.ENERGIZED
            val prevCount = if (state.lastPetDay == today) state.clampedPetCountToday else 0
            val nextCount = prevCount + 1
            val gain = if (prevCount < PenguinCare.MAX_DAILY_PET_AFFECTION) {
                PenguinCare.petAffectionXP(currentHunger)
            } else {
                0
            }
            result = PetFeedbackResult(
                gainedXP = gain,
                countToday = min(nextCount, PenguinCare.MAX_DAILY_PET_AFFECTION),
                maxDaily = PenguinCare.MAX_DAILY_PET_AFFECTION,
                isEnergized = isEnergized,
                capReached = gain == 0
            )
            markCaredToday(today)
            state.copy(
                affectionXP = state.clampedAffectionXP + gain,
                hunger = currentHunger,
                hungerUpdatedAt = IsoTimestamps.format(nowMillis),
                petCountToday = nextCount,
                lastPetDay = today,
                mood = if (currentHunger >= PenguinCare.HUNGRY_THRESHOLD) "happy" else state.mood
            )
        }
        if (!result.capReached) {
            emitAnalytics(
                "penguin_interact",
                mapOf(
                    "action" to "pet",
                    "energized" to result.isEnergized.toString(),
                    "penguin_level" to PenguinLeveling.level(_state.value.penguinState.clampedAffectionXP).toString()
                )
            )
        }
        return result
    }

    suspend fun feedDailyFreeTreat(language: String): FeedFeedbackResult = withContext(Dispatchers.IO) {
        val label = if (language.lowercase().startsWith("zh")) "爱心加餐" else "Treat"
        val res = applyFeedingInternal(
            itemTitle = label,
            hungerGain = PenguinCare.FREE_TREAT_HUNGER_GAIN,
            affectionGain = PenguinCare.freeTreatAffectionGain(_state.value.isPro),
            lineKey = "penguin.feed.line.default"
        )
        val lvl = res.leveledUpTo ?: PenguinLeveling.level(_state.value.penguinState.clampedAffectionXP)
        emitAnalytics(
            "penguin_interact",
            mapOf(
                "action" to "feed_free_treat",
                "penguin_level" to lvl.toString()
            )
        )
        res
    }

    suspend fun feedSnackItem(item: ShopItem, language: String): FeedFeedbackResult? = withContext(Dispatchers.IO) {
        val prof = commerceDao.getProfile() ?: return@withContext null
        val owned = commerceDao.getOwnedItem(prof.revenuecatAppUserId, item.id)?.quantity ?: 0
        if (owned <= 0) {
            val quote = ItemPricing.quote(item, 1, _state.value.isPro, prof.fishBalance, 0)
            if (!quote.canPurchase) return@withContext null
            purchaseShopItem(item, 1)
        }
        val afterPurchaseOwned = commerceDao.getOwnedItem(prof.revenuecatAppUserId, item.id)?.quantity ?: 0
        if (afterPurchaseOwned <= 0) return@withContext null
        consumeOwnedItemAndSync(prof.revenuecatAppUserId, item.id, 1, "feed_snack")

        val meta = PenguinFoodMetadata.parse(item.metadataJSON)
        val res = applyFeedingInternal(
            itemTitle = item.title(language),
            hungerGain = meta.hungerGain,
            affectionGain = meta.affectionGain,
            lineKey = meta.lineKey
        )
        val lvl = res.leveledUpTo ?: PenguinLeveling.level(_state.value.penguinState.clampedAffectionXP)
        emitAnalytics(
            "penguin_interact",
            mapOf(
                "action" to "feed_snack",
                "item_id" to item.id,
                "penguin_level" to lvl.toString()
            )
        )
        res
    }

    private suspend fun applyFeedingInternal(
        itemTitle: String,
        hungerGain: Int,
        affectionGain: Int,
        lineKey: String
    ): FeedFeedbackResult {
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        var beforeH = 70
        var afterH = 70
        var levelUpTarget: Int? = null

        updatePenguinState { cur ->
            beforeH = PenguinCare.decayedHunger(cur.clampedHunger, cur.hungerUpdatedEpochMillis, now)
            afterH = min(100, beforeH + hungerGain)
            val prevLvl = PenguinLeveling.level(cur.clampedAffectionXP)
            val nextXp = cur.clampedAffectionXP + affectionGain
            val nextLvl = PenguinLeveling.level(nextXp)
            if (nextLvl > prevLvl) levelUpTarget = nextLvl
            val updatedFedLog = (cur.fedLog + today).distinct().takeLast(60)
            markCaredToday(today)
            cur.copy(
                hunger = afterH,
                hungerUpdatedAt = IsoTimestamps.format(now),
                affectionXP = nextXp,
                mood = "happy",
                fedLog = updatedFedLog,
                legacyMeals = cur.clampedLegacyMeals + 1
            )
        }
        val effectiveLine = if (beforeH >= 100) "penguin.feed.line.full_belly" else lineKey
        return FeedFeedbackResult(
            itemTitle = itemTitle,
            hungerBefore = beforeH,
            hungerAfter = afterH,
            affectionGain = affectionGain,
            lineKey = effectiveLine,
            leveledUpTo = levelUpTarget
        )
    }

    private fun markCaredToday(today: String) {
        prefs.edit().putString(KEY_LAST_CARE_DAY, today).apply()
        _state.update { it.copy(caredPenguinToday = true) }
    }

    suspend fun claimLevelUpGift(level: Int, doubled: Boolean): Int = withContext(Dispatchers.IO) {
        val prof = commerceDao.getProfile() ?: return@withContext 0
        val uid = prof.revenuecatAppUserId
        val scopedKey = scopedPrefKey(KEY_LAST_CLAIMED_GIFT_LEVEL, uid)
        val lastClaimed = max(prefs.getInt(scopedKey, 1), prefs.getInt(KEY_LAST_CLAIMED_GIFT_LEVEL, 1))
        if (level <= lastClaimed) return@withContext 0

        val reason = if (doubled) {
            RewardCalculator.PENGUIN_LEVEL_GIFT_DOUBLE_REASON
        } else {
            RewardCalculator.PENGUIN_LEVEL_GIFT_REASON
        }
        val fallbackAmount = if (doubled) {
            PenguinCare.LEVEL_UP_GIFT_BASE_FISH * 2
        } else {
            PenguinCare.LEVEL_UP_GIFT_BASE_FISH
        }
        val amount = rewardRules[reason]?.amount ?: fallbackAmount
        val idemKey = "level_gift:$uid:$level"

        if (remoteClient.isConfigured) {
            pendingPenguinSaveJob?.cancel()
            remoteClient.savePenguinState(prof.penguinStateJSON)
            val res = remoteClient.claimPenguinLevelGift(
                level = level,
                doubled = doubled,
                idempotencyKey = idemKey
            )
            if (res.isSuccess) {
                val parsed = res.body?.let {
                    runCatching {
                        remoteClient.json.decodeFromString<com.peelpage.penguinjournal.core.data.supabase.RewardRpcResponseDto>(it)
                    }.getOrNull()
                }
                val serverDelta = parsed?.delta ?: amount
                if (parsed?.fishBalance != null) {
                    remoteSync.updateReconciledBalance(parsed.fishBalance)
                }
                if (serverDelta > 0) {
                    applyFishGrantInternal(
                        FishGrant(
                            delta = serverDelta,
                            reasonType = reason,
                            idempotencyKey = idemKey,
                            refID = "lv_$level"
                        ),
                        forceRemoteSynced = true
                    )
                }
                prefs.edit().putInt(scopedKey, level).apply()
                _state.update { cur ->
                    cur.copy(unclaimedLevelUpGifts = cur.unclaimedLevelUpGifts.filter { it > level })
                }
                return@withContext serverDelta
            }
            if (!res.networkFailed) {
                return@withContext 0
            }
        }

        val grant = FishGrant(
            delta = amount,
            reasonType = reason,
            idempotencyKey = idemKey,
            refID = "lv_$level"
        )
        val granted = applyFishGrantInternal(grant)
        if (granted > 0) {
            prefs.edit().putInt(scopedKey, level).apply()
            flushPendingRewardsAsync()
            _state.update { cur ->
                cur.copy(unclaimedLevelUpGifts = cur.unclaimedLevelUpGifts.filter { it > level })
            }
        }
        granted
    }

    suspend fun claimReturnGift(): Int = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        prefs.edit().putString(KEY_RETURN_DISMISSED_DAY, today).apply()
        val earned = claimRuleRewardInternal("return_gift", today)
        updatePenguinState { cur ->
            cur.copy(
                affectionXP = cur.clampedAffectionXP + 10,
                mood = "happy",
                lastOpenedAt = IsoTimestamps.format(now)
            )
        }
        _state.update { it.copy(pendingReturnLetterDays = null) }
        earned
    }

    suspend fun dismissReturnLetter() = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        prefs.edit().putString(KEY_RETURN_DISMISSED_DAY, today).apply()
        updatePenguinState { it.copy(lastOpenedAt = IsoTimestamps.format(now)) }
        _state.update { it.copy(pendingReturnLetterDays = null) }
    }

    suspend fun equipOutfit(slot: PenguinOutfitSlot, itemId: String) {
        updatePenguinState { cur ->
            val next = cur.outfit.toMutableMap()
            if (itemId.isBlank()) next.remove(slot.rawValue) else next[slot.rawValue] = itemId
            cur.copy(outfit = next)
        }
        emitAnalytics(
            "penguin_interact",
            mapOf(
                "action" to "equip_outfit",
                "slot" to slot.rawValue,
                "penguin_level" to PenguinLeveling.level(_state.value.penguinState.clampedAffectionXP).toString()
            )
        )
    }

    suspend fun unequipOutfit(slot: PenguinOutfitSlot) = equipOutfit(slot, "")

    suspend fun equipRoomDecor(slot: RoomSlot, itemId: String) {
        updatePenguinState { cur ->
            cur.copy(room = RoomLayoutHelper.equip(cur.room, slot, itemId))
        }
        emitAnalytics(
            "penguin_interact",
            mapOf(
                "action" to "equip_decor",
                "slot" to slot.rawValue
            )
        )
    }

    suspend fun applyRoomThemeBundle(bundle: ShopItem): Int {
        var count = 0
        val catalog = _state.value.shopItems
        updatePenguinState { cur ->
            val (updatedRoom, applied) = RoomLayoutHelper.applyThemeSet(bundle, catalog, cur.room)
            count = applied
            cur.copy(room = updatedRoom)
        }
        if (count > 0) {
            emitAnalytics(
                "penguin_interact",
                mapOf(
                    "action" to "equip_decor_bundle",
                    "item_id" to bundle.id
                )
            )
        }
        return count
    }

    suspend fun startAdventure(landmarkId: String): PenguinAdventureState? = withContext(Dispatchers.IO) {
        val landmark = AdventureCatalog.landmark(landmarkId) ?: return@withContext null
        val curAdv = _state.value.penguinState.adventure
        if (curAdv != null && !curAdv.claimed) return@withContext null

        val now = System.currentTimeMillis()
        val durationMs = (AdventureEngine.effectiveDurationSeconds(landmark, _state.value.isPro) * 1000.0).toLong()
        val adv = PenguinAdventureState.create(
            destinationID = landmark.id,
            startedAtEpochMillis = now,
            returnsAtEpochMillis = now + durationMs,
            seed = Random.nextLong().toULong()
        )
        updatePenguinState { it.copy(adventure = adv) }
        emitAnalytics(
            "adventure_start",
            mapOf(
                "landmark_id" to landmark.id,
                "is_pro" to _state.value.isPro.toString()
            )
        )
        adv
    }

    suspend fun claimAdventure(): Pair<String, Int>? = withContext(Dispatchers.IO) {
        val adv = _state.value.penguinState.adventure ?: return@withContext null
        val now = System.currentTimeMillis()
        if (!AdventureEngine.isReadyToClaim(adv, now)) return@withContext null

        val isPro = _state.value.isPro
        val rewardAmount = AdventureEngine.rewardFishRange(adv.seed, isPro)
        val fish = claimRuleRewardInternal(
            reason = "adventure_return",
            refID = "${adv.destinationID}:${adv.startedAt}:seed:${adv.seed}",
            customAmount = rewardAmount
        )
        val newPostcards = List(AdventureEngine.postcardsCount(isPro)) { adv.destinationID }
        updatePenguinState { cur ->
            cur.copy(
                adventure = null,
                postcards = cur.postcards + newPostcards
            )
        }
        emitAnalytics(
            "adventure_claim",
            mapOf(
                "landmark_id" to adv.destinationID,
                "fish_earned" to fish.toString()
            )
        )
        adv.destinationID to fish
    }

    // MARK: - Journal & Quick Check-In

    suspend fun createOrReuseTodayDraft(
        folderId: String? = null,
        initialStickerKey: String? = null,
        initialPromptTitle: String? = null
    ): JournalEntryEntity = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        val all = journalDao.getAllEntriesSnapshot()

        if (initialStickerKey == null && initialPromptTitle == null) {
            val reusable = all.firstOrNull {
                !it.isDeletedSoft && it.isDraft && it.entryDateKey == today && !it.hasContent()
            }
            if (reusable != null) return@withContext reusable
        }

        val initialCanvas = if (!initialStickerKey.isNullOrBlank()) {
            val locked = !_state.value.ownedStickerKeys.contains(initialStickerKey)
            val remoteUrl = _state.value.catalogPacks
                .asSequence()
                .flatMap { it.items.asSequence() }
                .firstOrNull { it.itemKey == initialStickerKey }
                ?.resolvedRemoteUrl
            CanvasDocument.encodeLongStrip(
                CanvasDocument(
                    items = listOf(
                        CanvasItem(
                            id = UUID.randomUUID().toString(),
                            type = if (initialStickerKey.startsWith("tape_")) "washi_tape" else "sticker",
                            stickerId = initialStickerKey,
                            stickerImageURL = remoteUrl,
                            x = 0.72,
                            y = 0.22,
                            widthRatio = 0.26,
                            rotationDeg = -4.0,
                            zIndex = 1,
                            isPreviewLocked = locked
                        )
                    )
                )
            )
        } else {
            CanvasDocument.encodeLongStrip(CanvasDocument.empty)
        }

        val draft = JournalEntryEntity(
            id = UUID.randomUUID().toString(),
            createdAtEpochMillis = now,
            updatedAtEpochMillis = now,
            entryDateKey = today,
            title = initialPromptTitle.orEmpty(),
            isDraft = true,
            folderId = folderId,
            canvasLayoutJSON = initialCanvas
        )
        journalDao.upsertEntry(draft)
        draft
    }

    suspend fun createEntryOnDate(dateKey: String, folderId: String? = null): JournalEntryEntity =
        withContext(Dispatchers.IO) {
            val now = System.currentTimeMillis()
            val draft = JournalEntryEntity(
                id = UUID.randomUUID().toString(),
                createdAtEpochMillis = now,
                updatedAtEpochMillis = now,
                entryDateKey = dateKey,
                isDraft = true,
                folderId = folderId
            )
            journalDao.upsertEntry(draft)
            draft
        }

    suspend fun saveEntryDraft(entry: JournalEntryEntity) = withContext(Dispatchers.IO) {
        journalDao.upsertEntry(
            entry.copy(
                updatedAtEpochMillis = System.currentTimeMillis(),
                plainTextPreview = entry.bodyText.trim().take(180)
            )
        )
    }

    suspend fun discardIfEmptyDraft(entryId: String, initialPromptTitle: String? = null) =
        withContext(Dispatchers.IO) {
            val existing = journalDao.getEntryById(entryId) ?: return@withContext
            val attachments = journalDao.getAttachmentsForEntry(entryId)
            val cleanedDoc = existing.canvasDocument().removingLockedItems()
            val cleanedEntry = existing.copy(canvasLayoutJSON = CanvasDocument.encodeLongStrip(cleanedDoc))

            val onlyUnchangedPrompt = !initialPromptTitle.isNullOrBlank() &&
                cleanedEntry.title == initialPromptTitle &&
                cleanedEntry.bodyText.isBlank() &&
                cleanedDoc.items.isEmpty() &&
                attachments.isEmpty()

            if (cleanedEntry.isDraft && (!cleanedEntry.hasContent(attachments.size) || onlyUnchangedPrompt)) {
                journalDao.hardDeleteEntry(entryId)
            } else {
                journalDao.upsertEntry(cleanedEntry)
            }
        }

    suspend fun finalizeAndRewardEntry(entry: JournalEntryEntity): SaveEntryResult = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        val unlockedDoc = entry.canvasDocument().clearingLocks(_state.value.ownedStickerKeys)
        val finalized = entry.copy(
            updatedAtEpochMillis = now,
            plainTextPreview = entry.bodyText.trim().take(180),
            canvasLayoutJSON = CanvasDocument.encodeLongStrip(unlockedDoc),
            isDraft = false
        )
        journalDao.upsertEntry(finalized)

        val monthKey = DateKeys.month(finalized.entryDateKey)
        val existingJar = journalDao.getJarRecordForEntry(finalized.id)
        journalDao.upsertJarRecord(
            StickerJarRecordEntity(
                id = existingJar?.id ?: UUID.randomUUID().toString(),
                monthKey = monthKey,
                entryId = finalized.id,
                stickerId = finalized.moodStickerId,
                normalizedX = existingJar?.normalizedX ?: Random.nextDouble(0.24, 0.76),
                normalizedY = existingJar?.normalizedY ?: Random.nextDouble(0.74, 0.84),
                rotationRadians = existingJar?.rotationRadians ?: Random.nextDouble(-0.25, 0.25),
                createdAtEpochMillis = existingJar?.createdAtEpochMillis ?: now
            )
        )

        val today = DateKeys.day(now)
        var journalAndStreakFish = 0
        var streakBonus = 0
        var energizedBonus = 0
        var shortEntryTopUpHint = 0

        if (finalized.entryDateKey == today && !finalized.rewardClaimed) {
            val activePhotoCount = unlockedDoc.items.count { it.attachmentId != null && it.isPreviewLocked != true }
            val activeFreeTextCount = unlockedDoc.items.count {
                (it.type == "text_box" || it.type == "sticky_note") && !it.caption.isNullOrBlank()
            }
            val isFullEligible = JournalContentPolicy.isFullJournalEligible(
                title = finalized.title,
                body = finalized.bodyText,
                photoCount = activePhotoCount,
                freeTextBoxCount = activeFreeTextCount
            )
            val kind = if (isFullEligible) JournalEntryKind.FULL_JOURNAL else JournalEntryKind.QUICK_CHECK_IN
            val grantResult = settleDailyRecordReward(today, finalized.id, kind)
            journalAndStreakFish = grantResult.first
            streakBonus = grantResult.second
            energizedBonus = grantResult.third
            if (isFullEligible) {
                journalDao.upsertEntry(finalized.copy(rewardClaimed = true))
            } else {
                val topUpBase = max(0, economyRules.dailyFirstJournalFish - economyRules.quickCheckInFish)
                val mult = if (_state.value.isPro) economyRules.proFishMultiplier else 1.0
                shortEntryTopUpHint = min(remainingJournalFishToday(today), (topUpBase.toDouble() * mult).roundToInt())
            }
        }

        if (_state.value.cloudSyncEnabled && _state.value.isPro) {
            backupManager.syncToPrivateVault(journalDao)
        }

        val totalEarned = journalAndStreakFish + energizedBonus
        emitAnalytics(
            "journal_save",
            mapOf(
                "element_count" to unlockedDoc.items.size.toString(),
                "fish_earned" to totalEarned.toString(),
                "is_pro" to _state.value.isPro.toString(),
                "paper_id" to finalized.paperThemeId
            )
        )
        SaveEntryResult(
            totalFishEarned = totalEarned,
            streakBonusEarned = streakBonus,
            energizedBonusEarned = energizedBonus,
            shortEntryTopUpHint = shortEntryTopUpHint,
            claimableRewardCount = unclaimedRewardCount()
        )
    }

    suspend fun recordQuickMoodCheckIn(
        moodIds: List<String>,
        activities: List<String>,
        quickNote: String,
        pureJarDropOnly: Boolean
    ): QuickCheckInResult = withContext(Dispatchers.IO) {
        if (moodIds.isEmpty()) return@withContext QuickCheckInResult(emptyList(), 0, null)
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        val monthKey = DateKeys.month(today)
        val trimmedNote = quickNote.trim()
        val shouldCreateEntry = !pureJarDropOnly && (activities.isNotEmpty() || trimmedNote.isNotEmpty())
        val isFullNote = shouldCreateEntry && JournalContentPolicy.isFullJournalEligible(
            title = "",
            body = trimmedNote,
            photoCount = 0,
            freeTextBoxCount = 0
        )

        var createdEntryId: String? = null
        val jarRecordsToInsert = ArrayList<StickerJarRecordEntity>(moodIds.size)

        if (shouldCreateEntry) {
            val entryId = UUID.randomUUID().toString()
            createdEntryId = entryId
            val entry = JournalEntryEntity(
                id = entryId,
                createdAtEpochMillis = now,
                updatedAtEpochMillis = now,
                entryDateKey = today,
                title = "",
                bodyText = trimmedNote,
                plainTextPreview = trimmedNote.take(180),
                moodStickerId = moodIds.first(),
                activitiesJson = JournalEntryEntity.encodeStringList(activities),
                isDraft = false,
                rewardClaimed = isFullNote
            )
            journalDao.upsertEntry(entry)
            jarRecordsToInsert += StickerJarRecordEntity(
                id = UUID.randomUUID().toString(),
                monthKey = monthKey,
                entryId = entryId,
                stickerId = moodIds.first(),
                normalizedX = Random.nextDouble(0.24, 0.76),
                normalizedY = Random.nextDouble(0.74, 0.84),
                rotationRadians = Random.nextDouble(-0.28, 0.28),
                createdAtEpochMillis = now
            )
            moodIds.drop(1).forEachIndexed { idx, moodId ->
                jarRecordsToInsert += StickerJarRecordEntity(
                    id = UUID.randomUUID().toString(),
                    monthKey = monthKey,
                    entryId = null,
                    stickerId = moodId,
                    normalizedX = Random.nextDouble(0.24, 0.76),
                    normalizedY = Random.nextDouble(0.74, 0.84),
                    rotationRadians = Random.nextDouble(-0.28, 0.28),
                    createdAtEpochMillis = now + (idx + 1) * 10L
                )
            }
        } else {
            moodIds.forEachIndexed { idx, moodId ->
                jarRecordsToInsert += StickerJarRecordEntity(
                    id = UUID.randomUUID().toString(),
                    monthKey = monthKey,
                    entryId = null,
                    stickerId = moodId,
                    normalizedX = Random.nextDouble(0.24, 0.76),
                    normalizedY = Random.nextDouble(0.76, 0.86),
                    rotationRadians = Random.nextDouble(-0.28, 0.28),
                    createdAtEpochMillis = now + idx * 10L
                )
            }
        }

        journalDao.upsertJarRecords(jarRecordsToInsert)
        val rewardRefId = createdEntryId ?: jarRecordsToInsert.first().id
        val kind = if (isFullNote) JournalEntryKind.FULL_JOURNAL else JournalEntryKind.QUICK_CHECK_IN
        val (baseAndStreak, _, energized) = settleDailyRecordReward(today, rewardRefId, kind)

        if (_state.value.cloudSyncEnabled && _state.value.isPro) {
            backupManager.syncToPrivateVault(journalDao)
        }

        val totalCheckInFish = baseAndStreak + energized
        emitAnalytics(
            "mood_checkin_save",
            mapOf(
                "mood_count" to moodIds.size.toString(),
                "activity_count" to activities.size.toString(),
                "pure_jar_drop" to (!shouldCreateEntry).toString(),
                "fish_earned" to totalCheckInFish.toString()
            )
        )
        QuickCheckInResult(
            moodIds = moodIds,
            fishEarned = totalCheckInFish,
            createdEntryId = createdEntryId
        )
    }

    fun remainingJournalFishToday(todayKey: String = DateKeys.day(System.currentTimeMillis())): Int {
        val s = _state.value
        val earned = s.ledger
            .filter { it.reasonType == RewardCalculator.JOURNAL_REASON && it.refID == "day:$todayKey" }
            .sumOf { max(0, it.delta) }
        return max(0, s.economyRules.effectiveDailyCap(s.isPro) - earned)
    }

    fun nextFullJournalRewardEstimate(todayKey: String = DateKeys.day(System.currentTimeMillis())): Int {
        val s = _state.value
        val todayGrants = s.ledger.filter {
            it.reasonType == RewardCalculator.JOURNAL_REASON && it.refID == "day:$todayKey"
        }
        val earned = todayGrants.sumOf { max(0, it.delta) }
        val fullCount = todayGrants.count { it.idempotencyKey.startsWith("journal:") }
        return RewardCalculator.decide(
            s.economyRules,
            JournalRewardInput(
                dateKey = todayKey,
                entryID = "preview",
                journalsRewardedToday = todayGrants.size,
                fishEarnedFromJournalsToday = earned,
                alreadyClaimedForThisEntry = false,
                streakDays = 1,
                streakBonusAlreadyGranted = true,
                isPro = s.isPro,
                entryKind = JournalEntryKind.FULL_JOURNAL,
                fullJournalsRewardedToday = fullCount
            )
        ).totalFish
    }

    private suspend fun settleDailyRecordReward(
        todayKey: String,
        recordId: String,
        entryKind: JournalEntryKind = JournalEntryKind.FULL_JOURNAL
    ): Triple<Int, Int, Int> {
        val allLedger = commerceDao.getAllLedgerSnapshot()
        val todayJournalGrants = allLedger.filter {
            it.reasonType == RewardCalculator.JOURNAL_REASON && it.refID == "day:$todayKey"
        }
        val journalsToday = todayJournalGrants.size
        val fullJournalsToday = todayJournalGrants.count { it.idempotencyKey.startsWith("journal:") }
        val fishToday = todayJournalGrants.sumOf { max(0, it.delta) }

        val entries = journalDao.getAllEntriesSnapshot().filter { !it.isDeletedSoft && !it.isDraft && it.hasContent() }
        val jars = journalDao.getAllJarRecordsSnapshot().filter { it.entryId == null }
        val activeDates = entries.map { it.entryDateKey }.toSet() + jars.map { it.dayKey }.toSet() + setOf(todayKey)
        val streak = StreakCalculator.evaluate(
            entryDates = activeDates,
            frozenDates = loadStringSet(KEY_FROZEN_DATES),
            availableFreezes = 0,
            today = todayKey
        ).streakDays

        val streakKey = "streak7:$todayKey:$streak"
        val streakAlready = allLedger.any { it.idempotencyKey == streakKey || it.refID == "streak:$streak" }
        val fullKey = "journal:$todayKey:$recordId"
        val checkInKey = "checkin:$todayKey:$recordId"
        val alreadyClaimed = if (entryKind == JournalEntryKind.QUICK_CHECK_IN) {
            allLedger.any { it.idempotencyKey == checkInKey || it.idempotencyKey == fullKey }
        } else {
            allLedger.any { it.idempotencyKey == fullKey }
        }

        val decision = RewardCalculator.decide(
            economyRules,
            JournalRewardInput(
                dateKey = todayKey,
                entryID = recordId,
                journalsRewardedToday = journalsToday,
                fishEarnedFromJournalsToday = fishToday,
                alreadyClaimedForThisEntry = alreadyClaimed,
                streakDays = streak,
                streakBonusAlreadyGranted = streakAlready,
                isPro = _state.value.isPro,
                entryKind = entryKind,
                fullJournalsRewardedToday = fullJournalsToday
            )
        )

        var totalBaseAndStreak = 0
        var streakBonus = 0
        for (grant in decision.grants) {
            val delta = applyFishGrantInternal(grant)
            totalBaseAndStreak += delta
            if (grant.reasonType == RewardCalculator.STREAK_REASON) {
                streakBonus += delta
            }
        }

        var energized = 0
        val journalEarnedNow = decision.grants
            .filter { it.reasonType == RewardCalculator.JOURNAL_REASON }
            .sumOf { it.delta }
        if (journalEarnedNow > 0 && _state.value.fullnessTier == PenguinFullnessTier.ENERGIZED) {
            energized = claimRuleRewardInternal(RewardCalculator.PENGUIN_ENERGIZED_BONUS_REASON, todayKey)
        }

        if (totalBaseAndStreak > 0 || energized > 0) {
            flushPendingRewardsAsync()
        }
        return Triple(totalBaseAndStreak, streakBonus, energized)
    }

    suspend fun softDeleteEntry(entryId: String) = withContext(Dispatchers.IO) {
        val existing = journalDao.getEntryById(entryId) ?: return@withContext
        journalDao.upsertEntry(
            existing.copy(
                isDeletedSoft = true,
                updatedAtEpochMillis = System.currentTimeMillis()
            )
        )
        journalDao.deleteJarRecordsForEntry(entryId)
    }

    suspend fun createOrUpdateFolder(
        folderId: String?,
        name: String,
        colorToken: String,
        stickerAssetKey: String
    ) = withContext(Dispatchers.IO) {
        val cleanName = name.trim().ifEmpty { "Journal" }
        val entity = JournalFolderEntity(
            id = folderId ?: UUID.randomUUID().toString(),
            name = cleanName,
            stickerAssetKey = stickerAssetKey,
            colorToken = colorToken,
            sortOrder = _state.value.folders.size
        )
        journalDao.upsertFolder(entity)
    }

    suspend fun deleteFolder(folderId: String) = withContext(Dispatchers.IO) {
        journalDao.deleteFolderNullifyingEntries(folderId)
    }

    suspend fun moveEntryToFolder(entryId: String, folderId: String?) = withContext(Dispatchers.IO) {
        val existing = journalDao.getEntryById(entryId) ?: return@withContext
        journalDao.upsertEntry(existing.copy(folderId = folderId, updatedAtEpochMillis = System.currentTimeMillis()))
    }

    suspend fun updateEntryTags(entryId: String, tags: List<String>) = withContext(Dispatchers.IO) {
        val existing = journalDao.getEntryById(entryId) ?: return@withContext
        val normalized = tags.map { it.trim().removePrefix("#") }.filter { it.isNotEmpty() }.distinct()
        journalDao.upsertEntry(
            existing.copy(
                tagsJson = JournalEntryEntity.encodeStringList(normalized),
                updatedAtEpochMillis = System.currentTimeMillis()
            )
        )
    }

    private fun decodeSampledBitmap(sourceUri: Uri, maxEdge: Int): Bitmap? {
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        runCatching {
            appContext.contentResolver.openInputStream(sourceUri)?.use {
                BitmapFactory.decodeStream(it, null, boundsOpts)
            }
        }.getOrNull()
        val width = boundsOpts.outWidth
        val height = boundsOpts.outHeight
        if (width <= 0 || height <= 0) return null
        var sampleSize = 1
        while (max(width / sampleSize, height / sampleSize) > maxEdge * 2) {
            sampleSize *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        return runCatching {
            appContext.contentResolver.openInputStream(sourceUri)?.use {
                BitmapFactory.decodeStream(it, null, decodeOpts)
            }
        }.getOrNull()
    }

    suspend fun importPhotoAttachment(entryId: String, sourceUri: Uri): JournalAttachmentEntity? =
        withContext(Dispatchers.IO) {
            val rawBitmap = decodeSampledBitmap(sourceUri, 1600) ?: return@withContext null

            val attachDir = File(appContext.filesDir, "JournalPhotos").apply { mkdirs() }
            val id = UUID.randomUUID().toString()
            val fullFile = File(attachDir, "${id}_full.jpg")
            val thumbFile = File(attachDir, "${id}_thumb.jpg")

            val scaledFull = scaleDownBitmap(rawBitmap, 1600)
            FileOutputStream(fullFile).use { scaledFull.compress(Bitmap.CompressFormat.JPEG, 85, it) }

            val scaledThumb = scaleDownBitmap(rawBitmap, 480)
            FileOutputStream(thumbFile).use { scaledThumb.compress(Bitmap.CompressFormat.JPEG, 74, it) }

            val aspect = if (rawBitmap.height > 0) {
                rawBitmap.width.toDouble() / rawBitmap.height.toDouble()
            } else {
                1.0
            }
            val entity = JournalAttachmentEntity(
                id = id,
                entryId = entryId,
                filePath = fullFile.absolutePath,
                thumbnailPath = thumbFile.absolutePath,
                aspectRatio = aspect
            )
            journalDao.upsertAttachment(entity)
            entity
        }

    suspend fun deleteStandaloneJarDrop(recordId: String) = withContext(Dispatchers.IO) {
        journalDao.deleteJarRecord(recordId)
    }

    suspend fun saveJarSettledPositions(records: List<StickerJarRecordEntity>) = withContext(Dispatchers.IO) {
        if (records.isNotEmpty()) {
            journalDao.upsertJarRecords(records)
        }
    }

    suspend fun claimMonthlyJarReward(monthKey: String): Int = withContext(Dispatchers.IO) {
        val claimed = loadStringSet(KEY_CLAIMED_JAR_MONTHS)
        if (claimed.contains(monthKey)) return@withContext 0
        val fish = claimRuleRewardInternal("mood_jar", monthKey)
        if (fish > 0) {
            val next = claimed + monthKey
            saveStringSet(KEY_CLAIMED_JAR_MONTHS, next)
            _state.update { it.copy(claimedMoodJarMonths = next) }
        }
        fish
    }

    // MARK: - Custom Stickers & Collage Combos

    suspend fun importCustomSticker(uri: Uri): CustomStickerEntry? = withContext(Dispatchers.IO) {
        val bmp = decodeSampledBitmap(uri, 512) ?: return@withContext null

        val scaled = scaleDownBitmap(bmp, 512)
        val dir = File(appContext.filesDir, "CustomStickers").apply { mkdirs() }
        val id = UUID.randomUUID().toString()
        val fileName = "$id.png"
        FileOutputStream(File(dir, fileName)).use {
            scaled.compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        val entry = CustomStickerEntry(
            id = id,
            uri = "local-custom://$fileName",
            createdAtEpochMillis = System.currentTimeMillis()
        )
        val updated = listOf(entry) + loadCustomStickers()
        saveCustomStickers(updated)
        _state.update { it.copy(customStickers = updated) }
        entry
    }

    suspend fun deleteCustomSticker(entry: CustomStickerEntry) = withContext(Dispatchers.IO) {
        val fileName = entry.uri.removePrefix("local-custom://")
        if (CUSTOM_STICKER_FILENAME_REGEX.matches(fileName)) {
            val dir = File(appContext.filesDir, "CustomStickers")
            val target = File(dir, fileName)
            val isInside = runCatching {
                target.canonicalPath.startsWith(dir.canonicalPath + File.separator)
            }.getOrDefault(false)
            if (isInside) {
                target.delete()
            }
        }
        val updated = loadCustomStickers().filter { it.id != entry.id }
        saveCustomStickers(updated)
        _state.update { it.copy(customStickers = updated) }
    }

    suspend fun saveCollageCombo(name: String, items: List<CanvasItem>) = withContext(Dispatchers.IO) {
        val reusable = items.filter { it.attachmentId == null && it.isPreviewLocked != true }
        if (reusable.isEmpty()) return@withContext
        val combo = CollageComboEntry(
            id = UUID.randomUUID().toString(),
            name = name.trim().ifEmpty { "Combo" },
            items = reusable,
            createdAtEpochMillis = System.currentTimeMillis()
        )
        val updated = listOf(combo) + loadCollageCombos()
        saveCollageCombos(updated)
        _state.update { it.copy(collageCombos = updated) }
    }

    suspend fun deleteCollageCombo(comboId: String) = withContext(Dispatchers.IO) {
        val updated = loadCollageCombos().filter { it.id != comboId }
        saveCollageCombos(updated)
        _state.update { it.copy(collageCombos = updated) }
    }

    // MARK: - Market, Gacha, Quests, Events, Mailbox & Pro

    fun quotePack(pack: StickerPack): PurchaseQuote {
        val s = _state.value
        return DualPrice.quote(
            pack = pack.packPrice,
            isPro = s.isPro,
            balance = s.fishBalance,
            alreadyOwned = s.ownedPackIds.contains(pack.id)
        )
    }

    fun bundleQuote(item: ShopItem): ItemPricing.BundleQuote {
        val s = _state.value
        val ownedIds = s.ownedItemQuantities.filterValues { it > 0 }.keys
        return ItemPricing.quoteBundle(
            bundle = item,
            catalog = s.shopItems,
            ownedItemIDs = ownedIds,
            isPro = s.isPro,
            balance = s.fishBalance,
            currentOwned = s.ownedItemQuantities[item.id] ?: 0
        )
    }

    fun quoteItem(item: ShopItem, quantity: Int = 1): ItemPurchaseQuote {
        if (item.kind == ShopItemKind.BUNDLE && !item.stackable && quantity == 1) {
            return bundleQuote(item).quote
        }
        val s = _state.value
        val owned = s.ownedItemQuantities[item.id] ?: 0
        return ItemPricing.quote(
            item = item,
            quantity = quantity,
            isPro = s.isPro,
            balance = s.fishBalance,
            currentOwned = owned
        )
    }

    suspend fun purchaseStickerPack(pack: StickerPack): Boolean = withContext(Dispatchers.IO) {
        val precheckProf = commerceDao.getProfile() ?: return@withContext false
        val alreadyOwned = commerceDao.getOwnedPacksSnapshot().any {
            (it.userId.isBlank() || it.userId == precheckProf.revenuecatAppUserId) && it.packID == pack.id
        }
        val isProNow = DualPrice.isProActive(
            precheckProf.isProFlag,
            precheckProf.proExpiresAtEpochMillis,
            System.currentTimeMillis()
        )
        val preQuote = DualPrice.quote(pack.packPrice, isProNow, precheckProf.fishBalance, alreadyOwned)
        if (!preQuote.canPurchase) return@withContext false

        val idempotencyKey = "shop:${pack.id}:${UUID.randomUUID()}"
        if (remoteClient.isConfigured) {
            remoteSync.flushPendingLedger { prizeId ->
                grantLocalGachaPrizeInventory(precheckProf.revenuecatAppUserId, prizeId, System.currentTimeMillis(), true)
            }
            val res = remoteClient.purchaseStickerPack(packId = pack.id, idempotencyKey = idempotencyKey)
            if (res.isSuccess && res.body != null) {
                val dto = runCatching {
                    remoteClient.json.decodeFromString<PackPurchaseRpcResponseDto>(res.body)
                }.getOrNull()
                if (dto != null) {
                    ledgerMutex.withLock {
                        val curProf = commerceDao.getProfile() ?: precheckProf
                        remoteSync.updateReconciledBalance(dto.fishBalance)
                        if (dto.status == "purchased" || dto.status == "already_owned" || dto.status == "replay") {
                            commerceDao.upsertOwnedPack(
                                OwnedPackEntity(
                                    userId = curProf.revenuecatAppUserId,
                                    packID = pack.id,
                                    acquiredVia = dto.acquiredVia ?: preQuote.acquiredVia,
                                    paidFish = dto.paidFish ?: preQuote.finalPrice
                                )
                            )
                        }
                    }
                    remoteClient.fetchUserLedger()?.let { rows ->
                        val uid = commerceDao.getProfile()?.revenuecatAppUserId ?: precheckProf.revenuecatAppUserId
                        remoteSync.applyRemoteLedger(uid, rows)
                    }
                    if (dto.status == "purchased") {
                        emitAnalytics(
                            "market_purchase_pack",
                            mapOf(
                                "pack_id" to pack.id,
                                "fish_spent" to (dto.paidFish ?: preQuote.finalPrice).toString(),
                                "is_pro" to isProNow.toString()
                            )
                        )
                    }
                    return@withContext true
                }
            }
            val bodyUpper = res.body.orEmpty().uppercase()
            if (!res.networkFailed && !bodyUpper.contains("PACK_NOT_FOUND")) {
                _state.update { it.copy(shopError = res.body ?: "Purchase failed") }
                return@withContext false
            }
        }

        ledgerMutex.withLock {
            val prof = commerceDao.getProfile() ?: return@withLock false
            val owned = commerceDao.getOwnedPacksSnapshot().any { it.packID == pack.id }
            val isPro = DualPrice.isProActive(prof.isProFlag, prof.proExpiresAtEpochMillis, System.currentTimeMillis())
            val quote = DualPrice.quote(pack.packPrice, isPro, prof.fishBalance, owned)
            if (!quote.canPurchase) return@withLock false

            val newBal = prof.fishBalance - quote.finalPrice
            if (quote.finalPrice > 0) {
                commerceDao.insertLedgerIgnore(
                    FishLedgerEntity(
                        idempotencyKey = idempotencyKey,
                        userId = prof.revenuecatAppUserId,
                        delta = -quote.finalPrice,
                        balanceAfter = newBal,
                        reasonType = "shop_purchase",
                        refID = pack.id,
                        remoteSynced = !remoteClient.isConfigured
                    )
                )
                commerceDao.upsertProfile(prof.copy(fishBalance = newBal))
            }
            commerceDao.upsertOwnedPack(
                OwnedPackEntity(
                    userId = prof.revenuecatAppUserId,
                    packID = pack.id,
                    acquiredVia = quote.acquiredVia,
                    paidFish = quote.finalPrice
                )
            )
            emitAnalytics(
                "market_purchase_pack",
                mapOf(
                    "pack_id" to pack.id,
                    "fish_spent" to quote.finalPrice.toString(),
                    "is_pro" to isPro.toString()
                )
            )
            true
        }
    }

    suspend fun purchaseShopItem(item: ShopItem, quantity: Int = 1): Boolean = withContext(Dispatchers.IO) {
        val precheckProf = commerceDao.getProfile() ?: return@withContext false
        val preOwned = commerceDao.getOwnedItem(precheckProf.revenuecatAppUserId, item.id)?.quantity ?: 0
        val prePro = DualPrice.isProActive(
            precheckProf.isProFlag,
            precheckProf.proExpiresAtEpochMillis,
            System.currentTimeMillis()
        )
        val ownedIdsSnapshot = commerceDao.getOwnedItemsSnapshot()
            .filter { (it.userId.isBlank() || it.userId == precheckProf.revenuecatAppUserId) && it.quantity > 0 }
            .map { it.itemID }
            .toSet()
        val preQuote = if (item.kind == ShopItemKind.BUNDLE && !item.stackable && quantity == 1) {
            ItemPricing.quoteBundle(
                bundle = item,
                catalog = _state.value.shopItems,
                ownedItemIDs = ownedIdsSnapshot,
                isPro = prePro,
                balance = precheckProf.fishBalance,
                currentOwned = preOwned
            ).quote
        } else {
            ItemPricing.quote(item, quantity, prePro, precheckProf.fishBalance, preOwned)
        }
        if (!preQuote.canPurchase) return@withContext false

        val idempotencyKey = "item:${item.id}:${UUID.randomUUID()}"
        if (remoteClient.isConfigured) {
            remoteSync.flushPendingLedger { prizeId ->
                grantLocalGachaPrizeInventory(precheckProf.revenuecatAppUserId, prizeId, System.currentTimeMillis(), true)
            }
            val res = remoteClient.purchaseShopItem(itemId = item.id, quantity = quantity, idempotencyKey = idempotencyKey)
            if (res.isSuccess && res.body != null) {
                val dto = runCatching {
                    remoteClient.json.decodeFromString<ItemPurchaseRpcResponseDto>(res.body)
                }.getOrNull()
                if (dto != null) {
                    val now = System.currentTimeMillis()
                    ledgerMutex.withLock {
                        val curProf = commerceDao.getProfile() ?: precheckProf
                        val uid = curProf.revenuecatAppUserId
                        remoteSync.updateReconciledBalance(dto.fishBalance)
                        val curQty = commerceDao.getOwnedItem(uid, item.id)?.quantity ?: 0
                        val targetQty = when (dto.status) {
                            "purchased", "replay" -> dto.quantity ?: (curQty + quantity)
                            "already_owned" -> max(1, curQty)
                            else -> curQty
                        }
                        if (targetQty > 0) {
                            commerceDao.upsertOwnedItem(OwnedItemEntity(uid, item.id, targetQty, now))
                            unpackBundleIfNeededInternal(uid, item, now, quantity)
                        }
                    }
                    remoteClient.fetchUserLedger()?.let { rows ->
                        val uid = commerceDao.getProfile()?.revenuecatAppUserId ?: precheckProf.revenuecatAppUserId
                        remoteSync.applyRemoteLedger(uid, rows)
                    }
                    if (dto.status == "purchased") {
                        emitAnalytics(
                            "market_purchase_item",
                            mapOf(
                                "item_id" to item.id,
                                "item_kind" to item.kind.rawValue,
                                "quantity" to quantity.toString(),
                                "fish_spent" to (dto.paidFish ?: preQuote.totalPrice).toString()
                            )
                        )
                    }
                    return@withContext true
                }
            }
            val bodyUpper = res.body.orEmpty().uppercase()
            if (!res.networkFailed && !bodyUpper.contains("ITEM_NOT_FOUND")) {
                _state.update { it.copy(shopError = res.body ?: "Purchase failed") }
                return@withContext false
            }
        }

        ledgerMutex.withLock {
            val prof = commerceDao.getProfile() ?: return@withLock false
            val curOwned = commerceDao.getOwnedItem(prof.revenuecatAppUserId, item.id)?.quantity ?: 0
            val isPro = DualPrice.isProActive(prof.isProFlag, prof.proExpiresAtEpochMillis, System.currentTimeMillis())
            val ownedIdsNow = commerceDao.getOwnedItemsSnapshot()
                .filter { (it.userId.isBlank() || it.userId == prof.revenuecatAppUserId) && it.quantity > 0 }
                .map { it.itemID }
                .toSet()
            val quote = if (item.kind == ShopItemKind.BUNDLE && !item.stackable && quantity == 1) {
                ItemPricing.quoteBundle(
                    bundle = item,
                    catalog = _state.value.shopItems,
                    ownedItemIDs = ownedIdsNow,
                    isPro = isPro,
                    balance = prof.fishBalance,
                    currentOwned = curOwned
                ).quote
            } else {
                ItemPricing.quote(item, quantity, isPro, prof.fishBalance, curOwned)
            }
            if (!quote.canPurchase) return@withLock false

            val now = System.currentTimeMillis()
            val newBal = prof.fishBalance - quote.totalPrice
            if (quote.totalPrice > 0) {
                commerceDao.insertLedgerIgnore(
                    FishLedgerEntity(
                        idempotencyKey = idempotencyKey,
                        userId = prof.revenuecatAppUserId,
                        delta = -quote.totalPrice,
                        balanceAfter = newBal,
                        reasonType = "item_purchase",
                        refID = item.id,
                        remoteSynced = !remoteClient.isConfigured
                    )
                )
                commerceDao.upsertProfile(prof.copy(fishBalance = newBal))
            }
            val nextQty = if (item.stackable) curOwned + quantity else max(1, curOwned + quantity)
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(
                    userId = prof.revenuecatAppUserId,
                    itemID = item.id,
                    quantity = nextQty,
                    updatedAtEpochMillis = now
                )
            )
            unpackBundleIfNeededInternal(prof.revenuecatAppUserId, item, now, quantity)
            emitAnalytics(
                "market_purchase_item",
                mapOf(
                    "item_id" to item.id,
                    "item_kind" to item.kind.rawValue,
                    "quantity" to quantity.toString(),
                    "fish_spent" to quote.totalPrice.toString()
                )
            )
            true
        }
    }

    private suspend fun unpackBundleIfNeededInternal(
        userId: String,
        item: ShopItem,
        nowMillis: Long,
        quantity: Int = 1
    ) {
        if (item.kind != ShopItemKind.BUNDLE && !item.id.startsWith("bundle_")) return
        val meta = RoomBundleMetadata.parse(item.metadataJSON) ?: return
        val catalogById = _state.value.shopItems.associateBy { it.id }
        val step = max(1, quantity)
        for (subId in meta.itemIDs) {
            val subItem = catalogById[subId]
            val cur = commerceDao.getOwnedItem(userId, subId)?.quantity ?: 0
            val next = if (subItem?.stackable == true) cur + step else max(1, cur)
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(
                    userId = userId,
                    itemID = subId,
                    quantity = next,
                    updatedAtEpochMillis = nowMillis
                )
            )
        }
    }

    suspend fun useConsumableItem(itemId: String): String? = withContext(Dispatchers.IO) {
        val prof = commerceDao.getProfile() ?: return@withContext null
        val cur = commerceDao.getOwnedItem(prof.revenuecatAppUserId, itemId)?.quantity ?: 0
        if (cur <= 0) return@withContext null

        when (itemId) {
            "item_energy_bento" -> {
                consumeOwnedItemAndSync(prof.revenuecatAppUserId, itemId, 1, "bento_use")
                val now = System.currentTimeMillis()
                updatePenguinState { s ->
                    s.copy(
                        hunger = 100,
                        hungerUpdatedAt = IsoTimestamps.format(now),
                        affectionXP = s.clampedAffectionXP + 55,
                        mood = "happy"
                    )
                }
                "shopv2.item.bentoUsed"
            }
            "item_affection_musicbox" -> {
                consumeOwnedItemAndSync(prof.revenuecatAppUserId, itemId, 1, "musicbox_use")
                updatePenguinState { s ->
                    s.copy(
                        affectionXP = s.clampedAffectionXP + 90,
                        mood = "happy"
                    )
                }
                "shopv2.item.musicboxUsed"
            }
            "item_adventure_compass" -> {
                val adv = _state.value.penguinState.adventure
                val now = System.currentTimeMillis()
                if (adv == null || adv.claimed || now >= adv.returnsAtEpochMillis) {
                    "shopv2.item.compassIdle"
                } else {
                    consumeOwnedItemAndSync(prof.revenuecatAppUserId, itemId, 1, "compass_use")
                    updatePenguinState { s ->
                        s.copy(adventure = adv.copy(returnsAt = IsoTimestamps.format(now)))
                    }
                    "shopv2.item.compassUsed"
                }
            }
            else -> null
        }
    }

    suspend fun claimProMonthlyPerks(): Boolean = withContext(Dispatchers.IO) {
        if (!_state.value.isPro) return@withContext false
        val monthKey = DateKeys.month(DateKeys.day(System.currentTimeMillis()))
        val claimed = loadStringSet(KEY_CLAIMED_PRO_MONTHS)
        if (!ProPerks.canClaimMonthlyGift(true, monthKey, claimed)) return@withContext false

        val prof = commerceDao.getProfile() ?: return@withContext false
        val uid = prof.revenuecatAppUserId
        val now = System.currentTimeMillis()

        if (remoteClient.isConfigured) {
            remoteSync.flushPendingLedger { prizeId ->
                grantLocalGachaPrizeInventory(uid, prizeId, now, true)
            }
            val res = remoteClient.claimProMonthlyPerks(
                monthKey = monthKey,
                idempotencyKey = "pro_perks:$monthKey:${UUID.randomUUID()}"
            )
            if (res.isSuccess && res.body != null) {
                val dto = runCatching {
                    remoteClient.json.decodeFromString<ProMonthlyPerksRpcResponseDto>(res.body)
                }.getOrNull()
                commerceDao.upsertOwnedItem(OwnedItemEntity(uid, ProPerks.MONTHLY_GIFT_ITEM_ID, 1, now))
                if (dto?.grantedFreeze == true) {
                    val curFreezes = commerceDao.getOwnedItem(uid, StreakCalculator.FREEZE_ITEM_ID)?.quantity ?: 0
                    val nextFreezes = min(StreakCalculator.MAX_OWNED_FREEZES, curFreezes + 1)
                    commerceDao.upsertOwnedItem(OwnedItemEntity(uid, StreakCalculator.FREEZE_ITEM_ID, nextFreezes, now))
                }
                val nextClaimed = claimed + monthKey
                saveStringSet(KEY_CLAIMED_PRO_MONTHS, nextClaimed)
                _state.update { it.copy(claimedProPerkMonths = nextClaimed) }
                return@withContext true
            }
        }

        commerceDao.upsertOwnedItem(OwnedItemEntity(uid, ProPerks.MONTHLY_GIFT_ITEM_ID, 1, now))
        val curFreezes = commerceDao.getOwnedItem(uid, StreakCalculator.FREEZE_ITEM_ID)?.quantity ?: 0
        if (ProPerks.canClaimMonthlyFreeze(true, monthKey, claimed, curFreezes)) {
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(uid, StreakCalculator.FREEZE_ITEM_ID, curFreezes + 1, now)
            )
        }
        val nextClaimed = claimed + monthKey
        saveStringSet(KEY_CLAIMED_PRO_MONTHS, nextClaimed)
        _state.update { it.copy(claimedProPerkMonths = nextClaimed) }
        true
    }

    suspend fun pullGacha(): GachaDrawResult? = withContext(Dispatchers.IO) {
        val preProf = commerceDao.getProfile() ?: return@withContext null
        val uid = preProf.revenuecatAppUserId
        val voucherCount = commerceDao.getOwnedItem(uid, "item_gacha_voucher")?.quantity ?: 0
        val useVoucher = voucherCount > 0
        val pullPrice = GachaEngine.effectivePullPrice(_state.value.isPro)
        val idempotencyKey = if (useVoucher) "gacha_voucher:${UUID.randomUUID()}" else "gacha:${UUID.randomUUID()}"

        if (remoteClient.isConfigured) {
            if (!useVoucher && preProf.fishBalance < pullPrice) return@withContext null
            remoteSync.flushPendingLedger { prizeId ->
                grantLocalGachaPrizeInventory(uid, prizeId, System.currentTimeMillis(), true)
            }
            val res = remoteClient.pullGacha(idempotencyKey = idempotencyKey, useVoucher = useVoucher)
            if (res.isSuccess && res.body != null) {
                val dto = runCatching {
                    remoteClient.json.decodeFromString<GachaPullRpcResponseDto>(res.body)
                }.getOrNull()
                if (dto != null) {
                    val now = System.currentTimeMillis()
                    if (useVoucher) {
                        val remVouchers = max(0, voucherCount - 1)
                        commerceDao.upsertOwnedItem(OwnedItemEntity(uid, "item_gacha_voucher", remVouchers, now))
                    }
                    val prizeId = GachaEngine.canonicalPrizeID(dto.itemId)
                    val rarity = GachaRarity.entries.firstOrNull {
                        it.rawValue.equals(dto.rarity, ignoreCase = true)
                    } ?: GachaRarity.COMMON
                    val entry = GachaEngine.defaultPool.firstOrNull { it.canonicalId == prizeId }
                        ?: GachaPoolEntry(
                            id = prizeId,
                            rarity = rarity,
                            weight = 10,
                            assetKey = _state.value.shopItems.firstOrNull { it.id == prizeId }?.assetKey ?: "stk_item_gacha_seal"
                        )
                    val nextPity = dto.consecutiveDuplicates ?: if (dto.isDuplicate) {
                        max(0, prefs.getInt(KEY_GACHA_PITY, 0)) + 1
                    } else {
                        0
                    }
                    prefs.edit().putInt(KEY_GACHA_PITY, nextPity).apply()
                    _state.update { it.copy(gachaConsecutiveDuplicates = nextPity) }
                    remoteSync.updateReconciledBalance(dto.fishBalance)
                    grantLocalGachaPrizeInventory(
                        userId = uid,
                        prizeId = prizeId,
                        nowMillis = now,
                        includeStackableFood = !dto.isDuplicate
                    )
                    remoteClient.fetchUserLedger()?.let { rows ->
                        remoteSync.applyRemoteLedger(uid, rows)
                    }
                    emitAnalytics(
                        "gacha_pull",
                        mapOf(
                            "prize_id" to entry.canonicalId,
                            "rarity" to entry.rarity.rawValue,
                            "is_duplicate" to dto.isDuplicate.toString(),
                            "via_voucher" to useVoucher.toString()
                        )
                    )
                    return@withContext GachaDrawResult(
                        prize = entry,
                        isDuplicate = dto.isDuplicate,
                        refundFish = dto.refundFish,
                        pityTriggered = dto.pityTriggered
                    )
                }
            }
            if (!res.networkFailed) {
                _state.update { it.copy(shopError = res.body ?: "Gacha pull failed") }
                return@withContext null
            }
        }

        ledgerMutex.withLock {
            val prof = commerceDao.getProfile() ?: return@withLock null
            val now = System.currentTimeMillis()
            val curVouchers = commerceDao.getOwnedItem(prof.revenuecatAppUserId, "item_gacha_voucher")?.quantity ?: 0
            val syncedFlag = !remoteClient.isConfigured

            var currentBal = prof.fishBalance
            if (curVouchers > 0) {
                // Retry the original pull, never a separate consume operation. The server may
                // already have spent this voucher before the first response was lost.
                consumeOwnedItemInternal(prof.revenuecatAppUserId, "item_gacha_voucher", 1)
                if (!syncedFlag) {
                    commerceDao.insertLedgerIgnore(
                        FishLedgerEntity(
                            idempotencyKey = idempotencyKey,
                            userId = prof.revenuecatAppUserId,
                            delta = 0,
                            balanceAfter = currentBal,
                            reasonType = "gacha_voucher_pull",
                            refID = "item_gacha_voucher",
                            createdAtEpochMillis = now,
                            remoteSynced = false
                        )
                    )
                }
            } else {
                if (currentBal < pullPrice) return@withLock null
                currentBal -= pullPrice
                commerceDao.insertLedgerIgnore(
                    FishLedgerEntity(
                        idempotencyKey = idempotencyKey,
                        userId = prof.revenuecatAppUserId,
                        delta = -pullPrice,
                        balanceAfter = currentBal,
                        reasonType = "gacha_pull",
                        refID = GachaEngine.PULL_ITEM_ID,
                        createdAtEpochMillis = now,
                        remoteSynced = syncedFlag
                    )
                )
                commerceDao.upsertProfile(prof.copy(fishBalance = currentBal))
            }

            val ownedGacha = loadStringSet(KEY_GACHA_OWNED)
            val pityBefore = max(0, prefs.getInt(KEY_GACHA_PITY, 0))
            val result = GachaEngine.draw(
                pool = GachaEngine.defaultPool,
                ownedIDs = ownedGacha,
                consecutiveDuplicates = pityBefore,
                seed = Random.nextLong().toULong()
            ) ?: return@withLock null

            if (result.isDuplicate && result.refundFish > 0) {
                val nextPity = pityBefore + 1
                prefs.edit().putInt(KEY_GACHA_PITY, nextPity).apply()
                _state.update { it.copy(gachaConsecutiveDuplicates = nextPity) }
                val refundBal = currentBal + result.refundFish
                val refundKey = "$idempotencyKey:refund"
                commerceDao.insertLedgerIgnore(
                    FishLedgerEntity(
                        idempotencyKey = refundKey,
                        userId = prof.revenuecatAppUserId,
                        delta = result.refundFish,
                        balanceAfter = refundBal,
                        reasonType = "gacha_refund",
                        refID = result.prize.canonicalId,
                        createdAtEpochMillis = now + 1L,
                        remoteSynced = syncedFlag
                    )
                )
                commerceDao.upsertProfile(prof.copy(fishBalance = refundBal))
            } else {
                prefs.edit().putInt(KEY_GACHA_PITY, 0).apply()
                _state.update { it.copy(gachaConsecutiveDuplicates = 0) }
                grantLocalGachaPrizeInventory(
                    userId = prof.revenuecatAppUserId,
                    prizeId = result.prize.canonicalId,
                    nowMillis = now,
                    includeStackableFood = true
                )
            }
            emitAnalytics(
                "gacha_pull",
                mapOf(
                    "prize_id" to result.prize.canonicalId,
                    "rarity" to result.prize.rarity.rawValue,
                    "is_duplicate" to result.isDuplicate.toString(),
                    "via_voucher" to (curVouchers > 0).toString()
                )
            )
            result
        }
    }

    private suspend fun grantLocalGachaPrizeInventory(
        userId: String,
        prizeId: String,
        nowMillis: Long,
        includeStackableFood: Boolean
    ) {
        val canonical = GachaEngine.canonicalPrizeID(prizeId)
        val updatedOwned = loadStringSet(KEY_GACHA_OWNED) + canonical
        saveStringSet(KEY_GACHA_OWNED, updatedOwned)
        _state.update { it.copy(gachaOwnedIds = updatedOwned) }

        val isStackableFood = canonical == "gacha_ice_tea" || canonical == "gacha_aurora_muffin"
        if (!isStackableFood || includeStackableFood) {
            val curQty = commerceDao.getOwnedItem(userId, canonical)?.quantity ?: 0
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(
                    userId = userId,
                    itemID = canonical,
                    quantity = if (isStackableFood) curQty + 1 else max(1, curQty),
                    updatedAtEpochMillis = nowMillis
                )
            )
        }

        val prizeItem = _state.value.shopItems.firstOrNull { it.id == canonical }
        val isKeepsake = prizeItem?.kind == ShopItemKind.DECOR &&
            RoomDecorMetadata.parse(prizeItem.metadataJSON)?.resolvedSlot == RoomSlot.KEEPSAKE
        if (isKeepsake) {
            updatePenguinState { p ->
                if (RoomLayoutHelper.equippedItem(p.room, RoomSlot.KEEPSAKE).isBlank()) {
                    p.copy(room = RoomLayoutHelper.equip(p.room, RoomSlot.KEEPSAKE, canonical))
                } else {
                    p
                }
            }
        }
    }

    fun evaluateDailyQuestProgress(quest: DailyQuestDefinition): Int {
        val s = _state.value
        val today = DateKeys.day(System.currentTimeMillis())
        val todayEntries = s.recordedEntries.filter { it.entryDateKey == today }
        val todayDrops = s.standaloneJarDrops.filter { it.dayKey == today }
        return when (quest.kind) {
            DailyQuestKind.WRITE_JOURNAL -> todayEntries.size + todayDrops.size
            DailyQuestKind.PLACE_STICKER -> todayEntries.sumOf { e ->
                e.canvasDocument().items.count { it.type == "sticker" && it.isPreviewLocked != true }
            }
            DailyQuestKind.CARE_PENGUIN -> if (s.caredPenguinToday) 1 else 0
            DailyQuestKind.MOOD_CHECK_IN -> {
                val hasMoodEntry = todayEntries.any { it.moodStickerId.isNotBlank() }
                if (hasMoodEntry || todayDrops.isNotEmpty()) 1 else 0
            }
            DailyQuestKind.EXTRA_JOURNAL -> todayEntries.size + todayDrops.size
        }
    }

    fun evaluateAchievementProgress(ach: AchievementDefinition): Int {
        val s = _state.value
        return when (ach.metric) {
            AchievementMetric.TOTAL_ENTRIES -> s.recordedEntries.size
            AchievementMetric.UNIQUE_MOODS -> {
                val moods = s.recordedEntries.map { it.moodStickerId }.toSet() +
                    s.standaloneJarDrops.map { it.stickerId }.toSet()
                moods.size
            }
            AchievementMetric.STREAK_DAYS -> s.streakDays
            AchievementMetric.MIDNIGHT_ENTRY -> {
                val zone = ZoneId.systemDefault()
                val hasNight = s.recordedEntries.any {
                    Instant.ofEpochMilli(it.createdAtEpochMillis).atZone(zone).hour in 0..4
                }
                if (hasNight) 1 else 0
            }
            AchievementMetric.OWNED_COLLECTION -> {
                val nonStarterItems = s.ownedItemQuantities.count { it.value > 0 }
                s.ownedPackIds.size + nonStarterItems
            }
        }
    }

    fun unclaimedRewardCount(): Int {
        val s = _state.value
        val dailyCount = s.dailyQuests.count { q ->
            !s.claimedDailyQuestIdsToday.contains(q.id) && evaluateDailyQuestProgress(q) >= q.targetCount
        }
        val achCount = s.achievements.count { a ->
            !s.claimedAchievementIds.contains(a.id) && evaluateAchievementProgress(a) >= a.targetCount
        }
        return dailyCount + achCount
    }

    fun hasAnyUnclaimedQuestOrAchievement(): Boolean = unclaimedRewardCount() > 0

    fun dismissDay1Guide() {
        prefs.edit().putBoolean(KEY_DAY1_GUIDE_DISMISSED, true).apply()
        _state.update { it.copy(day1GuideDismissed = true) }
    }

    fun dismissCloudSyncNudge() {
        prefs.edit().putBoolean(KEY_CLOUD_SYNC_NUDGE_DISMISSED, true).apply()
        _state.update { it.copy(cloudSyncNudgeDismissed = true) }
    }

    fun shouldPresentWinback(nowMillis: Long = System.currentTimeMillis()): Boolean {
        val lastShown = prefs.getLong(KEY_WINBACK_LAST_SHOWN_AT, 0L).takeIf { it > 0L }
        return com.peelpage.penguinjournal.core.domain.pricing.PaywallPricingPolicy.shouldShowWinback(
            isPro = _state.value.isPro,
            lastShownAtMillis = lastShown,
            nowEpochMillis = nowMillis,
            cooldownDays = paywallConfig.winbackCooldownDays.coerceAtLeast(1).toLong()
        )
    }

    fun markWinbackPresented(nowMillis: Long = System.currentTimeMillis()) {
        prefs.edit().putLong(KEY_WINBACK_LAST_SHOWN_AT, nowMillis).apply()
    }

    suspend fun verifyAndGrantStarterPack(
        purchaseToken: String
    ): ProReceiptVerificationResult? = withContext(Dispatchers.IO) {
        if (!remoteClient.isConfigured) {
            grantStarterPackIfNeeded(forceRemoteSynced = true)
            return@withContext null
        }
        val result = remoteClient.syncClientProStatusDetailed(
            productId = STARTER_PACK_PRODUCT_ID,
            purchaseToken = purchaseToken
        )
        if (result.isVerified && result.active != false) {
            grantStarterPackIfNeeded(forceRemoteSynced = true)
            refreshRemote()
        }
        result
    }

    suspend fun grantStarterPackIfNeeded(forceRemoteSynced: Boolean = true): Boolean = withContext(Dispatchers.IO) {
        val prof = commerceDao.getProfile() ?: return@withContext false
        val uid = prof.revenuecatAppUserId
        val key = scopedPrefKey(KEY_STARTER_PACK_CLAIMED, uid)
        if (prefs.getBoolean(key, false)) return@withContext false

        val grant = FishGrant(
            delta = STARTER_PACK_BONUS_FISH,
            reasonType = "starter_pack",
            idempotencyKey = "starter_pack:$uid",
            refID = STARTER_PACK_PRODUCT_ID
        )
        applyFishGrantInternal(grant, forceRemoteSynced = forceRemoteSynced)
        grantSingleOwnedItemInternal(STARTER_PACK_OUTFIT_ID)
        grantSingleOwnedItemInternal(STARTER_PACK_VOUCHER_ID)
        prefs.edit().putBoolean(key, true).apply()
        _state.update { it.copy(starterPackClaimed = true) }
        true
    }

    suspend fun claimDailyQuest(quest: DailyQuestDefinition): Int = withContext(Dispatchers.IO) {
        if (evaluateDailyQuestProgress(quest) < quest.targetCount) return@withContext 0
        val today = DateKeys.day(System.currentTimeMillis())
        val key = "$KEY_CLAIMED_DAILY_PREFIX$today"
        val claimed = loadStringSet(key)
        if (claimed.contains(quest.id)) return@withContext 0

        val uid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        val grant = FishGrant(
            delta = quest.rewardFish,
            reasonType = "quest",
            idempotencyKey = "quest:$uid:$today:${quest.id}",
            refID = "$today:${quest.id}"
        )
        val delta = applyFishGrantInternal(grant)
        val next = claimed + quest.id
        saveStringSet(key, next)
        _state.update { it.copy(claimedDailyQuestIdsToday = next) }
        if (delta > 0) {
            flushPendingRewardsAsync()
        }
        delta
    }

    suspend fun claimAchievement(ach: AchievementDefinition): Int = withContext(Dispatchers.IO) {
        if (evaluateAchievementProgress(ach) < ach.targetCount) return@withContext 0
        val claimed = loadStringSet(KEY_CLAIMED_ACHIEVEMENTS)
        if (claimed.contains(ach.id)) return@withContext 0

        val uid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        val grant = FishGrant(
            delta = ach.rewardFish,
            reasonType = "achievement",
            idempotencyKey = "achievement:$uid:${ach.id}",
            refID = ach.id
        )
        val delta = applyFishGrantInternal(grant)
        val next = claimed + ach.id
        saveStringSet(KEY_CLAIMED_ACHIEVEMENTS, next)
        _state.update { it.copy(claimedAchievementIds = next) }
        if (delta > 0) {
            flushPendingRewardsAsync()
        }
        delta
    }

    suspend fun claimSeasonalEventTier(tierNumber: Int, proTrack: Boolean): Int = withContext(Dispatchers.IO) {
        val s = _state.value
        val tier = s.seasonalEvent.tiers.firstOrNull { it.tier == tierNumber } ?: return@withContext 0
        if (proTrack) {
            if (!SeasonalEventEngine.canClaimPro(tier, s.seasonalProgress, s.isPro)) return@withContext 0
        } else {
            if (!SeasonalEventEngine.canClaimFree(tier, s.seasonalProgress)) return@withContext 0
        }

        val fish = if (proTrack) tier.proRewardFish else tier.freeRewardFish
        val expectedItemId = if (proTrack) tier.proRewardItemID else tier.freeRewardItemID
        val trackTag = if (proTrack) "pro" else "free"
        val uid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        val idempotencyKey = "event:$uid:${s.seasonalEvent.id}:$trackTag:$tierNumber"

        if (remoteClient.isConfigured) {
            val res = remoteClient.claimEventTier(
                eventId = s.seasonalEvent.id,
                tier = tierNumber,
                track = trackTag,
                idempotencyKey = idempotencyKey
            )
            if (res.isSuccess && res.body != null) {
                val dto = runCatching {
                    remoteClient.json.decodeFromString<ClaimEventTierRpcResponseDto>(res.body)
                }.getOrNull()
                if (dto?.fishBalance != null) {
                    remoteSync.updateReconciledBalance(dto.fishBalance)
                }
                val grantedItemId = dto?.itemId?.takeIf { it.isNotBlank() } ?: expectedItemId
                grantSingleOwnedItemInternal(grantedItemId)
                markEventTierClaimedLocal(s.seasonalEvent.id, tierNumber, proTrack)
                remoteClient.fetchUserLedger()?.let { rows ->
                    commerceDao.getProfile()?.let { prof ->
                        remoteSync.applyRemoteLedger(prof.revenuecatAppUserId, rows)
                    }
                }
                return@withContext dto?.delta ?: fish
            }
            if (!res.networkFailed) {
                _state.update { it.copy(shopError = res.body ?: "Event tier claim failed") }
                return@withContext 0
            }
        }

        val earned = applyFishGrantInternal(
            FishGrant(
                delta = fish,
                reasonType = "seasonal_event",
                idempotencyKey = idempotencyKey,
                refID = "${s.seasonalEvent.id}:$tierNumber"
            )
        )
        grantSingleOwnedItemInternal(expectedItemId)
        markEventTierClaimedLocal(s.seasonalEvent.id, tierNumber, proTrack)
        if (earned > 0) {
            flushPendingRewardsAsync()
        }
        earned
    }

    private fun markEventTierClaimedLocal(eventId: String, tierNumber: Int, proTrack: Boolean) {
        val prefKey = if (proTrack) "${KEY_EVENT_PRO_PREFIX}$eventId" else "${KEY_EVENT_FREE_PREFIX}$eventId"
        val nextSet = loadIntSet(prefKey) + tierNumber
        saveIntSet(prefKey, nextSet)
        _state.update { cur ->
            cur.copy(
                seasonalProgress = if (proTrack) {
                    cur.seasonalProgress.copy(claimedProTiers = nextSet)
                } else {
                    cur.seasonalProgress.copy(claimedFreeTiers = nextSet)
                }
            )
        }
    }

    private suspend fun grantSingleOwnedItemInternal(itemId: String?) {
        if (itemId.isNullOrBlank()) return
        val prof = commerceDao.getProfile() ?: return
        val itemDef = _state.value.shopItems.firstOrNull { it.id == itemId }
        val cur = commerceDao.getOwnedItem(prof.revenuecatAppUserId, itemId)?.quantity ?: 0
        val next = if (itemDef?.stackable == true) cur + 1 else max(1, cur)
        commerceDao.upsertOwnedItem(
            OwnedItemEntity(prof.revenuecatAppUserId, itemId, next, System.currentTimeMillis())
        )
    }

    suspend fun claimOrMarkMailboxLetter(letterId: String): Int = withContext(Dispatchers.IO) {
        val currentLetters = _state.value.mailboxLetters
        val target = currentLetters.firstOrNull { it.id == letterId } ?: return@withContext 0
        val uid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        var fishGranted = 0
        val hasGift = target.giftFish > 0 || !target.giftItemID.isNullOrBlank()

        if (!target.giftClaimed && hasGift) {
            if (remoteClient.isConfigured && isValidUuid(letterId)) {
                val res = remoteClient.claimAnnouncementGift(
                    announcementId = letterId,
                    idempotencyKey = "mail:gift:$uid:$letterId"
                )
                if (!res.isSuccess) {
                    _state.update { it.copy(shopError = res.body ?: "Mailbox gift claim failed") }
                    return@withContext 0
                }
                val dto = res.body?.let {
                    runCatching { remoteClient.json.decodeFromString<ClaimAnnouncementGiftRpcResponseDto>(it) }.getOrNull()
                }
                if (dto?.fishBalance != null) {
                    remoteSync.updateReconciledBalance(dto.fishBalance)
                }
                val itemId = dto?.giftItemId?.takeIf { it.isNotBlank() } ?: target.giftItemID
                grantSingleOwnedItemInternal(itemId)
                fishGranted = dto?.giftFish ?: target.giftFish
                remoteClient.fetchUserLedger()?.let { rows ->
                    if (uid.isNotBlank()) remoteSync.applyRemoteLedger(uid, rows)
                }
            } else {
                if (target.giftFish > 0) {
                    fishGranted = applyFishGrantInternal(
                        FishGrant(
                            delta = target.giftFish,
                            reasonType = "announcement_gift",
                            idempotencyKey = "mail_gift:$letterId",
                            refID = letterId
                        )
                    )
                }
                grantSingleOwnedItemInternal(target.giftItemID)
            }
            recordMailboxClaimedId(letterId, uid)
        }

        recordMailboxReadId(letterId, uid)
        val updated = currentLetters.map {
            if (it.id == letterId) it.copy(isRead = true, giftClaimed = true) else it
        }
        saveMailboxLetters(updated)
        _state.update { it.copy(mailboxLetters = updated) }
        fishGranted
    }

    suspend fun grantAdFishTopUp(): Int = withContext(Dispatchers.IO) {
        val today = DateKeys.day(System.currentTimeMillis())
        claimRuleRewardInternal(
            reason = RewardCalculator.AD_FISH_TOPUP_REASON,
            refID = "$today:${UUID.randomUUID()}"
        )
    }

    suspend fun billingAccountId(): String? = withContext(Dispatchers.IO) {
        if (remoteClient.isConfigured) {
            remoteClient.ensureAuthenticatedSession()?.userId
        } else {
            commerceDao.getProfile()?.revenuecatAppUserId?.takeIf { isValidUuid(it) }
        }
    }

    suspend fun acceptsBillingAccountId(accountId: String?): Boolean = withContext(Dispatchers.IO) {
        if (accountId.isNullOrBlank()) return@withContext true
        val normalized = accountId.trim().lowercase()
        val current = billingAccountId()?.trim()?.lowercase()
        if (current != null && normalized == current) return@withContext true
        if (cachedLinkedAccountAliases.contains(normalized)) return@withContext true
        val uid = current ?: commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        if (uid.isNotBlank()) {
            val savedAliases = loadStringSet(scopedPrefKey(KEY_LINKED_ALIASES, uid))
            if (savedAliases.contains(normalized)) {
                cachedLinkedAccountAliases = cachedLinkedAccountAliases + savedAliases
                return@withContext true
            }
        }
        false
    }

    suspend fun reportInappropriateAd(
        networkName: String?,
        placementId: String?,
        adFormat: String?,
        details: String? = null
    ): Boolean = withContext(Dispatchers.IO) {
        if (!remoteClient.isConfigured) return@withContext false
        remoteClient.reportInappropriateAd(
            networkName = networkName,
            placementId = placementId,
            adFormat = adFormat,
            details = details,
            appVersion = resolveAppVersionName()
        )
    }

    suspend fun verifyStoreProPurchase(
        productId: String,
        purchaseToken: String
    ): ProReceiptVerificationResult? = withContext(Dispatchers.IO) {
        if (!remoteClient.isConfigured) return@withContext null
        val result = remoteClient.syncClientProStatusDetailed(
            productId = productId,
            purchaseToken = purchaseToken
        )
        if (result.isVerified) {
            val uid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
            val resolvedProduct = result.productId?.takeIf { it.isNotBlank() } ?: productId
            if (uid.isNotBlank() && resolvedProduct.isNotBlank()) {
                prefs.edit()
                    .putString(scopedPrefKey(KEY_PRO_PRODUCT_ID, uid), resolvedProduct)
                    .remove(scopedPrefKey(KEY_PRO_LAST_EXPIRED_AT, uid))
                    .apply()
            }
        }
        result
    }

    suspend fun applyProEntitlement(
        proSource: String,
        expiresAtMillis: Long?,
        productId: String? = null,
        purchaseToken: String? = null,
        isAuthoritativeFullSync: Boolean = false,
        isAutoRenewing: Boolean = false,
        skipRemoteVerification: Boolean = false
    ) = withContext(Dispatchers.IO) {
        val prof = commerceDao.getProfile() ?: return@withContext
        val now = System.currentTimeMillis()
        localSubscriptionActive = true
        localSubscriptionProductId = productId
        localPurchaseToken = purchaseToken

        val uid = prof.revenuecatAppUserId
        val resolvedProduct = productId?.trim()?.takeIf { it.isNotEmpty() }
            ?: if (proSource == "lifetime") "peelpage.pro.lifetime" else null
        prefs.edit().apply {
            if (resolvedProduct != null) {
                putString(scopedPrefKey(KEY_PRO_PRODUCT_ID, uid), resolvedProduct)
            }
            putBoolean(scopedPrefKey(KEY_PRO_AUTO_RENEWING, uid), proSource != "lifetime" && isAutoRenewing)
            remove(scopedPrefKey(KEY_PRO_LAST_EXPIRED_AT, uid))
        }.apply()

        val updated = mergeProEntitlementProfile(
            profile = prof,
            proSource = proSource,
            expiresAtMillis = expiresAtMillis,
            isAuthoritativeFullSync = isAuthoritativeFullSync,
            nowEpochMillis = now
        )
        commerceDao.upsertProfile(updated)

        if (remoteClient.isConfigured) {
            val synced = if (skipRemoteVerification) {
                true
            } else {
                remoteClient.syncClientProStatus(
                    purchaseToken = purchaseToken,
                    productId = productId
                )
            }
            if (synced) {
                val curUid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
                remoteClient.fetchUserProfile(curUid)?.let { remoteProfile ->
                    remoteSync.applyRemoteProfile(remoteProfile, hasLocalSubscriptionEntitlement = true, nowEpochMillis = now)
                }
            }
        }
    }

    suspend fun revokeLocalStoreProEntitlement() = withContext(Dispatchers.IO) {
        localSubscriptionActive = false
        localSubscriptionProductId = null
        localPurchaseToken = null
        val prof = commerceDao.getProfile() ?: return@withContext
        val uid = prof.revenuecatAppUserId
        val wasStorePro = prof.isProFlag && shouldRevokeLocalStorePro(prof.proSource)
        prefs.edit().apply {
            remove(scopedPrefKey(KEY_PRO_PRODUCT_ID, uid))
            putBoolean(scopedPrefKey(KEY_PRO_AUTO_RENEWING, uid), false)
            if (wasStorePro) {
                val expiredAt = prof.proExpiresAtEpochMillis?.takeIf { it <= System.currentTimeMillis() }
                    ?: System.currentTimeMillis()
                putLong(scopedPrefKey(KEY_PRO_LAST_EXPIRED_AT, uid), expiredAt)
            }
        }.apply()
        val updated = revokeStoreProProfileIfApplicable(prof)
        if (updated != prof) {
            commerceDao.upsertProfile(updated)
        }
    }

    suspend fun linkAccount(
        subjectId: String,
        idToken: String? = null,
        provider: String = "google",
        nonce: String? = null
    ): Boolean = withContext(Dispatchers.IO) {
        val normalizedSubjectId = subjectId.trim()
        if (!PeelRemoteSyncCoordinator.isAuthenticLinkedSub(normalizedSubjectId)) return@withContext false
        if (idToken.isNullOrBlank() || !remoteClient.isConfigured) return@withContext false
        val prof = commerceDao.getProfile() ?: return@withContext false
        val previousSession = remoteClient.cachedSession()
        val wasAnonymous = !PeelRemoteSyncCoordinator.isAuthenticLinkedSub(prof.authSub)

        val session = remoteClient.signInWithIdToken(provider, idToken, nonce)
            ?: return@withContext false

        var mergedPreviousAccount = false
        if (wasAnonymous &&
            previousSession != null &&
            previousSession.userId.isNotBlank() &&
            previousSession.userId != session.userId &&
            previousSession.accessToken.isNotBlank()
        ) {
            mergedPreviousAccount = remoteClient.linkAnonymousAccount(previousSession.accessToken)
            if (mergedPreviousAccount) {
                val nextAliases = cachedLinkedAccountAliases + previousSession.userId.lowercase()
                cachedLinkedAccountAliases = nextAliases
                saveStringSet(scopedPrefKey(KEY_LINKED_ALIASES, session.userId), nextAliases)
            }
        }

        if (session.userId != prof.revenuecatAppUserId && !mergedPreviousAccount) {
            revokeLocalStoreProEntitlement()
        }
        remoteSync.alignLocalUserWithSession(session.userId)

        val currentProf = commerceDao.getProfile() ?: prof
        commerceDao.upsertProfile(currentProf.copy(authSub = normalizedSubjectId))
        remoteClient.hasLinkedIdentity = true

        val patchBody = buildJsonObject {
            put("locale", currentProf.locale)
        }.toString()
        remoteClient.patchUserProfile(session.userId, patchBody)
        refreshRemote()
        true
    }

    fun setLanguage(code: String) {
        if (code.isBlank()) return
        prefs.edit().putString(KEY_LANGUAGE, code).apply()
        _state.update { it.copy(languageCode = code) }
        scope.launch {
            val prof = commerceDao.getProfile()
            if (prof != null) {
                commerceDao.upsertProfile(prof.copy(locale = code))
                if (remoteClient.isConfigured && isValidUuid(prof.revenuecatAppUserId)) {
                    val patchBody = buildJsonObject {
                        put("locale", code)
                    }.toString()
                    remoteClient.patchUserProfile(prof.revenuecatAppUserId, patchBody)
                }
            }
            refreshWidgetSnapshotInternal()
        }
    }

    suspend fun setCloudSync(enabled: Boolean): Boolean = withContext(Dispatchers.IO) {
        // Android v1 stores journal pages strictly on-device; cross-device cloud backup is disabled.
        prefs.edit().putBoolean(KEY_CLOUD_SYNC, false).apply()
        _state.update {
            it.copy(
                cloudSyncEnabled = false,
                cloudSyncError = null
            )
        }
        !enabled
    }

    fun isLockEnabledInPrefs(): Boolean =
        prefs.getBoolean(KEY_LOCK_ON, false) && hasPinConfigured()

    fun configurePinLock(rawPin: String, biometricEnabled: Boolean) {
        val clean = rawPin.filter { it in '0'..'9' }
        if (clean.length !in 4..6) return
        val hash = PinHashUtil.hashPin(clean)
        prefs.edit()
            .remove(KEY_PIN_SALT)
            .putString(KEY_PIN_HASH, hash)
            .putInt(KEY_PIN_LEN, clean.length)
            .putBoolean(KEY_LOCK_ON, true)
            .putBoolean(KEY_BIOMETRIC_ON, biometricEnabled)
            .apply()
        _state.update {
            it.copy(
                isLockEnabled = true,
                isBiometricEnabled = biometricEnabled,
                pinLength = clean.length
            )
        }
        scope.launch { refreshWidgetSnapshotInternal() }
    }

    fun setBiometricLockEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_BIOMETRIC_ON, enabled).apply()
        _state.update { it.copy(isBiometricEnabled = enabled) }
    }

    fun remainingPinLockoutSeconds(nowMillis: Long = System.currentTimeMillis()): Int {
        val lockoutUntil = prefs.getLong(KEY_PIN_LOCKOUT_UNTIL, 0L)
        if (lockoutUntil <= nowMillis) return 0
        return (((lockoutUntil - nowMillis) + 999L) / 1000L).toInt()
    }

    fun recordPinFailure(nowMillis: Long = System.currentTimeMillis()): Int {
        val attempts = prefs.getInt(KEY_PIN_FAILED_ATTEMPTS, 0) + 1
        val cooldownSeconds = when {
            attempts >= 10 -> 900
            attempts >= 8 -> 300
            attempts >= 5 -> 30
            else -> 0
        }
        val editor = prefs.edit().putInt(KEY_PIN_FAILED_ATTEMPTS, attempts)
        if (cooldownSeconds > 0) {
            editor.putLong(KEY_PIN_LOCKOUT_UNTIL, nowMillis + cooldownSeconds * 1000L)
        }
        editor.apply()
        return cooldownSeconds
    }

    fun resetPinFailures() {
        prefs.edit()
            .remove(KEY_PIN_FAILED_ATTEMPTS)
            .remove(KEY_PIN_LOCKOUT_UNTIL)
            .apply()
    }

    fun verifyPin(rawInput: String): Boolean {
        if (remainingPinLockoutSeconds() > 0) return false
        val expected = prefs.getString(KEY_PIN_HASH, null) ?: return false
        val legacySalt = prefs.getString(KEY_PIN_SALT, null)
        val result = PinHashUtil.verifyPin(
            rawInput = rawInput,
            storedHash = expected,
            legacySalt = legacySalt
        )
        if (result.matched && result.needsUpgrade) {
            val upgradedHash = PinHashUtil.hashPin(rawInput)
            prefs.edit()
                .remove(KEY_PIN_SALT)
                .putString(KEY_PIN_HASH, upgradedHash)
                .apply()
        }
        return result.matched
    }

    fun disablePinLock() {
        prefs.edit()
            .remove(KEY_PIN_SALT)
            .remove(KEY_PIN_HASH)
            .putBoolean(KEY_LOCK_ON, false)
            .putBoolean(KEY_BIOMETRIC_ON, false)
            .apply()
        _state.update {
            it.copy(
                isLockEnabled = false,
                isBiometricEnabled = false,
                isLocked = false,
                isPrivacyShieldActive = false
            )
        }
        scope.launch { refreshWidgetSnapshotInternal() }
    }

    fun unlockApp() {
        _state.update { it.copy(isLocked = false, isPrivacyShieldActive = false) }
    }

    fun lockAppIfEnabled() {
        if (_state.value.isLockEnabled && hasPinConfigured()) {
            _state.update { it.copy(isLocked = true, isPrivacyShieldActive = false) }
        }
    }

    fun setPrivacyShield(active: Boolean) {
        if (_state.value.isLockEnabled) {
            _state.update { it.copy(isPrivacyShieldActive = active) }
        }
    }

    fun setReminderConfig(enabled: Boolean, hour: Int, minute: Int, adventureEnabled: Boolean) {
        prefs.edit()
            .putBoolean(KEY_REMINDERS_ON, enabled)
            .putInt(KEY_REMINDER_HOUR, hour)
            .putInt(KEY_REMINDER_MINUTE, minute)
            .putBoolean(KEY_REMINDER_ADVENTURE, adventureEnabled)
            .apply()
        _state.update {
            it.copy(
                remindersEnabled = enabled,
                reminderHour = hour,
                reminderMinute = minute,
                adventureReminderEnabled = adventureEnabled
            )
        }
    }

    fun setAnalyticsOptOut(optOut: Boolean) {
        prefs.edit().putBoolean(KEY_ANALYTICS_OPT_OUT, optOut).apply()
        _state.update { it.copy(analyticsOptOut = optOut) }
    }

    fun setPenguinNoteAiEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_AI_NOTE_ON, enabled).apply()
        _state.update { it.copy(penguinNoteAiEnabled = enabled) }
    }

    fun setDeviceAiSupported(supported: Boolean) {
        _state.update { it.copy(isAiSupportedOnDevice = supported) }
    }

    suspend fun eraseAllLocalJournals() = withContext(Dispatchers.IO) {
        journalDao.eraseAllLocalJournalData()
        File(appContext.filesDir, "JournalPhotos").deleteRecursively()
        backupManager.vaultFile.delete()
        File(appContext.filesDir, "private_cloud_vault").deleteRecursively()
        File(appContext.cacheDir, "exports").deleteRecursively()
        refreshWidgetSnapshotInternal()
    }

    suspend fun deleteCloudAccount(): Boolean = withContext(Dispatchers.IO) {
        if (remoteClient.isConfigured) {
            val ok = remoteClient.deleteCloudAccount()
            if (!ok) return@withContext false
        }
        val oldUid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        remoteClient.clearSession()
        localSubscriptionActive = false
        localSubscriptionProductId = null
        localPurchaseToken = null
        commerceDao.deleteAllLedger()
        commerceDao.deleteAllOwnedItems()
        commerceDao.deleteAllOwnedPacks()
        commerceDao.deleteAllProfiles()

        val editor = prefs.edit()
        if (oldUid.isNotBlank()) {
            editor
                .remove(scopedPrefKey(KEY_STARTER_PACK_CLAIMED, oldUid))
                .remove(scopedPrefKey(KEY_PRO_PRODUCT_ID, oldUid))
                .remove(scopedPrefKey(KEY_PRO_AUTO_RENEWING, oldUid))
                .remove(scopedPrefKey(KEY_PRO_LAST_EXPIRED_AT, oldUid))
                .remove(scopedPrefKey(KEY_LAST_CLAIMED_GIFT_LEVEL, oldUid))
                .remove(scopedPrefKey(KEY_LINKED_ALIASES, oldUid))
        }
        cachedLinkedAccountAliases = emptySet()
        editor
            .remove(KEY_GACHA_OWNED)
            .remove(KEY_GACHA_PITY)
            .remove(KEY_CLOUD_SYNC)
            .remove(KEY_WINBACK_LAST_SHOWN_AT)
            .remove(KEY_FROZEN_DATES)
            .remove(KEY_CLAIMED_ACHIEVEMENTS)
            .remove(KEY_CLAIMED_PRO_MONTHS)
            .remove(KEY_CLAIMED_JAR_MONTHS)
            .apply()

        val freshUid = UUID.randomUUID().toString().lowercase()
        val lang = _state.value.languageCode
        val freshProfile = CommerceProfileEntity(
            revenuecatAppUserId = freshUid,
            displayCode = DisplayCode.make(),
            fishBalance = economyRules.welcomeBonusFish,
            locale = lang,
            welcomeGranted = true,
            penguinStateJSON = PenguinState().encodeJSON()
        )
        commerceDao.upsertProfile(freshProfile)
        claimFreePacksInternal(freshUid, _state.value.catalogPacks)
        _state.update {
            it.copy(
                starterPackClaimed = false,
                cloudSyncEnabled = false,
                gachaOwnedIds = emptySet(),
                gachaConsecutiveDuplicates = 0,
                claimedAchievementIds = emptySet(),
                claimedProPerkMonths = emptySet(),
                claimedMoodJarMonths = emptySet(),
                frozenDates = emptySet(),
                friendsSnapshot = FriendsSnapshot(isRemoteConfigured = remoteClient.isConfigured)
            )
        }
        refreshWidgetSnapshotInternal()
        true
    }

    private suspend fun updatePenguinState(transform: (PenguinState) -> PenguinState) {
        val prof = commerceDao.getProfile() ?: return
        val current = PenguinState.decodeJSON(prof.penguinStateJSON)
        val updated = transform(current).normalized()
        val encoded = updated.encodeJSON()
        commerceDao.upsertProfile(prof.copy(penguinStateJSON = encoded))
        if (remoteClient.isConfigured) {
            pendingPenguinSaveJob?.cancel()
            pendingPenguinSaveJob = scope.launch {
                delay(PENGUIN_STATE_SAVE_DEBOUNCE_MILLIS)
                remoteClient.savePenguinState(encoded)
            }
        }
    }

    private suspend fun consumeOwnedItemAndSync(userId: String, itemId: String, amount: Int, refContext: String) {
        consumeOwnedItemInternal(userId, itemId, amount)
        if (remoteClient.isConfigured) {
            scope.launch {
                val res = remoteClient.consumeShopItem(
                    itemId = itemId,
                    quantity = amount,
                    idempotencyKey = "consume:$itemId:${UUID.randomUUID()}",
                    refId = refContext
                )
                if (res.isSuccess && res.body != null) {
                    runCatching {
                        remoteClient.json.decodeFromString<com.peelpage.penguinjournal.core.data.supabase.ConsumeItemRpcResponseDto>(res.body)
                    }.getOrNull()?.let { dto ->
                        setExactOwnedItemQuantityInternal(userId, itemId, dto.quantity)
                    }
                }
            }
        }
    }

    private suspend fun setExactOwnedItemQuantityInternal(userId: String, itemId: String, quantity: Int) {
        if (quantity <= 0) {
            commerceDao.deleteOwnedItem(userId, itemId)
        } else {
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(userId, itemId, quantity, System.currentTimeMillis())
            )
        }
    }

    private suspend fun consumeOwnedItemInternal(userId: String, itemId: String, amount: Int) {
        val existing = commerceDao.getOwnedItem(userId, itemId) ?: return
        val next = existing.quantity - amount
        if (next <= 0) {
            commerceDao.deleteOwnedItem(userId, itemId)
        } else {
            commerceDao.upsertOwnedItem(existing.copy(quantity = next, updatedAtEpochMillis = System.currentTimeMillis()))
        }
    }

    private suspend fun claimRuleRewardInternal(
        reason: String,
        refID: String,
        customAmount: Int? = null
    ): Int {
        val today = DateKeys.day(System.currentTimeMillis())
        val curUid = commerceDao.getProfile()?.revenuecatAppUserId.orEmpty()
        val allLedger = commerceDao.getAllLedgerSnapshot().filter {
            it.userId.isBlank() || curUid.isBlank() || it.userId == curUid
        }
        val earnedToday = allLedger
            .filter { it.reasonType == reason && DateKeys.day(it.createdAtEpochMillis) == today }
            .sumOf { max(0, it.delta) }
        val isOneTimePerRef = reason == "achievement" || reason == "mood_jar"
        val uidPrefix = if (curUid.isNotBlank()) "$curUid:" else ""
        val key = if (isOneTimePerRef) "reward:$uidPrefix$reason:$refID" else "reward:$uidPrefix$reason:$today:$refID"
        val already = allLedger.any { it.idempotencyKey == key } ||
            (isOneTimePerRef && refID.isNotBlank() && allLedger.any { it.refID == refID && it.delta > 0 })
        val effectiveRules = if (customAmount != null && customAmount > 0) {
            val copy = rewardRules.rules.toMutableMap()
            val existingCap = copy[reason]?.dailyCap ?: max(customAmount, 500)
            copy[reason] = RewardRule(amount = customAmount, dailyCap = max(existingCap, customAmount))
            RewardRules(copy)
        } else {
            rewardRules
        }
        val grant = effectiveRules.decide(reason, refID, earnedToday, already, key) ?: return 0
        val granted = applyFishGrantInternal(grant)
        if (granted > 0) {
            flushPendingRewardsAsync()
        }
        return granted
    }

    private suspend fun applyFishGrantInternal(
        grant: FishGrant,
        forceRemoteSynced: Boolean = false
    ): Int = ledgerMutex.withLock {
        if (grant.delta <= 0) return@withLock 0
        val prof = commerceDao.getProfile() ?: return@withLock 0
        if (commerceDao.getLedgerByKey(grant.idempotencyKey) != null) return@withLock 0
        val newBal = prof.fishBalance + grant.delta
        val rowId = commerceDao.insertLedgerIgnore(
            FishLedgerEntity(
                idempotencyKey = grant.idempotencyKey,
                userId = prof.revenuecatAppUserId,
                delta = grant.delta,
                balanceAfter = newBal,
                reasonType = grant.reasonType,
                refID = grant.refID,
                remoteSynced = forceRemoteSynced || !remoteClient.isConfigured
            )
        )
        if (rowId == -1L) return@withLock 0
        commerceDao.upsertProfile(prof.copy(fishBalance = newBal))
        grant.delta
    }

    private fun refreshWidgetSnapshotInternal() {
        val s = _state.value
        if (!s.isInitialized) return
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        val recorded = s.recordedEntries
        val drops = s.standaloneJarDrops
        val wroteToday = recorded.any { it.entryDateKey == today } || drops.any { it.dayKey == today }

        val weekMoods = (6 downTo 0).mapNotNull { offset ->
            val dayKey = DateKeys.addingDays(today, -offset) ?: return@mapNotNull null
            val latestEntry = recorded.filter { it.entryDateKey == dayKey }.maxByOrNull { it.updatedAtEpochMillis }
            val latestDrop = drops.filter { it.dayKey == dayKey }.maxByOrNull { it.createdAtEpochMillis }
            val stickerId = when {
                latestEntry != null && latestDrop != null ->
                    if (latestDrop.createdAtEpochMillis > latestEntry.updatedAtEpochMillis) {
                        latestDrop.stickerId
                    } else {
                        latestEntry.moodStickerId
                    }
                latestEntry != null -> latestEntry.moodStickerId
                latestDrop != null -> latestDrop.stickerId
                else -> null
            }
            WidgetDayMood(
                dayKey = dayKey,
                weekdayLabel = WidgetSnapshotStore.shortWeekdayLabel(dayKey, s.languageCode),
                moodEmoji = stickerId?.let { WidgetSnapshotStore.moodToken(it) } ?: "none",
                hasEntry = stickerId != null
            )
        }

        val memoryLine = if (s.isLockEnabled && hasPinConfigured()) {
            lockedMemoryRedactionProvider?.invoke(s.languageCode) ?: "Locked"
        } else {
            val latest = recorded.maxByOrNull { it.updatedAtEpochMillis }
            val candidate = latest?.title?.trim()?.takeIf { it.isNotEmpty() }
                ?: latest?.displayPreviewText?.replace("\n", " ")?.trim()?.takeIf { it.isNotEmpty() }
            candidate?.take(96) ?: (fallbackMemoryProvider?.invoke(s.languageCode) ?: "")
        }

        val existingSnap = WidgetSnapshotStore.load(appContext)
        val appPets = if (s.penguinState.lastPetDay == today) s.penguinState.clampedPetCountToday else 0
        val widgetPets = if (existingSnap.lastPetDay == today) existingSnap.petCountToday else 0

        WidgetSnapshotStore.save(
            appContext,
            WidgetSnapshot(
                updatedAtEpochMillis = now,
                penguinName = s.penguinDisplayName,
                penguinMood = PenguinCare.effectiveMood(s.penguinState, now).rawValue,
                penguinLevel = s.levelProgress.level,
                hunger = s.effectiveHunger,
                fishBalance = s.fishBalance,
                wroteToday = wroteToday,
                streakDays = s.streakDays,
                petCountToday = max(appPets, widgetPets),
                lastPetDay = today,
                weekMoods = weekMoods,
                memoryLine = memoryLine,
                quietMode = s.penguinState.quietMode,
                languageCode = s.languageCode
            )
        )
    }

    private fun hasPinConfigured(): Boolean =
        !prefs.getString(KEY_PIN_HASH, null).isNullOrBlank()

    private fun resolveInitialLanguage(): String {
        val code = Locale.getDefault().language.lowercase()
        if (code.startsWith("zh")) return "zh"
        return if (code in listOf("en", "ja", "ko", "de", "fr", "es")) code else "en"
    }

    private fun loadStringSet(key: String): Set<String> =
        prefs.getStringSet(key, emptySet())?.toSet().orEmpty()

    private fun saveStringSet(key: String, values: Set<String>) {
        prefs.edit().putStringSet(key, HashSet(values)).apply()
    }

    private fun loadIntSet(key: String): Set<Int> =
        loadStringSet(key).mapNotNull { it.toIntOrNull() }.toSet()

    private fun saveIntSet(key: String, values: Set<Int>) {
        saveStringSet(key, values.map { it.toString() }.toSet())
    }

    private fun loadInitialMailboxLetters(nowMillis: Long): List<AnnouncementLetter> {
        val raw = prefs.getString(KEY_MAILBOX_JSON, null)
        if (!raw.isNullOrBlank()) {
            runCatching {
                val cached = json.decodeFromString<List<AnnouncementLetter>>(raw)
                if (!remoteClient.isConfigured) return cached
                return cached.filter { isValidUuid(it.id) }
            }
        }
        if (remoteClient.isConfigured) {
            return emptyList()
        }
        val initial = AnnouncementLetter.bundledWelcomeLetters(nowMillis)
        saveMailboxLetters(initial)
        return initial
    }

    private fun scopedPrefKey(baseKey: String, userId: String): String =
        if (userId.isBlank()) baseKey else "$baseKey.$userId"

    private fun recordMailboxReadId(letterId: String, userId: String) {
        val key = scopedPrefKey(KEY_MAILBOX_READ_IDS, userId)
        saveStringSet(key, loadStringSet(key) + letterId.lowercase())
    }

    private fun recordMailboxClaimedId(letterId: String, userId: String) {
        val key = scopedPrefKey(KEY_MAILBOX_CLAIMED_IDS, userId)
        saveStringSet(key, loadStringSet(key) + letterId.lowercase())
    }

    private fun isValidUuid(value: String): Boolean =
        runCatching { UUID.fromString(value.trim()) != null }.getOrDefault(false)

    private fun saveMailboxLetters(letters: List<AnnouncementLetter>) {
        prefs.edit().putString(KEY_MAILBOX_JSON, json.encodeToString(letters)).apply()
    }

    private fun loadCustomStickers(): List<CustomStickerEntry> {
        val file = File(appContext.filesDir, "custom_stickers.json")
        if (!file.isFile) return emptyList()
        return runCatching { json.decodeFromString<List<CustomStickerEntry>>(file.readText()) }.getOrDefault(emptyList())
    }

    private fun saveCustomStickers(list: List<CustomStickerEntry>) {
        File(appContext.filesDir, "custom_stickers.json").writeText(json.encodeToString(list))
    }

    private fun loadCollageCombos(): List<CollageComboEntry> {
        val file = File(appContext.filesDir, "collage_combos.json")
        if (!file.isFile) return emptyList()
        return runCatching { json.decodeFromString<List<CollageComboEntry>>(file.readText()) }.getOrDefault(emptyList())
    }

    private fun saveCollageCombos(list: List<CollageComboEntry>) {
        File(appContext.filesDir, "collage_combos.json").writeText(json.encodeToString(list))
    }

    private fun scaleDownBitmap(src: Bitmap, maxEdge: Int): Bitmap {
        val longest = max(src.width, src.height)
        if (longest <= maxEdge || longest <= 0) return src
        val ratio = maxEdge.toFloat() / longest.toFloat()
        val w = max(1, (src.width * ratio).toInt())
        val h = max(1, (src.height * ratio).toInt())
        return Bitmap.createScaledBitmap(src, w, h, true)
    }

    companion object {
        private const val APP_VERSION_NUMBER = "2.2.3"
        private const val KEY_LANGUAGE = "peel.language"
        private const val KEY_GACHA_OWNED = "peel.progress.gacha.owned"
        private const val KEY_GACHA_PITY = "peel.progress.gacha.pity"
        private const val KEY_DAY1_GUIDE_DISMISSED = "peel.home.day1GuideDismissed"
        private const val KEY_CLOUD_SYNC_NUDGE_DISMISSED = "peel.home.cloudSyncNudgeDismissed"
        private const val KEY_WINBACK_LAST_SHOWN_AT = "peel.paywall.winbackLastShownAt"
        private const val KEY_STARTER_PACK_CLAIMED = "peel.starterPack.claimed"
        private const val STARTER_PACK_PRODUCT_ID = "peelpage.pack.starter"
        private const val STARTER_PACK_OUTFIT_ID = "outfit_head_beret"
        private const val STARTER_PACK_VOUCHER_ID = "item_gacha_voucher"
        private const val STARTER_PACK_BONUS_FISH = 150
        private const val KEY_FROZEN_DATES = "peel.progress.streak.frozenDates"
        private const val KEY_CLAIMED_DAILY_PREFIX = "peel.quests.daily."
        private const val KEY_CLAIMED_ACHIEVEMENTS = "peel.quests.achievements"
        private const val KEY_CLAIMED_PRO_MONTHS = "peel.pro.monthly.claimed"
        private const val KEY_CLAIMED_JAR_MONTHS = "peel.jar.monthly.claimed"
        private const val KEY_LAST_CARE_DAY = "peel.penguin.care.day"
        private const val KEY_LAST_CLAIMED_GIFT_LEVEL = "peel.penguin.gift.level"
        private const val KEY_RETURN_DISMISSED_DAY = "peel.penguin.return.dismissed"
        private const val KEY_EVENT_FREE_PREFIX = "peel.event.free."
        private const val KEY_EVENT_PRO_PREFIX = "peel.event.pro."
        private const val KEY_MAILBOX_JSON = "peel.mailbox.letters"
        private const val KEY_MAILBOX_READ_IDS = "peel.world.mailbox.readIDs"
        private const val KEY_MAILBOX_CLAIMED_IDS = "peel.world.mailbox.claimedIDs"
        private const val KEY_CLOUD_SYNC = "peel.icloud"
        private const val KEY_LOCK_ON = "peel.lock.on"
        private const val KEY_BIOMETRIC_ON = "peel.face.on"
        private const val KEY_PIN_LEN = "peel.lock.pinLength"
        private const val KEY_PIN_SALT = "peel.lock.pinSalt"
        private const val KEY_PIN_HASH = "peel.lock.pinHash"
        private const val KEY_PIN_FAILED_ATTEMPTS = "peel.lock.failedAttempts"
        private const val KEY_PIN_LOCKOUT_UNTIL = "peel.lock.lockoutUntil"
        private const val PENGUIN_STATE_SAVE_DEBOUNCE_MILLIS = 1500L
        private val CUSTOM_STICKER_FILENAME_REGEX = Regex("^[0-9a-fA-F-]+\\.png$")
        private const val KEY_REMINDERS_ON = "peel.notif.enabled"
        private const val KEY_REMINDER_HOUR = "peel.notif.hour"
        private const val KEY_REMINDER_MINUTE = "peel.notif.minute"
        private const val KEY_REMINDER_ADVENTURE = "peel.notif.adventure"
        private const val KEY_ANALYTICS_OPT_OUT = "peel.analytics.optOut"
        private const val KEY_AI_NOTE_ON = "peel.ai.penguinNote.enabled"
        private const val KEY_PRO_PRODUCT_ID = "peel.pro.productId"
        private const val KEY_PRO_AUTO_RENEWING = "peel.pro.autoRenewing"
        private const val KEY_PRO_LAST_EXPIRED_AT = "peel.pro.lastExpiredAt"
        private const val KEY_LINKED_ALIASES = "peel.account.linkedAliases"

        fun mergeProEntitlementProfile(
            profile: CommerceProfileEntity,
            proSource: String,
            expiresAtMillis: Long?,
            isAuthoritativeFullSync: Boolean,
            nowEpochMillis: Long
        ): CommerceProfileEntity {
            val alreadyLifetime = !isAuthoritativeFullSync &&
                profile.isProFlag &&
                profile.proSource == "lifetime" &&
                profile.proExpiresAtEpochMillis == null
            val incomingLifetime = proSource == "lifetime" || expiresAtMillis == null
            val activeAdminGrantOutlives = profile.proSource == "admin_grant" &&
                profile.isProFlag &&
                (profile.proExpiresAtEpochMillis == null ||
                    (expiresAtMillis != null && profile.proExpiresAtEpochMillis > max(nowEpochMillis, expiresAtMillis)))

            val nextSource: String
            val nextExpires: Long?
            if (alreadyLifetime || incomingLifetime) {
                nextSource = "lifetime"
                nextExpires = null
            } else if (activeAdminGrantOutlives) {
                nextSource = "admin_grant"
                nextExpires = profile.proExpiresAtEpochMillis
            } else {
                nextSource = proSource
                nextExpires = expiresAtMillis
            }

            return profile.copy(
                isProFlag = true,
                proSource = nextSource,
                proExpiresAtEpochMillis = nextExpires
            )
        }

        fun shouldRevokeLocalStorePro(proSource: String): Boolean {
            val normalized = proSource.trim().lowercase(Locale.US)
            return normalized == "subscription" || normalized == "lifetime"
        }

        fun revokeStoreProProfileIfApplicable(profile: CommerceProfileEntity): CommerceProfileEntity {
            if (!shouldRevokeLocalStorePro(profile.proSource)) return profile
            return profile.copy(
                isProFlag = false,
                proSource = "none",
                proExpiresAtEpochMillis = null
            )
        }
    }
}
