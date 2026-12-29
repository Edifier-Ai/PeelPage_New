package com.peelpage.penguinjournal.feature.journal

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.ViewList
import androidx.compose.material.icons.filled.Book
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.CreateNewFolder
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.JournalFolderEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelDockTab
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.EmptyStage
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleIcon
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleStyle
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerGearBadgeIcon
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinAvatar
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.catalog.PromptCatalog
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.policy.PromptPolicy
import com.peelpage.penguinjournal.core.domain.pricing.PaywallPricingPolicy
import com.peelpage.penguinjournal.core.domain.world.WorldAtmosphere
import kotlinx.coroutines.launch
import java.time.LocalDate

@Composable
fun JournalHomeScreen(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode
    val nowMillis = remember(appState.entries.size, appState.jarRecords.size) { System.currentTimeMillis() }
    val todayKey = remember(nowMillis) { DateKeys.day(nowMillis) }

    var selectedFolderId by rememberSaveable { mutableStateOf<String?>(null) }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var isSearchDrawerOpen by rememberSaveable { mutableStateOf(false) }
    var filterPhotoOnly by rememberSaveable { mutableStateOf(false) }
    var filterStickerOnly by rememberSaveable { mutableStateOf(false) }
    var filterMoodId by rememberSaveable { mutableStateOf<String?>(null) }
    var filterTag by rememberSaveable { mutableStateOf<String?>(null) }
    var isTimelineMode by rememberSaveable { mutableStateOf(false) }
    var promptOffset by rememberSaveable { mutableIntStateOf(0) }

    var showNewFolderSheet by remember { mutableStateOf(false) }
    var editingFolder by remember { mutableStateOf<JournalFolderEntity?>(null) }
    var pendingFolderDelete by remember { mutableStateOf<JournalFolderEntity?>(null) }
    var pendingEntryDelete by remember { mutableStateOf<JournalEntryEntity?>(null) }
    var tagEditEntryId by remember { mutableStateOf<String?>(null) }
    var showCloudInfoSheet by remember { mutableStateOf(false) }
    var selectedStampDayKey by remember { mutableStateOf<String?>(null) }

    val selectedFolder = remember(appState.folders, selectedFolderId) {
        appState.folders.firstOrNull { it.id == selectedFolderId }
    }
    val journalEntries = remember(appState.entries, appState.attachmentsByEntry) {
        appState.entries.filter { entry ->
            !entry.isDeletedSoft && entry.hasContent(appState.attachmentsByEntry[entry.id]?.size ?: 0)
        }
    }
    val recordedEntries = remember(appState.recordedEntries) { appState.recordedEntries }
    val standaloneDrops = remember(appState.standaloneJarDrops) { appState.standaloneJarDrops }
    val allTags = remember(journalEntries) {
        journalEntries.flatMap { it.tags }.distinct().sorted()
    }
    val dayEntryCounts = remember(journalEntries) {
        journalEntries.groupingBy { it.entryDateKey }.eachCount()
    }
    val visibleEntries = remember(
        journalEntries,
        appState.attachmentsByEntry,
        selectedFolderId,
        searchQuery,
        filterPhotoOnly,
        filterStickerOnly,
        filterMoodId,
        filterTag
    ) {
        filterJournalEntries(
            entries = journalEntries,
            attachmentsByEntry = appState.attachmentsByEntry,
            folderId = selectedFolderId,
            query = searchQuery,
            photoOnly = filterPhotoOnly,
            stickerOnly = filterStickerOnly,
            moodId = filterMoodId,
            tag = filterTag
        )
    }

    val hasUnclaimedQuests = remember(
        appState.entries,
        appState.jarRecords,
        appState.claimedDailyQuestIdsToday,
        appState.claimedAchievementIds,
        appState.caredPenguinToday
    ) {
        appStore.hasAnyUnclaimedQuestOrAchievement()
    }

    val showQuestBadgeDot = hasUnclaimedQuests && recordedEntries.isNotEmpty()
    val day1Step1Done = recordedEntries.isNotEmpty()
    val day1Step2Done = appState.caredPenguinToday || appState.penguinState.affectionXP > 0
    val day1Step3Done = appState.ledger.any { it.delta < 0 }
    val showDay1Guide = !appState.day1GuideDismissed && !(day1Step1Done && day1Step2Done && day1Step3Done)
    // Android v1 keeps journal entries strictly on-device; do not nudge users to buy Pro for cloud backup.
    val showCloudSyncNudge = false

    val memory = remember(recordedEntries, todayKey, lang) {
        OnThisDayFinder.find(recordedEntries, todayKey, lang)
    }

    val entryActions = remember(appStore, callbacks) {
        EntryContextActions(
            onOpen = { entry -> callbacks.onOpenEditor(entry.id, null, null) },
            onShareCard = { entry -> callbacks.onOpenShareCard(ShareCardKind.JOURNAL_PAGE, entry.id, null) },
            onExportPage = { entry -> callbacks.onOpenExportSheet(entry.id) },
            onEditTags = { entry -> tagEditEntryId = entry.id },
            onMoveFolder = { entry, targetFolderId ->
                scope.launch { appStore.moveEntryToFolder(entry.id, targetFolderId) }
            },
            onDelete = { entry -> pendingEntryDelete = entry }
        )
    }

    val filterState = JournalFilterState(
        query = searchQuery,
        photoOnly = filterPhotoOnly,
        stickerOnly = filterStickerOnly,
        moodId = filterMoodId,
        tag = filterTag
    )

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas)
    ) {
        PaperGrainOverlay(opacity = 0.055f, seed = 71L)

        Column(
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(horizontal = 20.dp)
                .padding(top = 6.dp, bottom = 28.dp)
        ) {
            HomeGreetingHeader(
                fishBalance = appState.fishBalance,
                streakDays = appState.streakDays,
                hasUnclaimedQuests = showQuestBadgeDot,
                nowMillis = nowMillis,
                lang = lang,
                onOpenLedger = callbacks.onOpenLedger,
                onOpenQuests = callbacks.onOpenQuests,
                onOpenSettings = callbacks.onOpenSettings
            )

            CottagePeekBanner(
                appState = appState,
                recordedEntries = recordedEntries,
                standaloneDrops = standaloneDrops,
                nowMillis = nowMillis,
                lang = lang,
                onClick = { shouldOpenFeed ->
                    PeelHaptics.selection(context)
                    callbacks.onSwitchTab(PeelDockTab.PENGUIN)
                    if (shouldOpenFeed) {
                        callbacks.onOpenCottageSheet("feed")
                    }
                }
            )

            if (showDay1Guide) {
                Day1StarterGuideCard(
                    step1Done = day1Step1Done,
                    step2Done = day1Step2Done,
                    step3Done = day1Step3Done,
                    lang = lang,
                    onTapStep1 = { callbacks.onOpenTodayCompose(selectedFolderId, null) },
                    onTapStep2 = { callbacks.onSwitchTab(PeelDockTab.PENGUIN) },
                    onTapStep3 = { callbacks.onSwitchTab(PeelDockTab.SHELF) },
                    onDismiss = { appStore.dismissDay1Guide() }
                )
            }

            if (showCloudSyncNudge) {
                CloudSyncNudgeBanner(
                    recordedCount = recordedEntries.size,
                    lang = lang,
                    onOpenPaywall = {
                        PeelHaptics.soft(context)
                        callbacks.onOpenPaywall()
                    },
                    onDismiss = {
                        PeelHaptics.soft(context)
                        appStore.dismissCloudSyncNudge()
                    }
                )
            }

            TodayInspirationCard(
                appState = appState,
                journalEntries = journalEntries,
                recordedEntries = recordedEntries,
                standaloneDrops = standaloneDrops,
                todayKey = todayKey,
                nowMillis = nowMillis,
                promptOffset = promptOffset,
                lang = lang,
                onShufflePrompt = { promptOffset += 1 },
                onStartPromptEntry = { promptText ->
                    scope.launch {
                        val draft = appStore.createOrReuseTodayDraft(
                            folderId = selectedFolderId,
                            initialPromptTitle = promptText
                        )
                        callbacks.onOpenEditor(draft.id, null, promptText)
                    }
                },
                onTapDay = { dayKey, dayEntries, dayDrops ->
                    val needsDaySheet = dayEntries.size >= 2 ||
                        (dayDrops.isNotEmpty() && dayEntries.isNotEmpty()) ||
                        (dayDrops.isNotEmpty() && dayEntries.isEmpty())
                    when {
                        needsDaySheet -> selectedStampDayKey = dayKey
                        dayEntries.size == 1 -> callbacks.onOpenEditor(dayEntries.first().id, null, null)
                        dayKey == todayKey -> callbacks.onOpenTodayCompose(selectedFolderId, null)
                        else -> callbacks.onSwitchTab(PeelDockTab.CALENDAR)
                    }
                }
            )

            if (memory != null) {
                OnThisDayCard(
                    memory = memory,
                    lang = lang,
                    onOpen = { id -> callbacks.onOpenEditor(id, null, null) }
                )
            }

            NotebookCollectionSection(
                appState = appState,
                journalEntries = journalEntries,
                recordedEntries = recordedEntries,
                visibleEntries = visibleEntries,
                selectedFolder = selectedFolder,
                allTags = allTags,
                dayEntryCounts = dayEntryCounts,
                todayKey = todayKey,
                isTimelineMode = isTimelineMode,
                isSearchDrawerOpen = isSearchDrawerOpen,
                filterState = filterState,
                entryActions = entryActions,
                onSelectFolder = { selectedFolderId = it },
                onCreateFolder = {
                    editingFolder = null
                    showNewFolderSheet = true
                },
                onEditFolder = { folder ->
                    editingFolder = folder
                    showNewFolderSheet = false
                },
                onRequestDeleteFolder = { pendingFolderDelete = it },
                onToggleSearchDrawer = { isSearchDrawerOpen = !isSearchDrawerOpen },
                onToggleTimeline = { isTimelineMode = it },
                onOpenReadingMode = { callbacks.onOpenReadingMode(selectedFolderId) },
                onOpenExport = { callbacks.onOpenExportSheet(null) },
                onOpenCloudSheet = { showCloudInfoSheet = true },
                onComposeInFolder = { callbacks.onOpenTodayCompose(selectedFolderId, null) },
                onUpdateFilters = { next ->
                    searchQuery = next.query
                    filterPhotoOnly = next.photoOnly
                    filterStickerOnly = next.stickerOnly
                    filterMoodId = next.moodId
                    filterTag = next.tag
                }
            )
        }
    }

    if (showNewFolderSheet || editingFolder != null) {
        FolderCustomizationSheet(
            editingFolder = editingFolder,
            lang = lang,
            onSave = { id, name, colorToken, stickerKey ->
                scope.launch {
                    appStore.createOrUpdateFolder(id, name, colorToken, stickerKey)
                    showNewFolderSheet = false
                    editingFolder = null
                }
            },
            onDismiss = {
                showNewFolderSheet = false
                editingFolder = null
            }
        )
    }

    val activeTagEntry = remember(journalEntries, tagEditEntryId) {
        tagEditEntryId?.let { targetId -> journalEntries.firstOrNull { it.id == targetId } }
    }
    if (activeTagEntry != null) {
        TagEditorSheet(
            entry = activeTagEntry,
            allTags = allTags,
            lang = lang,
            onUpdateTags = { nextTags ->
                scope.launch { appStore.updateEntryTags(activeTagEntry.id, nextTags) }
            },
            onDismiss = { tagEditEntryId = null }
        )
    }

    if (showCloudInfoSheet) {
        CloudInfoSheet(
            cloudSyncEnabled = appState.cloudSyncEnabled,
            isPro = appState.isPro,
            lang = lang,
            onUpgrade = callbacks.onOpenPaywall,
            onDismiss = { showCloudInfoSheet = false }
        )
    }

    val stampDay = selectedStampDayKey
    if (stampDay != null) {
        StampDaySheet(
            dateKey = stampDay,
            todayKey = todayKey,
            dayEntries = journalEntries.filter { it.entryDateKey == stampDay },
            dayDrops = standaloneDrops.filter { it.dayKey == stampDay },
            attachmentsByEntry = appState.attachmentsByEntry,
            folders = appState.folders,
            lang = lang,
            actions = entryActions,
            onComposeToday = { callbacks.onOpenTodayCompose(selectedFolderId, null) },
            onViewJar = {
                callbacks.onSwitchTab(PeelDockTab.CALENDAR)
                callbacks.onOpenMoodJar(DateKeys.month(stampDay))
            },
            onDismiss = { selectedStampDayKey = null }
        )
    }

    val entryToDelete = pendingEntryDelete
    if (entryToDelete != null) {
        AlertDialog(
            onDismissRequest = { pendingEntryDelete = null },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("editor.delete", lang), color = colors.ink) },
            text = { Text(L10n.deviceAdaptedText("editor.deleteBody", lang), color = colors.inkSecondary) },
            confirmButton = {
                TextButton(
                    onClick = {
                        val targetId = entryToDelete.id
                        pendingEntryDelete = null
                        scope.launch { appStore.softDeleteEntry(targetId) }
                    }
                ) {
                    Text(L10n.text("common.delete", lang), color = colors.coral, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingEntryDelete = null }) {
                    Text(L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            }
        )
    }

    val folderToDelete = pendingFolderDelete
    if (folderToDelete != null) {
        AlertDialog(
            onDismissRequest = { pendingFolderDelete = null },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("folder.delete", lang), color = colors.ink) },
            text = { Text(L10n.text("folder.deleteBody", lang), color = colors.inkSecondary) },
            confirmButton = {
                TextButton(
                    onClick = {
                        val targetId = folderToDelete.id
                        pendingFolderDelete = null
                        if (selectedFolderId == targetId) selectedFolderId = null
                        scope.launch { appStore.deleteFolder(targetId) }
                    }
                ) {
                    Text(L10n.text("common.delete", lang), color = colors.coral, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingFolderDelete = null }) {
                    Text(L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            }
        )
    }
}

private data class JournalFilterState(
    val query: String = "",
    val photoOnly: Boolean = false,
    val stickerOnly: Boolean = false,
    val moodId: String? = null,
    val tag: String? = null
) {
    val activeCount: Int
        get() {
            var count = 0
            if (query.isNotBlank()) count += 1
            if (photoOnly) count += 1
            if (stickerOnly) count += 1
            if (moodId != null) count += 1
            if (tag != null) count += 1
            return count
        }

    val hasAny: Boolean
        get() = activeCount > 0
}

private fun filterJournalEntries(
    entries: List<JournalEntryEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    folderId: String?,
    query: String,
    photoOnly: Boolean,
    stickerOnly: Boolean,
    moodId: String?,
    tag: String?
): List<JournalEntryEntity> {
    val keyword = query.trim()
    return entries.filter { entry ->
        matchesEntryCriteria(
            entry = entry,
            attachments = attachmentsByEntry[entry.id].orEmpty(),
            folderId = folderId,
            keyword = keyword,
            photoOnly = photoOnly,
            stickerOnly = stickerOnly,
            moodId = moodId,
            tag = tag
        )
    }
}

private fun matchesEntryCriteria(
    entry: JournalEntryEntity,
    attachments: List<JournalAttachmentEntity>,
    folderId: String?,
    keyword: String,
    photoOnly: Boolean,
    stickerOnly: Boolean,
    moodId: String?,
    tag: String?
): Boolean {
    if (folderId != null && entry.folderId != folderId) return false
    if (photoOnly && attachments.isEmpty()) return false
    if (stickerOnly) {
        val hasUnlockedSticker = entry.canvasDocument().items.any {
            it.type == "sticker" && it.isPreviewLocked != true
        }
        if (!hasUnlockedSticker) return false
    }
    if (moodId != null && entry.moodStickerId != moodId) return false
    if (tag != null && !entry.tags.contains(tag)) return false
    if (keyword.isEmpty()) return true

    if (keyword.startsWith("#")) {
        val tagQuery = keyword.drop(1).trim()
        return if (tagQuery.isEmpty()) {
            entry.tags.isNotEmpty()
        } else {
            entry.tags.any { it.contains(tagQuery, ignoreCase = true) }
        }
    }
    return entry.fullSearchableText().contains(keyword, ignoreCase = true)
}

@Composable
private fun HomeGreetingHeader(
    fishBalance: Int,
    streakDays: Int,
    hasUnclaimedQuests: Boolean,
    nowMillis: Long,
    lang: String,
    onOpenLedger: () -> Unit,
    onOpenQuests: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val greetingKey = JournalDateFormatter.greetingKey(nowMillis)
    val streakDesc = L10n.format("home.streakDays", lang, streakDays)
    val settingsDesc = L10n.text("settings.title", lang)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(
            text = L10n.text(greetingKey, lang),
            style = PeelTypography.displayTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        FishChip(amount = fishBalance, onClick = onOpenLedger)

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
                .semantics { contentDescription = streakDesc }
                .clickable {
                    PeelHaptics.selection(context)
                    onOpenQuests()
                }
        ) {
            Box {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier
                        .height(36.dp)
                        .clip(CircleShape)
                        .background(
                            Brush.linearGradient(
                                colors = listOf(colors.cottageGlow.copy(alpha = 0.88f), colors.butterSoft)
                            )
                        )
                        .border(1.dp, colors.fish.copy(alpha = 0.55f), CircleShape)
                        .padding(horizontal = 10.dp)
                ) {
                    StickerImageView(asset = UIStickerAsset.BADGE_STREAK, size = 20.dp)
                    Text(
                        text = L10n.format("home.streak", lang, streakDays),
                        style = PeelTypography.fishDigits,
                        color = colors.ink
                    )
                }
                if (hasUnclaimedQuests) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopEnd)
                            .offset(x = 2.dp, y = (-2).dp)
                            .size(10.dp)
                            .clip(CircleShape)
                            .background(colors.coral)
                            .border(1.6.dp, colors.paperCream, CircleShape)
                    )
                }
            }
        }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(44.dp)
                .semantics { contentDescription = settingsDesc }
                .clickable {
                    PeelHaptics.soft(context)
                    onOpenSettings()
                }
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(36.dp)
                    .shadow(2.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                    .clip(CircleShape)
                    .background(colors.paperCream)
                    .border(1.dp, colors.stitchLine.copy(alpha = 0.75f), CircleShape)
            ) {
                StickerGearBadgeIcon(side = 23.dp, tiltDegrees = -5f)
            }
        }
    }
}

@Composable
private fun CottagePeekBanner(
    appState: PeelAppState,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    nowMillis: Long,
    lang: String,
    onClick: (shouldOpenFeed: Boolean) -> Unit
) {
    val colors = Palette.current
    val tier = appState.fullnessTier
    val progress = appState.levelProgress
    val hunger = appState.effectiveHunger
    val name = appState.penguinDisplayName
    val shouldOpenFeed = tier == PenguinFullnessTier.HUNGRY ||
        tier == PenguinFullnessTier.PECKISH ||
        progress.isCloseToLevelUp

    val pipAnim = when (tier) {
        PenguinFullnessTier.HUNGRY -> PenguinAnimState.HUNGRY_PLEAD
        PenguinFullnessTier.ENERGIZED -> PenguinAnimState.HAPPY_BOUNCE
        PenguinFullnessTier.PECKISH, PenguinFullnessTier.COZY -> PenguinAnimState.WAVING
    }

    val headline = when {
        tier == PenguinFullnessTier.HUNGRY -> L10n.format("home.peek.hungryShort", lang, name)
        progress.isCloseToLevelUp -> L10n.format("home.peek.nearLevelShort", lang, name, progress.level + 1)
        tier == PenguinFullnessTier.PECKISH -> L10n.format("home.peek.peckishShort", lang, name)
        tier == PenguinFullnessTier.ENERGIZED -> L10n.format("home.peek.energizedShort", lang, name)
        else -> L10n.format("home.peek.cozyShort", lang, name)
    }

    val statusText = when {
        tier == PenguinFullnessTier.HUNGRY || tier == PenguinFullnessTier.PECKISH ->
            "${L10n.text("penguin.hunger.short", lang)} $hunger%"
        progress.isCloseToLevelUp ->
            L10n.format("penguin.bond.nearNextTiny", lang, progress.remainingXP)
        tier == PenguinFullnessTier.ENERGIZED ->
            L10n.text("home.peek.energizedMeta", lang)
        else ->
            "${L10n.text("penguin.hunger.short", lang)} $hunger% · ${L10n.format("penguin.level", lang, progress.level)}"
    }

    val latestMoodId = remember(recordedEntries, standaloneDrops) {
        val latestEntry = recordedEntries.maxByOrNull { it.updatedAtEpochMillis }
        val latestDrop = standaloneDrops.maxByOrNull { it.createdAtEpochMillis }
        when {
            latestEntry != null && latestDrop != null ->
                if (latestDrop.createdAtEpochMillis > latestEntry.updatedAtEpochMillis) {
                    latestDrop.stickerId
                } else {
                    latestEntry.moodStickerId
                }
            latestEntry != null -> latestEntry.moodStickerId
            latestDrop != null -> latestDrop.stickerId
            else -> null
        }
    }
    val atmosphere = remember(nowMillis, latestMoodId) {
        WorldAtmosphere.evaluate(nowMillis, latestMoodId)
    }

    val cardFill = if (colors.isDark) Color(0xFF2A2724) else Color(0xFFFDFAF2)
    val haloTint = when (tier) {
        PenguinFullnessTier.HUNGRY -> colors.coral.copy(alpha = 0.16f)
        PenguinFullnessTier.ENERGIZED -> colors.cottageGlow.copy(alpha = if (colors.isDark) 0.22f else 0.46f)
        PenguinFullnessTier.PECKISH, PenguinFullnessTier.COZY ->
            colors.sageSoft.copy(alpha = if (colors.isDark) 0.20f else 0.52f)
    }
    val borderTint = when {
        tier == PenguinFullnessTier.HUNGRY -> colors.coral.copy(alpha = 0.78f)
        colors.isDark -> colors.woodDark.copy(alpha = 0.46f)
        else -> colors.stitchLine.copy(alpha = 0.75f)
    }
    val bannerShape = RoundedCornerShape(22.dp)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(88.dp)
            .shadow(4.dp, bannerShape, ambientColor = colors.shadow.copy(alpha = 0.18f))
            .clip(bannerShape)
            .background(cardFill)
            .border(1.15.dp, borderTint, bannerShape)
            .clickable { onClick(shouldOpenFeed) }
    ) {
        PaperGrainOverlay(opacity = 0.045f, seed = 43L)

        Canvas(
            modifier = Modifier
                .size(84.dp)
                .align(Alignment.CenterStart)
                .offset(y = 6.dp)
        ) {
            drawCircle(brush = Brush.radialGradient(colors = listOf(haloTint, Color.Transparent)))
        }

        CottagePeekNook(
            atmosphere = atmosphere,
            modifier = Modifier.align(Alignment.CenterEnd)
        )

        PenguinAvatar(
            penguinState = appState.penguinState,
            state = pipAnim,
            size = 76.dp,
            animated = true,
            modifier = Modifier
                .align(Alignment.CenterStart)
                .offset(x = 6.dp, y = 4.dp)
        )

        Column(
            verticalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier
                .align(Alignment.CenterStart)
                .padding(start = 84.dp, end = 82.dp)
                .fillMaxWidth()
        ) {
            Text(
                text = headline,
                style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.Bold),
                color = colors.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (tier == PenguinFullnessTier.ENERGIZED && !progress.isCloseToLevelUp) {
                    StationerySparkleIcon(
                        style = StationerySparkleStyle.GOLD,
                        size = 13.5.dp
                    )
                } else {
                    val dotColor = when {
                        tier == PenguinFullnessTier.HUNGRY -> colors.coral
                        progress.isCloseToLevelUp -> colors.lavender
                        tier == PenguinFullnessTier.PECKISH -> colors.fish
                        else -> colors.waxSage
                    }
                    Box(
                        modifier = Modifier
                            .size(7.dp)
                            .clip(CircleShape)
                            .background(dotColor)
                            .border(0.75.dp, colors.woodWalnut.copy(alpha = 0.28f), CircleShape)
                    )
                }
                Text(
                    text = statusText,
                    style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                    color = colors.ink.copy(alpha = 0.80f),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (shouldOpenFeed) {
                    val ctaBg = when {
                        tier == PenguinFullnessTier.HUNGRY -> colors.coral
                        progress.isCloseToLevelUp -> colors.lavenderSoft
                        else -> colors.butterSoft
                    }
                    val ctaFg = if (tier == PenguinFullnessTier.HUNGRY) colors.stickerWhite else colors.ink
                    Box(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(ctaBg)
                            .padding(horizontal = 9.dp, vertical = 3.5.dp)
                    ) {
                        Text(
                            text = L10n.text("home.peek.feedCTA", lang),
                            style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                            color = ctaFg,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Day1StarterGuideCard(
    step1Done: Boolean,
    step2Done: Boolean,
    step3Done: Boolean,
    lang: String,
    onTapStep1: () -> Unit,
    onTapStep2: () -> Unit,
    onTapStep3: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val completedCount = listOf(step1Done, step2Done, step3Done).count { it }
    val steps = listOf(
        Triple(L10n.text("guide.day1.step1", lang), step1Done, onTapStep1),
        Triple(L10n.text("guide.day1.step2", lang), step2Done, onTapStep2),
        Triple(L10n.text("guide.day1.step3", lang), step3Done, onTapStep3)
    )

    DeckledPaperCard(
        seed = 37,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("guide.day1.title", lang),
                    style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.sageSoft)
                        .padding(horizontal = 8.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = "$completedCount/3",
                        style = PeelTypography.fishDigits,
                        color = colors.ink
                    )
                }
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .clickable {
                            PeelHaptics.soft(context, 0.45f)
                            onDismiss()
                        }
                ) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = L10n.text("common.close", lang),
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(16.dp)
                    )
                }
            }

            for ((title, done, action) in steps) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (done) colors.sageSoft.copy(alpha = 0.45f) else colors.canvas.copy(alpha = 0.7f))
                        .border(
                            width = 0.8.dp,
                            color = if (done) colors.waxSage.copy(alpha = 0.45f) else colors.stitchLine.copy(alpha = 0.5f),
                            shape = RoundedCornerShape(12.dp)
                        )
                        .clickable(enabled = !done) {
                            PeelHaptics.selection(context)
                            action()
                        }
                        .padding(horizontal = 12.dp, vertical = 9.dp)
                ) {
                    if (done) {
                        Icon(
                            imageVector = Icons.Default.CheckCircle,
                            contentDescription = null,
                            tint = colors.waxSage,
                            modifier = Modifier.size(18.dp)
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .size(16.dp)
                                .clip(CircleShape)
                                .border(1.5.dp, colors.lavender, CircleShape)
                        )
                    }
                    Text(
                        text = title,
                        style = PeelTypography.body(
                            sizeSp = 13.5f,
                            weight = if (done) FontWeight.Medium else FontWeight.SemiBold
                        ),
                        color = if (done) colors.inkSecondary else colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    if (!done) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                            contentDescription = null,
                            tint = colors.inkSecondary,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TodayInspirationCard(
    appState: PeelAppState,
    journalEntries: List<JournalEntryEntity>,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    todayKey: String,
    nowMillis: Long,
    promptOffset: Int,
    lang: String,
    onShufflePrompt: () -> Unit,
    onStartPromptEntry: (String) -> Unit,
    onTapDay: (String, List<JournalEntryEntity>, List<StickerJarRecordEntity>) -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val todayCount = remember(journalEntries, todayKey) {
        journalEntries.count { it.entryDateKey == todayKey }
    }
    val unlockedPromptKeys = remember(appState.isPro) {
        PromptCatalog.keys.filterIndexed { index, _ ->
            !PromptPolicy.isLocked(index, appState.isPro)
        }.ifEmpty { listOf("prompt.0") }
    }
    val dayOfYear = remember(todayKey) { DateKeys.parse(todayKey)?.dayOfYear ?: LocalDate.now().dayOfYear }
    val currentPromptKey = unlockedPromptKeys[(dayOfYear + promptOffset) % unlockedPromptKeys.size]
    val promptText = L10n.text(currentPromptKey, lang)
    val actionKey = if (todayCount == 0) "home.promptWrite" else "home.promptWriteAnother"

    Box(modifier = Modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 11,
            containerColor = colors.butterSoft.copy(alpha = 0.52f),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 11.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(end = 42.dp)
                ) {
                    Text(
                        text = JournalDateFormatter.todayHeaderDate(nowMillis, lang),
                        style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                        color = colors.inkSecondary,
                        maxLines = 1
                    )
                    if (todayCount > 0) {
                        Box(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(colors.paperCream.copy(alpha = 0.88f))
                                .border(0.9.dp, colors.stitchLine.copy(alpha = 0.65f), CircleShape)
                                .padding(horizontal = 8.dp, vertical = 2.5.dp)
                        ) {
                            Text(
                                text = L10n.format("home.todayBadge", lang, todayCount),
                                style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.Bold),
                                color = colors.inkSecondary,
                                maxLines = 1
                            )
                        }
                    }
                }

                Text(
                    text = L10n.format("home.dailyFishRemaining", lang, appState.dailyJournalFishRemaining),
                    style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(colors.sageSoft.copy(alpha = 0.52f))
                        .border(0.8.dp, colors.waxSage.copy(alpha = 0.6f), RoundedCornerShape(999.dp))
                        .padding(horizontal = 8.dp, vertical = 3.dp)
                )

                RecentDaysMoodStrip(
                    journalEntries = journalEntries,
                    recordedEntries = recordedEntries,
                    standaloneDrops = standaloneDrops,
                    todayKey = todayKey,
                    lang = lang,
                    onTapDay = onTapDay
                )

                Canvas(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(1.dp)
                ) {
                    drawLine(
                        color = colors.stitchLine.copy(alpha = 0.55f),
                        start = Offset(0f, 0.5f),
                        end = Offset(size.width, 0.5f),
                        strokeWidth = 1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier
                            .weight(1f)
                            .defaultMinSize(minHeight = 38.dp)
                            .clickable {
                                PeelHaptics.soft(context, 0.55f)
                                onStartPromptEntry(promptText)
                            }
                    ) {
                        StationerySparkleIcon(
                            style = StationerySparkleStyle.LAVENDER,
                            size = 15.dp
                        )
                        Text(
                            text = promptText,
                            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                            color = colors.ink,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(2.dp),
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(colors.lavenderSoft.copy(alpha = if (colors.isDark) 0.65f else 0.92f))
                                .border(1.dp, colors.lavender.copy(alpha = 0.58f), CircleShape)
                                .padding(horizontal = 10.dp, vertical = 5.dp)
                        ) {
                            Text(
                                text = L10n.text(actionKey, lang),
                                style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Bold),
                                color = colors.ink
                            )
                            Icon(
                                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                                contentDescription = null,
                                tint = colors.ink,
                                modifier = Modifier.size(13.dp)
                            )
                        }
                    }

                    if (unlockedPromptKeys.size > 1) {
                        val shuffleDesc = L10n.text("home.promptShuffle", lang)
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(36.dp)
                                .semantics { contentDescription = shuffleDesc }
                                .clickable {
                                    PeelHaptics.selection(context)
                                    onShufflePrompt()
                                }
                        ) {
                            Box(
                                contentAlignment = Alignment.Center,
                                modifier = Modifier
                                    .size(28.dp)
                                    .clip(CircleShape)
                                    .background(colors.paperCream.copy(alpha = 0.85f))
                                    .border(0.9.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                            ) {
                                Icon(
                                    imageVector = Icons.Default.Refresh,
                                    contentDescription = null,
                                    tint = colors.inkSecondary,
                                    modifier = Modifier.size(14.dp)
                                )
                            }
                        }
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 82.dp,
            height = 20.dp,
            rotationDegrees = 34f,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 10.dp, y = 8.dp)
        )
    }
}

@Composable
private fun RecentDaysMoodStrip(
    journalEntries: List<JournalEntryEntity>,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    todayKey: String,
    lang: String,
    onTapDay: (String, List<JournalEntryEntity>, List<StickerJarRecordEntity>) -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val dayKeys = remember(todayKey) {
        (6 downTo 0).mapNotNull { delta -> DateKeys.addingDays(todayKey, -delta) }
    }
    val tilts = remember { listOf(-3.0f, 2.5f, -2.2f, 3.0f, -2.5f, 2.0f, 0.0f) }

    Row(
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        dayKeys.forEachIndexed { index, key ->
            val dayEntries = journalEntries.filter { it.entryDateKey == key }
            val latestRecorded = recordedEntries.filter { it.entryDateKey == key }.maxByOrNull { it.updatedAtEpochMillis }
            val dayDrops = standaloneDrops.filter { it.dayKey == key }
            val latestDrop = dayDrops.maxByOrNull { it.createdAtEpochMillis }
            val resolvedMoodId = when {
                latestRecorded != null && latestDrop != null ->
                    if (latestDrop.createdAtEpochMillis > latestRecorded.updatedAtEpochMillis) {
                        latestDrop.stickerId
                    } else {
                        latestRecorded.moodStickerId
                    }
                latestRecorded != null -> latestRecorded.moodStickerId
                latestDrop != null -> latestDrop.stickerId
                else -> null
            }
            val isToday = key == todayKey
            val dayCount = dayEntries.size
            val tilt = tilts[index % tilts.size]
            val a11yState = when {
                dayCount >= 2 -> L10n.format("home.dayEntriesCount", lang, dayCount)
                resolvedMoodId != null -> L10n.text("home.dayRecorded", lang)
                else -> L10n.text("home.dayEmpty", lang)
            }

            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(3.dp),
                modifier = Modifier
                    .weight(1f)
                    .defaultMinSize(minHeight = 58.dp)
                    .semantics { contentDescription = "$key $a11yState" }
                    .clickable {
                        PeelHaptics.selection(context)
                        onTapDay(key, dayEntries, dayDrops)
                    }
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.size(width = 24.dp, height = 18.dp)
                ) {
                    if (isToday) {
                        Canvas(
                            modifier = Modifier
                                .matchParentSize()
                                .graphicsLayer { rotationZ = -8f }
                        ) {
                            drawOval(color = colors.coral.copy(alpha = 0.32f))
                        }
                    }
                    Text(
                        text = JournalDateFormatter.narrowWeekday(key, lang),
                        style = PeelTypography.body(
                            sizeSp = 12f,
                            weight = if (isToday) FontWeight.Bold else FontWeight.SemiBold
                        ),
                        color = if (isToday) colors.ink else colors.inkSecondary
                    )
                }

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.size(40.dp)
                ) {
                    if (resolvedMoodId != null) {
                        StickerArtwork(
                            assetKey = resolvedMoodId,
                            size = 34.dp,
                            modifier = Modifier.graphicsLayer { rotationZ = tilt }
                        )
                    } else {
                        EmptyMoodDayCircle(dayLabel = JournalDateFormatter.dayNumber(key))
                    }

                    if (isToday) {
                        HandDrawnCoralCircle(size = 40.dp)
                    }

                    if (dayCount >= 2) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .offset(x = 3.dp, y = 2.dp)
                                .defaultMinSize(minWidth = 16.dp, minHeight = 16.dp)
                                .clip(CircleShape)
                                .background(colors.paperCream)
                                .border(
                                    width = 1.1.dp,
                                    color = if (isToday) colors.coral else colors.stitchLine.copy(alpha = 0.85f),
                                    shape = CircleShape
                                )
                                .padding(horizontal = 4.dp)
                        ) {
                            Text(
                                text = dayCount.toString(),
                                style = PeelTypography.caption(sizeSp = 10f, weight = FontWeight.Bold),
                                color = colors.ink
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun EmptyMoodDayCircle(dayLabel: String) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier.size(30.dp)
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            drawCircle(color = colors.paperCream.copy(alpha = 0.65f))
            drawCircle(
                color = colors.stitchLine.copy(alpha = 0.65f),
                style = androidx.compose.ui.graphics.drawscope.Stroke(
                    width = 1.1.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.5.dp.toPx(), 3.dp.toPx()))
                )
            )
        }
        Text(
            text = dayLabel,
            style = PeelTypography.caption(sizeSp = 11.5f, weight = FontWeight.Medium),
            color = colors.inkTertiary
        )
    }
}

@Composable
private fun NotebookCollectionSection(
    appState: PeelAppState,
    journalEntries: List<JournalEntryEntity>,
    recordedEntries: List<JournalEntryEntity>,
    visibleEntries: List<JournalEntryEntity>,
    selectedFolder: JournalFolderEntity?,
    allTags: List<String>,
    dayEntryCounts: Map<String, Int>,
    todayKey: String,
    isTimelineMode: Boolean,
    isSearchDrawerOpen: Boolean,
    filterState: JournalFilterState,
    entryActions: EntryContextActions,
    onSelectFolder: (String?) -> Unit,
    onCreateFolder: () -> Unit,
    onEditFolder: (JournalFolderEntity) -> Unit,
    onRequestDeleteFolder: (JournalFolderEntity) -> Unit,
    onToggleSearchDrawer: () -> Unit,
    onToggleTimeline: (Boolean) -> Unit,
    onOpenReadingMode: () -> Unit,
    onOpenExport: () -> Unit,
    onOpenCloudSheet: () -> Unit,
    onComposeInFolder: () -> Unit,
    onUpdateFilters: (JournalFilterState) -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CollectionHeaderBar(
            folders = appState.folders,
            selectedFolder = selectedFolder,
            hasAnyEntries = journalEntries.isNotEmpty(),
            hasRecordedEntries = recordedEntries.isNotEmpty(),
            isTimelineMode = isTimelineMode,
            isSearchDrawerOpen = isSearchDrawerOpen,
            activeFilterCount = filterState.activeCount,
            lang = lang,
            onSelectFolder = onSelectFolder,
            onCreateFolder = onCreateFolder,
            onEditFolder = onEditFolder,
            onRequestDeleteFolder = onRequestDeleteFolder,
            onToggleSearchDrawer = onToggleSearchDrawer,
            onToggleTimeline = onToggleTimeline,
            onOpenReadingMode = onOpenReadingMode,
            onOpenExport = onOpenExport
        )

        if (selectedFolder != null) {
            SelectedFolderStatusStrip(
                folder = selectedFolder,
                recordedEntries = recordedEntries,
                attachmentsByEntry = appState.attachmentsByEntry,
                lang = lang,
                onEdit = { onEditFolder(selectedFolder) },
                onClearFolder = { onSelectFolder(null) }
            )
        }

        AnimatedVisibility(visible = isSearchDrawerOpen) {
            SearchAndFilterDrawer(
                filterState = filterState,
                allTags = allTags,
                cloudSyncEnabled = appState.cloudSyncEnabled,
                lang = lang,
                onOpenCloudSheet = onOpenCloudSheet,
                onUpdateFilters = onUpdateFilters
            )
        }

        if (!isSearchDrawerOpen && filterState.hasAny) {
            ActiveFilterSummaryRow(
                filterState = filterState,
                lang = lang,
                onUpdateFilters = onUpdateFilters
            )
        }

        when {
            visibleEntries.isEmpty() && filterState.hasAny -> {
                Column(
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.padding(vertical = 8.dp)
                ) {
                    Text(
                        text = L10n.text("home.noResults", lang),
                        style = PeelTypography.body(sizeSp = 15.5f),
                        color = colors.inkSecondary
                    )
                    StitchedPillButton(
                        text = L10n.text("journal.filter.clear", lang),
                        onClick = { onUpdateFilters(JournalFilterState()) },
                        role = StitchedPillRole.CREAM,
                        compact = true
                    )
                }
            }
            visibleEntries.isEmpty() -> {
                EmptyStage(
                    stickerKey = UIStickerAsset.EMPTY_JOURNAL.key,
                    title = L10n.text(if (selectedFolder == null) "home.empty.title" else "home.folderEmpty", lang),
                    body = if (selectedFolder == null) L10n.text("home.empty.body", lang) else null,
                    actionTitle = L10n.text(
                        if (selectedFolder == null) "home.empty.writeFirst" else "home.newEntry",
                        lang
                    ),
                    onAction = onComposeInFolder
                )
            }
            isTimelineMode -> {
                JournalTimelineList(
                    entries = visibleEntries,
                    attachmentsByEntry = appState.attachmentsByEntry,
                    folders = appState.folders,
                    lang = lang,
                    actions = entryActions
                )
            }
            else -> {
                PolaroidCardsResponsiveGrid(
                    entries = visibleEntries,
                    attachmentsByEntry = appState.attachmentsByEntry,
                    folders = appState.folders,
                    dayEntryCounts = dayEntryCounts,
                    todayKey = todayKey,
                    lang = lang,
                    actions = entryActions
                )
            }
        }
    }
}

@Composable
private fun CollectionHeaderBar(
    folders: List<JournalFolderEntity>,
    selectedFolder: JournalFolderEntity?,
    hasAnyEntries: Boolean,
    hasRecordedEntries: Boolean,
    isTimelineMode: Boolean,
    isSearchDrawerOpen: Boolean,
    activeFilterCount: Int,
    lang: String,
    onSelectFolder: (String?) -> Unit,
    onCreateFolder: () -> Unit,
    onEditFolder: (JournalFolderEntity) -> Unit,
    onRequestDeleteFolder: (JournalFolderEntity) -> Unit,
    onToggleSearchDrawer: () -> Unit,
    onToggleTimeline: (Boolean) -> Unit,
    onOpenReadingMode: () -> Unit,
    onOpenExport: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var showFolderMenu by remember { mutableStateOf(false) }
    var showMoreMenu by remember { mutableStateOf(false) }
    val notebookTitle = selectedFolder?.name ?: L10n.text("home.myJournal", lang)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Box(modifier = Modifier.weight(1f)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .defaultMinSize(minHeight = 44.dp)
                    .clickable {
                        PeelHaptics.selection(context)
                        showFolderMenu = true
                    }
            ) {
                if (selectedFolder != null) {
                    StickerArtwork(
                        assetKey = NotebookCoverPalette.resolvedBadgeKey(selectedFolder.stickerAssetKey),
                        size = 22.dp
                    )
                }
                Text(
                    text = notebookTitle,
                    style = PeelTypography.handwritten(sizeSp = 25f, fallbackWeight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Icon(
                    imageVector = Icons.Default.KeyboardArrowDown,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(18.dp)
                )
            }

            DropdownMenu(
                expanded = showFolderMenu,
                onDismissRequest = { showFolderMenu = false },
                containerColor = colors.paperCream
            ) {
                DropdownMenuItem(
                    text = { Text(L10n.text("home.all", lang), color = colors.ink) },
                    trailingIcon = if (selectedFolder == null) {
                        { Icon(Icons.Default.Check, contentDescription = null, tint = colors.waxSage) }
                    } else null,
                    onClick = {
                        showFolderMenu = false
                        onSelectFolder(null)
                    }
                )
                for (folder in folders) {
                    val isSelected = selectedFolder?.id == folder.id
                    DropdownMenuItem(
                        text = { Text(folder.name, color = colors.ink) },
                        leadingIcon = { Icon(Icons.Default.Book, contentDescription = null, tint = colors.inkSecondary) },
                        trailingIcon = if (isSelected) {
                            { Icon(Icons.Default.Check, contentDescription = null, tint = colors.waxSage) }
                        } else null,
                        onClick = {
                            showFolderMenu = false
                            onSelectFolder(folder.id)
                        }
                    )
                }
                HorizontalDivider(color = colors.line)
                DropdownMenuItem(
                    text = { Text(L10n.text("home.newFolder", lang), color = colors.ink) },
                    leadingIcon = { Icon(Icons.Default.CreateNewFolder, contentDescription = null, tint = colors.ink) },
                    onClick = {
                        showFolderMenu = false
                        onCreateFolder()
                    }
                )
                if (selectedFolder != null) {
                    DropdownMenuItem(
                        text = { Text(L10n.text("journal.folder.edit", lang), color = colors.ink) },
                        leadingIcon = { Icon(Icons.Default.Edit, contentDescription = null, tint = colors.ink) },
                        onClick = {
                            showFolderMenu = false
                            onEditFolder(selectedFolder)
                        }
                    )
                    DropdownMenuItem(
                        text = { Text(L10n.text("folder.delete", lang), color = colors.coral) },
                        leadingIcon = { Icon(Icons.Default.DeleteOutline, contentDescription = null, tint = colors.coral) },
                        onClick = {
                            showFolderMenu = false
                            onRequestDeleteFolder(selectedFolder)
                        }
                    )
                }
            }
        }

        if (hasAnyEntries || isSearchDrawerOpen || activeFilterCount > 0) {
            SearchFilterToggleButton(
                isExpanded = isSearchDrawerOpen,
                activeCount = activeFilterCount,
                lang = lang,
                onClick = {
                    PeelHaptics.selection(context)
                    onToggleSearchDrawer()
                }
            )
        }

        if (hasAnyEntries) {
            ViewModeCapsuleToggle(
                isTimelineMode = isTimelineMode,
                lang = lang,
                onToggle = {
                    PeelHaptics.selection(context)
                    onToggleTimeline(it)
                }
            )
        }

        Box {
            val moreDesc = L10n.text("editor.more", lang)
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(width = 38.dp, height = 44.dp)
                    .semantics { contentDescription = moreDesc }
                    .clickable {
                        PeelHaptics.selection(context)
                        showMoreMenu = true
                    }
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(colors.paperCream)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), CircleShape)
                ) {
                    Icon(
                        imageVector = Icons.Default.MoreHoriz,
                        contentDescription = null,
                        tint = colors.ink,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            DropdownMenu(
                expanded = showMoreMenu,
                onDismissRequest = { showMoreMenu = false },
                containerColor = colors.paperCream
            ) {
                if (hasRecordedEntries) {
                    DropdownMenuItem(
                        text = { Text(L10n.text("home.action.readingMode", lang), color = colors.ink) },
                        leadingIcon = { Icon(Icons.AutoMirrored.Filled.MenuBook, contentDescription = null, tint = colors.ink) },
                        onClick = {
                            showMoreMenu = false
                            onOpenReadingMode()
                        }
                    )
                    DropdownMenuItem(
                        text = { Text(L10n.text("home.action.export", lang), color = colors.ink) },
                        leadingIcon = { Icon(Icons.Default.IosShare, contentDescription = null, tint = colors.ink) },
                        onClick = {
                            showMoreMenu = false
                            onOpenExport()
                        }
                    )
                    HorizontalDivider(color = colors.line)
                }
                DropdownMenuItem(
                    text = { Text(L10n.text("home.newFolder", lang), color = colors.ink) },
                    leadingIcon = { Icon(Icons.Default.CreateNewFolder, contentDescription = null, tint = colors.ink) },
                    onClick = {
                        showMoreMenu = false
                        onCreateFolder()
                    }
                )
                if (selectedFolder != null) {
                    DropdownMenuItem(
                        text = { Text(L10n.text("journal.folder.edit", lang), color = colors.ink) },
                        leadingIcon = { Icon(Icons.Default.Edit, contentDescription = null, tint = colors.ink) },
                        onClick = {
                            showMoreMenu = false
                            onEditFolder(selectedFolder)
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun SearchFilterToggleButton(
    isExpanded: Boolean,
    activeCount: Int,
    lang: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val fill = when {
        isExpanded -> colors.lavenderSoft
        activeCount > 0 -> colors.butterSoft
        else -> colors.paperCream
    }
    val borderColor = when {
        isExpanded -> colors.lavender.copy(alpha = 0.75f)
        activeCount > 0 -> colors.coral.copy(alpha = 0.65f)
        else -> colors.stitchLine.copy(alpha = 0.65f)
    }
    val desc = L10n.text("journal.filter.toggle", lang)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(width = 38.dp, height = 44.dp)
            .semantics { contentDescription = desc }
            .clickable(onClick = onClick)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(34.dp)
                .clip(CircleShape)
                .background(fill)
                .border(1.dp, borderColor, CircleShape)
        ) {
            Icon(
                imageVector = Icons.Default.Search,
                contentDescription = null,
                tint = colors.ink,
                modifier = Modifier.size(16.dp)
            )
        }
        if (activeCount > 0) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = 2.dp, y = 1.dp)
                    .defaultMinSize(minWidth = 16.dp, minHeight = 16.dp)
                    .clip(CircleShape)
                    .background(colors.coral)
                    .border(1.5.dp, colors.canvas, CircleShape)
                    .padding(horizontal = 4.dp)
            ) {
                Text(
                    text = activeCount.toString(),
                    style = PeelTypography.caption(sizeSp = 10f, weight = FontWeight.Bold),
                    color = colors.stickerWhite
                )
            }
        }
    }
}

@Composable
private fun ViewModeCapsuleToggle(
    isTimelineMode: Boolean,
    lang: String,
    onToggle: (Boolean) -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier
            .height(34.dp)
            .clip(CircleShape)
            .background(colors.elevated)
            .border(0.8.dp, colors.line.copy(alpha = 0.8f), CircleShape)
            .padding(horizontal = 3.dp)
    ) {
        val pagesDesc = L10n.text("home.pagesTab", lang)
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(width = 31.dp, height = 28.dp)
                .clip(CircleShape)
                .background(if (!isTimelineMode) colors.paperCream else Color.Transparent)
                .then(
                    if (!isTimelineMode) {
                        Modifier.border(0.8.dp, colors.stitchLine.copy(alpha = 0.5f), CircleShape)
                    } else {
                        Modifier
                    }
                )
                .semantics { contentDescription = pagesDesc }
                .clickable { if (isTimelineMode) onToggle(false) }
        ) {
            Icon(
                imageVector = Icons.Default.GridView,
                contentDescription = null,
                tint = if (!isTimelineMode) colors.ink else colors.inkSecondary,
                modifier = Modifier.size(15.dp)
            )
        }

        val timelineDesc = L10n.text("journal.view.timeline", lang)
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(width = 31.dp, height = 28.dp)
                .clip(CircleShape)
                .background(if (isTimelineMode) colors.paperCream else Color.Transparent)
                .then(
                    if (isTimelineMode) {
                        Modifier.border(0.8.dp, colors.stitchLine.copy(alpha = 0.5f), CircleShape)
                    } else {
                        Modifier
                    }
                )
                .semantics { contentDescription = timelineDesc }
                .clickable { if (!isTimelineMode) onToggle(true) }
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.ViewList,
                contentDescription = null,
                tint = if (isTimelineMode) colors.ink else colors.inkSecondary,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun SelectedFolderStatusStrip(
    folder: JournalFolderEntity,
    recordedEntries: List<JournalEntryEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    lang: String,
    onEdit: () -> Unit,
    onClearFolder: () -> Unit
) {
    val colors = Palette.current
    val folderRecorded = remember(recordedEntries, folder.id) {
        recordedEntries.filter { it.folderId == folder.id }
    }
    val photoCount = remember(folderRecorded, attachmentsByEntry) {
        folderRecorded.sumOf { attachmentsByEntry[it.id]?.size ?: 0 }
    }
    val coverBg = colors.byTokenName(NotebookCoverPalette.colorTokenName(folder.colorToken)).copy(alpha = 0.45f)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .height(36.dp)
            .clip(CircleShape)
            .background(coverBg)
            .border(0.85.dp, colors.stitchLine.copy(alpha = 0.45f), CircleShape)
            .padding(start = 12.dp, end = 6.dp)
    ) {
        Text(
            text = L10n.format("journal.folder.stats", lang, folderRecorded.size, photoCount),
            style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.Medium),
            color = colors.inkSecondary,
            maxLines = 1,
            modifier = Modifier.weight(1f)
        )
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(34.dp)
                .clickable(onClick = onEdit)
        ) {
            Icon(
                imageVector = Icons.Default.Edit,
                contentDescription = L10n.text("journal.folder.edit", lang),
                tint = colors.inkSecondary,
                modifier = Modifier.size(15.dp)
            )
        }
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(34.dp)
                .clickable(onClick = onClearFolder)
        ) {
            Icon(
                imageVector = Icons.Default.Cancel,
                contentDescription = L10n.text("home.all", lang),
                tint = colors.inkSecondary,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SearchAndFilterDrawer(
    filterState: JournalFilterState,
    allTags: List<String>,
    cloudSyncEnabled: Boolean,
    lang: String,
    onOpenCloudSheet: () -> Unit,
    onUpdateFilters: (JournalFilterState) -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var showMoodMenu by remember { mutableStateOf(false) }
    var showTagMenu by remember { mutableStateOf(false) }

    DeckledPaperCard(
        seed = 29,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
                    .clip(CircleShape)
                    .background(colors.canvas.copy(alpha = 0.88f))
                    .border(0.9.dp, colors.stitchLine.copy(alpha = 0.55f), CircleShape)
                    .padding(start = 14.dp, end = 8.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.Search,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(17.dp)
                )
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier.weight(1f)
                ) {
                    if (filterState.query.isEmpty()) {
                        Text(
                            text = L10n.text("home.searchPages", lang),
                            style = PeelTypography.body(sizeSp = 15f),
                            color = colors.inkTertiary
                        )
                    }
                    BasicTextField(
                        value = filterState.query,
                        onValueChange = { onUpdateFilters(filterState.copy(query = it)) },
                        singleLine = true,
                        textStyle = PeelTypography.body(sizeSp = 15f).copy(color = colors.ink),
                        cursorBrush = SolidColor(colors.lavender),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                if (filterState.query.isNotEmpty()) {
                    Icon(
                        imageVector = Icons.Default.Cancel,
                        contentDescription = L10n.text("common.clear", lang),
                        tint = colors.inkSecondary,
                        modifier = Modifier
                            .size(28.dp)
                            .clickable {
                                PeelHaptics.selection(context)
                                onUpdateFilters(filterState.copy(query = ""))
                            }
                            .padding(4.dp)
                    )
                }
            }

            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                FilterChipPill(
                    title = L10n.text("journal.filter.photo", lang),
                    active = filterState.photoOnly,
                    activeFill = colors.sageSoft,
                    onClick = { onUpdateFilters(filterState.copy(photoOnly = !filterState.photoOnly)) }
                )

                FilterChipPill(
                    title = L10n.text("journal.filter.sticker", lang),
                    active = filterState.stickerOnly,
                    activeFill = colors.butterSoft,
                    onClick = { onUpdateFilters(filterState.copy(stickerOnly = !filterState.stickerOnly)) }
                )

                Box {
                    val moodLabel = filterState.moodId?.let { L10n.text(MoodCatalog.titleKey(it), lang) }
                        ?: L10n.text("journal.filter.mood", lang)
                    FilterChipPill(
                        title = moodLabel,
                        active = filterState.moodId != null,
                        activeFill = colors.glacierSoft,
                        onClick = { showMoodMenu = true }
                    )
                    DropdownMenu(
                        expanded = showMoodMenu,
                        onDismissRequest = { showMoodMenu = false },
                        containerColor = colors.paperCream
                    ) {
                        DropdownMenuItem(
                            text = { Text(L10n.text("journal.filter.all", lang), color = colors.ink) },
                            onClick = {
                                showMoodMenu = false
                                onUpdateFilters(filterState.copy(moodId = null))
                            }
                        )
                        for (mood in MoodCatalog.all) {
                            DropdownMenuItem(
                                text = { Text(L10n.text(mood.titleKey, lang), color = colors.ink) },
                                leadingIcon = { StickerArtwork(assetKey = mood.stickerId, size = 22.dp) },
                                onClick = {
                                    showMoodMenu = false
                                    onUpdateFilters(filterState.copy(moodId = mood.stickerId))
                                }
                            )
                        }
                    }
                }

                if (allTags.isNotEmpty() || filterState.tag != null) {
                    Box {
                        val tagLabel = filterState.tag?.let { "#$it" } ?: L10n.text("journal.filter.tag", lang)
                        FilterChipPill(
                            title = tagLabel,
                            active = filterState.tag != null,
                            activeFill = colors.lavenderSoft,
                            onClick = { showTagMenu = true }
                        )
                        DropdownMenu(
                            expanded = showTagMenu,
                            onDismissRequest = { showTagMenu = false },
                            containerColor = colors.paperCream
                        ) {
                            DropdownMenuItem(
                                text = { Text(L10n.text("journal.filter.all", lang), color = colors.ink) },
                                onClick = {
                                    showTagMenu = false
                                    onUpdateFilters(filterState.copy(tag = null))
                                }
                            )
                            for (t in allTags) {
                                DropdownMenuItem(
                                    text = { Text("#$t", color = colors.ink) },
                                    onClick = {
                                        showTagMenu = false
                                        onUpdateFilters(filterState.copy(tag = t))
                                    }
                                )
                            }
                        }
                    }
                }

                val cloudText = if (cloudSyncEnabled) {
                    L10n.text("cloud.synced", lang)
                } else {
                    L10n.deviceAdaptedText("cloud.local", lang)
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier
                        .height(34.dp)
                        .clip(CircleShape)
                        .background(colors.canvas.copy(alpha = 0.78f))
                        .border(0.9.dp, colors.stitchLine.copy(alpha = 0.5f), CircleShape)
                        .clickable {
                            PeelHaptics.selection(context)
                            onOpenCloudSheet()
                        }
                        .padding(horizontal = 10.dp)
                ) {
                    StickerImageView(
                        asset = if (cloudSyncEnabled) {
                            UIStickerAsset.BADGE_CLOUD_SYNCED
                        } else {
                            UIStickerAsset.BADGE_CLOUD_LOCKED
                        },
                        size = 18.dp
                    )
                    Text(
                        text = cloudText,
                        style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Medium),
                        color = colors.inkSecondary,
                        maxLines = 1
                    )
                }

                if (filterState.hasAny) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier
                            .height(34.dp)
                            .clip(CircleShape)
                            .background(colors.coral.copy(alpha = 0.12f))
                            .border(0.9.dp, colors.coral.copy(alpha = 0.45f), CircleShape)
                            .clickable {
                                PeelHaptics.selection(context)
                                onUpdateFilters(JournalFilterState())
                            }
                            .padding(horizontal = 10.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Default.Cancel,
                            contentDescription = null,
                            tint = colors.coral,
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = L10n.text("journal.filter.clear", lang),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                            color = colors.coral,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun FilterChipPill(
    title: String,
    active: Boolean,
    activeFill: Color,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .height(34.dp)
            .clip(CircleShape)
            .background(if (active) activeFill else colors.canvas.copy(alpha = 0.78f))
            .border(
                width = 0.9.dp,
                color = if (active) colors.woodDark.copy(alpha = 0.35f) else colors.stitchLine.copy(alpha = 0.55f),
                shape = CircleShape
            )
            .clickable {
                PeelHaptics.selection(context)
                onClick()
            }
            .padding(horizontal = 12.dp)
    ) {
        Text(
            text = title,
            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
            color = if (active) colors.ink else colors.inkSecondary,
            maxLines = 1
        )
    }
}

@Composable
private fun ActiveFilterSummaryRow(
    filterState: JournalFilterState,
    lang: String,
    onUpdateFilters: (JournalFilterState) -> Unit
) {
    val colors = Palette.current
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
    ) {
        if (filterState.query.isNotBlank()) {
            SummaryDismissChip(
                title = filterState.query.trim(),
                fill = colors.butterSoft,
                onRemove = { onUpdateFilters(filterState.copy(query = "")) }
            )
        }
        if (filterState.photoOnly) {
            SummaryDismissChip(
                title = L10n.text("journal.filter.photo", lang),
                fill = colors.sageSoft,
                onRemove = { onUpdateFilters(filterState.copy(photoOnly = false)) }
            )
        }
        if (filterState.stickerOnly) {
            SummaryDismissChip(
                title = L10n.text("journal.filter.sticker", lang),
                fill = colors.butterSoft,
                onRemove = { onUpdateFilters(filterState.copy(stickerOnly = false)) }
            )
        }
        val activeMood = filterState.moodId
        if (activeMood != null) {
            SummaryDismissChip(
                title = L10n.text(MoodCatalog.titleKey(activeMood), lang),
                fill = colors.glacierSoft,
                stickerKey = activeMood,
                onRemove = { onUpdateFilters(filterState.copy(moodId = null)) }
            )
        }
        val activeTag = filterState.tag
        if (activeTag != null) {
            SummaryDismissChip(
                title = "#$activeTag",
                fill = colors.lavenderSoft,
                onRemove = { onUpdateFilters(filterState.copy(tag = null)) }
            )
        }
        if (filterState.activeCount > 1) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .height(32.dp)
                    .clip(CircleShape)
                    .background(colors.paperCream)
                    .border(0.9.dp, colors.coral.copy(alpha = 0.45f), CircleShape)
                    .clickable { onUpdateFilters(JournalFilterState()) }
                    .padding(horizontal = 10.dp)
            ) {
                Text(
                    text = L10n.text("journal.filter.clear", lang),
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                    color = colors.coral
                )
            }
        }
    }
}

@Composable
private fun SummaryDismissChip(
    title: String,
    fill: Color,
    stickerKey: String? = null,
    onRemove: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        modifier = Modifier
            .height(32.dp)
            .clip(CircleShape)
            .background(fill)
            .border(0.9.dp, colors.woodDark.copy(alpha = 0.32f), CircleShape)
            .clickable {
                PeelHaptics.selection(context)
                onRemove()
            }
            .padding(horizontal = 10.dp)
    ) {
        if (!stickerKey.isNullOrBlank()) {
            StickerArtwork(assetKey = stickerKey, size = 18.dp)
        }
        Text(
            text = title,
            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
            color = colors.ink,
            maxLines = 1
        )
        Icon(
            imageVector = Icons.Default.Cancel,
            contentDescription = null,
            tint = colors.inkSecondary,
            modifier = Modifier.size(14.dp)
        )
    }
}

@Composable
private fun PolaroidCardsResponsiveGrid(
    entries: List<JournalEntryEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    folders: List<JournalFolderEntity>,
    dayEntryCounts: Map<String, Int>,
    todayKey: String,
    lang: String,
    actions: EntryContextActions
) {
    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
        val isTwoColumn = maxWidth >= 640.dp
        if (isTwoColumn) {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                for (pair in entries.chunked(2)) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(16.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        for (entry in pair) {
                            PolaroidEntryCard(
                                entry = entry,
                                attachments = attachmentsByEntry[entry.id].orEmpty(),
                                folders = folders,
                                todayKey = todayKey,
                                sameDayCount = dayEntryCounts[entry.entryDateKey] ?: 1,
                                lang = lang,
                                actions = actions,
                                modifier = Modifier.weight(1f)
                            )
                        }
                        if (pair.size == 1) {
                            Spacer(modifier = Modifier.weight(1f))
                        }
                    }
                }
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                for (entry in entries) {
                    PolaroidEntryCard(
                        entry = entry,
                        attachments = attachmentsByEntry[entry.id].orEmpty(),
                        folders = folders,
                        todayKey = todayKey,
                        sameDayCount = dayEntryCounts[entry.entryDateKey] ?: 1,
                        lang = lang,
                        actions = actions
                    )
                }
            }
        }
    }
}

@Composable
private fun CloudSyncNudgeBanner(
    recordedCount: Int,
    lang: String,
    onOpenPaywall: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    DeckledPaperCard(
        seed = 59,
        contentPadding = PaddingValues(start = 12.dp, top = 10.dp, end = 10.dp, bottom = 10.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            StickerArtwork(assetKey = "stk_ui_cloud_sync", size = 34.dp)

            Text(
                text = L10n.format("home.cloudNudge.title", lang, recordedCount),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )

            StitchedPillButton(
                text = L10n.text("home.cloudNudge.cta", lang),
                onClick = onOpenPaywall,
                role = StitchedPillRole.PRIMARY,
                compact = true
            )

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .defaultMinSize(minWidth = 36.dp, minHeight = 36.dp)
                    .clickable(onClick = onDismiss)
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(26.dp)
                        .clip(CircleShape)
                        .background(colors.canvas)
                ) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = L10n.text("common.close", lang),
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(13.dp)
                    )
                }
            }
        }
    }
}
