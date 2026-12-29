package com.peelpage.penguinjournal.core.data.store

import com.peelpage.penguinjournal.core.data.db.CommerceDao
import com.peelpage.penguinjournal.core.data.db.CommerceProfileEntity
import com.peelpage.penguinjournal.core.data.db.FishLedgerEntity
import com.peelpage.penguinjournal.core.data.db.OwnedItemEntity
import com.peelpage.penguinjournal.core.data.db.OwnedPackEntity
import com.peelpage.penguinjournal.core.data.supabase.InMemorySupabaseTokenStorage
import com.peelpage.penguinjournal.core.data.supabase.RemoteUserProfileDto
import com.peelpage.penguinjournal.core.data.supabase.SupabaseAuthSession
import com.peelpage.penguinjournal.core.data.supabase.SupabaseEndpointConfig
import com.peelpage.penguinjournal.core.data.supabase.SupabaseRemoteClient
import com.peelpage.penguinjournal.core.domain.economy.RewardCalculator
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.Base64
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

class PeelRemoteSyncCoordinatorTest {
    private lateinit var serverSocket: ServerSocket
    private val executor = Executors.newCachedThreadPool()
    private val running = AtomicBoolean(true)
    private var port: Int = 0

    private data class RecordedHttpRequest(
        val path: String,
        val authorization: String,
        val body: String
    )

    private val testUserId = "d1000000-0000-4000-8000-000000000077"
    private val testAnonKey = "test-anon-key"
    private val validJwt = buildJwt(System.currentTimeMillis() / 1000L + 3600L, subject = testUserId)
    private val refreshedJwt = buildJwt(System.currentTimeMillis() / 1000L + 7200L, subject = testUserId, tag = "refreshed")
    private val recordedRequests = CopyOnWriteArrayList<RecordedHttpRequest>()
    private val recordedClaimRewardPayloads = CopyOnWriteArrayList<String>()
    private val signupResponder = AtomicReference<() -> Pair<Int, String>> {
        200 to """{"access_token":"$validJwt","refresh_token":"ref_tok","user":{"id":"$testUserId"}}"""
    }
    private val refreshResponder = AtomicReference<(String) -> Pair<Int, String>> {
        200 to """{"access_token":"$refreshedJwt","refresh_token":"ref_tok_2","user":{"id":"$testUserId"}}"""
    }
    private val claimRewardResponder = AtomicReference<(RecordedHttpRequest) -> Pair<Int, String>> {
        200 to """{"status":"granted","delta":15,"fish_balance":165}"""
    }
    private val claimJournalResponder = AtomicReference<(RecordedHttpRequest) -> Pair<Int, String>> {
        200 to """{"grants":[],"fish_balance":180,"computed_streak":1}"""
    }
    private val announcementsResponder = AtomicReference<(RecordedHttpRequest) -> Pair<Int, String>> {
        200 to """[]"""
    }

    private class FakeCommerceDao : CommerceDao {
        var profile: CommerceProfileEntity? = null
        val ownedPacks = LinkedHashMap<Pair<String, String>, OwnedPackEntity>()
        val ownedItems = LinkedHashMap<Pair<String, String>, OwnedItemEntity>()
        val ledger = LinkedHashMap<String, FishLedgerEntity>()

        override fun observeProfile(): Flow<CommerceProfileEntity?> = MutableStateFlow(profile)
        override suspend fun getProfile(): CommerceProfileEntity? = profile
        override suspend fun upsertProfile(profile: CommerceProfileEntity) {
            this.profile = profile
        }

        override fun observeOwnedPacks(): Flow<List<OwnedPackEntity>> = MutableStateFlow(ownedPacks.values.toList())
        override suspend fun getOwnedPacksSnapshot(): List<OwnedPackEntity> = ownedPacks.values.toList()
        override suspend fun upsertOwnedPack(pack: OwnedPackEntity) {
            ownedPacks[pack.userId to pack.packID] = pack
        }

        override fun observeOwnedItems(): Flow<List<OwnedItemEntity>> = MutableStateFlow(ownedItems.values.toList())
        override suspend fun getOwnedItemsSnapshot(): List<OwnedItemEntity> = ownedItems.values.toList()
        override suspend fun getOwnedItem(userId: String, itemId: String): OwnedItemEntity? =
            ownedItems[userId to itemId]

        override suspend fun upsertOwnedItem(item: OwnedItemEntity) {
            ownedItems[item.userId to item.itemID] = item
        }

        override suspend fun deleteOwnedItem(userId: String, itemId: String) {
            ownedItems.remove(userId to itemId)
        }

        override fun observeLedger(): Flow<List<FishLedgerEntity>> = MutableStateFlow(ledger.values.toList())
        override suspend fun getAllLedgerSnapshot(): List<FishLedgerEntity> = ledger.values.toList()
        override suspend fun getLedgerByKey(key: String): FishLedgerEntity? = ledger[key]
        override suspend fun insertLedgerIgnore(entry: FishLedgerEntity): Long {
            if (ledger.containsKey(entry.idempotencyKey)) return -1L
            ledger[entry.idempotencyKey] = entry
            return 1L
        }

        override suspend fun upsertLedger(entry: FishLedgerEntity) {
            ledger[entry.idempotencyKey] = entry
        }

        override suspend fun getUnsyncedLedger(): List<FishLedgerEntity> =
            ledger.values.filter { !it.remoteSynced }.sortedBy { it.createdAtEpochMillis }

        override suspend fun deleteLedgerByKey(key: String) {
            ledger.remove(key)
        }

        override suspend fun migrateLedgerUser(oldUserId: String, newUserId: String) {
            for ((k, v) in ledger.toMap()) {
                if (v.userId == oldUserId) ledger[k] = v.copy(userId = newUserId)
            }
        }

        override suspend fun purgeLedgerNotMatchingUser(userId: String) {
            ledger.entries.removeIf { it.value.userId != userId }
        }

        override suspend fun purgeOwnedPacksNotMatchingUser(userId: String) {
            ownedPacks.entries.removeIf { it.value.userId != userId }
        }

        override suspend fun purgeOwnedItemsNotMatchingUser(userId: String) {
            ownedItems.entries.removeIf { it.value.userId != userId }
        }

        override suspend fun deleteAllProfiles() {
            profile = null
        }

        override suspend fun deleteAllOwnedPacks() {
            ownedPacks.clear()
        }

        override suspend fun deleteAllOwnedItems() {
            ownedItems.clear()
        }

        override suspend fun deleteAllLedger() {
            ledger.clear()
        }
    }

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

    private fun newClient(
        storage: InMemorySupabaseTokenStorage = InMemorySupabaseTokenStorage(),
        hasLinkedIdentity: Boolean = false
    ): SupabaseRemoteClient = SupabaseRemoteClient(
        config = SupabaseEndpointConfig("http://127.0.0.1:$port", testAnonKey),
        tokenStorage = storage
    ).also {
        it.hasLinkedIdentity = hasLinkedIdentity
    }

    private fun newCoordinator(
        dao: FakeCommerceDao,
        client: SupabaseRemoteClient = newClient()
    ): PeelRemoteSyncCoordinator = PeelRemoteSyncCoordinator(dao, client)

    private fun seedProfile(dao: FakeCommerceDao, authSub: String = "", fishBalance: Int = 100) {
        dao.profile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            authSub = authSub,
            displayCode = "PG-SYNC01",
            fishBalance = fishBalance
        )
    }

    @Test
    fun offlineVoucherReplaysOneAtomicPullWithoutSpendingFish() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 150)
        val key = "gacha_voucher:offline_qa"
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = key, userId = testUserId, delta = 0, balanceAfter = 150,
                reasonType = "gacha_voucher_pull", refID = "item_gacha_voucher",
                createdAtEpochMillis = 1000L, remoteSynced = false
            )
        )
        val coordinator = newCoordinator(dao)
        val prizes = mutableListOf<String>()
        repeat(2) { coordinator.flushPendingLedger { prizes.add(it) } }
        val request = recordedRequests.single { it.path == "/rest/v1/rpc/pull_gacha" }
        assertTrue(request.body.contains(key))
        assertTrue(request.body.contains("\"p_use_voucher\":true"))
        assertEquals(listOf("gacha_ice_tea"), prizes)
        assertTrue(dao.getUnsyncedLedger().isEmpty())
        assertEquals(150, dao.getProfile()?.fishBalance)
    }

    @Test
    fun flushGenericRewardHttp200MarksRowSyncedAndUpdatesBalance() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 150)
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "quest:2026-12-12:write_journal",
                userId = testUserId,
                delta = 15,
                balanceAfter = 165,
                reasonType = "quest",
                refID = "2026-12-12:write_journal",
                createdAtEpochMillis = 1_000L,
                remoteSynced = false
            )
        )
        claimRewardResponder.set { 200 to """{"status":"granted","delta":15,"fish_balance":165}""" }

        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        assertEquals(1, recordedClaimRewardPayloads.size)
        assertTrue(dao.getUnsyncedLedger().isEmpty())
        assertTrue(dao.getLedgerByKey("quest:2026-12-12:write_journal")?.remoteSynced == true)
        assertEquals(165, dao.getProfile()?.fishBalance)

        // Second flush does not resend already-synced row
        coordinator.flushPendingLedger { }
        assertEquals(1, recordedClaimRewardPayloads.size)
    }

    @Test
    fun flushGenericRewardTerminal4xxPoisonPillsAreDroppedAndNeverRetriedInfinitely() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 100)

        val terminalCases = listOf(
            Triple("poison:400", "penguin_level_gift", 400 to """{"code":"P0001","message":"INTERNAL_REWARD_REASON"}"""),
            Triple("poison:403", "seasonal_event", 403 to """{"message":"Forbidden"}"""),
            Triple("poison:404", "mood_jar", 404 to """{"message":"Not Found"}"""),
            Triple("poison:409", "achievement", 409 to """{"message":"Conflict"}"""),
            Triple("poison:422", "return_gift", 422 to """{"message":"Unprocessable Entity"}""")
        )
        val responseByKey = terminalCases.associate { (key, _, resp) -> key to resp }
        terminalCases.forEachIndexed { idx, (key, reason, _) ->
            dao.upsertLedger(
                FishLedgerEntity(
                    idempotencyKey = key,
                    userId = testUserId,
                    delta = 20,
                    balanceAfter = 120,
                    reasonType = reason,
                    refID = "ref_$idx",
                    createdAtEpochMillis = 1_000L + idx,
                    remoteSynced = false
                )
            )
        }

        claimRewardResponder.set { req ->
            val key = Json.parseToJsonElement(req.body).jsonObject["p_idempotency_key"]?.jsonPrimitive?.content.orEmpty()
            responseByKey[key] ?: (500 to """{"message":"unexpected"}""")
        }

        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        assertEquals(terminalCases.size, recordedClaimRewardPayloads.size)
        assertTrue("All terminal 4xx rows must be dropped from unsynced queue", dao.getUnsyncedLedger().isEmpty())
        for ((key, _, _) in terminalCases) {
            assertNull("Dropped poison-pill row $key must be deleted", dao.getLedgerByKey(key))
        }

        // Subsequent flush sends ZERO requests (no infinite poison-pill retry loop)
        coordinator.flushPendingLedger { }
        assertEquals(terminalCases.size, recordedClaimRewardPayloads.size)
    }

    @Test
    fun flushGenericRewardTransient500And429And408RemainQueuedAndSucceedOnRetry() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 100)

        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "retry:500",
                userId = testUserId,
                delta = 10,
                balanceAfter = 110,
                reasonType = "quest",
                refID = "q_500",
                createdAtEpochMillis = 1_000L,
                remoteSynced = false
            )
        )
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "retry:429",
                userId = testUserId,
                delta = 15,
                balanceAfter = 125,
                reasonType = "adventure_reward",
                refID = "adv_429",
                createdAtEpochMillis = 2_000L,
                remoteSynced = false
            )
        )
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "retry:408",
                userId = testUserId,
                delta = 20,
                balanceAfter = 145,
                reasonType = "mood_jar",
                refID = "2026-12",
                createdAtEpochMillis = 3_000L,
                remoteSynced = false
            )
        )

        // First flush returns HTTP 500, HTTP 429, and HTTP 408
        claimRewardResponder.set { req ->
            val key = Json.parseToJsonElement(req.body).jsonObject["p_idempotency_key"]?.jsonPrimitive?.content.orEmpty()
            when (key) {
                "retry:500" -> 500 to """{"message":"Internal Server Error"}"""
                "retry:429" -> 429 to """{"message":"Too Many Requests"}"""
                else -> 408 to """{"message":"Request Timeout"}"""
            }
        }

        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        val flush1Keys = recordedClaimRewardPayloads.map { body ->
            Json.parseToJsonElement(body).jsonObject["p_idempotency_key"]?.jsonPrimitive?.content.orEmpty()
        }.toSet()
        assertEquals(setOf("retry:500", "retry:429", "retry:408"), flush1Keys)
        assertEquals(3, dao.getUnsyncedLedger().size)
        assertFalse(dao.getLedgerByKey("retry:500")?.remoteSynced ?: true)
        assertFalse(dao.getLedgerByKey("retry:429")?.remoteSynced ?: true)
        assertFalse(dao.getLedgerByKey("retry:408")?.remoteSynced ?: true)
        // Verify adventure_reward was mapped to adventure_return in RPC body
        assertTrue(recordedClaimRewardPayloads.any { it.contains(""""p_reason":"adventure_return"""") })

        // Second flush succeeds with HTTP 200 (sends each of the 3 queued rows once)
        val beforeFlush2Count = recordedClaimRewardPayloads.size
        claimRewardResponder.set { 200 to """{"status":"granted","delta":20,"fish_balance":145}""" }
        coordinator.flushPendingLedger { }

        assertEquals(3, recordedClaimRewardPayloads.size - beforeFlush2Count)
        assertTrue(dao.getUnsyncedLedger().isEmpty())
        assertTrue(dao.getLedgerByKey("retry:500")?.remoteSynced == true)
        assertTrue(dao.getLedgerByKey("retry:429")?.remoteSynced == true)
        assertTrue(dao.getLedgerByKey("retry:408")?.remoteSynced == true)
        assertEquals(145, dao.getProfile()?.fishBalance)
    }

    @Test
    fun http401WithSuccessfulGoTrueRefreshRetriesWithNewJwtAndSyncsRow() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 100)
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "quest:401:refresh_ok",
                userId = testUserId,
                delta = 15,
                balanceAfter = 115,
                reasonType = "quest",
                refID = "q_401_ok",
                createdAtEpochMillis = 1_000L,
                remoteSynced = false
            )
        )

        val storage = InMemorySupabaseTokenStorage().apply {
            save(SupabaseAuthSession(validJwt, "ref_tok", testUserId))
        }
        claimRewardResponder.set { req ->
            when (req.authorization) {
                "Bearer $validJwt" -> 401 to """{"message":"JWT expired"}"""
                "Bearer $refreshedJwt" -> 200 to """{"status":"granted","delta":15,"fish_balance":115}"""
                else -> 404 to """{"code":"PGRST202","message":"anon forbidden"}"""
            }
        }
        refreshResponder.set {
            200 to """{"access_token":"$refreshedJwt","refresh_token":"ref_tok_2","user":{"id":"$testUserId"}}"""
        }

        val coordinator = newCoordinator(dao, newClient(storage = storage))
        coordinator.flushPendingLedger { }

        val rpcCalls = recordedRequests.filter { it.path == "/rest/v1/rpc/claim_reward" }
        assertEquals(2, rpcCalls.size)
        assertEquals("Bearer $validJwt", rpcCalls[0].authorization)
        assertEquals("Bearer $refreshedJwt", rpcCalls[1].authorization)
        assertTrue(rpcCalls.none { it.authorization == "Bearer $testAnonKey" })
        assertTrue(dao.getLedgerByKey("quest:401:refresh_ok")?.remoteSynced == true)
        assertEquals(115, dao.getProfile()?.fishBalance)
    }

    @Test
    fun http401WithFailedGoTrueRefreshNeverFallsBackToAnonKeyAndKeepsRewardQueued() = runBlocking {
        // Case A: GoTrue refresh returns 503 outage
        run {
            recordedRequests.clear()
            val dao = FakeCommerceDao()
            seedProfile(dao, fishBalance = 100)
            dao.upsertLedger(
                FishLedgerEntity(
                    idempotencyKey = "quest:401:refresh_503",
                    userId = testUserId,
                    delta = 15,
                    balanceAfter = 115,
                    reasonType = "quest",
                    refID = "q_401_503",
                    createdAtEpochMillis = 1_000L,
                    remoteSynced = false
                )
            )
            val storage = InMemorySupabaseTokenStorage().apply {
                save(SupabaseAuthSession(validJwt, "ref_tok", testUserId))
            }
            claimRewardResponder.set { req ->
                if (req.authorization == "Bearer $testAnonKey") {
                    404 to """{"code":"PGRST202"}"""
                } else {
                    401 to """{"message":"JWT expired"}"""
                }
            }
            refreshResponder.set { 503 to """{"message":"Auth Unavailable"}""" }

            val coordinator = newCoordinator(dao, newClient(storage = storage, hasLinkedIdentity = false))
            coordinator.flushPendingLedger { }

            val rpcCalls = recordedRequests.filter { it.path == "/rest/v1/rpc/claim_reward" }
            assertEquals("Must not retry claim_reward with anonKey after 503 refresh failure", 1, rpcCalls.size)
            assertEquals("Bearer $validJwt", rpcCalls[0].authorization)
            assertEquals(1, dao.getUnsyncedLedger().size)
            assertFalse(dao.getLedgerByKey("quest:401:refresh_503")?.remoteSynced ?: true)
        }

        // Case B: GoTrue refresh returns 400 with hasLinkedIdentity = true
        run {
            recordedRequests.clear()
            val dao = FakeCommerceDao()
            seedProfile(dao, authSub = "google_sub_linked", fishBalance = 100)
            dao.upsertLedger(
                FishLedgerEntity(
                    idempotencyKey = "quest:401:linked_400",
                    userId = testUserId,
                    delta = 25,
                    balanceAfter = 125,
                    reasonType = "quest",
                    refID = "q_401_400",
                    createdAtEpochMillis = 2_000L,
                    remoteSynced = false
                )
            )
            val storage = InMemorySupabaseTokenStorage().apply {
                save(SupabaseAuthSession(validJwt, "revoked_ref", testUserId))
            }
            claimRewardResponder.set { req ->
                if (req.authorization == "Bearer $testAnonKey") {
                    404 to """{"code":"PGRST202"}"""
                } else {
                    401 to """{"message":"JWT expired"}"""
                }
            }
            refreshResponder.set { 400 to """{"error":"invalid_grant"}""" }

            val coordinator = newCoordinator(dao, newClient(storage = storage, hasLinkedIdentity = true))
            coordinator.flushPendingLedger { }

            val rpcCalls = recordedRequests.filter { it.path == "/rest/v1/rpc/claim_reward" }
            assertEquals("Must not retry claim_reward with anonKey after linked 400 refresh failure", 1, rpcCalls.size)
            assertTrue(rpcCalls.none { it.authorization == "Bearer $testAnonKey" })
            assertEquals(1, dao.getUnsyncedLedger().size)
            assertFalse(dao.getLedgerByKey("quest:401:linked_400")?.remoteSynced ?: true)
        }
    }

    @Test
    fun initialAuthOutageNeverCallsAuthenticatedRpcsWithAnonKeyAndPreservesQueuedRowsWhilePublicGetsStillWork() =
        runBlocking {
            val dao = FakeCommerceDao()
            seedProfile(dao, fishBalance = 100)
            dao.upsertLedger(
                FishLedgerEntity(
                    idempotencyKey = "quest:outage:1",
                    userId = testUserId,
                    delta = 15,
                    balanceAfter = 115,
                    reasonType = "quest",
                    refID = "q_outage",
                    createdAtEpochMillis = 1_000L,
                    remoteSynced = false
                )
            )
            dao.upsertLedger(
                FishLedgerEntity(
                    idempotencyKey = "journal:2026-12-12:entry_abc123",
                    userId = testUserId,
                    delta = 30,
                    balanceAfter = 145,
                    reasonType = RewardCalculator.JOURNAL_REASON,
                    refID = "day:2026-12-12",
                    createdAtEpochMillis = 2_000L,
                    remoteSynced = false
                )
            )

            signupResponder.set { 503 to """{"message":"GoTrue down"}""" }
            claimRewardResponder.set { 404 to """{"code":"PGRST202"}""" }
            claimJournalResponder.set { 404 to """{"code":"PGRST202"}""" }

            val client = newClient()
            val coordinator = newCoordinator(dao, client)
            coordinator.flushPendingLedger { }

            val rpcCalls = recordedRequests.filter { it.path.startsWith("/rest/v1/rpc/") }
            assertTrue("No authenticated RPC may be sent during auth outage, got: $rpcCalls", rpcCalls.isEmpty())
            assertEquals(2, dao.getUnsyncedLedger().size)
            assertFalse(dao.getLedgerByKey("quest:outage:1")?.remoteSynced ?: true)
            assertFalse(dao.getLedgerByKey("journal:2026-12-12:entry_abc123")?.remoteSynced ?: true)

            // Public anon-readable GET endpoint still works via anonKey fallback
            val announcements = client.fetchRemoteAnnouncements()
            assertEquals(emptyList<Any>(), announcements)
            val announcementCall = recordedRequests.firstOrNull { it.path.startsWith("/rest/v1/announcements") }
            assertEquals("Bearer $testAnonKey", announcementCall?.authorization)
        }

    @Test
    fun flushJournalRewardDropsAuthenticatedTerminal400ButPreservesRetryableFailures() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 100)
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "journal:2025-01-01:expired_entry",
                userId = testUserId,
                delta = 30,
                balanceAfter = 130,
                reasonType = RewardCalculator.JOURNAL_REASON,
                refID = "day:2025-01-01",
                createdAtEpochMillis = 1_000L,
                remoteSynced = false
            )
        )
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "streak7:2025-01-01:7",
                userId = testUserId,
                delta = 100,
                balanceAfter = 230,
                reasonType = RewardCalculator.STREAK_REASON,
                refID = "streak:7",
                createdAtEpochMillis = 1_500L,
                remoteSynced = false
            )
        )
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "journal:2026-12-12:retry_entry",
                userId = testUserId,
                delta = 30,
                balanceAfter = 260,
                reasonType = RewardCalculator.JOURNAL_REASON,
                refID = "day:2026-12-12",
                createdAtEpochMillis = 2_000L,
                remoteSynced = false
            )
        )

        claimJournalResponder.set { req ->
            if (req.body.contains("expired_entry")) {
                400 to """{"code":"P0001","message":"REWARD_EXPIRED"}"""
            } else {
                408 to """{"message":"Request Timeout"}"""
            }
        }

        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        assertNull(dao.getLedgerByKey("journal:2025-01-01:expired_entry"))
        assertNull(dao.getLedgerByKey("streak7:2025-01-01:7"))
        assertFalse(dao.getLedgerByKey("journal:2026-12-12:retry_entry")?.remoteSynced ?: true)
    }

    @Test
    fun applyRemoteProfileAndIsAuthenticLinkedSubRejectSyntheticCaseAndWhitespaceValues() = runBlocking {
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub(null))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub(""))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("   "))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("acct_pg-abc123"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("acct_local"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("ACCT_123"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub(" acct_123"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("\tAcCt_mixed "))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("\u200Bacct_123"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("\uFEFFacct_123"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("\u200B"))
        assertTrue(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("google-oauth2|10987654321"))
        assertTrue(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("001234.abcdef.5678"))
        assertTrue(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("  google_sub_123  "))

        val dao = FakeCommerceDao()
        val coordinator = newCoordinator(dao)

        // Case 1: Both local and remote contain uppercase/whitespace synthetic acct_ -> stripped to empty string
        seedProfile(dao, authSub = " ACCT_local_fake")
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-REAL01",
                fishBalance = 200,
                appleSub = " acct_remote_fake"
            ),
            hasLocalSubscriptionEntitlement = false,
            nowEpochMillis = 1_700_000_000_000L
        )
        assertEquals("", dao.getProfile()?.authSub)
        assertEquals("PG-REAL01", dao.getProfile()?.displayCode)

        // Case 2: Remote synthetic ACCT_ does not overwrite genuine local OIDC sub (which is trimmed)
        seedProfile(dao, authSub = "  google_sub_123  ")
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-REAL01",
                fishBalance = 200,
                appleSub = "ACCT_synthetic"
            ),
            hasLocalSubscriptionEntitlement = false,
            nowEpochMillis = 1_700_000_000_000L
        )
        assertEquals("google_sub_123", dao.getProfile()?.authSub)

        // Case 3: Genuine remote OIDC subject is accepted and trimmed
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-REAL01",
                fishBalance = 250,
                appleSub = "  google-oidc-verified-777  "
            ),
            hasLocalSubscriptionEntitlement = false,
            nowEpochMillis = 1_700_000_000_000L
        )
        assertEquals("google-oidc-verified-777", dao.getProfile()?.authSub)
        assertEquals(250, dao.getProfile()?.fishBalance)
    }

    @Test
    fun mergeProEntitlementProfileDowngradesRefundedLifetimeOnFullSyncAndPreservesPermanentAdminGrant() {
        val now = 1_700_000_000_000L
        val weekLater = now + 7L * 86_400_000L
        val lifetimeProfile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            displayCode = "PG-LIFE01",
            isProFlag = true,
            proSource = "lifetime",
            proExpiresAtEpochMillis = null
        )

        // Authoritative full Play restore (SUBS + INAPP both OK, lifetime refunded, weekly sub active)
        // must downgrade cleanly from stale lifetime to active subscription with real expiry.
        val downgraded = PeelAppStore.mergeProEntitlementProfile(
            profile = lifetimeProfile,
            proSource = "subscription",
            expiresAtMillis = weekLater,
            isAuthoritativeFullSync = true,
            nowEpochMillis = now
        )
        assertTrue(downgraded.isProFlag)
        assertEquals("subscription", downgraded.proSource)
        assertEquals(weekLater, downgraded.proExpiresAtEpochMillis)

        // Non-authoritative partial update preserves existing lifetime stickiness
        val sticky = PeelAppStore.mergeProEntitlementProfile(
            profile = lifetimeProfile,
            proSource = "subscription",
            expiresAtMillis = weekLater,
            isAuthoritativeFullSync = false,
            nowEpochMillis = now
        )
        assertEquals("lifetime", sticky.proSource)
        assertNull(sticky.proExpiresAtEpochMillis)

        // Permanent admin_grant (expiresAt = null) must not be overwritten by a store subscription
        val permanentAdmin = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            displayCode = "PG-ADM02",
            isProFlag = true,
            proSource = "admin_grant",
            proExpiresAtEpochMillis = null
        )
        val preservedAdmin = PeelAppStore.mergeProEntitlementProfile(
            profile = permanentAdmin,
            proSource = "subscription",
            expiresAtMillis = weekLater,
            isAuthoritativeFullSync = true,
            nowEpochMillis = now
        )
        assertTrue(preservedAdmin.isProFlag)
        assertEquals("admin_grant", preservedAdmin.proSource)
        assertNull(preservedAdmin.proExpiresAtEpochMillis)
    }

    @Test
    fun storeProRevocationHelperRevokesSubscriptionAndLifetimeWhilePreservingAdminGrant() {
        assertTrue(PeelAppStore.shouldRevokeLocalStorePro("subscription"))
        assertTrue(PeelAppStore.shouldRevokeLocalStorePro("SUBSCRIPTION"))
        assertTrue(PeelAppStore.shouldRevokeLocalStorePro("lifetime"))
        assertTrue(PeelAppStore.shouldRevokeLocalStorePro("  lifetime "))
        assertFalse(PeelAppStore.shouldRevokeLocalStorePro("admin_grant"))
        assertFalse(PeelAppStore.shouldRevokeLocalStorePro("ADMIN_GRANT"))
        assertFalse(PeelAppStore.shouldRevokeLocalStorePro("none"))
        assertFalse(PeelAppStore.shouldRevokeLocalStorePro(""))

        val subProfile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            displayCode = "PG-SUB01",
            isProFlag = true,
            proSource = "subscription",
            proExpiresAtEpochMillis = 1_800_000_000_000L
        )
        val revokedSub = PeelAppStore.revokeStoreProProfileIfApplicable(subProfile)
        assertFalse(revokedSub.isProFlag)
        assertEquals("none", revokedSub.proSource)
        assertNull(revokedSub.proExpiresAtEpochMillis)

        val lifetimeProfile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            displayCode = "PG-LIFE01",
            isProFlag = true,
            proSource = "lifetime",
            proExpiresAtEpochMillis = null
        )
        val revokedLifetime = PeelAppStore.revokeStoreProProfileIfApplicable(lifetimeProfile)
        assertFalse(revokedLifetime.isProFlag)
        assertEquals("none", revokedLifetime.proSource)
        assertNull(revokedLifetime.proExpiresAtEpochMillis)

        val adminProfile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            displayCode = "PG-ADM01",
            isProFlag = true,
            proSource = "admin_grant",
            proExpiresAtEpochMillis = 1_900_000_000_000L
        )
        val preservedAdmin = PeelAppStore.revokeStoreProProfileIfApplicable(adminProfile)
        assertEquals(adminProfile, preservedAdmin)
        assertTrue(preservedAdmin.isProFlag)
        assertEquals("admin_grant", preservedAdmin.proSource)
        assertEquals(1_900_000_000_000L, preservedAdmin.proExpiresAtEpochMillis)
    }

    @Test
    fun applyRemoteProfilePrefersAuthoritativeServerSubscriptionExpiryOverLocalEstimate() = runBlocking {
        val now = 1_700_000_000_000L
        val localAnnualEstimate = now + 365L * 86_400_000L
        val serverTrialEnd = now + 7L * 86_400_000L
        val dao = FakeCommerceDao()
        dao.profile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            displayCode = "PG-TRIAL1",
            isProFlag = true,
            proSource = "subscription",
            proExpiresAtEpochMillis = localAnnualEstimate
        )
        val coordinator = newCoordinator(dao)
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-TRIAL1",
                fishBalance = 100,
                isPro = true,
                proSource = "subscription",
                proExpiresAtIso = java.time.Instant.ofEpochMilli(serverTrialEnd).toString()
            ),
            hasLocalSubscriptionEntitlement = true,
            nowEpochMillis = now
        )
        assertTrue(dao.getProfile()?.isProFlag == true)
        assertEquals(serverTrialEnd, dao.getProfile()?.proExpiresAtEpochMillis)
    }

    @Test
    fun flushWelcomeRowsNeverReplaysClaimReward() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 50)
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "welcome:provisional_old",
                userId = testUserId,
                delta = 50,
                balanceAfter = 50,
                reasonType = RewardCalculator.WELCOME_REASON,
                refID = "welcome",
                createdAtEpochMillis = 1_000L,
                remoteSynced = false
            )
        )
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "welcome:$testUserId",
                userId = testUserId,
                delta = 50,
                balanceAfter = 50,
                reasonType = RewardCalculator.WELCOME_REASON,
                refID = "welcome",
                createdAtEpochMillis = 2_000L,
                remoteSynced = false
            )
        )

        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        assertTrue(recordedClaimRewardPayloads.isEmpty())
        assertNull(dao.getLedgerByKey("welcome:provisional_old"))
        assertTrue(dao.getLedgerByKey("welcome:$testUserId")?.remoteSynced == true)
    }

    private fun handleClientSocket(socket: Socket) {
        socket.use { sock ->
            sock.soTimeout = 5000
            val input = BufferedInputStream(sock.getInputStream())
            val req = readHttpRequest(input) ?: return
            recordedRequests += req
            val (status, jsonBody) = routeRequest(req)
            val bodyBytes = jsonBody.toByteArray(Charsets.UTF_8)
            val response = buildString {
                append("HTTP/1.1 $status OK\r\n")
                append("Content-Type: application/json\r\n")
                append("Content-Length: ${bodyBytes.size}\r\n")
                append("Connection: close\r\n\r\n")
            }
            val out = sock.getOutputStream()
            out.write(response.toByteArray(Charsets.UTF_8))
            out.write(bodyBytes)
            out.flush()
        }
    }

    @Test
    fun flushPenguinLevelGiftFlushesPenguinStateAndCallsLevelGiftRpc() = runBlocking {
        val dao = FakeCommerceDao()
        seedProfile(dao, fishBalance = 100)
        dao.upsertLedger(
            FishLedgerEntity(
                idempotencyKey = "level_gift:$testUserId:2",
                userId = testUserId,
                delta = 30,
                balanceAfter = 130,
                reasonType = RewardCalculator.PENGUIN_LEVEL_GIFT_DOUBLE_REASON,
                refID = "lv_2",
                createdAtEpochMillis = 1_000L,
                remoteSynced = false
            )
        )
        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        val paths = recordedRequests.map { it.path }
        val saveIdx = paths.indexOf("/rest/v1/rpc/save_penguin_state")
        val claimIdx = paths.indexOf("/rest/v1/rpc/claim_penguin_level_gift")
        assertTrue("save_penguin_state must be called before claim_penguin_level_gift", saveIdx >= 0 && claimIdx > saveIdx)
        val claimReq = recordedRequests[claimIdx]
        assertTrue(claimReq.body.contains("\"p_level\":2"))
        assertTrue(claimReq.body.contains("\"p_doubled\":true"))
        assertTrue(dao.getUnsyncedLedger().isEmpty())
        assertEquals(130, dao.getProfile()?.fishBalance)
    }

    private fun routeRequest(req: RecordedHttpRequest): Pair<Int, String> = when {
        req.path == "/auth/v1/signup" -> signupResponder.get().invoke()
        req.path == "/auth/v1/token?grant_type=refresh_token" -> refreshResponder.get().invoke(req.body)
        req.path == "/rest/v1/rpc/claim_reward" -> {
            recordedClaimRewardPayloads += req.body
            claimRewardResponder.get().invoke(req)
        }
        req.path == "/rest/v1/rpc/save_penguin_state" ->
            200 to """{"status":"saved"}"""
        req.path == "/rest/v1/rpc/claim_penguin_level_gift" ->
            200 to """{"status":"claimed","level":2,"doubled":true,"delta":30,"fish_balance":130}"""
        req.path == "/rest/v1/rpc/pull_gacha" ->
            200 to """{"status":"pulled","item_id":"gacha_ice_tea","fish_balance":150,"used_voucher":true}"""
        req.path == "/rest/v1/rpc/claim_journal_reward" -> claimJournalResponder.get().invoke(req)
        req.path.startsWith("/rest/v1/announcements") -> announcementsResponder.get().invoke(req)
        else -> 404 to """{"error":"unhandled:${req.path}"}"""
    }

    private fun readHttpRequest(input: BufferedInputStream): RecordedHttpRequest? {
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
        val lines = headerBuf.toString("UTF-8").split("\r\n").filter { it.isNotEmpty() }
        if (lines.isEmpty()) return null
        val path = lines.first().split(' ').getOrNull(1) ?: return null
        val headers = lines.drop(1)
        val authorization = headers
            .firstOrNull { it.lowercase().startsWith("authorization:") }
            ?.substringAfter(":")
            ?.trim()
            .orEmpty()
        val contentLength = headers
            .firstOrNull { it.lowercase().startsWith("content-length:") }
            ?.substringAfter(":")
            ?.trim()
            ?.toIntOrNull()
            ?: 0
        val bodyBytes = ByteArray(contentLength)
        var read = 0
        while (read < contentLength) {
            val n = input.read(bodyBytes, read, contentLength - read)
            if (n <= 0) break
            read += n
        }
        return RecordedHttpRequest(
            path = path,
            authorization = authorization,
            body = String(bodyBytes, 0, read, Charsets.UTF_8)
        )
    }

    private fun buildJwt(
        expEpochSeconds: Long,
        subject: String = testUserId,
        tag: String = "initial"
    ): String {
        val encoder = Base64.getUrlEncoder().withoutPadding()
        val header = encoder.encodeToString("""{"alg":"HS256","typ":"JWT"}""".toByteArray(Charsets.UTF_8))
        val payload = encoder.encodeToString(
            """{"sub":"$subject","exp":$expEpochSeconds,"tag":"$tag"}""".toByteArray(Charsets.UTF_8)
        )
        return "$header.$payload.sig"
    }
}
