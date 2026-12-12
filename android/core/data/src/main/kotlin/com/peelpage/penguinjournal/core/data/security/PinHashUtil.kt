package com.peelpage.penguinjournal.core.data.security

import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import java.util.Locale
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

data class PinVerificationResult(
    val matched: Boolean,
    val needsUpgrade: Boolean
)

object PinHashUtil {
    private const val PREFIX = "pbkdf2v1"
    private const val ALGORITHM = "PBKDF2WithHmacSHA256"
    const val DEFAULT_ITERATIONS = 120_000
    const val MIN_VERIFY_ITERATIONS = 1
    const val MAX_VERIFY_ITERATIONS = 1_000_000
    private const val SALT_LENGTH_BYTES = 16
    private const val MIN_SALT_LENGTH_BYTES = 8
    private const val MAX_SALT_LENGTH_BYTES = 64
    private const val MIN_KEY_LENGTH_BYTES = 16
    private const val MAX_KEY_LENGTH_BYTES = 64
    private const val KEY_LENGTH_BITS = 256

    private val secureRandom = SecureRandom()

    fun generateSalt(): ByteArray = ByteArray(SALT_LENGTH_BYTES).also { secureRandom.nextBytes(it) }

    fun hashPin(
        rawPin: String,
        iterations: Int = DEFAULT_ITERATIONS,
        saltBytes: ByteArray = generateSalt()
    ): String {
        require(rawPin.isNotBlank()) { "rawPin must not be blank" }
        require(iterations in MIN_VERIFY_ITERATIONS..MAX_VERIFY_ITERATIONS) {
            "iterations must be within $MIN_VERIFY_ITERATIONS..$MAX_VERIFY_ITERATIONS"
        }
        require(saltBytes.size in MIN_SALT_LENGTH_BYTES..MAX_SALT_LENGTH_BYTES) {
            "saltBytes length must be within $MIN_SALT_LENGTH_BYTES..$MAX_SALT_LENGTH_BYTES"
        }
        val derived = derivePbkdf2(rawPin, saltBytes, iterations, KEY_LENGTH_BITS)
        val encoder = Base64.getEncoder()
        return "$PREFIX:$iterations:${encoder.encodeToString(saltBytes)}:${encoder.encodeToString(derived)}"
    }

    fun isPbkdf2Hash(storedHash: String?): Boolean =
        storedHash != null && storedHash.startsWith("$PREFIX:")

    fun verifyPin(
        rawInput: String,
        storedHash: String,
        legacySalt: String? = null
    ): PinVerificationResult {
        if (rawInput.isBlank() || storedHash.isBlank()) {
            return PinVerificationResult(matched = false, needsUpgrade = false)
        }
        if (isPbkdf2Hash(storedHash)) {
            val parts = storedHash.split(':')
            if (parts.size != 4) return PinVerificationResult(matched = false, needsUpgrade = false)
            val iterations = parts[1].toIntOrNull()?.takeIf { it in MIN_VERIFY_ITERATIONS..MAX_VERIFY_ITERATIONS }
                ?: return PinVerificationResult(matched = false, needsUpgrade = false)
            val decoder = Base64.getDecoder()
            val salt = runCatching { decoder.decode(parts[2]) }.getOrNull()
                ?.takeIf { it.size in MIN_SALT_LENGTH_BYTES..MAX_SALT_LENGTH_BYTES }
                ?: return PinVerificationResult(matched = false, needsUpgrade = false)
            val expected = runCatching { decoder.decode(parts[3]) }.getOrNull()
                ?.takeIf { it.size in MIN_KEY_LENGTH_BYTES..MAX_KEY_LENGTH_BYTES }
                ?: return PinVerificationResult(matched = false, needsUpgrade = false)
            val derived = derivePbkdf2(rawInput, salt, iterations, expected.size * 8)
            val matched = MessageDigest.isEqual(derived, expected)
            return PinVerificationResult(
                matched = matched,
                needsUpgrade = matched && iterations < DEFAULT_ITERATIONS
            )
        }

        if (legacySalt.isNullOrBlank()) {
            return PinVerificationResult(matched = false, needsUpgrade = false)
        }
        val computedHex = legacySha256(legacySalt, rawInput)
        val matched = MessageDigest.isEqual(
            computedHex.toByteArray(Charsets.UTF_8),
            storedHash.trim().lowercase(Locale.US).toByteArray(Charsets.UTF_8)
        )
        return PinVerificationResult(matched = matched, needsUpgrade = matched)
    }

    fun legacySha256(salt: String, rawPin: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$salt:$rawPin".toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    private fun derivePbkdf2(
        rawPin: String,
        salt: ByteArray,
        iterations: Int,
        keyLengthBits: Int
    ): ByteArray {
        val spec = PBEKeySpec(rawPin.toCharArray(), salt, iterations, keyLengthBits)
        return try {
            SecretKeyFactory.getInstance(ALGORITHM).generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }
}
