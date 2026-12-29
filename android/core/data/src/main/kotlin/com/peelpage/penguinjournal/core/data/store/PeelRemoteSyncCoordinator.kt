package com.peelpage.penguinjournal.core.data.store

import com.peelpage.penguinjournal.core.data.db.CommerceDao
import com.peelpage.penguinjournal.core.data.db.CommerceProfileEntity
import com.peelpage.penguinjournal.core.data.db.FishLedgerEntity
import com.peelpage.penguinjournal.core.data.db.OwnedItemEntity
import com.peelpage.penguinjournal.core.data.db.OwnedPackEntity
import com.peelpage.penguinjournal.core.data.supabase.AnnouncementLetter
import com.peelpage.penguinjournal.core.data.supabase.GachaPullRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.RemoteAnnouncementDto
import com.peelpage.penguinjournal.core.data.supabase.RemoteFishLedgerDto
import com.peelpage.penguinjournal.core.data.supabase.RemoteInventoryPackDto
import com.peelpage.penguinjournal.core.data.supabase.RemoteTimestamps
import com.peelpage.penguinjournal.core.data.supabase.RemoteUserItemDto
import com.peelpage.penguinjournal.core.data.supabase.RemoteUserProfileDto
import com.peelpage.penguinjournal.core.data.supabase.RewardRpcResponseDto
import com.peelpage.penguinjournal.core.data.supabase.SupabaseRemoteClient
import com.peelpage.penguinjournal.core.domain.economy.RewardCalculator
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.pricing.DualPrice
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.world.RoomBundleMetadata
import kotlin.math.max

class PeelRemoteSyncCoordinator internal constructor(
    private val commerceDao: CommerceDao,
    private val remoteClient: SupabaseRemoteClient
) {
    suspend fun alignLocalUserWithSession(sessionUserId: String): CommerceProfileEntity? {
        val profile = commerceDao.getProfile() ?: return null
        val previousRemoteUid = remoteClient.lastRemoteUserId()
        val oldLocalUid = profile.revenuecatAppUserId

        if (previousRemoteUid.isNotBlank() && previousRemoteUid != sessionUserId) {
            commerceDao.purgeLedgerNotMatchingUser(sessionUserId)
            commerceDao.purgeOwnedPacksNotMatchingUser(sessionUserId)
            commerceDao.purgeOwnedItemsNotMatchingUser(sessionUserId)
        } else if (oldLocalUid != sessionUserId) {
            migrateLocalRecordsToRemoteUser(oldLocalUid = oldLocalUid, newUserId = sessionUserId)
        }

        remoteClient.recordRemoteUserId(sessionUserId)
        return if (profile.revenuecatAppUserId != sessionUserId) {
            val updated = profile.copy(revenuecatAppUserId = sessionUserId)
            commerceDao.upsertProfile(updated)
            updated
        } else {
            profile
        }
    }

    private suspend fun migrateLocalRecordsToRemoteUser(oldLocalUid: String, newUserId: String) {
        val allLedger = commerceDao.getAllLedgerSnapshot()
        for (row in allLedger) {
            val isProvisionalWelcome = row.reasonType == RewardCalculator.WELCOME_REASON &&
                row.idempotencyKey != "welcome:$newUserId"
            if (isProvisionalWelcome) {
                commerceDao.deleteLedgerByKey(row.idempotencyKey)
            }
        }
        commerceDao.migrateLedgerUser(oldUserId = oldLocalUid, newUserId = newUserId)

        val oldPacks = commerceDao.getOwnedPacksSnapshot().filter { it.userId == oldLocalUid }
        for (pack in oldPacks) {
            commerceDao.upsertOwnedPack(pack.copy(userId = newUserId))
        }
        commerceDao.purgeOwnedPacksNotMatchingUser(newUserId)

        val oldItems = commerceDao.getOwnedItemsSnapshot().filter { it.userId == oldLocalUid }
        for (item in oldItems) {
            commerceDao.upsertOwnedItem(item.copy(userId = newUserId))
        }
        commerceDao.purgeOwnedItemsNotMatchingUser(newUserId)
    }

    suspend fun flushPendingLedger(
        onGachaPrizeGranted: suspend (prizeId: String) -> Unit
    ) {
        if (!remoteClient.isConfigured) return
        val profile = commerceDao.getProfile() ?: return
        val currentUid = profile.revenuecatAppUserId
        val unsynced = commerceDao.getUnsyncedLedger().filter {
            it.userId.isBlank() || it.userId == currentUid
        }
        if (unsynced.isEmpty()) return

        // Server handle_new_user already issues welcome_gift on signup; never replay via claim_reward.
        for (welcomeRow in unsynced.filter { it.reasonType == RewardCalculator.WELCOME_REASON }) {
            if (welcomeRow.idempotencyKey != "welcome:$currentUid") {
                commerceDao.deleteLedgerByKey(welcomeRow.idempotencyKey)
            } else {
                commerceDao.upsertLedger(welcomeRow.copy(remoteSynced = true))
            }
        }

        flushJournalAndStreakRows(unsynced)
        flushOfflineGachaRows(unsynced, onGachaPrizeGranted)
        flushGenericPositiveRewards(unsynced)
    }

    private suspend fun flushJournalAndStreakRows(unsynced: List<FishLedgerEntity>) {
        val journalRows = unsynced.filter {
            !it.remoteSynced && it.reasonType == RewardCalculator.JOURNAL_REASON
        }
        val streakRows = unsynced.filter {
            !it.remoteSynced && it.reasonType == RewardCalculator.STREAK_REASON
        }
        val seenEntries = HashSet<String>()

        for (row in journalRows) {
            val parts = row.idempotencyKey.split(":", limit = 3)
            if (parts.size != 3) continue
            val entryKind = if (parts[0] == "checkin") "quick_checkin" else "full_journal"
            val dateKey = parts[1]
            val entryId = parts[2]
            if (!seenEntries.add("${parts[0]}:$entryId")) continue

            val pairedStreak = streakRows.firstOrNull {
                it.idempotencyKey.startsWith("streak7:$dateKey:")
            }
            val streakDays = pairedStreak?.idempotencyKey?.substringAfterLast(":")?.toIntOrNull() ?: 0
            val res = remoteClient.claimJournalReward(
                dateKey = dateKey,
                entryId = entryId,
                streakDays = streakDays,
                entryKind = entryKind
            )
            if (res.isSuccess) {
                commerceDao.upsertLedger(row.copy(remoteSynced = true))
                if (pairedStreak != null) {
                    commerceDao.upsertLedger(pairedStreak.copy(remoteSynced = true))
                }
                val parsed = res.body?.let { decodeRewardResponse(it) }
                if (parsed != null) {
                    updateReconciledBalance(parsed.fishBalance)
                }
            } else if (res.isTerminalClientError && !isAuthErrorBody(res.body)) {
                // Non-retryable authenticated 4xx (e.g., REWARD_EXPIRED / BAD_DATE) must not loop forever.
                commerceDao.deleteLedgerByKey(row.idempotencyKey)
                if (pairedStreak != null) {
                    commerceDao.deleteLedgerByKey(pairedStreak.idempotencyKey)
                }
            }
        }
    }

    private suspend fun flushOfflineGachaRows(
        unsynced: List<FishLedgerEntity>,
        onGachaPrizeGranted: suspend (prizeId: String) -> Unit
    ) {
        val pulls = unsynced.filter {
            !it.remoteSynced && ((it.reasonType == "gacha_pull" && it.delta < 0) || it.reasonType == "gacha_voucher_pull")
        }
        val refunds = unsynced.filter { !it.remoteSynced && it.reasonType == "gacha_refund" }

        for (pullRow in pulls) {
            val pairedRefund = refunds.firstOrNull { it.idempotencyKey == "${pullRow.idempotencyKey}:refund" }
            val res = remoteClient.pullGacha(
                idempotencyKey = pullRow.idempotencyKey,
                useVoucher = pullRow.reasonType == "gacha_voucher_pull"
            )
            if (res.isSuccess && res.body != null) {
                val dto = runCatching {
                    remoteClient.json.decodeFromString<GachaPullRpcResponseDto>(res.body)
                }.getOrNull() ?: continue

                commerceDao.upsertLedger(pullRow.copy(remoteSynced = true))
                handleReplayedGachaOutcome(dto, pairedRefund, onGachaPrizeGranted)
                updateReconciledBalance(dto.fishBalance)
            } else if (!res.networkFailed &&
                (res.isTerminalClientError && !isAuthErrorBody(res.body) ||
                    res.body?.contains("INSUFFICIENT_FISH", ignoreCase = true) == true ||
                    res.body?.contains("INSUFFICIENT_ITEMS", ignoreCase = true) == true)
            ) {
                commerceDao.deleteLedgerByKey(pullRow.idempotencyKey)
                if (pairedRefund != null) {
                    commerceDao.deleteLedgerByKey(pairedRefund.idempotencyKey)
                }
            }
        }

        val remainingUnsynced = commerceDao.getUnsyncedLedger()
        val activePullKeys = remainingUnsynced
            .filter { it.reasonType == "gacha_pull" || it.reasonType == "gacha_voucher_pull" }
            .map { it.idempotencyKey }
            .toSet()
        for (orphan in remainingUnsynced.filter { it.reasonType == "gacha_refund" }) {
            val parentKey = orphan.idempotencyKey.removeSuffix(":refund")
            if (!activePullKeys.contains(parentKey)) {
                commerceDao.deleteLedgerByKey(orphan.idempotencyKey)
            }
        }
    }

    private suspend fun handleReplayedGachaOutcome(
        dto: GachaPullRpcResponseDto,
        pairedRefund: FishLedgerEntity?,
        onGachaPrizeGranted: suspend (prizeId: String) -> Unit
    ) {
        if (dto.status == "replay") {
            if (pairedRefund != null) {
                commerceDao.upsertLedger(pairedRefund.copy(remoteSynced = true))
            }
            return
        }
        if (dto.isDuplicate && dto.refundFish > 0) {
            if (pairedRefund != null) {
                commerceDao.upsertLedger(pairedRefund.copy(delta = dto.refundFish, remoteSynced = true))
            }
            return
        }
        if (pairedRefund != null) {
            commerceDao.deleteLedgerByKey(pairedRefund.idempotencyKey)
        }
        val prizeId = GachaEngine.canonicalPrizeID(dto.itemId)
        if (prizeId.isNotBlank()) {
            onGachaPrizeGranted(prizeId)
        }
    }

    private suspend fun flushGenericPositiveRewards(unsynced: List<FishLedgerEntity>) {
        val excludedReasons = setOf(
            RewardCalculator.JOURNAL_REASON,
            RewardCalculator.STREAK_REASON,
            RewardCalculator.WELCOME_REASON,
            "gacha_pull",
            "gacha_refund",
            "announcement_gift"
        )
        val candidates = unsynced.filter {
            !it.remoteSynced && it.delta > 0 && it.reasonType !in excludedReasons
        }
        val currentPenguinJson = commerceDao.getProfile()?.penguinStateJSON
        var pushedPenguinForLevel = false
        for (row in candidates) {
            val mappedReason = if (row.reasonType == "adventure_reward") "adventure_return" else row.reasonType
            val effectiveKey = if (row.idempotencyKey.length >= 4) {
                row.idempotencyKey
            } else {
                "reward:$mappedReason:${row.refID}"
            }
            val isLevelGift = mappedReason == RewardCalculator.PENGUIN_LEVEL_GIFT_REASON ||
                mappedReason == RewardCalculator.PENGUIN_LEVEL_GIFT_DOUBLE_REASON
            val res = if (isLevelGift) {
                val parsedLevel = row.refID
                    .removePrefix("lv_")
                    .removePrefix("lvl_")
                    .removePrefix("level:")
                    .toIntOrNull()
                if (parsedLevel != null && parsedLevel in 2..20) {
                    if (!pushedPenguinForLevel && !currentPenguinJson.isNullOrBlank()) {
                        remoteClient.savePenguinState(currentPenguinJson)
                        pushedPenguinForLevel = true
                    }
                    remoteClient.claimPenguinLevelGift(
                        level = parsedLevel,
                        doubled = mappedReason == RewardCalculator.PENGUIN_LEVEL_GIFT_DOUBLE_REASON,
                        idempotencyKey = effectiveKey
                    )
                } else {
                    remoteClient.claimGenericReward(
                        reason = mappedReason,
                        refId = row.refID,
                        idempotencyKey = effectiveKey
                    )
                }
            } else {
                remoteClient.claimGenericReward(
                    reason = mappedReason,
                    refId = row.refID,
                    idempotencyKey = effectiveKey
                )
            }
            if (res.isSuccess) {
                commerceDao.upsertLedger(row.copy(remoteSynced = true))
                val parsed = res.body?.let { decodeRewardResponse(it) }
                if (parsed != null) {
                    updateReconciledBalance(parsed.fishBalance)
                }
            } else if (res.isTerminalClientError && !isAuthErrorBody(res.body)) {
                // Non-retryable 4xx must not loop forever.
                commerceDao.deleteLedgerByKey(row.idempotencyKey)
            }
        }
    }

    suspend fun applyRemoteProfile(
        remote: RemoteUserProfileDto,
        hasLocalSubscriptionEntitlement: Boolean,
        nowEpochMillis: Long
    ): Boolean {
        val local = commerceDao.getProfile() ?: return false
        val remoteExpiresMs = RemoteTimestamps.parseEpochMillis(remote.proExpiresAtIso)
        val remoteIsLifetime = remote.isPro && (remote.proSource == "lifetime" || remoteExpiresMs == null)
        val localIsLifetime = local.isProFlag && local.proSource == "lifetime" && local.proExpiresAtEpochMillis == null

        val remoteActive = DualPrice.isProActive(remote.isPro, remoteExpiresMs, nowEpochMillis)

        // When remote backend is configured, server profile is authoritative; never let local booleans override revoked/inactive server Pro.
        val mergedIsPro: Boolean = if (remoteClient.isConfigured) {
            remote.isPro
        } else {
            remote.isPro || hasLocalSubscriptionEntitlement
        }
        val mergedSource: String = if (remoteClient.isConfigured) {
            remote.proSource ?: if (remote.isPro) "subscription" else "none"
        } else if (hasLocalSubscriptionEntitlement && !remoteActive) {
            if (remoteIsLifetime || localIsLifetime) "lifetime" else local.proSource.ifBlank { "subscription" }
        } else {
            remote.proSource ?: "none"
        }
        val mergedExpires: Long? = if (remoteClient.isConfigured) {
            remoteExpiresMs
        } else if (hasLocalSubscriptionEntitlement && !remoteActive) {
            if (remoteIsLifetime || localIsLifetime) null else local.proExpiresAtEpochMillis
        } else {
            remoteExpiresMs
        }

        val localPenguin = PenguinState.decodeJSON(local.penguinStateJSON)
        val remotePenguinRaw = remote.penguinStateJson?.toString()
        val resolvedPenguinJson: String
        var shouldPushLocalPenguin = false

        if (!remotePenguinRaw.isNullOrBlank() && remotePenguinRaw != "{}") {
            val remotePenguin = PenguinState.decodeJSON(remotePenguinRaw)
            if (localPenguin.adoptedAt == null && remotePenguin.adoptedAt != null) {
                resolvedPenguinJson = remotePenguin.encodeJSON()
            } else if (localPenguin.adoptedAt != null &&
                localPenguin.clampedAffectionXP > remotePenguin.clampedAffectionXP
            ) {
                resolvedPenguinJson = local.penguinStateJSON
                shouldPushLocalPenguin = true
            } else if (remotePenguin.adoptedAt != null) {
                resolvedPenguinJson = remotePenguin.encodeJSON()
            } else {
                resolvedPenguinJson = local.penguinStateJSON
                shouldPushLocalPenguin = localPenguin.adoptedAt != null
            }
        } else {
            resolvedPenguinJson = local.penguinStateJSON
            shouldPushLocalPenguin = localPenguin.adoptedAt != null
        }

        val reconciledFish = computeReconciledBalance(remote.fishBalance, local.revenuecatAppUserId)
        val resolvedAuthSub = remote.appleSub?.trim()?.takeIf { isAuthenticLinkedSub(it) }
            ?: local.authSub.trim().takeIf { isAuthenticLinkedSub(it) }.orEmpty()
        val updated = local.copy(
            displayCode = remote.displayCode.ifBlank { local.displayCode },
            authSub = resolvedAuthSub,
            isProFlag = mergedIsPro,
            proSource = mergedSource,
            proExpiresAtEpochMillis = mergedExpires,
            fishBalance = reconciledFish,
            welcomeGranted = true,
            penguinStateJSON = resolvedPenguinJson
        )
        commerceDao.upsertProfile(updated)
        return shouldPushLocalPenguin
    }

    suspend fun applyRemoteInventory(
        userId: String,
        packs: List<RemoteInventoryPackDto>?,
        items: List<RemoteUserItemDto>?,
        shopCatalog: List<ShopItem>,
        nowEpochMillis: Long,
        onGachaOwnedDiscovered: (Set<String>) -> Unit
    ) {
        if (packs != null) {
            for (pack in packs) {
                commerceDao.upsertOwnedPack(
                    OwnedPackEntity(
                        userId = userId,
                        packID = pack.packId.lowercase(),
                        acquiredVia = pack.acquiredVia,
                        paidFish = pack.paidFish
                    )
                )
            }
        }
        if (items == null) return

        val catalogById = shopCatalog.associateBy { it.id }
        val discoveredGacha = HashSet<String>()
        for (row in items) {
            val canonicalId = GachaEngine.canonicalPrizeID(row.itemId)
            if (row.quantity <= 0) {
                commerceDao.deleteOwnedItem(userId, canonicalId)
                continue
            }
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(
                    userId = userId,
                    itemID = canonicalId,
                    quantity = row.quantity,
                    updatedAtEpochMillis = nowEpochMillis
                )
            )
            val bundleDef = catalogById[canonicalId]
            if (bundleDef != null && (bundleDef.kind == ShopItemKind.BUNDLE || bundleDef.id.startsWith("bundle_"))) {
                unpackBundleChildren(userId, bundleDef, catalogById, nowEpochMillis)
            }
            if (canonicalId.startsWith("gacha_") && canonicalId != GachaEngine.PULL_ITEM_ID) {
                discoveredGacha += canonicalId
            }
        }
        if (discoveredGacha.isNotEmpty()) {
            onGachaOwnedDiscovered(discoveredGacha)
        }
    }

    private suspend fun unpackBundleChildren(
        userId: String,
        bundle: ShopItem,
        catalogById: Map<String, ShopItem>,
        nowEpochMillis: Long
    ) {
        val meta = RoomBundleMetadata.parse(bundle.metadataJSON) ?: return
        for (childId in meta.itemIDs) {
            if (childId.isBlank()) continue
            val childDef = catalogById[childId]
            val cur = commerceDao.getOwnedItem(userId, childId)?.quantity ?: 0
            val next = if (childDef?.stackable == true) max(1, cur) else max(1, cur)
            commerceDao.upsertOwnedItem(
                OwnedItemEntity(
                    userId = userId,
                    itemID = childId,
                    quantity = next,
                    updatedAtEpochMillis = nowEpochMillis
                )
            )
        }
    }

    suspend fun applyRemoteLedger(userId: String, rows: List<RemoteFishLedgerDto>) {
        val expectedWelcomeKey = "welcome:$userId"
        val hasRemoteWelcome = rows.any {
            it.idempotencyKey == expectedWelcomeKey || it.reasonType == RewardCalculator.WELCOME_REASON
        }
        if (hasRemoteWelcome) {
            val allLocal = commerceDao.getAllLedgerSnapshot()
            for (localRow in allLocal) {
                if (localRow.reasonType == RewardCalculator.WELCOME_REASON &&
                    localRow.idempotencyKey != expectedWelcomeKey
                ) {
                    commerceDao.deleteLedgerByKey(localRow.idempotencyKey)
                }
            }
        }

        val now = System.currentTimeMillis()
        for (row in rows) {
            val createdMs = RemoteTimestamps.parseEpochMillis(row.createdAtIso) ?: now
            commerceDao.upsertLedger(
                FishLedgerEntity(
                    idempotencyKey = row.idempotencyKey,
                    userId = userId,
                    delta = row.delta,
                    balanceAfter = row.balanceAfter,
                    reasonType = row.reasonType,
                    refID = row.refId.orEmpty(),
                    note = row.note.orEmpty(),
                    createdAtEpochMillis = createdMs,
                    remoteSynced = true
                )
            )
        }
    }

    fun buildRemoteMailboxLetters(
        remoteRows: List<RemoteAnnouncementDto>,
        remoteClaimedIds: Set<String>,
        localReadIds: Set<String>,
        localClaimedIds: Set<String>,
        nowEpochMillis: Long,
        appVersion: String
    ): List<AnnouncementLetter> {
        val allClaimed = remoteClaimedIds.map { it.lowercase() }.toSet() +
            localClaimedIds.map { it.lowercase() }.toSet()
        val allRead = localReadIds.map { it.lowercase() }.toSet() + allClaimed
        return remoteRows.mapNotNull { dto ->
            val lowerId = dto.id.lowercase()
            dto.toLetterIfEligible(
                nowEpochMillis = nowEpochMillis,
                appVersion = appVersion,
                isRead = allRead.contains(lowerId),
                giftClaimed = allClaimed.contains(lowerId)
            )
        }
    }

    suspend fun updateReconciledBalance(remoteBalance: Int): Int {
        val profile = commerceDao.getProfile() ?: return remoteBalance
        val reconciled = computeReconciledBalance(remoteBalance, profile.revenuecatAppUserId)
        if (profile.fishBalance != reconciled) {
            commerceDao.upsertProfile(profile.copy(fishBalance = reconciled))
        }
        return reconciled
    }

    suspend fun computeReconciledBalance(remoteBalance: Int, userId: String): Int {
        val unsyncedDelta = commerceDao.getUnsyncedLedger()
            .filter {
                (it.userId.isBlank() || it.userId == userId) &&
                    it.reasonType != RewardCalculator.WELCOME_REASON
            }
            .sumOf { it.delta }
        return max(0, remoteBalance + unsyncedDelta)
    }

    private fun decodeRewardResponse(raw: String): RewardRpcResponseDto? =
        runCatching { remoteClient.json.decodeFromString<RewardRpcResponseDto>(raw) }.getOrNull()

    private fun isAuthErrorBody(body: String?): Boolean {
        val text = body.orEmpty()
        return text.contains("UNAUTHORIZED", ignoreCase = true) ||
            text.contains("AUTH_REQUIRED", ignoreCase = true)
    }

    companion object {
        fun isAuthenticLinkedSub(authSub: String?): Boolean {
            val normalized = authSub
                .orEmpty()
                .filterNot { ch ->
                    Character.isISOControl(ch) || Character.getType(ch) == Character.FORMAT.toInt()
                }
                .trim()
            return normalized.isNotEmpty() && !normalized.startsWith("acct_", ignoreCase = true)
        }
    }
}
