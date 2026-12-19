package com.peelpage.penguinjournal.core.data.supabase

import com.peelpage.penguinjournal.core.data.catalog.CatalogLoader
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestKind
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.util.Base64
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class SupabaseRemoteIntegrationTest {
    private lateinit var serverSocket: ServerSocket
    private val executor = Executors.newCachedThreadPool()
    private val running = AtomicBoolean(true)
    private var port: Int = 0

    private val signUpCalls = AtomicInteger(0)
    private val refreshCalls = AtomicInteger(0)
    private val forceNext401 = AtomicBoolean(false)
    private val activeSeasonalEnabled = AtomicBoolean(true)
    private val recordedRpcBodies = ConcurrentHashMap<String, String>()
    private val observedAuthHeaders = CopyOnWriteArrayList<String>()

    private val validJwt1 = buildJwt(expEpochSeconds = System.currentTimeMillis() / 1000L + 3600L)
    private val validJwt2 = buildJwt(expEpochSeconds = System.currentTimeMillis() / 1000L + 7200L)
    private val testUserId = "b1000000-0000-4000-8000-000000000099"

    @Before
    fun setUp() {
        serverSocket = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
        port = serverSocket.localPort
        executor.submit {
            while (running.get() && !serverSocket.isClosed) {
                val socket = runCatching { serverSocket.accept() }.getOrNull() ?: break
                executor.submit { handleClientSocket(socket) }
            }
        }
    }

    @After
    fun tearDown() {
        running.set(false)
        runCatching { serverSocket.close() }
        executor.shutdownNow()
    }

    @Test
    fun fullBackendSettingsAndRpcIntegrationFlowWithoutMocks() = runBlocking {
        val client = SupabaseRemoteClient(
            config = SupabaseEndpointConfig(
                url = "http://127.0.0.1:$port",
                anonKey = "test-anon-key"
            ),
            tokenStorage = InMemorySupabaseTokenStorage()
        )
        assertTrue(client.isConfigured)

        val bundle = client.fetchRemoteConfigBundle()
        assertNotNull(bundle)
        assertEquals(1, signUpCalls.get())
        assertEquals(45, bundle?.economyRules?.dailyFirstJournalFish)
        assertEquals(2.0, bundle?.economyRules?.proFishMultiplier ?: 0.0, 0.001)
        assertEquals(25, bundle?.resolvedRewardRules()?.get("penguin_level_gift")?.amount)

        val quests = bundle?.questPool.orEmpty()
        assertEquals(1, quests.size)
        assertEquals("q_admin_custom", quests.first().id)
        assertEquals(DailyQuestKind.WRITE_JOURNAL, quests.first().kind)
        assertEquals(25, quests.first().rewardFish)
        assertEquals("后台自定义写手账任务", quests.first().resolveTitle("zh", "fallback"))

        val achievements = bundle?.achievements.orEmpty()
        assertEquals(1, achievements.size)
        assertEquals("ten_pages", achievements.first().id)
        assertEquals(80, achievements.first().rewardFish)
        assertEquals("十页里程碑（后台改）", achievements.first().resolveTitle("zh", "fallback"))

        forceNext401.set(true)
        val remotePacks = client.fetchRemotePacks()
        assertNotNull(remotePacks)
        assertEquals(1, refreshCalls.get())
        val mergedPacks = CatalogLoader.mergePacks(
            bundled = listOf(
                StickerPack(
                    id = "a1000000-0000-4000-8000-000000000002",
                    slug = "cozy_winter",
                    regularPriceFish = 300,
                    proPriceFish = 0,
                    items = listOf(StickerItem(itemKey = "stk_mood_cozy"))
                )
            ),
            remote = remotePacks
        )
        val updatedWinter = mergedPacks.first { it.slug == "cozy_winter" }
        assertEquals(180, updatedWinter.regularPriceFish)
        assertEquals("Polar Studio", updatedWinter.resolvedAuthorName)
        assertEquals("https://cdn.peelpage.test/cozy.png", updatedWinter.items.first().resolvedRemoteUrl)

        val remoteItems = client.fetchRemoteShopItems()
        assertNotNull(remoteItems)
        val mergedItems = CatalogLoader.mergeItems(
            bundled = listOf(
                ShopItem(
                    id = "food_cocoa",
                    kind = ShopItemKind.FOOD,
                    regularPriceFish = 25,
                    proPriceFish = 20
                )
            ),
            remote = remoteItems
        )
        assertEquals(12, mergedItems.first { it.id == "food_cocoa" }.salePriceFish)

        val templates = client.fetchRemoteTemplates()
        assertNotNull(templates)
        val mergedTemplates = RemoteTemplateDto.mergeWithBundled(JournalTemplate.bundledPresets, templates.orEmpty())
        val adminTpl = mergedTemplates.firstOrNull { it.id == "tpl_admin_aurora" }
        assertNotNull(adminTpl)
        assertEquals("极光观察手账", adminTpl?.title("zh"))
        assertEquals("stk_mood_star", adminTpl?.effectiveArtworkKey)
        assertEquals(1, adminTpl?.items?.size)

        val nowMs = RemoteTimestamps.parseEpochMillis("2026-12-12T04:00:00Z")!!
        val eventSnap = client.fetchActiveSeasonalEvent(nowMs)
        assertNotNull(eventSnap?.activeEvent)
        assertEquals("evt_winter_gala", eventSnap?.activeEvent?.id)
        assertEquals(60, eventSnap?.remoteProgress?.points)

        activeSeasonalEnabled.set(false)
        val disabledSnap = client.fetchActiveSeasonalEvent(nowMs)
        assertNotNull(disabledSnap)
        assertNull(disabledSnap?.activeEvent)

        val anns = client.fetchRemoteAnnouncements().orEmpty()
        val claimedIds = client.fetchClaimedAnnouncementIds().orEmpty()
        val eligibleLetters = anns.mapNotNull {
            it.toLetterIfEligible(
                nowEpochMillis = nowMs,
                appVersion = "2.1.0",
                isRead = false,
                giftClaimed = claimedIds.contains(it.id.lowercase())
            )
        }
        assertEquals(1, eligibleLetters.size)
        assertEquals("c1000000-0000-4000-8000-000000000001", eligibleLetters.first().id)
        assertEquals(50, eligibleLetters.first().giftFish)

        val profile = client.fetchUserProfile(testUserId)
        assertEquals("PG-ADM777", profile?.displayCode)
        assertEquals(520, profile?.fishBalance)
        assertTrue(profile?.isPro == true)
        assertEquals("admin_grant", profile?.proSource)

        assertTrue(client.claimJournalReward("2026-12-12", "entry_1", 7).isSuccess)
        assertTrue(client.claimGenericReward("quest", "2026-12-12:q_admin_custom", "quest:2026-12-12:q_admin_custom").isSuccess)
        assertTrue(client.purchaseStickerPack("a1000000-0000-4000-8000-000000000002", "shop:pack:1").isSuccess)
        assertTrue(client.purchaseShopItem("food_cocoa", 1, "item:cocoa:1").isSuccess)
        assertTrue(client.consumeShopItem("food_cocoa", 1, "consume:cocoa:1", "feed_snack").isSuccess)
        assertTrue(client.pullGacha("gacha:1").isSuccess)
        assertTrue(client.claimProMonthlyPerks("2026-12", "pro:2026-12").isSuccess)
        assertTrue(client.applyStreakFreeze("2026-12-11", "freeze:1").isSuccess)
        assertTrue(client.claimEventTier("evt_winter_gala", 1, "free", "event:1").isSuccess)
        assertTrue(client.claimAnnouncementGift("c1000000-0000-4000-8000-000000000001", "mail:gift:1").isSuccess)
        assertTrue(client.savePenguinState("""{"name":"Pip","hunger":90}"""))
        assertTrue(
            client.syncClientProStatus(
                isPro = true,
                isLifetime = false,
                expiresAtEpochMillis = nowMs + 86_400_000L,
                productId = "peelpage.pro.monthly"
            )
        )
        assertTrue(
            client.recordAnalyticsEvents(
                listOf(
                    AnalyticsEventPayloadDto(
                        eventName = "app_open",
                        properties = mapOf("tab" to "journal"),
                        appVersion = "2.1.0",
                        platform = "android",
                        createdAtIso = "2026-12-12T04:00:00Z"
                    )
                )
            )
        )

        assertTrue(recordedRpcBodies.containsKey("claim_journal_reward"))
        assertTrue(recordedRpcBodies["claim_journal_reward"].orEmpty().contains("p_entry_kind"))
        assertTrue(recordedRpcBodies.containsKey("pull_gacha"))
        assertTrue(recordedRpcBodies["pull_gacha"].orEmpty().contains("p_use_voucher"))
        assertTrue(recordedRpcBodies.containsKey("fn:verify-pro-receipt"))
        assertTrue(recordedRpcBodies.containsKey("purchase_item"))
        assertTrue(recordedRpcBodies.containsKey("record_analytics_events"))
        assertTrue(observedAuthHeaders.any { it == "Bearer $validJwt2" })
    }

    private data class ParsedHttpRequest(
        val method: String,
        val path: String,
        val headers: Map<String, String>,
        val body: String
    )

    private fun handleClientSocket(socket: Socket) {
        socket.use { sock ->
            sock.soTimeout = 5000
            val input = BufferedInputStream(sock.getInputStream())
            val req = readHttpRequest(input) ?: return
            val (status, jsonBody) = routeRequest(req)
            writeHttpResponse(sock, status, jsonBody)
        }
    }

    private fun readHttpRequest(input: BufferedInputStream): ParsedHttpRequest? {
        val headerBuf = ByteArrayOutputStream()
        var state = 0
        while (true) {
            val b = input.read()
            if (b == -1) return null
            headerBuf.write(b)
            state = when {
                state == 0 && b == '\r'.code -> 1
                state == 1 && b == '\n'.code -> 2
                state == 2 && b == '\r'.code -> 3
                state == 3 && b == '\n'.code -> 4
                else -> 0
            }
            if (state == 4) break
        }
        val headerLines = headerBuf.toString("UTF-8").split("\r\n").filter { it.isNotEmpty() }
        if (headerLines.isEmpty()) return null
        val requestParts = headerLines.first().split(' ')
        if (requestParts.size < 2) return null

        val headers = LinkedHashMap<String, String>()
        for (line in headerLines.drop(1)) {
            val idx = line.indexOf(':')
            if (idx > 0) {
                headers[line.substring(0, idx).trim().lowercase()] = line.substring(idx + 1).trim()
            }
        }
        val contentLength = headers["content-length"]?.toIntOrNull() ?: 0
        val bodyBytes = ByteArray(contentLength)
        var offset = 0
        while (offset < contentLength) {
            val read = input.read(bodyBytes, offset, contentLength - offset)
            if (read <= 0) break
            offset += read
        }
        val path = runCatching { URI.create(requestParts[1]).path }.getOrDefault(requestParts[1].substringBefore('?'))
        return ParsedHttpRequest(
            method = requestParts[0],
            path = path,
            headers = headers,
            body = String(bodyBytes, 0, offset, Charsets.UTF_8)
        )
    }

    private fun routeRequest(req: ParsedHttpRequest): Pair<Int, String> {
        if (req.path == "/auth/v1/signup") {
            signUpCalls.incrementAndGet()
            return 200 to """{"access_token":"$validJwt1","refresh_token":"rt-1","user":{"id":"$testUserId"}}"""
        }
        if (req.path == "/auth/v1/token") {
            refreshCalls.incrementAndGet()
            return 200 to """{"access_token":"$validJwt2","refresh_token":"rt-2","user":{"id":"$testUserId"}}"""
        }

        observedAuthHeaders += req.headers["authorization"].orEmpty()
        if (forceNext401.compareAndSet(true, false)) {
            return 401 to """{"message":"JWT expired"}"""
        }

        if (req.path.startsWith("/rest/v1/rpc/")) {
            val rpcName = req.path.removePrefix("/rest/v1/rpc/")
            recordedRpcBodies[rpcName] = req.body
            return 200 to rpcPayload(rpcName)
        }
        if (req.path.startsWith("/functions/v1/")) {
            val fnName = req.path.removePrefix("/functions/v1/")
            recordedRpcBodies["fn:$fnName"] = req.body
            return 200 to """{"status":"ok","verified":true}"""
        }

        return when (req.path) {
            "/rest/v1/app_remote_config" -> 200 to remoteConfigPayload()
            "/rest/v1/sticker_packs" -> 200 to stickerPacksPayload()
            "/rest/v1/shop_items" -> 200 to shopItemsPayload()
            "/rest/v1/templates" -> 200 to templatesPayload()
            "/rest/v1/seasonal_events" -> 200 to seasonalEventsPayload()
            "/rest/v1/user_event_progress" -> 200 to """[{"points":60,"claimed_free_tiers":[1],"claimed_pro_tiers":[]}]"""
            "/rest/v1/announcements" -> 200 to announcementsPayload()
            "/rest/v1/announcement_gift_claims" -> 200 to """[]"""
            "/rest/v1/user_profiles" -> 200 to userProfilePayload()
            else -> 200 to """[]"""
        }
    }

    private fun writeHttpResponse(socket: Socket, status: Int, body: String) {
        val bytes = body.toByteArray(Charsets.UTF_8)
        val statusText = if (status == 401) "Unauthorized" else "OK"
        val header = buildString {
            append("HTTP/1.1 $status $statusText\r\n")
            append("Content-Type: application/json; charset=utf-8\r\n")
            append("Content-Length: ${bytes.size}\r\n")
            append("Connection: close\r\n\r\n")
        }.toByteArray(Charsets.UTF_8)
        val out = socket.getOutputStream()
        out.write(header)
        out.write(bytes)
        out.flush()
    }

    private fun userProfilePayload(): String =
        """
        [
          {
            "id": "$testUserId",
            "display_code": "PG-ADM777",
            "fish_balance": 520,
            "is_pro": true,
            "pro_source": "admin_grant",
            "pro_expires_at": "2027-06-01T00:00:00Z",
            "penguin_state": {"name": "Pebble", "affectionXP": 120}
          }
        ]
        """.trimIndent()

    private fun remoteConfigPayload(): String =
        """
        [
          {
            "config_key": "economy_rules",
            "config_value": {
              "welcome_bonus_fish": 60,
              "daily_first_journal_fish": 45,
              "extra_journal_fish": 15,
              "daily_journal_fish_cap": 90,
              "streak_7_bonus_fish": 120,
              "pro_fish_multiplier": 2.0
            }
          },
          {
            "config_key": "reward_rules",
            "config_value": {
              "penguin_level_gift": {"amount": 25, "daily_cap": 300}
            }
          },
          {
            "config_key": "quest_definitions",
            "config_value": [
              {
                "id": "q_admin_custom",
                "title_i18n": {"zh": "后台自定义写手账任务", "en": "Admin Custom Journal Quest"},
                "trigger_type": "journal_save",
                "target_count": 1,
                "reward_fish": 25,
                "is_active": true
              }
            ]
          },
          {
            "config_key": "achievement_definitions",
            "config_value": [
              {
                "id": "ten_pages",
                "metric": "total_entries",
                "title_i18n": {"zh": "十页里程碑（后台改）", "en": "Ten Pages Updated"},
                "badge_asset_key": "stk_ach_ten_pages",
                "threshold": 10,
                "reward_fish": 80,
                "is_active": true
              }
            ]
          }
        ]
        """.trimIndent()

    private fun stickerPacksPayload(): String =
        """
        [
          {
            "id": "A1000000-0000-4000-8000-000000000002",
            "slug": "cozy_winter",
            "category": "sticker_pack",
            "status": "published",
            "title_i18n": {"zh": "暖冬特辑"},
            "description_i18n": {"zh": "后台更新价格与署名"},
            "regular_price_fish": 180,
            "pro_price_fish": 0,
            "is_pro_exclusive": false,
            "sort_order": 20,
            "author_name": "Polar Studio",
            "sticker_items": [
              {
                "id": "a2000000-0000-4000-8000-000000000007",
                "item_key": "stk_mood_cozy",
                "image_url": "https://cdn.peelpage.test/cozy.png",
                "is_mood_eligible": true,
                "sort_order": 0
              }
            ]
          }
        ]
        """.trimIndent()

    private fun shopItemsPayload(): String =
        """
        [
          {
            "id": "food_cocoa",
            "kind": "food",
            "title_i18n": {"zh": "棉花糖热可可", "en": "Marshmallow Cocoa"},
            "description_i18n": {},
            "asset_key": "stk_winter_cocoa_mug",
            "regular_price_fish": 25,
            "pro_price_fish": 15,
            "sale_price_fish": 12,
            "sale_until": "2027-01-01T00:00:00Z",
            "is_pro_exclusive": false,
            "is_available": true,
            "stackable": true,
            "sort_order": 10,
            "metadata_json": "{\"hunger\":30,\"affection\":18}"
          }
        ]
        """.trimIndent()

    private fun templatesPayload(): String =
        """
        [
          {
            "id": "tpl_admin_aurora",
            "category": "seasonal",
            "title_i18n": {"zh": "极光观察手账", "en": "Aurora Watch"},
            "description_i18n": {"zh": "记录夜空色彩"},
            "preview_asset_key": "stk_mood_star",
            "prompt_i18n": {"zh": "今晚的天空颜色："},
            "canvas_json": {
              "version": 1,
              "canvasReferenceWidth": 390,
              "items": [
                {
                  "id": "i1",
                  "type": "sticker",
                  "stickerId": "stk_mood_star",
                  "x": 0.8,
                  "y": 0.2,
                  "widthRatio": 0.22,
                  "rotationDeg": 0.0,
                  "zIndex": 1
                }
              ]
            },
            "is_pro_only": false,
            "is_active": true,
            "sort_order": 5
          }
        ]
        """.trimIndent()

    private fun seasonalEventsPayload(): String {
        if (!activeSeasonalEnabled.get()) return "[]"
        return """
        [
          {
            "id": "evt_winter_gala",
            "slug": "winter-gala",
            "title_i18n": {"zh": "冬日极光盛典", "en": "Winter Aurora Gala"},
            "badge_asset_key": "stk_ui_event_lantern",
            "available_from": "2026-12-01T00:00:00Z",
            "available_until": "2027-01-15T00:00:00Z",
            "is_active": true,
            "tiers": [
              {"tier": 1, "points_required": 20, "free_reward_fish": 25, "pro_reward_fish": 40}
            ]
          }
        ]
        """.trimIndent()
    }

    private fun announcementsPayload(): String =
        """
        [
          {
            "id": "c1000000-0000-4000-8000-000000000001",
            "kind": "penguin_letter",
            "min_app_version": "2.0.0",
            "title_i18n": {"zh": "双端同步上线礼"},
            "body_i18n": {"zh": "欢迎使用双端同步配置"},
            "gift_fish": 50,
            "starts_at": "2026-12-01T00:00:00Z",
            "is_active": true,
            "created_at": "2026-12-10T00:00:00Z"
          },
          {
            "id": "c1000000-0000-4000-8000-000000000002",
            "kind": "announcement",
            "min_app_version": "9.0.0",
            "title_i18n": {"zh": "未来版本公告"},
            "body_i18n": {"zh": "不应在 2.1.0 显示"},
            "gift_fish": 0,
            "starts_at": "2026-12-01T00:00:00Z",
            "is_active": true,
            "created_at": "2026-12-10T00:00:00Z"
          }
        ]
        """.trimIndent()

    private fun rpcPayload(rpcName: String): String = when (rpcName) {
        "claim_journal_reward", "claim_reward" -> """{"status":"claimed","delta":45,"fish_balance":565}"""
        "purchase_sticker_pack" -> """{"status":"purchased","paid_fish":180,"acquired_via":"fish_regular","fish_balance":385}"""
        "purchase_item" -> """{"status":"purchased","paid_fish":12,"acquired_via":"sale","fish_balance":373,"quantity":1}"""
        "consume_item" -> """{"status":"consumed","quantity":0}"""
        "pull_gacha" -> """{"status":"drawn","item_id":"gacha_aurora_seal","rarity":"common","is_duplicate":false,"refund_fish":0,"fish_balance":313}"""
        "claim_pro_monthly_perks" -> """{"status":"claimed","granted_freeze":true}"""
        "apply_streak_freeze" -> """{"status":"applied","remaining":0}"""
        "claim_event_tier" -> """{"status":"claimed","delta":25,"fish_balance":338}"""
        "claim_announcement_gift" -> """{"status":"claimed","gift_fish":50,"fish_balance":388}"""
        "record_analytics_events" -> """1"""
        else -> """{"status":"ok"}"""
    }

    private fun buildJwt(expEpochSeconds: Long): String {
        val header = Base64.getUrlEncoder().withoutPadding().encodeToString("""{"alg":"HS256","typ":"JWT"}""".toByteArray())
        val payload = Base64.getUrlEncoder().withoutPadding().encodeToString("""{"sub":"$testUserId","exp":$expEpochSeconds}""".toByteArray())
        return "$header.$payload.sig"
    }
}
