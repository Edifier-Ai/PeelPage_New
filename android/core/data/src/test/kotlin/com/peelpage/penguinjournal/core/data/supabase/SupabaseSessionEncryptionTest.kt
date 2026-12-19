package com.peelpage.penguinjournal.core.data.supabase

import io.ktor.client.HttpClient
import io.ktor.client.engine.okhttp.OkHttp
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.Base64
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class SupabaseSessionEncryptionTest {
    private var serverSocket: ServerSocket? = null
    private val running = AtomicBoolean(false)
    private val executor = Executors.newCachedThreadPool()

    @After
    fun tearDown() {
        running.set(false)
        runCatching { serverSocket?.close() }
        executor.shutdownNow()
    }

    @Test
    fun saveEncryptsTokensWithV1PrefixAndRoundTripsCleanly() {
        val kv = InMemoryTokenKeyValueStore()
        val cipher = TinkAeadTokenCipher.forJvmTesting()
        val storage = EncryptedSupabaseTokenStorage(kv, cipher)

        val session = SupabaseAuthSession(
            accessToken = "eyJhbGciOiJIUzI1NiJ9.payload-secret.sig",
            refreshToken = "refresh-token-super-secret",
            userId = "a1b2c3d4-0000-4000-8000-000000000001"
        )
        storage.save(session)

        val raw1 = kv.rawSnapshot()
        for (key in listOf(
            EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN,
            EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN,
            EncryptedSupabaseTokenStorage.KEY_USER_ID
        )) {
            val value = raw1[key]
            assertNotNull("Expected encrypted value for $key", value)
            assertTrue("$key must have enc:v1: prefix", value!!.startsWith(TinkAeadTokenCipher.ENC_V1_PREFIX))
            assertFalse("$key must not contain plaintext accessToken", value.contains(session.accessToken))
            assertFalse("$key must not contain plaintext refreshToken", value.contains(session.refreshToken))
            assertFalse("$key must not contain plaintext userId", value.contains(session.userId))
        }

        assertEquals(session, storage.load())

        // Saving again uses fresh AEAD nonces so ciphertext differs
        storage.save(session)
        val raw2 = kv.rawSnapshot()
        assertNotEquals(
            raw1[EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN],
            raw2[EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN]
        )
        assertEquals(session, storage.load())
    }

    @Test
    fun legacyPlaintextTokensAreReadableAndMigratedInPlaceToCiphertext() {
        val kv = InMemoryTokenKeyValueStore()
        val cipher = TinkAeadTokenCipher.forJvmTesting()
        val storage = EncryptedSupabaseTokenStorage(kv, cipher)

        val expected = SupabaseAuthSession(
            accessToken = "legacy-plain-access-jwt",
            refreshToken = "legacy-plain-refresh-tok",
            userId = "legacy-user-uuid-1234"
        )
        kv.putStrings(
            mapOf(
                EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN to expected.accessToken,
                EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN to expected.refreshToken,
                EncryptedSupabaseTokenStorage.KEY_USER_ID to expected.userId
            )
        )

        val loaded = storage.load()
        assertEquals(expected, loaded)

        val migrated = kv.rawSnapshot()
        for (key in listOf(
            EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN,
            EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN,
            EncryptedSupabaseTokenStorage.KEY_USER_ID
        )) {
            val stored = migrated[key]
            assertNotNull(stored)
            assertTrue("$key should be migrated to enc:v1:", stored!!.startsWith(TinkAeadTokenCipher.ENC_V1_PREFIX))
            assertFalse(stored.contains("legacy-"))
        }

        // Subsequent load decrypts the migrated ciphertext cleanly
        assertEquals(expected, storage.load())
    }

    @Test
    fun tamperedCiphertextAndSwappedKeyAadFailClosedAndClearTokens() {
        val kv = InMemoryTokenKeyValueStore()
        val cipher = TinkAeadTokenCipher.forJvmTesting()
        val storage = EncryptedSupabaseTokenStorage(kv, cipher)

        val session = SupabaseAuthSession("jwt-access-1", "jwt-refresh-1", "uid-1")
        storage.save(session)
        storage.saveLastRemoteUserId("uid-1")

        // Case 1: Bit-flip encrypted access token bytes
        val origEnc = kv.getString(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN)!!
        val rawBytes = Base64.getDecoder().decode(origEnc.removePrefix(TinkAeadTokenCipher.ENC_V1_PREFIX))
        rawBytes[rawBytes.lastIndex] = (rawBytes[rawBytes.lastIndex].toInt() xor 0xFF).toByte()
        val tampered = TinkAeadTokenCipher.ENC_V1_PREFIX + Base64.getEncoder().encodeToString(rawBytes)
        kv.putStrings(mapOf(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN to tampered))

        assertNull(storage.load())
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN))
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN))
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_USER_ID))
        assertEquals("uid-1", storage.lastRemoteUserId())

        // Case 2: Swap ciphertext between access_token and refresh_token (AAD mismatch)
        storage.save(session)
        val encAccess = kv.getString(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN)!!
        val encRefresh = kv.getString(EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN)!!
        kv.putStrings(
            mapOf(
                EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN to encRefresh,
                EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN to encAccess
            )
        )

        assertNull(storage.load())
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN))
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_REFRESH_TOKEN))
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_USER_ID))

        // Case 3: Corrupt base64 with enc:v1: prefix fails closed cleanly
        storage.save(session)
        kv.putStrings(mapOf(EncryptedSupabaseTokenStorage.KEY_USER_ID to "enc:v1:!!!not-base64!!!"))
        assertNull(storage.load())
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_USER_ID))

        // Case 4: Different Tink keyset fails closed and clears tokens
        storage.save(session)
        val wrongKeyStorage = EncryptedSupabaseTokenStorage(kv, TinkAeadTokenCipher.forJvmTesting())
        assertNull(wrongKeyStorage.load())
        assertNull(kv.getString(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN))
    }

    @Test
    fun sessionStoreBlocksRecoveryWhenLinkedIdentityFlagSetButRecoversAnonymousWhenUnlinked() = runBlocking {
        val refreshCount = AtomicInteger(0)
        val signupCount = AtomicInteger(0)
        val freshJwt = buildJwt(System.currentTimeMillis() / 1000L + 3600L)
        val expiredJwt = buildJwt(1_000_000L)

        val port = startAuthMockServer { path ->
            when {
                path.startsWith("/auth/v1/token?grant_type=refresh_token") -> {
                    refreshCount.incrementAndGet()
                    400 to """{"error":"invalid_grant","error_description":"Invalid Refresh Token"}"""
                }
                path == "/auth/v1/signup" -> {
                    signupCount.incrementAndGet()
                    200 to """{"access_token":"$freshJwt","refresh_token":"fresh-ref","user":{"id":"c0000000-0000-4000-8000-000000000042"}}"""
                }
                else -> 404 to """{"error":"not_found"}"""
            }
        }

        val kv = InMemoryTokenKeyValueStore()
        val encryptedStorage = EncryptedSupabaseTokenStorage(kv, TinkAeadTokenCipher.forJvmTesting())
        val http = HttpClient(OkHttp)
        try {
            val sessionStore = SupabaseSessionStore(
                config = SupabaseEndpointConfig("http://127.0.0.1:$port", "test-anon-key"),
                http = http,
                storage = encryptedStorage,
                json = Json { ignoreUnknownKeys = true }
            )

            // Seed expired session; when hasLinkedIdentity = true (what fake "acct_..." caused),
            // refresh rejection returns null and refuses anonymous recovery.
            encryptedStorage.save(SupabaseAuthSession(expiredJwt, "dead-refresh", "old-user-id"))
            val lockedOut = sessionStore.ensureSession(forceRefresh = false, hasLinkedIdentity = true)
            assertNull(lockedOut)
            assertEquals(1, refreshCount.get())
            assertEquals(0, signupCount.get())
            assertNull(encryptedStorage.load())

            // When hasLinkedIdentity = false, refresh rejection clears dead tokens and recovers cleanly via anonymous signup.
            encryptedStorage.save(SupabaseAuthSession(expiredJwt, "dead-refresh", "old-user-id"))
            val recovered = sessionStore.ensureSession(forceRefresh = false, hasLinkedIdentity = false)
            assertNotNull(recovered)
            assertEquals(freshJwt, recovered?.accessToken)
            assertEquals("fresh-ref", recovered?.refreshToken)
            assertEquals("c0000000-0000-4000-8000-000000000042", recovered?.userId)
            assertEquals(2, refreshCount.get())
            assertEquals(1, signupCount.get())
            assertTrue(
                kv.getString(EncryptedSupabaseTokenStorage.KEY_ACCESS_TOKEN)
                    .orEmpty()
                    .startsWith(TinkAeadTokenCipher.ENC_V1_PREFIX)
            )
        } finally {
            http.close()
        }

        assertTrue(SupabaseSessionStore.isTokenExpiringSoon(expiredJwt, System.currentTimeMillis()))
        assertFalse(SupabaseSessionStore.isTokenExpiringSoon(freshJwt, System.currentTimeMillis()))
        assertNull(SupabaseSessionStore.extractExpirationEpochSeconds("not-a-jwt"))
    }

    private fun startAuthMockServer(handler: (String) -> Pair<Int, String>): Int {
        val sock = ServerSocket(0, 20, InetAddress.getByName("127.0.0.1"))
        serverSocket = sock
        running.set(true)
        executor.submit {
            while (running.get() && !sock.isClosed) {
                val client = runCatching { sock.accept() }.getOrNull() ?: break
                executor.submit { handleSocket(client, handler) }
            }
        }
        return sock.localPort
    }

    private fun handleSocket(socket: Socket, handler: (String) -> Pair<Int, String>) {
        socket.use { sock ->
            sock.soTimeout = 5000
            val input = BufferedInputStream(sock.getInputStream())
            val path = readRequestPath(input) ?: return
            val (status, body) = handler(path)
            val bodyBytes = body.toByteArray(Charsets.UTF_8)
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

    private fun readRequestPath(input: BufferedInputStream): String? {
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
        val contentLength = lines.drop(1)
            .firstOrNull { it.lowercase().startsWith("content-length:") }
            ?.substringAfter(":")
            ?.trim()
            ?.toIntOrNull()
            ?: 0
        if (contentLength > 0) {
            val discard = ByteArray(contentLength)
            var read = 0
            while (read < contentLength) {
                val n = input.read(discard, read, contentLength - read)
                if (n <= 0) break
                read += n
            }
        }
        val parts = lines.first().split(' ')
        return parts.getOrNull(1)
    }

    private fun buildJwt(expEpochSeconds: Long): String {
        val encoder = Base64.getUrlEncoder().withoutPadding()
        val header = encoder.encodeToString("""{"alg":"HS256","typ":"JWT"}""".toByteArray(Charsets.UTF_8))
        val payload = encoder.encodeToString("""{"sub":"user","exp":$expEpochSeconds}""".toByteArray(Charsets.UTF_8))
        return "$header.$payload.signature"
    }
}
