package com.peelpage.penguinjournal.core.data.security

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Base64

class PinHashUtilTest {
    @Test
    fun hashPinOutputsVersionedPbkdf2FormatWithUniqueRandomSalts() {
        val hash1 = PinHashUtil.hashPin("1234")
        val hash2 = PinHashUtil.hashPin("1234")

        assertTrue(PinHashUtil.isPbkdf2Hash(hash1))
        assertTrue(PinHashUtil.isPbkdf2Hash(hash2))
        assertNotEquals("Identical PINs must produce different hashes", hash1, hash2)

        val parts1 = hash1.split(':')
        val parts2 = hash2.split(':')
        assertEquals(4, parts1.size)
        assertEquals("pbkdf2v1", parts1[0])
        assertEquals(PinHashUtil.DEFAULT_ITERATIONS.toString(), parts1[1])
        assertNotEquals("Identical PINs must produce different salts", parts1[2], parts2[2])
        assertEquals(16, Base64.getDecoder().decode(parts1[2]).size)
        assertEquals(32, Base64.getDecoder().decode(parts1[3]).size)
    }

    @Test
    fun verifyPinAcceptsValidPinAndRejectsWrongEmptyOrMalformedHashes() {
        val stored = PinHashUtil.hashPin("4829")

        assertEquals(
            PinVerificationResult(matched = true, needsUpgrade = false),
            PinHashUtil.verifyPin("4829", stored)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin("4828", stored)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin("", stored)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin(" 4829 ", stored)
        )

        val malformedHashes = listOf(
            "",
            "   ",
            "pbkdf2v1:onlytwo",
            "pbkdf2v1:notanint:AAAA:BBBB",
            "pbkdf2v1:0:AAAA:BBBB",
            "pbkdf2v1:-10:AAAA:BBBB",
            "pbkdf2v1:120000:!!!invalid-b64!!!:AAAA",
            "pbkdf2v1:120000:AAAA:!!!invalid-b64!!!"
        )
        for (bad in malformedHashes) {
            assertEquals(
                "Malformed hash '$bad' must fail closed",
                PinVerificationResult(matched = false, needsUpgrade = false),
                PinHashUtil.verifyPin("4829", bad)
            )
        }

        // Lower-iteration PBKDF2 hash validates and flags upgrade
        val lowIterHash = PinHashUtil.hashPin("4829", iterations = 1_000)
        assertEquals(
            PinVerificationResult(matched = true, needsUpgrade = true),
            PinHashUtil.verifyPin("4829", lowIterHash)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin("0000", lowIterHash)
        )
    }

    @Test
    fun verifyPinSupportsLegacySha256AndFlagsUpgrade() {
        val salt = "legacy-salt-abc123"
        val legacyHash = PinHashUtil.legacySha256(salt, "7391")

        assertFalse(PinHashUtil.isPbkdf2Hash(legacyHash))
        assertEquals(64, legacyHash.length)

        assertEquals(
            PinVerificationResult(matched = true, needsUpgrade = true),
            PinHashUtil.verifyPin("7391", legacyHash, legacySalt = salt)
        )
        assertEquals(
            PinVerificationResult(matched = true, needsUpgrade = true),
            PinHashUtil.verifyPin("7391", legacyHash.uppercase(), legacySalt = salt)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin("7390", legacyHash, legacySalt = salt)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin("7391", legacyHash, legacySalt = null)
        )
        assertEquals(
            PinVerificationResult(matched = false, needsUpgrade = false),
            PinHashUtil.verifyPin("7391", legacyHash, legacySalt = "   ")
        )
    }
}
