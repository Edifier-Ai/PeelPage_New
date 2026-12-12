package com.peelpage.penguinjournal.navigation

import android.net.Uri
import com.peelpage.penguinjournal.core.data.store.PeelDockTab

sealed interface PeelDeepLink {
    data class Tab(val tab: PeelDockTab) : PeelDeepLink
    data object Compose : PeelDeepLink
    data object OpenToday : PeelDeepLink
    data object Paywall : PeelDeepLink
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

    fun parse(uri: Uri?): PeelDeepLink? {
        if (uri == null) return null
        if (!uri.scheme.equals("peelpage", ignoreCase = true)) return null
        val host = uri.host.orEmpty().lowercase()
        val segments = uri.pathSegments.map { it.lowercase() }

        return when (host) {
            "journal", "home" -> PeelDeepLink.Tab(PeelDockTab.JOURNAL)
            "calendar" -> PeelDeepLink.Tab(PeelDockTab.CALENDAR)
            "penguin", "cottage" -> PeelDeepLink.Tab(PeelDockTab.PENGUIN)
            "shelf", "market" -> PeelDeepLink.Tab(PeelDockTab.SHELF)
            "compose", "new" -> PeelDeepLink.Compose
            "today", "entry" -> PeelDeepLink.OpenToday
            "paywall", "pro" -> PeelDeepLink.Paywall
            "ledger", "fish" -> PeelDeepLink.Ledger
            "checkin" -> PeelDeepLink.QuickCheckIn
            "settings" -> PeelDeepLink.Settings
            "moodjar" -> PeelDeepLink.MoodJar
            "report" -> PeelDeepLink.Report
            "quests" -> PeelDeepLink.Quests
            "item" -> {
                val id = uri.pathSegments.firstOrNull()
                if (!id.isNullOrBlank()) PeelDeepLink.ShopItemDetail(id) else PeelDeepLink.Tab(PeelDockTab.SHELF)
            }
            "shop" -> {
                val queryItem = uri.getQueryParameter("item")
                val queryTab = uri.getQueryParameter("tab")
                when {
                    !queryItem.isNullOrBlank() -> PeelDeepLink.ShopItemDetail(queryItem)
                    segments.size >= 2 && segments[0] == "item" -> PeelDeepLink.ShopItemDetail(uri.pathSegments[1])
                    !queryTab.isNullOrBlank() -> PeelDeepLink.ShopTab(queryTab.lowercase())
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
}
