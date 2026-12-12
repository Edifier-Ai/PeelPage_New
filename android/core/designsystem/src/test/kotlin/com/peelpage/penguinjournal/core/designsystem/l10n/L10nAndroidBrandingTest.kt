package com.peelpage.penguinjournal.core.designsystem.l10n

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Locale

class L10nAndroidBrandingTest {
    private val forbiddenPatterns: List<Pair<String, Regex>> = listOf(
        "iCloud" to Regex("""\biCloud\b""", RegexOption.IGNORE_CASE),
        "App Store" to Regex("""App[ -]Store""", RegexOption.IGNORE_CASE),
        "Apple" to Regex("""\bApple\b""", RegexOption.IGNORE_CASE),
        "iOS" to Regex("""\biOS\b""", RegexOption.IGNORE_CASE),
        "iPhone" to Regex("""\biPhone\b""", RegexOption.IGNORE_CASE),
        "iPad" to Regex("""\biPad\b""", RegexOption.IGNORE_CASE),
        "Face ID" to Regex("""Face[ -]?ID""", RegexOption.IGNORE_CASE),
        "Touch ID" to Regex("""Touch[ -]?ID""", RegexOption.IGNORE_CASE),
        "StoreKit" to Regex("""StoreKit""", RegexOption.IGNORE_CASE),
        "stdeula" to Regex("""stdeula""", RegexOption.IGNORE_CASE),
        "iTunes" to Regex("""\biTunes\b""", RegexOption.IGNORE_CASE),
        "Application Support" to Regex("""Application Support""", RegexOption.IGNORE_CASE),
        "this Android" to Regex("""this Android""", RegexOption.IGNORE_CASE),
        "diesem Android" to Regex("""diesem Android""", RegexOption.IGNORE_CASE),
        "cet Android" to Regex("""cet Android""", RegexOption.IGNORE_CASE)
    )

    private val formatPlaceholderRegex = Regex("""%(?:\d+\$)?(?:ll?d|d|s|@|f)""")

    @Test
    fun allAndroidOverrideKeysCoverAll7LanguagesWithoutForbiddenBranding() {
        assertEquals(listOf("en", "ja", "ko", "de", "fr", "es", "zh"), L10n.supported)
        assertTrue("Expected at least 20 Android override keys", L10n.androidOverrideKeys.size >= 20)

        val violations = mutableListOf<String>()
        for (key in L10n.androidOverrideKeys) {
            val overrideRow = L10n.androidOverrides[key]
            assertNotNull("Override row missing for $key", overrideRow)
            for (lang in L10n.supported) {
                val explicitValue = overrideRow?.get(lang)
                if (explicitValue.isNullOrBlank()) {
                    violations += "$key[$lang]: missing or blank explicit override"
                    continue
                }
                val resolved = L10n.text(key, lang)
                assertEquals(explicitValue, resolved)
                val adapted = L10n.deviceAdaptedText(key, lang)
                assertEquals(explicitValue, adapted)
                checkForbidden(key, lang, resolved, violations)
            }
        }
        assertTrue("Branding violations in androidOverrides:\n${violations.joinToString("\n")}", violations.isEmpty())
    }

    @Test
    fun allSharedTsvKeysResolvedThroughL10nContainZeroAppleBrandingLeaks() {
        val copyDir = locateSharedCopyDir()
        assertNotNull(
            "Could not locate shared/copy directory from workingDir=${File(".").absolutePath}",
            copyDir
        )

        val orderedFiles = orderedTsvFiles(copyDir!!)
        assertTrue("Expected shared/copy/*.tsv files", orderedFiles.size >= 10)

        val rawPayloads = orderedFiles.map { it.readText(Charsets.UTF_8) }
        val rawTsvMap = parseTsvFilesForVerification(rawPayloads)
        assertTrue("Expected > 500 TSV keys loaded, got ${rawTsvMap.size}", rawTsvMap.size > 500)

        L10n.loadFromTsvContents(rawPayloads)

        val violations = mutableListOf<String>()
        for (key in rawTsvMap.keys) {
            for (lang in L10n.supported) {
                val resolved = L10n.text(key, lang)
                val adapted = L10n.deviceAdaptedText(key, lang)
                if (resolved.isBlank()) {
                    violations += "$key[$lang]: blank L10n.text"
                }
                if (adapted.isBlank()) {
                    violations += "$key[$lang]: blank L10n.deviceAdaptedText"
                }
                checkForbidden("text($key)", lang, resolved, violations)
                checkForbidden("deviceAdaptedText($key)", lang, adapted, violations)
            }
        }
        assertTrue(
            "Apple/iOS branding leaks found across shared TSVs:\n${violations.joinToString("\n")}",
            violations.isEmpty()
        )
    }

    @Test
    fun androidOverridesPreserveFormatPlaceholdersAndL10nFormattingWorks() {
        val copyDir = locateSharedCopyDir()
        assertNotNull(copyDir)
        val rawPayloads = orderedTsvFiles(copyDir!!).map { it.readText(Charsets.UTF_8) }
        val rawTsvMap = parseTsvFilesForVerification(rawPayloads)
        L10n.loadFromTsvContents(rawPayloads)

        for (key in L10n.androidOverrideKeys) {
            val originalRow = rawTsvMap[key] ?: continue
            for (lang in L10n.supported) {
                val origPlaceholders = extractNormalizedPlaceholders(originalRow[lang].orEmpty())
                val overridePlaceholders = extractNormalizedPlaceholders(L10n.text(key, lang))
                assertEquals(
                    "Placeholder mismatch for $key[$lang]",
                    origPlaceholders,
                    overridePlaceholders
                )
            }
        }

        // Verify format conversion for %@ -> %s and %lld / %d
        val sampleTsv = "key\ten\tja\tko\tde\tfr\tes\tzh\n" +
            "test.greet\tHi %@ (%lld)\tこんにちは %@ (%d)\t안녕 %@ (%d)\tHallo %@ (%d)\tSalut %@ (%d)\tHola %@ (%d)\t你好 %@ (%lld)\n"
        L10n.loadFromTsvContents(listOf(sampleTsv))
        assertEquals("Hi Pip (7)", L10n.format("test.greet", "en", "Pip", 7))
        assertEquals("你好 Pip (7)", L10n.format("test.greet", "zh", "Pip", 7))
        assertEquals("こんにちは Pip (3)", L10n.format("test.greet", "ja", "Pip", 3))

        assertEquals("zh", L10n.systemLanguage(Locale.TRADITIONAL_CHINESE))
        assertEquals("ja", L10n.systemLanguage(Locale.JAPANESE))
        assertEquals("en", L10n.systemLanguage(Locale.ITALIAN))
    }

    private fun checkForbidden(
        label: String,
        lang: String,
        value: String,
        violations: MutableList<String>
    ) {
        for ((name, regex) in forbiddenPatterns) {
            if (regex.containsMatchIn(value)) {
                violations += "$label[$lang] matched forbidden '$name': $value"
            }
        }
    }

    private fun extractNormalizedPlaceholders(value: String): List<String> =
        formatPlaceholderRegex.findAll(value).map { match ->
            match.value
                .replace("@", "s")
                .replace("lld", "d")
                .replace("ld", "d")
        }.toList()

    private fun locateSharedCopyDir(): File? {
        val candidates = listOf(
            File("../../../shared/copy"),
            File("../../shared/copy"),
            File("../shared/copy"),
            File("shared/copy")
        )
        return candidates.firstOrNull { it.isDirectory && File(it, "copy.tsv").isFile }
    }

    private fun orderedTsvFiles(copyDir: File): List<File> {
        val all = copyDir.listFiles { file ->
            file.isFile && (file.name.endsWith(".tsv") || file.name.endsWith(".txt"))
        }?.toList().orEmpty()
        val base = all.firstOrNull { it.name == "copy.tsv" }
        val areas = all.filter { it.name.startsWith("copy_") }.sortedBy { it.name }
        return listOfNotNull(base) + areas
    }

    private fun parseTsvFilesForVerification(rawFiles: List<String>): Map<String, Map<String, String>> {
        val result = LinkedHashMap<String, Map<String, String>>(1024)
        for (raw in rawFiles) {
            val lines = raw.replace("\r\n", "\n").split("\n")
            val header = lines.firstOrNull()?.takeIf { it.isNotBlank() } ?: continue
            val cols = header.split("\t")
            if (cols.size < 2) continue
            for (i in 1 until lines.size) {
                val line = lines[i]
                if (line.isEmpty()) continue
                val cells = line.split("\t")
                if (cells.size != cols.size) continue
                val row = LinkedHashMap<String, String>(cols.size - 1)
                for (c in 1 until cols.size) {
                    row[cols[c]] = cells[c]
                }
                result[cells[0]] = row
            }
        }
        return result
    }
}
