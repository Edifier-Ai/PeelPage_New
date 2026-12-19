package com.peelpage.penguinjournal.core.data.store

enum class PeelDockTab {
    JOURNAL,
    CALENDAR,
    PENGUIN,
    SHELF
}

enum class ShareCardKind {
    WEEK_OUTFIT,
    MOOD_JAR,
    JOURNAL_PAGE
}

data class PeelRootCallbacks(
    val onSwitchTab: (PeelDockTab) -> Unit = {},
    val onOpenEditor: (entryId: String, initialStickerKey: String?, initialPromptTitle: String?) -> Unit = { _, _, _ -> },
    val onOpenTodayCompose: (folderId: String?, initialStickerKey: String?) -> Unit = { _, _ -> },
    val onOpenQuickCheckIn: (pureJarDropOnly: Boolean) -> Unit = {},
    val onOpenPaywall: () -> Unit = {},
    val onOpenLedger: () -> Unit = {},
    val onOpenSettings: () -> Unit = {},
    val onOpenQuests: () -> Unit = {},
    val onOpenShop: (initialTab: String?) -> Unit = {},
    val onOpenShopItem: (itemId: String) -> Unit = {},
    val onRequestShortfallSheet: (shortfall: Int) -> Unit = {},
    val onOpenMoodJar: (monthKey: String?) -> Unit = {},
    val onOpenReport: () -> Unit = {},
    val onOpenCottageSheet: (sheetName: String) -> Unit = {},
    val onOpenShareCard: (kind: ShareCardKind, entryId: String?, monthKey: String?) -> Unit = { _, _, _ -> },
    val onOpenExportSheet: (singleEntryId: String?) -> Unit = {},
    val onOpenReadingMode: (folderId: String?) -> Unit = {},
    val onShowToast: (
        message: String,
        stickerAsset: String?,
        actionLabel: String?,
        onAction: (() -> Unit)?
    ) -> Unit = { _, _, _, _ -> }
)
