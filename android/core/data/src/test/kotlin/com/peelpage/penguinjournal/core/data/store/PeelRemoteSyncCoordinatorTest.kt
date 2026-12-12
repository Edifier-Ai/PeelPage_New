package com.peelpage.penguinjournal.core.data.store

import com.peelpage.penguinjournal.core.data.db.CommerceDao
import com.peelpage.penguinjournal.core.data.db.CommerceProfileEntity
import com.peelpage.penguinjournal.core.data.db.FishLedgerEntity
import com.peelpage.penguinjournal.core.data.db.OwnedItemEntity
import com.peelpage.penguinjournal.core.data.db.OwnedPackEntity
import com.peelpage.penguinjournal.core.data.supabase.InMemorySupabaseTokenStorage
import com.peelpage.penguinjournal.core.data.supabase.RemoteUserProfileDto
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

    private val testUserId = "d1000000-0000-4000-8000-000000000077"
    private val validJwt = buildJwt(System.currentTimeMillis() / 1000L + 3600L)
    private val recordedClaimRewardPayloads = CopyOnWriteArrayList<String>()
    private val claimRewardResponder = AtomicReference<(String) -> Pair<Int, String>> {
        200 to """{"status":"granted","delta":15,"fish_balance":165}"""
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

    private fun newCoordinator(dao: FakeCommerceDao): PeelRemoteSyncCoordinator {
        val client = SupabaseRemoteClient(
            config = SupabaseEndpointConfig("http://127.0.0.1:$port", "test-anon-key"),
            tokenStorage = InMemorySupabaseTokenStorage()
        )
        return PeelRemoteSyncCoordinator(dao, client)
    }

    private fun seedProfile(dao: FakeCommerceDao, authSub: String = "", fishBalance: Int = 100) {
        dao.profile = CommerceProfileEntity(
            revenuecatAppUserId = testUserId,
            authSub = authSub,
            displayCode = "PG-SYNC01",
            fishBalance = fishBalance
        )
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

        claimRewardResponder.set { body ->
            val key = Json.parseToJsonElement(body).jsonObject["p_idempotency_key"]?.jsonPrimitive?.content.orEmpty()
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
    fun flushGenericRewardTransient500And429RemainQueuedAndSucceedOnRetry() = runBlocking {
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

        // First flush returns HTTP 500 and HTTP 429
        claimRewardResponder.set { body ->
            val key = Json.parseToJsonElement(body).jsonObject["p_idempotency_key"]?.jsonPrimitive?.content.orEmpty()
            if (key == "retry:500") {
                500 to """{"message":"Internal Server Error"}"""
            } else {
                429 to """{"message":"Too Many Requests"}"""
            }
        }

        val coordinator = newCoordinator(dao)
        coordinator.flushPendingLedger { }

        assertEquals(2, recordedClaimRewardPayloads.size)
        assertEquals(2, dao.getUnsyncedLedger().size)
        // Verify adventure_reward was mapped to adventure_return in RPC body
        assertTrue(recordedClaimRewardPayloads.any { it.contains(""""p_reason":"adventure_return"""") })

        // Second flush succeeds with HTTP 200
        claimRewardResponder.set { 200 to """{"status":"granted","delta":15,"fish_balance":125}""" }
        coordinator.flushPendingLedger { }

        assertEquals(4, recordedClaimRewardPayloads.size)
        assertTrue(dao.getUnsyncedLedger().isEmpty())
        assertTrue(dao.getLedgerByKey("retry:500")?.remoteSynced == true)
        assertTrue(dao.getLedgerByKey("retry:429")?.remoteSynced == true)
        assertEquals(125, dao.getProfile()?.fishBalance)
    }

    @Test
    fun applyRemoteProfileAndIsAuthenticLinkedSubRejectSyntheticAcctValues() = runBlocking {
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub(null))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub(""))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("   "))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("acct_pg-abc123"))
        assertFalse(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("acct_local"))
        assertTrue(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("google-oauth2|10987654321"))
        assertTrue(PeelRemoteSyncCoordinator.isAuthenticLinkedSub("001234.abcdef.5678"))

        val dao = FakeCommerceDao()
        val coordinator = newCoordinator(dao)

        // Case 1: Both local and remote contain synthetic acct_ -> stripped to empty string
        seedProfile(dao, authSub = "acct_local_fake")
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-REAL01",
                fishBalance = 200,
                appleSub = "acct_remote_fake"
            ),
            hasLocalSubscriptionEntitlement = false,
            nowEpochMillis = 1_700_000_000_000L
        )
        assertEquals("", dao.getProfile()?.authSub)
        assertEquals("PG-REAL01", dao.getProfile()?.displayCode)

        // Case 2: Remote synthetic acct_ does not overwrite genuine local OIDC sub
        seedProfile(dao, authSub = "google-oidc-subject-999")
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-REAL01",
                fishBalance = 200,
                appleSub = "acct_synthetic"
            ),
            hasLocalSubscriptionEntitlement = false,
            nowEpochMillis = 1_700_000_000_000L
        )
        assertEquals("google-oidc-subject-999", dao.getProfile()?.authSub)

        // Case 3: Genuine remote OIDC subject is accepted
        coordinator.applyRemoteProfile(
            remote = RemoteUserProfileDto(
                id = testUserId,
                displayCode = "PG-REAL01",
                fishBalance = 250,
                appleSub = "google-oidc-verified-777"
            ),
            hasLocalSubscriptionEntitlement = false,
            nowEpochMillis = 1_700_000_000_000L
        )
        assertEquals("google-oidc-verified-777", dao.getProfile()?.authSub)
        assertEquals(250, dao.getProfile()?.fishBalance)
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
            val (status, jsonBody) = routeRequest(req.first, req.second)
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

    private fun routeRequest(path: String, body: String): Pair<Int, String> = when {
        path == "/auth/v1/signup" -> 200 to
            """{"access_token":"$validJwt","refresh_token":"ref_tok","user":{"id":"$testUserId"}}"""
        path == "/rest/v1/rpc/claim_reward" -> {
            recordedClaimRewardPayloads += body
            claimRewardResponder.get().invoke(body)
        }
        else -> 404 to """{"error":"unhandled:$path"}"""
    }

    private fun readHttpRequest(input: BufferedInputStream): Pair<String, String>? {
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
        val contentLength = lines.drop(1)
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
        return path to String(bodyBytes, 0, read, Charsets.UTF_8)
    }

    private fun buildJwt(expEpochSeconds: Long): String {
        val encoder = Base64.getUrlEncoder().withoutPadding()
        val header = encoder.encodeToString("""{"alg":"HS256","typ":"JWT"}""".toByteArray(Charsets.UTF_8))
        val payload = encoder.encodeToString("""{"sub":"$testUserId","exp":$expEpochSeconds}""".toByteArray(Charsets.UTF_8))
        return "$header.$payload.sig"
    }
}
