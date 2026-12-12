package com.peelpage.penguinjournal.widget

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.graphics.Color
import androidx.glance.color.ColorProvider
import com.peelpage.penguinjournal.core.data.widget.WidgetDayMood
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshot
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshotStore
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.Locale

internal object WidgetRefreshBus {
    private val _tick = MutableStateFlow(0L)
    val tick: StateFlow<Long> = _tick.asStateFlow()

    fun bump() {
        _tick.value += 1L
    }
}

internal object WidgetStationeryPalette {
    val paper = ColorProvider(
        day = Color(0xFFFAF6EE),
        night = Color(0xFF22201C)
    )
    val surface = ColorProvider(
        day = Color(0xFFF1EADD),
        night = Color(0xFF312D27)
    )
    val stitchBorder = ColorProvider(
        day = Color(0xFFD5C9B6),
        night = Color(0xFF4F483E)
    )
    val ink = ColorProvider(
        day = Color(0xFF2B241E),
        night = Color(0xFFF3ECE1)
    )
    val inkMuted = ColorProvider(
        day = Color(0xFF6F6358),
        night = Color(0xFFBAAD9F)
    )
    val lavender = ColorProvider(
        day = Color(0xFF907DC6),
        night = Color(0xFFAF9FE1)
    )
    val lavenderPill = ColorProvider(
        day = Color(0xFFE4DEF3),
        night = Color(0xFF3E3752)
    )
    val sage = ColorProvider(
        day = Color(0xFF689A7C),
        night = Color(0xFF86BA99)
    )
    val fishGold = ColorProvider(
        day = Color(0xFFD29331),
        night = Color(0xFFECB551)
    )
}

internal object WidgetCopy {
    private val supported = setOf("en", "ja", "ko", "de", "fr", "es", "zh")

    fun normalizedLanguage(raw: String): String {
        val code = raw.trim().lowercase(Locale.US).take(2)
        if (supported.contains(code)) return code
        val sys = Locale.getDefault().language.lowercase(Locale.US)
        if (sys.startsWith("zh")) return "zh"
        val sysShort = sys.take(2)
        return if (supported.contains(sysShort)) sysShort else "en"
    }

    fun levelAndMood(level: Int, rawMood: String, languageCode: String): String {
        val lang = normalizedLanguage(languageCode)
        val levelLabel = L10n.format("penguin.level", lang, level).let {
            if (it == "penguin.level") "Lv.$level" else it
        }
        val moodText = moodLabel(rawMood, lang)
        return "$levelLabel · $moodText"
    }

    fun moodLabel(rawMood: String, languageCode: String): String {
        val lang = normalizedLanguage(languageCode)
        val lower = rawMood.lowercase(Locale.US)
        val l10nKey = when {
            lower.contains("happy") -> "penguin.mood.happy"
            lower.contains("sleep") -> "penguin.mood.sleepy"
            lower.contains("hung") -> "penguin.mood.hungry"
            lower.contains("curious") || lower.contains("excit") -> "penguin.mood.excited"
            lower.contains("calm") -> "penguin.mood.calm"
            else -> "penguin.mood.cozy"
        }
        val fromTable = L10n.text(l10nKey, lang)
        if (fromTable != l10nKey && fromTable.isNotBlank()) return fromTable
        return fallbackMoodLabel(lower, lang)
    }

    private fun fallbackMoodLabel(lower: String, lang: String): String = when {
        lower.contains("happy") -> when (lang) {
            "zh" -> "开心"
            "ja" -> "ごきげん"
            "ko" -> "기쁨"
            "de" -> "Fröhlich"
            "fr" -> "Joyeux"
            "es" -> "Feliz"
            else -> "Happy"
        }
        lower.contains("sleep") -> when (lang) {
            "zh" -> "困困"
            "ja" -> "ねむい"
            "ko" -> "졸림"
            "de" -> "Müde"
            "fr" -> "Endormi"
            "es" -> "Soñoliento"
            else -> "Sleepy"
        }
        lower.contains("hung") -> when (lang) {
            "zh" -> "想吃鱼干"
            "ja" -> "おなかぺこぺこ"
            "ko" -> "배고픔"
            "de" -> "Hungrig"
            "fr" -> "Affamé"
            "es" -> "Hambriento"
            else -> "Hungry"
        }
        else -> when (lang) {
            "zh" -> "温暖惬意"
            "ja" -> "ぽかぽか"
            "ko" -> "포근함"
            "de" -> "Gemütlich"
            "fr" -> "Douillet"
            "es" -> "Acogedor"
            else -> "Cozy"
        }
    }

    fun journaledToday(rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "今日已记录"
        "ja" -> "今日は記録済み"
        "ko" -> "오늘 기록 완료"
        "de" -> "Heute geschrieben"
        "fr" -> "Écrit aujourd'hui"
        "es" -> "Escrito hoy"
        else -> "Journaled today"
    }

    fun openToday(rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "查看今日手账"
        "ja" -> "今日のページ"
        "ko" -> "오늘 일기 열기"
        "de" -> "Heute öffnen"
        "fr" -> "Ouvrir la page"
        "es" -> "Abrir hoy"
        else -> "Open today"
    }

    fun writeToday(rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "写下今天"
        "ja" -> "今日を書く"
        "ko" -> "오늘 일기 쓰기"
        "de" -> "Heute schreiben"
        "fr" -> "Écrire aujourd'hui"
        "es" -> "Escribir hoy"
        else -> "Write today"
    }

    fun petLabel(count: Int, rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "摸摸 ($count)"
        "ja" -> "なでる ($count)"
        "ko" -> "쓰다듬기 ($count)"
        "de" -> "Streicheln ($count)"
        "fr" -> "Caresser ($count)"
        "es" -> "Mimar ($count)"
        else -> "Pet ($count)"
    }

    fun streakShort(days: Int, rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "${days}天"
        "ja" -> "${days}日"
        "ko" -> "${days}일"
        "de" -> "${days}T"
        "fr" -> "${days}j"
        else -> "${days}d"
    }

    fun streakBadge(days: Int, rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "连续 $days 天"
        "ja" -> "${days}日連続"
        "ko" -> "${days}일 연속"
        "de" -> "${days}T Serie"
        "fr" -> "Série ${days}j"
        "es" -> "Racha ${days}d"
        else -> "${days}d streak"
    }

    fun thisWeek(rawLang: String): String = when (normalizedLanguage(rawLang)) {
        "zh" -> "本周心情"
        "ja" -> "今週のきぶん"
        "ko" -> "이번 주 기분"
        "de" -> "Diese Woche"
        "fr" -> "Cette semaine"
        "es" -> "Esta semana"
        else -> "This Week"
    }

    fun resolvedMemoryLine(snapshot: WidgetSnapshot): String {
        val lang = normalizedLanguage(snapshot.languageCode)
        val raw = snapshot.memoryLine.trim()
        if (raw == "Locked") {
            val locked = L10n.text("widget.memoryLocked", lang)
            return if (locked != "widget.memoryLocked") locked else "Locked · Tap to open"
        }
        if (raw.isNotEmpty()) return raw
        val fallback = L10n.text("widget.memoryFallback", lang)
        return if (fallback != "widget.memoryFallback") fallback else "Ready for today's small moment"
    }

    fun resolvedWeekMoods(snapshot: WidgetSnapshot): List<WidgetDayMood> {
        val lang = normalizedLanguage(snapshot.languageCode)
        if (snapshot.weekMoods.size >= 7) {
            return snapshot.weekMoods.take(7)
        }
        val today = DateKeys.day(System.currentTimeMillis())
        return (6 downTo 0).mapNotNull { offset ->
            val dayKey = DateKeys.addingDays(today, -offset) ?: return@mapNotNull null
            snapshot.weekMoods.firstOrNull { it.dayKey == dayKey } ?: WidgetDayMood(
                dayKey = dayKey,
                weekdayLabel = WidgetSnapshotStore.shortWeekdayLabel(dayKey, lang),
                moodEmoji = "none",
                hasEntry = false
            )
        }
    }
}

internal object WidgetDeepLinks {
    fun viewOrComposeTodayIntent(context: Context, wroteToday: Boolean): Intent =
        deepLinkIntent(context, if (wroteToday) "peelpage://today" else "peelpage://compose")

    fun calendarIntent(context: Context): Intent =
        deepLinkIntent(context, "peelpage://calendar")

    fun memoryIntent(context: Context, wroteToday: Boolean): Intent =
        deepLinkIntent(context, if (wroteToday) "peelpage://today" else "peelpage://journal")

    private fun deepLinkIntent(context: Context, uriString: String): Intent =
        Intent(Intent.ACTION_VIEW, Uri.parse(uriString)).apply {
            setPackage(context.packageName)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
}
