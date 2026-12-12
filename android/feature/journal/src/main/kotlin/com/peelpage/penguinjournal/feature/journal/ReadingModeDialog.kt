package com.peelpage.penguinjournal.feature.journal

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.Style
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min

@Composable
fun ReadingModeDialog(
    folderId: String?,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode

    val notebookTitle = remember(folderId, appState.folders, lang) {
        val folderName = folderId?.let { id -> appState.folders.firstOrNull { it.id == id }?.name }
        folderName?.takeIf { it.isNotBlank() } ?: L10n.text("social.reading.coverTitle", lang)
    }

    val pages = remember(appState.recordedEntries, folderId) {
        appState.recordedEntries
            .filter { folderId == null || it.folderId == folderId }
            .sortedWith(
                compareBy<JournalEntryEntity> { it.entryDateKey }.thenBy { it.createdAtEpochMillis }
            )
    }

    var showLocalShareCard by remember { mutableStateOf(false) }
    var showLocalExport by remember { mutableStateOf(false) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        val pagerState = rememberPagerState(pageCount = { max(1, pages.size) })
        var previousPage by remember { mutableIntStateOf(0) }
        LaunchedEffect(pagerState.settledPage, pages.size) {
            if (pages.isNotEmpty() && pagerState.settledPage != previousPage) {
                previousPage = pagerState.settledPage
                SoundPlayer.play(EditorSFX.PAGE_PEEL)
            }
        }
        val currentEntry = pages.getOrNull(pagerState.currentPage)

        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(colors.canvas)
        ) {
            PaperGrainOverlay(opacity = 0.055f)

            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding()
            ) {
                ReadingModeTopBar(
                    title = notebookTitle,
                    hasPages = pages.isNotEmpty(),
                    lang = lang,
                    onClose = onDismiss,
                    onOpenShareCard = {
                        PeelHaptics.selection(context)
                        showLocalShareCard = true
                    },
                    onOpenExport = {
                        PeelHaptics.selection(context)
                        showLocalExport = true
                    }
                )
                HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.45f), thickness = 0.8.dp)

                if (pages.isEmpty()) {
                    ReadingModeEmptyState(
                        lang = lang,
                        modifier = Modifier.weight(1f)
                    )
                } else {
                    BoxWithConstraints(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                    ) {
                        val isWide = maxWidth >= 600.dp
                        val targetWidth = if (isWide) {
                            min(540f, max(360f, maxWidth.value - 88f)).dp
                        } else {
                            min(372f, max(300f, maxWidth.value - 32f)).dp
                        }

                        HorizontalPager(
                            state = pagerState,
                            modifier = Modifier.fillMaxSize()
                        ) { pageIndex ->
                            val pageEntry = pages[pageIndex]
                            val pageShape = RoundedCornerShape(20.dp)
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                modifier = Modifier
                                    .fillMaxSize()
                                    .verticalScroll(rememberScrollState())
                                    .padding(vertical = 18.dp, horizontal = 16.dp)
                            ) {
                                Box(modifier = Modifier.padding(top = 10.dp)) {
                                    JournalPageRenderView(
                                        entry = pageEntry,
                                        attachments = appState.attachmentsByEntry[pageEntry.id].orEmpty(),
                                        lang = lang,
                                        pageWidthDp = targetWidth,
                                        blurText = false,
                                        modifier = Modifier
                                            .shadow(8.dp, pageShape, ambientColor = colors.shadow.copy(alpha = 0.2f))
                                            .clip(pageShape)
                                            .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), pageShape)
                                    )
                                    WashiTapeStrip(
                                        style = if (pageIndex % 2 == 0) {
                                            WashiTapeStyle.SAGE_GRID
                                        } else {
                                            WashiTapeStyle.LAVENDER
                                        },
                                        width = 96.dp,
                                        height = 20.dp,
                                        rotationDegrees = if (pageIndex % 2 == 0) -1.8f else 1.6f,
                                        modifier = Modifier
                                            .align(Alignment.TopCenter)
                                            .offset(y = (-10).dp)
                                    )
                                }
                            }
                        }
                    }

                    ReadingModeBottomControls(
                        currentPage = pagerState.currentPage,
                        totalPages = pages.size,
                        lang = lang,
                        onPrev = {
                            if (pagerState.currentPage > 0) {
                                scope.launch { pagerState.animateScrollToPage(pagerState.currentPage - 1) }
                            }
                        },
                        onNext = {
                            if (pagerState.currentPage < pages.lastIndex) {
                                scope.launch { pagerState.animateScrollToPage(pagerState.currentPage + 1) }
                            }
                        }
                    )
                }
            }

            if (showLocalShareCard && currentEntry != null) {
                ShareCardSheet(
                    initialKind = ShareCardKind.JOURNAL_PAGE,
                    entryId = currentEntry.id,
                    monthKey = null,
                    appState = appState,
                    onDismiss = { showLocalShareCard = false }
                )
            }

            if (showLocalExport) {
                ExportSheet(
                    singleEntryId = currentEntry?.id,
                    appState = appState,
                    callbacks = callbacks,
                    onDismiss = { showLocalExport = false }
                )
            }
        }
    }
}

@Composable
private fun ReadingModeTopBar(
    title: String,
    hasPages: Boolean,
    lang: String,
    onClose: () -> Unit,
    onOpenShareCard: () -> Unit,
    onOpenExport: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 10.dp)
    ) {
        Text(
            text = L10n.text("common.close", lang),
            style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            modifier = Modifier
                .clickable {
                    PeelHaptics.soft(context)
                    onClose()
                }
                .padding(horizontal = 6.dp, vertical = 8.dp)
        )

        Text(
            text = title,
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
            modifier = Modifier.weight(1f)
        )

        if (hasPages) {
            val shareDesc = L10n.text("social.share.title", lang)
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(40.dp)
                    .semantics { contentDescription = shareDesc }
                    .clickable(onClick = onOpenShareCard)
            ) {
                Icon(
                    imageVector = Icons.Default.Style,
                    contentDescription = null,
                    tint = colors.ink,
                    modifier = Modifier.size(20.dp)
                )
            }

            val exportDesc = L10n.text("social.export.title", lang)
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(40.dp)
                    .semantics { contentDescription = exportDesc }
                    .clickable(onClick = onOpenExport)
            ) {
                Icon(
                    imageVector = Icons.Default.IosShare,
                    contentDescription = null,
                    tint = colors.ink,
                    modifier = Modifier.size(20.dp)
                )
            }
        } else {
            Spacer(modifier = Modifier.size(48.dp, 1.dp))
        }
    }
}

@Composable
private fun ReadingModeEmptyState(
    lang: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .fillMaxWidth()
            .padding(24.dp)
    ) {
        Box(modifier = Modifier.padding(top = 10.dp)) {
            DeckledPaperCard(
                seed = 29,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(horizontal = 24.dp, vertical = 28.dp),
                modifier = Modifier.widthIn(max = 340.dp)
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    StickerImageView(
                        asset = UIStickerAsset.EMPTY_JOURNAL,
                        size = 104.dp,
                        modifier = Modifier.graphicsLayer { rotationZ = -3f }
                    )
                    Text(
                        text = L10n.text("social.reading.empty", lang),
                        style = PeelTypography.body(sizeSp = 15f),
                        color = colors.inkSecondary,
                        textAlign = TextAlign.Center
                    )
                }
            }
            WashiTapeStrip(
                style = WashiTapeStyle.SAGE_GRID,
                width = 92.dp,
                height = 20.dp,
                rotationDegrees = -2f,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .offset(y = (-10).dp)
            )
        }
    }
}

@Composable
private fun ReadingModeBottomControls(
    currentPage: Int,
    totalPages: Int,
    lang: String,
    onPrev: () -> Unit,
    onNext: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 20.dp, vertical = 12.dp)
    ) {
        StitchedPillButton(
            text = "‹ ${L10n.text("social.reading.prev", lang)}",
            onClick = onPrev,
            role = StitchedPillRole.CREAM,
            compact = true,
            enabled = currentPage > 0
        )

        Spacer(modifier = Modifier.weight(1f))

        Box(
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.paperCream.copy(alpha = 0.92f))
                .border(0.9.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                .padding(horizontal = 14.dp, vertical = 8.dp)
        ) {
            Text(
                text = L10n.format("social.reading.pageOf", lang, currentPage + 1, totalPages),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary,
                maxLines = 1
            )
        }

        Spacer(modifier = Modifier.weight(1f))

        StitchedPillButton(
            text = "${L10n.text("social.reading.next", lang)} ›",
            onClick = onNext,
            role = StitchedPillRole.CREAM,
            compact = true,
            enabled = currentPage < totalPages - 1
        )
    }
}
