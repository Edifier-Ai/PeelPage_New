package com.peelpage.penguinjournal.feature.social

import com.peelpage.penguinjournal.core.data.db.FishLedgerEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.supabase.FriendPenguinSummary
import com.peelpage.penguinjournal.core.data.supabase.FriendRecord
import com.peelpage.penguinjournal.core.data.supabase.FriendRequestRecord
import com.peelpage.penguinjournal.core.data.supabase.FriendsSnapshot
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.UUID
import kotlin.math.max

@Serializable
private data class RemotePenguinSubsetDto(
    val name: String = "Pip",
    val level: Int? = null,
    val affectionXP: Int = 0,
    val outfit: Map<String, String> = mapOf("neck" to "outfit_neck_sage"),
    val room: PenguinRoomLayout = PenguinRoomLayout()
) {
    fun toSummary(): FriendPenguinSummary = FriendPenguinSummary(
        name = name.ifBlank { "Pip" },
        level = level ?: PenguinLeveling.level(affectionXP),
        outfit = outfit,
        room = room
    )
}

@Serializable
private data class RemoteFriendDto(
    val id: String = "",
    @SerialName("userId") val altUserId: String = "",
    @SerialName("display_code") val displayCode: String = "",
    @SerialName("displayCode") val altDisplayCode: String = "",
    val penguin: RemotePenguinSubsetDto = RemotePenguinSubsetDto(),
    @SerialName("greeted_today") val greetedToday: Boolean = false,
    @SerialName("greetedToday") val altGreetedToday: Boolean = false,
    @SerialName("received_greeting_today") val receivedGreetingToday: Boolean = false,
    @SerialName("receivedGreetingToday") val altReceivedGreetingToday: Boolean = false
) {
    fun toRecord(): FriendRecord = FriendRecord(
        userId = id.ifBlank { altUserId },
        displayCode = displayCode.ifBlank { altDisplayCode },
        penguin = penguin.toSummary(),
        greetedToday = greetedToday || altGreetedToday,
        receivedGreetingToday = receivedGreetingToday || altReceivedGreetingToday
    )
}

@Serializable
private data class RemoteFriendRequestDto(
    val id: String = "",
    @SerialName("requestId") val altRequestId: String = "",
    @SerialName("user_id") val userId: String = "",
    @SerialName("display_code") val displayCode: String = "",
    @SerialName("displayCode") val altDisplayCode: String = "",
    val penguin: RemotePenguinSubsetDto = RemotePenguinSubsetDto(),
    @SerialName("penguinName") val altPenguinName: String = ""
) {
    fun toRecord(incoming: Boolean): FriendRequestRecord {
        val resolvedId = id.ifBlank { altRequestId }
        return FriendRequestRecord(
            requestId = resolvedId,
            userId = userId.ifBlank { resolvedId },
            displayCode = displayCode.ifBlank { altDisplayCode },
            penguinName = altPenguinName.ifBlank { penguin.name.ifBlank { "Pip" } },
            incoming = incoming
        )
    }
}

@Serializable
private data class RemoteFriendsSnapshotDto(
    val friends: List<RemoteFriendDto> = emptyList(),
    @SerialName("incoming_requests") val incomingRequests: List<RemoteFriendRequestDto> = emptyList(),
    @SerialName("outgoing_requests") val outgoingRequests: List<RemoteFriendRequestDto> = emptyList(),
    @SerialName("greetings_sent_today") val greetingsSentToday: Int = 0,
    @SerialName("max_greetings_per_day") val maxGreetingsPerDay: Int = 3
)

@Serializable
private data class RemoteGreetResponseDto(
    val status: String = "",
    val delta: Int? = null,
    @SerialName("fish_balance") val fishBalance: Int? = null
)

@Serializable
private data class RemoteGiftPackResponseDto(
    val status: String = "",
    @SerialName("paid_fish") val paidFish: Int? = null,
    @SerialName("fish_balance") val fishBalance: Int? = null
)

class FriendsSocialRepository(
    private val appStore: PeelAppStore
) {
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
    }

    suspend fun refresh(current: FriendsSnapshot): FriendsSnapshot = withContext(Dispatchers.IO) {
        if (!appStore.remoteClient.isConfigured) {
            return@withContext current.copy(isRemoteConfigured = false)
        }
        val raw = appStore.remoteClient.callRpc("list_friends", "{}")
            ?: return@withContext current.copy(isRemoteConfigured = true)
        decodeSnapshot(raw) ?: current.copy(isRemoteConfigured = true)
    }

    suspend fun sendRequest(displayCode: String, current: FriendsSnapshot): FriendsSnapshot? =
        withContext(Dispatchers.IO) {
            val trimmed = displayCode.trim().uppercase()
            if (trimmed.isEmpty() || !appStore.remoteClient.isConfigured) return@withContext null
            val payload = buildJsonObject {
                put("p_display_code", trimmed)
            }.toString()
            appStore.remoteClient.callRpc("friend_request", payload) ?: return@withContext null
            refresh(current)
        }

    suspend fun respondToRequest(
        request: FriendRequestRecord,
        accept: Boolean,
        current: FriendsSnapshot
    ): FriendsSnapshot? = withContext(Dispatchers.IO) {
        if (!appStore.remoteClient.isConfigured) return@withContext null
        val targetId = request.requestId.ifBlank { request.userId }
        val payload = buildJsonObject {
            put("p_friend_id", targetId)
            put("p_accept", accept)
        }.toString()
        appStore.remoteClient.callRpc("friend_respond", payload) ?: return@withContext null
        val optimistic = current.copy(
            incomingRequests = current.incomingRequests.filterNot { it.requestId == request.requestId }
        )
        refresh(optimistic)
    }

    suspend fun removeFriendOrRequest(targetId: String, current: FriendsSnapshot): FriendsSnapshot? =
        withContext(Dispatchers.IO) {
            if (!appStore.remoteClient.isConfigured) return@withContext null
            val payload = buildJsonObject {
                put("p_friend_id", targetId)
            }.toString()
            appStore.remoteClient.callRpc("friend_remove", payload) ?: return@withContext null
            val optimistic = current.copy(
                friends = current.friends.filterNot { it.userId == targetId },
                outgoingRequests = current.outgoingRequests.filterNot {
                    it.requestId == targetId || it.userId == targetId
                }
            )
            refresh(optimistic)
        }

    suspend fun blockFriend(friendId: String, current: FriendsSnapshot): FriendsSnapshot? =
        withContext(Dispatchers.IO) {
            if (!appStore.remoteClient.isConfigured) return@withContext null
            val payload = buildJsonObject {
                put("p_friend_id", friendId)
            }.toString()
            appStore.remoteClient.callRpc("friend_block", payload) ?: return@withContext null
            val optimistic = current.copy(
                friends = current.friends.filterNot { it.userId == friendId }
            )
            refresh(optimistic)
        }

    suspend fun reportFriend(friendId: String, reason: String = "inappropriate_name"): Boolean =
        withContext(Dispatchers.IO) {
            if (!appStore.remoteClient.isConfigured) return@withContext false
            appStore.remoteClient.reportFriend(friendId = friendId, reason = reason)
        }

    suspend fun greetFriend(
        friend: FriendRecord,
        current: FriendsSnapshot
    ): Pair<Int, FriendsSnapshot>? = withContext(Dispatchers.IO) {
        if (!appStore.remoteClient.isConfigured) return@withContext null
        val now = System.currentTimeMillis()
        val today = DateKeys.day(now)
        val idempotencyKey = "greet:${friend.userId}:$today:${UUID.randomUUID()}"
        val payload = buildJsonObject {
            put("p_friend_id", friend.userId)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
        val raw = appStore.remoteClient.callRpc("friend_greet", payload) ?: return@withContext null
        val parsed = runCatching {
            json.decodeFromString<RemoteGreetResponseDto>(raw)
        }.getOrNull()

        val appliedDelta = creditLocalGreetingFish(
            friendId = friend.userId,
            todayKey = today,
            idempotencyKey = idempotencyKey,
            remoteDelta = parsed?.delta,
            remoteBalance = parsed?.fishBalance,
            nowMillis = now
        )
        val optimistic = current.copy(
            greetingsSentToday = current.greetingsSentToday + 1,
            friends = current.friends.map {
                if (it.userId == friend.userId) it.copy(greetedToday = true) else it
            }
        )
        appliedDelta to refresh(optimistic)
    }

    suspend fun giftStickerPack(
        friend: FriendRecord,
        pack: StickerPack,
        isPro: Boolean
    ): Boolean = withContext(Dispatchers.IO) {
        if (!appStore.remoteClient.isConfigured) return@withContext false
        if (pack.isProExclusive && !isPro) return@withContext false
        val price = max(0, if (isPro) pack.proPriceFish else pack.regularPriceFish)
        val commerceDao = appStore.commerceDatabase.commerceDao()
        val profile = commerceDao.getProfile() ?: return@withContext false
        if (profile.fishBalance < price) return@withContext false

        val idempotencyKey = "gift:${pack.id}:${friend.displayCode}:${UUID.randomUUID()}"
        val payload = buildJsonObject {
            put("p_friend_display_code", friend.displayCode)
            put("p_pack_id", pack.id)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
        val raw = appStore.remoteClient.callRpc("gift_sticker_pack", payload) ?: return@withContext false
        val parsed = runCatching {
            json.decodeFromString<RemoteGiftPackResponseDto>(raw)
        }.getOrNull()
        val effectivePaid = parsed?.paidFish ?: price
        val nextBalance = parsed?.fishBalance ?: max(0, profile.fishBalance - effectivePaid)

        if (effectivePaid > 0) {
            val rowId = commerceDao.insertLedgerIgnore(
                FishLedgerEntity(
                    idempotencyKey = idempotencyKey,
                    userId = profile.revenuecatAppUserId,
                    delta = -effectivePaid,
                    balanceAfter = nextBalance,
                    reasonType = "gift_sticker_pack",
                    refID = "${pack.id}:${friend.displayCode}",
                    remoteSynced = true
                )
            )
            if (rowId != -1L || parsed?.fishBalance != null) {
                commerceDao.upsertProfile(profile.copy(fishBalance = nextBalance))
            }
        } else if (parsed?.fishBalance != null && parsed.fishBalance != profile.fishBalance) {
            commerceDao.upsertProfile(profile.copy(fishBalance = parsed.fishBalance))
        }
        true
    }

    private suspend fun creditLocalGreetingFish(
        friendId: String,
        todayKey: String,
        idempotencyKey: String,
        remoteDelta: Int?,
        remoteBalance: Int?,
        nowMillis: Long
    ): Int {
        val commerceDao = appStore.commerceDatabase.commerceDao()
        val profile = commerceDao.getProfile() ?: return remoteDelta ?: 5
        val ledger = commerceDao.getAllLedgerSnapshot()
        val earnedToday = ledger
            .filter { it.reasonType == "friend_greeting" && DateKeys.day(it.createdAtEpochMillis) == todayKey }
            .sumOf { max(0, it.delta) }
        val grant = appStore.rewardRules.decide(
            reason = "friend_greeting",
            refID = "$friendId:$todayKey",
            earnedTodayForReason = earnedToday,
            alreadyClaimed = ledger.any { it.idempotencyKey == idempotencyKey },
            idempotencyKey = idempotencyKey
        )
        val delta = remoteDelta ?: grant?.delta ?: 0
        val nextBalance = remoteBalance ?: (profile.fishBalance + max(0, delta))
        if (delta > 0) {
            val rowId = commerceDao.insertLedgerIgnore(
                FishLedgerEntity(
                    idempotencyKey = idempotencyKey,
                    userId = profile.revenuecatAppUserId,
                    delta = delta,
                    balanceAfter = nextBalance,
                    reasonType = "friend_greeting",
                    refID = "$friendId:$todayKey",
                    createdAtEpochMillis = nowMillis,
                    remoteSynced = true
                )
            )
            if (rowId != -1L || remoteBalance != null) {
                commerceDao.upsertProfile(profile.copy(fishBalance = nextBalance))
            }
        } else if (remoteBalance != null && remoteBalance != profile.fishBalance) {
            commerceDao.upsertProfile(profile.copy(fishBalance = remoteBalance))
        }
        return max(0, delta)
    }

    private fun decodeSnapshot(raw: String): FriendsSnapshot? = runCatching {
        val dto = json.decodeFromString<RemoteFriendsSnapshotDto>(raw)
        FriendsSnapshot(
            isRemoteConfigured = true,
            greetingsSentToday = dto.greetingsSentToday,
            maxGreetingsPerDay = max(1, dto.maxGreetingsPerDay),
            incomingRequests = dto.incomingRequests.map { it.toRecord(incoming = true) },
            outgoingRequests = dto.outgoingRequests.map { it.toRecord(incoming = false) },
            friends = dto.friends.map { it.toRecord() }
        )
    }.getOrNull()
}
