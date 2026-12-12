package com.peelpage.penguinjournal.feature.calendar

import android.text.format.DateFormat
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale
import kotlin.math.abs

internal data class CalendarDaySlot(
    val id: String,
    val dateKey: String,
    val dayNumber: Int,
    val isCurrentMonth: Boolean,
    val isToday: Boolean,
    val isFuture: Boolean
)

internal object CalendarDateFormatters {
    private val tiltAngles = floatArrayOf(
        -3.8f, 3.2f, -2.4f, 4.0f, -3.0f, 2.2f, -1.6f, 3.6f, -4.0f, 1.8f
    )

    fun parseYearMonth(monthOrDayKey: String?): YearMonth {
        if (monthOrDayKey.isNullOrBlank()) return YearMonth.now()
        val clean = monthOrDayKey.trim()
        val parts = clean.split("-")
        if (parts.size >= 2) {
            val y = parts[0].toIntOrNull()
            val m = parts[1].toIntOrNull()
            if (y != null && m != null && m in 1..12) {
                return runCatching { YearMonth.of(y, m) }.getOrDefault(YearMonth.now())
            }
        }
        return YearMonth.now()
    }

    fun formatMonthKey(yearMonth: YearMonth): String =
        String.format(Locale.US, "%04d-%02d", yearMonth.year, yearMonth.monthValue)

    fun formatMonthYearTitle(yearMonth: YearMonth, language: String): String {
        val locale = L10n.localeFor(language)
        val skeleton = runCatching {
            DateFormat.getBestDateTimePattern(locale, "yMMMM")
        }.getOrNull()
        val pattern = if (skeleton.isNullOrBlank()) "MMMM yyyy" else skeleton
        return runCatching {
            yearMonth.atDay(1).format(DateTimeFormatter.ofPattern(pattern, locale))
        }.getOrElse { formatMonthKey(yearMonth) }
    }

    fun formatWideMonthName(yearMonth: YearMonth, language: String): String {
        val locale = L10n.localeFor(language)
        return yearMonth.month.getDisplayName(TextStyle.FULL_STANDALONE, locale)
    }

    fun formatShortMonthName(monthValue: Int, language: String): String {
        val locale = L10n.localeFor(language)
        val ym = runCatching { YearMonth.of(2026, monthValue.coerceIn(1, 12)) }.getOrDefault(YearMonth.now())
        return ym.month.getDisplayName(TextStyle.SHORT_STANDALONE, locale)
    }

    fun formatJarTagLabel(yearMonth: YearMonth, language: String): String {
        val wideName = formatWideMonthName(yearMonth, language)
        val wideTag = L10n.format("cal.jarTag", language, wideName)
        if (wideTag.length <= 10) return wideTag
        val shortName = formatShortMonthName(yearMonth.monthValue, language)
        return L10n.format("cal.jarTag", language, shortName)
    }

    fun formatDaySheetTitle(dayKey: String, language: String): String {
        val date = DateKeys.parse(dayKey) ?: return dayKey
        val locale = L10n.localeFor(language)
        val skeleton = runCatching {
            DateFormat.getBestDateTimePattern(locale, "yMMMd")
        }.getOrNull()
        val pattern = if (skeleton.isNullOrBlank()) "MMM d, yyyy" else skeleton
        return runCatching {
            date.format(DateTimeFormatter.ofPattern(pattern, locale))
        }.getOrDefault(dayKey)
    }

    fun formatShortTime(epochMillis: Long, language: String): String {
        val locale = L10n.localeFor(language)
        val zoned = Instant.ofEpochMilli(epochMillis).atZone(ZoneId.systemDefault())
        return runCatching {
            zoned.format(DateTimeFormatter.ofPattern("HH:mm", locale))
        }.getOrDefault("00:00")
    }

    fun orderedWeekdaySymbols(language: String): List<String> {
        val locale = L10n.localeFor(language)
        val firstDay = firstDayOfWeek(locale)
        val allDays = DayOfWeek.entries
        val startIndex = allDays.indexOf(firstDay).coerceAtLeast(0)
        val ordered = allDays.subList(startIndex, allDays.size) + allDays.subList(0, startIndex)
        return ordered.map { day ->
            day.getDisplayName(TextStyle.NARROW_STANDALONE, locale)
        }
    }

    fun leadingBlankDaysInMonth(yearMonth: YearMonth, language: String): Int {
        val locale = L10n.localeFor(language)
        val firstOfMonth = yearMonth.atDay(1).dayOfWeek
        val firstOfWeek = firstDayOfWeek(locale)
        return (firstOfMonth.value - firstOfWeek.value + 7) % 7
    }

    fun buildDaySlots(yearMonth: YearMonth, todayKey: String, language: String): List<CalendarDaySlot> {
        val startDate: LocalDate = yearMonth.atDay(1)
        val leading = leadingBlankDaysInMonth(yearMonth, language)
        val result = ArrayList<CalendarDaySlot>(42)

        for (offset in leading downTo 1) {
            val prev = startDate.minusDays(offset.toLong())
            val key = DateKeys.format(prev.year, prev.monthValue, prev.dayOfMonth)
            result += CalendarDaySlot(
                id = "lead-$key",
                dateKey = key,
                dayNumber = prev.dayOfMonth,
                isCurrentMonth = false,
                isToday = false,
                isFuture = false
            )
        }

        val daysInMonth = yearMonth.lengthOfMonth()
        for (day in 1..daysInMonth) {
            val key = DateKeys.format(yearMonth.year, yearMonth.monthValue, day)
            result += CalendarDaySlot(
                id = key,
                dateKey = key,
                dayNumber = day,
                isCurrentMonth = true,
                isToday = key == todayKey,
                isFuture = key > todayKey
            )
        }

        val remainder = result.size % 7
        val trailing = if (remainder == 0) 0 else 7 - remainder
        val endExclusive = yearMonth.atEndOfMonth().plusDays(1)
        for (offset in 0 until trailing) {
            val next = endExclusive.plusDays(offset.toLong())
            val key = DateKeys.format(next.year, next.monthValue, next.dayOfMonth)
            result += CalendarDaySlot(
                id = "trail-$key",
                dateKey = key,
                dayNumber = next.dayOfMonth,
                isCurrentMonth = false,
                isToday = false,
                isFuture = true
            )
        }
        return result
    }

    fun deterministicTilt(dayNumber: Int): Float =
        tiltAngles[abs(dayNumber * 7 + 3) % tiltAngles.size]

    private fun firstDayOfWeek(locale: Locale): DayOfWeek =
        runCatching { WeekFields.of(locale).firstDayOfWeek }.getOrDefault(DayOfWeek.SUNDAY)
}
