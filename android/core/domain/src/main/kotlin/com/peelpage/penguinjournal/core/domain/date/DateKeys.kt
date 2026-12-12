package com.peelpage.penguinjournal.core.domain.date

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import java.util.TimeZone

object DateKeys {
    fun day(epochMillis: Long, timeZone: TimeZone = TimeZone.getDefault()): String {
        val zoneId: ZoneId = timeZone.toZoneId()
        val localDate = Instant.ofEpochMilli(epochMillis).atZone(zoneId).toLocalDate()
        return format(localDate.year, localDate.monthValue, localDate.dayOfMonth)
    }

    fun month(fromDayKey: String): String =
        if (fromDayKey.length >= 7) fromDayKey.substring(0, 7) else fromDayKey

    fun format(year: Int, month: Int, day: Int): String =
        String.format(Locale.US, "%04d-%02d-%02d", year, month, day)

    fun parse(key: String): LocalDate? {
        val parts = key.split("-")
        if (parts.size != 3) return null
        val year = parts[0].toIntOrNull() ?: return null
        val month = parts[1].toIntOrNull() ?: return null
        val day = parts[2].toIntOrNull() ?: return null
        return runCatching { LocalDate.of(year, month, day) }.getOrNull()
    }

    fun addingDays(key: String, delta: Int): String? {
        val parsed = parse(key) ?: return null
        val shifted = parsed.plusDays(delta.toLong())
        return format(shifted.year, shifted.monthValue, shifted.dayOfMonth)
    }

    fun currentStreak(entryDates: Set<String>, today: String): Int {
        val startCursor = when {
            entryDates.contains(today) -> today
            else -> {
                val yesterday = addingDays(today, -1) ?: return 0
                if (entryDates.contains(yesterday)) yesterday else return 0
            }
        }
        var count = 0
        var cursor: String? = startCursor
        while (cursor != null && entryDates.contains(cursor)) {
            count += 1
            cursor = addingDays(cursor, -1)
        }
        return count
    }
}
