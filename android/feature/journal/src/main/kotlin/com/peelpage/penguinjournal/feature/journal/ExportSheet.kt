package com.peelpage.penguinjournal.feature.journal

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import kotlinx.coroutines.launch
import java.io.File

private enum class PendingLockedExportKind {
    SINGLE_PNG,
    NOTEBOOK_PDF
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExportSheet(
    singleEntryId: String?,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode

    val recordedEntries = appState.recordedEntries
    val targetSingleEntry = remember(singleEntryId, appState.entries, recordedEntries) {
        if (!singleEntryId.isNullOrBlank()) {
            appState.entries.firstOrNull { it.id == singleEntryId }
        } else {
            recordedEntries.maxWithOrNull(
                compareBy<JournalEntryEntity> { it.entryDateKey }.thenBy { it.updatedAtEpochMillis }
            )
        }
    }

    var pagePngFile by remember(singleEntryId) { mutableStateOf<File?>(null) }
    var notebookPdfFile by remember { mutableStateOf<File?>(null) }
    var isGeneratingPng by remember { mutableStateOf(false) }
    var isGeneratingPdf by remember { mutableStateOf(false) }
    var pendingLockedExport by remember { mutableStateOf<PendingLockedExportKind?>(null) }

    fun runSinglePngExport(entry: JournalEntryEntity) {
        if (isGeneratingPng) return
        isGeneratingPng = true
        scope.launch {
            val file = ExportRenderer.exportPagePng(
                context = context,
                entry = entry,
                attachments = appState.attachmentsByEntry[entry.id].orEmpty(),
                lang = lang
            )
            isGeneratingPng = false
            pagePngFile = file
            if (file != null) {
                JournalShareHelper.shareFile(
                    context = context,
                    file = file,
                    mimeType = "image/png",
                    chooserTitle = L10n.text("social.export.title", lang)
                )
            }
        }
    }

    fun runNotebookPdfExport() {
        if (isGeneratingPdf) return
        isGeneratingPdf = true
        scope.launch {
            val file = ExportRenderer.exportNotebookPdf(
                context = context,
                entries = recordedEntries,
                attachmentsByEntry = appState.attachmentsByEntry,
                title = L10n.text("social.reading.coverTitle", lang),
                lang = lang
            )
            isGeneratingPdf = false
            notebookPdfFile = file
            if (file != null) {
                JournalShareHelper.shareFile(
                    context = context,
                    file = file,
                    mimeType = "application/pdf",
                    chooserTitle = L10n.text("social.export.title", lang)
                )
            }
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("common.close", lang),
                    style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    modifier = Modifier
                        .clickable {
                            PeelHaptics.soft(context)
                            onDismiss()
                        }
                        .padding(vertical = 8.dp, horizontal = 4.dp)
                )
                Text(
                    text = L10n.text("social.export.title", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.weight(1f)
                )
                Spacer(modifier = Modifier.width(48.dp))
            }

            if (targetSingleEntry != null) {
                val singleTitle = if (!singleEntryId.isNullOrBlank()) {
                    L10n.text("social.export.pageImage", lang)
                } else {
                    L10n.text("social.export.latestPageImage", lang)
                }
                ExportOptionCard(
                    title = singleTitle,
                    tapeStyle = WashiTapeStyle.SAGE_GRID,
                    seed = 17,
                    showProBadge = false,
                    lang = lang
                ) {
                    val readyPng = pagePngFile
                    if (readyPng != null) {
                        StitchedPillButton(
                            text = L10n.text("social.share.shareButton", lang),
                            role = StitchedPillRole.PRIMARY,
                            fullWidth = true,
                            onClick = {
                                JournalShareHelper.shareFile(
                                    context = context,
                                    file = readyPng,
                                    mimeType = "image/png",
                                    chooserTitle = L10n.text("social.export.title", lang)
                                )
                            }
                        )
                    } else {
                        val btnLabel = if (isGeneratingPng) {
                            L10n.text("social.export.generating", lang)
                        } else {
                            singleTitle
                        }
                        StitchedPillButton(
                            text = btnLabel,
                            enabled = !isGeneratingPng,
                            role = StitchedPillRole.PRIMARY,
                            fullWidth = true,
                            onClick = {
                                PeelHaptics.soft(context)
                                if (ExportRenderer.entryContainsLockedPreviewStickers(targetSingleEntry, appState)) {
                                    pendingLockedExport = PendingLockedExportKind.SINGLE_PNG
                                } else {
                                    runSinglePngExport(targetSingleEntry)
                                }
                            }
                        )
                    }
                }
            }

            ExportOptionCard(
                title = L10n.text("social.export.notebookPDF", lang),
                tapeStyle = WashiTapeStyle.LAVENDER,
                seed = 31,
                showProBadge = !appState.isPro,
                lang = lang
            ) {
                val readyPdf = notebookPdfFile
                when {
                    !appState.isPro -> {
                        StitchedPillButton(
                            text = L10n.text("cloud.upgrade", lang),
                            role = StitchedPillRole.PRIMARY,
                            fullWidth = true,
                            trailingSticker = UIStickerAsset.BADGE_PRO_CROWN.key,
                            onClick = {
                                PeelHaptics.selection(context)
                                onDismiss()
                                callbacks.onOpenPaywall()
                            }
                        )
                    }
                    recordedEntries.isEmpty() -> {
                        Text(
                            text = L10n.text("social.export.emptyNotebook", lang),
                            style = PeelTypography.body(sizeSp = 13.5f),
                            color = colors.inkSecondary
                        )
                    }
                    readyPdf != null -> {
                        StitchedPillButton(
                            text = L10n.text("social.share.shareButton", lang),
                            role = StitchedPillRole.SAGE,
                            fullWidth = true,
                            onClick = {
                                JournalShareHelper.shareFile(
                                    context = context,
                                    file = readyPdf,
                                    mimeType = "application/pdf",
                                    chooserTitle = L10n.text("social.export.title", lang)
                                )
                            }
                        )
                    }
                    else -> {
                        val pdfLabel = if (isGeneratingPdf) {
                            L10n.text("social.export.generating", lang)
                        } else {
                            L10n.text("social.export.notebookPDF", lang)
                        }
                        StitchedPillButton(
                            text = pdfLabel,
                            enabled = !isGeneratingPdf,
                            role = StitchedPillRole.SAGE,
                            fullWidth = true,
                            onClick = {
                                PeelHaptics.soft(context)
                                val hasAnyLocked = recordedEntries.any {
                                    ExportRenderer.entryContainsLockedPreviewStickers(it, appState)
                                }
                                if (hasAnyLocked) {
                                    pendingLockedExport = PendingLockedExportKind.NOTEBOOK_PDF
                                } else {
                                    runNotebookPdfExport()
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    val pendingKind = pendingLockedExport
    if (pendingKind != null) {
        AlertDialog(
            onDismissRequest = { pendingLockedExport = null },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("social.export.lockedNoticeTitle", lang), color = colors.ink) },
            confirmButton = {
                TextButton(
                    onClick = {
                        pendingLockedExport = null
                        when (pendingKind) {
                            PendingLockedExportKind.SINGLE_PNG -> {
                                if (targetSingleEntry != null) runSinglePngExport(targetSingleEntry)
                            }
                            PendingLockedExportKind.NOTEBOOK_PDF -> runNotebookPdfExport()
                        }
                    }
                ) {
                    Text(
                        text = L10n.text("social.export.lockedNoticeConfirm", lang),
                        color = colors.lavender,
                        fontWeight = FontWeight.Bold
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingLockedExport = null }) {
                    Text(L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            }
        )
    }
}

@Composable
private fun ExportOptionCard(
    title: String,
    tapeStyle: WashiTapeStyle,
    seed: Int,
    showProBadge: Boolean,
    lang: String,
    content: @Composable () -> Unit
) {
    val colors = Palette.current
    Box(modifier = Modifier.padding(top = 8.dp)) {
        DeckledPaperCard(
            seed = seed,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 20.dp, start = 18.dp, end = 18.dp, bottom = 18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = title,
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        modifier = Modifier.weight(1f)
                    )
                    if (showProBadge) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(colors.lavenderSoft)
                                .padding(horizontal = 8.dp, vertical = 3.dp)
                        ) {
                            StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 15.dp)
                            Text(
                                text = L10n.text("social.export.proBadge", lang),
                                style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                                color = colors.lavender
                            )
                        }
                    }
                }
                content()
            }
        }

        WashiTapeStrip(
            style = tapeStyle,
            width = 92.dp,
            height = 20.dp,
            rotationDegrees = if (seed % 2 == 0) 1.8f else -2.0f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-10).dp)
        )
    }
}
