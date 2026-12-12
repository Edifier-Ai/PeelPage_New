package com.peelpage.penguinjournal.core.data.widget

import android.content.Context
import android.content.Intent
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File
import java.time.DayOfWeek
import kotlin.math.max

@Serializable
data class WidgetDayMood(
    val dayKey: String,
    val weekdayLabel: String,
    val moodEmoji: String,
    val hasEntry: Boolean
)

@Serializable
data class WidgetSnapshot(
    val version: Int = 2,
    val updatedAtEpochMillis: Long = System.currentTimeMillis(),
    val penguinName: String = "Pip",
    val penguinMood: String = "calm",
    val penguinLevel: Int = 1,
    val hunger: Int = 85,
    val fishBalance: Int = 0,
    val wroteToday: Boolean = false,
    val streakDays: Int = 0,
    val petCountToday: Int = 0,
    val lastPetDay: String = DateKeys.day(System.currentTimeMillis()),
    val weekMoods: List<WidgetDayMood> = emptyList(),
    val memoryLine: String = "",
    val quietMode: Boolean = false,
    val languageCode: String = "en"
)

object WidgetSnapshotStore {
    const val ACTION_WIDGET_REFRESH = "com.peelpage.penguinjournal.ACTION_WIDGET_REFRESH"
    private const val PREFS_NAME = "peel.widget.prefs"
    private const val KEY_SNAPSHOT_JSON = "peel.widget.snapshot.v1"
    private const val KEY_PENDING_PETS = "peel.widget.pendingPets.v1"
    private const val SNAPSHOT_FILENAME = "widget_snapshot.json"

    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
    }

    fun save(context: Context, snapshot: WidgetSnapshot) {
        val appCtx = context.applicationContext
        val encoded = json.encodeToString(snapshot)
        runCatching {
            File(appCtx.filesDir, SNAPSHOT_FILENAME).writeText(encoded, Charsets.UTF_8)
        }
        appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_SNAPSHOT_JSON, encoded)
            .apply()
        appCtx.sendBroadcast(Intent(ACTION_WIDGET_REFRESH).setPackage(appCtx.packageName))
    }

    fun load(context: Context): WidgetSnapshot {
        val appCtx = context.applicationContext
        val fileRaw = runCatching {
            val f = File(appCtx.filesDir, SNAPSHOT_FILENAME)
            if (f.isFile) f.readText(Charsets.UTF_8) else null
        }.getOrNull()
        if (!fileRaw.isNullOrBlank()) {
            runCatching { return json.decodeFromString<WidgetSnapshot>(fileRaw) }
        }
        val prefRaw = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_SNAPSHOT_JSON, null)
        if (!prefRaw.isNullOrBlank()) {
            runCatching { return json.decodeFromString<WidgetSnapshot>(prefRaw) }
        }
        return WidgetSnapshot()
    }

    fun recordWidgetPet(context: Context, nowMillis: Long = System.currentTimeMillis()): WidgetSnapshot {
        val appCtx = context.applicationContext
        val today = DateKeys.day(nowMillis)
        val current = load(appCtx)
        val baseCount = if (current.lastPetDay == today) current.petCountToday else 0
        val updated = current.copy(
            updatedAtEpochMillis = nowMillis,
            petCountToday = baseCount + 1,
            lastPetDay = today,
            penguinMood = "happy"
        )
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val pending = prefs.getInt(KEY_PENDING_PETS, 0) + 1
        prefs.edit().putInt(KEY_PENDING_PETS, pending).apply()
        save(appCtx, updated)
        return updated
    }

    fun consumePendingWidgetPets(context: Context): Int {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val pending = max(0, prefs.getInt(KEY_PENDING_PETS, 0))
        if (pending > 0) {
            prefs.edit().putInt(KEY_PENDING_PETS, 0).apply()
        }
        return pending
    }

    fun moodToken(stickerId: String): String {
        val lower = stickerId.lowercase()
        return when {
            lower.contains("happy") || lower.contains("joy") || lower.contains("wave") -> "happy"
            lower.contains("cozy") || lower.contains("scarf") || lower.contains("warm") -> "cozy"
            lower.contains("coffee") || lower.contains("cocoa") || lower.contains("tea") -> "coffee"
            lower.contains("rain") || lower.contains("cloud") || lower.contains("blue") -> "rainy"
            lower.contains("star") || lower.contains("spark") || lower.contains("excited") -> "star"
            lower.contains("cheer") || lower.contains("energ") -> "cheer"
            lower.contains("sleep") || lower.contains("tired") || lower.contains("night") -> "sleepy"
            lower.contains("shy") || lower.contains("blush") -> "shy"
            lower.contains("fish") || lower.contains("snack") || lower.contains("satisf") -> "fish"
            lower.contains("writ") || lower.contains("note") || lower.contains("read") -> "writing"
            else -> "calm"
        }
    }

    fun shortWeekdayLabel(dayKey: String, languageCode: String): String {
        val parsed = DateKeys.parse(dayKey) ?: return ""
        val sundayIndex = when (parsed.dayOfWeek) {
            DayOfWeek.SUNDAY -> 0
            DayOfWeek.MONDAY -> 1
            DayOfWeek.TUESDAY -> 2
            DayOfWeek.WEDNESDAY -> 3
            DayOfWeek.THURSDAY -> 4
            DayOfWeek.FRIDAY -> 5
            DayOfWeek.SATURDAY -> 6
        }
        val labels = when (languageCode.lowercase()) {
            "zh" -> listOf("日", "一", "二", "三", "四", "五", "六")
            "ja" -> listOf("日", "月", "火", "水", "木", "金", "土")
            "ko" -> listOf("일", "월", "화", "수", "목", "금", "토")
            "de" -> listOf("So", "Mo", "Di", "Mi", "Do", "Fr", "Sa")
            "fr" -> listOf("D", "L", "M", "M", "J", "V", "S")
            "es" -> listOf("D", "L", "M", "X", "J", "V", "S")
            else -> listOf("S", "M", "T", "W", "T", "F", "S")
        }
        return labels[sundayIndex]
    }
}
