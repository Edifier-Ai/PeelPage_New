package com.peelpage.penguinjournal.core.designsystem.l10n

import android.content.Context
import java.util.Locale

object L10n {
    val supported: List<String> = listOf("en", "ja", "ko", "de", "fr", "es", "zh")

    data class LanguageOption(val code: String, val nativeLabel: String)

    val languageOptions: List<LanguageOption> = listOf(
        LanguageOption("en", "English"),
        LanguageOption("ja", "日本語"),
        LanguageOption("ko", "한국어"),
        LanguageOption("de", "Deutsch"),
        LanguageOption("fr", "Français"),
        LanguageOption("es", "Español"),
        LanguageOption("zh", "中文")
    )

    @Volatile
    private var table: Map<String, Map<String, String>> = emptyMap()

    private val appleObjFormatRegex = Regex("""%(\d+\$)?@""")
    private val appleLongFormatRegex = Regex("""%(\d+\$)?ll?d""")

    fun ensureLoaded(context: Context) {
        if (table.isNotEmpty()) return
        synchronized(this) {
            if (table.isNotEmpty()) return
            table = loadFromAssets(context.applicationContext)
        }
    }

    fun systemLanguage(locale: Locale = Locale.getDefault()): String {
        val code = locale.language.lowercase()
        if (code.startsWith("zh")) return "zh"
        return if (supported.contains(code)) code else "en"
    }

    fun localeFor(language: String): Locale = when (language.lowercase()) {
        "zh" -> Locale.SIMPLIFIED_CHINESE
        "ja" -> Locale.JAPANESE
        "ko" -> Locale.KOREAN
        "de" -> Locale.GERMAN
        "fr" -> Locale.FRENCH
        "es" -> Locale.forLanguageTag("es")
        else -> Locale.ENGLISH
    }

    fun text(key: String, language: String): String {
        val row = table[key] ?: return key
        return row[language] ?: row["en"] ?: key
    }

    fun format(key: String, language: String, vararg args: Any): String {
        val raw = text(key, language)
        if (args.isEmpty()) return raw
        val normalized = raw
            .replace(appleObjFormatRegex) { match -> "%${match.groupValues[1]}s" }
            .replace(appleLongFormatRegex) { match -> "%${match.groupValues[1]}d" }
        return runCatching {
            String.format(localeFor(language), normalized, *args)
        }.getOrDefault(raw)
    }

    fun deviceAdaptedText(key: String, language: String, deviceName: String = "Android"): String =
        text(key, language)
            .replace("iPhone", deviceName)
            .replace("iPad", deviceName)

    private fun loadFromAssets(context: Context): Map<String, Map<String, String>> {
        val parsed = LinkedHashMap<String, Map<String, String>>(1024)
        val assets = context.assets
        val files = runCatching { assets.list("copy")?.toList().orEmpty() }.getOrDefault(emptyList())

        val baseFile = when {
            files.contains("copy.tsv") -> "copy/copy.tsv"
            files.contains("copy.txt") -> "copy/copy.txt"
            else -> null
        }
        if (baseFile != null) {
            runCatching {
                assets.open(baseFile).bufferedReader(Charsets.UTF_8).use { it.readText() }
            }.getOrNull()?.let { parseTsv(it, parsed) }
        }

        val areaFiles = files
            .filter { it.startsWith("copy_") && (it.endsWith(".tsv") || it.endsWith(".txt")) }
            .sorted()

        for (fileName in areaFiles) {
            runCatching {
                assets.open("copy/$fileName").bufferedReader(Charsets.UTF_8).use { it.readText() }
            }.getOrNull()?.let { parseTsv(it, parsed) }
        }

        return parsed
    }

    private fun parseTsv(raw: String, target: MutableMap<String, Map<String, String>>) {
        val lines = raw.replace("\r\n", "\n").split("\n")
        val header = lines.firstOrNull()?.takeIf { it.isNotBlank() } ?: return
        val columns = header.split("\t")
        if (columns.size < 2) return

        for (i in 1 until lines.size) {
            val line = lines[i]
            if (line.isEmpty()) continue
            val cells = line.split("\t")
            if (cells.size != columns.size) continue
            val row = HashMap<String, String>(columns.size - 1)
            for (col in 1 until columns.size) {
                row[columns[col]] = cells[col]
            }
            target[cells[0]] = row
        }
    }
}
