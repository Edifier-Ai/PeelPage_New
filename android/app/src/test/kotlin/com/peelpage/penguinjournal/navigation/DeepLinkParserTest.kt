package com.peelpage.penguinjournal.navigation

import com.peelpage.penguinjournal.core.data.store.PeelDockTab
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DeepLinkParserTest {
    @Test
    fun parsesAllPrimaryDockTabsAndAliases() {
        assertEquals(PeelDeepLink.Tab(PeelDockTab.JOURNAL), DeepLinkParser.parse("peelpage://journal"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.JOURNAL), DeepLinkParser.parse("peelpage://home"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.CALENDAR), DeepLinkParser.parse("peelpage://calendar"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.PENGUIN), DeepLinkParser.parse("peelpage://penguin"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.PENGUIN), DeepLinkParser.parse("peelpage://cottage"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://shelf"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://market"))
    }

    @Test
    fun parsesDirectActionHostsAndAliases() {
        assertEquals(PeelDeepLink.Compose, DeepLinkParser.parse("peelpage://compose"))
        assertEquals(PeelDeepLink.Compose, DeepLinkParser.parse("peelpage://new"))
        assertEquals(PeelDeepLink.OpenToday, DeepLinkParser.parse("peelpage://today"))
        assertEquals(PeelDeepLink.OpenToday, DeepLinkParser.parse("peelpage://entry"))
        assertEquals(PeelDeepLink.Paywall, DeepLinkParser.parse("peelpage://paywall"))
        assertEquals(PeelDeepLink.Paywall, DeepLinkParser.parse("peelpage://pro"))
        assertEquals(PeelDeepLink.Ledger, DeepLinkParser.parse("peelpage://ledger"))
        assertEquals(PeelDeepLink.Ledger, DeepLinkParser.parse("peelpage://fish"))
        assertEquals(PeelDeepLink.QuickCheckIn, DeepLinkParser.parse("peelpage://checkin"))
        assertEquals(PeelDeepLink.Settings, DeepLinkParser.parse("peelpage://settings"))
        assertEquals(PeelDeepLink.MoodJar, DeepLinkParser.parse("peelpage://moodjar"))
        assertEquals(PeelDeepLink.Report, DeepLinkParser.parse("peelpage://report"))
        assertEquals(PeelDeepLink.Quests, DeepLinkParser.parse("peelpage://quests"))
    }

    @Test
    fun parsesShopAndItemPathsQueriesAndUrlEncoding() {
        assertEquals(PeelDeepLink.ShopItemDetail("decor_lamp_warm"), DeepLinkParser.parse("peelpage://item/decor_lamp_warm"))
        // Tokens containing spaces or '+' are safely rejected by safeTokenRegex and fall back to SHELF.
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://item/food%20salmon"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://item"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://item/"))

        assertEquals(PeelDeepLink.ShopItemDetail("food_cocoa"), DeepLinkParser.parse("peelpage://shop?item=food_cocoa"))
        assertEquals(
            PeelDeepLink.ShopItemDetail("food_cocoa"),
            DeepLinkParser.parse("peelpage://shop?tab=decor&item=food_cocoa")
        )
        assertEquals(
            PeelDeepLink.ShopItemDetail("outfit_scarf_01"),
            DeepLinkParser.parse("peelpage://shop/item/outfit_scarf_01")
        )
        assertEquals(
            PeelDeepLink.ShopItemDetail("Outfit_Scarf"),
            DeepLinkParser.parse("peelpage://shop/ITEM/Outfit_Scarf")
        )
        assertEquals(
            PeelDeepLink.Tab(PeelDockTab.SHELF),
            DeepLinkParser.parse("peelpage://shop?item=pack%2Bspecial")
        )
        assertEquals(
            PeelDeepLink.Tab(PeelDockTab.SHELF),
            DeepLinkParser.parse("peelpage://item/pack+special")
        )
        assertEquals(
            PeelDeepLink.Tab(PeelDockTab.SHELF),
            DeepLinkParser.parse("peelpage://shop/item/tea+set%20deluxe")
        )
        assertEquals(PeelDeepLink.ShopTab("decor"), DeepLinkParser.parse("peelpage://shop?tab=DECOR"))
        assertEquals(PeelDeepLink.ShopTab("stickers"), DeepLinkParser.parse("peelpage://shop?tab=Stickers"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://shop?tab=Sticker%20Packs"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://shop"))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://shop?tab="))
        assertEquals(PeelDeepLink.Tab(PeelDockTab.SHELF), DeepLinkParser.parse("peelpage://shop?category=decor"))
        assertEquals(PeelDeepLink.PaywallWinback, DeepLinkParser.parse("peelpage://paywall?winback=1"))
    }

    @Test
    fun parsesAllSheetAndCottageTargets() {
        assertEquals(PeelDeepLink.QuickCheckIn, DeepLinkParser.parse("peelpage://sheet/checkin"))
        assertEquals(PeelDeepLink.Settings, DeepLinkParser.parse("peelpage://sheet/settings"))
        assertEquals(PeelDeepLink.MoodJar, DeepLinkParser.parse("peelpage://sheet/moodjar"))
        assertEquals(PeelDeepLink.Report, DeepLinkParser.parse("peelpage://sheet/report"))
        assertEquals(PeelDeepLink.Quests, DeepLinkParser.parse("peelpage://sheet/quests"))

        val cottageTargets = listOf(
            "feed",
            "wardrobe",
            "decor",
            "worldmap",
            "event",
            "door",
            "mailbox",
            "friends",
            "profile"
        )
        for (target in cottageTargets) {
            assertEquals(PeelDeepLink.CottageSheet(target), DeepLinkParser.parse("peelpage://sheet/$target"))
            assertEquals(
                PeelDeepLink.CottageSheet(target),
                DeepLinkParser.parse("PEELPAGE://SHEET/${target.uppercase()}")
            )
        }

        assertNull(DeepLinkParser.parse("peelpage://sheet"))
        assertNull(DeepLinkParser.parse("peelpage://sheet/unknown_sheet"))
    }

    @Test
    fun handlesCaseNormalizationWhitespaceAndInvalidOrMalformedUris() {
        assertEquals(PeelDeepLink.Compose, DeepLinkParser.parse("  PEELPAGE://COMPOSE  "))
        assertEquals(PeelDeepLink.Paywall, DeepLinkParser.parse("PeelPage://Paywall"))
        assertEquals(PeelDeepLink.OpenToday, DeepLinkParser.parse("\tpeelpage://TODAY\n"))

        assertNull(DeepLinkParser.parse(null as String?))
        assertNull(DeepLinkParser.parse(""))
        assertNull(DeepLinkParser.parse("   "))
        assertNull(DeepLinkParser.parse("https://peelpage.app/compose"))
        assertNull(DeepLinkParser.parse("http://compose"))
        assertNull(DeepLinkParser.parse("intent://penguin"))
        assertNull(DeepLinkParser.parse("peelpage://unknown_host"))
        assertNull(DeepLinkParser.parse("peelpage://"))
        assertNull(DeepLinkParser.parse("://missing-scheme"))
        assertNull(DeepLinkParser.parse("peelpage://shop?item=unencoded space[bracket]"))
    }
}
