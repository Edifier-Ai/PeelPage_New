package com.peelpage.penguinjournal.navigation

import android.net.Uri
import com.peelpage.penguinjournal.core.data.store.PeelDockTab
import java.net.URI
import java.net.URLDecoder

sealed interface PeelDeepLink {
    data class Tab(val tab: PeelDockTab) : PeelDeepLink
    data object Compose : PeelDeepLink
    data object OpenToday : PeelDeepLink
    data object Paywall : PeelDeepLink
    data object PaywallWinback : PeelDeepLink
    data object Ledger : PeelDeepLink
    data object QuickCheckIn : PeelDeepLink
    data object Settings : PeelDeepLink
    data object MoodJar : PeelDeepLink
    data object Report : PeelDeepLink
    data object Quests : PeelDeepLink
    data class ShopTab(val tabName: String) : PeelDeepLink
    data class ShopItemDetail(val itemId: String) : PeelDeepLink
    data class CottageSheet(val target: String) : PeelDeepLink
}

object DeepLinkParser {
    private val cottageTargets = setOf(
        "feed", "wardrobe", "decor", "worldmap", "event", "door", "mailbox", "friends", "profile"
    )
    private val safeTokenRegex = Regex("^[A-Za-z0-9._-]{1,64}$")

    private fun sanitizeToken(raw: String?): String? {
        val trimmed = raw?.trim().orEmpty()
        return trimmed.takeIf { safeTokenRegex.matches(it) }
    }

    fun parse(uri: Uri?): PeelDeepLink? = parse(uri?.toString())

    fun parse(rawUri: String?): PeelDeepLink? {
        val trimmed = rawUri?.trim().orEmpty()
        if (trimmed.isEmpty()) return null
        val parsed = runCatching { URI(trimmed) }.getOrNull() ?: return null
        if (!parsed.scheme.equals("peelpage", ignoreCase = true)) return null

        val host = parsed.host.orEmpty().lowercase()
        val rawSegments = parsed.rawPath.orEmpty()
            .split('/')
            .filter { it.isNotEmpty() }
            .map(::decodePathSegment)
        val segments = rawSegments.map { it.lowercase() }
        val queryParams = parseQueryParams(parsed.rawQuery)

        return when (host) {
            "journal", "home" -> PeelDeepLink.Tab(PeelDockTab.JOURNAL)
            "calendar" -> PeelDeepLink.Tab(PeelDockTab.CALENDAR)
            "penguin", "cottage" -> PeelDeepLink.Tab(PeelDockTab.PENGUIN)
            "shelf", "market" -> PeelDeepLink.Tab(PeelDockTab.SHELF)
            "compose", "new" -> PeelDeepLink.Compose
            "today", "entry" -> PeelDeepLink.OpenToday
            "paywall", "pro" -> {
                val winback = queryParams["winback"]?.lowercase()
                if (winback == "1" || winback == "true") PeelDeepLink.PaywallWinback else PeelDeepLink.Paywall
            }
            "ledger", "fish" -> PeelDeepLink.Ledger
            "checkin" -> PeelDeepLink.QuickCheckIn
            "settings" -> PeelDeepLink.Settings
            "moodjar" -> PeelDeepLink.MoodJar
            "report" -> PeelDeepLink.Report
            "quests" -> PeelDeepLink.Quests
            "item" -> {
                val id = sanitizeToken(rawSegments.firstOrNull())
                if (id != null) PeelDeepLink.ShopItemDetail(id) else PeelDeepLink.Tab(PeelDockTab.SHELF)
            }
            "shop" -> {
                val queryItem = sanitizeToken(queryParams["item"])
                val queryTab = sanitizeToken(queryParams["tab"])
                val pathItem = if (segments.size >= 2 && segments[0] == "item") sanitizeToken(rawSegments[1]) else null
                when {
                    queryItem != null -> PeelDeepLink.ShopItemDetail(queryItem)
                    pathItem != null -> PeelDeepLink.ShopItemDetail(pathItem)
                    queryTab != null -> PeelDeepLink.ShopTab(queryTab.lowercase())
                    else -> PeelDeepLink.Tab(PeelDockTab.SHELF)
                }
            }
            "sheet" -> {
                val target = segments.firstOrNull().orEmpty()
                when {
                    target == "checkin" -> PeelDeepLink.QuickCheckIn
                    target == "settings" -> PeelDeepLink.Settings
                    target == "moodjar" -> PeelDeepLink.MoodJar
                    target == "report" -> PeelDeepLink.Report
                    target == "quests" -> PeelDeepLink.Quests
                    cottageTargets.contains(target) -> PeelDeepLink.CottageSheet(target)
                    else -> null
                }
            }
            else -> null
        }
    }

    private fun parseQueryParams(rawQuery: String?): Map<String, String> {
        if (rawQuery.isNullOrBlank()) return emptyMap()
        val result = LinkedHashMap<String, String>()
        for (pair in rawQuery.split('&')) {
            if (pair.isEmpty()) continue
            val idx = pair.indexOf('=')
            val key = decodeComponent(if (idx >= 0) pair.substring(0, idx) else pair)
            val value = if (idx >= 0) decodeComponent(pair.substring(idx + 1)) else ""
            if (key.isNotEmpty() && !result.containsKey(key)) {
                result[key] = value
            }
        }
        return result
    }

    private fun decodePathSegment(raw: String): String =
        runCatching { URLDecoder.decode(raw.replace("+", "%2B"), Charsets.UTF_8.name()) }.getOrDefault(raw)

    private fun decodeComponent(raw: String): String =
        runCatching { URLDecoder.decode(raw, Charsets.UTF_8.name()) }.getOrDefault(raw)
}
