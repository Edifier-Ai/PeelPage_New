package com.peelpage.penguinjournal.core.data.supabase

import android.content.Context
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import io.ktor.client.HttpClient
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.serialization.kotlinx.json.json
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

@Serializable
data class SupabaseEndpointConfig(
    val url: String = "",
    val anonKey: String = ""
) {
    val isValid: Boolean
        get() = (
            url.startsWith("https://") ||
                url.startsWith("http://127.0.0.1:") ||
                url.startsWith("http://localhost:")
            ) &&
            !url.contains("YOUR_") &&
            anonKey.isNotBlank() &&
            !anonKey.startsWith("YOUR_")
}

@Serializable
data class AnnouncementLetter(
    val id: String,
    val kind: String = "penguin_letter",
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("body_i18n") val bodyI18n: Map<String, String> = emptyMap(),
    @SerialName("gift_fish") val giftFish: Int = 0,
    @SerialName("gift_item_id") val giftItemID: String? = null,
    val createdAtEpochMillis: Long = System.currentTimeMillis(),
    val isRead: Boolean = false,
    val giftClaimed: Boolean = false
) {
    fun title(language: String): String = ShopItem.resolveLocalized(titleI18n, language) ?: id
    fun body(language: String): String = ShopItem.resolveLocalized(bodyI18n, language) ?: ""

    companion object {
        fun bundledWelcomeLetters(nowMillis: Long): List<AnnouncementLetter> = listOf(
            AnnouncementLetter(
                id = "letter_welcome_cottage_v21",
                kind = "penguin_letter",
                titleI18n = mapOf(
                    "en" to "Welcome to Antarctic Cottage",
                    "zh" to "欢迎来到南极小木屋",
                    "ja" to "南極コテージへようこそ",
                    "ko" to "남극 오두막에 오신 것을 환영해요",
                    "de" to "Willkommen in der Antarktis-Hütte",
                    "fr" to "Bienvenue au chalet antarctique",
                    "es" to "Bienvenido a la cabaña antártica"
                ),
                bodyI18n = mapOf(
                    "en" to "Your journal pages and photos stay safely on your device. Here's a little dried-fish welcome gift to get you started!",
                    "zh" to "你的手账和照片都会稳稳留在当前设备本地。信里附了一包小鱼干当作见面礼，祝你写得开心！",
                    "ja" to "日記と写真はいつも端末内に安全に保存されます。温かいお魚ギフトをどうぞ！",
                    "ko" to "일기와 사진은 항상 기기 안에 안전하게 보관됩니다. 따뜻한 멸치 선물을 받아 주세요!"
                ),
                giftFish = 15,
                createdAtEpochMillis = nowMillis
            )
        )
    }
}

@Serializable
data class FriendPenguinSummary(
    val name: String = "Pip",
    val level: Int = 1,
    val outfit: Map<String, String> = mapOf("neck" to "outfit_neck_sage"),
    val room: PenguinRoomLayout = PenguinRoomLayout()
)

@Serializable
data class FriendRecord(
    val userId: String,
    val displayCode: String,
    val penguin: FriendPenguinSummary = FriendPenguinSummary(),
    val greetedToday: Boolean = false,
    val receivedGreetingToday: Boolean = false
)

@Serializable
data class FriendRequestRecord(
    val requestId: String,
    val userId: String,
    val displayCode: String,
    val penguinName: String,
    val incoming: Boolean
)

@Serializable
data class FriendsSnapshot(
    val isRemoteConfigured: Boolean = false,
    val greetingsSentToday: Int = 0,
    val maxGreetingsPerDay: Int = 3,
    val incomingRequests: List<FriendRequestRecord> = emptyList(),
    val outgoingRequests: List<FriendRequestRecord> = emptyList(),
    val friends: List<FriendRecord> = emptyList()
)

enum class ProReceiptVerificationStatus {
    VERIFIED,
    ACCOUNT_CONFLICT,
    REJECTED,
    UNAVAILABLE
}

@Serializable
data class ProReceiptVerifyResponseDto(
    val status: String = "",
    val active: Boolean? = null,
    @SerialName("product_id") val productId: String? = null,
    @SerialName("expires_at") val expiresAtIso: String? = null,
    val acknowledged: Boolean = false,
    val granted: Boolean? = null,
    @SerialName("fish_balance") val fishBalance: Int? = null
)

data class ProReceiptVerificationResult(
    val status: ProReceiptVerificationStatus,
    val active: Boolean? = null,
    val productId: String? = null,
    val expiresAtEpochMillis: Long? = null,
    val acknowledged: Boolean = false,
    val granted: Boolean? = null,
    val fishBalance: Int? = null
) {
    val isVerified: Boolean
        get() = status == ProReceiptVerificationStatus.VERIFIED
}

data class RemoteHttpResult(
    val statusCode: Int,
    val body: String?,
    val networkFailed: Boolean
) {
    val isSuccess: Boolean
        get() = !networkFailed && statusCode in 200..299

    val isTerminalClientError: Boolean
        get() = !networkFailed &&
            statusCode in 400..499 &&
            statusCode != 401 &&
            statusCode != 408 &&
            statusCode != 429
}

class SupabaseRemoteClient(
    val config: SupabaseEndpointConfig?,
    tokenStorage: SupabaseTokenStorage = InMemorySupabaseTokenStorage()
) {
    val isConfigured: Boolean
        get() = config?.isValid == true

    @Volatile
    var hasLinkedIdentity: Boolean = false

    val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        isLenient = true
    }

    private val http: HttpClient? = if (isConfigured) {
        HttpClient(OkHttp) {
            engine {
                config {
                    connectTimeout(12, TimeUnit.SECONDS)
                    readTimeout(12, TimeUnit.SECONDS)
                    writeTimeout(12, TimeUnit.SECONDS)
                }
            }
            install(ContentNegotiation) {
                json(json)
            }
        }
    } else {
        null
    }

    private val sessionStore: SupabaseSessionStore? = if (isConfigured && config != null && http != null) {
        SupabaseSessionStore(
            config = config,
            http = http,
            storage = tokenStorage,
            json = json
        )
    } else {
        null
    }

    fun cachedSession(): SupabaseAuthSession? = sessionStore?.cachedSession()

    fun lastRemoteUserId(): String = sessionStore?.lastRemoteUserId().orEmpty()

    fun recordRemoteUserId(userId: String) {
        sessionStore?.recordRemoteUserId(userId)
    }

    fun clearSession() {
        hasLinkedIdentity = false
        sessionStore?.clearSession()
    }

    suspend fun deleteCloudAccount(): Boolean {
        val body = buildJsonObject { put("confirm", true) }.toString()
        val res = executeAuthorized(
            path = "/functions/v1/delete-account",
            method = HttpVerb.POST,
            payloadJson = body,
            preferMinimal = false,
            explicitToken = null,
            requireUserSession = true
        )
        return res.isSuccess
    }

    suspend fun reportFriend(friendId: String, reason: String = "inappropriate_name"): Boolean {
        val body = buildJsonObject {
            put("p_friend_id", friendId)
            put("p_reason", reason)
        }.toString()
        return callRpcHttp("friend_report", body).isSuccess
    }

    suspend fun reportInappropriateAd(
        networkName: String?,
        placementId: String?,
        adFormat: String?,
        reason: String = "inappropriate_ad",
        details: String? = null,
        appVersion: String? = null
    ): Boolean {
        val body = buildJsonObject {
            put("p_platform", "android")
            if (!networkName.isNullOrBlank()) put("p_network_name", networkName)
            if (!placementId.isNullOrBlank()) put("p_placement_id", placementId)
            if (!adFormat.isNullOrBlank()) put("p_ad_format", adFormat)
            put("p_reason", reason)
            if (!details.isNullOrBlank()) put("p_details", details)
            if (!appVersion.isNullOrBlank()) put("p_app_version", appVersion)
        }.toString()
        return callRpcHttp("report_inappropriate_ad", body).isSuccess
    }

    suspend fun linkAnonymousAccount(previousAccessToken: String): Boolean {
        if (previousAccessToken.isBlank()) return false
        val body = buildJsonObject {
            put("platform", "android")
            put("action", "link_anonymous")
            put("previous_access_token", previousAccessToken)
        }.toString()
        return executeAuthorized(
            path = "/functions/v1/verify-pro-receipt",
            method = HttpVerb.POST,
            payloadJson = body,
            preferMinimal = false,
            explicitToken = null,
            requireUserSession = true
        ).isSuccess
    }

    suspend fun fetchLinkedAccountAliases(): Set<String>? {
        val raw = authorizedGet("/rest/v1/user_linked_account_aliases?select=alias_user_id") ?: return null
        val rows = decodeOrNull<List<RemoteLinkedAliasDto>>(raw) ?: return null
        return rows.map { it.aliasUserId.trim().lowercase() }.filter { it.isNotEmpty() }.toSet()
    }

    suspend fun ensureAuthenticatedSession(): SupabaseAuthSession? =
        sessionStore?.ensureSession(forceRefresh = false, hasLinkedIdentity = hasLinkedIdentity)

    suspend fun signInWithIdToken(
        provider: String,
        idToken: String,
        nonce: String? = null
    ): SupabaseAuthSession? = sessionStore?.signInWithIdToken(provider, idToken, nonce)

    suspend fun fetchRemoteConfigBundle(): RemoteConfigBundle? {
        val raw = authorizedGet("/rest/v1/app_remote_config?select=config_key,config_value") ?: return null
        val rows = decodeOrNull<List<RemoteConfigRowDto>>(raw) ?: return null
        return RemoteConfigBundle.parseRows(rows, json)
    }

    suspend fun fetchRemotePacks(): List<StickerPack>? {
        val raw = authorizedGet("/rest/v1/sticker_packs?select=*,sticker_items(*)&order=sort_order.asc") ?: return null
        val rows = decodeOrNull<List<RemoteStickerPackDto>>(raw) ?: return null
        return rows.map { it.toDomain() }
    }

    suspend fun fetchRemoteShopItems(): List<ShopItem>? {
        val raw = authorizedGet("/rest/v1/shop_items?select=*&order=sort_order.asc") ?: return null
        return decodeOrNull<List<ShopItem>>(raw)
    }

    suspend fun fetchActiveSeasonalEvent(nowEpochMillis: Long): RemoteSeasonalEventSnapshot? {
        val path = "/rest/v1/seasonal_events" +
            "?select=id,slug,title_i18n,badge_asset_key,available_from,available_until,is_active,tiers" +
            "&is_active=eq.true&order=available_from.desc&limit=5"
        val raw = authorizedGet(path) ?: return null
        val rows = decodeOrNull<List<RemoteSeasonalEventDto>>(raw) ?: return null
        val active = rows.mapNotNull { it.toDomain() }.firstOrNull { it.isActive(nowEpochMillis) }
            ?: return RemoteSeasonalEventSnapshot(activeEvent = null, remoteProgress = null)

        val encodedEventId = urlEncode(active.id)
        val progressPath = "/rest/v1/user_event_progress" +
            "?select=points,claimed_free_tiers,claimed_pro_tiers&event_id=eq.$encodedEventId&limit=1"
        val progressRaw = authorizedGet(progressPath)
        val progressRow = progressRaw?.let { decodeOrNull<List<RemoteEventProgressDto>>(it)?.firstOrNull() }
        return RemoteSeasonalEventSnapshot(activeEvent = active, remoteProgress = progressRow)
    }

    suspend fun fetchRemoteAnnouncements(): List<RemoteAnnouncementDto>? {
        val path = "/rest/v1/announcements" +
            "?select=id,kind,min_app_version,title_i18n,body_i18n,gift_fish,gift_item_id,starts_at,ends_at,is_active,created_at" +
            "&is_active=eq.true&order=created_at.desc&limit=20"
        val raw = authorizedGet(path) ?: return null
        return decodeOrNull<List<RemoteAnnouncementDto>>(raw)
    }

    suspend fun fetchClaimedAnnouncementIds(): Set<String>? {
        val raw = authorizedGet("/rest/v1/announcement_gift_claims?select=announcement_id") ?: return null
        val rows = decodeOrNull<List<RemoteAnnouncementClaimRowDto>>(raw) ?: return null
        return rows.map { it.announcementId.lowercase() }.toSet()
    }

    suspend fun fetchRemoteTemplates(): List<JournalTemplate>? {
        val raw = authorizedGet("/rest/v1/templates?select=*&is_active=eq.true&order=sort_order.asc") ?: return null
        val rows = decodeOrNull<List<RemoteTemplateDto>>(raw) ?: return null
        return rows.filter { it.isActive }.map { it.toDomain() }
    }

    suspend fun fetchUserProfile(userId: String): RemoteUserProfileDto? {
        if (userId.isBlank()) return null
        val encoded = urlEncode(userId)
        val path = "/rest/v1/user_profiles" +
            "?select=id,display_code,fish_balance,is_pro,pro_source,pro_expires_at,apple_sub,penguin_state" +
            "&id=eq.$encoded&limit=1"
        val raw = authorizedGet(path) ?: return null
        return decodeOrNull<List<RemoteUserProfileDto>>(raw)?.firstOrNull()
    }

    suspend fun fetchUserOwnedPacks(): List<RemoteInventoryPackDto>? {
        val raw = authorizedGet("/rest/v1/user_inventory?select=pack_id,acquired_via,paid_fish") ?: return null
        return decodeOrNull<List<RemoteInventoryPackDto>>(raw)
    }

    suspend fun fetchUserOwnedItems(): List<RemoteUserItemDto>? {
        val raw = authorizedGet("/rest/v1/user_items?select=item_id,quantity") ?: return null
        return decodeOrNull<List<RemoteUserItemDto>>(raw)
    }

    suspend fun fetchUserLedger(): List<RemoteFishLedgerDto>? {
        val path = "/rest/v1/fish_ledger" +
            "?select=idempotency_key,delta,balance_after,reason_type,ref_id,note,created_at" +
            "&order=created_at.desc&limit=200"
        val raw = authorizedGet(path) ?: return null
        return decodeOrNull<List<RemoteFishLedgerDto>>(raw)
    }

    suspend fun patchUserProfile(userId: String, fieldsJson: String): RemoteHttpResult {
        val encoded = urlEncode(userId)
        return executeAuthorized(
            path = "/rest/v1/user_profiles?id=eq.$encoded",
            method = HttpVerb.PATCH,
            payloadJson = fieldsJson,
            preferMinimal = true,
            explicitToken = null,
            requireUserSession = true
        )
    }

    suspend fun claimJournalReward(
        dateKey: String,
        entryId: String,
        streakDays: Int,
        entryKind: String = "full_journal"
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "claim_journal_reward",
        payloadJson = buildJsonObject {
            put("p_date_key", dateKey)
            put("p_entry_id", entryId)
            put("p_streak_days", streakDays)
            put("p_entry_kind", entryKind)
        }.toString()
    )

    suspend fun claimGenericReward(
        reason: String,
        refId: String,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "claim_reward",
        payloadJson = buildJsonObject {
            put("p_reason", reason)
            put("p_ref_id", refId)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun claimPenguinLevelGift(
        level: Int,
        doubled: Boolean,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "claim_penguin_level_gift",
        payloadJson = buildJsonObject {
            put("p_level", level)
            put("p_doubled", doubled)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun purchaseStickerPack(
        packId: String,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "purchase_sticker_pack",
        payloadJson = buildJsonObject {
            put("p_pack_id", packId)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun purchaseShopItem(
        itemId: String,
        quantity: Int,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "purchase_item",
        payloadJson = buildJsonObject {
            put("p_item_id", itemId)
            put("p_quantity", quantity)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun consumeShopItem(
        itemId: String,
        quantity: Int,
        idempotencyKey: String,
        refId: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "consume_item",
        payloadJson = buildJsonObject {
            put("p_item_id", itemId)
            put("p_quantity", quantity)
            put("p_idempotency_key", idempotencyKey)
            put("p_ref_id", refId)
        }.toString()
    )

    suspend fun pullGacha(
        idempotencyKey: String,
        useVoucher: Boolean = false
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "pull_gacha",
        payloadJson = buildJsonObject {
            put("p_idempotency_key", idempotencyKey)
            put("p_use_voucher", useVoucher)
        }.toString()
    )

    suspend fun claimProMonthlyPerks(
        monthKey: String,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "claim_pro_monthly_perks",
        payloadJson = buildJsonObject {
            put("p_month_key", monthKey)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun applyStreakFreeze(
        dayKey: String,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "apply_streak_freeze",
        payloadJson = buildJsonObject {
            put("p_day_key", dayKey)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun claimEventTier(
        eventId: String,
        tier: Int,
        track: String,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "claim_event_tier",
        payloadJson = buildJsonObject {
            put("p_event_id", eventId)
            put("p_tier", tier)
            put("p_track", track)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun claimAnnouncementGift(
        announcementId: String,
        idempotencyKey: String
    ): RemoteHttpResult = callRpcHttp(
        rpcName = "claim_announcement_gift",
        payloadJson = buildJsonObject {
            put("p_announcement_id", announcementId)
            put("p_idempotency_key", idempotencyKey)
        }.toString()
    )

    suspend fun savePenguinState(penguinStateJson: String): Boolean {
        val parsed = runCatching { json.parseToJsonElement(penguinStateJson) }.getOrNull() ?: return false
        val body = buildJsonObject {
            put("p_state", parsed)
        }.toString()
        return callRpcHttp("save_penguin_state", body).isSuccess
    }

    suspend fun syncClientProStatus(
        productId: String?,
        purchaseToken: String? = null
    ): Boolean = syncClientProStatusDetailed(
        productId = productId,
        purchaseToken = purchaseToken
    ).isVerified

    suspend fun syncClientProStatusDetailed(
        productId: String?,
        purchaseToken: String? = null
    ): ProReceiptVerificationResult {
        val body = buildJsonObject {
            put("platform", "android")
            if (!productId.isNullOrBlank()) {
                put("product_id", productId)
            }
            if (!purchaseToken.isNullOrBlank()) {
                put("purchase_token", purchaseToken)
            }
        }.toString()
        val res = executeAuthorized(
            path = "/functions/v1/verify-pro-receipt",
            method = HttpVerb.POST,
            payloadJson = body,
            preferMinimal = false,
            explicitToken = null,
            requireUserSession = true
        )
        if (res.isSuccess) {
            val dto = res.body?.let { decodeOrNull<ProReceiptVerifyResponseDto>(it) }
            return ProReceiptVerificationResult(
                status = ProReceiptVerificationStatus.VERIFIED,
                active = dto?.active,
                productId = dto?.productId?.takeIf { it.isNotBlank() } ?: productId,
                expiresAtEpochMillis = RemoteTimestamps.parseEpochMillis(dto?.expiresAtIso),
                acknowledged = dto?.acknowledged == true,
                granted = dto?.granted,
                fishBalance = dto?.fishBalance
            )
        }
        val status = when {
            res.networkFailed || res.statusCode >= 500 || res.statusCode == 408 || res.statusCode == 429 ->
                ProReceiptVerificationStatus.UNAVAILABLE
            res.statusCode == 409 -> ProReceiptVerificationStatus.ACCOUNT_CONFLICT
            else -> ProReceiptVerificationStatus.REJECTED
        }
        return ProReceiptVerificationResult(status = status)
    }

    suspend fun recordAnalyticsEvents(events: List<AnalyticsEventPayloadDto>): Boolean {
        if (events.isEmpty()) return true
        val body = buildJsonObject {
            put("p_events", json.encodeToJsonElement(events))
        }.toString()
        return callRpcHttp("record_analytics_events", body).isSuccess
    }

    suspend fun callRpc(rpcName: String, payloadJson: String, accessToken: String? = null): String? {
        val res = callRpcHttp(rpcName, payloadJson, accessToken)
        return if (res.isSuccess) res.body else null
    }

    suspend fun callRpcHttp(
        rpcName: String,
        payloadJson: String,
        accessToken: String? = null
    ): RemoteHttpResult = executeAuthorized(
        path = "/rest/v1/rpc/$rpcName",
        method = HttpVerb.POST,
        payloadJson = payloadJson,
        preferMinimal = false,
        explicitToken = accessToken,
        requireUserSession = true
    )

    private suspend fun authorizedGet(pathWithQuery: String): String? {
        val res = executeAuthorized(
            path = pathWithQuery,
            method = HttpVerb.GET,
            payloadJson = null,
            preferMinimal = false,
            explicitToken = null,
            requireUserSession = false
        )
        return if (res.isSuccess) res.body else null
    }

    private enum class HttpVerb {
        GET,
        POST,
        PATCH
    }

    private suspend fun executeAuthorized(
        path: String,
        method: HttpVerb,
        payloadJson: String?,
        preferMinimal: Boolean,
        explicitToken: String?,
        requireUserSession: Boolean
    ): RemoteHttpResult {
        val cfg = config ?: return RemoteHttpResult(0, null, networkFailed = true)
        val client = http ?: return RemoteHttpResult(0, null, networkFailed = true)
        val firstBearer = resolveBearerToken(
            explicitToken = explicitToken,
            forceRefresh = false,
            fallbackKey = if (requireUserSession) null else cfg.anonKey
        ) ?: return RemoteHttpResult(statusCode = 401, body = null, networkFailed = false)
        val first = performSingleHttp(cfg, client, path, method, payloadJson, preferMinimal, firstBearer)
        if (first.statusCode != 401 || !explicitToken.isNullOrBlank()) {
            return first
        }
        val refreshedBearer = resolveBearerToken(
            explicitToken = null,
            forceRefresh = true,
            fallbackKey = null
        ) ?: return first
        return performSingleHttp(cfg, client, path, method, payloadJson, preferMinimal, refreshedBearer)
    }

    private suspend fun resolveBearerToken(
        explicitToken: String?,
        forceRefresh: Boolean,
        fallbackKey: String?
    ): String? {
        if (!explicitToken.isNullOrBlank()) return explicitToken
        val session = sessionStore?.ensureSession(
            forceRefresh = forceRefresh,
            hasLinkedIdentity = hasLinkedIdentity
        )
        return session?.accessToken?.takeIf { it.isNotBlank() } ?: fallbackKey
    }

    private suspend fun performSingleHttp(
        cfg: SupabaseEndpointConfig,
        client: HttpClient,
        path: String,
        method: HttpVerb,
        payloadJson: String?,
        preferMinimal: Boolean,
        bearerToken: String
    ): RemoteHttpResult = runCatching {
        val fullUrl = "${cfg.url.trimEnd('/')}$path"
        val response: HttpResponse = when (method) {
            HttpVerb.GET -> client.get(fullUrl) {
                header("apikey", cfg.anonKey)
                header("Authorization", "Bearer $bearerToken")
            }
            HttpVerb.POST -> client.post(fullUrl) {
                header("apikey", cfg.anonKey)
                header("Authorization", "Bearer $bearerToken")
                if (preferMinimal) header("Prefer", "return=minimal")
                contentType(ContentType.Application.Json)
                setBody(payloadJson ?: "{}")
            }
            HttpVerb.PATCH -> client.patch(fullUrl) {
                header("apikey", cfg.anonKey)
                header("Authorization", "Bearer $bearerToken")
                if (preferMinimal) header("Prefer", "return=minimal")
                contentType(ContentType.Application.Json)
                setBody(payloadJson ?: "{}")
            }
        }
        RemoteHttpResult(
            statusCode = response.status.value,
            body = response.bodyAsText(),
            networkFailed = false
        )
    }.getOrElse {
        RemoteHttpResult(statusCode = 0, body = null, networkFailed = true)
    }

    private inline fun <reified T> decodeOrNull(raw: String): T? =
        runCatching { json.decodeFromString<T>(raw) }.getOrNull()

    private fun urlEncode(raw: String): String =
        URLEncoder.encode(raw, Charsets.UTF_8.name())

    companion object {
        private val loaderJson = Json { ignoreUnknownKeys = true }

        fun fromAssets(context: Context): SupabaseRemoteClient {
            val cfg = runCatching {
                context.assets.open("supabase.json").bufferedReader(Charsets.UTF_8).use {
                    loaderJson.decodeFromString<SupabaseEndpointConfig>(it.readText())
                }
            }.getOrNull()?.takeIf { it.isValid }
            return SupabaseRemoteClient(
                config = cfg,
                tokenStorage = PrefsSupabaseTokenStorage(context)
            )
        }
    }
}
